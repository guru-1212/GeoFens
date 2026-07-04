/// App-wide constants: Firestore collection names and default values.
library;

/// Firestore collection / subcollection names. Single-sourced so the mobile app,
/// admin dashboard, and Cloud Functions all agree on the schema.
class FsCollections {
  static const String users = 'users';
  static const String geofences = 'geofences';
  static const String sessions = 'sessions';
  static const String events = 'events';
  static const String userLocations = 'userLocations';
  static const String liveShare = 'liveShare';
  static const String shares = 'shares';
  static const String watchZones = 'watchZones';
  static const String aggregates = 'aggregates';

  // aggregate subcollections
  static const String daily = 'daily';
  static const String weekly = 'weekly';
  static const String monthly = 'monthly';
}

/// Default tuning values for geofencing and reporting.
class AppDefaults {
  /// Default radius for a new geofence (meters). >=100 m reduces GPS-jitter
  /// false triggers while staying tight enough for a single building/site.
  static const double geofenceRadiusMeters = 150;

  /// Minimum radius the admin UI allows when drawing a geofence.
  static const double minGeofenceRadiusMeters = 100;

  /// Maximum radius the admin UI allows.
  static const double maxGeofenceRadiusMeters = 1000;

  /// Dwell/loitering delay (ms) before an ENTER transition is honoured, to
  /// debounce boundary jitter. Used when registering OS geofences.
  static const int loiteringDelayMs = 30000;
}
