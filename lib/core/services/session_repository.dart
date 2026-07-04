import 'package:cloud_firestore/cloud_firestore.dart';

import '../constants.dart';
import '../models/work_session.dart';
import '../util/date_util.dart';

/// Clock-in/out session logic, shared by the background geofence handler and the
/// employee UI (manual clock-out fallback).
///
/// Invariant: at most one **open** session (clockOut == null) per user.
class SessionRepository {
  SessionRepository({FirebaseFirestore? firestore})
      : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> get _sessions =>
      _db.collection(FsCollections.sessions);
  CollectionReference<Map<String, dynamic>> get _geofences =>
      _db.collection(FsCollections.geofences);
  CollectionReference<Map<String, dynamic>> get _userLocations =>
      _db.collection(FsCollections.userLocations);

  /// Live open-session stream for the signed-in employee's status UI.
  Stream<WorkSession?> watchOpenSession(String uid) {
    return _sessions
        .where('uid', isEqualTo: uid)
        .where('clockOut', isNull: true)
        .snapshots()
        .map((q) => q.docs.isEmpty
            ? null
            : WorkSession.fromMap(q.docs.first.id, q.docs.first.data()));
  }

  Future<WorkSession?> getOpenSession(String uid) async {
    final q = await _sessions
        .where('uid', isEqualTo: uid)
        .where('clockOut', isNull: true)
        .limit(1)
        .get();
    return q.docs.isEmpty
        ? null
        : WorkSession.fromMap(q.docs.first.id, q.docs.first.data());
  }

  /// Resolves a geofence's display name (falls back to the id).
  Future<String> resolveGeofenceName(String id) async {
    try {
      final d = await _geofences.doc(id).get();
      return (d.data()?['name'] as String?) ?? id;
    } catch (_) {
      return id;
    }
  }

  /// Clock in at [geofenceId]. If already clocked in at the same site, no-op; if
  /// clocked in elsewhere (overlapping sites), the previous session is closed
  /// first so there's never more than one open session.
  Future<void> clockIn({
    required String uid,
    required String geofenceId,
    String? geofenceName,
    required DateTime at,
    String source = 'auto',
  }) async {
    final open = await getOpenSession(uid);
    if (open != null) {
      if (open.geofenceId == geofenceId) return; // already here
      await _close(open, at, source);
    }
    final name = geofenceName ?? await resolveGeofenceName(geofenceId);
    await _sessions.add({
      'uid': uid,
      'geofenceId': geofenceId,
      'geofenceName': name,
      'clockIn': Timestamp.fromDate(at),
      'clockOut': null,
      'durationSeconds': 0,
      'date': dateKey(at),
      'source': source,
    });
  }

  /// Clock out. If [geofenceId] is given, only closes when the open session is
  /// for that site (ignores an exit from a site the user wasn't clocked in at).
  Future<void> clockOut({
    required String uid,
    String? geofenceId,
    required DateTime at,
    String source = 'auto',
  }) async {
    final open = await getOpenSession(uid);
    if (open == null) return;
    if (geofenceId != null && open.geofenceId != geofenceId) return;
    await _close(open, at, source);
  }

  Future<void> _close(WorkSession open, DateTime at, String source) async {
    final seconds = at.difference(open.clockIn).inSeconds;
    await _sessions.doc(open.id).update({
      'clockOut': Timestamp.fromDate(at),
      'durationSeconds': seconds < 0 ? 0 : seconds,
      'source': source,
    });
  }

  /// Last-known location for the admin live map. Silently skips if no coords.
  Future<void> updateUserLocation({
    required String uid,
    double? lat,
    double? lng,
    String? inGeofenceId,
    int? battery,
  }) async {
    if (lat == null || lng == null) return;
    await _userLocations.doc(uid).set({
      'lat': lat,
      'lng': lng,
      'inGeofenceId': inGeofenceId,
      if (battery != null) 'battery': battery,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// High-frequency live position written while an admin is watching (Feature 1).
  /// Deliberately does NOT touch `inGeofenceId` — that field is owned by geofence
  /// transitions, so the admin map keeps showing inside/outside status correctly.
  Future<void> updateLiveLocation({
    required String uid,
    required double lat,
    required double lng,
    double? speed,
    double? heading,
    int? battery,
  }) async {
    await _userLocations.doc(uid).set({
      'lat': lat,
      'lng': lng,
      'speed': speed,
      'heading': heading,
      if (battery != null) 'battery': battery,
      'live': true,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// Clears the `live` flag when a live-share session ends, so the admin map
  /// stops showing the user as actively streaming.
  Future<void> markLocationNotLive(String uid) async {
    await _userLocations.doc(uid).set(
      {'live': false},
      SetOptions(merge: true),
    );
  }
}
