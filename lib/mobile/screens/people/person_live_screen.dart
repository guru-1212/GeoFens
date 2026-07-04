import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../../../core/constants.dart';
import '../../../core/models/app_user.dart';
import '../../../core/services/live_share_repository.dart';
import '../../../core/services/user_location_repository.dart';
import '../../../core/services/watch_zone_repository.dart';
import '../../widgets/battery_chip.dart';

/// Full-screen live view of ONE person you've been accepted to watch. Shows
/// their live location, the alert zones you've drawn for them (colored circles,
/// like the Places tab), your own position, and how far away they are. Drawing a
/// zone here registers it on their phone so you get an alert when they enter —
/// even when both apps are closed.
class PersonLiveScreen extends StatefulWidget {
  const PersonLiveScreen({
    super.key,
    required this.viewer,
    required this.ownerUid,
    required this.ownerName,
  });

  final AppUser viewer;
  final String ownerUid;
  final String ownerName;

  @override
  State<PersonLiveScreen> createState() => _PersonLiveScreenState();
}

class _PersonLiveScreenState extends State<PersonLiveScreen>
    with SingleTickerProviderStateMixin {
  final MapController _map = MapController();
  late final WatchZoneRepository _zones;
  late final LiveShareRepository _liveShare;
  late final UserLocationRepository _locRepo;

  static const _palette = [
    0xFF7C4DFF, 0xFF00A3A3, 0xFFEF4444, 0xFFE8A012, 0xFF2962FF,
  ];

  UserLocation? _loc;
  List<WatchZone> _myZones = const [];
  Position? _myPos;

  StreamSubscription<UserLocation?>? _locSub;
  StreamSubscription<List<WatchZone>>? _zoneSub;
  StreamSubscription<Position>? _myPosSub;
  Timer? _heartbeat;

  LatLng? _shown; // interpolated owner position
  LatLng? _targetPos;
  bool _centered = false;
  bool _refreshing = false;
  late final AnimationController _glide;

  @override
  void initState() {
    super.initState();
    _zones = context.read<WatchZoneRepository>();
    _liveShare = context.read<LiveShareRepository>();
    _locRepo = context.read<UserLocationRepository>();
    _glide = AnimationController(
        vsync: this, duration: const Duration(seconds: 1))
      ..addListener(_onGlide);

    _liveShare.request(widget.ownerUid, widget.viewer.uid);
    _heartbeat = Timer.periodic(const Duration(seconds: 20),
        (_) => _liveShare.request(widget.ownerUid, widget.viewer.uid));

    _locSub = _locRepo.watchOne(widget.ownerUid).listen(_onLoc,
        onError: (Object e) => debugPrint('owner loc error: $e'));
    _zoneSub = _zones.watchForPair(widget.viewer.uid, widget.ownerUid).listen(
        (l) => setState(() => _myZones = l),
        onError: (Object e) => debugPrint('zones error: $e'));

    _startMyLocation();
  }

  @override
  void dispose() {
    _locSub?.cancel();
    _zoneSub?.cancel();
    _myPosSub?.cancel();
    _heartbeat?.cancel();
    _liveShare.stop(widget.ownerUid);
    _glide.dispose();
    super.dispose();
  }

  void _onLoc(UserLocation? loc) {
    if (loc == null) return;
    final to = LatLng(loc.lat, loc.lng);
    _targetPos = to;
    _shown ??= to;
    if (!_centered) {
      _centered = true;
      _map.move(to, 15);
    } else if (_dist(_shown!, to) > 0.0000015 && !_glide.isAnimating) {
      _glide.repeat();
    }
    setState(() {
      _loc = loc;
      _refreshing = false; // a fresh point landed
    });
  }

  /// Refresh button → ask the tracked phone to push one fresh GPS fix now.
  Future<void> _refreshNow() async {
    setState(() => _refreshing = true);
    try {
      await _liveShare.requestRefresh(widget.ownerUid, widget.viewer.uid);
    } catch (_) {/* the spinner clears on timeout below */}
    // Clears early when the fresh point arrives in _onLoc; this is the fallback.
    Future.delayed(const Duration(seconds: 5), () {
      if (mounted) setState(() => _refreshing = false);
    });
  }

  void _onGlide() {
    final to = _targetPos, from = _shown;
    if (to == null || from == null) return;
    if (_dist(from, to) <= 0.0000015) {
      _shown = to;
      _glide.stop();
    } else {
      _shown = LatLng(from.latitude + (to.latitude - from.latitude) * 0.2,
          from.longitude + (to.longitude - from.longitude) * 0.2);
    }
    setState(() {});
  }

  double _dist(LatLng a, LatLng b) =>
      (a.latitude - b.latitude).abs() + (a.longitude - b.longitude).abs();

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
      ).listen((p) => setState(() => _myPos = p),
          onError: (Object _) {});
    } catch (_) {}
  }

  String? get _distanceLabel {
    final me = _myPos, loc = _loc;
    if (me == null || loc == null) return null;
    final m = Geolocator.distanceBetween(
        me.latitude, me.longitude, loc.lat, loc.lng);
    return m < 1000
        ? '${m.round()} m away'
        : '${(m / 1000).toStringAsFixed(1)} km away';
  }

  Future<void> _addZone() async {
    final center = _map.camera.center;
    final result = await showModalBottomSheet<_ZoneDraft>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _AddZoneSheet(index: _myZones.length),
    );
    if (result == null) return;
    try {
      await _zones.create(
        viewerUid: widget.viewer.uid,
        ownerUid: widget.ownerUid,
        ownerName: widget.ownerName,
        name: result.name,
        lat: center.latitude,
        lng: center.longitude,
        radius: result.radius,
        color: _palette[_myZones.length % _palette.length],
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                'Alert zone "${result.name}" set. You\'ll be notified when '
                '${widget.ownerName} enters it.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Could not add zone: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text("${widget.ownerName}'s live location",
                style: const TextStyle(fontSize: 17)),
            Row(
              children: [
                Flexible(
                  child: Text(
                    _loc == null
                        ? "You're viewing this person"
                        : (_loc!.isLiveNow ? 'Live now' : 'Last known') +
                            (_distanceLabel == null
                                ? ''
                                : ' • $_distanceLabel'),
                    style: TextStyle(
                        fontSize: 12, color: scheme.onSurfaceVariant),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (_loc?.battery != null) ...[
                  const SizedBox(width: 8),
                  BatteryChip(_loc!.battery!),
                ],
              ],
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh live location',
            onPressed: _refreshing ? null : _refreshNow,
            icon: _refreshing
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.my_location_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(child: _buildMap(scheme)),
          _buildZonePanel(scheme),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addZone,
        icon: const Icon(Icons.add_location_alt_rounded),
        label: const Text('Add zone'),
      ),
    );
  }

  Widget _buildMap(ColorScheme scheme) {
    return Stack(
      alignment: Alignment.center,
      children: [
        FlutterMap(
          mapController: _map,
          options: const MapOptions(
            initialCenter: LatLng(19.0760, 72.8777),
            initialZoom: 13,
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.inspireinfosol.geofens',
            ),
            CircleLayer(
              circles: [
                for (final z in _myZones)
                  CircleMarker(
                    point: LatLng(z.lat, z.lng),
                    radius: z.radius,
                    useRadiusInMeter: true,
                    color: Color(z.color).withValues(alpha: 0.15),
                    borderColor: Color(z.color),
                    borderStrokeWidth: 2,
                  ),
              ],
            ),
            MarkerLayer(
              markers: [
                if (_shown != null && _loc != null)
                  Marker(
                    point: _shown!,
                    width: 130,
                    height: 60,
                    child: _OwnerMarker(name: widget.ownerName, loc: _loc!),
                  ),
                if (_myPos != null)
                  Marker(
                    point: LatLng(_myPos!.latitude, _myPos!.longitude),
                    width: 60,
                    height: 40,
                    child: const _MeDot(),
                  ),
              ],
            ),
            const RichAttributionWidget(attributions: [
              TextSourceAttribution('© OpenStreetMap contributors')
            ]),
          ],
        ),
        // Crosshair showing where a new zone will be placed.
        IgnorePointer(
          child: Icon(Icons.add_location_alt_outlined,
              size: 34, color: scheme.primary.withValues(alpha: 0.55)),
        ),
      ],
    );
  }

  Widget _buildZonePanel(ColorScheme scheme) {
    return Container(
      constraints: const BoxConstraints(maxHeight: 170),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 4),
            child: Text('MY ALERT ZONES FOR ${widget.ownerName.toUpperCase()}',
                style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                    color: scheme.onSurfaceVariant)),
          ),
          if (_myZones.isEmpty)
            Padding(
              padding: const EdgeInsets.all(10),
              child: Text(
                'Center the map on a place and tap "Add zone" to get an alert '
                'when ${widget.ownerName} arrives there.',
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
              ),
            )
          else
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final z in _myZones)
                    ListTile(
                      dense: true,
                      leading: Icon(Icons.circle, size: 16, color: Color(z.color)),
                      title: Text(z.name),
                      subtitle: Text('${z.radius.round()} m radius'),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline_rounded, size: 20),
                        onPressed: () => _zones.delete(z.id),
                      ),
                      onTap: () => _map.move(LatLng(z.lat, z.lng), 16),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _ZoneDraft {
  const _ZoneDraft(this.name, this.radius);
  final String name;
  final double radius;
}

class _AddZoneSheet extends StatefulWidget {
  const _AddZoneSheet({required this.index});
  final int index;
  @override
  State<_AddZoneSheet> createState() => _AddZoneSheetState();
}

class _AddZoneSheetState extends State<_AddZoneSheet> {
  late final TextEditingController _name =
      TextEditingController(text: 'Zone ${widget.index + 1}');
  double _radius = AppDefaults.geofenceRadiusMeters;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, 4, 20, MediaQuery.of(context).viewInsets.bottom + 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('New alert zone',
              style: Theme.of(context)
                  .textTheme
                  .titleLarge
                  ?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text('Placed at the map center. You\'ll be alerted on entry.',
              style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 13)),
          const SizedBox(height: 14),
          TextField(
            controller: _name,
            autofocus: true,
            decoration: const InputDecoration(
                labelText: 'Zone name',
                prefixIcon: Icon(Icons.label_outline_rounded)),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Text('Radius', style: Theme.of(context).textTheme.labelLarge),
              const Spacer(),
              Text('${_radius.round()} m',
                  style: TextStyle(
                      color: Theme.of(context).colorScheme.primary,
                      fontWeight: FontWeight.w700)),
            ],
          ),
          Slider(
            value: _radius,
            min: AppDefaults.minGeofenceRadiusMeters,
            max: AppDefaults.maxGeofenceRadiusMeters,
            divisions: 18,
            label: '${_radius.round()} m',
            onChanged: (v) => setState(() => _radius = v),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () {
                final name = _name.text.trim();
                if (name.isEmpty) return;
                Navigator.pop(context, _ZoneDraft(name, _radius));
              },
              child: const Text('Add zone'),
            ),
          ),
        ],
      ),
    );
  }
}

class _OwnerMarker extends StatelessWidget {
  const _OwnerMarker({required this.name, required this.loc});
  final String name;
  final UserLocation loc;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final live = loc.isLiveNow;
    final color = live ? Colors.green : scheme.primary;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Stack(
          alignment: Alignment.center,
          children: [
            if (live)
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color.withValues(alpha: 0.18),
                  border: Border.all(color: color, width: 2),
                ),
              ),
            Icon(Icons.person_pin_circle, size: 34, color: color),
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

class _MeDot extends StatelessWidget {
  const _MeDot();
  @override
  Widget build(BuildContext context) {
    const blue = Color(0xFF2962FF);
    return Center(
      child: Container(
        width: 20,
        height: 20,
        decoration: BoxDecoration(
          color: blue,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 3),
          boxShadow: [
            BoxShadow(color: blue.withValues(alpha: 0.5), blurRadius: 8),
          ],
        ),
      ),
    );
  }
}
