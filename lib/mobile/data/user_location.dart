import 'location_category.dart';

/// A place the employee tracks. In the mock phase these live in memory; when we
/// wire the backend this maps 1:1 to a `userLocations/{id}` document.
///
/// [trackingEnabled] pauses geofencing without losing the place; [archived]
/// hides it from the main list but keeps its history.
class UserLocation {
  final String id;
  final String name;
  final LocationCategory category;
  final double lat;
  final double lng;

  /// Geofence radius in meters (50–1000). Below ~100 m raises GPS-jitter risk.
  final double radius;

  /// ARGB color for the map circle / avatar.
  final int color;
  final String notes;
  final bool archived;
  final bool trackingEnabled;

  const UserLocation({
    required this.id,
    required this.name,
    required this.category,
    required this.lat,
    required this.lng,
    required this.radius,
    required this.color,
    this.notes = '',
    this.archived = false,
    this.trackingEnabled = true,
  });

  UserLocation copyWith({
    String? name,
    LocationCategory? category,
    double? lat,
    double? lng,
    double? radius,
    int? color,
    String? notes,
    bool? archived,
    bool? trackingEnabled,
  }) =>
      UserLocation(
        id: id,
        name: name ?? this.name,
        category: category ?? this.category,
        lat: lat ?? this.lat,
        lng: lng ?? this.lng,
        radius: radius ?? this.radius,
        color: color ?? this.color,
        notes: notes ?? this.notes,
        archived: archived ?? this.archived,
        trackingEnabled: trackingEnabled ?? this.trackingEnabled,
      );
}
