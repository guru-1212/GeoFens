import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../../../core/models/app_user.dart';
import '../../../core/services/live_share_repository.dart';
import '../../../core/services/share_repository.dart';
import '../../../core/services/user_location_repository.dart';
import '../../widgets/battery_chip.dart';
import '../../widgets/glass.dart';
import 'person_live_screen.dart';

/// People tab — consent model. You only see people who have accepted your
/// invite (or whose invite you accepted). "Share my location" invites someone
/// by their login email; they Accept/Reject in their own Requests list. Only an
/// accepted connection unlocks their live location and geofence alerts.
class PeopleScreen extends StatefulWidget {
  const PeopleScreen({super.key, required this.user});

  final AppUser user;

  @override
  State<PeopleScreen> createState() => _PeopleScreenState();
}

class _PeopleScreenState extends State<PeopleScreen>
    with SingleTickerProviderStateMixin {
  final MapController _map = MapController();
  late final ShareRepository _shares;
  late final LiveShareRepository _liveShare;
  late final UserLocationRepository _locRepo;

  static const LatLng _initialCenter = LatLng(19.0760, 72.8777);

  List<ShareConnection> _incoming = const []; // invites TO me (I'm viewer)
  List<ShareConnection> _visible = const []; // accepted; owners I may see
  List<ShareConnection> _outgoing = const []; // people I invited

  StreamSubscription<List<ShareConnection>>? _inSub, _visSub, _outSub;
  final Map<String, StreamSubscription<UserLocation?>> _locSubs = {};
  final Map<String, UserLocation> _locs = {};
  Timer? _heartbeat;

  final Map<String, LatLng> _shown = {};
  final Map<String, LatLng> _target = {};
  late final AnimationController _glide;

  // My own live position (for the "You" marker + distance to each person).
  Position? _myPos;
  StreamSubscription<Position>? _myPosSub;
  bool _centeredOnMe = false;

  static const double _settleEps = 0.0000015;

  String get _uid => widget.user.uid;

  @override
  void initState() {
    super.initState();
    _shares = context.read<ShareRepository>();
    _liveShare = context.read<LiveShareRepository>();
    _locRepo = context.read<UserLocationRepository>();
    _glide = AnimationController(
        vsync: this, duration: const Duration(seconds: 1))
      ..addListener(_onGlideTick);

    _inSub = _shares.watchIncomingRequests(_uid).listen(
        (l) => setState(() => _incoming = l),
        onError: (Object e) => debugPrint('incoming error: $e'));
    _visSub = _shares.watchSharingWithMe(_uid).listen((l) {
      setState(() => _visible = l);
      _reconcileOwners();
    }, onError: (Object e) => debugPrint('sharing-with-me error: $e'));
    _outSub = _shares.watchMyShares(_uid).listen(
        (l) => setState(() => _outgoing = l),
        onError: (Object e) => debugPrint('my-shares error: $e'));

    _heartbeat =
        Timer.periodic(const Duration(seconds: 20), (_) => _pingOwners());

    _startMyLocation();
  }

  /// Stream this phone's own GPS so we can show a "You" marker and compute how
  /// far each shared person is from me.
  Future<void> _startMyLocation() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return;
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        return;
      }
      _myPosSub = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high, distanceFilter: 10),
      ).listen((p) {
        if (!mounted) return;
        setState(() => _myPos = p);
        // Center on me the first time we get a fix.
        if (!_centeredOnMe) {
          _centeredOnMe = true;
          _map.move(LatLng(p.latitude, p.longitude), 14);
        }
      }, onError: (Object e) => debugPrint('my-location error: $e'));
    } catch (e) {
      debugPrint('startMyLocation failed: $e');
    }
  }

  /// Straight-line distance from me to [loc], formatted (m under 1 km, else km).
  String? _distanceLabel(UserLocation loc) {
    final me = _myPos;
    if (me == null) return null;
    final meters = Geolocator.distanceBetween(
        me.latitude, me.longitude, loc.lat, loc.lng);
    return meters < 1000
        ? '${meters.round()} m away'
        : '${(meters / 1000).toStringAsFixed(1)} km away';
  }

  @override
  void dispose() {
    _inSub?.cancel();
    _visSub?.cancel();
    _outSub?.cancel();
    _heartbeat?.cancel();
    _myPosSub?.cancel();
    for (final s in _locSubs.values) {
      s.cancel();
    }
    for (final c in _visible) {
      _liveShare.stop(c.ownerUid);
    }
    _glide.dispose();
    super.dispose();
  }

  /// Subscribe to each accepted owner's location doc; drop ones no longer shared.
  void _reconcileOwners() {
    final owners = {for (final c in _visible) c.ownerUid};
    for (final uid in owners) {
      if (_locSubs.containsKey(uid)) continue;
      _liveShare.request(uid, _uid);
      _locSubs[uid] = _locRepo.watchOne(uid).listen(
        (loc) => _onLoc(uid, loc),
        onError: (Object e) => debugPrint('loc($uid) error: $e'),
      );
    }
    for (final uid in _locSubs.keys.toList()) {
      if (owners.contains(uid)) continue;
      _locSubs.remove(uid)?.cancel();
      _liveShare.stop(uid);
      _locs.remove(uid);
      _shown.remove(uid);
      _target.remove(uid);
    }
  }

  void _pingOwners() {
    for (final c in _visible) {
      _liveShare.request(c.ownerUid, _uid);
    }
  }

  void _onLoc(String uid, UserLocation? loc) {
    if (loc == null) {
      setState(() => _locs.remove(uid));
      return;
    }
    final to = LatLng(loc.lat, loc.lng);
    _target[uid] = to;
    if (_shown[uid] == null) {
      _shown[uid] = to;
    } else if (_distDeg(_shown[uid]!, to) > _settleEps && !_glide.isAnimating) {
      _glide.repeat();
    }
    setState(() => _locs[uid] = loc);
  }

  void _onGlideTick() {
    var moving = false;
    _target.forEach((uid, to) {
      final from = _shown[uid];
      if (from == null || _distDeg(from, to) <= _settleEps) {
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

  double _distDeg(LatLng a, LatLng b) =>
      (a.latitude - b.latitude).abs() + (a.longitude - b.longitude).abs();

  // ---- actions --------------------------------------------------------------

  Future<void> _shareDialog() async {
    final controller = TextEditingController();
    final email = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Share my location'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
                "Enter the person's login email. They'll get a request to "
                'accept before they can see you.'),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: 'Email',
                prefixIcon: Icon(Icons.alternate_email_rounded),
              ),
              onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, controller.text.trim()),
              child: const Text('Send request')),
        ],
      ),
    );
    if (email == null || email.isEmpty) return;
    await _sendRequest(email);
  }

  Future<void> _sendRequest(String email) async {
    final messenger = ScaffoldMessenger.of(context);
    if (email.toLowerCase() == widget.user.email.toLowerCase()) {
      messenger.showSnackBar(
          const SnackBar(content: Text("That's your own email.")));
      return;
    }
    try {
      final target = await _shares.findUserByEmail(email);
      if (!mounted) return;
      if (target == null) {
        messenger.showSnackBar(
            SnackBar(content: Text('No GeoFens user with $email.')));
        return;
      }
      await _shares.sendRequest(owner: widget.user, viewer: target);
      if (!mounted) return;
      messenger.showSnackBar(
          SnackBar(content: Text('Request sent to ${target.name}.')));
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text('Could not send: $e')));
    }
  }

  Future<void> _accept(ShareConnection c) =>
      _shares.accept(c.ownerUid, c.viewerUid);
  Future<void> _reject(ShareConnection c) =>
      _shares.reject(c.ownerUid, c.viewerUid);
  Future<void> _revoke(ShareConnection c) =>
      _shares.remove(c.ownerUid, c.viewerUid);

  // ---- UI -------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Row(
            children: [
              const Icon(Icons.people_alt_rounded),
              const SizedBox(width: 8),
              Text('People',
                  style: Theme.of(context)
                      .textTheme
                      .titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800)),
              const Spacer(),
              FilledButton.tonalIcon(
                onPressed: _shareDialog,
                icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                label: const Text('Share'),
              ),
            ],
          ),
        ),
        SizedBox(height: 300, child: _map_()),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 100),
            children: [
              if (_incoming.isNotEmpty) ...[
                _sectionLabel('Requests'),
                for (final c in _incoming) _requestCard(c),
                const SizedBox(height: 8),
              ],
              _sectionLabel('Sharing with me'),
              if (_visible.isEmpty)
                _hint('No one is sharing their location with you yet.')
              else
                for (final c in _visible) _ownerTile(c),
              const SizedBox(height: 8),
              _sectionLabel("People I'm sharing with"),
              if (_outgoing.isEmpty)
                _hint('Tap Share to let someone see your location.')
              else
                for (final c in _outgoing) _outgoingTile(c),
            ],
          ),
        ),
      ],
    );
  }

  Widget _map_() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: FlutterMap(
          mapController: _map,
          options:
              const MapOptions(initialCenter: _initialCenter, initialZoom: 12),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.inspireinfosol.geofens',
            ),
            MarkerLayer(
              markers: [
                // Peers who share with me.
                for (final c in _visible)
                  if (_shown[c.ownerUid] != null && _locs[c.ownerUid] != null)
                    Marker(
                      point: _shown[c.ownerUid]!,
                      width: 130,
                      height: 62,
                      child: _PeerMarker(
                          name: c.ownerName, loc: _locs[c.ownerUid]!),
                    ),
                // My own location.
                if (_myPos != null)
                  Marker(
                    point: LatLng(_myPos!.latitude, _myPos!.longitude),
                    width: 90,
                    height: 56,
                    child: const _MeMarker(),
                  ),
              ],
            ),
            const RichAttributionWidget(attributions: [
              TextSourceAttribution('© OpenStreetMap contributors')
            ]),
          ],
        ),
      ),
    );
  }

  Widget _sectionLabel(String s) => Padding(
        padding: const EdgeInsets.fromLTRB(6, 10, 6, 6),
        child: Text(s.toUpperCase(),
            style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
                color: Theme.of(context).colorScheme.onSurfaceVariant)),
      );

  Widget _hint(String s) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Text(s,
            style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant)),
      );

  Widget _requestCard(ShareConnection c) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GlassCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: scheme.primary.withValues(alpha: 0.18),
                  child: Text(
                    (c.ownerName.isEmpty ? '?' : c.ownerName[0]).toUpperCase(),
                    style: TextStyle(
                        color: scheme.primary, fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${c.ownerName} wants to share their location',
                          style:
                              const TextStyle(fontWeight: FontWeight.w700)),
                      Text(c.ownerEmail,
                          style: TextStyle(
                              fontSize: 12.5,
                              color: scheme.onSurfaceVariant)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _reject(c),
                    child: const Text('Reject'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: () => _accept(c),
                    child: const Text('Accept'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _ownerTile(ShareConnection c) {
    final scheme = Theme.of(context).colorScheme;
    final loc = _locs[c.ownerUid];
    final live = loc?.isLiveNow ?? false;
    final inside = loc?.inGeofenceId != null;

    String subtitle;
    Color dot;
    if (loc == null) {
      subtitle = 'No location yet';
      dot = scheme.onSurfaceVariant;
    } else if (live) {
      subtitle = inside ? 'Live • at a site' : 'Live';
      dot = Colors.green;
    } else {
      subtitle = loc.updatedAt == null
          ? 'Last seen: unknown'
          : 'Last seen ${DateFormat.jm().format(loc.updatedAt!)}';
      dot = Colors.orange;
    }
    // Append how far they are from me, when both positions are known.
    if (loc != null) {
      final dist = _distanceLabel(loc);
      if (dist != null) subtitle = '$subtitle • $dist';
    }

    return ListTile(
      dense: true,
      leading: CircleAvatar(
        backgroundColor: dot.withValues(alpha: 0.18),
        child: Text((c.ownerName.isEmpty ? '?' : c.ownerName[0]).toUpperCase(),
            style: TextStyle(color: dot, fontWeight: FontWeight.w700)),
      ),
      title: Row(children: [
        Flexible(child: Text(c.ownerName)),
        if (live) ...[const SizedBox(width: 6), const _LiveDot()],
      ]),
      subtitle: Row(children: [
        Flexible(child: Text(subtitle, overflow: TextOverflow.ellipsis)),
        if (loc?.battery != null) ...[
          const SizedBox(width: 8),
          BatteryChip(loc!.battery!),
        ],
      ]),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () => Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => PersonLiveScreen(
          viewer: widget.user,
          ownerUid: c.ownerUid,
          ownerName: c.ownerName,
        ),
      )),
    );
  }

  Widget _outgoingTile(ShareConnection c) {
    final scheme = Theme.of(context).colorScheme;
    final accepted = c.isAccepted;
    return ListTile(
      dense: true,
      leading: Icon(
          accepted ? Icons.check_circle_rounded : Icons.hourglass_top_rounded,
          color: accepted ? Colors.green : scheme.onSurfaceVariant),
      title: Text(c.viewerEmail),
      subtitle: Text(accepted ? 'Accepted — can see you' : 'Pending'),
      trailing: IconButton(
        icon: const Icon(Icons.close_rounded, size: 20),
        tooltip: 'Stop sharing',
        onPressed: () => _revoke(c),
      ),
    );
  }
}

class _PeerMarker extends StatelessWidget {
  const _PeerMarker({required this.name, required this.loc});

  final String name;
  final UserLocation loc;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final inside = loc.inGeofenceId != null;
    final color = inside ? Colors.green : scheme.primary;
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
            color: scheme.surface.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(name,
              style: const TextStyle(fontSize: 11),
              overflow: TextOverflow.ellipsis),
        ),
      ],
    );
  }
}

/// The current user's own position: a blue dot with a "You" chip.
class _MeMarker extends StatelessWidget {
  const _MeMarker();

  @override
  Widget build(BuildContext context) {
    const blue = Color(0xFF2962FF);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            color: blue,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 3),
            boxShadow: [
              BoxShadow(color: blue.withValues(alpha: 0.5), blurRadius: 8),
            ],
          ),
        ),
        const SizedBox(height: 2),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
          decoration: BoxDecoration(
              color: blue, borderRadius: BorderRadius.circular(6)),
          child: const Text('You',
              style: TextStyle(
                  fontSize: 10,
                  color: Colors.white,
                  fontWeight: FontWeight.w700)),
        ),
      ],
    );
  }
}

class _LiveDot extends StatefulWidget {
  const _LiveDot();
  @override
  State<_LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<_LiveDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 900))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween(begin: 0.4, end: 1.0).animate(_c),
      child: Row(mainAxisSize: MainAxisSize.min, children: const [
        _GreenDot(),
        SizedBox(width: 4),
        Text('LIVE',
            style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: Colors.green)),
      ]),
    );
  }
}

class _GreenDot extends StatelessWidget {
  const _GreenDot();
  @override
  Widget build(BuildContext context) => Container(
        width: 8,
        height: 8,
        decoration:
            const BoxDecoration(color: Colors.green, shape: BoxShape.circle),
      );
}
