import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/models/app_user.dart';
import '../../../core/services/messaging_service.dart';
import '../../data/mock_store.dart';
import '../../geofencing/location_sharing_service.dart';
import '../../state/tracking_controller.dart';
import '../../widgets/glass.dart';
import '../home/home_dashboard_screen.dart';
import '../insights/insights_screen.dart';
import '../locations/locations_screen.dart';
import '../notifications/notifications_screen.dart';
import '../people/people_screen.dart';
import '../profile/profile_screen.dart';

/// The employee app shell: an aurora background, a swap-in tab body, and a
/// floating glass bottom navigation bar.
class MobileShell extends StatefulWidget {
  const MobileShell({super.key, required this.user});

  final AppUser user;

  @override
  State<MobileShell> createState() => _MobileShellState();
}

class _MobileShellState extends State<MobileShell> with WidgetsBindingObserver {
  int _index = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Real data + background geofencing + push token, all bound to this user.
      context.read<MockStore>().bind(widget.user.uid);
      final tracking = context.read<TrackingController>();
      tracking.bind(widget.user.uid);
      context.read<MessagingService>().bind(widget.user.uid);
      // Start the always-on tracking foreground service (auto attendance + live
      // sharing). It self-manages: clocks in/out against your places, streams to
      // watchers while sharing is on, and keeps running even when the app is
      // later swiped away. It stops itself if there's nothing to do.
      LocationSharingService.enable();
      // Give the geofence stream a moment to load, then run a foreground
      // clock-in check (catches OS geofence triggers that don't fire indoors).
      Future.delayed(const Duration(seconds: 3), () {
        if (mounted) tracking.evaluateNow();
      });
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Re-check permission + run a foreground clock-in check on resume.
    if (state == AppLifecycleState.resumed && mounted) {
      final tracking = context.read<TrackingController>();
      tracking.refreshPermission();
      tracking.evaluateNow();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    // Leaving the signed-in shell (sign-out) stops location sharing. Process
    // death does NOT call this, so the service keeps running when backgrounded.
    LocationSharingService.disable();
    super.dispose();
  }

  void _openBell() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const NotificationsScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tabs = [
      HomeDashboardScreen(user: widget.user, onOpenBell: _openBell),
      const LocationsScreen(),
      PeopleScreen(user: widget.user),
      const InsightsScreen(),
      ProfileScreen(
        user: widget.user,
        onGoToTab: (i) => setState(() => _index = i),
      ),
    ];

    return Scaffold(
      extendBody: true,
      body: AuroraBackground(
        child: SafeArea(
          bottom: false,
          child: IndexedStack(index: _index, children: tabs),
        ),
      ),
      bottomNavigationBar: _GlassNavBar(
        index: _index,
        onTap: (i) => setState(() => _index = i),
      ),
    );
  }
}

class _NavItem {
  const _NavItem(this.icon, this.activeIcon, this.label);
  final IconData icon;
  final IconData activeIcon;
  final String label;
}

const _items = [
  _NavItem(Icons.home_outlined, Icons.home_rounded, 'Home'),
  _NavItem(Icons.place_outlined, Icons.place_rounded, 'Places'),
  _NavItem(Icons.people_alt_outlined, Icons.people_alt_rounded, 'People'),
  _NavItem(Icons.insights_outlined, Icons.insights_rounded, 'Insights'),
  _NavItem(Icons.person_outline_rounded, Icons.person_rounded, 'Profile'),
];

class _GlassNavBar extends StatelessWidget {
  const _GlassNavBar({required this.index, required this.onTap});

  final int index;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: GlassCard(
          radius: 26,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              for (var i = 0; i < _items.length; i++)
                _NavButton(
                  item: _items[i],
                  selected: i == index,
                  onTap: () => onTap(i),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final _NavItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = selected ? scheme.primary : scheme.onSurfaceVariant;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
        padding: EdgeInsets.symmetric(horizontal: selected ? 16 : 12, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? scheme.primary.withValues(alpha: 0.14)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Icon(selected ? item.activeIcon : item.icon, color: color, size: 24),
            if (selected) ...[
              const SizedBox(width: 8),
              Text(
                item.label,
                style: TextStyle(color: color, fontWeight: FontWeight.w700),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
