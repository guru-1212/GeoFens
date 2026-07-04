import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../../data/location_category.dart';
import '../../data/mock_store.dart';
import '../../data/user_location.dart';
import '../../state/tracking_controller.dart';
import '../../widgets/glass.dart';
import '../../widgets/ui_kit.dart';
import 'location_editor_screen.dart';

/// Location Management: the employee's personal geofence zones. Add, edit,
/// delete, archive and pause tracking per place.
class LocationsScreen extends StatelessWidget {
  const LocationsScreen({super.key});

  void _openEditor(BuildContext context, {UserLocation? existing}) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => LocationEditorScreen(existing: existing),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<MockStore>();
    final active = store.locations;
    final archived = store.archivedLocations;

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
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('My places',
                      style: Theme.of(context)
                          .textTheme
                          .headlineSmall
                          ?.copyWith(fontWeight: FontWeight.w700)),
                  Text('${active.length} tracked · auto clock-in',
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          fontSize: 13)),
                ],
              ),
            ),
            FilledButton.icon(
              onPressed: () => _openEditor(context),
              icon: const Icon(Icons.add_location_alt_rounded),
              label: const Text('Add'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        GlassCard(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              const Icon(Icons.bolt_rounded, color: Color(0xFF2962FF)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Arriving inside any active place clocks you in automatically; '
                  'leaving clocks you out.',
                  style: TextStyle(
                      fontSize: 12.5,
                      color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (active.isNotEmpty) ...[
          _PlacesMap(places: active),
          const SizedBox(height: 14),
        ],
        if (active.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 40),
            child: EmptyState(
              icon: Icons.add_location_alt_outlined,
              title: 'No places yet',
              message: 'Add your Office, Home or Gym to start tracking hours.',
            ),
          )
        else
          for (final l in active)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _LocationCard(
                loc: l,
                onEdit: () => _openEditor(context, existing: l),
              ),
            ),
        if (archived.isNotEmpty) ...[
          const SizedBox(height: 8),
          const MicroLabel('Archived'),
          const SizedBox(height: 10),
          for (final l in archived)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _LocationCard(
                loc: l,
                onEdit: () => _openEditor(context, existing: l),
              ),
            ),
        ],
      ],
      ),
    );
  }
}

class _LocationCard extends StatelessWidget {
  const _LocationCard({required this.loc, required this.onEdit});

  final UserLocation loc;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final store = context.read<MockStore>();
    final tracking = loc.trackingEnabled && !loc.archived;

    return GlassCard(
      padding: const EdgeInsets.all(14),
      onTap: onEdit,
      child: Row(
        children: [
          CategoryAvatar(icon: loc.category.icon, color: Color(loc.color)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(loc.name,
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 15)),
                const SizedBox(height: 2),
                Text(
                  '${loc.category.label} · ${loc.radius.round()} m'
                  '${loc.archived ? ' · archived' : tracking ? '' : ' · paused'}',
                  style: TextStyle(
                      color: scheme.onSurfaceVariant, fontSize: 12.5),
                ),
              ],
            ),
          ),
          if (!loc.archived)
            Switch(
              value: loc.trackingEnabled,
              onChanged: (_) => store.toggleTracking(loc.id),
            ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (v) {
              switch (v) {
                case 'edit':
                  onEdit();
                case 'archive':
                  store.archiveLocation(loc.id, archived: !loc.archived);
                case 'delete':
                  _confirmDelete(context, store);
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'edit', child: Text('Edit')),
              PopupMenuItem(
                value: 'archive',
                child: Text(loc.archived ? 'Unarchive' : 'Archive'),
              ),
              const PopupMenuItem(value: 'delete', child: Text('Delete')),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, MockStore store) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete location?'),
        content: Text('Remove "${loc.name}"? Its past sessions are kept.'),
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
    if (ok == true) store.deleteLocation(loc.id);
  }
}

/// A read-only map overview of all active places, each drawn as its colored
/// radius circle with a matching pin.
class _PlacesMap extends StatelessWidget {
  const _PlacesMap({required this.places});

  final List<UserLocation> places;

  @override
  Widget build(BuildContext context) {
    final points = [for (final p in places) LatLng(p.lat, p.lng)];
    final single = points.length == 1;

    return GlassCard(
      padding: const EdgeInsets.all(6),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          height: 210,
          child: Stack(
            children: [
              FlutterMap(
                options: MapOptions(
                  initialCenter: points.isEmpty ? const LatLng(0, 0) : points.first,
                  initialZoom: 15,
                  initialCameraFit: single || points.isEmpty
                      ? null
                      : CameraFit.bounds(
                          bounds: LatLngBounds.fromPoints(points),
                          padding: const EdgeInsets.all(40),
                        ),
                  // Pan + pinch-zoom to explore all places; rotation disabled.
                  interactionOptions: const InteractionOptions(
                    flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                  ),
                ),
                children: [
                  TileLayer(
                    urlTemplate:
                        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'com.inspireinfosol.geofens',
                  ),
                  CircleLayer(
                    circles: [
                      for (final p in places)
                        CircleMarker(
                          point: LatLng(p.lat, p.lng),
                          radius: p.radius,
                          useRadiusInMeter: true,
                          color: Color(p.color).withValues(alpha: 0.18),
                          borderColor: Color(p.color),
                          borderStrokeWidth: 2,
                        ),
                    ],
                  ),
                  MarkerLayer(
                    markers: [
                      for (final p in places)
                        Marker(
                          point: LatLng(p.lat, p.lng),
                          width: 34,
                          height: 34,
                          alignment: Alignment.topCenter,
                          child: Icon(Icons.location_on,
                              color: Color(p.color), size: 30, shadows: const [
                            Shadow(
                                blurRadius: 6,
                                color: Colors.black38,
                                offset: Offset(0, 2))
                          ]),
                        ),
                    ],
                  ),
                ],
              ),
              Positioned(
                left: 10,
                top: 10,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .surface
                        .withValues(alpha: 0.85),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${places.length} place${places.length == 1 ? '' : 's'} · radius shown',
                    style: const TextStyle(
                        fontSize: 11, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
