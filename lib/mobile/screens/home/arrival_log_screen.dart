import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/format.dart';
import '../../data/location_category.dart';
import '../../data/mock_store.dart';
import '../../widgets/glass.dart';
import '../../widgets/ui_kit.dart';

/// Day-by-day log of the **first arrival** at each place — the exact time you
/// first reached a site each day. Filterable by day and by place.
class ArrivalLogScreen extends StatefulWidget {
  const ArrivalLogScreen({super.key, this.initialLocationId});

  /// Pre-select a place filter (e.g. opened from a place's card).
  final String? initialLocationId;

  @override
  State<ArrivalLogScreen> createState() => _ArrivalLogScreenState();
}

class _ArrivalLogScreenState extends State<ArrivalLogScreen> {
  String? _placeFilter;
  DateTime? _dayFilter;

  @override
  void initState() {
    super.initState();
    _placeFilter = widget.initialLocationId;
  }

  Future<void> _pickDay(MockStore store) async {
    final days = store.arrivalDays();
    final first = days.isEmpty ? store.now : days.last;
    final picked = await showDatePicker(
      context: context,
      initialDate: _dayFilter ?? store.now,
      firstDate: DateTime(first.year, first.month, first.day),
      lastDate: store.now,
    );
    if (picked != null) {
      setState(() => _dayFilter = DateTime(picked.year, picked.month, picked.day));
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<MockStore>();
    final arrivals =
        store.firstArrivals(day: _dayFilter, locationId: _placeFilter);

    // Group the flat list into day sections (it is already sorted newest-day
    // first, earliest-arrival first within a day).
    final groups = <DateTime, List<FirstArrival>>{};
    for (final a in arrivals) {
      groups.putIfAbsent(a.day, () => []).add(a);
    }
    final days = groups.keys.toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Arrival log'),
        actions: [
          if (_placeFilter != null || _dayFilter != null)
            TextButton(
              onPressed: () => setState(() {
                _placeFilter = null;
                _dayFilter = null;
              }),
              child: const Text('Clear'),
            ),
        ],
      ),
      body: AuroraBackground(
        child: Column(
          children: [
            _Filters(
              store: store,
              placeFilter: _placeFilter,
              dayFilter: _dayFilter,
              onPlace: (id) => setState(() => _placeFilter = id),
              onAllDays: () => setState(() => _dayFilter = null),
              onPickDay: () => _pickDay(store),
            ),
            Expanded(
              child: days.isEmpty
                  ? const EmptyState(
                      icon: Icons.wb_twilight_rounded,
                      title: 'No arrivals',
                      message: 'No first-arrival records match these filters.',
                    )
                  : ListView.builder(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                      itemCount: days.length,
                      itemBuilder: (context, i) {
                        final day = days[i];
                        return _DaySection(
                          store: store,
                          day: day,
                          arrivals: groups[day]!,
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Filters extends StatelessWidget {
  const _Filters({
    required this.store,
    required this.placeFilter,
    required this.dayFilter,
    required this.onPlace,
    required this.onAllDays,
    required this.onPickDay,
  });

  final MockStore store;
  final String? placeFilter;
  final DateTime? dayFilter;
  final ValueChanged<String?> onPlace;
  final VoidCallback onAllDays;
  final VoidCallback onPickDay;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 6),
          child: MicroLabel('Place'),
        ),
        SizedBox(
          height: 38,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              PillChip(
                label: 'All places',
                selected: placeFilter == null,
                onTap: () => onPlace(null),
              ),
              for (final l in store.locations)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: PillChip(
                    label: l.name,
                    emoji: l.category.emoji,
                    color: Color(l.color),
                    selected: placeFilter == l.id,
                    onTap: () => onPlace(l.id),
                  ),
                ),
            ],
          ),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 6),
          child: MicroLabel('Day'),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Row(
            children: [
              PillChip(
                label: 'All days',
                selected: dayFilter == null,
                onTap: onAllDays,
              ),
              const SizedBox(width: 8),
              PillChip(
                label: dayFilter == null ? 'Pick a day' : fmtDayLong(dayFilter!),
                icon: Icons.event_rounded,
                selected: dayFilter != null,
                onTap: onPickDay,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DaySection extends StatelessWidget {
  const _DaySection({
    required this.store,
    required this.day,
    required this.arrivals,
  });

  final MockStore store;
  final DateTime day;
  final List<FirstArrival> arrivals;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final today = DateTime(store.now.year, store.now.month, store.now.day);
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
              Text(
                '${arrivals.length} place${arrivals.length == 1 ? '' : 's'}',
                style: TextStyle(
                    color: scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                    fontSize: 12),
              ),
            ],
          ),
        ),
        for (final a in arrivals)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _ArrivalRow(store: store, arrival: a),
          ),
      ],
    );
  }
}

class _ArrivalRow extends StatelessWidget {
  const _ArrivalRow({required this.store, required this.arrival});

  final MockStore store;
  final FirstArrival arrival;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final loc = store.locationById(arrival.geofenceId);
    final color = Color(loc?.color ?? 0xFF2962FF);

    return GlassCard(
      padding: const EdgeInsets.all(13),
      child: Row(
        children: [
          CategoryAvatar(
            icon: loc?.category.icon ?? Icons.place_rounded,
            color: color,
            size: 42,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(arrival.geofenceName,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Icon(Icons.login_rounded,
                        size: 13, color: scheme.onSurfaceVariant),
                    const SizedBox(width: 4),
                    Text('First arrival',
                        style: TextStyle(
                            color: scheme.onSurfaceVariant, fontSize: 12)),
                  ],
                ),
              ],
            ),
          ),
          Text(
            fmtTime(arrival.time),
            style: Theme.of(context)
                .textTheme
                .titleMedium
                ?.copyWith(color: color, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}
