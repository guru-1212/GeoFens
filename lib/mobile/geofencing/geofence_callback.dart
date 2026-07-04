import 'dart:ui' show DartPluginRegistrant;

import 'package:battery_plus/battery_plus.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/widgets.dart';
import 'package:native_geofence/native_geofence.dart';

import '../../core/services/event_repository.dart';
import '../../core/services/notification_service.dart';
import '../../core/services/session_repository.dart';
import '../../core/services/watch_zone_repository.dart';
import '../../firebase_options.dart';

/// Top-level entrypoint invoked by native_geofence in a **background isolate**
/// when a geofence ENTER/EXIT fires — even if the app is terminated.
///
/// Must be a top-level (or static) function annotated with `vm:entry-point` so
/// the AOT compiler keeps it and the plugin can resolve it by handle.
@pragma('vm:entry-point')
Future<void> geofenceTriggered(GeofenceCallbackParams params) async {
  // This isolate has no Flutter engine wired up yet.
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();

  if (Firebase.apps.isEmpty) {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  }

  // Auth state is persisted; a fresh isolate may need a moment to restore it.
  final auth = FirebaseAuth.instance;
  var user = auth.currentUser;
  user ??= await auth
      .authStateChanges()
      .firstWhere((u) => u != null)
      .timeout(const Duration(seconds: 8), onTimeout: () => null);
  if (user == null) return; // not signed in — nothing to record

  final uid = user.uid;
  final repo = SessionRepository();
  final events = EventRepository();
  final watchZones = WatchZoneRepository();
  final now = DateTime.now();
  final loc = params.location;

  // Best-effort battery level to share with watchers on this transition.
  int? battery;
  try {
    battery = await Battery().batteryLevel;
  } catch (_) {/* unavailable in this isolate */}

  for (final g in params.geofences) {
    try {
      // Alert zones a viewer set for me: notify them, don't clock me in.
      if (g.id.startsWith('wz_')) {
        final zone = await watchZones.get(g.id.substring(3));
        if (zone == null) continue;
        await events.logWatchZoneEvent(
          uid: uid,
          viewerUid: zone.viewerUid,
          zoneName: zone.name,
          type: params.event == GeofenceEvent.enter ? 'enter' : 'exit',
          lat: loc?.latitude,
          lng: loc?.longitude,
        );
        continue;
      }
      final name = await repo.resolveGeofenceName(g.id);
      if (params.event == GeofenceEvent.enter) {
        await repo.clockIn(
            uid: uid, geofenceId: g.id, geofenceName: name, at: now);
        await repo.updateUserLocation(
          uid: uid,
          lat: loc?.latitude,
          lng: loc?.longitude,
          inGeofenceId: g.id,
          battery: battery,
        );
        // Audit event -> Cloud Function -> FCM to watching admins.
        await events.logGeofenceEvent(
          uid: uid,
          type: 'enter',
          geofenceId: g.id,
          geofenceName: name,
          lat: loc?.latitude,
          lng: loc?.longitude,
        );
        await NotificationService.clockedIn(name);
      } else if (params.event == GeofenceEvent.exit) {
        await repo.clockOut(uid: uid, geofenceId: g.id, at: now);
        await repo.updateUserLocation(
          uid: uid,
          lat: loc?.latitude,
          lng: loc?.longitude,
          inGeofenceId: null,
          battery: battery,
        );
        await events.logGeofenceEvent(
          uid: uid,
          type: 'exit',
          geofenceId: g.id,
          geofenceName: name,
          lat: loc?.latitude,
          lng: loc?.longitude,
        );
        await NotificationService.clockedOut(name);
      }
    } catch (e) {
      debugPrint('geofence handler error for ${g.id}: $e');
    }
  }
}
