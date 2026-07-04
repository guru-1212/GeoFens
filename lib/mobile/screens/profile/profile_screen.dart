import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/models/app_user.dart';
import '../../../core/state/auth_controller.dart';
import '../../data/mock_store.dart';
import '../../widgets/glass.dart';
import '../../widgets/ui_kit.dart';
import '../goals/goals_screen.dart';
import '../live/live_activity_screen.dart';
import '../notifications/notifications_screen.dart';
import '../reports/reports_screen.dart';
import '../settings/settings_screen.dart';

/// Profile hub: identity, editable details, quick links and account actions.
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key, required this.user, this.onGoToTab});

  final AppUser user;
  final ValueChanged<int>? onGoToTab;

  void _push(BuildContext context, Widget screen) => Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    final store = context.watch<MockStore>();
    final scheme = Theme.of(context).colorScheme;
    final name = user.name.isEmpty ? 'Employee' : user.name;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 108),
      children: [
        // Identity header.
        GlassCard(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              Stack(
                children: [
                  Container(
                    width: 88,
                    height: 88,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const LinearGradient(
                          colors: [Color(0xFF2962FF), Color(0xFF7C4DFF)]),
                      boxShadow: [
                        BoxShadow(
                            color: scheme.primary.withValues(alpha: 0.4),
                            blurRadius: 18,
                            offset: const Offset(0, 8)),
                      ],
                    ),
                    alignment: Alignment.center,
                    child: Text(name[0].toUpperCase(),
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 34,
                            fontWeight: FontWeight.w800)),
                  ),
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: scheme.surface,
                        shape: BoxShape.circle,
                        border: Border.all(color: scheme.primary, width: 1.5),
                      ),
                      child: Icon(Icons.camera_alt_rounded,
                          size: 15, color: scheme.primary),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(name,
                  style: Theme.of(context)
                      .textTheme
                      .titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 2),
              Text(user.email,
                  style: TextStyle(color: scheme.onSurfaceVariant)),
              const SizedBox(height: 12),
              StatusPill(
                label: user.isAdmin ? 'Administrator' : 'Employee',
                color: scheme.primary,
                icon: Icons.verified_user_rounded,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        // Editable details.
        GlassCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              _row(context, Icons.phone_rounded, 'Phone', store.phone),
              _divider(),
              _row(context, Icons.public_rounded, 'Timezone', store.timezone),
              _divider(),
              _row(context, Icons.flag_rounded, 'Weekly hours goal',
                  '${store.weeklyGoalHours} h'),
              _divider(),
              _row(context, Icons.translate_rounded, 'Language', store.language),
              _divider(),
              ListTile(
                leading: Icon(Icons.edit_rounded, color: scheme.primary),
                title: const Text('Edit details'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => _editDetails(context, store),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        // Quick links.
        GlassCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              _link(context, Icons.place_rounded, 'My locations',
                  () => onGoToTab?.call(1)),
              _divider(),
              _link(context, Icons.insights_rounded, 'Insights & reports',
                  () => onGoToTab?.call(3)),
              _divider(),
              _link(context, Icons.flag_circle_rounded, 'Goals',
                  () => _push(context, const GoalsScreen())),
              _divider(),
              _link(context, Icons.picture_as_pdf_rounded, 'Reports & export',
                  () => _push(context, const ReportsScreen())),
              _divider(),
              _link(context, Icons.sensors_rounded, 'Live activity',
                  () => _push(context, const LiveActivityScreen())),
              _divider(),
              _link(context, Icons.notifications_rounded, 'Notifications',
                  () => _push(context, const NotificationsScreen())),
            ],
          ),
        ),
        const SizedBox(height: 12),
        GlassCard(
          padding: EdgeInsets.zero,
          child: _link(context, Icons.settings_rounded, 'Settings',
              () => _push(context, const SettingsScreen())),
        ),
        const SizedBox(height: 12),
        // Account.
        GlassCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.logout_rounded, color: Color(0xFFE8A012)),
                title: const Text('Log out'),
                onTap: () => context.read<AuthController>().signOut(),
              ),
              _divider(),
              ListTile(
                leading: Icon(Icons.delete_forever_rounded, color: scheme.error),
                title: Text('Delete account',
                    style: TextStyle(color: scheme.error)),
                onTap: () => _confirmDelete(context),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Center(
          child: Text('GeoFens · v1.0.0',
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)),
        ),
      ],
    );
  }

  Widget _row(BuildContext context, IconData icon, String label, String value) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      leading: Icon(icon, color: scheme.primary),
      title: Text(label, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5)),
      subtitle: Text(value,
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5)),
    );
  }

  Widget _link(
          BuildContext context, IconData icon, String title, VoidCallback onTap) =>
      ListTile(
        leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
        title: Text(title),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: onTap,
      );

  Widget _divider() =>
      const Divider(height: 1, indent: 56, endIndent: 12);

  Future<void> _editDetails(BuildContext context, MockStore store) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _EditDetailsSheet(store: store),
    );
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final scheme = Theme.of(context).colorScheme;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete account?'),
        content: const Text(
            'This permanently removes your profile, places and history. '
            'This cannot be undone.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: scheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      context.read<AuthController>().signOut();
    }
  }
}

/// Edit-details bottom sheet that owns its controllers (disposed with the
/// widget) and scrolls so the keyboard never overflows it.
class _EditDetailsSheet extends StatefulWidget {
  const _EditDetailsSheet({required this.store});

  final MockStore store;

  @override
  State<_EditDetailsSheet> createState() => _EditDetailsSheetState();
}

class _EditDetailsSheetState extends State<_EditDetailsSheet> {
  late final TextEditingController _phone =
      TextEditingController(text: widget.store.phone);
  late final TextEditingController _tz =
      TextEditingController(text: widget.store.timezone);
  late double _goal = widget.store.weeklyGoalHours.toDouble();
  late String _lang = widget.store.language;

  static const _langs = ['English', 'हिन्दी', 'ಕನ್ನಡ', 'தமிழ்', 'తెలుగు'];

  @override
  void dispose() {
    _phone.dispose();
    _tz.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, 4, 20, MediaQuery.of(context).viewInsets.bottom + 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Edit details',
                style: Theme.of(context)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 16),
            TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                  labelText: 'Phone', prefixIcon: Icon(Icons.phone_rounded)),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _tz,
              decoration: const InputDecoration(
                  labelText: 'Timezone',
                  prefixIcon: Icon(Icons.public_rounded)),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Text('Weekly goal', style: Theme.of(context).textTheme.labelLarge),
                const Spacer(),
                Text('${_goal.round()} h',
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                        fontWeight: FontWeight.w700)),
              ],
            ),
            Slider(
              value: _goal,
              min: 5,
              max: 60,
              divisions: 55,
              label: '${_goal.round()} h',
              onChanged: (v) => setState(() => _goal = v),
            ),
            const SizedBox(height: 8),
            Text('Language', style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final l in _langs)
                  ChoiceChip(
                    selected: _lang == l,
                    label: Text(l),
                    onSelected: (_) => setState(() => _lang = l),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () {
                  widget.store.updateProfile(
                    phone: _phone.text.trim(),
                    timezone: _tz.text.trim(),
                    weeklyGoalHours: _goal.round(),
                    language: _lang,
                  );
                  Navigator.pop(context);
                },
                child: const Text('Save'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
