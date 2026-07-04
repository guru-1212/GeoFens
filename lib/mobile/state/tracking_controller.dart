import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../../core/models/geofence.dart';
import '../../core/models/work_session.dart';
import '../../core/services/event_repository.dart';
import '../../core/services/geofence_repository.dart';
import '../../core/services/notification_service.dart';
import '../../core/services/session_repository.dart';
import '../../core/services/watch_zone_repository.dart';
import '../geofencing/geofence_sync_service.dart';
import '../geofencing/tracking_permissions.dart';

/// Orchestrates employee-side tracking: permission state, the current open
/// session (clocked-in status), the active sites, and keeping the OS geofences
/// in sync. The UI drives permission requests (with rationale) through here.
class TrackingController extends ChangeNotifier {
  TrackingController({
    required SessionRepository sessions,
    required GeofenceRepository geofences,
    GeofenceSyncService? sync,
    TrackingPermissions? permissions,
    EventRepository? events,
    WatchZoneRepository? watchZones,
  })  : _sessionRepo = sessions,
        _geofenceRepo = geofences,
        _sync = sync ?? GeofenceSyncService(),
        _permissions = permissions ?? TrackingPermissions(),
        _events = events ?? EventRepository(),
        _watchZoneRepo = watchZones ?? WatchZoneRepository();

  final SessionRepository _sessionRepo;
  final GeofenceRepository _geofenceRepo;
  final GeofenceSyncService _sync;
  final TrackingPermissions _permissions;
  final EventRepository _events;
  final WatchZoneRepository _watchZoneRepo;

  String? _uid;
  StreamSubscription<WorkSession?>? _openSub;
  StreamSubscription<List<Geofence>>? _geoSub;
  StreamSubscription<List<WatchZone>>? _wzSub;

  // Alert zones others have set for me — registered as native geofences too.
  List<WatchZone> _watchZonesForMe = const [];

  TrackingPermission permission = TrackingPermission.denied;
  bool notificationsGranted = false;
  WorkSession? openSession;
  List<Geofence> activeGeofences = const [];
  bool syncing = false;
  String? error;

  bool get isTracking => permission == TrackingPermission.background;
  bool get isClockedIn => openSession != null;

  /// Start watching this employee's data and register geofences if permitted.
  Future<void> bind(String uid) async {
    if (_uid == uid) return;
    _uid = uid;
    await _openSub?.cancel();
    await _geoSub?.cancel();

    _openSub = _sessionRepo.watchOpenSession(uid).listen(
      (s) {
        openSession = s;
        notifyListeners();
      },
      onError: (Object e) {
        debugPrint('open-session stream error: $e');
      },
    );
    _geoSub = _geofenceRepo.watchForOwner(uid).listen(
      (list) async {
        // Only active, non-archived personal places are tracked by the OS.
        activeGeofences =
            list.where((g) => g.active && !g.archived).toList();
        notifyListeners();
        if (isTracking) await _safeSync();
      },
      onError: (Object e) {
        error = 'Could not load work sites: $e';
        notifyListeners();
      },
    );
    _wzSub = _watchZoneRepo.watchForOwner(uid).listen(
      (list) async {
        _watchZonesForMe = list;
        if (isTracking) await _safeSync();
      },
      onError: (Object e) {
        debugPrint('watch-zones stream error: $e');
      },
    );

    await refreshPermission();
    if (isTracking) await _safeSync();
  }

  Future<void> refreshPermission() async {
    permission = await _permissions.status();
    notificationsGranted = await _permissions.notificationsGranted;
    notifyListeners();
  }

  Future<void> _safeSync() async {
    syncing = true;
    error = null;
    notifyListeners();
    try {
      // Register my own places AND the alert zones others set for me. Watch
      // zones use a `wz_` id prefix so the background handler can tell them
      // apart (they notify a viewer instead of clocking me in).
      final regions = <GeoRegion>[
        for (final g in activeGeofences)
          (id: g.id, lat: g.lat, lng: g.lng, radius: g.radius),
        for (final z in _watchZonesForMe)
          (id: 'wz_${z.id}', lat: z.lat, lng: z.lng, radius: z.radius),
      ];
      await _sync.sync(regions);
    } catch (e) {
      error = 'Could not register geofences: $e';
    } finally {
      syncing = false;
      notifyListeners();
    }
  }

  // ---- Permission requests (UI shows rationale before calling these) --------
  Future<void> requestWhenInUse() async {
    await _permissions.requestWhenInUse();
    await refreshPermission();
    if (isTracking) await _safeSync();
  }

  Future<void> requestAlways() async {
    await _permissions.requestAlways();
    await refreshPermission();
    if (isTracking) await _safeSync();
  }

  Future<void> requestNotifications() async {
    await _permissions.requestNotifications();
    await refreshPermission();
  }

  Future<void> requestBatteryExemption() =>
      _permissions.requestBatteryExemption();

  Future<bool> openSettings() => _permissions.openSettings();

  // ---- Manual fallbacks / testing -------------------------------------------
  Future<void> manualClockIn(Geofence g) async {
    final uid = _uid;
    if (uid == null) return;
    await _sessionRepo.clockIn(
      uid: uid,
      geofenceId: g.id,
      geofenceName: g.name,
      at: DateTime.now(),
      source: 'manual',
    );
    await NotificationService.clockedIn(g.name);
  }

  Future<void> manualClockOut() async {
    final uid = _uid;
    if (uid == null) return;
    final siteName = openSession?.geofenceName;
    await _sessionRepo.clockOut(uid: uid, at: DateTime.now(), source: 'manual');
    if (siteName != null) await NotificationService.clockedOut(siteName);
  }

  /// Foreground safety net for automatic tracking.
  ///
  /// Reads the current GPS fix and clocks in/out against the user's active
  /// places directly — catching missed OS geofence transitions, which are
  /// unreliable indoors and right after a geofence is first registered.
  /// Called on app open, on resume, and on pull-to-refresh.
  Future<void> evaluateNow() async {
    final uid = _uid;
    if (uid == null || activeGeofences.isEmpty) return;
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return;
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        return;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings:
            const LocationSettings(accuracy: LocationAccuracy.high),
      );

      Geofence? inside;
      var best = double.infinity;
      for (final g in activeGeofences) {
        final d = Geolocator.distanceBetween(
            pos.latitude, pos.longitude, g.lat, g.lng);
        if (d <= g.radius && d < best) {
          best = d;
          inside = g;
        }
      }

      final open = openSession;
      if (inside != null) {
        // Inside a place — clock in if not already clocked in there.
        if (open == null || open.geofenceId != inside.id) {
          await _sessionRepo.clockIn(
            uid: uid,
            geofenceId: inside.id,
            geofenceName: inside.name,
            at: DateTime.now(),
            source: 'auto',
          );
          await _sessionRepo.updateUserLocation(
            uid: uid,
            lat: pos.latitude,
            lng: pos.longitude,
            inGeofenceId: inside.id,
          );
          await _events.logGeofenceEvent(
            uid: uid,
            type: 'enter',
            geofenceId: inside.id,
            geofenceName: inside.name,
            lat: pos.latitude,
            lng: pos.longitude,
          );
          await NotificationService.clockedIn(inside.name);
        }
      } else if (open != null) {
        // Outside all places — close the open session only if clearly away
        // (radius + 40 m buffer) to avoid GPS-jitter false clock-outs.
        final match = activeGeofences.where((g) => g.id == open.geofenceId);
        final center = match.isEmpty ? null : match.first;
        final away = center == null ||
            Geolocator.distanceBetween(
                    pos.latitude, pos.longitude, center.lat, center.lng) >
                center.radius + 40;
        if (away) {
          await _sessionRepo.clockOut(
              uid: uid, at: DateTime.now(), source: 'auto');
          await _sessionRepo.updateUserLocation(
            uid: uid,
            lat: pos.latitude,
            lng: pos.longitude,
            inGeofenceId: null,
          );
          await _events.logGeofenceEvent(
            uid: uid,
            type: 'exit',
            geofenceId: open.geofenceId,
            geofenceName: open.geofenceName,
            lat: pos.latitude,
            lng: pos.longitude,
          );
          await NotificationService.clockedOut(open.geofenceName);
        }
      }
    } catch (e) {
      debugPrint('evaluateNow error: $e');
    }
  }

  void unbind() {
    _openSub?.cancel();
    _geoSub?.cancel();
    _wzSub?.cancel();
    _openSub = null;
    _geoSub = null;
    _wzSub = null;
    _uid = null;
    openSession = null;
    activeGeofences = const [];
    _watchZonesForMe = const [];
  }

  @override
  void dispose() {
    _openSub?.cancel();
    _geoSub?.cancel();
    _wzSub?.cancel();
    super.dispose();
  }
}
