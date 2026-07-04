import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'admin/admin_app.dart';
import 'core/services/firebase_bootstrap.dart';
import 'core/services/geofence_repository.dart';
import 'core/services/live_share_repository.dart';
import 'core/services/messaging_service.dart';
import 'core/services/notification_service.dart';
import 'core/services/report_service.dart';
import 'core/services/user_location_repository.dart';
import 'core/services/user_repository.dart';
import 'core/state/auth_controller.dart';
import 'core/theme/theme_controller.dart';

/// Entrypoint for the **admin dashboard** (Person 1 — the watcher).
/// Web:     `flutter run -d chrome -t lib/main_admin.dart`
/// Android: `flutter build apk -t lib/main_admin.dart`
///
/// On Android it also receives FCM push alerts (radius enter/exit) and can
/// request on-demand live location from tracked users.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeFirebase();

  // FCM push alerts land on the watcher's phone (Android build only). On web
  // these are no-ops without extra service-worker setup, which we skip.
  if (!kIsWeb) {
    await NotificationService.init();
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
  }

  final themeController = ThemeController();
  await themeController.load();

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<ThemeController>.value(value: themeController),
        ChangeNotifierProvider<AuthController>(create: (_) => AuthController()),
        Provider<GeofenceRepository>(create: (_) => GeofenceRepository()),
        Provider<UserRepository>(create: (_) => UserRepository()),
        Provider<UserLocationRepository>(
            create: (_) => UserLocationRepository()),
        Provider<LiveShareRepository>(create: (_) => LiveShareRepository()),
        Provider<ReportService>(create: (_) => ReportService()),
        Provider<MessagingService>(create: (_) => MessagingService()),
      ],
      child: const AdminApp(),
    ),
  );
}
