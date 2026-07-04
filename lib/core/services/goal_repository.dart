import 'package:cloud_firestore/cloud_firestore.dart';

import '../constants.dart';
import '../../mobile/data/goal.dart';

/// Per-user working-hours goals, stored at `users/{uid}/goals/{id}`.
class GoalRepository {
  GoalRepository({FirebaseFirestore? firestore})
      : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> _col(String uid) =>
      _db.collection(FsCollections.users).doc(uid).collection('goals');

  Stream<List<Goal>> watch(String uid) => _col(uid).snapshots().map(
        (q) => q.docs.map((d) => Goal.fromMap(d.id, d.data())).toList(),
      );

  Future<void> add(String uid, Goal g) => _col(uid).add(g.toMap());

  Future<void> set(String uid, Goal g) => _col(uid).doc(g.id).set(g.toMap());

  Future<void> remove(String uid, String id) => _col(uid).doc(id).delete();
}
