import 'package:intl/intl.dart';

/// Small formatting helpers shared across the employee screens.

/// `8h 19m` / `42m` / `0m`. With [seconds], sub-hour values show `m ss`.
String fmtDur(Duration d, {bool seconds = false}) {
  final h = d.inHours;
  final m = d.inMinutes % 60;
  final s = d.inSeconds % 60;
  if (seconds && h == 0) return '${m}m ${s.toString().padLeft(2, '0')}s';
  if (h == 0 && m == 0) return '0m';
  if (h == 0) return '${m}m';
  return '${h}h ${m}m';
}

/// `6:12` clock-style duration (hours:minutes) used inside the dashboard ring.
String fmtClock(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes % 60;
  return '$h:${m.toString().padLeft(2, '0')}';
}

/// Decimal hours, e.g. `7.5`.
double hoursOf(Duration d) => d.inMinutes / 60.0;

/// `9:12 AM`.
String fmtTime(DateTime t) => DateFormat('h:mm a').format(t);

/// `Mon, 6 Jul`.
String fmtDayLong(DateTime t) => DateFormat('EEE, d MMM').format(t);

/// `08:32` 24-hour clock (used for average entry/exit).
String fmtHhmm(int minutesOfDay) {
  final h = (minutesOfDay ~/ 60) % 24;
  final m = minutesOfDay % 60;
  return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
}
