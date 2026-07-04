import 'package:flutter_test/flutter_test.dart';

import 'package:geofens/core/models/work_session.dart';
import 'package:geofens/core/services/report_service.dart';
import 'package:geofens/core/util/date_util.dart';

WorkSession _session({
  required String id,
  required DateTime clockIn,
  DateTime? clockOut,
  String geofenceId = 'g1',
}) {
  return WorkSession(
    id: id,
    uid: 'u1',
    geofenceId: geofenceId,
    geofenceName: geofenceId,
    clockIn: clockIn,
    clockOut: clockOut,
    durationSeconds:
        clockOut == null ? 0 : clockOut.difference(clockIn).inSeconds,
    date: dateKey(clockIn),
  );
}

void main() {
  final now = DateTime(2026, 7, 4, 18); // Sat evening

  group('ReportService grouping', () {
    test('byDay groups sessions into date buckets and sums durations', () {
      final sessions = [
        _session(
          id: 'a',
          clockIn: DateTime(2026, 7, 3, 9),
          clockOut: DateTime(2026, 7, 3, 12), // 3h
        ),
        _session(
          id: 'b',
          clockIn: DateTime(2026, 7, 3, 13),
          clockOut: DateTime(2026, 7, 3, 17), // 4h
        ),
        _session(
          id: 'c',
          clockIn: DateTime(2026, 7, 4, 10),
          clockOut: DateTime(2026, 7, 4, 12), // 2h
        ),
      ];
      final days = ReportService.byDay(sessions, now);
      expect(days.length, 2);
      // Sorted most-recent first.
      expect(days.first.key, '2026-07-04');
      expect(days.first.total, const Duration(hours: 2));
      expect(days.last.key, '2026-07-03');
      expect(days.last.total, const Duration(hours: 7));
    });

    test('open sessions count elapsed time up to now', () {
      final sessions = [
        _session(id: 'open', clockIn: DateTime(2026, 7, 4, 16)), // 2h by 18:00
      ];
      final days = ReportService.byDay(sessions, now);
      expect(days.single.total, const Duration(hours: 2));
    });

    test('per-geofence split within a period', () {
      final sessions = [
        _session(
          id: 'a',
          geofenceId: 'office',
          clockIn: DateTime(2026, 7, 4, 9),
          clockOut: DateTime(2026, 7, 4, 11), // 2h office
        ),
        _session(
          id: 'b',
          geofenceId: 'site-b',
          clockIn: DateTime(2026, 7, 4, 12),
          clockOut: DateTime(2026, 7, 4, 13), // 1h site-b
        ),
      ];
      final day = ReportService.byDay(sessions, now).single;
      expect(day.perGeofence['office'], const Duration(hours: 2));
      expect(day.perGeofence['site-b'], const Duration(hours: 1));
      expect(day.total, const Duration(hours: 3));
    });

    test('byWeek and byMonth bucket across boundaries', () {
      final sessions = [
        // Tue Jun 30 (week 2026-W27, month 2026-06)
        _session(
          id: 'a',
          clockIn: DateTime(2026, 6, 30, 9),
          clockOut: DateTime(2026, 6, 30, 10),
        ),
        // Sat Jul 4 (same ISO week W27, month 2026-07)
        _session(
          id: 'b',
          clockIn: DateTime(2026, 7, 4, 9),
          clockOut: DateTime(2026, 7, 4, 10),
        ),
      ];
      final weeks = ReportService.byWeek(sessions, now);
      expect(weeks.length, 1); // same ISO week
      expect(weeks.single.total, const Duration(hours: 2));

      final months = ReportService.byMonth(sessions, now);
      expect(months.length, 2); // different months
      expect(months.first.key, '2026-07');
      expect(months.last.key, '2026-06');
    });
  });
}
