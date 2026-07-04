import 'package:flutter/material.dart';

/// The kinds of place an employee can save. Each carries its own icon, a
/// suggested circle color, and an emoji for compact chips.
enum LocationCategory { office, home, gym, library, cafe, custom }

extension LocationCategoryX on LocationCategory {
  String get label => switch (this) {
        LocationCategory.office => 'Office',
        LocationCategory.home => 'Home',
        LocationCategory.gym => 'Gym',
        LocationCategory.library => 'Library',
        LocationCategory.cafe => 'Cafe',
        LocationCategory.custom => 'Custom',
      };

  IconData get icon => switch (this) {
        LocationCategory.office => Icons.apartment_rounded,
        LocationCategory.home => Icons.home_rounded,
        LocationCategory.gym => Icons.fitness_center_rounded,
        LocationCategory.library => Icons.local_library_rounded,
        LocationCategory.cafe => Icons.local_cafe_rounded,
        LocationCategory.custom => Icons.favorite_rounded,
      };

  String get emoji => switch (this) {
        LocationCategory.office => '🏢',
        LocationCategory.home => '🏠',
        LocationCategory.gym => '🏋',
        LocationCategory.library => '📚',
        LocationCategory.cafe => '☕',
        LocationCategory.custom => '❤️',
      };

  /// Suggested ARGB circle color when this category is first chosen.
  int get defaultColor => switch (this) {
        LocationCategory.office => 0xFF2962FF,
        LocationCategory.home => 0xFF00C853,
        LocationCategory.gym => 0xFFFF6D00,
        LocationCategory.library => 0xFFAA00FF,
        LocationCategory.cafe => 0xFF00B8D4,
        LocationCategory.custom => 0xFFC51162,
      };
}

LocationCategory categoryFromName(String? name) =>
    LocationCategory.values.firstWhere(
      (c) => c.name == name,
      orElse: () => LocationCategory.custom,
    );
