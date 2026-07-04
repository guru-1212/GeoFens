import 'package:cloud_firestore/cloud_firestore.dart';

import '../constants.dart';
import '../models/app_user.dart';
import '../util/date_util.dart';

/// A directional location-share connection stored at
/// `shares/{ownerUid}/viewers/{viewerUid}`.
///
/// - [ownerUid] is the person whose location is shared (the one who sent the
///   invite, e.g. Sumeeth).
/// - [viewerUid] is the person who gets to see it (the one who accepts, John).
///
/// Only an `accepted` connection lets the viewer read the owner's location and
/// receive their geofence alerts (enforced by Firestore rules).
class ShareConnection {
  const ShareConnection({
    required this.ownerUid,
    required this.ownerName,
    required this.ownerEmail,
    required this.viewerUid,
    required this.viewerEmail,
    required this.status,
    this.createdAt,
  });

  final String ownerUid;
  final String ownerName;
  final String ownerEmail;
  final String viewerUid;
  final String viewerEmail;

  /// 'pending' | 'accepted' | 'rejected'.
  final String status;
  final DateTime? createdAt;

  bool get isPending => status == 'pending';
  bool get isAccepted => status == 'accepted';

  factory ShareConnection.fromMap(Map<String, dynamic> m) => ShareConnection(
        ownerUid: (m['ownerUid'] ?? '') as String,
        ownerName: (m['ownerName'] ?? '') as String,
        ownerEmail: (m['ownerEmail'] ?? '') as String,
        viewerUid: (m['viewerUid'] ?? '') as String,
        viewerEmail: (m['viewerEmail'] ?? '') as String,
        status: (m['status'] ?? 'pending') as String,
        createdAt: parseTimestamp(m['createdAt']),
      );
}

/// Manages consent-based location sharing between known people.
class ShareRepository {
  ShareRepository({FirebaseFirestore? firestore})
      : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> _viewers(String ownerUid) =>
      _db.collection(FsCollections.shares).doc(ownerUid).collection('viewers');

  /// Look up a person by their login email (case-insensitive-ish; we match on
  /// the stored value). Returns null if no such user.
  Future<AppUser?> findUserByEmail(String email) async {
    final q = await _db
        .collection(FsCollections.users)
        .where('email', isEqualTo: email.trim())
        .limit(1)
        .get();
    if (q.docs.isEmpty) return null;
    return AppUser.fromMap(q.docs.first.id, q.docs.first.data());
  }

  /// Owner invites [viewer] to see the owner's location (status: pending).
  Future<void> sendRequest({
    required AppUser owner,
    required AppUser viewer,
  }) async {
    await _viewers(owner.uid).doc(viewer.uid).set({
      'ownerUid': owner.uid,
      'ownerName': owner.name,
      'ownerEmail': owner.email,
      'viewerUid': viewer.uid,
      'viewerEmail': viewer.email,
      'status': 'pending',
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> accept(String ownerUid, String viewerUid) =>
      _viewers(ownerUid).doc(viewerUid).set({
        'status': 'accepted',
        'respondedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

  Future<void> reject(String ownerUid, String viewerUid) =>
      _viewers(ownerUid).doc(viewerUid).set({
        'status': 'rejected',
        'respondedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

  /// Remove a connection entirely (owner revokes, or viewer removes).
  Future<void> remove(String ownerUid, String viewerUid) =>
      _viewers(ownerUid).doc(viewerUid).delete();

  // ---- Viewer side (John) ---------------------------------------------------

  /// Pending invites addressed to [viewerUid] — shown with Accept/Reject.
  Stream<List<ShareConnection>> watchIncomingRequests(String viewerUid) {
    return _db
        .collectionGroup('viewers')
        .where('viewerUid', isEqualTo: viewerUid)
        .where('status', isEqualTo: 'pending')
        .snapshots()
        .map((q) =>
            q.docs.map((d) => ShareConnection.fromMap(d.data())).toList());
  }

  /// Owners whose location [viewerUid] may see (accepted invites).
  Stream<List<ShareConnection>> watchSharingWithMe(String viewerUid) {
    return _db
        .collectionGroup('viewers')
        .where('viewerUid', isEqualTo: viewerUid)
        .where('status', isEqualTo: 'accepted')
        .snapshots()
        .map((q) =>
            q.docs.map((d) => ShareConnection.fromMap(d.data())).toList());
  }

  // ---- Owner side (Sumeeth) -------------------------------------------------

  /// People [ownerUid] has invited, with their status (pending/accepted).
  Stream<List<ShareConnection>> watchMyShares(String ownerUid) {
    return _viewers(ownerUid).snapshots().map(
        (q) => q.docs.map((d) => ShareConnection.fromMap(d.data())).toList());
  }
}
