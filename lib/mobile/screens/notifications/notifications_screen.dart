import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/app_notification.dart';
import '../../data/format.dart';
import '../../data/mock_store.dart';
import '../../widgets/glass.dart';
import '../../widgets/ui_kit.dart';

/// Which transition kinds to show. `entered` = arrivals (enter/clock-in),
/// `exited` = departures (exit/clock-out).
enum _TypeFilter { all, entered, exited }

/// Notification center — entry/exit, clock events, warnings and goal alerts,
/// with filters by type (entered/exited), place and date.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  _TypeFilter _type = _TypeFilter.all;
  String? _place; // geofenceName, null = all places
  DateTime? _date; // day, null = all dates

  bool get _hasFilters =>
      _type != _TypeFilter.all || _place != null || _date != null;

  void _reset() => setState(() {
        _type = _TypeFilter.all;
        _place = null;
        _date = null;
      });

  Future<void> _pickDate(List<AppNotification> all) async {
    final now = DateTime.now();
    final earliest = all.isEmpty
        ? now.subtract(const Duration(days: 90))
        : all.map((n) => n.time).reduce((a, b) => a.isBefore(b) ? a : b);
    final picked = await showDatePicker(
      context: context,
      initialDate: _date ?? now,
      firstDate: DateTime(earliest.year, earliest.month, earliest.day),
      lastDate: now,
    );
    if (picked != null) {
      setState(() => _date = DateTime(picked.year, picked.month, picked.day));
    }
  }

  bool _matches(AppNotification n) {
    if (_type == _TypeFilter.entered && !n.type.isEntry) return false;
    if (_type == _TypeFilter.exited && !n.type.isExit) return false;
    if (_place != null && n.geofenceName != _place) return false;
    if (_date != null) {
      final d = DateTime(n.time.year, n.time.month, n.time.day);
      if (d != _date) return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<MockStore>();
    final all = store.notifications;
    final items = all.where(_matches).toList();

    // Distinct places present in the feed, for the place filter row.
    final places = <String>{
      for (final n in all)
        if (n.geofenceName != null) n.geofenceName!,
    }.toList()
      ..sort();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [
          if (_hasFilters)
            TextButton(onPressed: _reset, child: const Text('Reset')),
          TextButton(
            onPressed: store.markAllRead,
            child: const Text('Mark all read'),
          ),
        ],
      ),
      body: AuroraBackground(
        child: Column(
          children: [
            _FilterBar(
              type: _type,
              place: _place,
              date: _date,
              places: places,
              onType: (t) => setState(() => _type = t),
              onPlace: (p) => setState(() => _place = p),
              onAllDates: () => setState(() => _date = null),
              onPickDate: () => _pickDate(all),
            ),
            Expanded(
              child: items.isEmpty
                  ? EmptyState(
                      icon: _hasFilters
                          ? Icons.filter_alt_off_rounded
                          : Icons.notifications_off_rounded,
                      title: _hasFilters ? 'No matches' : 'All caught up',
                      message: _hasFilters
                          ? 'No notifications match these filters.'
                          : 'New alerts will appear here.',
                      action: _hasFilters
                          ? TextButton(
                              onPressed: _reset,
                              child: const Text('Clear filters'),
                            )
                          : null,
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, i) => _NotifTile(item: items[i]),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterBar extends StatelessWidget {
  const _FilterBar({
    required this.type,
    required this.place,
    required this.date,
    required this.places,
    required this.onType,
    required this.onPlace,
    required this.onAllDates,
    required this.onPickDate,
  });

  final _TypeFilter type;
  final String? place;
  final DateTime? date;
  final List<String> places;
  final ValueChanged<_TypeFilter> onType;
  final ValueChanged<String?> onPlace;
  final VoidCallback onAllDates;
  final VoidCallback onPickDate;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 6),
        // Type + date row (horizontally scrollable so it never overflows).
        SizedBox(
          height: 38,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
            children: [
              PillChip(
                label: 'All',
                selected: type == _TypeFilter.all,
                onTap: () => onType(_TypeFilter.all),
              ),
              const SizedBox(width: 8),
              PillChip(
                label: 'Entered',
                icon: Icons.login_rounded,
                color: const Color(0xFF00C853),
                selected: type == _TypeFilter.entered,
                onTap: () => onType(_TypeFilter.entered),
              ),
              const SizedBox(width: 8),
              PillChip(
                label: 'Exited',
                icon: Icons.logout_rounded,
                color: const Color(0xFFE88B12),
                selected: type == _TypeFilter.exited,
                onTap: () => onType(_TypeFilter.exited),
              ),
              const SizedBox(width: 16),
              PillChip(
                label: date == null ? 'Any date' : fmtDayLong(date!),
                icon: Icons.event_rounded,
                selected: date != null,
                onTap: onPickDate,
              ),
              if (date != null)
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: onAllDates,
                    icon: const Icon(Icons.close_rounded, size: 18),
                    tooltip: 'Clear date',
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        // Place row (only when there is more than one place to choose from).
        if (places.length > 1)
          SizedBox(
            height: 38,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
              children: [
                PillChip(
                  label: 'All places',
                  selected: place == null,
                  onTap: () => onPlace(null),
                ),
                for (final p in places)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: PillChip(
                      label: p,
                      icon: Icons.place_rounded,
                      selected: place == p,
                      onTap: () => onPlace(p),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _NotifTile extends StatelessWidget {
  const _NotifTile({required this.item});
  final AppNotification item;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = item.type.isWarning
        ? const Color(0xFFE88B12)
        : item.type.isGood
            ? const Color(0xFF00C853)
            : scheme.primary;
    return GlassCard(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          CategoryAvatar(icon: item.type.icon, color: color, size: 42),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(item.title,
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                    if (!item.read)
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                            color: scheme.primary, shape: BoxShape.circle),
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(item.body,
                    style: TextStyle(
                        color: scheme.onSurfaceVariant, fontSize: 13)),
                const SizedBox(height: 4),
                Text('${fmtDayLong(item.time)} · ${fmtTime(item.time)}',
                    style: TextStyle(
                        color: scheme.onSurfaceVariant, fontSize: 11)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
