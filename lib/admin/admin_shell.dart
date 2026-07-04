import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/models/app_user.dart';
import '../core/services/messaging_service.dart';
import '../core/services/notification_service.dart';
import '../core/state/auth_controller.dart';
import '../core/widgets/theme_toggle_button.dart';
import 'screens/reports_screen.dart';
import 'screens/sites_screen.dart';
import 'screens/users_screen.dart';

/// Signed-in admin dashboard shell with a navigation rail. Stage 3 ships the
/// Sites section; Users (live map) and Reports arrive in Stage 7.
class AdminShell extends StatefulWidget {
  const AdminShell({super.key, required this.user});

  final AppUser user;

  @override
  State<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends State<AdminShell> {
  int _index = 0;

  static const _sections = <_Section>[
    _Section('Sites', Icons.map_outlined, Icons.map),
    _Section('Users', Icons.people_outline, Icons.people),
    _Section('Reports', Icons.bar_chart_outlined, Icons.bar_chart),
  ];

  @override
  void initState() {
    super.initState();
    // Register this admin's device for radius push alerts (Android build).
    if (!kIsWeb) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        NotificationService.requestPermission();
        context.read<MessagingService>().bind(widget.user.uid);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final extended = width > 1100;

    return Scaffold(
      appBar: AppBar(
        title: Text('GeoFens Admin • ${_sections[_index].label}'),
        actions: [
          const ThemeToggleButton(),
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout),
            onPressed: () => context.read<AuthController>().signOut(),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Row(
        children: [
          NavigationRail(
            extended: extended,
            selectedIndex: _index,
            onDestinationSelected: (i) => setState(() => _index = i),
            labelType: extended
                ? NavigationRailLabelType.none
                : NavigationRailLabelType.all,
            destinations: [
              for (final s in _sections)
                NavigationRailDestination(
                  icon: Icon(s.icon),
                  selectedIcon: Icon(s.selectedIcon),
                  label: Text(s.label),
                ),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  Widget _body() {
    switch (_index) {
      case 0:
        return SitesScreen(user: widget.user);
      case 1:
        return UsersScreen(watcherUid: widget.user.uid);
      default:
        return const ReportsScreen();
    }
  }
}

class _Section {
  const _Section(this.label, this.icon, this.selectedIcon);
  final String label;
  final IconData icon;
  final IconData selectedIcon;
}
