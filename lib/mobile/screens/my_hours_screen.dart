import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/models/app_user.dart';
import '../../core/models/work_session.dart';
import '../../core/services/report_service.dart';
import '../../core/util/date_util.dart';

/// Employee report: hours worked today / this week / this month, plus a
/// daily/weekly/monthly breakdown and recent session history.
class MyHoursScreen extends StatefulWidget {
  const MyHoursScreen({super.key, required this.user});

  final AppUser user;

  @override
  State<MyHoursScreen> createState() => _MyHoursScreenState();
}

enum _Grouping { daily, weekly, monthly }

class _MyHoursScreenState extends State<MyHoursScreen> {
  _Grouping _grouping = _Grouping.daily;
  late Future<List<WorkSession>> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<List<WorkSession>> _load() {
    final now = DateTime.now();
    // Fetch ~3 months back; enough for the monthly view without huge reads.
    final from = DateTime(now.year, now.month - 2, 1);
    return context
        .read<ReportService>()
        .sessionsInRange(uid: widget.user.uid, from: from, to: now);
  }

  Future<void> _refresh() async {
    setState(() => _future = _load());
    await _future;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('My hours')),
      body: FutureBuilder<List<WorkSession>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return _ErrorRetry(error: '${snap.error}', onRetry: _refresh);
          }
          final sessions = snap.data ?? const <WorkSession>[];
          return RefreshIndicator(
            onRefresh: _refresh,
            child: _buildBody(sessions),
          );
        },
      ),
    );
  }

  Widget _buildBody(List<WorkSession> sessions) {
    final now = DateTime.now();
    final todayKey = dateKey(now);
    final thisWeek = weekKey(now);
    final thisMonth = monthKey(now);

    Duration totalFor(String Function(DateTime) keyOf, String key) =>
        sessions
            .where((s) => keyOf(s.clockIn) == key)
            .fold(Duration.zero, (a, s) => a + s.durationAsOf(now));

    final summaries = switch (_grouping) {
      _Grouping.daily => ReportService.byDay(sessions, now),
      _Grouping.weekly => ReportService.byWeek(sessions, now),
      _Grouping.monthly => ReportService.byMonth(sessions, now),
    };

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            Expanded(
              child: _StatTile(
                  label: 'Today', value: totalFor(dateKey, todayKey)),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _StatTile(
                  label: 'This week', value: totalFor(weekKey, thisWeek)),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _StatTile(
                  label: 'This month', value: totalFor(monthKey, thisMonth)),
            ),
          ],
        ),
        const SizedBox(height: 16),
        SegmentedButton<_Grouping>(
          segments: const [
            ButtonSegment(value: _Grouping.daily, label: Text('Daily')),
            ButtonSegment(value: _Grouping.weekly, label: Text('Weekly')),
            ButtonSegment(value: _Grouping.monthly, label: Text('Monthly')),
          ],
          selected: {_grouping},
          onSelectionChanged: (s) => setState(() => _grouping = s.first),
        ),
        const SizedBox(height: 8),
        if (summaries.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 32),
            child: Center(
                child: Text('No tracked time yet — visit a work site!')),
          )
        else
          for (final p in summaries) _PeriodCard(summary: p),
      ],
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({required this.label, required this.value});

  final String label;
  final Duration value;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: TextStyle(
                    fontSize: 12, color: scheme.onSurfaceVariant)),
            const SizedBox(height: 4),
            Text(
              formatHours(value),
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(color: scheme.primary),
            ),
          ],
        ),
      ),
    );
  }
}

class _PeriodCard extends StatelessWidget {
  const _PeriodCard({required this.summary});

  final PeriodSummary summary;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(prettyPeriod(summary.key),
                    style: Theme.of(context).textTheme.titleSmall),
                Text(
                  formatHours(summary.total),
                  style: Theme.of(context)
                      .textTheme
                      .titleSmall
                      ?.copyWith(color: scheme.primary),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorRetry extends StatelessWidget {
  const _ErrorRetry({required this.error, required this.onRetry});

  final String error;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Could not load your hours.\n$error',
                textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}

/// `7h 25m` style formatting (used across report UIs).
String formatHours(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes % 60;
  if (h == 0 && m == 0) return '0m';
  if (h == 0) return '${m}m';
  return '${h}h ${m}m';
}

/// Renders a period key (`2026-07-04`, `2026-W27`, `2026-07`) human-friendly.
String prettyPeriod(String key) {
  if (key.contains('-W')) {
    return 'Week ${key.split('-W').last}, ${key.split('-').first}';
  }
  final parts = key.split('-');
  if (parts.length == 3) {
    final d = DateTime.tryParse(key);
    return d == null ? key : DateFormat.MMMEd().format(d);
  }
  if (parts.length == 2) {
    final d = DateTime.tryParse('$key-01');
    return d == null ? key : DateFormat.yMMMM().format(d);
  }
  return key;
}
