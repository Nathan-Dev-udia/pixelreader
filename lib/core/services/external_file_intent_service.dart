import 'dart:async';

import 'package:flutter/services.dart';

/// Dados de um arquivo PDF/EPUB recebido externamente via "Abrir com".
class ExternalOpenFileRequest {
  const ExternalOpenFileRequest({
    required this.path,
    required this.title,
    required this.fileSize,
    required this.modifiedAt,
  });

  final String path;
  final String title;
  final int fileSize;
  final int modifiedAt;

  bool get isEpub => path.toLowerCase().endsWith('.epub');
  bool get isPdf => path.toLowerCase().endsWith('.pdf');

  static ExternalOpenFileRequest? fromMap(dynamic raw) {
    if (raw is! Map) return null;
    final path = (raw['path'] as String?)?.trim() ?? '';
    if (path.isEmpty) return null;
    final title = (raw['title'] as String?)?.trim();
    return ExternalOpenFileRequest(
      path: path,
      title: (title == null || title.isEmpty) ? 'Documento' : title,
      fileSize: (raw['fileSize'] as num?)?.toInt() ?? 0,
      modifiedAt:
          (raw['modifiedAt'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
    );
  }
}

/// Recebe arquivos PDF/EPUB abertos de fora do app (WhatsApp, Downloads, etc.).
class ExternalFileIntentService {
  ExternalFileIntentService._();

  static final ExternalFileIntentService instance =
      ExternalFileIntentService._();

  static const MethodChannel _methodChannel = MethodChannel(
    'com.ondapixel.pixelreader/open_file',
  );
  static const EventChannel _eventChannel = EventChannel(
    'com.ondapixel.pixelreader/open_file_events',
  );

  Stream<ExternalOpenFileRequest>? _onFileOpened;

  Stream<ExternalOpenFileRequest> get onFileOpened {
    return _onFileOpened ??= _eventChannel
        .receiveBroadcastStream()
        .map(ExternalOpenFileRequest.fromMap)
        .where((req) => req != null)
        .cast<ExternalOpenFileRequest>()
        .handleError((_) {});
  }

  Future<ExternalOpenFileRequest?> consumePendingFile() async {
    try {
      final raw = await _methodChannel.invokeMethod<dynamic>(
        'consumePendingFile',
      );
      return ExternalOpenFileRequest.fromMap(raw);
    } on MissingPluginException {
      return null;
    } catch (_) {
      return null;
    }
  }
}
