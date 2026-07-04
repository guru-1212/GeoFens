import 'package:cloud_firestore/cloud_firestore.dart';

import '../constants.dart';
import '../util/date_util.dart';

/// On-demand live-location control at `liveShare/{trackedUid}`.
///
/// The watcher (admin) sets `active = true` while viewing the live map and
/// refreshes `expiresAt` on a heartbeat. The tracked user's app listens to this
/// doc and streams GPS only while the share is active and unexpired — so a
/// phone only burns battery/GPS while someone is actually watching, and
/// stops automatically if the watcher's app dies without cleaning up.
class LiveShareState {
  const LiveShareState({
    required this.active,
    this.watchedBy,
    this.expiresAt,
    this.refreshAt,
  });

  final bool active;
  final String? watchedBy;
  final DateTime? expiresAt;

  /// Set by the watcher's Refresh button; asks the tracked app to push one fresh
  /// GPS fix immediately (even if the person is stationary).
  final DateTime? refreshAt;

  /// True only when the watcher asked for it AND the heartbeat is still fresh.
  bool get isLive =>
      active &&
      expiresAt != null &&
      expiresAt!.isAfter(DateTime.now());

  factory LiveShareState.fromMap(Map<String, dynamic> map) => LiveShareState(
        active: map['active'] == true,
        watchedBy: map['watchedBy'] as String?,
        expiresAt: parseTimestamp(map['expiresAt']),
        refreshAt: parseTimestamp(map['refreshAt']),
      );

  static const idle = LiveShareState(active: false);
}

class LiveShareRepository {
  LiveShareRepository({FirebaseFirestore? firestore})
      : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  /// How long a single heartbeat keeps the share alive. The watcher refreshes
  /// well within this window; the tracked app stops if it lapses.
  static const Duration ttl = Duration(seconds: 45);

  CollectionReference<Map<String, dynamic>> get _col =>
      _db.collection(FsCollections.liveShare);

  // ---- Watcher (admin) side -------------------------------------------------

  /// Turn on / heartbeat the live share for [trackedUid]. Call on open and then
  /// every ~20s while the live map is visible.
  Future<void> request(String trackedUid, String watchedBy) {
    return _col.doc(trackedUid).set({
      'active': true,
      'watchedBy': watchedBy,
      'expiresAt': Timestamp.fromDate(DateTime.now().add(ttl)),
    }, SetOptions(merge: true));
  }

  /// Refresh button: keep the share alive AND stamp `refreshAt` so the tracked
  /// app pushes one fresh GPS fix right now (bypassing the movement filter).
  Future<void> requestRefresh(String trackedUid, String watchedBy) {
    return _col.doc(trackedUid).set({
      'active': true,
      'watchedBy': watchedBy,
      'expiresAt': Timestamp.fromDate(DateTime.now().add(ttl)),
      'refreshAt': Timestamp.fromDate(DateTime.now()),
    }, SetOptions(merge: true));
  }

  /// Turn off the live share (watcher left the map).
  Future<void> stop(String trackedUid) {
    return _col.doc(trackedUid).set({
      'active': false,
      'expiresAt': FieldValue.delete(),
    }, SetOptions(merge: true));
  }

  // ---- Tracked (employee) side ----------------------------------------------

  /// Stream the share state for the signed-in user's own doc.
  Stream<LiveShareState> watch(String uid) {
    return _col.doc(uid).snapshots().map((snap) {
      final data = snap.data();
      return data == null ? LiveShareState.idle : LiveShareState.fromMap(data);
    });
  }
}
