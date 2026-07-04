import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/models/app_user.dart';
import '../../core/models/work_session.dart';
import '../../core/services/report_service.dart';
import '../../core/services/user_repository.dart';
import '../../core/util/date_util.dart';

/// Admin attendance reports: total time per user per site, grouped
/// daily / weekly / monthly, over a selectable date range. CSV export copies
/// to the clipboard.
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

enum _Grouping { daily, weekly, monthly }

enum _Range { thisWeek, thisMonth, last30, last90 }

class _ReportsScreenState extends State<ReportsScreen> {
  _Grouping _grouping = _Grouping.daily;
  _Range _range = _Range.last30;

  late Future<(List<WorkSession>, List<AppUser>)> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  (DateTime, DateTime) _bounds() {
    final now = DateTime.now();
    switch (_range) {
      case _Range.thisWeek:
        final monday = now.subtract(Duration(days: (now.weekday + 6) % 7));
        return (DateTime(monday.year, monday.month, monday.day), now);
      case _Range.thisMonth:
        return (DateTime(now.year, now.month, 1), now);
      case _Range.last30:
        return (now.subtract(const Duration(days: 30)), now);
      case _Range.last90:
        return (now.subtract(const Duration(days: 90)), now);
    }
  }

  Future<(List<WorkSession>, List<AppUser>)> _load() async {
    final (from, to) = _bounds();
    // Read providers before any await (avoids using context across async gaps).
    final reports = context.read<ReportService>();
    final userRepo = context.read<UserRepository>();
    final sessions = await reports.sessionsInRangeAllUsers(from: from, to: to);
    final users = await userRepo.watchAllUsers().first;
    return (sessions, users);
  }

  void _reload() => setState(() => _future = _load());

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<(List<WorkSession>, List<AppUser>)>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Failed to load report: ${snap.error}'),
                const SizedBox(height: 12),
                FilledButton(onPressed: _reload, child: const Text('Retry')),
              ],
            ),
          );
        }
        final (sessions, users) = snap.data!;
        return _buildReport(sessions, users);
      },
    );
  }

  Widget _buildReport(List<WorkSession> sessions, List<AppUser> users) {
    final now = DateTime.now();
    final nameOf = {for (final u in users) u.uid: u.name};

    final keyOf = switch (_grouping) {
      _Grouping.daily => dateKey,
      _Grouping.weekly => weekKey,
      _Grouping.monthly => monthKey,
    };

    // period -> uid -> site -> duration
    final table = <String, Map<String, Map<String, Duration>>>{};
    for (final s in sessions) {
      final period = keyOf(s.clockIn);
      final perUser = table.putIfAbsent(period, () => {});
      final perSite = perUser.putIfAbsent(s.uid, () => {});
      perSite[s.geofenceName] =
          (perSite[s.geofenceName] ?? Duration.zero) + s.durationAsOf(now);
    }
    final periods = table.keys.toList()..sort((a, b) => b.compareTo(a));

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SegmentedButton<_Range>(
              segments: const [
                ButtonSegment(value: _Range.thisWeek, label: Text('This week')),
                ButtonSegment(
                    value: _Range.thisMonth, label: Text('This month')),
                ButtonSegment(value: _Range.last30, label: Text('30 days')),
                ButtonSegment(value: _Range.last90, label: Text('90 days')),
              ],
              selected: {_range},
              onSelectionChanged: (s) {
                _range = s.first;
                _reload();
              },
            ),
            SegmentedButton<_Grouping>(
              segments: const [
                ButtonSegment(value: _Grouping.daily, label: Text('Daily')),
                ButtonSegment(value: _Grouping.weekly, label: Text('Weekly')),
                ButtonSegment(
                    value: _Grouping.monthly, label: Text('Monthly')),
              ],
              selected: {_grouping},
              onSelectionChanged: (s) => setState(() => _grouping = s.first),
            ),
            OutlinedButton.icon(
              onPressed: sessions.isEmpty
                  ? null
                  : () => _copyCsv(table, periods, nameOf),
              icon: const Icon(Icons.copy_all_outlined),
              label: const Text('Copy CSV'),
            ),
            IconButton(
              tooltip: 'Refresh',
              onPressed: _reload,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (periods.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 48),
            child: Center(child: Text('No sessions in this range.')),
          )
        else
          for (final p in periods)
            _PeriodSection(
              title: _prettyPeriod(p),
              perUser: table[p]!,
              nameOf: nameOf,
            ),
      ],
    );
  }

  Future<void> _copyCsv(
    Map<String, Map<String, Map<String, Duration>>> table,
    List<String> periods,
    Map<String, String> nameOf,
  ) async {
    final rows = <String>['period,user,site,hours'];
    for (final p in periods) {
      table[p]!.forEach((uid, perSite) {
        perSite.forEach((site, d) {
          final h = (d.inMinutes / 60).toStringAsFixed(2);
          final user = (nameOf[uid] ?? uid).replaceAll(',', ' ');
          rows.add('$p,$user,${site.replaceAll(',', ' ')},$h');
        });
      });
    }
    await Clipboard.setData(ClipboardData(text: rows.join('\n')));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('CSV (${rows.length - 1} rows) copied')),
    );
  }

  String _prettyPeriod(String key) {
    if (key.contains('-W')) {
      return 'Week ${key.split('-W').last}, ${key.split('-').first}';
    }
    final parts = key.split('-');
    if (parts.length == 3) {
      final d = DateTime.tryParse(key);
      return d == null ? key : DateFormat.yMMMEd().format(d);
    }
    final d = DateTime.tryParse('$key-01');
    return d == null ? key : DateFormat.yMMMM().format(d);
  }
}

class _PeriodSection extends StatelessWidget {
  const _PeriodSection({
    required this.title,
    required this.perUser,
    required this.nameOf,
  });

  final String title;
  final Map<String, Map<String, Duration>> perUser;
  final Map<String, String> nameOf;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final periodTotal = perUser.values
        .expand((m) => m.values)
        .fold(Duration.zero, (a, b) => a + b);

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleMedium),
                Text(
                  _fmt(periodTotal),
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(color: scheme.primary),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final entry in perUser.entries) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 2,
                      child: Text(nameOf[entry.key] ?? entry.key),
                    ),
                    Expanded(
                      flex: 3,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final site in entry.value.entries)
                            Text(
                              '${site.key} — ${_fmt(site.value)}',
                              style: TextStyle(
                                  color: scheme.onSurfaceVariant),
                            ),
                        ],
                      ),
                    ),
                    Text(
                      _fmt(entry.value.values
                          .fold(Duration.zero, (a, b) => a + b)),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
              if (entry.key != perUser.keys.last) const Divider(height: 8),
            ],
          ],
        ),
      ),
    );
  }

  String _fmt(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes % 60;
    if (h == 0) return '${m}m';
    return '${h}h ${m}m';
  }
}
