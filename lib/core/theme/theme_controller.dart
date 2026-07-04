import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Holds the current [ThemeMode] and persists the user's choice.
///
/// Defaults to [ThemeMode.system] (follows the OS dark/light setting) until the
/// user overrides it via the in-app toggle.
class ThemeController extends ChangeNotifier {
  static const _prefsKey = 'themeMode';

  ThemeMode _themeMode = ThemeMode.system;
  ThemeMode get themeMode => _themeMode;

  /// Load the persisted preference. Call once during app bootstrap.
  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _themeMode = _fromString(prefs.getString(_prefsKey));
    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (mode == _themeMode) return;
    _themeMode = mode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, mode.name);
  }

  ThemeMode _fromString(String? value) {
    switch (value) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }
}
