/// A snapshot for the Live Activity screen. In the mock phase these values are
/// synthesized; when wired they come from geolocator + battery_plus + the
/// current open session.
class LiveStatus {
  final bool inside;
  final String? activeLocation;

  /// GPS horizontal accuracy in meters (lower is better).
  final double accuracyMeters;
  final double speedKmh;
  final String address;
  final int batteryPercent;
  final bool gpsOn;
  final double lat;
  final double lng;

  const LiveStatus({
    required this.inside,
    required this.activeLocation,
    required this.accuracyMeters,
    required this.speedKmh,
    required this.address,
    required this.batteryPercent,
    required this.gpsOn,
    required this.lat,
    required this.lng,
  });
}
