import 'package:cloud_firestore/cloud_firestore.dart';

import '../constants.dart';
import '../util/date_util.dart';
import '../util/parse.dart';

/// An alert zone one viewer defines for one person they're watching, stored at
/// `watchZones/{id}`.
///
/// Unlike `geofences` (a person's own attendance places), a watch zone belongs
/// to the **viewer**: "notify me when John enters here." It's registered as a
/// native geofence on the OWNER's device so it fires even when apps are closed;
/// the resulting event notifies the viewer who drew it.
class WatchZone {
  const WatchZone({
    required this.id,
    required this.viewerUid,
    required this.ownerUid,
    required this.ownerName,
    required this.name,
    required this.lat,
    required this.lng,
    required this.radius,
    this.color = 0xFF7C4DFF,
    this.createdAt,
  });

  final String id;
  final String viewerUid; // who set the zone / gets notified
  final String ownerUid; // whose movement triggers it
  final String ownerName;
  final String name;
  final double lat;
  final double lng;
  final double radius;
  final int color;
  final DateTime? createdAt;

  factory WatchZone.fromMap(String id, Map<String, dynamic> m) => WatchZone(
        id: id,
        viewerUid: asString(m['viewerUid']),
        ownerUid: asString(m['ownerUid']),
        ownerName: asString(m['ownerName']),
        name: asString(m['name']),
        lat: asDouble(m['lat']),
        lng: asDouble(m['lng']),
        radius: asDouble(m['radius'], AppDefaults.geofenceRadiusMeters),
        color: asInt(m['color'], 0xFF7C4DFF),
        createdAt: parseTimestamp(m['createdAt']),
      );
}

class WatchZoneRepository {
  WatchZoneRepository({FirebaseFirestore? firestore})
      : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> get _col =>
      _db.collection(FsCollections.watchZones);

  Future<WatchZone?> get(String id) async {
    final d = await _col.doc(id).get();
    final data = d.data();
    return data == null ? null : WatchZone.fromMap(d.id, data);
  }

  /// The zones one viewer has drawn for one owner (their live screen).
  Stream<List<WatchZone>> watchForPair(String viewerUid, String ownerUid) {
    return _col
        .where('viewerUid', isEqualTo: viewerUid)
        .where('ownerUid', isEqualTo: ownerUid)
        .snapshots()
        .map((q) => q.docs.map((d) => WatchZone.fromMap(d.id, d.data())).toList());
  }

  /// Every zone anyone has drawn for [ownerUid] — the owner's device registers
  /// these as native geofences so they fire even when closed.
  Stream<List<WatchZone>> watchForOwner(String ownerUid) {
    return _col.where('ownerUid', isEqualTo: ownerUid).snapshots().map(
        (q) => q.docs.map((d) => WatchZone.fromMap(d.id, d.data())).toList());
  }

  Future<String> create({
    required String viewerUid,
    required String ownerUid,
    required String ownerName,
    required String name,
    required double lat,
    required double lng,
    required double radius,
    required int color,
  }) async {
    final ref = await _col.add({
      'viewerUid': viewerUid,
      'ownerUid': ownerUid,
      'ownerName': ownerName,
      'name': name,
      'lat': lat,
      'lng': lng,
      'radius': radius,
      'color': color,
      'createdAt': FieldValue.serverTimestamp(),
    });
    return ref.id;
  }

  Future<void> updateZone(WatchZone z) => _col.doc(z.id).update({
        'name': z.name,
        'lat': z.lat,
        'lng': z.lng,
        'radius': z.radius,
        'color': z.color,
      });

  Future<void> delete(String id) => _col.doc(id).delete();
}
