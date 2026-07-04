import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/auth/auth_gate.dart';
import '../core/theme/app_theme.dart';
import '../core/theme/theme_controller.dart';
import 'screens/shell/mobile_shell.dart';

/// Root widget of the Android employee app.
class MobileApp extends StatelessWidget {
  const MobileApp({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeController>();
    return MaterialApp(
      title: 'GeoFens',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: theme.themeMode,
      home: AuthGate(
        title: 'GeoFens',
        signedInBuilder: (context, user) => MobileShell(user: user),
      ),
    );
  }
}
