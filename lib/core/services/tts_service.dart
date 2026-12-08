import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

import 'edge_tts_client.dart';
import 'piper_voice_manager.dart';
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
    this.engine = 'system',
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
  final String engine;
  final String? errorMessage;

  bool get isPlaying =>
      status == TtsStatus.playing || status == TtsStatus.loading;

  bool get isActive =>
      status == TtsStatus.loading ||
      status == TtsStatus.playing ||
      status == TtsStatus.paused ||
      status == TtsStatus.error;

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
      engine: _normalizeEngine(map['engine'] as String?),
      errorMessage: map['errorMessage'] as String?,
    );
  }

  static String _normalizeEngine(String? raw) {
    return switch (raw?.trim()) {
      'edge' => 'edge',
      'piper' => 'piper',
      _ => 'system',
    };
  }
}

const Map<String, String> _knownFriendlyVoiceLabels = <String, String>{
  'pt-br-x-afs-local': 'Google Brasil • Feminina 1 (Padrão)',
  'pt-br-x-afs-network': 'Google Brasil • Feminina 1 (Online)',
  'pt-br-x-ptd-local': 'Google Brasil • Masculina',
  'pt-br-x-ptd-network': 'Google Brasil • Masculina (Online)',
  'pt-br-x-pte-local': 'Google Brasil • Feminina 2',
  'pt-br-x-pte-network': 'Google Brasil • Feminina 2 (Online)',
  'pt-br-x-ptc-local': 'Google Brasil • Voz 4',
  'pt-br-x-ptb-local': 'Google Brasil • Voz 5',
};

/// Remove aliases duplicados `*-language` quando houver vozes reais no mesmo idioma.
List<TtsVoiceInfo> filterDeduplicatedSystemVoices(List<TtsVoiceInfo> voices) {
  final localesWithConcrete = <String>{};
  for (final voice in voices) {
    if (!voice.name.toLowerCase().endsWith('-language')) {
      localesWithConcrete.add(voice.locale.toLowerCase());
    }
  }
  return voices
      .where(
        (voice) =>
            !(voice.name.toLowerCase().endsWith('-language') &&
                localesWithConcrete.contains(voice.locale.toLowerCase())),
      )
      .toList(growable: false);
}

/// Formata códigos internos do Android TTS (ex.: `pt-br-x-ptd-local`) para
/// nomes amigáveis em português.
String formatFriendlySystemVoiceName(TtsVoiceInfo voice) {
  final lower = voice.name.trim().toLowerCase();
  final known = _knownFriendlyVoiceLabels[lower];
  if (known != null) return known;

  final xMatch = RegExp(
    r'^[a-z]{2,3}-[a-z]{2}-x-([a-z0-9]+)-(local|network)$',
    caseSensitive: false,
  ).firstMatch(lower);
  if (xMatch != null) {
    final code = xMatch.group(1)!.toUpperCase();
    final isNet = xMatch.group(2)!.toLowerCase() == 'network' || voice.isNetwork;
    return 'Voz do Sistema ($code)${isNet ? ' • Online' : ''}';
  }

  return voice.displayLabel;
}

/// Bridge Flutter para o serviço nativo em primeiro plano de leitura por voz.
class TtsService extends ChangeNotifier {
  TtsService._();

  static final TtsService instance = TtsService._();

  static const MethodChannel _methodChannel =
      MethodChannel('com.ondapixel.pixelreader/tts');
  static const EventChannel _eventsChannel =
      EventChannel('com.ondapixel.pixelreader/tts_events');

  TtsPlaybackState _state = const TtsPlaybackState();
  StreamSubscription<dynamic>? _eventsSubscription;
  bool _eventsInitialized = false;
  final Set<String> _inFlightSynthKeys = <String>{};

  TtsPlaybackState get state => _state;

  void ensureListening() {
    if (_eventsInitialized) return;
    _eventsInitialized = true;
    try {
      _eventsSubscription = _eventsChannel.receiveBroadcastStream().listen(
        (dynamic event) {
          if (event is Map<Object?, Object?>) {
            _updateState(TtsPlaybackState.fromMap(event));
            final synthReq = event['synthesizeRequest'];
            if (synthReq is Map<Object?, Object?>) {
              unawaited(_processSynthRequest(synthReq));
            }
            final prefetchReq = event['prefetchRequest'];
            if (prefetchReq is Map<Object?, Object?>) {
              unawaited(_processSynthRequest(prefetchReq));
            }
          }
        },
        onError: (Object _) {},
      );
    } catch (_) {
      // Ambientes sem canal nativo (ex.: testes) seguem com estado local.
    }
    unawaited(syncState());
  }

  Future<void> _processSynthRequest(Map<Object?, Object?> rawReq) async {
    final requestId = (rawReq['requestId'] as num?)?.toInt() ?? 0;
    final generation = (rawReq['generation'] as num?)?.toInt() ?? 0;
    final chunkIndex = (rawReq['chunkIndex'] as num?)?.toInt() ?? -1;
    final text = (rawReq['text'] as String? ?? '').trim();
    final engine = (rawReq['engine'] as String? ?? 'system').trim();
    final voiceName = (rawReq['voiceName'] as String?)?.trim();
    final rate = ((rawReq['rate'] as num?)?.toDouble() ?? 1.0).clamp(0.5, 2.0);
    final pitch =
        ((rawReq['pitch'] as num?)?.toDouble() ?? 1.0).clamp(0.7, 1.4);

    if (chunkIndex < 0 || text.isEmpty || engine == 'system') return;

    final dedupeKey = '${generation}_$chunkIndex';
    if (_inFlightSynthKeys.contains(dedupeKey)) return;
    _inFlightSynthKeys.add(dedupeKey);

    try {
      final tempDir = await getTemporaryDirectory();
      final ext = engine == 'edge' ? 'mp3' : 'wav';
      final outputPath = p.join(
        tempDir.path,
        'tts_audio',
        'g${generation}_c$chunkIndex.$ext',
      );

      final resolvedVoice = (voiceName == null || voiceName.isEmpty)
          ? (engine == 'edge'
              ? kEdgeTtsVoices.first.id
              : kPiperVoiceCatalog.first.id)
          : voiceName;

      String generatedPath;
      if (engine == 'edge') {
        generatedPath = await EdgeTtsClient.synthesizeToMp3(
          text: text,
          voiceId: resolvedVoice,
          rate: rate,
          pitch: pitch,
          outputPath: outputPath,
        );
      } else {
        generatedPath = await PiperVoiceManager.instance.synthesizeToWav(
          modelId: resolvedVoice,
          text: text,
          rate: rate,
          outputPath: outputPath,
        );
      }

      await _deliverPreparedAudio(
        requestId: requestId,
        generation: generation,
        chunkIndex: chunkIndex,
        filePath: generatedPath,
      );
    } catch (error) {
      final cleanError = '$error'.replaceFirst('Exception: ', '');
      await _deliverPreparedAudio(
        requestId: requestId,
        generation: generation,
        chunkIndex: chunkIndex,
        errorMessage: cleanError,
      );
    } finally {
      _inFlightSynthKeys.remove(dedupeKey);
    }
  }

  Future<void> _deliverPreparedAudio({
    required int requestId,
    required int generation,
    required int chunkIndex,
    String? filePath,
    String? errorMessage,
  }) async {
    try {
      await _methodChannel.invokeMethod<bool>(
        'deliverPreparedAudio',
        <String, dynamic>{
          'requestId': requestId,
          'generation': generation,
          'chunkIndex': chunkIndex,
          'filePath': filePath,
          'errorMessage': errorMessage,
        },
      );
    } on MissingPluginException {
      // Ignorado fora do Android.
    } on PlatformException {
      // Ignorado.
    }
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
    String engine = 'system',
  }) async {
    if (chunks.isEmpty) return false;
    ensureListening();
    await _requestNotificationPermissionIfNeeded();
    _inFlightSynthKeys.clear();

    final normalizedEngine = TtsPlaybackState._normalizeEngine(engine);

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
        engine: normalizedEngine,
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
        'engine': normalizedEngine,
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

  Future<void> setEngineAndVoice({
    required String engine,
    required String? voiceName,
  }) async {
    _inFlightSynthKeys.clear();
    try {
      await _methodChannel.invokeMethod<bool>(
        'setEngineAndVoice',
        <String, dynamic>{
          'engine': TtsPlaybackState._normalizeEngine(engine),
          'voiceName': voiceName,
        },
      );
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
      final parsed = result
          .whereType<Map<Object?, Object?>>()
          .map(TtsVoiceInfo.fromMap)
          .where((voice) => voice.name.isNotEmpty)
          .toList(growable: false);
      return filterDeduplicatedSystemVoices(parsed);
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
