import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';

import 'epub_parser.dart';
import 'saf_storage_service.dart';

class _EncodeCoverRequest {
  const _EncodeCoverRequest({
    required this.pixels,
    required this.width,
    required this.height,
  });

  final Uint8List pixels;
  final int width;
  final int height;
}

Uint8List _encodeCoverJpg(_EncodeCoverRequest request) {
  final decoded = img.Image.fromBytes(
    width: request.width,
    height: request.height,
    bytes: request.pixels.buffer,
    bytesOffset: request.pixels.offsetInBytes,
    order: img.ChannelOrder.bgra,
    numChannels: 4,
  );
  return Uint8List.fromList(img.encodeJpg(decoded, quality: 82));
}

Uint8List? _resizeImageToCoverJpg(Uint8List rawBytes) {
  final decoded = img.decodeImage(rawBytes);
  if (decoded == null) return null;
  final resized = decoded.width > 240
      ? img.copyResize(
          decoded,
          width: 240,
          interpolation: img.Interpolation.average,
        )
      : decoded;
  return Uint8List.fromList(img.encodeJpg(resized, quality: 84));
}

/// Gera e armazena em cache miniaturas da capa de PDFs (página 1) e EPUBs.
///
/// Usa fila sequencial (1 tarefa por vez), codificação JPEG fora da UI thread
/// (`compute`) e suporte a pausa quando o leitor está aberto.
class CoverService {
  CoverService._();

  static final CoverService instance = CoverService._();

  static const int _maxConcurrentJobs = 1;
  static const double _targetCoverWidth = 240;

  final Queue<_CoverJob> _queue = Queue<_CoverJob>();
  final Map<String, Future<String?>> _inFlight = <String, Future<String?>>{};
  int _activeJobs = 0;
  int _pauseCount = 0;
  Directory? _coversDir;

  /// Pausa temporariamente o processamento da fila de capas (ex.: durante leitura).
  void pause() {
    _pauseCount++;
  }

  /// Retoma o processamento da fila de capas quando todas as pausas encerram.
  void resume() {
    if (_pauseCount > 0) {
      _pauseCount--;
    }
    if (_pauseCount == 0) {
      _pumpQueue();
    }
  }

  Future<Directory> _getCoversDir() async {
    if (_coversDir != null) return _coversDir!;
    final supportDir = await getApplicationSupportDirectory();
    final dir = Directory(p.join(supportDir.path, 'covers'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _coversDir = dir;
    return dir;
  }

  /// Garante que exista uma capa renderizada em disco para [bookPath].
  /// Retorna o caminho do JPEG gerado ou `null` caso não seja possível renderizar.
  Future<String?> ensureCover(String bookPath, {String? existingCoverPath}) async {
    if (existingCoverPath != null && existingCoverPath.isNotEmpty) {
      if (await File(existingCoverPath).exists()) {
        return existingCoverPath;
      }
    }

    final coversDir = await _getCoversDir();
    final targetPath = p.join(coversDir.path, '${_fnv1aHash(bookPath)}.jpg');
    if (await File(targetPath).exists()) {
      return targetPath;
    }

    final running = _inFlight[bookPath];
    if (running != null) return running;

    final completer = Completer<String?>();
    final future = completer.future;
    _inFlight[bookPath] = future;

    _queue.add(
      _CoverJob(
        bookPath: bookPath,
        targetPath: targetPath,
        completer: completer,
      ),
    );
    _pumpQueue();

    try {
      return await future;
    } finally {
      _inFlight.remove(bookPath);
    }
  }

  void _pumpQueue() {
    while (_pauseCount == 0 &&
        _activeJobs < _maxConcurrentJobs &&
        _queue.isNotEmpty) {
      final job = _queue.removeFirst();
      _activeJobs++;
      _runJob(job).whenComplete(() {
        _activeJobs--;
        _pumpQueue();
      });
    }
  }

  Future<void> _runJob(_CoverJob job) async {
    try {
      if (SafStorageService.isContentUri(job.bookPath)) {
        if (SafStorageService.isEpubPath(job.bookPath)) {
          await _runSafEpubJob(job);
        } else {
          await _runSafPdfJob(job);
        }
        return;
      }

      if (!await File(job.bookPath).exists()) {
        job.completer.complete(null);
        return;
      }

      if (SafStorageService.isEpubPath(job.bookPath)) {
        await _runEpubJob(job);
      } else {
        await _runPdfJob(job);
      }
    } catch (_) {
      job.completer.complete(null);
    }
  }

  Future<void> _runSafEpubJob(_CoverJob job) async {
    String? tempPath;
    try {
      tempPath = await SafStorageService.copyToTempFile(
        job.bookPath,
        extension: '.epub',
      );
      if (tempPath == null || tempPath.isEmpty) {
        job.completer.complete(null);
        return;
      }
      final coverBytes = await EpubParser.extractCoverBytes(tempPath);
      if (coverBytes == null) {
        job.completer.complete(null);
        return;
      }
      final jpgBytes = await compute(_resizeImageToCoverJpg, coverBytes);
      if (jpgBytes == null) {
        job.completer.complete(null);
        return;
      }
      await File(job.targetPath).writeAsBytes(jpgBytes, flush: false);
      job.completer.complete(job.targetPath);
    } finally {
      if (tempPath != null && tempPath.isNotEmpty) {
        try {
          final tempFile = File(tempPath);
          if (await tempFile.exists()) {
            await tempFile.delete();
          }
        } catch (_) {
        }
      }
    }
  }

  Future<void> _runSafPdfJob(_CoverJob job) async {
    final ok = await SafStorageService.renderPdfCover(
      uri: job.bookPath,
      targetPath: job.targetPath,
      targetWidth: _targetCoverWidth.round(),
    );
    if (ok && await File(job.targetPath).exists()) {
      job.completer.complete(job.targetPath);
    } else {
      job.completer.complete(null);
    }
  }

  Future<void> _runEpubJob(_CoverJob job) async {
    final coverBytes = await EpubParser.extractCoverBytes(job.bookPath);
    if (coverBytes == null) {
      job.completer.complete(null);
      return;
    }
    final jpgBytes = await compute(_resizeImageToCoverJpg, coverBytes);
    if (jpgBytes == null) {
      job.completer.complete(null);
      return;
    }
    await File(job.targetPath).writeAsBytes(jpgBytes, flush: false);
    job.completer.complete(job.targetPath);
  }

  Future<void> _runPdfJob(_CoverJob job) async {
    PdfDocument? doc;
    try {
      doc = await PdfDocument.openFile(job.bookPath);
      if (doc.pages.isEmpty) {
        job.completer.complete(null);
        return;
      }

      final page = doc.pages.first;
      final aspect = page.width > 0 ? page.height / page.width : 1.414;
      final targetWidth = _targetCoverWidth;
      final targetHeight = (_targetCoverWidth * aspect).clamp(120.0, 520.0);

      final pageImage = await page.render(
        fullWidth: targetWidth,
        fullHeight: targetHeight,
        backgroundColor: 0xFFFFFFFF,
      );
      if (pageImage == null) {
        job.completer.complete(null);
        return;
      }

      final rawPixels = Uint8List.fromList(pageImage.pixels);
      final pixelWidth = pageImage.width;
      final pixelHeight = pageImage.height;
      pageImage.dispose();

      await doc.dispose();
      doc = null;

      final encodedBytes = await compute(
        _encodeCoverJpg,
        _EncodeCoverRequest(
          pixels: rawPixels,
          width: pixelWidth,
          height: pixelHeight,
        ),
      );

      await File(job.targetPath).writeAsBytes(encodedBytes, flush: false);
      job.completer.complete(job.targetPath);
    } finally {
      await doc?.dispose();
    }
  }

  Future<void> clearCache() async {
    final dir = await _getCoversDir();
    if (await dir.exists()) {
      await dir.delete(recursive: true);
      await dir.create(recursive: true);
    }
  }

  String _fnv1aHash(String input) {
    var hash = 0x811c9dc5;
    for (final unit in input.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }
}

class _CoverJob {
  _CoverJob({
    required this.bookPath,
    required this.targetPath,
    required this.completer,
  });

  final String bookPath;
  final String targetPath;
  final Completer<String?> completer;
}
