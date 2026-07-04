import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import '../../../core/services/user_repository.dart';
import '../../../core/state/auth_controller.dart';
import '../../../core/theme/theme_controller.dart';
import '../../data/mock_store.dart';
import '../../geofencing/location_sharing_service.dart';
import '../../widgets/glass.dart';
import '../../widgets/ui_kit.dart';
import 'info_screens.dart';

/// App settings: theme, notifications, location, and info pages.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeController>();
    final store = context.watch<MockStore>();

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: AuroraBackground(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const MicroLabel('Appearance'),
            const SizedBox(height: 10),
            GlassCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Theme',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 10),
                  SegmentedButton<ThemeMode>(
                    segments: const [
                      ButtonSegment(
                          value: ThemeMode.light,
                          icon: Icon(Icons.light_mode_rounded),
                          label: Text('Light')),
                      ButtonSegment(
                          value: ThemeMode.dark,
                          icon: Icon(Icons.dark_mode_rounded),
                          label: Text('Dark')),
                      ButtonSegment(
                          value: ThemeMode.system,
                          icon: Icon(Icons.brightness_auto_rounded),
                          label: Text('Auto')),
                    ],
                    selected: {theme.themeMode},
                    onSelectionChanged: (s) => theme.setThemeMode(s.first),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            const MicroLabel('Notifications'),
            const SizedBox(height: 10),
            GlassCard(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Column(
                children: [
                  SwitchListTile(
                    title: const Text('Enable notifications'),
                    value: store.notificationsEnabled,
                    onChanged: store.setNotifications,
                  ),
                  SwitchListTile(
                    title: const Text('Entry / exit alerts'),
                    subtitle: const Text('Clock-in and clock-out confirmations'),
                    value: store.entryExitAlerts,
                    onChanged: store.notificationsEnabled
                        ? store.setEntryExitAlerts
                        : null,
                  ),
                  SwitchListTile(
                    title: const Text('Goal alerts'),
                    subtitle: const Text('When you reach a daily/weekly goal'),
                    value: store.goalAlerts,
                    onChanged:
                        store.notificationsEnabled ? store.setGoalAlerts : null,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            const MicroLabel('Location & device'),
            const SizedBox(height: 10),
            GlassCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  const _ShareLocationTile(),
                  const _Divider(),
                  _Tile(
                    icon: Icons.my_location_rounded,
                    title: 'Location permissions',
                    subtitle: 'Open system settings',
                    onTap: openAppSettings,
                  ),
                  const _Divider(),
                  _Tile(
                    icon: Icons.battery_charging_full_rounded,
                    title: 'Battery & reliability guide',
                    onTap: () => _push(context, const BatteryGuideScreen()),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            const MicroLabel('About'),
            const SizedBox(height: 10),
            GlassCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  _Tile(
                    icon: Icons.shield_outlined,
                    title: 'Privacy',
                    onTap: () => _push(context, const PrivacyScreen()),
                  ),
                  const _Divider(),
                  _Tile(
                    icon: Icons.info_outline_rounded,
                    title: 'About GeoFens',
                    onTap: () => _push(context, const AboutScreen()),
                  ),
                  const _Divider(),
                  _Tile(
                    icon: Icons.rate_review_outlined,
                    title: 'Send feedback',
                    onTap: () => _push(context, const FeedbackScreen()),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _push(BuildContext context, Widget screen) => Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => screen));
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.icon,
    required this.title,
    this.subtitle,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle!),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: onTap,
    );
  }
}

class _Divider extends StatelessWidget {
  const _Divider();
  @override
  Widget build(BuildContext context) =>
      const Divider(height: 1, indent: 56, endIndent: 12);
}

/// "Share my location" master switch (peer model). When on, the always-on
/// foreground service streams this user's live location to watchers — even when
/// the app is closed. When off, streaming stops and they're hidden from the
/// People map. Stored on the user profile as `shareLocation` (default on).
class _ShareLocationTile extends StatelessWidget {
  const _ShareLocationTile();

  @override
  Widget build(BuildContext context) {
    final uid = context.read<AuthController>().profile?.uid;
    final users = context.read<UserRepository>();
    if (uid == null) return const SizedBox.shrink();
    return StreamBuilder<Map<String, dynamic>>(
      stream: users.watchPrefs(uid),
      builder: (context, snap) {
        final enabled = snap.data?['shareLocation'] != false; // default true
        return SwitchListTile(
          secondary: Icon(Icons.share_location_rounded,
              color: Theme.of(context).colorScheme.primary),
          title: const Text('Share my location'),
          subtitle:
              const Text('Stream your live location, even when the app is closed'),
          value: enabled,
          onChanged: (v) => _toggle(context, users, uid, v),
        );
      },
    );
  }

  Future<void> _toggle(
    BuildContext context,
    UserRepository users,
    String uid,
    bool value,
  ) async {
    if (!value) {
      // Just record the choice — the background service reacts on its own: it
      // stops sharing your live location, but keeps running if it still needs to
      // track your attendance (and stops entirely if there's nothing to do).
      await users.savePrefs(uid, {'shareLocation': false});
      return;
    }

    // Turning on: get permissions first, then start the service.
    final ok = await LocationSharingService.requestPermissions();
    if (!ok) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Location permission is required to share your location.'),
        ));
      }
      return;
    }
    await users.savePrefs(uid, {'shareLocation': true});
    await LocationSharingService.enable();

    // For the app-closed case, "Allow all the time" is required — guide the
    // user to settings if they only granted while-in-use.
    if (!await LocationSharingService.hasAlwaysLocation() && context.mounted) {
      await _promptAlwaysLocation(context);
    }
  }

  Future<void> _promptAlwaysLocation(BuildContext context) async {
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Keep sharing when the app is closed'),
        content: const Text(
          'To let others see your location even when GeoFens is closed, set '
          'Location permission to "Allow all the time".\n\n'
          'Sharing still works while the app is open — this just makes it work '
          'in the background too.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Later'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Open settings'),
          ),
        ],
      ),
    );
    if (go == true) await openAppSettings();
  }
}
