import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../../core/models/app_user.dart';
import '../../core/models/geofence.dart';
import '../../core/services/geofence_repository.dart';
import '../../core/services/live_share_repository.dart';
import '../../core/services/user_location_repository.dart';
import '../../core/services/user_repository.dart';

/// Admin view (Person 1): all users on a live map with their locations.
///
/// While this screen is visible it asks each tracked user's app to stream live
/// GPS (Feature 1) via a heartbeat on `liveShare/{uid}`, and glides the markers
/// between updates so movement looks continuous — the Uber/Find-My approach.
/// Leaving the screen stops the requests, so phones only stream while watched.
class UsersScreen extends StatefulWidget {
  const UsersScreen({super.key, required this.watcherUid});

  /// The admin doing the watching — recorded on each live-share request.
  final String watcherUid;

  @override
  State<UsersScreen> createState() => _UsersScreenState();
}

class _UsersScreenState extends State<UsersScreen>
    with SingleTickerProviderStateMixin {
  final MapController _mapController = MapController();
  late final LiveShareRepository _liveShare;

  static const LatLng _initialCenter = LatLng(19.0760, 72.8777);

  // Latest data, kept in state so animation ticks don't re-open Firestore
  // streams (which would happen if we built the streams inside build()).
  List<AppUser> _users = const [];
  Map<String, UserLocation> _locs = const {};
  List<Geofence> _sites = const [];

  StreamSubscription<List<AppUser>>? _usersSub;
  StreamSubscription<List<UserLocation>>? _locsSub;
  StreamSubscription<List<Geofence>>? _sitesSub;
  Timer? _heartbeat;

  // Marker interpolation: displayed vs. target position per uid.
  final Map<String, LatLng> _shown = {};
  final Map<String, LatLng> _target = {};
  late final AnimationController _glide;

  /// uids we've asked to stream, so we can stop exactly those on dispose.
  final Set<String> _requested = {};

  @override
  void initState() {
    super.initState();
    _liveShare = context.read<LiveShareRepository>();
    _glide = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    )..addListener(_onGlideTick);

    final users = context.read<UserRepository>();
    final locations = context.read<UserLocationRepository>();
    final geofences = context.read<GeofenceRepository>();

    _usersSub = users.watchAllUsers().listen((list) {
      setState(() => _users = list);
      _refreshRequests(); // (re)request live share for the tracked users
    });
    _locsSub = locations.watchAll().listen((list) {
      _ingestLocations(list);
    });
    _sitesSub = geofences.watchActive().listen((list) {
      setState(() => _sites = list);
    });

    // Heartbeat keeps the share alive; well within LiveShareRepository.ttl.
    _heartbeat = Timer.periodic(
      const Duration(seconds: 20),
      (_) => _refreshRequests(),
    );
  }

  @override
  void dispose() {
    _usersSub?.cancel();
    _locsSub?.cancel();
    _sitesSub?.cancel();
    _heartbeat?.cancel();
    _glide.dispose();
    // Stop every share we started so tracked phones power down GPS.
    for (final uid in _requested) {
      _liveShare.stop(uid);
    }
    super.dispose();
  }

  /// Ask each tracked (non-admin) user's app to stream. Called on open, on the
  /// heartbeat, and whenever the user list changes.
  void _refreshRequests() {
    for (final u in _users) {
      if (u.isAdmin) continue; // only track employees
      _requested.add(u.uid);
      _liveShare.request(u.uid, widget.watcherUid);
    }
  }

  void _ingestLocations(List<UserLocation> list) {
    final map = {for (final l in list) l.uid: l};
    var needsGlide = false;
    for (final l in list) {
      final to = LatLng(l.lat, l.lng);
      _target[l.uid] = to;
      final shown = _shown[l.uid];
      if (shown == null) {
        _shown[l.uid] = to; // first fix — snap, don't glide
      } else if (_distanceDeg(shown, to) > _settleEps) {
        needsGlide = true;
      }
    }
    setState(() => _locs = map);
    if (needsGlide && !_glide.isAnimating) _glide.repeat();
  }

  // Exponential smoothing toward the target each frame; stops when settled.
  void _onGlideTick() {
    var moving = false;
    _target.forEach((uid, to) {
      final from = _shown[uid];
      if (from == null) {
        _shown[uid] = to;
        return;
      }
      if (_distanceDeg(from, to) <= _settleEps) {
        _shown[uid] = to;
        return;
      }
      moving = true;
      _shown[uid] = LatLng(
        from.latitude + (to.latitude - from.latitude) * 0.2,
        from.longitude + (to.longitude - from.longitude) * 0.2,
      );
    });
    setState(() {});
    if (!moving) _glide.stop();
  }

  static const double _settleEps = 0.0000015; // ~0.15 m in degrees
  double _distanceDeg(LatLng a, LatLng b) =>
      (a.latitude - b.latitude).abs() + (a.longitude - b.longitude).abs();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth > 820;
        final map = _buildMap();
        final list = _buildList();
        if (wide) {
          return Row(
            children: [
              Expanded(child: map),
              const VerticalDivider(width: 1),
              SizedBox(width: 360, child: list),
            ],
          );
        }
        return Column(
          children: [
            Expanded(child: map),
            const Divider(height: 1),
            SizedBox(height: 240, child: list),
          ],
        );
      },
    );
  }

  Widget _buildMap() {
    final scheme = Theme.of(context).colorScheme;
    final nameOf = {for (final u in _users) u.uid: u.name};

    return FlutterMap(
      mapController: _mapController,
      options: const MapOptions(initialCenter: _initialCenter, initialZoom: 12),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.inspireinfosol.geofens',
        ),
        CircleLayer(
          circles: [
            for (final g in _sites)
              CircleMarker(
                point: LatLng(g.lat, g.lng),
                radius: g.radius,
                useRadiusInMeter: true,
                color: Color(g.color).withValues(alpha: 0.15),
                borderColor: Color(g.color),
                borderStrokeWidth: 2,
              ),
          ],
        ),
        MarkerLayer(
          markers: [
            for (final entry in _shown.entries)
              if (_locs[entry.key] != null)
                Marker(
                  point: entry.value,
                  width: 130,
                  height: 62,
                  child: _UserMarker(
                    name: nameOf[entry.key] ?? entry.key,
                    loc: _locs[entry.key]!,
                    scheme: scheme,
                  ),
                ),
          ],
        ),
        const RichAttributionWidget(
          attributions: [TextSourceAttribution('© OpenStreetMap contributors')],
        ),
      ],
    );
  }

  Widget _buildList() {
    final siteName = {for (final g in _sites) g.id: g.name};
    if (_users.isEmpty) {
      return const Center(child: Text('No users registered yet.'));
    }
    return ListView.separated(
      itemCount: _users.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, i) {
        final u = _users[i];
        final loc = _locs[u.uid];
        final inside = loc?.inGeofenceId != null;
        final live = loc?.isLiveNow ?? false;
        final subtitle = loc == null
            ? 'No location yet'
            : inside
                ? 'At ${siteName[loc.inGeofenceId] ?? loc.inGeofenceId}'
                : 'Outside sites';
        final seen = loc?.updatedAt == null
            ? ''
            : ' • ${DateFormat.MMMd().add_jm().format(loc!.updatedAt!)}';
        return ListTile(
          leading: CircleAvatar(
            backgroundColor: inside
                ? Colors.green.withValues(alpha: 0.2)
                : Theme.of(context).colorScheme.surfaceContainerHighest,
            child: Icon(
              u.isAdmin ? Icons.shield_outlined : Icons.person_outline,
              color: inside ? Colors.green : null,
            ),
          ),
          title: Row(
            children: [
              Flexible(child: Text('${u.name}${u.isAdmin ? ' (admin)' : ''}')),
              if (live) ...[
                const SizedBox(width: 6),
                const _LiveDot(),
              ],
            ],
          ),
          subtitle: Text('$subtitle$seen'),
          onTap: loc == null
              ? null
              : () => _mapController.move(LatLng(loc.lat, loc.lng), 16),
        );
      },
    );
  }
}

/// Map marker: a pin (green inside a site, red outside) with a name chip, plus a
/// live ring while the user is actively streaming.
class _UserMarker extends StatelessWidget {
  const _UserMarker({
    required this.name,
    required this.loc,
    required this.scheme,
  });

  final String name;
  final UserLocation loc;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    final inside = loc.inGeofenceId != null;
    final color = inside ? Colors.green : scheme.error;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Stack(
          alignment: Alignment.center,
          children: [
            if (loc.isLiveNow)
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color.withValues(alpha: 0.18),
                  border: Border.all(color: color, width: 2),
                ),
              ),
            Icon(Icons.person_pin_circle, size: 32, color: color),
          ],
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: scheme.surface.withValues(alpha: 0.9),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            name,
            style: const TextStyle(fontSize: 11),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

/// A small pulsing green dot used as a "live now" badge.
class _LiveDot extends StatefulWidget {
  const _LiveDot();

  @override
  State<_LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<_LiveDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween(begin: 0.4, end: 1.0).animate(_c),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: const BoxDecoration(
              color: Colors.green,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 4),
          const Text('LIVE',
              style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: Colors.green)),
        ],
      ),
    );
  }
}
