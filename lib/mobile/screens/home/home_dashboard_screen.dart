import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:provider/provider.dart';

import '../../../core/models/app_user.dart';
import '../../data/format.dart';
import '../../data/location_category.dart';
import '../../data/mock_store.dart';
import '../../state/tracking_controller.dart';
import '../../widgets/glass.dart';
import '../../widgets/ring_progress.dart';
import '../../widgets/tracking_card.dart';
import '../../widgets/ui_kit.dart';
import 'arrival_log_screen.dart';

/// The premium Home dashboard: greeting, live status + timer, hour totals,
/// this-week graph, where-time-goes breakdown, today's goals and the current
/// location card.
class HomeDashboardScreen extends StatefulWidget {
  const HomeDashboardScreen({super.key, required this.user, this.onOpenBell});

  final AppUser user;
  final VoidCallback? onOpenBell;

  @override
  State<HomeDashboardScreen> createState() => _HomeDashboardScreenState();
}

class _HomeDashboardScreenState extends State<HomeDashboardScreen> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    // Tick every second so the live "clocked in for" duration updates.
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && context.read<MockStore>().isClockedIn) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  String get _greeting {
    final h = DateTime.now().hour;
    if (h < 12) return 'Good morning';
    if (h < 17) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<MockStore>();
    final firstName = widget.user.name.trim().split(' ').first;
    final firstName2 = firstName.isEmpty ? 'there' : firstName;

    return RefreshIndicator(
      onRefresh: () async {
        await store.refresh();
        if (context.mounted) {
          await context.read<TrackingController>().evaluateNow();
        }
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 108),
        children: [
        _Header(
          greeting: '$_greeting 👋',
          name: firstName2,
          unread: store.unreadCount,
          onBell: widget.onOpenBell,
        ),
        const SizedBox(height: 16),
        _HeroCard(store: store).animate().fadeIn(duration: 350.ms).slideY(begin: 0.08),
        const SizedBox(height: 12),
        const TrackingCard().animate().fadeIn(delay: 60.ms, duration: 350.ms),
        const SizedBox(height: 12),
        if (store.locations.length >= 2) ...[
          _LocationFilter(store: store),
          const SizedBox(height: 12),
        ],
        _totals(context, store).animate().fadeIn(delay: 80.ms, duration: 350.ms),
        const SizedBox(height: 12),
        _FirstArrivalsCard(store: store)
            .animate()
            .fadeIn(delay: 110.ms, duration: 350.ms),
        const SizedBox(height: 12),
        _WeekCard(store: store).animate().fadeIn(delay: 140.ms, duration: 350.ms),
        const SizedBox(height: 12),
        _WhereCard(store: store).animate().fadeIn(delay: 200.ms, duration: 350.ms),
        const SizedBox(height: 12),
        _GoalsCard(store: store).animate().fadeIn(delay: 260.ms, duration: 350.ms),
        const SizedBox(height: 12),
        _CurrentLocationCard(store: store)
            .animate()
            .fadeIn(delay: 320.ms, duration: 350.ms),
        ],
      ),
    );
  }

  Widget _totals(BuildContext context, MockStore store) {
    return Column(
      children: [
        Row(
          children: [
            Expanded(
                child: StatTile(
                    label: 'Today',
                    value: fmtDur(store.todayTotal),
                    icon: Icons.today_rounded)),
            const SizedBox(width: 10),
            Expanded(
                child: StatTile(
                    label: 'This week',
                    value: fmtDur(store.weekTotal),
                    icon: Icons.calendar_view_week_rounded,
                    color: const Color(0xFF00A3A3))),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
                child: StatTile(
                    label: 'This month',
                    value: fmtDur(store.monthTotal),
                    icon: Icons.calendar_month_rounded,
                    color: const Color(0xFF7C4DFF))),
            const SizedBox(width: 10),
            Expanded(
                child: StatTile(
                    label: 'Total',
                    value: fmtDur(store.grandTotal),
                    icon: Icons.timelapse_rounded,
                    color: const Color(0xFFFF6D00))),
          ],
        ),
      ],
    );
  }
}

/// Horizontal chip row to filter the dashboard hour totals/charts by place.
class _LocationFilter extends StatelessWidget {
  const _LocationFilter({required this.store});

  final MockStore store;

  @override
  Widget build(BuildContext context) {
    final sel = store.filterLocationId;
    return SizedBox(
      height: 38,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          PillChip(
            label: 'All',
            selected: sel == null,
            onTap: () => store.setLocationFilter(null),
          ),
          for (final l in store.locations)
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: PillChip(
                label: l.name,
                emoji: l.category.emoji,
                color: Color(l.color),
                selected: sel == l.id,
                onTap: () => store.setLocationFilter(l.id),
              ),
            ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.greeting,
    required this.name,
    required this.unread,
    this.onBell,
  });

  final String greeting;
  final String name;
  final int unread;
  final VoidCallback? onBell;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(greeting,
                  style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13)),
              const SizedBox(height: 2),
              Text(name,
                  style: Theme.of(context)
                      .textTheme
                      .headlineSmall
                      ?.copyWith(fontWeight: FontWeight.w700)),
            ],
          ),
        ),
        _BellButton(unread: unread, onTap: onBell),
        const SizedBox(width: 10),
        Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const LinearGradient(
              colors: [Color(0xFF2962FF), Color(0xFF7C4DFF)],
            ),
            boxShadow: [
              BoxShadow(
                color: scheme.primary.withValues(alpha: 0.35),
                blurRadius: 12,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          alignment: Alignment.center,
          child: Text(
            name.isEmpty ? '?' : name[0].toUpperCase(),
            style: const TextStyle(
                color: Colors.white, fontWeight: FontWeight.w700, fontSize: 18),
          ),
        ),
      ],
    );
  }
}

class _BellButton extends StatelessWidget {
  const _BellButton({required this.unread, this.onTap});
  final int unread;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 46,
        height: 46,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
          border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.5)),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Icon(Icons.notifications_none_rounded, color: scheme.onSurface),
            if (unread > 0)
              Positioned(
                top: 10,
                right: 12,
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: const BoxDecoration(
                      color: Color(0xFFFF3B30), shape: BoxShape.circle),
                  constraints: const BoxConstraints(minWidth: 8, minHeight: 8),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.store});
  final MockStore store;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final inside = store.isClockedIn;
    final open = store.openSession;
    final today = store.todayTotal;
    final progress = today.inMinutes / (8 * 60);
    final liveDur =
        open == null ? today : open.durationAsOf(DateTime.now());

    return GlassCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const MicroLabel('Today'),
              const Spacer(),
              StatusPill(
                label: inside
                    ? 'Inside ${store.activeSite?.name ?? 'site'}'
                    : 'Outside · not clocked in',
                color: inside ? const Color(0xFF00C853) : const Color(0xFFFF3B30),
                live: inside,
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              RingProgress(
                progress: progress,
                size: 108,
                stroke: 12,
                center: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(fmtClock(today),
                        style: Theme.of(context)
                            .textTheme
                            .titleLarge
                            ?.copyWith(fontWeight: FontWeight.w800)),
                    Text('of 8h',
                        style: TextStyle(
                            fontSize: 11, color: scheme.onSurfaceVariant)),
                  ],
                ),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const MicroLabel('Live timer'),
                    const SizedBox(height: 4),
                    Text(
                      fmtDur(liveDur, seconds: true),
                      style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                            color: inside ? const Color(0xFF00C853) : scheme.primary,
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Icon(
                          inside ? Icons.login_rounded : Icons.pause_circle_outline,
                          size: 15,
                          color: scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          inside && open != null
                              ? 'Since ${fmtTime(open.clockIn)}'
                              : 'Not running',
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: inside
                ? OutlinedButton.icon(
                    onPressed: store.toggleClock,
                    icon: const Icon(Icons.logout_rounded),
                    label: const Text('Clock out'),
                  )
                : FilledButton.icon(
                    onPressed: store.toggleClock,
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: const Text('Clock in at office'),
                  ),
          ),
        ],
      ),
    );
  }
}

/// Today's first arrival at each set place, with the exact time you got there.
/// Tap through to the full day-by-day, place-by-place arrival log.
class _FirstArrivalsCard extends StatelessWidget {
  const _FirstArrivalsCard({required this.store});
  final MockStore store;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final arrivals = store.firstArrivals(day: store.now);

    void openLog({String? locationId}) {
      Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => ArrivalLogScreen(initialLocationId: locationId),
      ));
    }

    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const MicroLabel('First arrival · today'),
              const Spacer(),
              GestureDetector(
                onTap: () => openLog(),
                child: Row(
                  children: [
                    Text('Full log',
                        style: TextStyle(
                            color: scheme.primary,
                            fontWeight: FontWeight.w700,
                            fontSize: 12)),
                    Icon(Icons.chevron_right_rounded,
                        size: 18, color: scheme.primary),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (arrivals.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Icon(Icons.wb_twilight_rounded,
                      size: 18, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'No arrivals logged yet today.',
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  ),
                ],
              ),
            )
          else
            for (var i = 0; i < arrivals.length; i++) ...[
              _ArrivalTile(
                store: store,
                arrival: arrivals[i],
                onTap: () => openLog(locationId: arrivals[i].geofenceId),
              ),
              if (i != arrivals.length - 1) const SizedBox(height: 10),
            ],
        ],
      ),
    );
  }
}

class _ArrivalTile extends StatelessWidget {
  const _ArrivalTile({
    required this.store,
    required this.arrival,
    required this.onTap,
  });

  final MockStore store;
  final FirstArrival arrival;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final loc = store.locationById(arrival.geofenceId);
    final color = Color(loc?.color ?? 0xFF2962FF);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Row(
        children: [
          CategoryAvatar(
            icon: loc?.category.icon ?? Icons.place_rounded,
            color: color,
            size: 38,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              arrival.geofenceName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          Icon(Icons.login_rounded, size: 14, color: scheme.onSurfaceVariant),
          const SizedBox(width: 5),
          Text(
            fmtTime(arrival.time),
            style: TextStyle(color: color, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}

class _WeekCard extends StatelessWidget {
  const _WeekCard({required this.store});
  final MockStore store;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const MicroLabel('This week · daily hours'),
              const Spacer(),
              Text(fmtDur(store.weekTotal),
                  style: TextStyle(
                      color: scheme.primary, fontWeight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 14),
          MiniBars(data: store.last7Days()),
        ],
      ),
    );
  }
}

class _WhereCard extends StatelessWidget {
  const _WhereCard({required this.store});
  final MockStore store;

  @override
  Widget build(BuildContext context) {
    final slices = store.locationWise().take(3).toList();
    final max = slices.isEmpty
        ? 1.0
        : slices.map((s) => s.hours).reduce((a, b) => a > b ? a : b);
    final scheme = Theme.of(context).colorScheme;

    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const MicroLabel('Where your time goes'),
          const SizedBox(height: 14),
          for (final s in slices) ...[
            Row(
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration:
                      BoxDecoration(color: s.color, shape: BoxShape.circle),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(s.name,
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
                Text('${s.hours.toStringAsFixed(0)}h',
                    style: TextStyle(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600)),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: (s.hours / max).clamp(0.02, 1.0),
                minHeight: 7,
                backgroundColor:
                    scheme.surfaceContainerHighest.withValues(alpha: 0.5),
                valueColor: AlwaysStoppedAnimation(s.color),
              ),
            ),
            const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }
}

class _GoalsCard extends StatelessWidget {
  const _GoalsCard({required this.store});
  final MockStore store;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const MicroLabel("Today's goals"),
          const SizedBox(height: 14),
          for (final g in store.goals) ...[
            Builder(builder: (context) {
              final prog = store.goalProgress(g);
              final ratio = g.target.inMinutes == 0
                  ? 0.0
                  : prog.inMinutes / g.target.inMinutes;
              final done = ratio >= 1;
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  children: [
                    Text(g.category.emoji, style: const TextStyle(fontSize: 20)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(child: Text(g.label)),
                              Text(
                                '${fmtDur(prog)} / ${fmtDur(g.target)}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: done
                                      ? const Color(0xFF00C853)
                                      : scheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: LinearProgressIndicator(
                              value: ratio.clamp(0.0, 1.0),
                              minHeight: 6,
                              backgroundColor: scheme.surfaceContainerHighest
                                  .withValues(alpha: 0.5),
                              valueColor: AlwaysStoppedAnimation(
                                done
                                    ? const Color(0xFF00C853)
                                    : Color(g.category.defaultColor),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
        ],
      ),
    );
  }
}

class _CurrentLocationCard extends StatelessWidget {
  const _CurrentLocationCard({required this.store});
  final MockStore store;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final site = store.activeSite ??
        (store.locations.isNotEmpty ? store.locations.first : null);
    if (site == null) return const SizedBox.shrink();
    final inside = store.isClockedIn && store.activeSite?.id == site.id;

    return GlassCard(
      child: Row(
        children: [
          CategoryAvatar(icon: site.category.icon, color: Color(site.color)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const MicroLabel('Current location'),
                const SizedBox(height: 4),
                Text(site.name,
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700)),
                Text(
                  inside
                      ? 'Inside · within ${site.radius.round()} m radius'
                      : '${site.category.label} · ${site.radius.round()} m radius',
                  style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5),
                ),
              ],
            ),
          ),
          Icon(
            inside ? Icons.gps_fixed_rounded : Icons.place_outlined,
            color: inside ? const Color(0xFF00C853) : scheme.onSurfaceVariant,
          ),
        ],
      ),
    );
  }
}
