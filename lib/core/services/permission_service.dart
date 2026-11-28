import 'dart:io';

import 'package:permission_handler/permission_handler.dart';

/// Gerencia permissões de leitura de arquivos no armazenamento Android.
class PermissionService {
  const PermissionService._();

  static Future<bool> hasStoragePermission() async {
    if (!Platform.isAndroid) return true;

    if (await Permission.manageExternalStorage.isGranted) {
      return true;
    }
    if (await Permission.storage.isGranted) {
      return true;
    }
    return false;
  }

  static Future<bool> requestStoragePermission() async {
    if (!Platform.isAndroid) return true;

    if (await hasStoragePermission()) {
      return true;
    }

    final manageStatus = await Permission.manageExternalStorage.request();
    if (manageStatus.isGranted) {
      return true;
    }

    final storageStatus = await Permission.storage.request();
    return storageStatus.isGranted;
  }

  static Future<bool> openSettings() {
    return openAppSettings();
  }
}
