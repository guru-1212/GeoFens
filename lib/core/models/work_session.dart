import '../util/date_util.dart';
import '../util/parse.dart';

/// One clock-in → clock-out span, stored at `sessions/{id}`.
///
/// An **open** session (still clocked in) has [clockOut] == null. The invariant
/// enforced by the geofence handler and Firestore rules is: at most one open
/// session per user at a time.
class WorkSession {
  final String id;
  final String uid;
  final String geofenceId;
  final String geofenceName;
  final DateTime clockIn;
  final DateTime? clockOut;

  /// Denormalised seconds between clock-in and clock-out. 0 while open.
  final int durationSeconds;

  /// `yyyy-MM-dd` bucket (device-local day of clock-in) for range queries.
  final String date;

  /// `auto` (geofence transition) or `manual` (user tapped clock-out).
  final String source;

  const WorkSession({
    required this.id,
    required this.uid,
    required this.geofenceId,
    required this.geofenceName,
    required this.clockIn,
    required this.date,
    this.clockOut,
    this.durationSeconds = 0,
    this.source = 'auto',
  });

  bool get isOpen => clockOut == null;

  /// Live duration: elapsed-since-clock-in while open, else the stored value.
  Duration durationAsOf(DateTime now) =>
      isOpen ? now.difference(clockIn) : Duration(seconds: durationSeconds);

  Map<String, dynamic> toMap() => {
    'uid': uid,
    'geofenceId': geofenceId,
    'geofenceName': geofenceName,
    'clockIn': clockIn,
    'clockOut': clockOut,
    'durationSeconds': durationSeconds,
    'date': date,
    'source': source,
  };

  factory WorkSession.fromMap(String id, Map<String, dynamic> map) =>
      WorkSession(
        id: id,
        uid: asString(map['uid']),
        geofenceId: asString(map['geofenceId']),
        geofenceName: asString(map['geofenceName']),
        clockIn:
            parseTimestamp(map['clockIn']) ??
            DateTime.fromMillisecondsSinceEpoch(0),
        clockOut: parseTimestamp(map['clockOut']),
        durationSeconds: asInt(map['durationSeconds']),
        date: asString(map['date']),
        source: asString(map['source'], 'auto'),
      );
}
