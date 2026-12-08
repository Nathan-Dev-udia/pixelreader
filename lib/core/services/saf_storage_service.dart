import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'storage_scanner.dart';

/// Ponte Flutter para operações de Storage Access Framework (SAF) no Android
/// e helpers puros de formatação/identificação de URIs `content://`.
class SafStorageService {
  const SafStorageService._();

  static const MethodChannel _channel = MethodChannel(
    'com.ondapixel.pixelreader/saf',
  );

  static bool isContentUri(String path) => path.startsWith('content://');

  static bool isEpubPath(String path) {
    final trimmed = path.trim();
    if (trimmed.isEmpty) return false;
    final lower = trimmed.toLowerCase();
    if (lower.endsWith('.epub')) return true;

    try {
      final decodedLower = Uri.decodeComponent(trimmed).toLowerCase();
      if (decodedLower.endsWith('.epub')) return true;
    } catch (_) {
    }
    return false;
  }

  static String extractDefaultTitle(String path) {
    final trimmed = path.trim();
    if (trimmed.isEmpty) return 'Documento';

    if (!isContentUri(trimmed)) {
      final base = p.basenameWithoutExtension(trimmed).replaceAll('_', ' ').trim();
      return base.isEmpty ? p.basename(trimmed) : base;
    }

    final decoded = _safeDecode(trimmed);
    var leaf = decoded.split('/').where((part) => part.isNotEmpty).lastOrNull ??
        decoded;
    final colonIndex = leaf.lastIndexOf(':');
    if (colonIndex != -1 && colonIndex + 1 < leaf.length) {
      leaf = leaf.substring(colonIndex + 1);
    }
    leaf = leaf.split('/').where((part) => part.isNotEmpty).lastOrNull ?? leaf;

    final dotIndex = leaf.lastIndexOf('.');
    final withoutExt = dotIndex > 0 ? leaf.substring(0, dotIndex) : leaf;
    final cleaned = withoutExt.replaceAll('_', ' ').trim();
    return cleaned.isEmpty ? leaf : cleaned;
  }

  static String formatFolderTitle(String folder) {
    final trimmed = folder.trim();
    if (trimmed.isEmpty) return 'Pasta selecionada';

    if (!isContentUri(trimmed)) {
      final parts = trimmed
          .replaceAll('\\', '/')
          .split('/')
          .where((part) => part.isNotEmpty)
          .toList(growable: false);
      return parts.isEmpty ? trimmed : parts.last;
    }

    final treeId = _extractUriSegmentId(trimmed, 'tree') ??
        _extractUriSegmentId(trimmed, 'document');
    if (treeId != null) {
      final colonIndex = treeId.indexOf(':');
      if (colonIndex != -1) {
        final volume = treeId.substring(0, colonIndex);
        final relative = treeId.substring(colonIndex + 1).replaceAll('\\', '/');
        final parts = relative
            .split('/')
            .where((part) => part.isNotEmpty)
            .toList(growable: false);
        if (parts.isNotEmpty) {
          return parts.last;
        }
        return volume == 'primary'
            ? 'Armazenamento interno'
            : 'Armazenamento externo ($volume)';
      }
      final parts = treeId
          .split('/')
          .where((part) => part.isNotEmpty)
          .toList(growable: false);
      if (parts.isNotEmpty) {
        return parts.last;
      }
    }

    return 'Pasta selecionada';
  }

  static String formatFolderSubtitle(String folder) {
    final trimmed = folder.trim();
    if (!isContentUri(trimmed)) return trimmed;

    final treeId = _extractUriSegmentId(trimmed, 'tree') ??
        _extractUriSegmentId(trimmed, 'document');
    if (treeId != null) {
      return _formatVolumeRelativeId(treeId);
    }
    return _safeDecode(trimmed);
  }

  static String formatDisplayPath(String path) {
    final trimmed = path.trim();
    if (!isContentUri(trimmed)) return trimmed;

    final docId = _extractUriSegmentId(trimmed, 'document') ??
        _extractUriSegmentId(trimmed, 'tree');
    if (docId != null) {
      return _formatVolumeRelativeId(docId);
    }
    return _safeDecode(trimmed);
  }

  static String _formatVolumeRelativeId(String rawId) {
    final colonIndex = rawId.indexOf(':');
    if (colonIndex == -1) {
      return rawId;
    }
    final volume = rawId.substring(0, colonIndex);
    final relative = rawId
        .substring(colonIndex + 1)
        .replaceAll('\\', '/')
        .replaceAll(RegExp(r'^/+|/+$'), '');
    final rootLabel = volume == 'primary'
        ? 'Armazenamento interno'
        : 'Armazenamento externo ($volume)';
    if (relative.isEmpty) {
      return rootLabel;
    }
    return '$rootLabel/$relative';
  }

  static String? _extractUriSegmentId(String uriString, String marker) {
    try {
      final uri = Uri.parse(uriString);
      final segments = uri.pathSegments;
      final index = segments.indexOf(marker);
      if (index != -1 && index + 1 < segments.length) {
        final raw = segments[index + 1];
        if (raw.isNotEmpty) {
          return _safeDecode(raw);
        }
      }
    } catch (_) {
    }
    return null;
  }

  static String _safeDecode(String input) {
    try {
      return Uri.decodeComponent(input);
    } catch (_) {
      return input;
    }
  }

  static Future<String?> pickFolder() async {
    if (!Platform.isAndroid) return null;
    return _channel.invokeMethod<String>('pickFolder');
  }

  static Future<void> releaseFolder(String treeUri) async {
    if (!Platform.isAndroid || !isContentUri(treeUri)) return;
    try {
      await _channel.invokeMethod<bool>(
        'releaseFolder',
        <String, Object?>{'uri': treeUri},
      );
    } catch (_) {
    }
  }

  static Future<List<String>> getPersistedFolders() async {
    if (!Platform.isAndroid) return const <String>[];
    final result = await _channel.invokeListMethod<String>('getPersistedFolders');
    return result ?? const <String>[];
  }

  static Future<List<ScannedPdf>> scanTree(String treeUri) async {
    if (!Platform.isAndroid || !isContentUri(treeUri)) {
      return const <ScannedPdf>[];
    }
    final raw = await _channel.invokeListMethod<dynamic>(
      'scanTree',
      <String, Object?>{'treeUri': treeUri},
    );
    if (raw == null || raw.isEmpty) return const <ScannedPdf>[];

    final results = <ScannedPdf>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final path = item['path'] as String?;
      final title = item['title'] as String?;
      final folderPath = item['folderPath'] as String?;
      if (path == null || path.isEmpty || title == null || folderPath == null) {
        continue;
      }
      final fileSize = (item['fileSize'] as num?)?.toInt() ?? 0;
      final modifiedAt = (item['modifiedAt'] as num?)?.toInt() ?? 0;
      final fingerprint = item['fingerprint'] as String?;
      results.add(
        ScannedPdf(
          path: path,
          title: title,
          folderPath: folderPath,
          fileSize: fileSize,
          modifiedAt: modifiedAt,
          fingerprint: fingerprint,
        ),
      );
    }
    return results;
  }

  static Future<String> resolveReadablePath(
    String path, {
    int fileSize = 0,
    int modifiedAt = 0,
  }) async {
    if (!isContentUri(path)) {
      return path;
    }
    if (!Platform.isAndroid) {
      throw StateError('URIs content:// só são suportadas no Android.');
    }
    final extension = isEpubPath(path) ? '.epub' : '.pdf';
    final resolved = await _channel.invokeMethod<String>(
      'materializeToCache',
      <String, Object?>{
        'uri': path,
        'fileSize': fileSize,
        'modifiedAt': modifiedAt,
        'extension': extension,
      },
    );
    if (resolved == null || resolved.isEmpty) {
      throw StateError('Não foi possível preparar o arquivo para leitura.');
    }
    return resolved;
  }

  static Future<String?> copyToTempFile(
    String uri, {
    required String extension,
  }) async {
    if (!Platform.isAndroid || !isContentUri(uri)) return null;
    return _channel.invokeMethod<String>(
      'copyToTempFile',
      <String, Object?>{
        'uri': uri,
        'extension': extension,
      },
    );
  }

  static Future<bool> renderPdfCover({
    required String uri,
    required String targetPath,
    int targetWidth = 240,
  }) async {
    if (!Platform.isAndroid || !isContentUri(uri)) return false;
    final ok = await _channel.invokeMethod<bool>(
      'renderPdfCover',
      <String, Object?>{
        'uri': uri,
        'targetPath': targetPath,
        'targetWidth': targetWidth,
      },
    );
    return ok ?? false;
  }

  static Future<bool> deleteDocument(
    String uri, {
    int fileSize = 0,
    int modifiedAt = 0,
  }) async {
    if (!Platform.isAndroid || !isContentUri(uri)) return false;
    final extension = isEpubPath(uri) ? '.epub' : '.pdf';
    final ok = await _channel.invokeMethod<bool>(
      'deleteDocument',
      <String, Object?>{
        'uri': uri,
        'fileSize': fileSize,
        'modifiedAt': modifiedAt,
        'extension': extension,
      },
    );
    return ok ?? false;
  }
}
