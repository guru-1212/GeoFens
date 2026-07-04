import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'core/services/firebase_bootstrap.dart';
import 'core/services/geofence_repository.dart';
import 'core/services/goal_repository.dart';
import 'core/services/live_share_repository.dart';
import 'core/services/messaging_service.dart';
import 'core/services/notification_service.dart';
import 'core/services/report_service.dart';
import 'core/services/session_repository.dart';
import 'core/services/share_repository.dart';
import 'core/services/user_location_repository.dart';
import 'core/services/user_repository.dart';
import 'core/services/watch_zone_repository.dart';
import 'core/state/auth_controller.dart';
import 'core/theme/theme_controller.dart';
import 'mobile/data/mock_store.dart';
import 'mobile/geofencing/live_share_service.dart';
import 'mobile/geofencing/location_sharing_service.dart';
import 'mobile/mobile_app.dart';
import 'mobile/state/tracking_controller.dart';

/// Entrypoint for the **Android employee app**.
/// Run with: `flutter run -t lib/main.dart`
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeFirebase();

  // Local notifications (clock-in/out confirmations) + FCM background handler.
  await NotificationService.init();
  FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

  // Always-on location sharing foreground service (streams to watchers even
  // when the app is swiped away / rebooted). Wired here; started once the
  // signed-in user has sharing enabled.
  await LocationSharingService.init();

  final themeController = ThemeController();
  await themeController.load();

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<ThemeController>.value(value: themeController),
        ChangeNotifierProvider<AuthController>(create: (_) => AuthController()),
        Provider<SessionRepository>(create: (_) => SessionRepository()),
        Provider<GeofenceRepository>(create: (_) => GeofenceRepository()),
        Provider<ReportService>(create: (_) => ReportService()),
        Provider<UserRepository>(create: (_) => UserRepository()),
        Provider<UserLocationRepository>(
            create: (_) => UserLocationRepository()),
        Provider<ShareRepository>(create: (_) => ShareRepository()),
        Provider<WatchZoneRepository>(create: (_) => WatchZoneRepository()),
        Provider<GoalRepository>(create: (_) => GoalRepository()),
        Provider<MessagingService>(create: (_) => MessagingService()),
        Provider<LiveShareRepository>(create: (_) => LiveShareRepository()),
        Provider<LiveShareService>(
          create: (ctx) => LiveShareService(
            liveShare: ctx.read<LiveShareRepository>(),
            sessions: ctx.read<SessionRepository>(),
            users: ctx.read<UserRepository>(),
          ),
          dispose: (_, s) => s.dispose(),
        ),
        ChangeNotifierProvider<TrackingController>(
          create: (ctx) => TrackingController(
            sessions: ctx.read<SessionRepository>(),
            geofences: ctx.read<GeofenceRepository>(),
            watchZones: ctx.read<WatchZoneRepository>(),
          ),
        ),
        // Production data source for the employee UI. Screens read through the
        // MockStore type; LiveStore streams the real Firestore data. Bound to a
        // uid by MobileShell once the user is known.
        ChangeNotifierProvider<MockStore>(
          create: (ctx) => LiveStore(
            geofences: ctx.read<GeofenceRepository>(),
            report: ctx.read<ReportService>(),
            sessions: ctx.read<SessionRepository>(),
            goals: ctx.read<GoalRepository>(),
            users: ctx.read<UserRepository>(),
          ),
        ),
      ],
      child: const MobileApp(),
    ),
  );
}
