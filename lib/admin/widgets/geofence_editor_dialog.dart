import 'package:flutter/material.dart';

import '../../core/constants.dart';

/// Default geofence color (also the first preset below).
const kDefaultGeofenceColor = 0xFF2962FF;

/// Preset circle colors for geofences (ARGB ints).
const kGeofenceColors = <int>[
  0xFF2962FF, // blue
  0xFF00C853, // green
  0xFFFF6D00, // orange
  0xFFAA00FF, // purple
  0xFFC51162, // pink
  0xFF00B8D4, // cyan
];

/// Result of the geofence editor. [delete] is true when the user chose to
/// delete an existing geofence (the other fields are then irrelevant).
class GeofenceEditorResult {
  const GeofenceEditorResult({
    required this.name,
    required this.radius,
    required this.color,
    required this.active,
    this.delete = false,
  });

  final String name;
  final double radius;
  final int color;
  final bool active;
  final bool delete;
}

/// Shows the create/edit dialog for a geofence at [lat],[lng].
Future<GeofenceEditorResult?> showGeofenceEditor(
  BuildContext context, {
  required double lat,
  required double lng,
  required bool isEdit,
  String name = '',
  double radius = AppDefaults.geofenceRadiusMeters,
  int color = kDefaultGeofenceColor,
  bool active = true,
}) {
  return showDialog<GeofenceEditorResult>(
    context: context,
    builder: (_) => _GeofenceEditorDialog(
      lat: lat,
      lng: lng,
      isEdit: isEdit,
      initialName: name,
      initialRadius: radius,
      initialColor: color,
      initialActive: active,
    ),
  );
}

class _GeofenceEditorDialog extends StatefulWidget {
  const _GeofenceEditorDialog({
    required this.lat,
    required this.lng,
    required this.isEdit,
    required this.initialName,
    required this.initialRadius,
    required this.initialColor,
    required this.initialActive,
  });

  final double lat;
  final double lng;
  final bool isEdit;
  final String initialName;
  final double initialRadius;
  final int initialColor;
  final bool initialActive;

  @override
  State<_GeofenceEditorDialog> createState() => _GeofenceEditorDialogState();
}

class _GeofenceEditorDialogState extends State<_GeofenceEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name =
      TextEditingController(text: widget.initialName);
  late double _radius = widget.initialRadius.clamp(
    AppDefaults.minGeofenceRadiusMeters,
    AppDefaults.maxGeofenceRadiusMeters,
  );
  late int _color = widget.initialColor;
  late bool _active = widget.initialActive;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.of(context).pop(
      GeofenceEditorResult(
        name: _name.text.trim(),
        radius: _radius,
        color: _color,
        active: _active,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.isEdit ? 'Edit work site' : 'New work site'),
      content: SizedBox(
        width: 380,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextFormField(
                controller: _name,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Name (e.g. HQ Office)',
                  prefixIcon: Icon(Icons.badge_outlined),
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Enter a name' : null,
              ),
              const SizedBox(height: 16),
              Text('Radius: ${_radius.round()} m',
                  style: Theme.of(context).textTheme.labelLarge),
              Slider(
                value: _radius,
                min: AppDefaults.minGeofenceRadiusMeters,
                max: AppDefaults.maxGeofenceRadiusMeters,
                divisions: 18,
                label: '${_radius.round()} m',
                onChanged: (v) => setState(() => _radius = v),
              ),
              const SizedBox(height: 8),
              Text('Color', style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: 8),
              Wrap(
                spacing: 10,
                children: [
                  for (final c in kGeofenceColors)
                    GestureDetector(
                      onTap: () => setState(() => _color = c),
                      child: CircleAvatar(
                        backgroundColor: Color(c),
                        radius: 16,
                        child: _color == c
                            ? const Icon(Icons.check,
                                color: Colors.white, size: 18)
                            : null,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Active (tracked)'),
                value: _active,
                onChanged: (v) => setState(() => _active = v),
              ),
              Text(
                'Lat ${widget.lat.toStringAsFixed(5)}, '
                'Lng ${widget.lng.toStringAsFixed(5)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
      actions: [
        if (widget.isEdit)
          TextButton.icon(
            onPressed: () => Navigator.of(context).pop(
              GeofenceEditorResult(
                name: _name.text.trim(),
                radius: _radius,
                color: _color,
                active: _active,
                delete: true,
              ),
            ),
            icon: const Icon(Icons.delete_outline),
            label: const Text('Delete'),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
          ),
        const Spacer(),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
      actionsAlignment: MainAxisAlignment.spaceBetween,
    );
  }
}
