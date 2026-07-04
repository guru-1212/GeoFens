import 'package:flutter_test/flutter_test.dart';

import 'package:geofens/core/models/app_user.dart';
import 'package:geofens/core/models/geofence.dart';
import 'package:geofens/core/models/work_session.dart';
import 'package:geofens/core/util/date_util.dart';
import 'package:geofens/core/util/parse.dart';

void main() {
  group('AppUser', () {
    test('round-trips through a map and parses role', () {
      final user = AppUser(
        uid: 'u1',
        name: 'Ada Lovelace',
        email: 'ada@example.com',
        role: UserRole.admin,
      );
      final map = user.toMap();
      expect(map['role'], 'admin');

      final parsed = AppUser.fromMap('u1', map);
      expect(parsed.name, 'Ada Lovelace');
      expect(parsed.role, UserRole.admin);
      expect(parsed.isAdmin, isTrue);
    });

    test('defaults unknown role to user', () {
      final parsed = AppUser.fromMap('u2', {'name': 'X', 'email': 'x@y.z'});
      expect(parsed.role, UserRole.user);
      expect(parsed.isAdmin, isFalse);
    });
  });

  group('Geofence', () {
    test('round-trips numeric fields', () {
      const g = Geofence(
        id: 'g1',
        name: 'HQ',
        lat: 12.9716,
        lng: 77.5946,
        radius: 150,
      );
      final parsed = Geofence.fromMap('g1', g.toMap());
      expect(parsed.lat, closeTo(12.9716, 1e-9));
      expect(parsed.radius, 150);
      expect(parsed.active, isTrue);
    });
  });

  group('WorkSession', () {
    test('open session computes live duration', () {
      final start = DateTime(2026, 7, 3, 9);
      final session = WorkSession(
        id: 's1',
        uid: 'u1',
        geofenceId: 'g1',
        geofenceName: 'HQ',
        clockIn: start,
        date: dateKey(start),
      );
      expect(session.isOpen, isTrue);
      expect(
        session.durationAsOf(start.add(const Duration(hours: 2))).inHours,
        2,
      );
    });

    test('closed session uses stored duration', () {
      final start = DateTime(2026, 7, 3, 9);
      final session = WorkSession(
        id: 's2',
        uid: 'u1',
        geofenceId: 'g1',
        geofenceName: 'HQ',
        clockIn: start,
        clockOut: start.add(const Duration(hours: 8)),
        durationSeconds: 8 * 3600,
        date: dateKey(start),
      );
      expect(session.isOpen, isFalse);
      expect(session.durationAsOf(DateTime(2027)).inHours, 8);
    });
  });

  group('date_util', () {
    test('dateKey / monthKey format', () {
      final d = DateTime(2026, 7, 3);
      expect(dateKey(d), '2026-07-03');
      expect(monthKey(d), '2026-07');
    });

    test('weekKey uses ISO week', () {
      // 2026-01-01 is a Thursday → ISO week 2026-W01.
      expect(weekKey(DateTime(2026, 1, 1)), '2026-W01');
    });

    test('parseTimestamp handles millis, ISO and null', () {
      expect(parseTimestamp(null), isNull);
      expect(parseTimestamp(0), DateTime.fromMillisecondsSinceEpoch(0));
      expect(
        parseTimestamp('2026-07-03T00:00:00.000'),
        DateTime.parse('2026-07-03T00:00:00.000'),
      );
    });
  });

  group('robust parsing (fromMap never crashes on bad types)', () {
    test('Geofence.fromMap tolerates double color and missing numbers', () {
      final g = Geofence.fromMap('g', {
        'name': 'Site',
        'lat': 12, // int
        // 'lng' intentionally missing
        'radius': 200.0, // double
        'color': 4278190080.0, // double form of 0xFF000000
        'active': true,
      });
      expect(g.lat, 12);
      expect(g.lng, 0); // missing → fallback, no crash
      expect(g.radius, 200);
      expect(g.color, 4278190080);
    });

    test('WorkSession.fromMap tolerates double durationSeconds', () {
      final s = WorkSession.fromMap('s', {
        'uid': 'u',
        'geofenceId': 'g',
        'geofenceName': 'Site',
        'clockIn': 0,
        'durationSeconds': 3600.0,
        'date': '2026-07-03',
      });
      expect(s.durationSeconds, 3600);
    });

    test('asInt/asDouble fall back instead of throwing', () {
      expect(asInt(null, 7), 7);
      expect(asInt('12'), 12);
      expect(asDouble(null, 1.5), 1.5);
      expect(asDouble(3), 3.0);
    });
  });
}
