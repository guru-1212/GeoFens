import 'package:cloud_firestore/cloud_firestore.dart';

import '../constants.dart';

/// Append-only enter/exit audit log at `events/{id}`.
///
/// Written by the employee app (foreground safety net + background geofence
/// isolate) whenever the user crosses a site boundary. A Cloud Function reacts
/// to each new event and pushes an FCM notification to the watching admins —
/// this is what lets Person 1 be alerted when Person 2 enters/leaves a radius,
/// even when both apps are closed.
class EventRepository {
  EventRepository({FirebaseFirestore? firestore})
      : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> get _events =>
      _db.collection(FsCollections.events);

  /// Logs a geofence transition. [type] is `'enter'` or `'exit'`. Coordinates
  /// are optional (a transition may fire without a fresh fix).
  Future<void> logGeofenceEvent({
    required String uid,
    required String type,
    required String geofenceId,
    required String geofenceName,
    double? lat,
    double? lng,
    String source = 'auto',
  }) async {
    await _events.add({
      'uid': uid,
      'type': type,
      'geofenceId': geofenceId,
      'geofenceName': geofenceName,
      'lat': lat,
      'lng': lng,
      'source': source,
      'at': FieldValue.serverTimestamp(),
    });
  }

  /// Logs an owner crossing a viewer-defined alert zone. `uid` is the owner (so
  /// the events create rule passes); a Cloud Function notifies [viewerUid].
  Future<void> logWatchZoneEvent({
    required String uid,
    required String viewerUid,
    required String zoneName,
    required String type,
    double? lat,
    double? lng,
  }) async {
    await _events.add({
      'uid': uid,
      'kind': 'watchZone',
      'viewerUid': viewerUid,
      'type': type,
      'geofenceName': zoneName,
      'lat': lat,
      'lng': lng,
      'source': 'auto',
      'at': FieldValue.serverTimestamp(),
    });
  }
}
