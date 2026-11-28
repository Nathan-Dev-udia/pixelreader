import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/app_theme.dart';

/// Persistência leve de preferências do usuário com SharedPreferences.
class SettingsService {
  SettingsService(this._prefs);

  static const _keyWatchedFolders = 'watched_folders';
  static const _keyScanAllStorage = 'scan_all_storage';
  static const _keyAppThemeMode = 'app_theme_mode';
  static const _keyReadingTheme = 'reading_theme';
  static const _keyLibraryViewMode = 'library_view_mode';

  final SharedPreferences _prefs;

  static Future<SettingsService> create() async {
    final prefs = await SharedPreferences.getInstance();
    return SettingsService(prefs);
  }

  List<String> getWatchedFolders() {
    return List<String>.from(_prefs.getStringList(_keyWatchedFolders) ?? const <String>[]);
  }

  Future<void> setWatchedFolders(List<String> folders) {
    return _prefs.setStringList(_keyWatchedFolders, folders);
  }

  bool getScanAllStorage() {
    return _prefs.getBool(_keyScanAllStorage) ?? false;
  }

  Future<void> setScanAllStorage(bool value) {
    return _prefs.setBool(_keyScanAllStorage, value);
  }

  ThemeMode getAppThemeMode() {
    return switch (_prefs.getString(_keyAppThemeMode)) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  }

  Future<void> setAppThemeMode(ThemeMode mode) {
    final value = switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
    return _prefs.setString(_keyAppThemeMode, value);
  }

  ReadingTheme getReadingTheme() {
    return ReadingTheme.fromKey(_prefs.getString(_keyReadingTheme));
  }

  Future<void> setReadingTheme(ReadingTheme theme) {
    return _prefs.setString(_keyReadingTheme, theme.storageKey);
  }

  LibraryViewMode getLibraryViewMode() {
    return LibraryViewMode.fromKey(_prefs.getString(_keyLibraryViewMode));
  }

  Future<void> setLibraryViewMode(LibraryViewMode mode) {
    return _prefs.setString(_keyLibraryViewMode, mode.storageKey);
  }
}
