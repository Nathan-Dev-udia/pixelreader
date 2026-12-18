import 'package:flutter/material.dart';

import '../core/services/firebase_sync_service.dart';
import '../core/services/saf_storage_service.dart';
import '../core/services/settings_service.dart';
import '../core/theme/app_theme.dart';
import '../models/cloud_sync_payload.dart';
import '../models/reader_typography.dart';

/// Gerencia preferências persistidas e notifica a UI quando alteradas.
class SettingsController extends ChangeNotifier {
  SettingsController(
    this._service, {
    FirebaseSyncService? cloudSync,
  })  : _cloudSync = cloudSync ?? FirebaseSyncService.instance,
        _watchedFolders = _service.getWatchedFolders(),
        _appThemeStyle = _service.getAppThemeStyle(),
        _readingTheme = _service.getReadingTheme(),
        _libraryViewMode = _service.getLibraryViewMode(),
        _shelvesGridView = _service.getShelvesGridView(),
        _typography = _service.getReaderTypography(),
        _ttsRate = _service.getTtsRate(),
        _ttsPitch = _service.getTtsPitch(),
        _ttsVoiceName = _service.getTtsVoiceName(),
        _ttsEngine = _service.getTtsEngine(),
        _hasSkippedCloudLogin = _service.getSkippedCloudLogin(),
        _lastSyncedUid = _service.getLastSyncedUid();

  final SettingsService _service;
  final FirebaseSyncService _cloudSync;

  List<String> _watchedFolders;
  AppThemeStyle _appThemeStyle;
  ReadingTheme _readingTheme;
  LibraryViewMode _libraryViewMode;
  bool _shelvesGridView;
  ReaderTypographySettings _typography;
  double _ttsRate;
  double _ttsPitch;
  String? _ttsVoiceName;
  String _ttsEngine;
  bool _hasSkippedCloudLogin;
  String? _lastSyncedUid;

  List<String> get watchedFolders => List<String>.unmodifiable(_watchedFolders);
  bool get scanAllStorage => false;
  AppThemeStyle get appThemeStyle => _appThemeStyle;
  ThemeMode get appThemeMode => switch (_appThemeStyle) {
        AppThemeStyle.day || AppThemeStyle.paper => ThemeMode.light,
        AppThemeStyle.dark => ThemeMode.dark,
        AppThemeStyle.system => ThemeMode.system,
      };
  ReadingTheme get readingTheme => _readingTheme;
  LibraryViewMode get libraryViewMode => _libraryViewMode;
  bool get shelvesGridView => _shelvesGridView;
  ReaderTypographySettings get typography => _typography;
  double get ttsRate => _ttsRate;
  double get ttsPitch => _ttsPitch;
  String? get ttsVoiceName => _ttsVoiceName;
  String get ttsEngine => _ttsEngine;
  bool get hasSkippedCloudLogin => _hasSkippedCloudLogin;
  String? get lastSyncedUid => _lastSyncedUid;

  bool get hasSourcesConfigured => _watchedFolders.isNotEmpty;

  Future<void> setSkippedCloudLogin(bool value) async {
    if (_hasSkippedCloudLogin == value) return;
    _hasSkippedCloudLogin = value;
    await _service.setSkippedCloudLogin(value);
    notifyListeners();
  }

  Future<void> setLastSyncedUid(String? uid) async {
    final normalized = uid?.trim();
    final target = (normalized == null || normalized.isEmpty) ? null : normalized;
    if (_lastSyncedUid == target) return;
    _lastSyncedUid = target;
    await _service.setLastSyncedUid(target);
    notifyListeners();
  }

  Future<bool> addWatchedFolder(String folderPath) async {
    final normalized = _normalizePath(folderPath);
    if (normalized.isEmpty || _watchedFolders.contains(normalized)) {
      return false;
    }
    _watchedFolders = <String>[..._watchedFolders, normalized];
    await _service.setWatchedFolders(_watchedFolders);
    notifyListeners();
    return true;
  }

  Future<void> removeWatchedFolder(String folderPath) async {
    final normalized = _normalizePath(folderPath);
    _watchedFolders = _watchedFolders
        .where((folder) => folder != normalized)
        .toList(growable: false);
    await _service.setWatchedFolders(_watchedFolders);
    if (SafStorageService.isContentUri(normalized)) {
      await SafStorageService.releaseFolder(normalized);
    }
    notifyListeners();
  }

  Future<void> setScanAllStorage(bool value) async {
    await _service.setScanAllStorage(false);
    notifyListeners();
  }

  Future<void> clearAllSources() async {
    final previousFolders = _watchedFolders;
    _watchedFolders = const <String>[];
    notifyListeners();
    await Future.wait(<Future<void>>[
      _service.setWatchedFolders(const <String>[]),
      _service.setScanAllStorage(false),
      for (final folder in previousFolders)
        if (SafStorageService.isContentUri(folder))
          SafStorageService.releaseFolder(folder),
    ]);
  }

  Future<void> setAppThemeStyle(AppThemeStyle style) async {
    if (_appThemeStyle == style) return;
    _appThemeStyle = style;
    await _service.setAppThemeStyle(style);
    await _markPortableSettingChanged();
    notifyListeners();
  }

  Future<void> setAppThemeMode(ThemeMode mode) {
    final style = switch (mode) {
      ThemeMode.light => AppThemeStyle.paper,
      ThemeMode.dark => AppThemeStyle.dark,
      ThemeMode.system => AppThemeStyle.system,
    };
    return setAppThemeStyle(style);
  }

  Future<void> setReadingTheme(ReadingTheme theme) async {
    if (_readingTheme == theme) return;
    _readingTheme = theme;
    await _service.setReadingTheme(theme);
    await _markPortableSettingChanged();
    notifyListeners();
  }

  Future<void> setLibraryViewMode(LibraryViewMode mode) async {
    if (_libraryViewMode == mode) return;
    _libraryViewMode = mode;
    await _service.setLibraryViewMode(mode);
    await _markPortableSettingChanged();
    notifyListeners();
  }

  Future<void> setShelvesGridView(bool value) async {
    if (_shelvesGridView == value) return;
    _shelvesGridView = value;
    await _service.setShelvesGridView(value);
    await _markPortableSettingChanged();
    notifyListeners();
  }

  Future<void> updateTypography(ReaderTypographySettings settings) async {
    _typography = settings;
    notifyListeners();
    await _service.setReaderTypography(settings);
    await _markPortableSettingChanged();
  }

  Future<void> resetTypography() {
    return updateTypography(ReaderTypographySettings.defaults);
  }

  Future<void> setTtsRate(double value) async {
    final clamped = value.clamp(0.5, 2.0);
    if (_ttsRate == clamped) return;
    _ttsRate = clamped;
    notifyListeners();
    await _service.setTtsRate(clamped);
    await _markPortableSettingChanged();
  }

  Future<void> setTtsPitch(double value) async {
    final clamped = value.clamp(0.7, 1.4);
    if (_ttsPitch == clamped) return;
    _ttsPitch = clamped;
    notifyListeners();
    await _service.setTtsPitch(clamped);
    await _markPortableSettingChanged();
  }

  Future<void> setTtsVoiceName(String? value) async {
    final normalized = value?.trim();
    final target = (normalized == null || normalized.isEmpty) ? null : normalized;
    if (_ttsVoiceName == target) return;
    _ttsVoiceName = target;
    notifyListeners();
    await _service.setTtsVoiceName(target);
    await _markPortableSettingChanged();
  }

  Future<void> setTtsEngine(String value) async {
    final normalized =
        (value == 'edge' || value == 'piper') ? value : 'system';
    if (_ttsEngine == normalized) return;
    _ttsEngine = normalized;
    notifyListeners();
    await _service.setTtsEngine(normalized);
    await _markPortableSettingChanged();
  }

  CloudSettingsPayload exportCloudSettings() => _service.exportCloudSettings();

  Future<bool> applyCloudSettings(CloudSettingsPayload remote) async {
    final changed = await _service.mergeCloudSettings(remote);
    if (!changed) return false;
    _appThemeStyle = _service.getAppThemeStyle();
    _readingTheme = _service.getReadingTheme();
    _libraryViewMode = _service.getLibraryViewMode();
    _shelvesGridView = _service.getShelvesGridView();
    _typography = _service.getReaderTypography();
    _ttsRate = _service.getTtsRate();
    _ttsPitch = _service.getTtsPitch();
    _ttsVoiceName = _service.getTtsVoiceName();
    _ttsEngine = _service.getTtsEngine();
    notifyListeners();
    return true;
  }

  Future<void> _markPortableSettingChanged() async {
    await _service.touchSettingsUpdatedAt();
    _cloudSync.schedulePush();
  }

  String _normalizePath(String path) {
    var normalized = path.trim();
    while (normalized.length > 1 && normalized.endsWith('/')) {
      normalized = normalized.substring(0, normalized.length - 1);
    }
    return normalized;
  }
}
