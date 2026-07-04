import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../geofencing/tracking_permissions.dart';
import '../state/tracking_controller.dart';
import 'glass.dart';

/// Home card that shows background-tracking status and drives the staged
/// location-permission flow (rationale → when-in-use → all-the-time →
/// notifications → battery exemption).
class TrackingCard extends StatefulWidget {
  const TrackingCard({super.key});

  @override
  State<TrackingCard> createState() => _TrackingCardState();
}

class _TrackingCardState extends State<TrackingCard> {
  @override
  Widget build(BuildContext context) {
    final t = context.watch<TrackingController>();
    final scheme = Theme.of(context).colorScheme;
    final on = t.permission == TrackingPermission.background;

    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                on ? Icons.gpp_good_rounded : Icons.gpp_maybe_rounded,
                color: on ? const Color(0xFF00C853) : scheme.tertiary,
                size: 30,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      on ? 'Automatic tracking on' : 'Automatic tracking off',
                      style: Theme.of(context)
                          .textTheme
                          .titleSmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      on
                          ? "You'll be clocked in and out at your places automatically."
                          : 'Enable background location for hands-free clock-in/out.',
                      style: TextStyle(
                          color: scheme.onSurfaceVariant, fontSize: 12.5),
                    ),
                  ],
                ),
              ),
              if (!on) ...[
                const SizedBox(width: 8),
                FilledButton(onPressed: _enable, child: const Text('Enable')),
              ],
            ],
          ),
          if (t.syncing)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: LinearProgressIndicator(),
            ),
          if (t.error != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(t.error!,
                  style: TextStyle(color: scheme.error, fontSize: 12)),
            ),
        ],
      ),
    );
  }

  // Staged permission flow, per Android's background-location guidance.
  Future<void> _enable() async {
    final c = context.read<TrackingController>();

    final ok = await _rationale(
      title: 'Use your location',
      body: 'GeoFens automatically clocks you in when you arrive at a place and '
          'out when you leave. Your location is used only to detect these '
          'arrivals and departures.',
      cta: 'Continue',
    );
    if (ok != true || !mounted) return;
    await c.requestWhenInUse();
    if (!mounted) return;

    if (c.permission == TrackingPermission.foregroundOnly) {
      final ok2 = await _rationale(
        title: 'Allow all the time',
        body: 'To clock you in and out while the app is closed, Android needs '
            'location set to "Allow all the time". Please choose that option '
            'next.',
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
              child: const Text('Not now')),
          FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true), child: Text(cta)),
        ],
      ),
    );
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }
}
