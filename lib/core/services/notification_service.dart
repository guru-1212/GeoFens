import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Local notifications for clock-in/out confirmations and reminders.
///
/// Uses static state so it works identically from the UI isolate and the
/// background geofence isolate (each isolate initializes its own plugin).
class NotificationService {
  NotificationService._();

  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  static bool _initialized = false;

  static const String _channelId = 'clock_events';
  static const String _channelName = 'Clock events';
  static const String _channelDesc =
      'Clock-in and clock-out confirmations and reminders';

  static Future<void> init() async {
    if (_initialized) return;
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    await _plugin.initialize(
      settings: const InitializationSettings(android: androidInit),
    );
    await _plugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(
      const AndroidNotificationChannel(
        _channelId,
        _channelName,
        description: _channelDesc,
        importance: Importance.high,
      ),
    );
    _initialized = true;
  }

  /// Ask for the Android 13+ notification permission (idempotent).
  static Future<void> requestPermission() async {
    await init();
    await _plugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
  }

  static Future<void> show({
    required String title,
    required String body,
    int id = 0,
  }) async {
    await init();
    await _plugin.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          _channelName,
          channelDescription: _channelDesc,
          importance: Importance.high,
          priority: Priority.high,
        ),
      ),
    );
  }

  static Future<void> clockedIn(String siteName) => show(
        id: 100,
        title: 'Clocked in',
        body: 'You clocked in at $siteName.',
      );

  static Future<void> clockedOut(String siteName) => show(
        id: 101,
        title: 'Clocked out',
        body: 'You clocked out of $siteName.',
      );
}
