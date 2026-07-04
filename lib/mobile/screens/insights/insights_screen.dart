import 'package:flutter/material.dart';

import 'analytics_tab.dart';
import 'calendar_tab.dart';
import 'history_tab.dart';

/// Insights hub: History, Calendar and Analytics under one tabbed header.
class InsightsScreen extends StatelessWidget {
  const InsightsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DefaultTabController(
      length: 3,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('Insights',
                  style: Theme.of(context)
                      .textTheme
                      .headlineSmall
                      ?.copyWith(fontWeight: FontWeight.w700)),
            ),
          ),
          TabBar(
            labelColor: scheme.primary,
            unselectedLabelColor: scheme.onSurfaceVariant,
            indicatorColor: scheme.primary,
            indicatorSize: TabBarIndicatorSize.label,
            dividerColor: Colors.transparent,
            tabs: const [
              Tab(text: 'History'),
              Tab(text: 'Calendar'),
              Tab(text: 'Analytics'),
            ],
          ),
          const Expanded(
            child: TabBarView(
              children: [
                HistoryTab(),
                CalendarTab(),
                AnalyticsTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
