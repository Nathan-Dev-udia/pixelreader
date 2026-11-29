import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import 'tts_text_chunker.dart';

/// Estado atual do reprodutor de voz em segundo plano.
enum TtsStatus {
  idle,
  loading,
  playing,
  paused,
  error;

  static TtsStatus fromKey(String? key) {
    return switch (key) {
      'loading' => TtsStatus.loading,
      'playing' => TtsStatus.playing,
      'paused' => TtsStatus.paused,
      'error' => TtsStatus.error,
      _ => TtsStatus.idle,
    };
  }
}

/// Metadados de uma voz instalada no motor de fala do dispositivo.
class TtsVoiceInfo {
  const TtsVoiceInfo({
    required this.name,
    required this.locale,
    required this.displayLabel,
    this.isNetwork = false,
  });

  final String name;
  final String locale;
  final String displayLabel;
  final bool isNetwork;

  factory TtsVoiceInfo.fromMap(Map<Object?, Object?> map) {
    final name = (map['name'] as String? ?? '').trim();
    final locale = (map['locale'] as String? ?? '').trim();
    final label = (map['displayLabel'] as String? ?? '').trim();
    return TtsVoiceInfo(
      name: name,
      locale: locale,
      displayLabel: label.isEmpty ? name : label,
      isNetwork: map['isNetwork'] as bool? ?? false,
    );
  }
}

/// Snapshot imutável emitido pelo serviço nativo de leitura por voz.
class TtsPlaybackState {
  const TtsPlaybackState({
    this.status = TtsStatus.idle,
    this.bookPath,
    this.bookTitle = '',
    this.bookAuthor = '',
    this.unitLabel = 'Página',
    this.pageNumber = 0,
    this.chunkIndex = 0,
    this.totalChunks = 0,
    this.currentText = '',
    this.rate = 1.0,
    this.pitch = 1.0,
    this.voiceName,
    this.errorMessage,
  });

  final TtsStatus status;
  final String? bookPath;
  final String bookTitle;
  final String bookAuthor;
  final String unitLabel;
  final int pageNumber;
  final int chunkIndex;
  final int totalChunks;
  final String currentText;
  final double rate;
  final double pitch;
  final String? voiceName;
  final String? errorMessage;

  bool get isPlaying =>
      status == TtsStatus.playing || status == TtsStatus.loading;

  bool get isActive =>
      status == TtsStatus.loading ||
      status == TtsStatus.playing ||
      status == TtsStatus.paused;

  bool isActiveForBook(String path) => isActive && bookPath == path;

  factory TtsPlaybackState.fromMap(Map<Object?, Object?> map) {
    final rawRate = (map['rate'] as num?)?.toDouble() ?? 1.0;
    final rawPitch = (map['pitch'] as num?)?.toDouble() ?? 1.0;
    final rawVoice = (map['voiceName'] as String?)?.trim();

    return TtsPlaybackState(
      status: TtsStatus.fromKey(map['status'] as String?),
      bookPath: map['bookPath'] as String?,
      bookTitle: map['bookTitle'] as String? ?? '',
      bookAuthor: map['bookAuthor'] as String? ?? '',
      unitLabel: map['unitLabel'] as String? ?? 'Página',
      pageNumber: (map['pageNumber'] as num?)?.toInt() ?? 0,
      chunkIndex: (map['chunkIndex'] as num?)?.toInt() ?? 0,
      totalChunks: (map['totalChunks'] as num?)?.toInt() ?? 0,
      currentText: map['currentText'] as String? ?? '',
      rate: rawRate.clamp(0.5, 2.0),
      pitch: rawPitch.clamp(0.7, 1.4),
      voiceName: (rawVoice == null || rawVoice.isEmpty) ? null : rawVoice,
      errorMessage: map['errorMessage'] as String?,
    );
  }
}

/// Bridge Flutter para o serviço nativo em primeiro plano de leitura por voz.
class TtsService extends ChangeNotifier {
  TtsService._();

  static final TtsService instance = TtsService._();

  static const MethodChannel _methodChannel =
      MethodChannel('com.example.pixelreader/tts');
  static const EventChannel _eventsChannel =
      EventChannel('com.example.pixelreader/tts_events');

  TtsPlaybackState _state = const TtsPlaybackState();
  StreamSubscription<dynamic>? _eventsSubscription;
  bool _eventsInitialized = false;

  TtsPlaybackState get state => _state;

  void ensureListening() {
    if (_eventsInitialized) return;
    _eventsInitialized = true;
    try {
      _eventsSubscription = _eventsChannel.receiveBroadcastStream().listen(
        (dynamic event) {
          if (event is Map<Object?, Object?>) {
            _updateState(TtsPlaybackState.fromMap(event));
          }
        },
        onError: (Object _) {},
      );
    } catch (_) {
      // Ambientes sem canal nativo (ex.: testes) seguem com estado local.
    }
    unawaited(syncState());
  }

  Future<void> syncState() async {
    try {
      final result = await _methodChannel.invokeMethod<dynamic>('getState');
      if (result is Map<Object?, Object?>) {
        _updateState(TtsPlaybackState.fromMap(result));
      }
    } on MissingPluginException {
      // Ignorado fora do Android.
    } on PlatformException {
      // Ignorado.
    }
  }

  Future<bool> startQueue({
    required String bookPath,
    required String bookTitle,
    required String bookAuthor,
    required String unitLabel,
    required List<TtsChunk> chunks,
    required double rate,
    required double pitch,
    String? voiceName,
  }) async {
    if (chunks.isEmpty) return false;
    ensureListening();
    await _requestNotificationPermissionIfNeeded();

    _updateState(
      TtsPlaybackState(
        status: TtsStatus.loading,
        bookPath: bookPath,
        bookTitle: bookTitle,
        bookAuthor: bookAuthor,
        unitLabel: unitLabel,
        pageNumber: chunks.first.pageNumber,
        chunkIndex: 0,
        totalChunks: chunks.length,
        currentText: chunks.first.text,
        rate: rate.clamp(0.5, 2.0),
        pitch: pitch.clamp(0.7, 1.4),
        voiceName: voiceName,
      ),
    );

    try {
      await _methodChannel.invokeMethod<bool>('startQueue', <String, dynamic>{
        'bookPath': bookPath,
        'bookTitle': bookTitle,
        'bookAuthor': bookAuthor,
        'unitLabel': unitLabel,
        'chunks': chunks.map((chunk) => chunk.toMap()).toList(growable: false),
        'rate': rate.clamp(0.5, 2.0),
        'pitch': pitch.clamp(0.7, 1.4),
        'voiceName': voiceName,
      });
      return true;
    } on MissingPluginException {
      _updateState(
        const TtsPlaybackState(
          status: TtsStatus.error,
          errorMessage: 'Leitura em segundo plano disponível apenas no Android.',
        ),
      );
      return false;
    } on PlatformException catch (error) {
      _updateState(
        TtsPlaybackState(
          status: TtsStatus.error,
          bookPath: bookPath,
          errorMessage: error.message ?? 'Falha ao iniciar leitura por voz.',
        ),
      );
      return false;
    }
  }

  Future<void> appendChunks({
    required String bookPath,
    required List<TtsChunk> chunks,
  }) async {
    if (chunks.isEmpty) return;
    try {
      await _methodChannel.invokeMethod<bool>('appendChunks', <String, dynamic>{
        'bookPath': bookPath,
        'chunks': chunks.map((chunk) => chunk.toMap()).toList(growable: false),
      });
    } on MissingPluginException {
      // Ignorado fora do Android.
    } on PlatformException {
      // Ignorado.
    }
  }

  Future<void> pause() => _invokeSimple('pause');

  Future<void> resume() => _invokeSimple('resume');

  Future<void> togglePlayPause() {
    if (_state.isPlaying) {
      return pause();
    }
    return resume();
  }

  Future<void> stop() => _invokeSimple('stop');

  Future<void> next() => _invokeSimple('next');

  Future<void> previous() => _invokeSimple('previous');

  Future<void> setRate(double rate) async {
    final clamped = rate.clamp(0.5, 2.0);
    try {
      await _methodChannel.invokeMethod<bool>('setRate', <String, dynamic>{
        'rate': clamped,
      });
    } on MissingPluginException {
      // Ignorado.
    } on PlatformException {
      // Ignorado.
    }
  }

  Future<void> setPitch(double pitch) async {
    final clamped = pitch.clamp(0.7, 1.4);
    try {
      await _methodChannel.invokeMethod<bool>('setPitch', <String, dynamic>{
        'pitch': clamped,
      });
    } on MissingPluginException {
      // Ignorado.
    } on PlatformException {
      // Ignorado.
    }
  }

  Future<void> setVoice(String? voiceName) async {
    try {
      await _methodChannel.invokeMethod<bool>('setVoice', <String, dynamic>{
        'voiceName': voiceName,
      });
    } on MissingPluginException {
      // Ignorado.
    } on PlatformException {
      // Ignorado.
    }
  }

  Future<List<TtsVoiceInfo>> getVoices() async {
    try {
      final result = await _methodChannel.invokeMethod<List<dynamic>>('getVoices');
      if (result == null) return const <TtsVoiceInfo>[];
      return result
          .whereType<Map<Object?, Object?>>()
          .map(TtsVoiceInfo.fromMap)
          .where((voice) => voice.name.isNotEmpty)
          .toList(growable: false);
    } on MissingPluginException {
      return const <TtsVoiceInfo>[];
    } on PlatformException {
      return const <TtsVoiceInfo>[];
    }
  }

  Future<void> _invokeSimple(String method) async {
    try {
      await _methodChannel.invokeMethod<bool>(method);
    } on MissingPluginException {
      // Ignorado fora do Android.
    } on PlatformException {
      // Ignorado.
    }
  }

  Future<void> _requestNotificationPermissionIfNeeded() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final status = await Permission.notification.status;
      if (!status.isGranted) {
        await Permission.notification.request();
      }
    } catch (_) {
      // Continua reproduzindo mesmo se a permissão for negada ou indisponível.
    }
  }

  void _updateState(TtsPlaybackState next) {
    _state = next;
    notifyListeners();
  }

  @override
  void dispose() {
    _eventsSubscription?.cancel();
    super.dispose();
  }
}
