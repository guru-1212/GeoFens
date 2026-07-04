/// Date helpers shared across models and services.
library;

/// Parses a value coming from Firestore (or a plain map) into a [DateTime].
///
/// Handles: null, [DateTime], epoch millis [int], ISO [String], and Firestore
/// `Timestamp` (which exposes `.toDate()`). Using a dynamic `.toDate()` call
/// lets the pure-Dart model layer stay decoupled from `cloud_firestore`.
DateTime? parseTimestamp(dynamic value) {
  if (value == null) return null;
  if (value is DateTime) return value;
  if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
  if (value is String) return DateTime.tryParse(value);
  try {
    final d = (value as dynamic).toDate();
    if (d is DateTime) return d;
  } catch (_) {
    /* not a Timestamp */
  }
  return null;
}

/// Formats a date as `yyyy-MM-dd` (the `date` field used to bucket sessions).
String dateKey(DateTime d) {
  final y = d.year.toString().padLeft(4, '0');
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return '$y-$m-$day';
}

/// ISO week key `yyyy-Www` (e.g. `2026-W27`) used for weekly aggregates.
///
/// The Thursday of the current ISO week determines both the ISO year and the
/// week number (ISO-8601). Normalised to date-only to avoid DST/time drift.
String weekKey(DateTime date) {
  // Compute in UTC so day arithmetic can't be skewed by a DST transition
  // (adding days to a local wall-clock time can yield 23h/25h days).
  final d = DateTime.utc(date.year, date.month, date.day);
  // Move to Thursday of this ISO week (Mon=0..Sun=6 via (weekday+6)%7).
  final thursday = d.add(Duration(days: 3 - ((d.weekday + 6) % 7)));
  final dayOfYear =
      thursday.difference(DateTime.utc(thursday.year, 1, 1)).inDays + 1;
  final week = ((dayOfYear - 1) / 7).floor() + 1;
  return '${thursday.year.toString().padLeft(4, '0')}-W${week.toString().padLeft(2, '0')}';
}

/// Month key `yyyy-MM` used for monthly aggregates.
String monthKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}';
