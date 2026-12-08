import 'dart:async';

import 'package:flutter/services.dart';

/// Direção de virada de página acionada pelos botões físicos de volume.
enum VolumeKeyDirection { next, previous }

/// Ponte Flutter para interceptar botões físicos de volume no Android
/// apenas quando a barra de controles do leitor estiver oculta.
class VolumeKeyService {
  VolumeKeyService._();

  static final VolumeKeyService instance = VolumeKeyService._();

  static const MethodChannel _methodChannel =
      MethodChannel('com.ondapixel.pixelreader/volume_keys');
  static const EventChannel _eventsChannel =
      EventChannel('com.ondapixel.pixelreader/volume_keys_events');

  Stream<VolumeKeyDirection>? _eventsStream;

  Stream<VolumeKeyDirection> get events {
    return _eventsStream ??= _eventsChannel
        .receiveBroadcastStream()
        .map<VolumeKeyDirection?>((dynamic event) {
          return switch (event) {
            'volume_down' => VolumeKeyDirection.next,
            'volume_up' => VolumeKeyDirection.previous,
            _ => null,
          };
        })
        .where((direction) => direction != null)
        .cast<VolumeKeyDirection>()
        .handleError((Object _) {})
        .asBroadcastStream();
  }

  Future<void> setEnabled(bool enabled) async {
    try {
      await _methodChannel.invokeMethod<bool>(
        'setInterceptVolumeKeys',
        <String, dynamic>{'enabled': enabled},
      );
    } on MissingPluginException {
      // Ignorado em testes ou plataformas sem canal nativo.
    } on PlatformException {
      // Ignorado.
    }
  }
}
