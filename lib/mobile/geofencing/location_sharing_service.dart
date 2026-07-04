import 'dart:async';
import 'dart:ui';

import 'package:battery_plus/battery_plus.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/models/geofence.dart';
import '../../core/models/work_session.dart';
import '../../core/services/event_repository.dart';
import '../../core/services/geofence_repository.dart';
import '../../core/services/live_share_repository.dart';
import '../../core/services/notification_service.dart';
import '../../core/services/session_repository.dart';
import '../../core/services/user_repository.dart';
import '../../firebase_options.dart';

/// Always-on tracking engine (Google-Maps / Life360 style), doing TWO jobs from
/// one background Android **foreground service** — its own Dart isolate that
/// keeps running even after the app is swiped away or the phone reboots:
///
///  1. **Live location sharing** — streams to `userLocations/{uid}` while the
///     "Share my location" switch is on, so a watcher always sees the sharer.
///  2. **Auto attendance** — on every GPS fix it checks the user's own places
///     and clocks in/out, so attendance is recorded reliably in the background
///     instead of depending on flaky OS geofence transitions (which miss indoors
///     and when the app is killed).
///
/// This is the only sanctioned way for a normal (non-system) app to track in the
/// background; it CANNOT survive a manual Force-Stop (an OS limit for all apps).
/// Cadence adapts to spare battery + Firestore writes: fast while a watcher is
/// actively viewing (`liveShare/{uid}` is live), slow otherwise.
class LocationSharingService {
  LocationSharingService._();

  /// Notification channel for the persistent "tracking on" notification.
  static const String notificationChannelId = 'geofens_location_sharing';
  static const int _notificationId = 8231;

  static final FlutterBackgroundService _service = FlutterBackgroundService();

  /// One-time wiring — call once from `main()` (main isolate only). Creates the
  /// foreground notification channel and registers the service handler. Does NOT
  /// start streaming; [enable] does that once the user is signed in.
  static Future<void> init() async {
    // The channel must exist before configure() (plugin requirement).
    await FlutterLocalNotificationsPlugin()
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(
      const AndroidNotificationChannel(
        notificationChannelId,
        'Location & attendance',
        description:
            'Shown while GeoFens is tracking your attendance or sharing your '
            'live location in the background.',
        importance: Importance.low,
      ),
    );

    await _service.configure(
      androidConfiguration: AndroidConfiguration(
        onStart: onStart,
        isForegroundMode: true,
        autoStart: false,
        autoStartOnBoot: true,
        notificationChannelId: notificationChannelId,
        initialNotificationTitle: 'GeoFens',
        initialNotificationContent: 'Tracking is on',
        foregroundServiceNotificationId: _notificationId,
        foregroundServiceTypes: const [AndroidForegroundType.location],
      ),
      iosConfiguration: IosConfiguration(autoStart: false),
    );
  }

  /// Requests the permissions the always-on service needs. Returns true once we
  /// have at least while-in-use location. "Allow all the time" — required for
  /// the app-closed case — is best-effort here; the caller should guide the user
  /// to settings if [hasAlwaysLocation] is still false.
  static Future<bool> requestPermissions() async {
    await Permission.notification.request();
    final loc = await Permission.location.request();
    if (!loc.isGranted) return false;
    await Permission.locationAlways.request();
    if (await Permission.ignoreBatteryOptimizations.isDenied) {
      await Permission.ignoreBatteryOptimizations.request();
    }
    return true;
  }

  /// Whether "Allow all the time" (background) location is granted — the gate for
  /// tracking to keep working after the app is fully closed.
  static Future<bool> hasAlwaysLocation() =>
      Permission.locationAlways.isGranted;

  /// Start the always-on service. Safe to call repeatedly. The engine decides
  /// what to actually do (share and/or track attendance) and stops itself if
  /// there's nothing to do.
  ///
  /// A location-typed foreground service can only be *started* while location
  /// permission is held (Android 14 throws otherwise), so we no-op until it is.
  static Future<void> enable() async {
    final perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied ||
        perm == LocationPermission.deniedForever) {
      return;
    }
    if (!await _service.isRunning()) {
      await _service.startService();
    }
  }

  /// Fully stop the service (used on sign-out).
  static Future<void> disable() async {
    if (await _service.isRunning()) {
      _service.invoke('stopSharing');
    }
  }
}

/// Foreground-service isolate entrypoint. Runs independently of the app UI.
@pragma('vm:entry-point')
void onStart(ServiceInstance service) async {
  DartPluginRegistrant.ensureInitialized();

  if (Firebase.apps.isEmpty) {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  }

  final android = service is AndroidServiceInstance ? service : null;
  await android?.setAsForegroundService();

  final engine = _TrackingEngine(service, android);
  service.on('stopSharing').listen((_) async {
    await engine.stop();
    await service.stopSelf();
  });

  await engine.start();
}

/// The location + attendance loop, living entirely inside the service isolate.
class _TrackingEngine {
  _TrackingEngine(this._service, this._android);

  final ServiceInstance _service;
  final AndroidServiceInstance? _android;

  final SessionRepository _sessions = SessionRepository();
  final UserRepository _users = UserRepository();
  final GeofenceRepository _geofenceRepo = GeofenceRepository();
  final EventRepository _events = EventRepository();
  final LiveShareRepository _liveShare = LiveShareRepository();
  final Battery _battery = Battery();

  String? _uid;
  StreamSubscription<Position>? _posSub;
  StreamSubscription<LiveShareState>? _shareSub;
  StreamSubscription<Map<String, dynamic>>? _prefsSub;
  StreamSubscription<List<Geofence>>? _geoSub;
  StreamSubscription<WorkSession?>? _openSub;
  Timer? _heartbeat;

  bool _watched = false; // a watcher is actively viewing right now
  bool _sharingEnabled = true; // "Share my location" switch (default on)
  bool _stopped = false;
  List<Geofence> _geofences = const []; // the user's active places
  WorkSession? _openSession; // current open clock-in (if any)
  Position? _lastPos;
  DateTime? _lastWrite;
  DateTime? _lastRefreshHandled;
  int? _batteryPct;
  DateTime? _lastBatteryRead;

  /// Run at all while there's SOMETHING to do — sharing, or attendance places.
  bool get _shouldRun => _sharingEnabled || _geofences.isNotEmpty;

  Future<void> start() async {
    // Auth restores from disk shortly after init in this fresh isolate.
    final auth = FirebaseAuth.instance;
    final user = auth.currentUser ??
        await auth
            .authStateChanges()
            .firstWhere((u) => u != null)
            .timeout(const Duration(seconds: 8), onTimeout: () => null);
    if (user == null) {
      await _service.stopSelf();
      return;
    }
    _uid = user.uid;

    // Watcher presence drives cadence; refreshAt forces an instant fix.
    _shareSub = _liveShare.watch(_uid!).listen(_onShare, onError: (_) {});

    // "Share my location" master switch.
    _prefsSub = _users.watchPrefs(_uid!).listen((prefs) {
      _sharingEnabled = prefs['shareLocation'] != false;
      unawaited(_reconcile());
    }, onError: (_) {});

    // The user's own active places (for auto clock-in/out).
    _geoSub = _geofenceRepo.watchForOwner(_uid!).listen((list) {
      _geofences = list.where((g) => g.active && !g.archived).toList();
      unawaited(_reconcile());
    }, onError: (_) {});

    // Current open session, so we clock in/out only on real state changes.
    _openSub = _sessions.watchOpenSession(_uid!).listen((s) {
      _openSession = s;
    }, onError: (_) {});

    await _restartStream();
    _armHeartbeat();
    unawaited(_pushNow()); // immediate first fix (share + attendance check)
  }

  void _onShare(LiveShareState s) {
    final watched = s.isLive;
    if (watched != _watched) {
      _watched = watched;
      _updateNotification();
      unawaited(_restartStream());
      _armHeartbeat();
      if (watched) unawaited(_pushNow());
    }
    final r = s.refreshAt;
    if (r != null &&
        (_lastRefreshHandled == null || r.isAfter(_lastRefreshHandled!))) {
      _lastRefreshHandled = r;
      unawaited(_pushNow());
    }
  }

  /// Re-evaluate whether the service should keep running, and refresh the
  /// notification, whenever sharing/places change.
  Future<void> _reconcile() async {
    if (_stopped) return;
    if (!_shouldRun) {
      await _selfStop();
      return;
    }
    _updateNotification();
  }

  LocationSettings _settings() {
    final accuracy =
        _watched ? LocationAccuracy.high : LocationAccuracy.medium;
    final filter = _watched ? 8 : 30; // meters
    if (defaultTargetPlatform == TargetPlatform.android) {
      return AndroidSettings(
        accuracy: accuracy,
        distanceFilter: filter,
        intervalDuration: Duration(seconds: _watched ? 4 : 30),
      );
    }
    return LocationSettings(accuracy: accuracy, distanceFilter: filter);
  }

  Future<void> _restartStream() async {
    await _posSub?.cancel();
    _posSub = null;
    if (_stopped) return;
    if (!await Geolocator.isLocationServiceEnabled()) return;
    final perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied ||
        perm == LocationPermission.deniedForever) {
      return;
    }
    _posSub = Geolocator.getPositionStream(locationSettings: _settings())
        .listen(_onPosition, onError: (_) {});
  }

  void _onPosition(Position p) {
    _lastPos = p;
    // Attendance runs on every fix (mostly a no-op; only writes on a real
    // enter/exit). Live-location writes are throttled below.
    if (_geofences.isNotEmpty) unawaited(_evaluateAttendance(p));
    if (_sharingEnabled) {
      final now = DateTime.now();
      final minGap = _watched
          ? const Duration(seconds: 6)
          : const Duration(seconds: 45);
      if (_lastWrite != null && now.difference(_lastWrite!) < minGap) return;
      unawaited(_writeLive(p));
    }
  }

  /// Periodically re-publish the last fix so "last updated" stays fresh even
  /// while stationary (only while sharing; fast when watched).
  void _armHeartbeat() {
    _heartbeat?.cancel();
    if (!_sharingEnabled) return;
    final every =
        _watched ? const Duration(seconds: 15) : const Duration(minutes: 5);
    _heartbeat = Timer.periodic(every, (_) {
      final p = _lastPos;
      if (p != null) unawaited(_writeLive(p));
    });
  }

  /// One-shot immediate fix (service start, watcher opened the map, or Refresh).
  Future<void> _pushNow() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return;
      final perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        return;
      }
      final p = await Geolocator.getCurrentPosition(
        locationSettings:
            const LocationSettings(accuracy: LocationAccuracy.high),
      ).timeout(const Duration(seconds: 15));
      _lastPos = p;
      if (_geofences.isNotEmpty) await _evaluateAttendance(p);
      if (_sharingEnabled) await _writeLive(p);
    } catch (_) {/* stream/heartbeat will cover it */}
  }

  /// Auto clock-in/out against the user's own places — the background equivalent
  /// of TrackingController.evaluateNow, but running on every fix even when the
  /// app is closed. Only writes on a genuine enter/exit (state change).
  Future<void> _evaluateAttendance(Position p) async {
    final uid = _uid;
    if (uid == null || _stopped || _geofences.isEmpty) return;

    Geofence? inside;
    var best = double.infinity;
    for (final g in _geofences) {
      final d =
          Geolocator.distanceBetween(p.latitude, p.longitude, g.lat, g.lng);
      if (d <= g.radius && d < best) {
        best = d;
        inside = g;
      }
    }

    final open = _openSession;
    try {
      if (inside != null) {
        // Inside a place — clock in if not already clocked in there.
        if (open == null || open.geofenceId != inside.id) {
          await _sessions.clockIn(
            uid: uid,
            geofenceId: inside.id,
            geofenceName: inside.name,
            at: DateTime.now(),
            source: 'auto',
          );
          await _sessions.updateUserLocation(
            uid: uid,
            lat: p.latitude,
            lng: p.longitude,
            inGeofenceId: inside.id,
          );
          await _events.logGeofenceEvent(
            uid: uid,
            type: 'enter',
            geofenceId: inside.id,
            geofenceName: inside.name,
            lat: p.latitude,
            lng: p.longitude,
          );
          await NotificationService.clockedIn(inside.name);
        }
      } else if (open != null) {
        // Outside all places — close the open session only if clearly away
        // (radius + 40 m buffer) to avoid GPS-jitter false clock-outs.
        final match = _geofences.where((g) => g.id == open.geofenceId);
        final center = match.isEmpty ? null : match.first;
        final away = center == null ||
            Geolocator.distanceBetween(
                    p.latitude, p.longitude, center.lat, center.lng) >
                center.radius + 40;
        if (away) {
          await _sessions.clockOut(
              uid: uid, at: DateTime.now(), source: 'auto');
          await _sessions.updateUserLocation(
            uid: uid,
            lat: p.latitude,
            lng: p.longitude,
            inGeofenceId: null,
          );
          await _events.logGeofenceEvent(
            uid: uid,
            type: 'exit',
            geofenceId: open.geofenceId,
            geofenceName: open.geofenceName,
            lat: p.latitude,
            lng: p.longitude,
          );
          await NotificationService.clockedOut(open.geofenceName);
        }
      }
    } catch (e) {
      debugPrint('background attendance eval error: $e');
    }
  }

  Future<void> _writeLive(Position p) async {
    final uid = _uid;
    if (uid == null || _stopped) return;
    _lastWrite = DateTime.now();
    try {
      await _sessions.updateLiveLocation(
        uid: uid,
        lat: p.latitude,
        lng: p.longitude,
        speed: p.speed.isNaN ? null : p.speed,
        heading: p.heading.isNaN ? null : p.heading,
        battery: await _readBattery(),
      );
    } catch (_) {/* transient — heartbeat retries */}
  }

  Future<int?> _readBattery() async {
    final now = DateTime.now();
    if (_batteryPct != null &&
        _lastBatteryRead != null &&
        now.difference(_lastBatteryRead!) < const Duration(seconds: 30)) {
      return _batteryPct;
    }
    try {
      _batteryPct = await _battery.batteryLevel;
      _lastBatteryRead = now;
    } catch (_) {/* battery unavailable */}
    return _batteryPct;
  }

  void _updateNotification() {
    final tracking = _geofences.isNotEmpty;
    final String content;
    if (_sharingEnabled && _watched) {
      content = 'Sharing your live location now';
    } else if (_sharingEnabled && tracking) {
      content = 'Sharing location & tracking attendance';
    } else if (_sharingEnabled) {
      content = 'Location sharing is on';
    } else {
      content = 'Tracking your attendance';
    }
    _android?.setForegroundNotificationInfo(title: 'GeoFens', content: content);
  }

  Future<void> _selfStop() async {
    await stop();
    await _service.stopSelf();
  }

  Future<void> stop() async {
    if (_stopped) return;
    _stopped = true;
    _heartbeat?.cancel();
    await _posSub?.cancel();
    await _shareSub?.cancel();
    await _prefsSub?.cancel();
    await _geoSub?.cancel();
    await _openSub?.cancel();
    final uid = _uid;
    if (uid != null && _sharingEnabled) {
      try {
        await _sessions.markLocationNotLive(uid);
      } catch (_) {/* best-effort */}
    }
  }
}
