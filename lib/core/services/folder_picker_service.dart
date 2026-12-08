import 'dart:io';

import 'package:file_picker/file_picker.dart';

import 'saf_storage_service.dart';

/// Seleciona diretórios via seletor nativo. No Android utiliza SAF persistente
/// (`ACTION_OPEN_DOCUMENT_TREE`) retornando a URI `content://`; em outras
/// plataformas resolve para caminhos locais.
class FolderPickerService {
  const FolderPickerService._();

  static Future<String?> pickFolderPath() async {
    if (Platform.isAndroid) {
      return SafStorageService.pickFolder();
    }
    final uri = await FilePicker.pickDirectory(
      dialogTitle: 'Escolha uma pasta com seus livros',
    );
    if (uri == null) return null;
    return resolveDirectoryUri(uri);
  }

  /// Converte um [Uri] retornado por `FilePicker.pickDirectory` em caminho
  /// legível por `dart:io` no Android/Linux.
  static String? resolveDirectoryUri(Uri uri) {
    if (uri.scheme == 'file') {
      return uri.toFilePath();
    }

    if (uri.scheme == 'content' &&
        uri.authority == 'com.android.externalstorage.documents') {
      final segments = uri.pathSegments;
      final treeIndex = segments.indexOf('tree');
      if (treeIndex != -1 && treeIndex + 1 < segments.length) {
        final rawTreeId = Uri.decodeComponent(segments[treeIndex + 1]);
        final colonIndex = rawTreeId.indexOf(':');
        if (colonIndex != -1) {
          final volume = rawTreeId.substring(0, colonIndex);
          final relative = rawTreeId.substring(colonIndex + 1);
          final basePath = volume == 'primary'
              ? '/storage/emulated/0'
              : '/storage/$volume';
          final resolved =
              relative.isEmpty ? basePath : '$basePath/$relative';
          if (Directory(resolved).existsSync() || Platform.isAndroid) {
            return resolved;
          }
        }
      }
    }

    return null;
  }
}
