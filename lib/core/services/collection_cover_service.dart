import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

Uint8List? _encodeCollectionCoverJpg(Uint8List rawBytes) {
  final decoded = img.decodeImage(rawBytes);
  if (decoded == null) return null;
  final resized = decoded.width > 600
      ? img.copyResize(
          decoded,
          width: 600,
          interpolation: img.Interpolation.average,
        )
      : decoded;
  return Uint8List.fromList(img.encodeJpg(resized, quality: 88));
}

/// Gerencia imagens personalizadas escolhidas pelo usuário para capas de
/// prateleiras e pastas da lista de desejos.
abstract final class CollectionCoverService {
  static Future<String?> pickAndSaveCollectionCover({
    required String prefix,
    required int id,
    String? previousPath,
  }) async {
    final files = await FilePicker.pickFiles(
      type: FileType.image,
    );
    if (files.isEmpty) return null;

    final file = files.first;
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) return null;

    final jpgBytes = await compute(_encodeCollectionCoverJpg, bytes);
    if (jpgBytes == null) return null;

    final supportDir = await getApplicationSupportDirectory();
    final coversDir = Directory(p.join(supportDir.path, 'collection_covers'));
    if (!await coversDir.exists()) {
      await coversDir.create(recursive: true);
    }

    final stamp = DateTime.now().millisecondsSinceEpoch;
    final targetPath = p.join(coversDir.path, '${prefix}_${id}_$stamp.jpg');
    await File(targetPath).writeAsBytes(jpgBytes, flush: true);

    if (previousPath != null &&
        previousPath.isNotEmpty &&
        previousPath != targetPath) {
      await deleteCollectionCover(previousPath);
    }

    return targetPath;
  }

  static Future<void> deleteCollectionCover(String? path) async {
    if (path == null || path.isEmpty) return;
    final file = File(path);
    if (await file.exists()) {
      try {
        await file.delete();
      } catch (_) {}
    }
  }
}
