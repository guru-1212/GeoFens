import 'dart:async';

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/material.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';

import '../../data/format.dart';
import '../../data/mock_store.dart';
import '../../widgets/glass.dart';
import '../../widgets/ui_kit.dart';

/// Live Activity: a real-time snapshot while the app is open — live GPS
/// accuracy, speed, address, inside/outside, running session and battery.
///
/// Foreground-only by design: continuous background GPS would drain the battery
/// and isn't how geofencing works.
class LiveActivityScreen extends StatefulWidget {
  const LiveActivityScreen({super.key});

  @override
  State<LiveActivityScreen> createState() => _LiveActivityScreenState();
}

class _LiveActivityScreenState extends State<LiveActivityScreen> {
  final Battery _battery = Battery();
  StreamSubscription<Position>? _posSub;
  StreamSubscription<BatteryState>? _batSub;
  Timer? _ticker;

  Position? _pos;
  int _batteryPct = -1;
  bool _gpsOn = true;
  String _address = 'Locating…';
  String? _permissionMsg;
  DateTime? _lastGeocode;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(
        const Duration(seconds: 1), (_) => mounted ? setState(() {}) : null);
    _startBattery();
    _startLocation();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _posSub?.cancel();
    _batSub?.cancel();
    super.dispose();
  }

  Future<void> _startBattery() async {
    try {
      final lvl = await _battery.batteryLevel;
      if (mounted) setState(() => _batteryPct = lvl);
    } catch (_) {}
    _batSub = _battery.onBatteryStateChanged.listen((_) async {
      try {
        final lvl = await _battery.batteryLevel;
        if (mounted) setState(() => _batteryPct = lvl);
      } catch (_) {}
    });
  }

  Future<void> _startLocation() async {
    _gpsOn = await Geolocator.isLocationServiceEnabled();
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    if (perm == LocationPermission.denied ||
        perm == LocationPermission.deniedForever) {
      if (mounted) {
        setState(() => _permissionMsg = 'Location permission is off.');
      }
      return;
    }
    if (mounted) setState(() => _permissionMsg = null);
    _posSub = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 0,
      ),
    ).listen((p) {
      if (!mounted) return;
      setState(() => _pos = p);
      _maybeGeocode(p);
    }, onError: (Object _) {});
  }

  Future<void> _maybeGeocode(Position p) async {
    final now = DateTime.now();
    if (_lastGeocode != null &&
        now.difference(_lastGeocode!) < const Duration(seconds: 12)) {
      return;
    }
    _lastGeocode = now;
    try {
      final places = await Geocoding().placemarkFromCoordinates(
        p.latitude,
        p.longitude,
      );
      if (!mounted || places.isEmpty) return;
      final m = places.first;
      final parts = [
        m.name,
        m.subLocality,
        m.locality,
        m.postalCode,
      ].where((s) => s != null && s.trim().isNotEmpty).toList();
      setState(() => _address = parts.join(', '));
    } catch (_) {/* geocoding unavailable — keep last address */}
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<MockStore>();
    final open = store.openSession;
    final session =
        open == null ? Duration.zero : open.durationAsOf(DateTime.now());
    final scheme = Theme.of(context).colorScheme;
    final inside = store.isClockedIn;
    final inColor =
        inside ? const Color(0xFF00C853) : const Color(0xFFEF4444);

    final speedKmh =
        _pos == null ? 0.0 : (_pos!.speed.isNaN ? 0.0 : _pos!.speed * 3.6);
    final accuracy = _pos?.accuracy;

    return Scaffold(
      appBar: AppBar(title: const Text('Live activity')),
      body: AuroraBackground(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_permissionMsg != null) _permissionBanner(scheme),
            GlassCard(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Container(
                    width: 96,
                    height: 96,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: inColor.withValues(alpha: 0.14),
                      border: Border.all(color: inColor, width: 3),
                    ),
                    child: Icon(
                        inside
                            ? Icons.location_on_rounded
                            : Icons.location_searching_rounded,
                        color: inColor,
                        size: 44),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    inside
                        ? 'Inside ${store.activeSite?.name ?? 'a place'}'
                        : 'Outside any place',
                    style: Theme.of(context)
                        .textTheme
                        .titleLarge
                        ?.copyWith(fontWeight: FontWeight.w700),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 4),
                  Text(_address,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: scheme.onSurfaceVariant)),
                  const SizedBox(height: 16),
                  StatusPill(
                    label: open == null
                        ? 'Not clocked in'
                        : 'Session ${fmtDur(session, seconds: true)}',
                    color: inColor,
                    live: inside,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                    child: StatTile(
                        label: 'GPS accuracy',
                        value: accuracy == null
                            ? '—'
                            : '±${accuracy.round()} m',
                        icon: Icons.gps_fixed_rounded,
                        color: const Color(0xFF00A3A3))),
                const SizedBox(width: 10),
                Expanded(
                    child: StatTile(
                        label: 'Speed',
                        value: '${speedKmh.toStringAsFixed(1)} km/h',
                        icon: Icons.speed_rounded,
                        color: const Color(0xFF7C4DFF))),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                    child: StatTile(
                        label: 'Battery',
                        value: _batteryPct < 0 ? '—' : '$_batteryPct%',
                        icon: Icons.battery_5_bar_rounded,
                        color: (_batteryPct >= 0 && _batteryPct < 20)
                            ? const Color(0xFFEF4444)
                            : const Color(0xFF00C853))),
                const SizedBox(width: 10),
                Expanded(
                    child: StatTile(
                        label: 'GPS status',
                        value: _gpsOn ? 'On' : 'Off',
                        icon: _gpsOn
                            ? Icons.satellite_alt_rounded
                            : Icons.gps_off_rounded,
                        color: _gpsOn
                            ? const Color(0xFF00C853)
                            : const Color(0xFFEF4444))),
              ],
            ),
            const SizedBox(height: 10),
            StatTile(
              label: 'Coordinates',
              value: _pos == null
                  ? 'Locating…'
                  : '${_pos!.latitude.toStringAsFixed(4)}, ${_pos!.longitude.toStringAsFixed(4)}',
              icon: Icons.my_location_rounded,
            ),
            const SizedBox(height: 14),
            GlassCard(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Icon(Icons.info_outline_rounded,
                      color: scheme.onSurfaceVariant, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Live metrics update while this screen is open. Automatic '
                      'clock-in/out keeps working in the background even when it '
                      'is closed.',
                      style: TextStyle(
                          fontSize: 12.5, color: scheme.onSurfaceVariant),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _permissionBanner(ColorScheme scheme) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: GlassCard(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            const Icon(Icons.location_disabled_rounded, color: Color(0xFFE8A012)),
            const SizedBox(width: 10),
            Expanded(
              child: Text('$_permissionMsg Enable it to see live metrics.',
                  style: const TextStyle(fontSize: 12.5)),
            ),
            TextButton(
              onPressed: () => Geolocator.openAppSettings(),
              child: const Text('Settings'),
            ),
          ],
        ),
      ),
    );
  }
}
