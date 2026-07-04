import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../../core/models/app_user.dart';
import '../../core/models/geofence.dart';
import '../../core/services/geofence_repository.dart';
import '../widgets/geofence_editor_dialog.dart';

/// Admin screen to create/edit/delete geofenced work sites on a map.
/// Tap anywhere on the map to add a site; tap a marker (or the list) to edit.
class SitesScreen extends StatefulWidget {
  const SitesScreen({super.key, required this.user});

  final AppUser user;

  @override
  State<SitesScreen> createState() => _SitesScreenState();
}

class _SitesScreenState extends State<SitesScreen> {
  final MapController _mapController = MapController();

  // Default view: Mumbai (matches the asia-south1 region choice).
  static const LatLng _initialCenter = LatLng(19.0760, 72.8777);

  GeofenceRepository get _repo => context.read<GeofenceRepository>();

  Future<void> _createAt(LatLng point) async {
    final result = await showGeofenceEditor(
      context,
      lat: point.latitude,
      lng: point.longitude,
      isEdit: false,
    );
    if (result == null || result.delete) return;
    try {
      await _repo.create(
        name: result.name,
        lat: point.latitude,
        lng: point.longitude,
        radius: result.radius,
        color: result.color,
        createdBy: widget.user.uid,
      );
      _toast('Added "${result.name}"');
    } catch (e) {
      _toast('Could not save site: $e');
    }
  }

  Future<void> _editGeofence(Geofence g) async {
    final result = await showGeofenceEditor(
      context,
      lat: g.lat,
      lng: g.lng,
      isEdit: true,
      name: g.name,
      radius: g.radius,
      color: g.color,
      active: g.active,
    );
    if (result == null) return;
    try {
      if (result.delete) {
        await _repo.delete(g.id);
        _toast('Deleted "${g.name}"');
        return;
      }
      await _repo.update(g.copyWith(
        name: result.name,
        radius: result.radius,
        color: result.color,
        active: result.active,
      ));
      _toast('Saved "${result.name}"');
    } catch (e) {
      _toast('Could not update site: $e');
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  void _focus(Geofence g) => _mapController.move(LatLng(g.lat, g.lng), 15);

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Geofence>>(
      stream: _repo.watchAll(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(child: Text('Failed to load sites: ${snapshot.error}'));
        }
        final geofences = snapshot.data ?? const <Geofence>[];
        return LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth > 820;
            final map = _buildMap(geofences);
            if (wide) {
              return Row(
                children: [
                  Expanded(child: map),
                  const VerticalDivider(width: 1),
                  SizedBox(width: 340, child: _buildList(geofences)),
                ],
              );
            }
            return Scaffold(
              body: map,
              floatingActionButton: FloatingActionButton.extended(
                onPressed: () => _showListSheet(geofences),
                icon: const Icon(Icons.list),
                label: Text('${geofences.length} sites'),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildMap(List<Geofence> geofences) {
    final scheme = Theme.of(context).colorScheme;
    return Stack(
      children: [
        FlutterMap(
          mapController: _mapController,
          options: MapOptions(
            initialCenter: _initialCenter,
            initialZoom: 12,
            onTap: (tapPosition, point) => _createAt(point),
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.inspireinfosol.geofens',
            ),
            CircleLayer(
              circles: [
                for (final g in geofences)
                  CircleMarker(
                    point: LatLng(g.lat, g.lng),
                    radius: g.radius,
                    useRadiusInMeter: true,
                    color: Color(g.color)
                        .withValues(alpha: g.active ? 0.18 : 0.05),
                    borderColor:
                        Color(g.color).withValues(alpha: g.active ? 1 : 0.4),
                    borderStrokeWidth: 2,
                  ),
              ],
            ),
            MarkerLayer(
              markers: [
                for (final g in geofences)
                  Marker(
                    point: LatLng(g.lat, g.lng),
                    width: 44,
                    height: 44,
                    alignment: Alignment.topCenter,
                    child: GestureDetector(
                      onTap: () => _editGeofence(g),
                      child: Icon(Icons.location_on,
                          color: Color(g.color), size: 40),
                    ),
                  ),
              ],
            ),
            const RichAttributionWidget(
              attributions: [
                TextSourceAttribution('© OpenStreetMap contributors'),
              ],
            ),
          ],
        ),
        Positioned(
          top: 12,
          left: 12,
          child: Card(
            color: scheme.surface.withValues(alpha: 0.92),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Text('Tap the map to add a work site'),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildList(List<Geofence> geofences) {
    if (geofences.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'No work sites yet.\nTap anywhere on the map to add one.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return ListView.separated(
      itemCount: geofences.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, i) {
        final g = geofences[i];
        return ListTile(
          leading: CircleAvatar(backgroundColor: Color(g.color), radius: 12),
          title: Text(g.name),
          subtitle: Text(
            '${g.radius.round()} m • ${g.active ? "active" : "inactive"}',
          ),
          onTap: () => _focus(g),
          trailing: IconButton(
            tooltip: 'Edit',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => _editGeofence(g),
          ),
        );
      },
    );
  }

  void _showListSheet(List<Geofence> geofences) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => SizedBox(height: 400, child: _buildList(geofences)),
    );
  }
}
