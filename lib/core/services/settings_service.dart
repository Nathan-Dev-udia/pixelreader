import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/cloud_sync_payload.dart';
import '../../models/reader_typography.dart';
import '../theme/app_theme.dart';

/// Persistência leve de preferências do usuário com SharedPreferences.
class SettingsService {
  SettingsService(this._prefs);

  static const _keyWatchedFolders = 'watched_folders';
  static const _keyScanAllStorage = 'scan_all_storage';
  static const _keyAppThemeMode = 'app_theme_mode';
  static const _keyReadingTheme = 'reading_theme';
  static const _keyLibraryViewMode = 'library_view_mode';
  static const _keyShelvesGridView = 'shelves_grid_view';
  static const _keyReaderFontFamily = 'reader_font_family';
  static const _keyReaderFontSize = 'reader_font_size';
  static const _keyReaderLineHeight = 'reader_line_height';
  static const _keyReaderParagraphSpacing = 'reader_paragraph_spacing';
  static const _keyReaderHorizontalPadding = 'reader_horizontal_padding';
  static const _keyReaderJustified = 'reader_justified';
  static const _keyReaderPageTurnAnimation = 'reader_page_turn_animation';
  static const _keyTtsRate = 'tts_rate';
  static const _keyTtsPitch = 'tts_pitch';
  static const _keyTtsVoiceName = 'tts_voice_name';
  static const _keyTtsEngine = 'tts_engine';
  static const _keySettingsUpdatedAt = 'cloud_settings_updated_at';
  static const _keySkippedCloudLogin = 'skipped_cloud_login';
  static const _keyLastSyncedUid = 'cloud_last_synced_uid';

  final SharedPreferences _prefs;

  static Future<SettingsService> create() async {
    final prefs = await SharedPreferences.getInstance();
    return SettingsService(prefs);
  }

  List<String> getWatchedFolders() {
    return List<String>.from(
      _prefs.getStringList(_keyWatchedFolders) ?? const <String>[],
    );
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

  AppThemeStyle getAppThemeStyle() {
    return AppThemeStyle.fromKey(_prefs.getString(_keyAppThemeMode));
  }

  Future<void> setAppThemeStyle(AppThemeStyle style) {
    return _prefs.setString(_keyAppThemeMode, style.storageKey);
  }

  ThemeMode getAppThemeMode() {
    return switch (getAppThemeStyle()) {
      AppThemeStyle.day || AppThemeStyle.paper => ThemeMode.light,
      AppThemeStyle.dark => ThemeMode.dark,
      AppThemeStyle.system => ThemeMode.system,
    };
  }

  Future<void> setAppThemeMode(ThemeMode mode) {
    final style = switch (mode) {
      ThemeMode.light => AppThemeStyle.paper,
      ThemeMode.dark => AppThemeStyle.dark,
      ThemeMode.system => AppThemeStyle.system,
    };
    return setAppThemeStyle(style);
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

  bool getShelvesGridView() {
    return _prefs.getBool(_keyShelvesGridView) ?? false;
  }

  Future<void> setShelvesGridView(bool value) {
    return _prefs.setBool(_keyShelvesGridView, value);
  }

  ReaderTypographySettings getReaderTypography() {
    const defaults = ReaderTypographySettings.defaults;
    return ReaderTypographySettings(
      fontFamily: ReaderFontFamily.fromKey(
        _prefs.getString(_keyReaderFontFamily),
      ),
      fontSize: (_prefs.getDouble(_keyReaderFontSize) ?? defaults.fontSize)
          .clamp(14.0, 28.0),
      lineHeight: (_prefs.getDouble(_keyReaderLineHeight) ?? defaults.lineHeight)
          .clamp(1.2, 2.2),
      paragraphSpacing:
          (_prefs.getDouble(_keyReaderParagraphSpacing) ??
                  defaults.paragraphSpacing)
              .clamp(6.0, 28.0),
      horizontalPadding:
          (_prefs.getDouble(_keyReaderHorizontalPadding) ??
                  defaults.horizontalPadding)
              .clamp(12.0, 44.0),
      justified: _prefs.getBool(_keyReaderJustified) ?? defaults.justified,
      pageTurnAnimation:
          _prefs.getBool(_keyReaderPageTurnAnimation) ??
          defaults.pageTurnAnimation,
    );
  }

  Future<void> setReaderTypography(ReaderTypographySettings value) async {
    await Future.wait(<Future<void>>[
      _prefs.setString(_keyReaderFontFamily, value.fontFamily.storageKey),
      _prefs.setDouble(_keyReaderFontSize, value.fontSize),
      _prefs.setDouble(_keyReaderLineHeight, value.lineHeight),
      _prefs.setDouble(_keyReaderParagraphSpacing, value.paragraphSpacing),
      _prefs.setDouble(_keyReaderHorizontalPadding, value.horizontalPadding),
      _prefs.setBool(_keyReaderJustified, value.justified),
      _prefs.setBool(_keyReaderPageTurnAnimation, value.pageTurnAnimation),
    ]);
  }

  double getTtsRate() {
    return (_prefs.getDouble(_keyTtsRate) ?? 1.0).clamp(0.5, 2.0);
  }

  Future<void> setTtsRate(double value) {
    return _prefs.setDouble(_keyTtsRate, value.clamp(0.5, 2.0));
  }

  double getTtsPitch() {
    return (_prefs.getDouble(_keyTtsPitch) ?? 1.0).clamp(0.7, 1.4);
  }

  Future<void> setTtsPitch(double value) {
    return _prefs.setDouble(_keyTtsPitch, value.clamp(0.7, 1.4));
  }

  String? getTtsVoiceName() {
    final value = _prefs.getString(_keyTtsVoiceName)?.trim();
    if (value == null || value.isEmpty) return null;
    return value;
  }

  Future<void> setTtsVoiceName(String? value) {
    final normalized = value?.trim();
    if (normalized == null || normalized.isEmpty) {
      return _prefs.remove(_keyTtsVoiceName);
    }
    return _prefs.setString(_keyTtsVoiceName, normalized);
  }

  String getTtsEngine() {
    final value = (_prefs.getString(_keyTtsEngine) ?? 'system').trim();
    if (value == 'edge' || value == 'piper' || value == 'system') {
      return value;
    }
    return 'system';
  }

  Future<void> setTtsEngine(String value) {
    final normalized =
        (value == 'edge' || value == 'piper') ? value : 'system';
    return _prefs.setString(_keyTtsEngine, normalized);
  }

  int getSettingsUpdatedAt() {
    return _prefs.getInt(_keySettingsUpdatedAt) ?? 0;
  }

  bool getSkippedCloudLogin() {
    return _prefs.getBool(_keySkippedCloudLogin) ?? false;
  }

  Future<void> setSkippedCloudLogin(bool value) {
    return _prefs.setBool(_keySkippedCloudLogin, value);
  }

  String? getLastSyncedUid() {
    final value = _prefs.getString(_keyLastSyncedUid)?.trim();
    return (value == null || value.isEmpty) ? null : value;
  }

  Future<void> setLastSyncedUid(String? uid) {
    final trimmed = uid?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      return _prefs.remove(_keyLastSyncedUid);
    }
    return _prefs.setString(_keyLastSyncedUid, trimmed);
  }

  Future<void> touchSettingsUpdatedAt([int? timestamp]) {
    return _prefs.setInt(
      _keySettingsUpdatedAt,
      timestamp ?? DateTime.now().millisecondsSinceEpoch,
    );
  }

  CloudSettingsPayload exportCloudSettings() {
    return CloudSettingsPayload(
      appThemeStyle: getAppThemeStyle(),
      readingTheme: getReadingTheme(),
      libraryViewMode: getLibraryViewMode(),
      shelvesGridView: getShelvesGridView(),
      typography: getReaderTypography(),
      ttsRate: getTtsRate(),
      ttsPitch: getTtsPitch(),
      ttsVoiceName: getTtsVoiceName(),
      ttsEngine: getTtsEngine(),
      updatedAt: getSettingsUpdatedAt(),
    );
  }

  Future<bool> mergeCloudSettings(CloudSettingsPayload remote) async {
    final localUpdatedAt = getSettingsUpdatedAt();
    if (remote.updatedAt <= localUpdatedAt) {
      return false;
    }
    await Future.wait(<Future<void>>[
      setAppThemeStyle(remote.appThemeStyle),
      setReadingTheme(remote.readingTheme),
      setLibraryViewMode(remote.libraryViewMode),
      setShelvesGridView(remote.shelvesGridView),
      setReaderTypography(remote.typography),
      setTtsRate(remote.ttsRate),
      setTtsPitch(remote.ttsPitch),
      setTtsVoiceName(remote.ttsVoiceName),
      setTtsEngine(remote.ttsEngine),
      touchSettingsUpdatedAt(remote.updatedAt),
    ]);
    return true;
  }
}
