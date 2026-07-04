import 'dart:async';

import 'package:battery_plus/battery_plus.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../../firebase_options.dart';
import 'notification_service.dart';
import 'session_repository.dart';
import 'user_repository.dart';

/// Top-level FCM background handler (data/notification messages while the app is
/// backgrounded or terminated). Must be a top-level function.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  if (Firebase.apps.isEmpty) {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  }

  // Live-refresh wake (Feature 1): the watcher opened the live map or tapped
  // Refresh. Push one fresh GPS fix so a backgrounded/terminated app still
  // answers, then stop — no user-facing notification for this silent ping.
  if (message.data['kind'] == 'live_refresh') {
    await publishFreshLiveFix();
    return;
  }

  final n = message.notification;
  if (n != null) {
    await NotificationService.show(
      id: 200,
      title: n.title ?? 'GeoFens',
      body: n.body ?? '',
    );
  }
}

/// Grabs ONE GPS fix and publishes it to `userLocations/{uid}` so a watcher's
/// Refresh lands even when this app has no UI running (background/terminated
/// isolate). Best-effort: silently returns if Firebase/auth/location aren't
/// available. The write is authenticated as the signed-in user, which the
/// `userLocations/{uid}` rule (writable only by self) requires.
@pragma('vm:entry-point')
Future<void> publishFreshLiveFix() async {
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    }

    // Auth restores from disk shortly after init; give it a moment if the
    // currentUser isn't populated yet in this fresh isolate.
    final user = FirebaseAuth.instance.currentUser ??
        await FirebaseAuth.instance
            .authStateChanges()
            .firstWhere((u) => u != null)
            .timeout(const Duration(seconds: 4), onTimeout: () => null);
    if (user == null) return;

    if (!await Geolocator.isLocationServiceEnabled()) return;
    final perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied ||
        perm == LocationPermission.deniedForever) {
      return;
    }

    // Prefer a fresh high-accuracy fix; fall back to last-known if GPS is slow
    // to respond from the background (common right after a cold wake).
    Position? p;
    try {
      p = await Geolocator.getCurrentPosition(
        locationSettings:
            const LocationSettings(accuracy: LocationAccuracy.high),
      ).timeout(const Duration(seconds: 15));
    } catch (_) {
      p = await Geolocator.getLastKnownPosition();
    }
    if (p == null) return;

    int? battery;
    try {
      battery = await Battery().batteryLevel;
    } catch (_) {/* battery unavailable — omit it */}

    await SessionRepository().updateLiveLocation(
      uid: user.uid,
      lat: p.latitude,
      lng: p.longitude,
      speed: p.speed.isNaN ? null : p.speed,
      heading: p.heading.isNaN ? null : p.heading,
      battery: battery,
    );
  } catch (e) {
    debugPrint('live-refresh wake fix failed: $e');
  }
}

/// Registers the device's FCM token against the signed-in user (for admin
/// broadcasts / reminders) and surfaces foreground pushes as local
/// notifications. Cloud Functions that send pushes are a Blaze-plan add-on;
/// token storage works on the free plan today.
class MessagingService {
  MessagingService({UserRepository? userRepository})
      : _users = userRepository ?? UserRepository();

  final UserRepository _users;
  final FirebaseMessaging _messaging = FirebaseMessaging.instance;
  StreamSubscription<String>? _tokenSub;
  StreamSubscription<RemoteMessage>? _msgSub;
  String? _uid;

  Future<void> bind(String uid) async {
    if (_uid == uid) return;
    _uid = uid;

    await _messaging.requestPermission();
    try {
      final token = await _messaging.getToken();
      if (token != null) await _users.updateFcmToken(uid, token);
    } catch (e) {
      debugPrint('FCM getToken failed: $e');
    }

    await _tokenSub?.cancel();
    _tokenSub = _messaging.onTokenRefresh.listen((t) {
      final current = _uid;
      if (current != null) _users.updateFcmToken(current, t);
    });

    await _msgSub?.cancel();
    _msgSub = FirebaseMessaging.onMessage.listen((message) {
      // A live-refresh wake that arrives in the foreground is already handled by
      // the in-app LiveShareService listener (it streams while the app is open),
      // so we don't double-fetch here — just surface any real notification.
      if (message.data['kind'] == 'live_refresh') return;
      final n = message.notification;
      if (n != null) {
        NotificationService.show(
          id: 201,
          title: n.title ?? 'GeoFens',
          body: n.body ?? '',
        );
      }
    });
  }

  void dispose() {
    _tokenSub?.cancel();
    _msgSub?.cancel();
  }
}
