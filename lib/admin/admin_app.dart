import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/auth/auth_gate.dart';
import '../core/theme/app_theme.dart';
import '../core/theme/theme_controller.dart';
import 'admin_shell.dart';

/// Root widget of the admin web dashboard.
class AdminApp extends StatelessWidget {
  const AdminApp({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeController>();
    return MaterialApp(
      title: 'GeoFens Admin',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: theme.themeMode,
      home: AuthGate(
        title: 'GeoFens Admin',
        requireAdmin: true,
        signedInBuilder: (context, user) => AdminShell(user: user),
      ),
    );
  }
}
