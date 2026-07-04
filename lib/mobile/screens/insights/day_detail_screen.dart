import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/format.dart';
import '../../data/location_category.dart';
import '../../data/mock_store.dart';
import '../../widgets/glass.dart';
import '../../widgets/ui_kit.dart';
import 'session_detail_screen.dart';

/// Everything logged on a single day (opened from the calendar).
class DayDetailScreen extends StatelessWidget {
  const DayDetailScreen({super.key, required this.day});

  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final store = context.read<MockStore>();
    final sessions = store.sessionsForDay(day);
    final total = sessions.fold(
        Duration.zero, (a, s) => a + s.durationAsOf(store.now));
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: Text(fmtDayLong(day))),
      body: AuroraBackground(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                Expanded(
                    child: StatTile(
                        label: 'Total', value: fmtDur(total), icon: Icons.timer_outlined)),
                const SizedBox(width: 10),
                Expanded(
                    child: StatTile(
                        label: 'Sessions',
                        value: '${sessions.length}',
                        icon: Icons.list_alt_rounded,
                        color: const Color(0xFF7C4DFF))),
              ],
            ),
            const SizedBox(height: 14),
            if (sessions.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 40),
                child: EmptyState(
                  icon: Icons.nightlight_round,
                  title: 'No visits',
                  message: 'Nothing was tracked on this day.',
                ),
              )
            else
              for (final s in sessions)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: GlassCard(
                    padding: const EdgeInsets.all(14),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => SessionDetailScreen(session: s))),
                    child: Row(
                      children: [
                        CategoryAvatar(
                          icon: store.locationById(s.geofenceId)?.category.icon ??
                              Icons.place_rounded,
                          color: Color(
                              store.locationById(s.geofenceId)?.color ?? 0xFF2962FF),
                          size: 42,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(s.geofenceName,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700)),
                              Text(
                                '${fmtTime(s.clockIn)} → '
                                '${s.clockOut == null ? 'now' : fmtTime(s.clockOut!)}',
                                style: TextStyle(
                                    color: scheme.onSurfaceVariant, fontSize: 12.5),
                              ),
                            ],
                          ),
                        ),
                        Text(fmtDur(s.durationAsOf(store.now)),
                            style: TextStyle(
                                color: scheme.primary,
                                fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}
