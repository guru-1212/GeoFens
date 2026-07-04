import 'package:cloud_firestore/cloud_firestore.dart';

import '../constants.dart';
import '../models/app_user.dart';

/// Reads/writes `users/{uid}` profile documents.
class UserRepository {
  UserRepository({FirebaseFirestore? firestore})
    : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> get _col =>
      _db.collection(FsCollections.users);

  /// Ensures a usable profile exists for [user].
  ///
  /// - If no doc exists: creates a full profile as a plain `user` (the create
  ///   rule requires `role == 'user'`; admins are promoted separately).
  /// - If a partial doc exists (e.g. the admin bootstrap script pre-created it
  ///   with only a `role`): backfills name/email/active. It never writes `role`,
  ///   so it can't self-promote and won't trip the no-self-demotion rule.
  Future<void> ensureProfile(AppUser user) async {
    final ref = _col.doc(user.uid);
    final snap = await ref.get();
    final data = snap.data();

    if (data == null) {
      await ref.set({
        'name': user.name,
        'email': user.email,
        'role': userRoleToString(UserRole.user),
        'fcmToken': null,
        'active': true,
        'createdAt': FieldValue.serverTimestamp(),
      });
      return;
    }

    final patch = <String, dynamic>{};
    final hasName = !((data['name'] as String?)?.isEmpty ?? true);
    final hasEmail = !((data['email'] as String?)?.isEmpty ?? true);
    if (!hasName) patch['name'] = user.name;
    if (!hasEmail) patch['email'] = user.email;
    if (!data.containsKey('active')) patch['active'] = true;
    if (patch.isNotEmpty) await ref.set(patch, SetOptions(merge: true));
  }

  Future<AppUser?> getUser(String uid) async {
    final snap = await _col.doc(uid).get();
    final data = snap.data();
    if (data == null) return null;
    return AppUser.fromMap(snap.id, data);
  }

  /// Live profile stream — the app routes on `role` from here.
  Stream<AppUser?> watchUser(String uid) {
    return _col.doc(uid).snapshots().map((snap) {
      final data = snap.data();
      return data == null ? null : AppUser.fromMap(snap.id, data);
    });
  }

  /// All users, for the admin dashboard.
  Stream<List<AppUser>> watchAllUsers() {
    return _col
        .orderBy('name')
        .snapshots()
        .map(
          (q) => q.docs.map((d) => AppUser.fromMap(d.id, d.data())).toList(),
        );
  }

  Future<void> updateFcmToken(String uid, String? token) =>
      _col.doc(uid).set({'fcmToken': token}, SetOptions(merge: true));

  /// Live view of the raw profile doc (used to read employee preference fields
  /// like phone/timezone/goal/language that aren't part of [AppUser]).
  Stream<Map<String, dynamic>> watchPrefs(String uid) =>
      _col.doc(uid).snapshots().map((s) => s.data() ?? const {});

  /// Merge-writes preference fields onto the user doc. Never touches `role`, so
  /// it satisfies the no-self-promotion rule.
  Future<void> savePrefs(String uid, Map<String, dynamic> patch) =>
      _col.doc(uid).set(patch, SetOptions(merge: true));
}
