import 'dart:async';

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../../core/services/live_share_repository.dart';
import '../../core/services/session_repository.dart';
import '../../core/services/user_repository.dart';

/// Employee-side engine for Feature 1 (on-demand live location).
///
/// Listens to `liveShare/{uid}`. While a watcher (admin) has an active, fresh
/// share request, it runs a high-accuracy foreground-service GPS stream and
/// writes each fix to `userLocations/{uid}`. When the watcher stops — or the
/// heartbeat lapses (watcher app died) — it shuts the stream down so GPS only
/// runs while someone is actually watching.
///
/// Reliability note: geolocator's foreground notification raises the app's
/// priority but does not guarantee streaming after the OS destroys the process.
/// This is robust while the app is open or backgrounded (the common case);
/// waking a fully-killed app for live tracking would need a dedicated
/// background-service plugin (documented follow-up).
class LiveShareService {
  LiveShareService({
    LiveShareRepository? liveShare,
    SessionRepository? sessions,
    UserRepository? users,
  })  : _liveShare = liveShare ?? LiveShareRepository(),
        _sessions = sessions ?? SessionRepository(),
        _users = users ?? UserRepository();

  final LiveShareRepository _liveShare;
  final SessionRepository _sessions;
  final UserRepository _users;

  String? _uid;
  StreamSubscription<LiveShareState>? _shareSub;
  StreamSubscription<Map<String, dynamic>>? _prefsSub;
  StreamSubscription<Position>? _posSub;
  Timer? _expiry;
  DateTime? _lastWrite;
  bool _streaming = false;

  // Latest inputs; streaming runs only when a watcher is active AND the user
  // hasn't paused sharing via the "Share my location" toggle.
  LiveShareState _share = LiveShareState.idle;
  bool _sharingEnabled = true;

  // Last watcher refresh-ping we've already answered (dedupe repeated snapshots).
  DateTime? _lastRefreshHandled;

  // Battery level shared with watchers, read at most every 30s.
  final Battery _battery = Battery();
  int? _batteryPct;
  DateTime? _lastBatteryRead;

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
    } catch (_) {/* battery unavailable — leave last value */}
    return _batteryPct;
  }

  /// Minimum gap between Firestore writes — keeps us under Firestore's
  /// ~1 write/sec/document soft limit and trims cost, while still feeling live.
  static const Duration _writeThrottle = Duration(seconds: 2);

  void bind(String uid) {
    if (_uid == uid) return;
    _uid = uid;
    _shareSub?.cancel();
    _prefsSub?.cancel();
    _shareSub = _liveShare.watch(uid).listen(
      (s) {
        _share = s;
        _reevaluate();
        _maybePingRefresh(s);
      },
      onError: (Object e) => debugPrint('liveShare watch error: $e'),
    );
    _prefsSub = _users.watchPrefs(uid).listen(
      (prefs) {
        // Default to sharing ON when the field is absent.
        _sharingEnabled = prefs['shareLocation'] != false;
        _reevaluate();
      },
      onError: (Object e) => debugPrint('share-pref watch error: $e'),
    );
  }

  /// Stream only when a watcher is actively looking AND the user allows sharing.
  void _reevaluate() {
    if (_share.isLive && _sharingEnabled) {
      _start(_share.expiresAt);
    } else {
      unawaited(_stop());
    }
  }

  /// The watcher tapped Refresh — push one fresh fix immediately, even if the
  /// person is standing still (bypasses the stream's movement filter).
  void _maybePingRefresh(LiveShareState s) {
    final r = s.refreshAt;
    if (r == null) return;
    if (_lastRefreshHandled != null && !r.isAfter(_lastRefreshHandled!)) return;
    _lastRefreshHandled = r;
    if (!(s.isLive && _sharingEnabled)) return;
    unawaited(_pingNow());
  }

  Future<void> _pingNow() async {
    final uid = _uid;
    if (uid == null) return;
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
      final p = await Geolocator.getCurrentPosition(
        locationSettings:
            const LocationSettings(accuracy: LocationAccuracy.high),
      );
      _lastWrite = DateTime.now(); // count this toward the write throttle
      await _sessions.updateLiveLocation(
        uid: uid,
        lat: p.latitude,
        lng: p.longitude,
        speed: p.speed.isNaN ? null : p.speed,
        heading: p.heading.isNaN ? null : p.heading,
        battery: await _readBattery(),
      );
    } catch (e) {
      debugPrint('live refresh ping failed: $e');
    }
  }

  Future<void> _start(DateTime? until) async {
    _armExpiry(until); // re-arm on every heartbeat
    if (_streaming) return;

    if (!await Geolocator.isLocationServiceEnabled()) return;
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    if (perm == LocationPermission.denied ||
        perm == LocationPermission.deniedForever) {
      return;
    }

    _streaming = true;
    _posSub = Geolocator.getPositionStream(locationSettings: _settings()).listen(
      _onPosition,
      onError: (Object e) => debugPrint('live position stream error: $e'),
    );
  }

  LocationSettings _settings() {
    if (defaultTargetPlatform == TargetPlatform.android) {
      return AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 10,
        intervalDuration: const Duration(seconds: 3),
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'Live location on',
          notificationText: 'Sharing your location with your admin.',
          notificationChannelName: 'Live location sharing',
          enableWakeLock: true,
          setOngoing: true,
        ),
      );
    }
    return const LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 10,
    );
  }

  Future<void> _onPosition(Position p) async {
    final uid = _uid;
    if (uid == null) return;
    final now = DateTime.now();
    if (_lastWrite != null && now.difference(_lastWrite!) < _writeThrottle) {
      return;
    }
    _lastWrite = now;
    try {
      await _sessions.updateLiveLocation(
        uid: uid,
        lat: p.latitude,
        lng: p.longitude,
        speed: p.speed.isNaN ? null : p.speed,
        heading: p.heading.isNaN ? null : p.heading,
        battery: await _readBattery(),
      );
    } catch (e) {
      debugPrint('live location write failed: $e');
    }
  }

  /// Watchdog: stop streaming when the current heartbeat window elapses without
  /// a fresh one (the watcher closed the map or their app died).
  void _armExpiry(DateTime? until) {
    _expiry?.cancel();
    if (until == null) return;
    final d = until.difference(DateTime.now());
    _expiry = Timer(d.isNegative ? Duration.zero : d, () => unawaited(_stop()));
  }

  Future<void> _stop() async {
    _expiry?.cancel();
    _expiry = null;
    if (!_streaming) return;
    _streaming = false;
    await _posSub?.cancel();
    _posSub = null;
    final uid = _uid;
    if (uid != null) {
      try {
        await _sessions.markLocationNotLive(uid);
      } catch (e) {
        debugPrint('markLocationNotLive failed: $e');
      }
    }
  }

  void unbind() {
    _shareSub?.cancel();
    _shareSub = null;
    _prefsSub?.cancel();
    _prefsSub = null;
    unawaited(_stop());
    _uid = null;
  }

  void dispose() {
    _shareSub?.cancel();
    _prefsSub?.cancel();
    _posSub?.cancel();
    _expiry?.cancel();
  }
}
