import 'package:cloud_firestore/cloud_firestore.dart';

import '../constants.dart';
import '../util/date_util.dart';
import '../util/parse.dart';

/// A user's last-known location (written by the mobile app on geofence
/// transitions), keyed by uid in `userLocations/{uid}`.
class UserLocation {
  const UserLocation({
    required this.uid,
    required this.lat,
    required this.lng,
    this.inGeofenceId,
    this.updatedAt,
    this.live = false,
    this.speed,
    this.heading,
    this.battery,
  });

  final String uid;
  final double lat;
  final double lng;

  /// Site the user is currently inside, or null when outside all sites.
  final String? inGeofenceId;
  final DateTime? updatedAt;

  /// True while the user's app is actively streaming (Feature 1 live share).
  final bool live;

  /// Ground speed (m/s) and heading (degrees) from the live stream, if present.
  final double? speed;
  final double? heading;

  /// The sharer's battery level (0–100) at the last update, if reported.
  final int? battery;

  /// Live only counts if the stream flag is set AND the last write is recent —
  /// guards against a stale `live:true` if the app was killed mid-stream.
  bool get isLiveNow =>
      live &&
      updatedAt != null &&
      DateTime.now().difference(updatedAt!) < const Duration(seconds: 20);

  factory UserLocation.fromMap(String uid, Map<String, dynamic> map) =>
      UserLocation(
        uid: uid,
        lat: asDouble(map['lat']),
        lng: asDouble(map['lng']),
        inGeofenceId: map['inGeofenceId'] as String?,
        updatedAt: parseTimestamp(map['updatedAt']),
        live: map['live'] == true,
        speed: map['speed'] == null ? null : asDouble(map['speed']),
        heading: map['heading'] == null ? null : asDouble(map['heading']),
        battery: map['battery'] == null ? null : asInt(map['battery']),
      );
}

/// Admin-side reads of all users' last-known locations (rules: admin only).
class UserLocationRepository {
  UserLocationRepository({FirebaseFirestore? firestore})
      : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  Stream<List<UserLocation>> watchAll() {
    return _db.collection(FsCollections.userLocations).snapshots().map(
          (q) => q.docs
              .map((d) => UserLocation.fromMap(d.id, d.data()))
              .toList(),
        );
  }

  /// A single user's location doc. Used by the consent-model People tab, which
  /// may only read the docs of owners who have accepted sharing with it (a
  /// whole-collection read would violate the per-document rules).
  Stream<UserLocation?> watchOne(String uid) {
    return _db
        .collection(FsCollections.userLocations)
        .doc(uid)
        .snapshots()
        .map((d) =>
            d.data() == null ? null : UserLocation.fromMap(d.id, d.data()!));
  }
}
