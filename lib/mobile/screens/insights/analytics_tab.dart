import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/format.dart';
import '../../data/mock_store.dart';
import '../../widgets/glass.dart';
import '../../widgets/ui_kit.dart';

enum _Range { daily, weekly, monthly }

/// Charts + headline numbers: hours over time, where time goes, and averages.
class AnalyticsTab extends StatefulWidget {
  const AnalyticsTab({super.key});

  @override
  State<AnalyticsTab> createState() => _AnalyticsTabState();
}

class _AnalyticsTabState extends State<AnalyticsTab> {
  _Range _range = _Range.weekly;

  @override
  Widget build(BuildContext context) {
    final store = context.watch<MockStore>();
    final bars = switch (_range) {
      _Range.daily => store.last7Days(),
      _Range.weekly => store.last8Weeks(),
      _Range.monthly => store.last6Months(),
    };
    final slices = store.locationWise();
    final a = store.analytics();
    final scheme = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 108),
      children: [
        SegmentedButton<_Range>(
          segments: const [
            ButtonSegment(value: _Range.daily, label: Text('Daily')),
            ButtonSegment(value: _Range.weekly, label: Text('Weekly')),
            ButtonSegment(value: _Range.monthly, label: Text('Monthly')),
          ],
          selected: {_range},
          onSelectionChanged: (s) => setState(() => _range = s.first),
        ),
        const SizedBox(height: 14),
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const MicroLabel('Hours worked'),
              const SizedBox(height: 16),
              SizedBox(height: 190, child: _BarChart(data: bars)),
            ],
          ),
        ),
        const SizedBox(height: 12),
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const MicroLabel('Where your time goes'),
              const SizedBox(height: 12),
              SizedBox(
                height: 160,
                child: Row(
                  children: [
                    Expanded(
                      child: PieChart(
                        PieChartData(
                          sectionsSpace: 3,
                          centerSpaceRadius: 38,
                          sections: [
                            for (final s in slices)
                              PieChartSectionData(
                                value: s.hours,
                                color: s.color,
                                radius: 44,
                                showTitle: false,
                              ),
                          ],
                        ),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final s in slices)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Row(
                                children: [
                                  Container(
                                    width: 10,
                                    height: 10,
                                    decoration: BoxDecoration(
                                        color: s.color, shape: BoxShape.circle),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(s.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 12.5)),
                                  ),
                                  Text('${s.hours.toStringAsFixed(0)}h',
                                      style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: scheme.onSurfaceVariant)),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        const MicroLabel('At a glance'),
        const SizedBox(height: 10),
        _grid([
          ('Avg / day', fmtDur(a.avgPerDay), Icons.timelapse_rounded, scheme.primary),
          ('Most visited', a.mostVisited, Icons.star_rounded, const Color(0xFFE8A012)),
          ('Longest session', fmtDur(a.longest), Icons.trending_up_rounded,
              const Color(0xFF00C853)),
          ('Shortest session', fmtDur(a.shortest), Icons.trending_down_rounded,
              const Color(0xFFEF4444)),
          ('Avg clock-in', a.avgEntry, Icons.login_rounded, const Color(0xFF00A3A3)),
          ('Avg clock-out', a.avgExit, Icons.logout_rounded, const Color(0xFF7C4DFF)),
        ]),
      ],
    );
  }

  Widget _grid(List<(String, String, IconData, Color)> tiles) {
    final rows = <Widget>[];
    for (var i = 0; i < tiles.length; i += 2) {
      rows.add(Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          children: [
            Expanded(
                child: StatTile(
                    label: tiles[i].$1,
                    value: tiles[i].$2,
                    icon: tiles[i].$3,
                    color: tiles[i].$4)),
            const SizedBox(width: 10),
            if (i + 1 < tiles.length)
              Expanded(
                  child: StatTile(
                      label: tiles[i + 1].$1,
                      value: tiles[i + 1].$2,
                      icon: tiles[i + 1].$3,
                      color: tiles[i + 1].$4))
            else
              const Spacer(),
          ],
        ),
      ));
    }
    return Column(children: rows);
  }
}

class _BarChart extends StatelessWidget {
  const _BarChart({required this.data});
  final List<HourBar> data;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    var maxY = data.fold<double>(0, (a, b) => b.hours > a ? b.hours : a);
    maxY = maxY <= 0 ? 8 : maxY * 1.25;

    return BarChart(
      BarChartData(
        alignment: BarChartAlignment.spaceAround,
        maxY: maxY,
        barTouchData: BarTouchData(enabled: false),
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          horizontalInterval: maxY / 4,
          getDrawingHorizontalLine: (_) => FlLine(
              color: scheme.onSurfaceVariant.withValues(alpha: 0.12),
              strokeWidth: 1),
        ),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          leftTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          topTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 26,
              getTitlesWidget: (value, meta) {
                final idx = value.toInt();
                if (idx < 0 || idx >= data.length) {
                  return const SizedBox.shrink();
                }
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    data[idx].label,
                    style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurfaceVariant),
                  ),
                );
              },
            ),
          ),
        ),
        barGroups: [
          for (var i = 0; i < data.length; i++)
            BarChartGroupData(
              x: i,
              barRods: [
                BarChartRodData(
                  toY: data[i].hours,
                  width: 14,
                  borderRadius: BorderRadius.circular(5),
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: data[i].highlight
                        ? const [Color(0xFF00C853), Color(0xFF00E676)]
                        : [
                            scheme.primary.withValues(alpha: 0.65),
                            scheme.primary,
                          ],
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
