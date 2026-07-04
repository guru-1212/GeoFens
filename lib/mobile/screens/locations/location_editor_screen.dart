import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../../data/location_category.dart';
import '../../data/mock_store.dart';
import '../../data/user_location.dart';
import '../../state/tracking_controller.dart';

const _presetColors = <int>[
  0xFF2962FF,
  0xFF00C853,
  0xFFFF6D00,
  0xFFAA00FF,
  0xFFC51162,
  0xFF00B8D4,
];

/// Map-based create/edit screen for a work location.
///
/// The pin is fixed at the screen center; panning the map moves it (that's the
/// "drag marker"). A translucent circle previews the geofence radius. Supports
/// place search, jump-to-current-location and a satellite/normal toggle.
class LocationEditorScreen extends StatefulWidget {
  const LocationEditorScreen({super.key, this.existing});

  final UserLocation? existing;

  @override
  State<LocationEditorScreen> createState() => _LocationEditorScreenState();
}

class _LocationEditorScreenState extends State<LocationEditorScreen> {
  final _map = MapController();
  final _name = TextEditingController();
  final _notes = TextEditingController();
  final _search = TextEditingController();

  late LatLng _center;
  late double _radius;
  late LocationCategory _category;
  late int _color;
  bool _satellite = false;
  bool _searching = false;
  bool _locating = false;

  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _center = LatLng(e?.lat ?? 12.9716, e?.lng ?? 77.5946);
    _radius = e?.radius ?? 150;
    _category = e?.category ?? LocationCategory.office;
    _color = e?.color ?? _category.defaultColor;
    _name.text = e?.name ?? '';
    _notes.text = e?.notes ?? '';
    // For a NEW place, jump to the user's real location so the geofence is
    // saved where they actually are (not the default map center).
    if (!_isEdit) {
      WidgetsBinding.instance.addPostFrameCallback(
          (_) => _useCurrentLocation(initial: true));
    }
  }

  @override
  void dispose() {
    _map.dispose();
    _name.dispose();
    _notes.dispose();
    _search.dispose();
    super.dispose();
  }

  void _snack(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  /// Centre the map on the device's current location. When [initial] (the
  /// auto-locate on open), failures stay silent so we just keep the default.
  Future<void> _useCurrentLocation({bool initial = false}) async {
    if (mounted) setState(() => _locating = true);
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        if (!initial) _snack('Turn on location services to use this.');
        return;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        if (!initial) _snack('Location permission denied.');
        return;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings:
            const LocationSettings(accuracy: LocationAccuracy.high),
      );
      if (!mounted) return;
      final c = LatLng(pos.latitude, pos.longitude);
      setState(() => _center = c);
      _map.move(c, 16);
    } catch (_) {
      if (!initial) _snack('Could not get your location.');
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _runSearch() async {
    final q = _search.text.trim();
    if (q.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() => _searching = true);
    try {
      final res = await Geocoding().locationFromAddress(q);
      if (res.isEmpty) {
        _snack('No place found for "$q".');
      } else {
        final c = LatLng(res.first.latitude, res.first.longitude);
        setState(() => _center = c);
        _map.move(c, 16);
      }
    } catch (_) {
      _snack('Search is unavailable right now.');
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      _snack('Give this place a name.');
      return;
    }
    final store = context.read<MockStore>();
    final tracking = context.read<TrackingController>();
    final loc = UserLocation(
      id: widget.existing?.id ?? store.newId(),
      name: name,
      category: _category,
      lat: _center.latitude,
      lng: _center.longitude,
      radius: _radius,
      color: _color,
      notes: _notes.text.trim(),
      archived: widget.existing?.archived ?? false,
      trackingEnabled: widget.existing?.trackingEnabled ?? true,
    );
    if (_isEdit) {
      store.updateLocation(loc);
    } else {
      store.addLocation(loc);
    }
    Navigator.of(context).pop();
    _snack(_isEdit ? 'Location updated' : '"$name" saved · auto clock-in ready');
    // Once the new place has synced to the geofence stream, run a foreground
    // check so a place created where you're standing clocks you in right away.
    Future.delayed(const Duration(seconds: 2), tracking.evaluateNow);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit ? 'Edit location' : 'New location'),
        actions: [
          if (_isEdit)
            IconButton(
              tooltip: 'Delete',
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: _confirmDelete,
            ),
        ],
      ),
      body: Column(
        children: [
          SizedBox(height: 330, child: _buildMap(scheme)),
          Expanded(child: _buildForm(scheme)),
        ],
      ),
    );
  }

  Widget _buildMap(ColorScheme scheme) {
    return Stack(
      children: [
        FlutterMap(
          mapController: _map,
          options: MapOptions(
            initialCenter: _center,
            initialZoom: 15,
            minZoom: 3,
            maxZoom: 18,
            onPositionChanged: (camera, hasGesture) {
              if (hasGesture) setState(() => _center = camera.center);
            },
            onTap: (_, latlng) {
              setState(() => _center = latlng);
              _map.move(latlng, _map.camera.zoom);
            },
          ),
          children: [
            TileLayer(
              urlTemplate: _satellite
                  ? 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}'
                  : 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.inspireinfosol.geofens',
            ),
            CircleLayer(
              circles: [
                CircleMarker(
                  point: _center,
                  radius: _radius,
                  useRadiusInMeter: true,
                  color: Color(_color).withValues(alpha: 0.18),
                  borderColor: Color(_color),
                  borderStrokeWidth: 2,
                ),
              ],
            ),
          ],
        ),
        // Fixed center pin (tip points at the exact center).
        IgnorePointer(
          child: Center(
            child: Transform.translate(
              offset: const Offset(0, -20),
              child: Icon(Icons.location_on,
                  size: 46, color: Color(_color), shadows: const [
                Shadow(blurRadius: 8, color: Colors.black38, offset: Offset(0, 3))
              ]),
            ),
          ),
        ),
        // Search bar.
        Positioned(
          top: 10,
          left: 10,
          right: 10,
          child: Material(
            elevation: 3,
            borderRadius: BorderRadius.circular(14),
            color: scheme.surface,
            child: TextField(
              controller: _search,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _runSearch(),
              decoration: InputDecoration(
                hintText: 'Search a place…',
                prefixIcon: _searching
                    ? const Padding(
                        padding: EdgeInsets.all(12),
                        child: SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2)),
                      )
                    : const Icon(Icons.search_rounded),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
                contentPadding: const EdgeInsets.symmetric(vertical: 4),
              ),
            ),
          ),
        ),
        // Map-type + current-location controls.
        Positioned(
          right: 10,
          bottom: 10,
          child: Column(
            children: [
              _mapButton(
                icon: _satellite ? Icons.map_rounded : Icons.satellite_alt_rounded,
                tooltip: _satellite ? 'Normal' : 'Satellite',
                onTap: () => setState(() => _satellite = !_satellite),
              ),
              const SizedBox(height: 10),
              _mapButton(
                icon: Icons.my_location_rounded,
                tooltip: 'Current location',
                busy: _locating,
                onTap: _useCurrentLocation,
                filled: true,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _mapButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
    bool filled = false,
    bool busy = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: filled ? scheme.primary : scheme.surface,
      shape: const CircleBorder(),
      elevation: 3,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: busy ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.all(11),
          child: busy
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : Icon(icon,
                  color: filled ? Colors.white : scheme.onSurface, size: 22),
        ),
      ),
    );
  }

  Widget _buildForm(ColorScheme scheme) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Name',
            hintText: 'e.g. HQ Office',
            prefixIcon: Icon(Icons.badge_outlined),
          ),
        ),
        const SizedBox(height: 18),
        Text('Category', style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final c in LocationCategory.values)
              ChoiceChip(
                selected: _category == c,
                avatar: Text(c.emoji, style: const TextStyle(fontSize: 15)),
                label: Text(c.label),
                onSelected: (_) => setState(() {
                  _category = c;
                  _color = c.defaultColor;
                }),
              ),
          ],
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            Text('Radius', style: Theme.of(context).textTheme.labelLarge),
            const Spacer(),
            Text('${_radius.round()} m',
                style: TextStyle(
                    color: scheme.primary, fontWeight: FontWeight.w700)),
          ],
        ),
        Slider(
          value: _radius,
          min: 50,
          max: 1000,
          divisions: 19,
          label: '${_radius.round()} m',
          onChanged: (v) => setState(() => _radius = v),
        ),
        if (_radius < 100)
          Text(
            'Tip: radii under 100 m can cause GPS-jitter false triggers.',
            style: TextStyle(color: scheme.tertiary, fontSize: 12),
          ),
        const SizedBox(height: 16),
        Text('Circle color', style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 10),
        Wrap(
          spacing: 12,
          children: [
            for (final c in _presetColors)
              GestureDetector(
                onTap: () => setState(() => _color = c),
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: Color(c),
                    shape: BoxShape.circle,
                    border: _color == c
                        ? Border.all(color: scheme.onSurface, width: 3)
                        : null,
                  ),
                  child: _color == c
                      ? const Icon(Icons.check, color: Colors.white, size: 16)
                      : null,
                ),
              ),
          ],
        ),
        const SizedBox(height: 18),
        TextField(
          controller: _notes,
          maxLines: 2,
          decoration: const InputDecoration(
            labelText: 'Notes (optional)',
            hintText: 'e.g. 3rd floor, east wing',
            prefixIcon: Icon(Icons.sticky_note_2_outlined),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Lat ${_center.latitude.toStringAsFixed(5)}, '
          'Lng ${_center.longitude.toStringAsFixed(5)}',
          style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
        ),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: _save,
          icon: const Icon(Icons.check_rounded),
          label: Text(_isEdit ? 'Save changes' : 'Save location'),
        ),
      ],
    );
  }

  Future<void> _confirmDelete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete location?'),
        content: Text(
            'Remove "${widget.existing!.name}"? Its past sessions are kept.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      context.read<MockStore>().deleteLocation(widget.existing!.id);
      Navigator.of(context).pop();
    }
  }
}
