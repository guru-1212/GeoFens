import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../data/mock_store.dart';
import '../../widgets/glass.dart';
import 'day_detail_screen.dart';

/// Month calendar with 🟢 completed / 🟡 partial / 🔴 no-visit day states.
class CalendarTab extends StatefulWidget {
  const CalendarTab({super.key});

  @override
  State<CalendarTab> createState() => _CalendarTabState();
}

class _CalendarTabState extends State<CalendarTab> {
  late DateTime _month;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month = DateTime(now.year, now.month);
  }

  void _shift(int by) =>
      setState(() => _month = DateTime(_month.year, _month.month + by));

  @override
  Widget build(BuildContext context) {
    final store = context.watch<MockStore>();
    final cal = store.monthCalendar(_month);
    final scheme = Theme.of(context).colorScheme;

    final firstWeekday = DateTime(_month.year, _month.month, 1).weekday; // 1=Mon
    final leading = firstWeekday - 1;
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    final canGoNext = _month.isBefore(DateTime(store.now.year, store.now.month));

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 108),
      children: [
        GlassCard(
          child: Column(
            children: [
              Row(
                children: [
                  IconButton(
                      onPressed: () => _shift(-1),
                      icon: const Icon(Icons.chevron_left_rounded)),
                  Expanded(
                    child: Text(
                      DateFormat.yMMMM().format(_month),
                      textAlign: TextAlign.center,
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  IconButton(
                      onPressed: canGoNext ? () => _shift(1) : null,
                      icon: const Icon(Icons.chevron_right_rounded)),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  for (final d in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
                    Expanded(
                      child: Text(d,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: scheme.onSurfaceVariant)),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 7,
                  mainAxisSpacing: 6,
                  crossAxisSpacing: 6,
                ),
                itemCount: leading + daysInMonth,
                itemBuilder: (context, i) {
                  if (i < leading) return const SizedBox.shrink();
                  final day = DateTime(_month.year, _month.month, i - leading + 1);
                  final status = cal[day] ?? DayStatus.none;
                  return _DayCell(
                    day: day,
                    status: status,
                    onTap: status == DayStatus.future
                        ? null
                        : () => Navigator.of(context).push(MaterialPageRoute(
                            builder: (_) => DayDetailScreen(day: day))),
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        GlassCard(
          padding: const EdgeInsets.all(14),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: const [
              _Legend(color: Color(0xFF00C853), label: 'Completed'),
              _Legend(color: Color(0xFFE8A012), label: 'Partial'),
              _Legend(color: Color(0xFFEF4444), label: 'No visit'),
            ],
          ),
        ),
      ],
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({required this.day, required this.status, this.onTap});

  final DateTime day;
  final DayStatus status;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (bg, fg) = switch (status) {
      DayStatus.completed => (const Color(0xFF00C853), Colors.white),
      DayStatus.partial => (const Color(0xFFE8A012), Colors.white),
      DayStatus.none => (
          const Color(0xFFEF4444).withValues(alpha: 0.16),
          const Color(0xFFEF4444)
        ),
      DayStatus.future => (
          scheme.surfaceContainerHighest.withValues(alpha: 0.4),
          scheme.onSurfaceVariant
        ),
    };
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(10),
        ),
        alignment: Alignment.center,
        child: Text('${day.day}',
            style: TextStyle(
                color: fg, fontWeight: FontWeight.w700, fontSize: 12.5)),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
            width: 12,
            height: 12,
            decoration:
                BoxDecoration(color: color, borderRadius: BorderRadius.circular(4))),
        const SizedBox(width: 6),
        Text(label,
            style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant)),
      ],
    );
  }
}
