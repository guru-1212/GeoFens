import 'package:cloud_firestore/cloud_firestore.dart';

import '../constants.dart';
import '../models/geofence.dart';

/// Reads/writes admin-defined work sites in the `geofences` collection.
///
/// Reads are allowed for any signed-in user (employees need active sites to
/// register with the OS geofencing API); writes are admin-only (Firestore rules
/// enforce this).
class GeofenceRepository {
  GeofenceRepository({FirebaseFirestore? firestore})
      : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> get _col =>
      _db.collection(FsCollections.geofences);

  /// All geofences, newest first (admin management view).
  Stream<List<Geofence>> watchAll() {
    return _col.orderBy('createdAt', descending: true).snapshots().map(
          (q) => q.docs.map((d) => Geofence.fromMap(d.id, d.data())).toList(),
        );
  }

  /// Active geofences only — what employee devices register for tracking.
  Stream<List<Geofence>> watchActive() {
    return _col.where('active', isEqualTo: true).snapshots().map(
          (q) => q.docs.map((d) => Geofence.fromMap(d.id, d.data())).toList(),
        );
  }

  Future<List<Geofence>> fetchActive() async {
    final q = await _col.where('active', isEqualTo: true).get();
    return q.docs.map((d) => Geofence.fromMap(d.id, d.data())).toList();
  }

  /// The signed-in employee's OWN places (personal geofences). Sorted newest
  /// first client-side so no composite index is needed for the equality filter.
  Stream<List<Geofence>> watchForOwner(String uid) {
    return _col.where('createdBy', isEqualTo: uid).snapshots().map((q) {
      final list =
          q.docs.map((d) => Geofence.fromMap(d.id, d.data())).toList();
      list.sort((a, b) => (b.createdAt ?? DateTime(0))
          .compareTo(a.createdAt ?? DateTime(0)));
      return list;
    });
  }

  Future<String> create({
    required String name,
    required double lat,
    required double lng,
    required double radius,
    required int color,
    required String createdBy,
    String category = 'custom',
    String notes = '',
  }) async {
    final ref = await _col.add({
      'name': name,
      'lat': lat,
      'lng': lng,
      'radius': radius,
      'color': color,
      'active': true,
      'archived': false,
      'createdBy': createdBy,
      'category': category,
      'notes': notes,
      'createdAt': FieldValue.serverTimestamp(),
    });
    return ref.id;
  }

  Future<void> update(Geofence g) => _col.doc(g.id).update({
        'name': g.name,
        'lat': g.lat,
        'lng': g.lng,
        'radius': g.radius,
        'color': g.color,
        'active': g.active,
        'category': g.category,
        'notes': g.notes,
        'archived': g.archived,
      });

  Future<void> setActive(String id, bool active) =>
      _col.doc(id).update({'active': active});

  Future<void> setArchived(String id, bool archived) =>
      _col.doc(id).update({'archived': archived});

  Future<void> delete(String id) => _col.doc(id).delete();
}
