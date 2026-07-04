import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/models/work_session.dart';
import '../../data/format.dart';
import '../../data/location_category.dart';
import '../../data/mock_store.dart';
import '../../widgets/glass.dart';
import '../../widgets/ui_kit.dart';
import 'session_detail_screen.dart';

/// Chronological session history, grouped by day.
class HistoryTab extends StatelessWidget {
  const HistoryTab({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<MockStore>();
    final sessions = store.allSessions.take(80).toList();

    // Group by day (already newest-first).
    final groups = <DateTime, List<WorkSession>>{};
    for (final s in sessions) {
      final key = DateTime(s.clockIn.year, s.clockIn.month, s.clockIn.day);
      groups.putIfAbsent(key, () => []).add(s);
    }

    if (groups.isEmpty) {
      return const EmptyState(
        icon: Icons.history_rounded,
        title: 'No sessions yet',
        message: 'Your tracked visits will appear here.',
      );
    }

    final days = groups.keys.toList();
    final today = DateTime(store.now.year, store.now.month, store.now.day);

    return RefreshIndicator(
      onRefresh: () => store.refresh(),
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 108),
        itemCount: days.length,
        itemBuilder: (context, i) {
        final day = days[i];
        final items = groups[day]!;
        final total = items.fold(
            Duration.zero, (a, s) => a + s.durationAsOf(store.now));
        final diff = today.difference(day).inDays;
        final label = diff == 0
            ? 'Today'
            : diff == 1
                ? 'Yesterday'
                : fmtDayLong(day);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
              child: Row(
                children: [
                  Expanded(child: MicroLabel(label)),
                  Text(fmtDur(total),
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.primary,
                          fontWeight: FontWeight.w700,
                          fontSize: 12)),
                ],
              ),
            ),
            for (final s in items)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _SessionRow(session: s),
              ),
          ],
        );
      },
        ),
    );
  }
}

class _SessionRow extends StatelessWidget {
  const _SessionRow({required this.session});
  final WorkSession session;

  @override
  Widget build(BuildContext context) {
    final store = context.read<MockStore>();
    final loc = store.locationById(session.geofenceId);
    final color = Color(loc?.color ?? 0xFF2962FF);
    final scheme = Theme.of(context).colorScheme;

    return GlassCard(
      padding: const EdgeInsets.all(13),
      onTap: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => SessionDetailScreen(session: session))),
      child: Row(
        children: [
          CategoryAvatar(
              icon: loc?.category.icon ?? Icons.place_rounded,
              color: color,
              size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(session.geofenceName,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                Text(
                  '${fmtTime(session.clockIn)} → '
                  '${session.clockOut == null ? 'now' : fmtTime(session.clockOut!)}'
                  ' · ${session.source}',
                  style:
                      TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
                ),
              ],
            ),
          ),
          Text(fmtDur(session.durationAsOf(store.now)),
              style: TextStyle(
                  color: scheme.primary, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}
