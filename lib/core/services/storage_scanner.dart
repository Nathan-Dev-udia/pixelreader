import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'file_fingerprint.dart';
import 'saf_storage_service.dart';

/// Metadados leves retornados pelo scanner em isolate separado.
class ScannedPdf {
  const ScannedPdf({
    required this.path,
    required this.title,
    required this.folderPath,
    required this.fileSize,
    required this.modifiedAt,
    this.fingerprint,
  });

  final String path;
  final String title;
  final String folderPath;
  final int fileSize;
  final int modifiedAt;
  final String? fingerprint;
}

class _ScanRequest {
  const _ScanRequest({
    required this.roots,
    required this.scanAllStorage,
  });

  final List<String> roots;
  final bool scanAllStorage;
}

/// Faz varredura de PDFs em Isolate (`compute`) para manter a UI fluida.
class StorageScanner {
  const StorageScanner._();

  static const String androidPrimaryStorage = '/storage/emulated/0';

  static Future<List<ScannedPdf>> scan({
    required List<String> folders,
    bool scanAllStorage = false,
  }) async {
    final normalizedFolders = folders
        .where((folder) => folder.trim().isNotEmpty)
        .toList(growable: false);
    if (normalizedFolders.isEmpty && !scanAllStorage) {
      return const <ScannedPdf>[];
    }

    final safTrees = <String>[];
    final localRoots = <String>[];
    for (final folder in normalizedFolders) {
      if (SafStorageService.isContentUri(folder)) {
        safTrees.add(folder);
      } else {
        localRoots.add(folder);
      }
    }

    final results = <ScannedPdf>[];
    final seenPaths = <String>{};

    for (final treeUri in safTrees) {
      final safScanned = await SafStorageService.scanTree(treeUri);
      for (final file in safScanned) {
        if (seenPaths.add(file.path)) {
          results.add(file);
        }
      }
    }

    final rootsToScan = scanAllStorage
        ? const <String>[androidPrimaryStorage]
        : localRoots;

    if (rootsToScan.isNotEmpty) {
      final localScanned = await compute(
        _scanInIsolate,
        _ScanRequest(roots: rootsToScan, scanAllStorage: scanAllStorage),
      );
      for (final file in localScanned) {
        if (seenPaths.add(file.path)) {
          results.add(file);
        }
      }
    }

    return results;
  }
}

List<ScannedPdf> _scanInIsolate(_ScanRequest request) {
  final results = <ScannedPdf>[];
  final seenPaths = <String>{};

  for (final root in request.roots) {
    final rootDir = Directory(root);
    if (!rootDir.existsSync()) continue;
    _walkDirectory(
      directory: rootDir,
      ignoreAndroidSystemDirs: request.scanAllStorage,
      seenPaths: seenPaths,
      results: results,
    );
  }

  return results;
}

void _walkDirectory({
  required Directory directory,
  required bool ignoreAndroidSystemDirs,
  required Set<String> seenPaths,
  required List<ScannedPdf> results,
}) {
  List<FileSystemEntity> entries;
  try {
    entries = directory.listSync(followLinks: false);
  } on FileSystemException {
    return;
  }

  for (final entity in entries) {
    final name = p.basename(entity.path);
    if (name.startsWith('.')) continue;

    if (entity is Directory) {
      if (ignoreAndroidSystemDirs && _isIgnoredSystemFolder(entity.path)) {
        continue;
      }
      _walkDirectory(
        directory: entity,
        ignoreAndroidSystemDirs: ignoreAndroidSystemDirs,
        seenPaths: seenPaths,
        results: results,
      );
    } else if (entity is File) {
      final lowerName = name.toLowerCase();
      if (!lowerName.endsWith('.pdf') && !lowerName.endsWith('.epub')) continue;
      final path = entity.path;
      if (!seenPaths.add(path)) continue;

      try {
        final stat = entity.statSync();
        if (stat.type != FileSystemEntityType.file) continue;
        results.add(
          ScannedPdf(
            path: path,
            title: _deriveTitle(name),
            folderPath: p.dirname(path),
            fileSize: stat.size,
            modifiedAt: stat.modified.millisecondsSinceEpoch,
            fingerprint: computeFileFingerprintSync(entity),
          ),
        );
      } on FileSystemException {
        continue;
      }
    }
  }
}

bool _isIgnoredSystemFolder(String path) {
  final normalized = path.replaceAll('\\', '/').toLowerCase();
  return normalized.endsWith('/android/data') ||
      normalized.endsWith('/android/obb') ||
      normalized.contains('/android/data/') ||
      normalized.contains('/android/obb/');
}

String _deriveTitle(String filename) {
  final withoutExt = p.basenameWithoutExtension(filename);
  final cleaned = withoutExt.replaceAll('_', ' ').trim();
  return cleaned.isEmpty ? filename : cleaned;
}
