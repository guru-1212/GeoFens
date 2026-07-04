import 'location_category.dart';

/// A working-hours target the employee sets for a category, e.g. Office = 8h.
class Goal {
  final String id;
  final String label;
  final LocationCategory category;

  /// Target for the goal's period.
  final Duration target;

  /// daily target vs weekly target.
  final bool daily;

  const Goal({
    required this.id,
    required this.label,
    required this.category,
    required this.target,
    this.daily = true,
  });

  Goal copyWith({String? label, Duration? target, bool? daily}) => Goal(
        id: id,
        label: label ?? this.label,
        category: category,
        target: target ?? this.target,
        daily: daily ?? this.daily,
      );

  Map<String, dynamic> toMap() => {
        'label': label,
        'category': category.name,
        'targetMinutes': target.inMinutes,
        'daily': daily,
      };

  factory Goal.fromMap(String id, Map<String, dynamic> map) => Goal(
        id: id,
        label: (map['label'] as String?) ?? '',
        category: categoryFromName(map['category'] as String?),
        target: Duration(minutes: (map['targetMinutes'] as num?)?.toInt() ?? 0),
        daily: (map['daily'] as bool?) ?? true,
      );
}
