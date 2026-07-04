import 'package:cloud_firestore/cloud_firestore.dart';

import '../constants.dart';
import '../models/work_session.dart';
import '../util/date_util.dart';

/// A per-geofence + total duration summary over some period.
class PeriodSummary {
  PeriodSummary({required this.key, required this.perGeofence});

  /// The period key: a `yyyy-MM-dd` date, `yyyy-Www` week, or `yyyy-MM` month.
  final String key;

  /// geofenceId -> accumulated duration.
  final Map<String, Duration> perGeofence;

  Duration get total =>
      perGeofence.values.fold(Duration.zero, (a, b) => a + b);
}

/// Queries `sessions` over date ranges and rolls them up for reporting.
///
/// MVP strategy per the plan: read raw sessions (source of truth) and group
/// client-side. The Cloud-Function `aggregates` cache can replace these reads
/// later without changing callers.
class ReportService {
  ReportService({FirebaseFirestore? firestore})
      : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> get _sessions =>
      _db.collection(FsCollections.sessions);

  /// Sessions for [uid] whose `date` bucket falls in [from]..[to] (inclusive).
  /// Uses the composite index (uid ASC, date ASC) deployed in
  /// firestore.indexes.json.
  Future<List<WorkSession>> sessionsInRange({
    required String uid,
    required DateTime from,
    required DateTime to,
  }) async {
    final q = await _sessions
        .where('uid', isEqualTo: uid)
        .where('date', isGreaterThanOrEqualTo: dateKey(from))
        .where('date', isLessThanOrEqualTo: dateKey(to))
        .get();
    final list =
        q.docs.map((d) => WorkSession.fromMap(d.id, d.data())).toList();
    list.sort((a, b) => b.clockIn.compareTo(a.clockIn));
    return list;
  }

  /// ALL users' sessions in a date range — admin dashboards only (Firestore
  /// rules deny this read for non-admins). Uses the automatic single-field
  /// index on `date`.
  Future<List<WorkSession>> sessionsInRangeAllUsers({
    required DateTime from,
    required DateTime to,
  }) async {
    final q = await _sessions
        .where('date', isGreaterThanOrEqualTo: dateKey(from))
        .where('date', isLessThanOrEqualTo: dateKey(to))
        .get();
    final list =
        q.docs.map((d) => WorkSession.fromMap(d.id, d.data())).toList();
    list.sort((a, b) => b.clockIn.compareTo(a.clockIn));
    return list;
  }

  /// Live stream of the user's sessions on/after [from] (device-local date),
  /// newest first. Powers the whole dashboard/insights via the (uid, date)
  /// composite index in firestore.indexes.json.
  Stream<List<WorkSession>> watchSince(String uid, DateTime from) {
    return _sessions
        .where('uid', isEqualTo: uid)
        .where('date', isGreaterThanOrEqualTo: dateKey(from))
        .snapshots()
        .map((q) {
      final list =
          q.docs.map((d) => WorkSession.fromMap(d.id, d.data())).toList();
      list.sort((a, b) => b.clockIn.compareTo(a.clockIn));
      return list;
    });
  }

  /// Recent sessions for a history list (most recent first).
  Stream<List<WorkSession>> watchRecent(String uid, {int limit = 25}) {
    return _sessions
        .where('uid', isEqualTo: uid)
        .orderBy('clockIn', descending: true)
        .limit(limit)
        .snapshots()
        .map((q) =>
            q.docs.map((d) => WorkSession.fromMap(d.id, d.data())).toList());
  }

  // ---- Grouping helpers (pure; unit-testable) --------------------------------

  /// Groups sessions into period buckets using [keyOf], accumulating duration
  /// per geofence. Open sessions count up to [now].
  static List<PeriodSummary> summarize(
    List<WorkSession> sessions,
    String Function(DateTime clockIn) keyOf,
    DateTime now,
  ) {
    final byKey = <String, Map<String, Duration>>{};
    for (final s in sessions) {
      final key = keyOf(s.clockIn);
      final per = byKey.putIfAbsent(key, () => {});
      per[s.geofenceId] =
          (per[s.geofenceId] ?? Duration.zero) + s.durationAsOf(now);
    }
    final keys = byKey.keys.toList()..sort((a, b) => b.compareTo(a));
    return [
      for (final k in keys) PeriodSummary(key: k, perGeofence: byKey[k]!),
    ];
  }

  static List<PeriodSummary> byDay(List<WorkSession> s, DateTime now) =>
      summarize(s, dateKey, now);

  static List<PeriodSummary> byWeek(List<WorkSession> s, DateTime now) =>
      summarize(s, weekKey, now);

  static List<PeriodSummary> byMonth(List<WorkSession> s, DateTime now) =>
      summarize(s, monthKey, now);
}
