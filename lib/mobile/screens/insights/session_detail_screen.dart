import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../../../core/models/work_session.dart';
import '../../data/format.dart';
import '../../data/location_category.dart';
import '../../data/mock_store.dart';
import '../../data/user_location.dart';
import '../../widgets/glass.dart';
import '../../widgets/ui_kit.dart';

/// Full detail for one session, with a mini map of the site.
class SessionDetailScreen extends StatelessWidget {
  const SessionDetailScreen({super.key, required this.session});

  final WorkSession session;

  @override
  Widget build(BuildContext context) {
    final store = context.read<MockStore>();
    final UserLocation? loc = store.locationById(session.geofenceId);
    final color = loc == null ? const Color(0xFF2962FF) : Color(loc.color);
    final dur = session.durationAsOf(store.now);

    return Scaffold(
      appBar: AppBar(title: const Text('Session')),
      body: AuroraBackground(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            GlassCard(
              child: Row(
                children: [
                  CategoryAvatar(
                    icon: loc?.category.icon ?? Icons.place_rounded,
                    color: color,
                    size: 52,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(session.geofenceName,
                            style: Theme.of(context)
                                .textTheme
                                .titleLarge
                                ?.copyWith(fontWeight: FontWeight.w700)),
                        Text(fmtDayLong(session.clockIn),
                            style: TextStyle(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant)),
                      ],
                    ),
                  ),
                  StatusPill(
                    label: session.isOpen ? 'Open' : session.source,
                    color: session.isOpen
                        ? const Color(0xFF00C853)
                        : Theme.of(context).colorScheme.primary,
                    live: session.isOpen,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                    child: StatTile(
                        label: 'Clock in',
                        value: fmtTime(session.clockIn),
                        icon: Icons.login_rounded,
                        color: const Color(0xFF00C853))),
                const SizedBox(width: 10),
                Expanded(
                    child: StatTile(
                        label: 'Clock out',
                        value: session.clockOut == null
                            ? '—'
                            : fmtTime(session.clockOut!),
                        icon: Icons.logout_rounded,
                        color: const Color(0xFFFF6D00))),
              ],
            ),
            const SizedBox(height: 10),
            StatTile(
                label: 'Total worked',
                value: fmtDur(dur),
                icon: Icons.timer_outlined),
            const SizedBox(height: 12),
            if (loc != null)
              GlassCard(
                padding: const EdgeInsets.all(6),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: SizedBox(
                    height: 180,
                    child: FlutterMap(
                      options: MapOptions(
                        initialCenter: LatLng(loc.lat, loc.lng),
                        initialZoom: 15,
                        interactionOptions: const InteractionOptions(
                            flags: InteractiveFlag.none),
                      ),
                      children: [
                        TileLayer(
                          urlTemplate:
                              'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                          userAgentPackageName: 'com.inspireinfosol.geofens',
                        ),
                        CircleLayer(circles: [
                          CircleMarker(
                            point: LatLng(loc.lat, loc.lng),
                            radius: loc.radius,
                            useRadiusInMeter: true,
                            color: color.withValues(alpha: 0.18),
                            borderColor: color,
                            borderStrokeWidth: 2,
                          ),
                        ]),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
