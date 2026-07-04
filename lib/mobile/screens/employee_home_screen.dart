import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/models/app_user.dart';
import '../../core/models/geofence.dart';
import '../../core/services/messaging_service.dart';
import '../../core/state/auth_controller.dart';
import '../../core/widgets/theme_toggle_button.dart';
import '../geofencing/tracking_permissions.dart';
import '../state/tracking_controller.dart';
import 'my_hours_screen.dart';

/// Employee home: current clock status, background-tracking setup, the list of
/// work sites, and a manual clock-in/out fallback.
class EmployeeHomeScreen extends StatefulWidget {
  const EmployeeHomeScreen({super.key, required this.user});

  final AppUser user;

  @override
  State<EmployeeHomeScreen> createState() => _EmployeeHomeScreenState();
}

class _EmployeeHomeScreenState extends State<EmployeeHomeScreen>
    with WidgetsBindingObserver {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Rebuild every second so the live "clocked in for" duration ticks.
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<TrackingController>().bind(widget.user.uid);
      context.read<MessagingService>().bind(widget.user.uid);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Re-check permissions when returning from system settings.
    if (state == AppLifecycleState.resumed && mounted) {
      context.read<TrackingController>().refreshPermission();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tracking = context.watch<TrackingController>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('GeoFens'),
        actions: [
          IconButton(
            tooltip: 'My hours',
            icon: const Icon(Icons.bar_chart),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => MyHoursScreen(user: widget.user),
              ),
            ),
          ),
          const ThemeToggleButton(),
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout),
            onPressed: () => context.read<AuthController>().signOut(),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _StatusCard(
                tracking: tracking,
                onClockOut: () => tracking.manualClockOut(),
              ),
              const SizedBox(height: 12),
              _PermissionCard(
                tracking: tracking,
                onEnable: _enableTracking,
              ),
              const SizedBox(height: 12),
              _SitesCard(tracking: tracking),
              if (tracking.error != null) ...[
                const SizedBox(height: 12),
                Text(
                  tracking.error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  // Staged permission flow with rationale, per Android's guidance.
  Future<void> _enableTracking() async {
    final c = context.read<TrackingController>();

    final ok = await _rationale(
      title: 'Use your location',
      body: 'GeoFens automatically clocks you in when you arrive at a work '
          'site and out when you leave. Your location is used only to detect '
          'these arrivals and departures.',
      cta: 'Continue',
    );
    if (ok != true || !mounted) return;
    await c.requestWhenInUse();
    if (!mounted) return;

    if (c.permission == TrackingPermission.foregroundOnly) {
      final ok2 = await _rationale(
        title: 'Allow all the time',
        body: 'To clock you in and out while the app is closed, Android needs '
            'location set to "Allow all the time". Next, please choose that '
            'option in the system dialog or settings.',
        cta: 'Choose setting',
      );
      if (ok2 != true || !mounted) return;
      await c.requestAlways();
      if (!mounted) return;
    }

    if (!c.notificationsGranted) {
      await c.requestNotifications();
      if (!mounted) return;
    }
    await c.requestBatteryExemption();
    if (!mounted) return;

    if (c.permission != TrackingPermission.background) {
      _snack('Background location is still off — enable "Allow all the time" '
          'in Settings for automatic tracking.');
    }
  }

  Future<bool?> _rationale({
    required String title,
    required String body,
    required String cta,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(cta),
          ),
        ],
      ),
    );
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.tracking, required this.onClockOut});

  final TrackingController tracking;
  final VoidCallback onClockOut;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final session = tracking.openSession;
    final clockedIn = session != null;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: clockedIn
                      ? scheme.primary
                      : scheme.surfaceContainerHighest,
                  child: Icon(
                    clockedIn ? Icons.work : Icons.work_off_outlined,
                    color:
                        clockedIn ? scheme.onPrimary : scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(clockedIn ? 'Clocked in' : 'Not clocked in',
                          style: Theme.of(context).textTheme.titleMedium),
                      Text(
                        clockedIn
                            ? 'At ${session.geofenceName}'
                            : 'You clock in automatically at a work site',
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (clockedIn) ...[
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Since ${DateFormat.jm().format(session.clockIn)}'),
                      Text(
                        _fmtDuration(session.durationAsOf(DateTime.now())),
                        style: Theme.of(context)
                            .textTheme
                            .headlineSmall
                            ?.copyWith(color: scheme.primary),
                      ),
                    ],
                  ),
                  OutlinedButton.icon(
                    onPressed: onClockOut,
                    icon: const Icon(Icons.logout),
                    label: const Text('Clock out'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PermissionCard extends StatelessWidget {
  const _PermissionCard({required this.tracking, required this.onEnable});

  final TrackingController tracking;
  final Future<void> Function() onEnable;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ok = tracking.permission == TrackingPermission.background;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(ok ? Icons.gpp_good : Icons.gpp_maybe,
                color: ok ? Colors.green : scheme.tertiary, size: 32),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(ok ? 'Automatic tracking on' : 'Automatic tracking off',
                      style: Theme.of(context).textTheme.titleMedium),
                  Text(
                    ok
                        ? 'You will be clocked in/out at work sites.'
                        : 'Enable background location for hands-free clock-in/out.',
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                  if (tracking.syncing)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: LinearProgressIndicator(),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (!ok)
              FilledButton(onPressed: onEnable, child: const Text('Enable')),
          ],
        ),
      ),
    );
  }
}

class _SitesCard extends StatelessWidget {
  const _SitesCard({required this.tracking});

  final TrackingController tracking;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sites = tracking.activeGeofences;
    final openId = tracking.openSession?.geofenceId;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Work sites', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              'Tap to clock in manually (a fallback if automatic tracking '
              "hasn't fired yet).",
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
            ),
            const SizedBox(height: 8),
            if (sites.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('No active sites yet. Ask your admin to add one.'),
              )
            else
              for (final g in sites) _siteTile(context, g, openId),
          ],
        ),
      ),
    );
  }

  Widget _siteTile(BuildContext context, Geofence g, String? openId) {
    final here = openId == g.id;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(backgroundColor: Color(g.color), radius: 12),
      title: Text(g.name),
      subtitle: Text('${g.radius.round()} m radius'),
      trailing: here
          ? Chip(
              label: const Text('Here'),
              backgroundColor: Theme.of(context).colorScheme.primaryContainer,
            )
          : TextButton(
              onPressed:
                  openId != null ? null : () => tracking.manualClockIn(g),
              child: const Text('Clock in'),
            ),
    );
  }
}

String _fmtDuration(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes % 60;
  final s = d.inSeconds % 60;
  if (h > 0) return '${h}h ${m}m';
  if (m > 0) return '${m}m ${s}s';
  return '${s}s';
}
