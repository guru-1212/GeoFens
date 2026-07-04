import 'package:native_geofence/native_geofence.dart' as ng;

import '../../core/constants.dart';
import 'geofence_callback.dart';

/// A circular region to register with the OS: the user's own places AND the
/// alert zones others have set for them (ids prefixed `wz_`).
typedef GeoRegion = ({String id, double lat, double lng, double radius});

/// Registers circular regions with the OS geofencing API and keeps the OS set
/// in sync with Firestore.
class GeofenceSyncService {
  bool _initialized = false;

  Future<void> initialize() async {
    if (_initialized) return;
    await ng.NativeGeofenceManager.instance.initialize();
    _initialized = true;
  }

  /// Diff the OS-registered geofences against [regions]: remove the ones no
  /// longer present, (re)create the current ones. Idempotent — safe to call on
  /// every change.
  Future<void> sync(List<GeoRegion> regions) async {
    await initialize();
    final mgr = ng.NativeGeofenceManager.instance;

    final registered = (await mgr.getRegisteredGeofenceIds()).toSet();
    final activeIds = regions.map((g) => g.id).toSet();

    for (final id in registered.difference(activeIds)) {
      await mgr.removeGeofenceById(id);
    }

    for (final g in regions) {
      await mgr.createGeofence(
        ng.Geofence(
          id: g.id,
          location: ng.Location(latitude: g.lat, longitude: g.lng),
          radiusMeters: g.radius,
          triggers: const {ng.GeofenceEvent.enter, ng.GeofenceEvent.exit},
          iosSettings: const ng.IosGeofenceSettings(initialTrigger: true),
          androidSettings: ng.AndroidGeofenceSettings(
            // Fire ENTER immediately if the user is already inside on register.
            initialTriggers: const {ng.GeofenceEvent.enter},
            // Coarser responsiveness saves battery (OS may still fire sooner).
            notificationResponsiveness:
                Duration(milliseconds: AppDefaults.loiteringDelayMs),
          ),
        ),
        geofenceTriggered,
      );
    }
  }

  /// Re-register after a device reboot (belt-and-braces for OEMs that don't
  /// autostart the geofence receiver).
  Future<void> reCreateAfterReboot() async {
    await initialize();
    await ng.NativeGeofenceManager.instance.reCreateAfterReboot();
  }

  Future<void> removeAll() async {
    await initialize();
    await ng.NativeGeofenceManager.instance.removeAllGeofences();
  }
}
