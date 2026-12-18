import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef UpdateProgressCallback =
    void Function(double progress, int receivedBytes, int? totalBytes);

typedef UpdateCheckOverride = Future<AppUpdateInfo> Function();

/// Informações de uma release disponível no GitHub Releases em comparação com o APK instalado.
@immutable
class AppUpdateInfo {
  const AppUpdateInfo({
    required this.currentVersion,
    required this.currentBuildNumber,
    required this.latestTag,
    required this.latestBuildNumber,
    required this.releaseName,
    required this.releaseNotes,
    required this.downloadUrl,
    required this.assetName,
    required this.assetSizeBytes,
    required this.hasUpdate,
  });

  final String currentVersion;
  final int currentBuildNumber;
  final String latestTag;
  final int? latestBuildNumber;
  final String releaseName;
  final String releaseNotes;
  final String? downloadUrl;
  final String assetName;
  final int? assetSizeBytes;
  final bool hasUpdate;
}

/// Status retornado pela API Google Play In-App Updates.
enum PlayUpdateCheckStatus {
  disabled,
  upToDate,
  updateAvailable,
  downloaded,
  inProgress,
  notOwned,
  error,
}

/// Resultado de verificação de atualização na Google Play Store.
@immutable
class PlayUpdateInfo {
  const PlayUpdateInfo({
    required this.status,
    this.availableVersionCode,
    this.flexibleAllowed = false,
    this.immediateAllowed = false,
    this.errorMessage,
  });

  final PlayUpdateCheckStatus status;
  final int? availableVersionCode;
  final bool flexibleAllowed;
  final bool immediateAllowed;
  final String? errorMessage;

  factory PlayUpdateInfo.fromChannelMap(Map<Object?, Object?>? map) {
    if (map == null) {
      return const PlayUpdateInfo(status: PlayUpdateCheckStatus.error);
    }
    final rawStatus = map['status'] as String?;
    final status = switch (rawStatus) {
      'disabled' => PlayUpdateCheckStatus.disabled,
      'up_to_date' => PlayUpdateCheckStatus.upToDate,
      'update_available' => PlayUpdateCheckStatus.updateAvailable,
      'downloaded' => PlayUpdateCheckStatus.downloaded,
      'in_progress' => PlayUpdateCheckStatus.inProgress,
      'not_owned' => PlayUpdateCheckStatus.notOwned,
      _ => PlayUpdateCheckStatus.error,
    };
    final rawVersionCode = map['availableVersionCode'];
    final availableVersionCode = rawVersionCode is int
        ? rawVersionCode
        : (rawVersionCode is num ? rawVersionCode.toInt() : null);
    return PlayUpdateInfo(
      status: status,
      availableVersionCode: availableVersionCode,
      flexibleAllowed: map['flexibleAllowed'] == true,
      immediateAllowed: map['immediateAllowed'] == true,
      errorMessage: map['message'] as String?,
    );
  }
}

/// Notas exibidas na tela de "Novidades" após uma atualização instalada.
@immutable
class WhatsNewInfo {
  const WhatsNewInfo({
    required this.versionLabel,
    required this.releaseName,
    required this.releaseNotes,
  });

  final String versionLabel;
  final String releaseName;
  final String releaseNotes;
}

/// Consulta GitHub Releases para `Nathan-Dev-udia/pixelreader` e coordena o
/// download do APK e a exibição das novidades pós-atualização.
class AppUpdateService {
  AppUpdateService({
    HttpClient Function()? httpClientFactory,
    Future<PackageInfo> Function()? packageInfoLoader,
    UpdateCheckOverride? checkOverride,
    Directory? updatesDirectory,
    MethodChannel? channel,
  }) : _httpClientFactory = httpClientFactory ?? HttpClient.new,
       _packageInfoLoader = packageInfoLoader ?? _defaultPackageInfoLoader,
       _checkOverride = checkOverride,
       _updatesDirectory = updatesDirectory,
       _channel = channel ?? _defaultChannel;

  static const String latestReleaseApiUrl =
      'https://api.github.com/repos/Nathan-Dev-udia/pixelreader/releases/latest';
  static const String tagReleaseApiBaseUrl =
      'https://api.github.com/repos/Nathan-Dev-udia/pixelreader/releases/tags';
  static const String _userAgent = 'PixelReader-AutoUpdater/1.0';
  static const String _updatesFolderName = 'pixelreader_updates';
  static const MethodChannel _defaultChannel = MethodChannel(
    'com.ondapixel.pixelreader/updater',
  );
  static const EventChannel _playUpdateEventsChannel = EventChannel(
    'com.ondapixel.pixelreader/play_update_events',
  );

  static bool isSelfUpdateEnabledForFlavor(String? flavor) {
    if (flavor == 'github') return true;
    if (flavor == 'play') return false;
    return const bool.fromEnvironment('ENABLE_SELF_UPDATE', defaultValue: false);
  }

  static bool get isSelfUpdateEnabled => isSelfUpdateEnabledForFlavor(appFlavor);

  static bool isPlayInAppUpdateEnabledForFlavor(String? flavor) {
    if (flavor == 'play') return true;
    if (flavor == 'github') return false;
    return const bool.fromEnvironment(
      'ENABLE_PLAY_IN_APP_UPDATE',
      defaultValue: false,
    );
  }

  static bool get isPlayInAppUpdateEnabled =>
      isPlayInAppUpdateEnabledForFlavor(appFlavor);

  Stream<String> get onPlayUpdateEvents => _playUpdateEventsChannel
      .receiveBroadcastStream()
      .where((event) => event is String)
      .cast<String>();

  Future<PlayUpdateInfo> checkPlayStoreUpdate() async {
    try {
      final result = await _channel.invokeMapMethod<Object?, Object?>(
        'checkPlayUpdate',
      );
      return PlayUpdateInfo.fromChannelMap(result);
    } on MissingPluginException {
      return const PlayUpdateInfo(status: PlayUpdateCheckStatus.disabled);
    } on PlatformException catch (e) {
      return PlayUpdateInfo(
        status: PlayUpdateCheckStatus.error,
        errorMessage: e.message,
      );
    }
  }

  Future<String> startPlayStoreUpdate({bool immediate = false}) async {
    try {
      return await _channel.invokeMethod<String>(
            'startPlayUpdate',
            <String, Object>{'immediate': immediate},
          ) ??
          'failed';
    } on MissingPluginException {
      return 'disabled';
    } on PlatformException {
      return 'failed';
    }
  }

  Future<bool> completePlayStoreUpdate() async {
    try {
      return await _channel.invokeMethod<bool>('completePlayUpdate') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> openPlayStorePage() async {
    try {
      return await _channel.invokeMethod<bool>('openPlayStore') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  static const String _lastSeenBuildKey = 'update_last_seen_build';
  static const String _pendingTagKey = 'update_pending_tag';
  static const String _pendingNameKey = 'update_pending_name';
  static const String _pendingNotesKey = 'update_pending_notes';
  static const String _pendingBuildKey = 'update_pending_build';

  final HttpClient Function() _httpClientFactory;
  final Future<PackageInfo> Function() _packageInfoLoader;
  final UpdateCheckOverride? _checkOverride;
  final Directory? _updatesDirectory;
  final MethodChannel _channel;

  Directory get _resolvedUpdatesDir =>
      _updatesDirectory ??
      Directory('${Directory.systemTemp.path}/$_updatesFolderName');

  static Future<PackageInfo> _defaultPackageInfoLoader() async {
    try {
      return await PackageInfo.fromPlatform();
    } on MissingPluginException {
      return PackageInfo(
        appName: 'PixelReader',
        packageName: 'com.ondapixel.pixelreader',
        version: '1.0.0',
        buildNumber: '1',
      );
    }
  }

  /// Extrai o número de build de tags como `v1.0.14` ou `1.0.4+9`.
  static int? parseBuildNumberFromTag(String tag) {
    final cleaned = tag.trim();
    if (cleaned.isEmpty) return null;

    if (cleaned.contains('+')) {
      final buildPart = cleaned.split('+').last;
      final digits = buildPart.replaceAll(RegExp(r'[^0-9]'), '');
      final parsed = int.tryParse(digits);
      if (parsed != null) return parsed;
    }

    final withoutPrefix = cleaned.replaceFirst(RegExp(r'^[vV]'), '');
    final segments = withoutPrefix.split('.');
    for (var i = segments.length - 1; i >= 0; i--) {
      final match = RegExp(r'^(\d+)').firstMatch(segments[i].trim());
      if (match != null) {
        final parsed = int.tryParse(match.group(1)!);
        if (parsed != null) return parsed;
      }
    }

    final fallback = RegExp(r'(\d+)').allMatches(cleaned).lastOrNull;
    return fallback == null ? null : int.tryParse(fallback.group(1)!);
  }

  /// Constrói [AppUpdateInfo] a partir do JSON da API de Releases do GitHub.
  static AppUpdateInfo parseReleasePayload(
    Map<String, dynamic> payload, {
    required String currentVersion,
    required int currentBuildNumber,
  }) {
    final latestTag = (payload['tag_name'] as String? ?? '').trim();
    final releaseName = (payload['name'] as String? ?? latestTag).trim();
    final releaseNotes = (payload['body'] as String? ?? '').trim();
    final latestBuild = parseBuildNumberFromTag(latestTag);

    final asset = _pickApkAsset(payload['assets']);
    final downloadUrl = asset?['browser_download_url'] as String?;
    final assetName = (asset?['name'] as String? ?? 'PixelReader-arm64.apk')
        .trim();
    final assetSize = asset?['size'] is int ? asset!['size'] as int : null;

    final hasUpdate =
        latestBuild != null &&
        latestBuild > currentBuildNumber &&
        downloadUrl != null &&
        downloadUrl.isNotEmpty;

    return AppUpdateInfo(
      currentVersion: currentVersion,
      currentBuildNumber: currentBuildNumber,
      latestTag: latestTag,
      latestBuildNumber: latestBuild,
      releaseName: releaseName.isEmpty ? latestTag : releaseName,
      releaseNotes: releaseNotes,
      downloadUrl: downloadUrl,
      assetName: assetName,
      assetSizeBytes: assetSize,
      hasUpdate: hasUpdate,
    );
  }

  Future<String> getInstalledVersionLabel() async {
    final pkg = await _packageInfoLoader();
    final build = int.tryParse(pkg.buildNumber.trim()) ?? 1;
    return 'v${pkg.version}+$build';
  }

  Future<void> cleanupStaleUpdates({String? exceptPath}) async {
    final dir = _resolvedUpdatesDir;
    try {
      if (!dir.existsSync()) return;
      for (final entity in dir.listSync()) {
        if (entity is! File) continue;
        if (exceptPath != null && entity.path == exceptPath) continue;
        try {
          entity.deleteSync();
        } catch (_) {}
      }
    } catch (_) {}
  }

  Future<Map<String, dynamic>?> _fetchReleaseJson(String url) async {
    final client = _httpClientFactory();
    client.connectionTimeout = const Duration(seconds: 10);
    try {
      final request = await client
          .getUrl(Uri.parse(url))
          .timeout(const Duration(seconds: 12));
      request.headers.set(HttpHeaders.userAgentHeader, _userAgent);
      request.headers.set(
        HttpHeaders.acceptHeader,
        'application/vnd.github+json',
      );

      final response = await request.close().timeout(
        const Duration(seconds: 12),
      );
      if (response.statusCode == HttpStatus.notFound) {
        return null;
      }
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException(
          'GitHub API respondeu com HTTP ${response.statusCode}',
          uri: Uri.parse(url),
        );
      }

      final rawBody = await utf8.decoder
          .bind(response)
          .join()
          .timeout(const Duration(seconds: 12));
      final decoded = jsonDecode(rawBody);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Resposta inválida da API de releases.');
      }
      return decoded;
    } finally {
      client.close(force: true);
    }
  }

  /// Consulta a última release pública do repositório no GitHub.
  Future<AppUpdateInfo> checkForUpdate() async {
    if (_checkOverride != null) {
      return _checkOverride();
    }

    final pkg = await _packageInfoLoader();
    final currentBuild = int.tryParse(pkg.buildNumber.trim()) ?? 1;
    final currentVersion = '${pkg.version}+$currentBuild';

    final payload = await _fetchReleaseJson(latestReleaseApiUrl);
    if (payload == null) {
      return AppUpdateInfo(
        currentVersion: currentVersion,
        currentBuildNumber: currentBuild,
        latestTag: '',
        latestBuildNumber: null,
        releaseName: 'Nenhuma release publicada',
        releaseNotes: '',
        downloadUrl: null,
        assetName: 'PixelReader-arm64.apk',
        assetSizeBytes: null,
        hasUpdate: false,
      );
    }

    return parseReleasePayload(
      payload,
      currentVersion: currentVersion,
      currentBuildNumber: currentBuild,
    );
  }

  /// Baixa o APK da release e inicia o instalador nativo do Android.
  Future<bool> downloadAndInstall(
    AppUpdateInfo update, {
    UpdateProgressCallback? onProgress,
  }) async {
    final url = update.downloadUrl;
    if (url == null || url.isEmpty) {
      throw StateError('Release não contém link de download de APK.');
    }

    await cleanupStaleUpdates();

    final updatesDir = _resolvedUpdatesDir;
    await updatesDir.create(recursive: true);

    final sanitizedName = update.assetName
        .replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_')
        .trim();
    final targetName = sanitizedName.toLowerCase().endsWith('.apk')
        ? sanitizedName
        : 'PixelReader-update.apk';
    final partFile = File('${updatesDir.path}/$targetName.part');
    final apkFile = File('${updatesDir.path}/$targetName');
    if (await partFile.exists()) await partFile.delete();
    if (await apkFile.exists()) await apkFile.delete();

    final client = _httpClientFactory();
    client.connectionTimeout = const Duration(seconds: 15);
    IOSink? sink;
    try {
      final request = await client
          .getUrl(Uri.parse(url))
          .timeout(const Duration(seconds: 20));
      request.followRedirects = true;
      request.maxRedirects = 6;
      request.headers.set(HttpHeaders.userAgentHeader, _userAgent);

      final response = await request.close().timeout(
        const Duration(minutes: 3),
      );
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException(
          'Falha ao baixar APK (HTTP ${response.statusCode})',
          uri: Uri.parse(url),
        );
      }

      final totalBytes = response.contentLength > 0
          ? response.contentLength
          : update.assetSizeBytes;

      sink = partFile.openWrite();
      var receivedBytes = 0;
      await for (final chunk in response) {
        sink.add(chunk);
        receivedBytes += chunk.length;
        final progress = totalBytes != null && totalBytes > 0
            ? (receivedBytes / totalBytes).clamp(0.0, 1.0)
            : 0.0;
        onProgress?.call(progress, receivedBytes, totalBytes);
      }
      await sink.flush();
      await sink.close();
      sink = null;

      if (await partFile.length() == 0) {
        throw const FileSystemException('Arquivo APK baixado está vazio.');
      }

      await partFile.rename(apkFile.path);
      onProgress?.call(1.0, receivedBytes, totalBytes ?? receivedBytes);

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_pendingTagKey, update.latestTag);
      await prefs.setString(_pendingNameKey, update.releaseName);
      await prefs.setString(_pendingNotesKey, update.releaseNotes);
      if (update.latestBuildNumber != null) {
        await prefs.setInt(_pendingBuildKey, update.latestBuildNumber!);
      }

      final launched =
          await _channel.invokeMethod<bool>('installApk', <String, String>{
            'filePath': apkFile.path,
          }) ??
          false;
      if (!launched) {
        await cleanupStaleUpdates();
      }
      return launched;
    } catch (_) {
      await sink?.close();
      if (await partFile.exists()) {
        try {
          await partFile.delete();
        } catch (_) {}
      }
      rethrow;
    } finally {
      client.close(force: true);
    }
  }

  /// Verifica se o app acabou de ser atualizado para uma nova versão e retorna
  /// as novidades (changelog) uma única vez.
  Future<WhatsNewInfo?> consumeWhatsNewIfUpdated() async {
    final pkg = await _packageInfoLoader();
    final currentBuild = int.tryParse(pkg.buildNumber.trim()) ?? 1;
    final prefs = await SharedPreferences.getInstance();

    final lastSeen = prefs.getInt(_lastSeenBuildKey);
    if (lastSeen == null) {
      await prefs.setInt(_lastSeenBuildKey, currentBuild);
      return null;
    }

    if (currentBuild <= lastSeen) {
      return null;
    }

    await prefs.setInt(_lastSeenBuildKey, currentBuild);
    await cleanupStaleUpdates();

    final pendingBuild = prefs.getInt(_pendingBuildKey);
    final pendingTag = prefs.getString(_pendingTagKey) ?? '';
    final pendingName = prefs.getString(_pendingNameKey) ?? '';
    final pendingNotes = prefs.getString(_pendingNotesKey) ?? '';

    await prefs.remove(_pendingBuildKey);
    await prefs.remove(_pendingTagKey);
    await prefs.remove(_pendingNameKey);
    await prefs.remove(_pendingNotesKey);

    if (pendingBuild == currentBuild &&
        (pendingNotes.trim().isNotEmpty || pendingName.trim().isNotEmpty)) {
      return WhatsNewInfo(
        versionLabel: pendingTag.isNotEmpty ? pendingTag : 'v${pkg.version}',
        releaseName:
            pendingName.isNotEmpty ? pendingName : 'PixelReader v${pkg.version}',
        releaseNotes: pendingNotes.trim(),
      );
    }

    try {
      final tagUrl = '$tagReleaseApiBaseUrl/v1.0.$currentBuild';
      final payload =
          await _fetchReleaseJson(tagUrl) ??
          await _fetchReleaseJson(latestReleaseApiUrl);
      if (payload != null) {
        final parsed = parseReleasePayload(
          payload,
          currentVersion: '${pkg.version}+$currentBuild',
          currentBuildNumber: currentBuild,
        );
        return WhatsNewInfo(
          versionLabel:
              parsed.latestTag.isNotEmpty ? parsed.latestTag : 'v${pkg.version}',
          releaseName: parsed.releaseName.isNotEmpty
              ? parsed.releaseName
              : 'PixelReader v${pkg.version}',
          releaseNotes: parsed.releaseNotes,
        );
      }
    } catch (_) {
      // Melhor esforço ao buscar notas online após atualização manual.
    }

    return WhatsNewInfo(
      versionLabel: 'v${pkg.version}',
      releaseName: 'PixelReader v${pkg.version}+$currentBuild',
      releaseNotes:
          'Aplicativo atualizado para a build $currentBuild com melhorias e correções recentes.',
    );
  }

  static Map<String, dynamic>? _pickApkAsset(Object? rawAssets) {
    if (rawAssets is! List) return null;
    Map<String, dynamic>? fallbackApk;
    for (final entry in rawAssets) {
      if (entry is! Map) continue;
      final map = entry.cast<String, dynamic>();
      final name = (map['name'] as String? ?? '').toLowerCase();
      final url = map['browser_download_url'] as String? ?? '';
      if (!name.endsWith('.apk') || url.isEmpty) continue;
      if (name.contains('arm64')) {
        return map;
      }
      fallbackApk ??= map;
    }
    return fallbackApk;
  }
}
