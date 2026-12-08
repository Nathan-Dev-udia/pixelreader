import 'package:permission_handler/permission_handler.dart';

/// Gerencia permissões de acesso a arquivos.
/// Com SAF (Storage Access Framework), o acesso é concedido por pasta via
/// seletor nativo sem exigir permissões globais de armazenamento.
class PermissionService {
  const PermissionService._();

  static Future<bool> hasStoragePermission() async => true;

  static Future<bool> requestStoragePermission() async => true;

  static Future<bool> openSettings() {
    return openAppSettings();
  }
}
