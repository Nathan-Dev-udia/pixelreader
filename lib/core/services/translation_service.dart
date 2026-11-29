import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

/// Idiomas de destino disponíveis para tradução rápida durante a leitura.
enum TranslationLanguage {
  pt('pt', 'Português'),
  en('en', 'Inglês'),
  es('es', 'Espanhol'),
  fr('fr', 'Francês'),
  de('de', 'Alemão'),
  it('it', 'Italiano');

  const TranslationLanguage(this.code, this.label);

  final String code;
  final String label;
}

/// Resultado de tradução retornado por [TranslationService].
class TranslationResult {
  const TranslationResult({
    required this.originalText,
    required this.translatedText,
    required this.targetLang,
    required this.provider,
    this.detectedSourceLang,
  });

  final String originalText;
  final String translatedText;
  final String targetLang;
  final String provider;
  final String? detectedSourceLang;
}

/// Faz parse puro do JSON retornado pelo endpoint público `translate_a/single` (`client=gtx`).
TranslationResult? parseGoogleTranslateResponse(
  String body, {
  required String originalText,
  required String targetLang,
}) {
  final decoded = jsonDecode(body);
  if (decoded is! List<dynamic> || decoded.isEmpty) return null;

  final sentences = decoded[0];
  if (sentences is! List<dynamic> || sentences.isEmpty) return null;

  final buffer = StringBuffer();
  for (final segment in sentences) {
    if (segment is List<dynamic> && segment.isNotEmpty) {
      final translatedPart = segment[0];
      if (translatedPart is String && translatedPart.isNotEmpty) {
        buffer.write(translatedPart);
      }
    }
  }

  final translated = buffer.toString().trim();
  if (translated.isEmpty) return null;

  String? detectedSource;
  if (decoded.length > 2 && decoded[2] is String) {
    final code = (decoded[2] as String).trim();
    if (code.isNotEmpty) {
      detectedSource = code;
    }
  }

  return TranslationResult(
    originalText: originalText,
    translatedText: translated,
    targetLang: targetLang,
    provider: 'Google Tradutor',
    detectedSourceLang: detectedSource,
  );
}

/// Serviço gratuito (sem chave de API) para tradução de palavras, frases e parágrafos.
class TranslationService {
  TranslationService({http.Client? client})
      : _client = client ?? http.Client();

  final http.Client _client;

  Future<TranslationResult> translate(
    String rawText, {
    String targetLang = 'pt',
  }) async {
    final text = rawText.trim();
    if (text.isEmpty) {
      throw const FormatException('Informe ou selecione um trecho para traduzir.');
    }

    final limited = text.length > 1800 ? text.substring(0, 1800).trim() : text;
    final cleanTarget = targetLang.trim().isEmpty ? 'pt' : targetLang.trim();

    try {
      final gtxUri = Uri.https(
        'translate.googleapis.com',
        '/translate_a/single',
        <String, String>{
          'client': 'gtx',
          'sl': 'auto',
          'tl': cleanTarget,
          'dt': 't',
          'q': limited,
        },
      );
      final resp = await _client
          .get(gtxUri, headers: const <String, String>{'Accept': 'application/json'})
          .timeout(const Duration(seconds: 10));
      if (resp.statusCode == 200) {
        final parsed = parseGoogleTranslateResponse(
          utf8.decode(resp.bodyBytes, allowMalformed: true),
          originalText: limited,
          targetLang: cleanTarget,
        );
        if (parsed != null) return parsed;
      }
    } on SocketException {
      rethrow;
    } catch (_) {
      // Tenta fallback gratuito abaixo.
    }

    final sourceGuess = cleanTarget.toLowerCase() == 'en' ? 'pt' : 'en';
    final myMemoryUri = Uri.https(
      'api.mymemory.translated.net',
      '/get',
      <String, String>{
        'q': limited.length > 500 ? limited.substring(0, 500) : limited,
        'langpair': '$sourceGuess|$cleanTarget',
      },
    );
    final fallbackResp = await _client
        .get(myMemoryUri)
        .timeout(const Duration(seconds: 10));
    if (fallbackResp.statusCode == 200) {
      final decoded = jsonDecode(
        utf8.decode(fallbackResp.bodyBytes, allowMalformed: true),
      );
      if (decoded is Map<String, dynamic>) {
        final data = decoded['responseData'];
        if (data is Map<String, dynamic>) {
          final translated = (data['translatedText'] as String?)?.trim() ?? '';
          if (translated.isNotEmpty) {
            return TranslationResult(
              originalText: limited,
              translatedText: translated,
              targetLang: cleanTarget,
              provider: 'MyMemory',
              detectedSourceLang: sourceGuess,
            );
          }
        }
      }
    }

    throw Exception(
      'Não foi possível traduzir agora. Verifique sua conexão com a internet.',
    );
  }
}
