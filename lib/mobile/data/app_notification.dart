import 'package:flutter/material.dart';

/// The kinds of alert GeoFens raises. Drives the icon + color in the list.
enum NotifType {
  entered,
  clockIn,
  left,
  clockOut,
  gpsOff,
  batterySaver,
  goalDone,
}

extension NotifTypeX on NotifType {
  IconData get icon => switch (this) {
        NotifType.entered => Icons.login_rounded,
        NotifType.clockIn => Icons.play_circle_rounded,
        NotifType.left => Icons.logout_rounded,
        NotifType.clockOut => Icons.stop_circle_rounded,
        NotifType.gpsOff => Icons.gps_off_rounded,
        NotifType.batterySaver => Icons.battery_alert_rounded,
        NotifType.goalDone => Icons.emoji_events_rounded,
      };

  /// true for warnings (rendered in the warning color).
  bool get isWarning =>
      this == NotifType.gpsOff || this == NotifType.batterySaver;

  bool get isGood => this == NotifType.goalDone || this == NotifType.clockIn;

  /// An arrival at a place (geofence enter or the clock-in it triggers).
  bool get isEntry => this == NotifType.entered || this == NotifType.clockIn;

  /// A departure from a place (geofence exit or the clock-out it triggers).
  bool get isExit => this == NotifType.left || this == NotifType.clockOut;
}

class AppNotification {
  final String id;
  final NotifType type;
  final String title;
  final String body;
  final DateTime time;
  final bool read;

  /// The place this alert is about, when it has one (entry/exit/clock events).
  /// Null for place-less alerts like battery-saver or goal reached — these are
  /// hidden when a place filter is active.
  final String? geofenceId;
  final String? geofenceName;

  const AppNotification({
    required this.id,
    required this.type,
    required this.title,
    required this.body,
    required this.time,
    this.read = false,
    this.geofenceId,
    this.geofenceName,
  });

  AppNotification copyWith({bool? read}) => AppNotification(
        id: id,
        type: type,
        title: title,
        body: body,
        time: time,
        read: read ?? this.read,
        geofenceId: geofenceId,
        geofenceName: geofenceName,
      );
}
