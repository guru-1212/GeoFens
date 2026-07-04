import 'package:permission_handler/permission_handler.dart';

/// The location-permission level relevant to geofence tracking.
enum TrackingPermission {
  /// No location access — tracking cannot run.
  denied,

  /// Foreground ("while in use") only — geofences won't fire reliably in the
  /// background; we must prompt for "Allow all the time".
  foregroundOnly,

  /// Background ("allow all the time") — geofencing works when backgrounded.
  background,
}

/// Thin wrapper around permission_handler for the tracking flow. The staged
/// rationale UI lives in the employee screen; this just reads/requests.
class TrackingPermissions {
  Future<TrackingPermission> status() async {
    if ((await Permission.locationAlways.status).isGranted) {
      return TrackingPermission.background;
    }
    if ((await Permission.locationWhenInUse.status).isGranted) {
      return TrackingPermission.foregroundOnly;
    }
    return TrackingPermission.denied;
  }

  Future<bool> get notificationsGranted async =>
      (await Permission.notification.status).isGranted;

  /// Step 1: foreground (fine) location.
  Future<PermissionStatus> requestWhenInUse() =>
      Permission.locationWhenInUse.request();

  /// Step 2: background ("Allow all the time"). On Android 10+ this may bounce
  /// the user to system settings; check [status] again afterwards.
  Future<PermissionStatus> requestAlways() =>
      Permission.locationAlways.request();

  /// Step 3: notifications (Android 13+).
  Future<PermissionStatus> requestNotifications() =>
      Permission.notification.request();

  /// Step 4: ask to be exempt from battery optimization (reliability).
  Future<PermissionStatus> requestBatteryExemption() =>
      Permission.ignoreBatteryOptimizations.request();

  /// Whether the OS will no longer show the dialog (user picked "Don't ask").
  Future<bool> get isPermanentlyDenied async =>
      (await Permission.locationWhenInUse.status).isPermanentlyDenied ||
      (await Permission.locationAlways.status).isPermanentlyDenied;

  Future<bool> openSettings() => openAppSettings();
}
