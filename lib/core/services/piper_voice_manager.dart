import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa_onnx;

import 'edge_tts_client.dart';

/// Definição de um modelo neural offline Piper compatível com `sherpa_onnx`.
class PiperVoiceModel {
  const PiperVoiceModel({
    required this.id,
    required this.name,
    required this.locale,
    required this.languageGroup,
    required this.description,
    required this.sizeLabel,
    required this.downloadUrl,
    this.isCustom = false,
  });

  final String id;
  final String name;
  final String locale;
  final TtsLanguageGroup languageGroup;
  final String description;
  final String sizeLabel;
  final String downloadUrl;
  final bool isCustom;

  Map<String, dynamic> toCustomMetadataJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'locale': locale,
    'description': description,
  };

  factory PiperVoiceModel.fromCustomMetadataJson(Map<String, dynamic> json) {
    final locale = (json['locale'] as String? ?? 'pt-BR').trim();
    return PiperVoiceModel(
      id: (json['id'] as String? ?? '').trim(),
      name: (json['name'] as String? ?? 'Voz importada').trim(),
      locale: locale,
      languageGroup: TtsLanguageGroup.fromLocale(locale),
      description: (json['description'] as String? ?? 'Modelo personalizado offline').trim(),
      sizeLabel: 'Local',
      downloadUrl: '',
      isCustom: true,
    );
  }
}

/// Catálogo curado de modelos neurais offline (gratuitos) hospedados no
/// repositório oficial `k2-fsa/sherpa-onnx` (`tts-models`).
const List<PiperVoiceModel> kPiperVoiceCatalog = <PiperVoiceModel>[
  PiperVoiceModel(
    id: 'vits-piper-pt_BR-faber-medium',
    name: 'Faber (Piper)',
    locale: 'pt-BR',
    languageGroup: TtsLanguageGroup.ptBr,
    description: 'Masculina • Qualidade equilibrada e natural',
    sizeLabel: '~60 MB',
    downloadUrl:
        'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-pt_BR-faber-medium.tar.bz2',
  ),
  PiperVoiceModel(
    id: 'vits-piper-pt_BR-cadu-medium',
    name: 'Cadu (Piper)',
    locale: 'pt-BR',
    languageGroup: TtsLanguageGroup.ptBr,
    description: 'Masculina • Articulação clara',
    sizeLabel: '~60 MB',
    downloadUrl:
        'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-pt_BR-cadu-medium.tar.bz2',
  ),
  PiperVoiceModel(
    id: 'vits-piper-pt_BR-jeff-medium',
    name: 'Jeff (Piper)',
    locale: 'pt-BR',
    languageGroup: TtsLanguageGroup.ptBr,
    description: 'Masculina • Tom grave',
    sizeLabel: '~60 MB',
    downloadUrl:
        'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-pt_BR-jeff-medium.tar.bz2',
  ),
  PiperVoiceModel(
    id: 'vits-piper-pt_BR-edresson-low',
    name: 'Edresson (Piper)',
    locale: 'pt-BR',
    languageGroup: TtsLanguageGroup.ptBr,
    description: 'Masculina • Mais leve e rápida',
    sizeLabel: '~28 MB',
    downloadUrl:
        'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-pt_BR-edresson-low.tar.bz2',
  ),
  PiperVoiceModel(
    id: 'vits-piper-pt_BR-dii-high',
    name: 'Dii (Piper HD)',
    locale: 'pt-BR',
    languageGroup: TtsLanguageGroup.ptBr,
    description: 'Feminina • Alta definição',
    sizeLabel: '~110 MB',
    downloadUrl:
        'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-pt_BR-dii-high.tar.bz2',
  ),
  PiperVoiceModel(
    id: 'vits-piper-pt_BR-miro-high',
    name: 'Miro (Piper HD)',
    locale: 'pt-BR',
    languageGroup: TtsLanguageGroup.ptBr,
    description: 'Masculina • Alta definição',
    sizeLabel: '~110 MB',
    downloadUrl:
        'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-pt_BR-miro-high.tar.bz2',
  ),
  PiperVoiceModel(
    id: 'vits-piper-pt_PT-tugao-medium',
    name: 'Tugão (Piper)',
    locale: 'pt-PT',
    languageGroup: TtsLanguageGroup.ptPt,
    description: 'Masculina • Português de Portugal',
    sizeLabel: '~60 MB',
    downloadUrl:
        'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-pt_PT-tugao-medium.tar.bz2',
  ),
  PiperVoiceModel(
    id: 'vits-piper-en_US-lessac-medium',
    name: 'Lessac (Piper)',
    locale: 'en-US',
    languageGroup: TtsLanguageGroup.en,
    description: 'Feminina • Inglês americano natural',
    sizeLabel: '~60 MB',
    downloadUrl:
        'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-en_US-lessac-medium.tar.bz2',
  ),
  PiperVoiceModel(
    id: 'vits-piper-es_ES-davefx-medium',
    name: 'Davefx (Piper)',
    locale: 'es-ES',
    languageGroup: TtsLanguageGroup.es,
    description: 'Masculina • Espanhol natural',
    sizeLabel: '~60 MB',
    downloadUrl:
        'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-es_ES-davefx-medium.tar.bz2',
  ),
];

class _ResolvedModelPaths {
  const _ResolvedModelPaths({
    required this.modelPath,
    required this.tokensPath,
    required this.dataDir,
  });

  final String modelPath;
  final String tokensPath;
  final String dataDir;
}

/// Gerencia download, armazenamento local, importação e síntese offline usando
/// `sherpa_onnx` + modelos Piper (VITS).
class PiperVoiceManager {
  PiperVoiceManager._();

  static final PiperVoiceManager instance = PiperVoiceManager._();

  static const String _voicesFolderName = 'piper_voices';
  static const String _customManifestName = 'pixelreader_custom_voice.json';

  SendPort? _workerSendPort;
  Future<void>? _workerStartFuture;
  Future<void> _synthChain = Future<void>.value();

  Future<Directory> _resolveVoicesRoot() async {
    final supportDir = await getApplicationSupportDirectory();
    final dir = Directory(p.join(supportDir.path, _voicesFolderName));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<bool> isInstalled(String modelId) async {
    final paths = await _resolveModelPaths(modelId);
    return paths != null;
  }

  Future<Set<String>> listInstalledModelIds() async {
    final root = await _resolveVoicesRoot();
    final installed = <String>{};
    await for (final entity in root.list()) {
      if (entity is! Directory) continue;
      final id = p.basename(entity.path);
      if (_findPathsSync(entity) != null) {
        installed.add(id);
      }
    }
    return installed;
  }

  Future<List<PiperVoiceModel>> listCustomModels() async {
    final root = await _resolveVoicesRoot();
    final customModels = <PiperVoiceModel>[];
    await for (final entity in root.list()) {
      if (entity is! Directory) continue;
      final manifest = File(p.join(entity.path, _customManifestName));
      if (!await manifest.exists()) continue;
      if (_findPathsSync(entity) == null) continue;
      try {
        final decoded =
            jsonDecode(await manifest.readAsString()) as Map<String, dynamic>;
        final parsed = PiperVoiceModel.fromCustomMetadataJson(decoded);
        if (parsed.id.isNotEmpty) {
          customModels.add(parsed);
        }
      } catch (_) {
        // Ignora manifest corrompido.
      }
    }
    customModels.sort(
      (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
    );
    return customModels;
  }

  Future<_ResolvedModelPaths?> _resolveModelPaths(String modelId) async {
    if (modelId.trim().isEmpty) return null;
    final root = await _resolveVoicesRoot();
    final modelDir = Directory(p.join(root.path, modelId));
    if (!await modelDir.exists()) return null;
    return _findPathsSync(modelDir);
  }

  _ResolvedModelPaths? _findPathsSync(Directory dir) {
    String? onnxPath;
    String? tokensPath;
    String? dataDirPath;

    for (final entity in dir.listSync(recursive: true)) {
      final base = p.basename(entity.path);
      if (base.startsWith('._')) continue;
      if (entity is File) {
        if (base.endsWith('.onnx') && onnxPath == null) {
          onnxPath = entity.path;
        } else if (base == 'tokens.txt' && tokensPath == null) {
          tokensPath = entity.path;
        }
      } else if (entity is Directory &&
          base == 'espeak-ng-data' &&
          dataDirPath == null) {
        dataDirPath = entity.path;
      }
    }

    if (onnxPath == null || tokensPath == null || dataDirPath == null) {
      return null;
    }
    return _ResolvedModelPaths(
      modelPath: onnxPath,
      tokensPath: tokensPath,
      dataDir: dataDirPath,
    );
  }

  /// Baixa e extrai um modelo `.tar.bz2` do catálogo para uso offline.
  Future<void> downloadModel(
    PiperVoiceModel model, {
    void Function(double progress)? onProgress,
  }) async {
    final root = await _resolveVoicesRoot();
    final targetDir = Directory(p.join(root.path, model.id));
    final tempArchive = File(p.join(root.path, '${model.id}.tar.bz2.part'));
    if (await tempArchive.exists()) {
      await tempArchive.delete();
    }

    final client = http.Client();
    try {
      final request = http.Request('GET', Uri.parse(model.downloadUrl));
      final streamed = await client.send(request).timeout(
        const Duration(seconds: 25),
      );
      if (streamed.statusCode != 200) {
        throw Exception(
          'Falha ao baixar voz offline (${streamed.statusCode}).',
        );
      }
      final total = streamed.contentLength ?? 0;
      var received = 0;
      final sink = tempArchive.openWrite();
      try {
        await for (final chunk in streamed.stream) {
          sink.add(chunk);
          received += chunk.length;
          if (total > 0 && onProgress != null) {
            onProgress((received / total * 0.85).clamp(0.0, 0.85));
          }
        }
        await sink.flush();
      } finally {
        await sink.close();
      }

      onProgress?.call(0.90);
      await _extractTarBz2ToDirectory(
        archivePath: tempArchive.path,
        targetDirPath: targetDir.path,
      );
      onProgress?.call(1.0);
    } catch (error) {
      if (await targetDir.exists()) {
        try {
          await targetDir.delete(recursive: true);
        } catch (_) {
        }
      }
      rethrow;
    } finally {
      client.close();
      if (await tempArchive.exists()) {
        try {
          await tempArchive.delete();
        } catch (_) {
        }
      }
    }
  }

  /// Importa um pacote `.tar.bz2` de modelo Piper escolhido pelo usuário.
  Future<PiperVoiceModel?> importCustomModel() async {
    final files = await FilePicker.pickFiles(type: FileType.any);
    if (files.isEmpty) return null;

    final picked = files.first;
    final pickedPath = picked.path;
    final lowerName = picked.name.toLowerCase();
    if (!lowerName.endsWith('.tar.bz2') && !lowerName.endsWith('.tbz2')) {
      throw Exception(
        'Selecione um pacote de voz Piper no formato .tar.bz2 (compatível com sherpa-onnx).',
      );
    }

    final root = await _resolveVoicesRoot();
    final rawBase = picked.name.replaceAll(
      RegExp(r'\.(tar\.bz2|tbz2)$', caseSensitive: false),
      '',
    );
    final sanitizedSlug = rawBase
        .replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_')
        .replaceAll(RegExp(r'_+'), '_');
    final modelId =
        'custom_${sanitizedSlug.isEmpty ? DateTime.now().millisecondsSinceEpoch : sanitizedSlug}';
    final targetDir = Directory(p.join(root.path, modelId));

    String sourceArchivePath;
    File? tempCopy;
    if (pickedPath != null && await File(pickedPath).exists()) {
      sourceArchivePath = pickedPath;
    } else {
      final bytes = await picked.readAsBytes();
      tempCopy = File(p.join(root.path, '$modelId.tar.bz2.tmp'));
      await tempCopy.writeAsBytes(bytes, flush: true);
      sourceArchivePath = tempCopy.path;
    }

    try {
      await _extractTarBz2ToDirectory(
        archivePath: sourceArchivePath,
        targetDirPath: targetDir.path,
      );
      final paths = _findPathsSync(targetDir);
      if (paths == null) {
        await targetDir.delete(recursive: true);
        throw Exception(
          'Pacote inválido: precisa conter arquivos .onnx, tokens.txt e a pasta espeak-ng-data.',
        );
      }

      final friendlyName = rawBase
          .replaceFirst(RegExp(r'^vits-piper-'), '')
          .replaceAll('_', ' ')
          .replaceAll('-', ' • ');
      final customModel = PiperVoiceModel(
        id: modelId,
        name: friendlyName.isEmpty ? 'Voz importada' : friendlyName,
        locale: rawBase.contains('pt_PT')
            ? 'pt-PT'
            : rawBase.contains('en_')
                ? 'en-US'
                : rawBase.contains('es_')
                    ? 'es-ES'
                    : 'pt-BR',
        languageGroup: TtsLanguageGroup.fromLocale(
          rawBase.contains('pt_PT')
              ? 'pt-PT'
              : rawBase.contains('en_')
                  ? 'en-US'
                  : rawBase.contains('es_')
                      ? 'es-ES'
                      : 'pt-BR',
        ),
        description: 'Modelo offline importado pelo usuário',
        sizeLabel: 'Local',
        downloadUrl: '',
        isCustom: true,
      );

      final manifestFile = File(p.join(targetDir.path, _customManifestName));
      await manifestFile.writeAsString(
        jsonEncode(customModel.toCustomMetadataJson()),
        flush: true,
      );
      return customModel;
    } finally {
      if (tempCopy != null && await tempCopy.exists()) {
        try {
          await tempCopy.delete();
        } catch (_) {
        }
      }
    }
  }

  Future<void> deleteModel(String modelId) async {
    final root = await _resolveVoicesRoot();
    final dir = Directory(p.join(root.path, modelId));
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  }

  static Future<void> _extractTarBz2ToDirectory({
    required String archivePath,
    required String targetDirPath,
  }) async {
    await Isolate.run(() {
      final stagingPath = '${targetDirPath}_staging';
      final stagingDir = Directory(stagingPath);
      if (stagingDir.existsSync()) {
        stagingDir.deleteSync(recursive: true);
      }
      stagingDir.createSync(recursive: true);

      try {
        final compressedBytes = File(archivePath).readAsBytesSync();
        final tarBytes = BZip2Decoder().decodeBytes(compressedBytes);
        final archive = TarDecoder().decodeBytes(tarBytes);

        for (final entry in archive) {
          final cleanName = entry.name.replaceAll('\\', '/');
          if (cleanName.contains('..') || cleanName.startsWith('/')) continue;
          final outPath = p.join(stagingPath, cleanName);
          if (entry.isFile) {
            final outFile = File(outPath);
            outFile.parent.createSync(recursive: true);
            outFile.writeAsBytesSync(entry.content as List<int>);
          } else {
            Directory(outPath).createSync(recursive: true);
          }
        }

        final targetDir = Directory(targetDirPath);
        if (targetDir.existsSync()) {
          targetDir.deleteSync(recursive: true);
        }
        stagingDir.renameSync(targetDirPath);
      } catch (_) {
        if (stagingDir.existsSync()) {
          stagingDir.deleteSync(recursive: true);
        }
        rethrow;
      }
    });
  }

  /// Sintetiza [text] em um arquivo WAV usando o modelo Piper instalado.
  Future<String> synthesizeToWav({
    required String modelId,
    required String text,
    required double rate,
    required String outputPath,
  }) {
    final completer = Completer<String>();
    _synthChain = _synthChain.then((_) async {
      try {
        final paths = await _resolveModelPaths(modelId);
        if (paths == null) {
          throw Exception(
            'Voz offline não encontrada neste aparelho. Baixe o modelo antes de usar.',
          );
        }
        await _ensureWorkerStarted();
        final replyPort = ReceivePort();
        _workerSendPort!.send(<String, Object?>{
          'type': 'synthesize',
          'modelPath': paths.modelPath,
          'tokensPath': paths.tokensPath,
          'dataDir': paths.dataDir,
          'text': text,
          'rate': rate.clamp(0.5, 2.0),
          'outputPath': outputPath,
          'replyTo': replyPort.sendPort,
        });
        final response = await replyPort.first as Map<Object?, Object?>;
        replyPort.close();
        final error = response['error'] as String?;
        if (error != null && error.isNotEmpty) {
          throw Exception(error);
        }
        completer.complete(response['path'] as String);
      } catch (error, stack) {
        completer.completeError(error, stack);
      }
    });
    return completer.future;
  }

  Future<void> _ensureWorkerStarted() async {
    if (_workerSendPort != null) return;
    if (_workerStartFuture != null) {
      return _workerStartFuture!;
    }
    final completer = Completer<void>();
    _workerStartFuture = completer.future;
    final handshakePort = ReceivePort();
    try {
      await Isolate.spawn(
        _piperWorkerEntrypoint,
        handshakePort.sendPort,
        debugName: 'PiperTtsWorker',
      );
      _workerSendPort = await handshakePort.first as SendPort;
      handshakePort.close();
      completer.complete();
    } catch (error, stack) {
      handshakePort.close();
      _workerStartFuture = null;
      completer.completeError(error, stack);
      rethrow;
    }
  }
}

void _piperWorkerEntrypoint(SendPort mainPort) {
  sherpa_onnx.initBindings();
  final commandPort = ReceivePort();
  mainPort.send(commandPort.sendPort);

  sherpa_onnx.OfflineTts? cachedTts;
  String? loadedModelPath;

  commandPort.listen((dynamic raw) {
    if (raw is! Map<Object?, Object?>) return;
    final replyTo = raw['replyTo'] as SendPort?;
    if (replyTo == null) return;

    if (raw['type'] == 'dispose') {
      cachedTts?.free();
      cachedTts = null;
      loadedModelPath = null;
      commandPort.close();
      return;
    }

    try {
      final modelPath = raw['modelPath'] as String;
      final tokensPath = raw['tokensPath'] as String;
      final dataDir = raw['dataDir'] as String;
      final text = raw['text'] as String;
      final rate = (raw['rate'] as num).toDouble();
      final outputPath = raw['outputPath'] as String;

      if (cachedTts == null || loadedModelPath != modelPath) {
        cachedTts?.free();
        cachedTts = null;
        loadedModelPath = null;

        final config = sherpa_onnx.OfflineTtsConfig(
          model: sherpa_onnx.OfflineTtsModelConfig(
            vits: sherpa_onnx.OfflineTtsVitsModelConfig(
              model: modelPath,
              tokens: tokensPath,
              dataDir: dataDir,
            ),
            provider: 'cpu',
            numThreads: 2,
          ),
        );
        cachedTts = sherpa_onnx.OfflineTts(config);
        loadedModelPath = modelPath;
      }

      final audio = cachedTts!.generate(
        text: text,
        sid: 0,
        speed: rate,
      );
      if (audio.samples.isEmpty || audio.sampleRate <= 0) {
        throw Exception('Falha ao gerar áudio offline para este trecho.');
      }

      final outFile = File(outputPath);
      outFile.parent.createSync(recursive: true);
      final ok = sherpa_onnx.writeWave(
        filename: outputPath,
        samples: audio.samples,
        sampleRate: audio.sampleRate,
      );
      if (!ok) {
        throw Exception('Não foi possível gravar o áudio WAV gerado.');
      }
      replyTo.send(<String, Object?>{'path': outputPath});
    } catch (error) {
      replyTo.send(<String, Object?>{'error': '$error'});
    }
  });
}
