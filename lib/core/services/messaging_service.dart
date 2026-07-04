import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import '../../firebase_options.dart';
import 'notification_service.dart';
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
  final n = message.notification;
  if (n != null) {
    await NotificationService.show(
      id: 200,
      title: n.title ?? 'GeoFens',
      body: n.body ?? '',
    );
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
