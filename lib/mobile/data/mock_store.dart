import 'dart:async';
import 'dart:math';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/models/geofence.dart';
import '../../core/models/work_session.dart';
import '../../core/services/geofence_repository.dart';
import '../../core/services/goal_repository.dart';
import '../../core/services/report_service.dart';
import '../../core/services/session_repository.dart';
import '../../core/services/user_repository.dart';
import 'app_notification.dart';
import 'goal.dart';
import 'live_status.dart';
import 'location_category.dart';
import 'user_location.dart';

/// A day's completion state for the calendar heatmap.
enum DayStatus { completed, partial, none, future }

/// A single bar in a hours-over-time chart.
typedef HourBar = ({String label, double hours, bool highlight});

/// A slice of the location-wise breakdown.
typedef LocSlice = ({String name, double hours, Color color});

/// The first time a place was entered on a given day (earliest clock-in).
typedef FirstArrival = ({
  DateTime day,
  String geofenceId,
  String geofenceName,
  DateTime time,
});

/// Aggregated analytics numbers for the Analytics tab.
typedef Analytics = ({
  Duration avgPerDay,
  String mostVisited,
  Duration longest,
  Duration shortest,
  String avgEntry,
  String avgExit,
  int sessions,
});

/// In-memory data layer for the UI-first phase.
///
/// It fabricates ~90 days of realistic sessions and exposes everything the
/// screens need — durations, chart series, calendar states, analytics, goals,
/// notifications and a live snapshot — plus mutations for the Locations screen.
///
/// Every screen reads through this class, so swapping to Firestore later means
/// re-implementing these members against real data without touching the UI.
class MockStore extends ChangeNotifier {
  MockStore({bool seed = true}) {
    _now = DateTime.now();
    if (seed) {
      _seedLocations();
      _generateSessions();
      _seedGoals();
      _seedNotifications();
    }
  }

  /// Start streaming real data for [uid]. No-op in the mock; overridden by
  /// [LiveStore]. Called by the shell once the user is known.
  void bind(String uid) {}

  /// Stop streaming and clear data (on sign-out). No-op in the mock.
  void unbind() {}

  /// Pull-to-refresh hook: re-reads from the backend. No-op in the mock;
  /// re-subscribes the Firestore streams in [LiveStore].
  Future<void> refresh() async {}

  late final DateTime _now;
  final _rand = Random(7);
  final _sessions = <WorkSession>[];
  final _locations = <UserLocation>[];
  final _goals = <Goal>[];
  final _notifications = <AppNotification>[];
  WorkSession? _open;

  // Base coordinates (Bengaluru) the mock places cluster around.
  static const _baseLat = 12.9716;
  static const _baseLng = 77.5946;

  // ---------------------------------------------------------------- seeding

  void _seedLocations() {
    _locations.addAll([
      UserLocation(
        id: 'loc_office',
        name: 'HQ Office',
        category: LocationCategory.office,
        lat: _baseLat,
        lng: _baseLng,
        radius: 150,
        color: LocationCategory.office.defaultColor,
        notes: 'Main workplace · 3rd floor',
      ),
      UserLocation(
        id: 'loc_home',
        name: 'Home',
        category: LocationCategory.home,
        lat: _baseLat + 0.021,
        lng: _baseLng - 0.017,
        radius: 90,
        color: LocationCategory.home.defaultColor,
        notes: 'Remote work days',
      ),
      UserLocation(
        id: 'loc_gym',
        name: 'Cult Gym',
        category: LocationCategory.gym,
        lat: _baseLat - 0.013,
        lng: _baseLng + 0.009,
        radius: 60,
        color: LocationCategory.gym.defaultColor,
        trackingEnabled: false,
      ),
    ]);
  }

  String _dateKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  void _add(String locId, String name, DateTime inT, DateTime? outT) {
    _sessions.add(WorkSession(
      id: 's${_sessions.length}',
      uid: 'me',
      geofenceId: locId,
      geofenceName: name,
      clockIn: inT,
      clockOut: outT,
      durationSeconds: outT == null ? 0 : outT.difference(inT).inSeconds,
      date: _dateKey(inT),
      source: 'auto',
    ));
  }

  void _generateSessions() {
    final today = DateTime(_now.year, _now.month, _now.day);
    for (var back = 90; back >= 0; back--) {
      final day = today.subtract(Duration(days: back));
      final weekday = day.weekday; // 1 = Mon .. 7 = Sun
      final isWeekend = weekday >= 6;

      // Office on most weekdays.
      if (!isWeekend && _rand.nextDouble() < 0.9) {
        final inH = 8 + _rand.nextInt(2);
        final inM = _rand.nextInt(60);
        final clockIn = DateTime(day.year, day.month, day.day, inH, inM);
        if (back == 0) {
          // Today's still-open session (the live one).
          _open = WorkSession(
            id: 's_open',
            uid: 'me',
            geofenceId: 'loc_office',
            geofenceName: 'HQ Office',
            clockIn: DateTime(day.year, day.month, day.day, 8, 32),
            date: _dateKey(day),
            source: 'auto',
          );
          _sessions.add(_open!);
        } else {
          final workMin = 450 + _rand.nextInt(150); // 7.5h – 10h
          _add('loc_office', 'HQ Office', clockIn,
              clockIn.add(Duration(minutes: workMin)));
        }
      }

      // Remote / home day sometimes on weekdays without office.
      if (!isWeekend && back != 0 && _rand.nextDouble() < 0.12) {
        final clockIn = DateTime(day.year, day.month, day.day, 10, _rand.nextInt(60));
        _add('loc_home', 'Home', clockIn,
            clockIn.add(Duration(minutes: 180 + _rand.nextInt(180))));
      }

      // Gym some evenings.
      if (back != 0 && _rand.nextDouble() < 0.32) {
        final clockIn = DateTime(day.year, day.month, day.day, 18, _rand.nextInt(45));
        _add('loc_gym', 'Cult Gym', clockIn,
            clockIn.add(Duration(minutes: 55 + _rand.nextInt(40))));
      }
    }
    _sessions.sort((a, b) => b.clockIn.compareTo(a.clockIn));
  }

  void _seedGoals() {
    _goals.addAll(const [
      Goal(
          id: 'g_office',
          label: 'Office',
          category: LocationCategory.office,
          target: Duration(hours: 8)),
      Goal(
          id: 'g_gym',
          label: 'Gym',
          category: LocationCategory.gym,
          target: Duration(hours: 1)),
      Goal(
          id: 'g_read',
          label: 'Reading',
          category: LocationCategory.library,
          target: Duration(hours: 2)),
    ]);
  }

  void _seedNotifications() {
    DateTime t(int minsAgo) => _now.subtract(Duration(minutes: minsAgo));
    _notifications.addAll([
      AppNotification(
          id: 'n1',
          type: NotifType.entered,
          title: 'Entered HQ Office',
          body: 'You arrived at your work site.',
          time: t(88),
          geofenceId: 'loc_office',
          geofenceName: 'HQ Office'),
      AppNotification(
          id: 'n2',
          type: NotifType.clockIn,
          title: 'Clock-in started',
          body: 'Timer running since 8:32 AM.',
          time: t(87),
          geofenceId: 'loc_office',
          geofenceName: 'HQ Office'),
      AppNotification(
          id: 'n3',
          type: NotifType.goalDone,
          title: 'Weekly goal reached 🎉',
          body: 'You hit 32h this week — nice work.',
          time: t(600),
          read: true),
      AppNotification(
          id: 'n4',
          type: NotifType.batterySaver,
          title: 'Battery saver is on',
          body: 'It may delay automatic clock-in/out.',
          time: t(720),
          read: true),
    ]);
  }

  // ---------------------------------------------------------------- reads

  DateTime get now => _now;
  WorkSession? get openSession => _open;
  bool get isClockedIn => _open != null;

  List<UserLocation> get locations =>
      _locations.where((l) => !l.archived).toList();
  List<UserLocation> get archivedLocations =>
      _locations.where((l) => l.archived).toList();
  List<UserLocation> get allLocations => List.unmodifiable(_locations);

  UserLocation? locationById(String id) {
    for (final l in _locations) {
      if (l.id == id) return l;
    }
    return null;
  }

  UserLocation? get activeSite {
    if (_open == null || _locations.isEmpty) return null;
    for (final l in _locations) {
      if (l.id == _open!.geofenceId) return l;
    }
    return _locations.first;
  }

  DateTime _dOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  Duration _sum(Iterable<WorkSession> xs) {
    // Live "now" so the open session's elapsed time keeps growing without an
    // app restart. Closed sessions use their stored duration and ignore this.
    final now = DateTime.now();
    return xs.fold(Duration.zero, (a, s) => a + s.durationAsOf(now));
  }

  /// Dashboard location filter (null = All places). Applied to the hour totals
  /// and charts only — filtering is in-memory, so it adds no Firestore reads.
  String? filterLocationId;

  void setLocationFilter(String? id) {
    filterLocationId = id;
    notifyListeners();
  }

  Iterable<WorkSession> _scope(Iterable<WorkSession> xs) =>
      filterLocationId == null
          ? xs
          : xs.where((s) => s.geofenceId == filterLocationId);

  Duration get todayTotal =>
      _sum(_scope(_sessions.where((s) => _dOnly(s.clockIn) == _dOnly(_now))));

  Duration get weekTotal {
    final start = _dOnly(_now).subtract(Duration(days: _now.weekday - 1));
    return _sum(_scope(_sessions.where((s) => !s.clockIn.isBefore(start))));
  }

  Duration get monthTotal => _sum(_scope(_sessions
      .where((s) => s.clockIn.year == _now.year && s.clockIn.month == _now.month)));

  Duration get grandTotal => _sum(_scope(_sessions));

  /// Hours per day for the last 7 days (oldest → newest); today highlighted.
  List<HourBar> last7Days() {
    const wk = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final out = <HourBar>[];
    for (var i = 6; i >= 0; i--) {
      final day = _dOnly(_now).subtract(Duration(days: i));
      final h = _sum(_scope(_sessions.where((s) => _dOnly(s.clockIn) == day)))
              .inMinutes /
          60;
      out.add((label: wk[day.weekday - 1], hours: h, highlight: i == 0));
    }
    return out;
  }

  /// Hours per ISO week for the last 8 weeks.
  List<HourBar> last8Weeks() {
    final thisWeekStart = _dOnly(_now).subtract(Duration(days: _now.weekday - 1));
    final out = <HourBar>[];
    for (var i = 7; i >= 0; i--) {
      final start = thisWeekStart.subtract(Duration(days: 7 * i));
      final end = start.add(const Duration(days: 7));
      final h = _sum(_scope(_sessions.where(
              (s) => !s.clockIn.isBefore(start) && s.clockIn.isBefore(end))))
          .inMinutes /
          60;
      out.add((label: 'W${start.day}/${start.month}', hours: h, highlight: i == 0));
    }
    return out;
  }

  /// Hours per month for the last 6 months.
  List<HourBar> last6Months() {
    const mn = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final out = <HourBar>[];
    for (var i = 5; i >= 0; i--) {
      final m = DateTime(_now.year, _now.month - i);
      final h = _sum(_scope(_sessions
                  .where((s) => s.clockIn.year == m.year && s.clockIn.month == m.month)))
              .inMinutes /
          60;
      out.add((label: mn[m.month - 1], hours: h, highlight: i == 0));
    }
    return out;
  }

  /// Total time per place across all history (largest first).
  List<LocSlice> locationWise() {
    final map = <String, double>{};
    for (final s in _sessions) {
      map[s.geofenceName] =
          (map[s.geofenceName] ?? 0) + s.durationAsOf(_now).inMinutes / 60;
    }
    Color colorFor(String name) {
      final loc = _locations.where((l) => l.name == name);
      return loc.isEmpty ? const Color(0xFF2962FF) : Color(loc.first.color);
    }

    final out = map.entries
        .map((e) => (name: e.key, hours: e.value, color: colorFor(e.key)))
        .toList()
      ..sort((a, b) => b.hours.compareTo(a.hours));
    return out;
  }

  /// Calendar states for the given month.
  Map<DateTime, DayStatus> monthCalendar(DateTime month) {
    final days = DateTime(month.year, month.month + 1, 0).day;
    final out = <DateTime, DayStatus>{};
    for (var d = 1; d <= days; d++) {
      final day = DateTime(month.year, month.month, d);
      if (day.isAfter(_dOnly(_now))) {
        out[day] = DayStatus.future;
        continue;
      }
      final total = _sum(_sessions.where((s) => _dOnly(s.clockIn) == day));
      out[day] = total.inMinutes >= 8 * 60
          ? DayStatus.completed
          : total.inMinutes > 0
              ? DayStatus.partial
              : DayStatus.none;
    }
    return out;
  }

  List<WorkSession> sessionsForDay(DateTime day) => _sessions
      .where((s) => _dOnly(s.clockIn) == _dOnly(day))
      .toList()
    ..sort((a, b) => a.clockIn.compareTo(b.clockIn));

  List<WorkSession> recentSessions({int limit = 12}) =>
      _sessions.take(limit).toList();

  /// The first arrival (earliest clock-in) at each place per day — the
  /// "when did I first reach this place today/that day" track.
  ///
  /// Filterable to a single [day] and/or a single [locationId]. Sorted newest
  /// day first, and within a day the earliest arrival first.
  List<FirstArrival> firstArrivals({DateTime? day, String? locationId}) {
    final earliest = <String, FirstArrival>{}; // key: 'yyyy-MM-dd|geofenceId'
    for (final s in _sessions) {
      if (day != null && _dOnly(s.clockIn) != _dOnly(day)) continue;
      if (locationId != null && s.geofenceId != locationId) continue;
      final d = _dOnly(s.clockIn);
      final key = '${_dateKey(d)}|${s.geofenceId}';
      final current = earliest[key];
      if (current == null || s.clockIn.isBefore(current.time)) {
        earliest[key] = (
          day: d,
          geofenceId: s.geofenceId,
          geofenceName: s.geofenceName,
          time: s.clockIn,
        );
      }
    }
    return earliest.values.toList()
      ..sort((a, b) {
        final byDay = b.day.compareTo(a.day);
        return byDay != 0 ? byDay : a.time.compareTo(b.time);
      });
  }

  /// Every distinct day (newest first) that has at least one arrival — used to
  /// drive the day filter on the arrival log.
  List<DateTime> arrivalDays() {
    final days = _sessions.map((s) => _dOnly(s.clockIn)).toSet().toList()
      ..sort((a, b) => b.compareTo(a));
    return days;
  }

  /// All sessions, newest first.
  List<WorkSession> get allSessions => List.unmodifiable(_sessions);

  Analytics analytics() {
    final scoped = _scope(_sessions).toList();
    final closed = scoped.where((s) => !s.isOpen).toList();
    final days = scoped.map((s) => _dOnly(s.clockIn)).toSet().length;
    final total = _sum(scoped);
    final counts = <String, int>{};
    for (final s in scoped) {
      counts[s.geofenceName] = (counts[s.geofenceName] ?? 0) + 1;
    }
    final most = counts.entries.isEmpty
        ? '—'
        : (counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value)))
            .first
            .key;
    final durs = closed.map((s) => s.durationAsOf(DateTime.now())).toList()
      ..sort();
    final entryAvg = _avgMinutesOfDay(scoped.map((s) => s.clockIn));
    final exitAvg =
        _avgMinutesOfDay(closed.map((s) => s.clockOut!).toList());
    return (
      avgPerDay: days == 0 ? Duration.zero : Duration(minutes: total.inMinutes ~/ days),
      mostVisited: most,
      longest: durs.isEmpty ? Duration.zero : durs.last,
      shortest: durs.isEmpty ? Duration.zero : durs.first,
      avgEntry: fmtEntry(entryAvg),
      avgExit: fmtEntry(exitAvg),
      sessions: scoped.length,
    );
  }

  int _avgMinutesOfDay(Iterable<DateTime> times) {
    final list = times.toList();
    if (list.isEmpty) return 0;
    final sum = list.fold<int>(0, (a, t) => a + t.hour * 60 + t.minute);
    return sum ~/ list.length;
  }

  static String fmtEntry(int minutesOfDay) {
    final h = (minutesOfDay ~/ 60) % 24;
    final m = minutesOfDay % 60;
    return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
  }

  // -------------------------------------------------------------- goals

  List<Goal> get goals => List.unmodifiable(_goals);

  void addGoal(Goal g) {
    _goals.add(g);
    notifyListeners();
  }

  void updateGoal(Goal g) {
    final i = _goals.indexWhere((x) => x.id == g.id);
    if (i >= 0) _goals[i] = g;
    notifyListeners();
  }

  void removeGoal(String id) {
    _goals.removeWhere((g) => g.id == id);
    notifyListeners();
  }

  /// Sessions whose clock-in falls within [from, to).
  List<WorkSession> sessionsInRange(DateTime from, DateTime to) => _sessions
      .where((s) => !s.clockIn.isBefore(from) && s.clockIn.isBefore(to))
      .toList();

  Duration totalInRange(DateTime from, DateTime to) =>
      _sum(sessionsInRange(from, to));

  /// Today's progress toward a goal (based on matching-category sessions today).
  Duration goalProgress(Goal g) => _sum(_sessions.where((s) =>
      _dOnly(s.clockIn) == _dOnly(_now) &&
      _categoryOf(s.geofenceId) == g.category));

  LocationCategory _categoryOf(String locId) {
    final l = _locations.where((l) => l.id == locId);
    return l.isEmpty ? LocationCategory.custom : l.first.category;
  }

  // -------------------------------------------------- notifications + live

  List<AppNotification> get notifications => List.unmodifiable(_notifications);
  int get unreadCount => _notifications.where((n) => !n.read).length;

  void markAllRead() {
    for (var i = 0; i < _notifications.length; i++) {
      _notifications[i] = _notifications[i].copyWith(read: true);
    }
    notifyListeners();
  }

  LiveStatus get liveStatus {
    final site = activeSite;
    return LiveStatus(
      inside: isClockedIn,
      activeLocation: site?.name,
      accuracyMeters: 6 + _rand.nextInt(10).toDouble(),
      speedKmh: isClockedIn ? 0 : 4.2,
      address: '3rd Floor, Prestige Tech Park, Bengaluru 560103',
      batteryPercent: 76,
      gpsOn: true,
      lat: site?.lat ?? _baseLat,
      lng: site?.lng ?? _baseLng,
    );
  }

  // ----------------------------------------------------------- profile prefs

  String phone = '+91 98765 43210';
  String timezone = 'Asia/Kolkata (GMT +5:30)';
  int weeklyGoalHours = 40;
  String language = 'English';
  bool notificationsEnabled = true;
  bool entryExitAlerts = true;
  bool goalAlerts = true;

  void updateProfile({
    String? phone,
    String? timezone,
    int? weeklyGoalHours,
    String? language,
  }) {
    if (phone != null) this.phone = phone;
    if (timezone != null) this.timezone = timezone;
    if (weeklyGoalHours != null) this.weeklyGoalHours = weeklyGoalHours;
    if (language != null) this.language = language;
    notifyListeners();
  }

  void setNotifications(bool value) {
    notificationsEnabled = value;
    notifyListeners();
  }

  void setEntryExitAlerts(bool value) {
    entryExitAlerts = value;
    notifyListeners();
  }

  void setGoalAlerts(bool value) {
    goalAlerts = value;
    notifyListeners();
  }

  // -------------------------------------------------------------- mutations

  void addLocation(UserLocation loc) {
    _locations.add(loc);
    notifyListeners();
  }

  void updateLocation(UserLocation loc) {
    final i = _locations.indexWhere((l) => l.id == loc.id);
    if (i >= 0) _locations[i] = loc;
    notifyListeners();
  }

  void toggleTracking(String id) {
    final i = _locations.indexWhere((l) => l.id == id);
    if (i >= 0) {
      _locations[i] =
          _locations[i].copyWith(trackingEnabled: !_locations[i].trackingEnabled);
    }
    notifyListeners();
  }

  void archiveLocation(String id, {bool archived = true}) {
    final i = _locations.indexWhere((l) => l.id == id);
    if (i >= 0) _locations[i] = _locations[i].copyWith(archived: archived);
    notifyListeners();
  }

  void deleteLocation(String id) {
    _locations.removeWhere((l) => l.id == id);
    notifyListeners();
  }

  /// Demo clock toggle for the dashboard button.
  void toggleClock() {
    if (_open != null) {
      final i = _sessions.indexWhere((s) => s.id == _open!.id);
      if (i >= 0) {
        final s = _sessions[i];
        _sessions[i] = WorkSession(
          id: s.id,
          uid: s.uid,
          geofenceId: s.geofenceId,
          geofenceName: s.geofenceName,
          clockIn: s.clockIn,
          clockOut: _now,
          durationSeconds: _now.difference(s.clockIn).inSeconds,
          date: s.date,
          source: 'manual',
        );
      }
      _open = null;
    } else {
      final office = _locations.first;
      _open = WorkSession(
        id: 's_open',
        uid: 'me',
        geofenceId: office.id,
        geofenceName: office.name,
        clockIn: DateTime.now(),
        date: _dateKey(DateTime.now()),
        source: 'manual',
      );
      _sessions.insert(0, _open!);
    }
    notifyListeners();
  }

  String newId() => 'loc_${DateTime.now().microsecondsSinceEpoch}';
}

/// Production data source: the same surface as [MockStore], but backed by
/// Firestore. Streams the signed-in employee's own places + recent sessions;
/// mutations write through the repositories and flow back in via the streams.
///
/// Goals, notifications and profile prefs are still the in-memory defaults for
/// now — they get persisted in a later stage.
class LiveStore extends MockStore {
  LiveStore({
    required GeofenceRepository geofences,
    required ReportService report,
    required SessionRepository sessions,
    required GoalRepository goals,
    required UserRepository users,
  })  : _geofences = geofences,
        _report = report,
        _sessionRepo = sessions,
        _goalRepo = goals,
        _userRepo = users,
        super(seed: false) {
    _goals.clear(); // real goals stream fills these
    // Drive binding off the real auth state so sign-out/in (even as the same
    // user) always (re)subscribes with a valid token.
    _authSub = FirebaseAuth.instance.authStateChanges().listen(_onAuth);
  }

  final GeofenceRepository _geofences;
  final ReportService _report;
  final SessionRepository _sessionRepo;
  final GoalRepository _goalRepo;
  final UserRepository _userRepo;

  String? _uid;
  StreamSubscription<User?>? _authSub;
  StreamSubscription<List<Geofence>>? _locSub;
  StreamSubscription<List<WorkSession>>? _sesSub;
  StreamSubscription<List<Goal>>? _goalSub;
  StreamSubscription<Map<String, dynamic>>? _prefsSub;
  bool _retryScheduled = false;

  void _onAuth(User? user) {
    if (user == null) {
      _clear();
      return;
    }
    if (_uid == user.uid && _locSub != null) return;
    _uid = user.uid;
    _subscribe();
  }

  void _subscribe() {
    final uid = _uid;
    if (uid == null) return;
    _locSub?.cancel();
    _sesSub?.cancel();
    _goalSub?.cancel();
    _prefsSub?.cancel();

    _locSub = _geofences.watchForOwner(uid).listen(
      (list) {
        _locations
          ..clear()
          ..addAll(list.map(_toUserLocation));
        // Drop a dangling filter if the selected place was deleted.
        if (filterLocationId != null &&
            locationById(filterLocationId!) == null) {
          filterLocationId = null;
        }
        notifyListeners();
      },
      onError: (Object e) {
        debugPrint('places stream error: $e');
        _scheduleRetry(uid);
      },
    );

    final from = DateTime(_now.year, _now.month - 3, 1);
    _sesSub = _report.watchSince(uid, from).listen(
      (list) {
        _sessions
          ..clear()
          ..addAll(list);
        _open = null;
        for (final s in list) {
          if (s.isOpen) {
            _open = s;
            break;
          }
        }
        _rebuildNotifications();
        notifyListeners();
      },
      onError: (Object e) {
        debugPrint('sessions stream error: $e');
        _scheduleRetry(uid);
      },
    );

    _goalSub = _goalRepo.watch(uid).listen(
      (list) {
        _goals
          ..clear()
          ..addAll(list);
        notifyListeners();
      },
      onError: (Object e) => debugPrint('goals stream error: $e'),
    );

    _prefsSub = _userRepo.watchPrefs(uid).listen(
      (m) {
        if (m['phone'] is String) phone = m['phone'] as String;
        if (m['timezone'] is String) timezone = m['timezone'] as String;
        if (m['weeklyGoalHours'] is num) {
          weeklyGoalHours = (m['weeklyGoalHours'] as num).toInt();
        }
        if (m['language'] is String) language = m['language'] as String;
        if (m['notificationsEnabled'] is bool) {
          notificationsEnabled = m['notificationsEnabled'] as bool;
        }
        if (m['entryExitAlerts'] is bool) {
          entryExitAlerts = m['entryExitAlerts'] as bool;
        }
        if (m['goalAlerts'] is bool) goalAlerts = m['goalAlerts'] as bool;
        notifyListeners();
      },
      onError: (Object e) => debugPrint('prefs stream error: $e'),
    );
  }

  /// Build the in-app notification feed from real sessions (entered/left).
  void _rebuildNotifications() {
    _notifications.clear();
    for (final s in _sessions.take(12)) {
      _notifications.add(AppNotification(
        id: '${s.id}_in',
        type: NotifType.clockIn,
        title: 'Clocked in · ${s.geofenceName}',
        body: 'You arrived and the timer started.',
        time: s.clockIn,
        read: _now.difference(s.clockIn).inHours >= 3,
        geofenceId: s.geofenceId,
        geofenceName: s.geofenceName,
      ));
      if (s.clockOut != null) {
        _notifications.add(AppNotification(
          id: '${s.id}_out',
          type: NotifType.clockOut,
          title: 'Clocked out · ${s.geofenceName}',
          body: 'Session saved to your timesheet.',
          time: s.clockOut!,
          read: _now.difference(s.clockOut!).inHours >= 3,
          geofenceId: s.geofenceId,
          geofenceName: s.geofenceName,
        ));
      }
    }
    _notifications.sort((a, b) => b.time.compareTo(a.time));
  }

  /// A transient PERMISSION_DENIED (token still restoring, or rules just
  /// deployed) kills a Firestore listener; re-subscribe shortly after.
  void _scheduleRetry(String uid) {
    if (_retryScheduled) return;
    _retryScheduled = true;
    Future.delayed(const Duration(seconds: 3), () {
      _retryScheduled = false;
      if (_uid == uid) _subscribe();
    });
  }

  void _clear() {
    _uid = null;
    _locSub?.cancel();
    _sesSub?.cancel();
    _goalSub?.cancel();
    _prefsSub?.cancel();
    _locSub = null;
    _sesSub = null;
    _goalSub = null;
    _prefsSub = null;
    _locations.clear();
    _sessions.clear();
    _goals.clear();
    _notifications.clear();
    _open = null;
    notifyListeners();
  }

  @override
  void unbind() => _clear();

  @override
  Future<void> refresh() async {
    _subscribe();
    await Future<void>.delayed(const Duration(milliseconds: 700));
  }

  // ---- goal + preference persistence ----------------------------------------

  @override
  void addGoal(Goal g) {
    final uid = _uid;
    if (uid != null) _goalRepo.add(uid, g);
  }

  @override
  void updateGoal(Goal g) {
    final uid = _uid;
    if (uid != null) _goalRepo.set(uid, g);
  }

  @override
  void removeGoal(String id) {
    final uid = _uid;
    if (uid != null) _goalRepo.remove(uid, id);
  }

  @override
  void updateProfile({
    String? phone,
    String? timezone,
    int? weeklyGoalHours,
    String? language,
  }) {
    final uid = _uid;
    if (uid == null) return;
    _userRepo.savePrefs(uid, {
      if (phone != null) 'phone': phone,
      if (timezone != null) 'timezone': timezone,
      if (weeklyGoalHours != null) 'weeklyGoalHours': weeklyGoalHours,
      if (language != null) 'language': language,
    });
  }

  @override
  void setNotifications(bool value) {
    final uid = _uid;
    if (uid != null) _userRepo.savePrefs(uid, {'notificationsEnabled': value});
  }

  @override
  void setEntryExitAlerts(bool value) {
    final uid = _uid;
    if (uid != null) _userRepo.savePrefs(uid, {'entryExitAlerts': value});
  }

  @override
  void setGoalAlerts(bool value) {
    final uid = _uid;
    if (uid != null) _userRepo.savePrefs(uid, {'goalAlerts': value});
  }

  @override
  void addLocation(UserLocation loc) {
    final uid = _uid;
    if (uid == null) return;
    _geofences.create(
      name: loc.name,
      lat: loc.lat,
      lng: loc.lng,
      radius: loc.radius,
      color: loc.color,
      createdBy: uid,
      category: loc.category.name,
      notes: loc.notes,
    );
  }

  @override
  void updateLocation(UserLocation loc) => _geofences.update(_toGeofence(loc));

  @override
  void toggleTracking(String id) {
    final l = locationById(id);
    if (l != null) _geofences.setActive(id, !l.trackingEnabled);
  }

  @override
  void archiveLocation(String id, {bool archived = true}) =>
      _geofences.setArchived(id, archived);

  @override
  void deleteLocation(String id) => _geofences.delete(id);

  @override
  void toggleClock() {
    final uid = _uid;
    if (uid == null) return;
    if (_open != null) {
      _sessionRepo.clockOut(uid: uid, at: DateTime.now(), source: 'manual');
      return;
    }
    UserLocation? site;
    for (final l in _locations) {
      if (l.trackingEnabled && !l.archived) {
        site = l;
        break;
      }
    }
    site ??= _locations.isNotEmpty ? _locations.first : null;
    if (site == null) return;
    _sessionRepo.clockIn(
      uid: uid,
      geofenceId: site.id,
      geofenceName: site.name,
      at: DateTime.now(),
      source: 'manual',
    );
  }

  UserLocation _toUserLocation(Geofence g) => UserLocation(
        id: g.id,
        name: g.name,
        category: categoryFromName(g.category),
        lat: g.lat,
        lng: g.lng,
        radius: g.radius,
        color: g.color,
        notes: g.notes,
        archived: g.archived,
        trackingEnabled: g.active,
      );

  Geofence _toGeofence(UserLocation l) => Geofence(
        id: l.id,
        name: l.name,
        lat: l.lat,
        lng: l.lng,
        radius: l.radius,
        color: l.color,
        active: l.trackingEnabled,
        createdBy: _uid,
        category: l.category.name,
        notes: l.notes,
        archived: l.archived,
      );

  @override
  void dispose() {
    _authSub?.cancel();
    _locSub?.cancel();
    _sesSub?.cancel();
    _goalSub?.cancel();
    _prefsSub?.cancel();
    super.dispose();
  }
}
