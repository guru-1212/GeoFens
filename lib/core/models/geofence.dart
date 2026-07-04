import '../constants.dart';
import '../util/date_util.dart';
import '../util/parse.dart';

/// An admin-defined work location stored at `geofences/{id}`.
///
/// Employees' devices register these with the OS geofencing API; entering the
/// circle clocks them in, leaving clocks them out.
class Geofence {
  final String id;
  final String name;
  final double lat;
  final double lng;

  /// Radius in meters. The admin UI enforces
  /// [AppDefaults.minGeofenceRadiusMeters]..[AppDefaults.maxGeofenceRadiusMeters].
  final double radius;

  /// ARGB color used to render the circle on maps.
  final int color;

  final bool active;
  final String? createdBy;
  final DateTime? createdAt;

  /// Place category slug (office/home/gym/library/cafe/custom). Employee places
  /// carry this; legacy admin sites default to `custom`.
  final String category;

  /// Free-text note the owner adds (floor, wing, etc.).
  final String notes;

  /// Hidden from the main list but kept for history; not tracked while archived.
  final bool archived;

  const Geofence({
    required this.id,
    required this.name,
    required this.lat,
    required this.lng,
    required this.radius,
    this.color = 0xFF2962FF,
    this.active = true,
    this.createdBy,
    this.createdAt,
    this.category = 'custom',
    this.notes = '',
    this.archived = false,
  });

  Map<String, dynamic> toMap() => {
    'name': name,
    'lat': lat,
    'lng': lng,
    'radius': radius,
    'color': color,
    'active': active,
    'createdBy': createdBy,
    'category': category,
    'notes': notes,
    'archived': archived,
  };

  factory Geofence.fromMap(String id, Map<String, dynamic> map) => Geofence(
    id: id,
    name: asString(map['name']),
    lat: asDouble(map['lat']),
    lng: asDouble(map['lng']),
    radius: asDouble(map['radius'], AppDefaults.geofenceRadiusMeters),
    color: asInt(map['color'], 0xFF2962FF),
    active: asBool(map['active'], true),
    createdBy: map['createdBy'] as String?,
    createdAt: parseTimestamp(map['createdAt']),
    category: asString(map['category'], 'custom'),
    notes: asString(map['notes']),
    archived: asBool(map['archived'], false),
  );

  Geofence copyWith({
    String? name,
    double? lat,
    double? lng,
    double? radius,
    int? color,
    bool? active,
    String? category,
    String? notes,
    bool? archived,
  }) => Geofence(
    id: id,
    name: name ?? this.name,
    lat: lat ?? this.lat,
    lng: lng ?? this.lng,
    radius: radius ?? this.radius,
    color: color ?? this.color,
    active: active ?? this.active,
    createdBy: createdBy,
    createdAt: createdAt,
    category: category ?? this.category,
    notes: notes ?? this.notes,
    archived: archived ?? this.archived,
  );
}
