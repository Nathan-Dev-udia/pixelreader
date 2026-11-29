import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

/// Classe gramatical e definições retornadas pelo dicionário.
class DictionaryMeaning {
  const DictionaryMeaning({
    required this.partOfSpeech,
    required this.definitions,
    this.example,
  });

  final String partOfSpeech;
  final List<String> definitions;
  final String? example;
}

/// Verbete completo retornado pelo Wiktionary (PT) ou Free Dictionary (EN).
class DictionaryEntry {
  const DictionaryEntry({
    required this.word,
    this.phonetic,
    required this.languageLabel,
    required this.meanings,
  });

  final String word;
  final String? phonetic;
  final String languageLabel;
  final List<DictionaryMeaning> meanings;
}

/// Serviço gratuito de consulta de significados usando Wikcionário e
/// Free Dictionary API como fallback.
class DictionaryService {
  DictionaryService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const Map<String, String> _headers = <String, String>{
    'User-Agent': 'PixelReader/1.0',
    'Accept': 'application/json',
  };

  /// Extrai e limpa a primeira palavra válida de um trecho selecionado.
  static String normalizeLookupWord(String raw) {
    final cleaned = raw
        .trim()
        .replaceAll(RegExp(r'[\r\n\t]+'), ' ')
        .split(' ')
        .where((token) => token.trim().isNotEmpty)
        .map(
          (token) => token
              .trim()
              .replaceAll(
                RegExp(
                  r'''^[\s"'«»“”‘’()\[\]{}.,;:!?—–\-]+|[\s"'«»“”‘’()\[\]{}.,;:!?—–\-]+$''',
                ),
                '',
              ),
        )
        .firstWhere((token) => token.isNotEmpty, orElse: () => '');
    return cleaned.toLowerCase();
  }

  /// Remove marcações HTML de definições vindas do Wikcionário.
  static String stripHtml(String raw) {
    return raw
        .replaceAll(
          RegExp(r'<br\s*/?>|</(?:p|div|li|h[1-6])>', caseSensitive: false),
          ' ',
        )
        .replaceAll(RegExp(r'<[^>]*>'), '')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  Future<DictionaryEntry?> lookup(String rawWord) async {
    final word = normalizeLookupWord(rawWord);
    if (word.isEmpty) return null;

    try {
      final wiktionary = await _lookupWiktionaryPt(word);
      if (wiktionary != null) return wiktionary;

      return await _lookupFreeDictionaryEn(word);
    } on SocketException {
      throw Exception('Sem conexão com a internet para consultar o dicionário.');
    } on TimeoutException {
      throw Exception('Tempo esgotado ao consultar o dicionário.');
    }
  }

  Future<DictionaryEntry?> _lookupWiktionaryPt(String word) async {
    final encoded = Uri.encodeComponent(word);
    final uri = Uri.parse(
      'https://pt.wiktionary.org/api/rest_v1/page/definition/$encoded',
    );
    final response = await _client
        .get(uri, headers: _headers)
        .timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) return null;

    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic> || decoded.isEmpty) return null;

    List<dynamic>? selectedEntries;
    String languageLabel = 'Português';

    if (decoded['pt'] is List && (decoded['pt'] as List).isNotEmpty) {
      selectedEntries = decoded['pt'] as List<dynamic>;
      languageLabel = 'Português';
    } else {
      for (final entry in decoded.entries) {
        if (entry.value is List && (entry.value as List).isNotEmpty) {
          selectedEntries = entry.value as List<dynamic>;
          final firstItem = selectedEntries.first;
          if (firstItem is Map<String, dynamic> &&
              (firstItem['language'] as String?)?.isNotEmpty == true) {
            languageLabel = firstItem['language'] as String;
          } else {
            languageLabel = entry.key.toUpperCase();
          }
          break;
        }
      }
    }

    if (selectedEntries == null || selectedEntries.isEmpty) return null;

    final meanings = <DictionaryMeaning>[];
    for (final rawSection in selectedEntries) {
      if (rawSection is! Map<String, dynamic>) continue;
      final pos = stripHtml(rawSection['partOfSpeech'] as String? ?? '');
      final rawDefs = rawSection['definitions'] as List<dynamic>? ?? const <dynamic>[];

      final defs = <String>[];
      String? firstExample;
      for (final rawDef in rawDefs) {
        if (rawDef is! Map<String, dynamic>) continue;
        final text = stripHtml(rawDef['definition'] as String? ?? '');
        if (text.isNotEmpty) {
          defs.add(text);
        }
        if (firstExample == null) {
          final examples = rawDef['examples'] as List<dynamic>?;
          if (examples != null && examples.isNotEmpty) {
            final cleanEx = stripHtml('${examples.first}');
            if (cleanEx.isNotEmpty) {
              firstExample = cleanEx;
            }
          }
        }
        if (defs.length >= 4) break;
      }

      if (defs.isNotEmpty) {
        meanings.add(
          DictionaryMeaning(
            partOfSpeech: pos.isEmpty ? 'Definição' : pos,
            definitions: defs,
            example: firstExample,
          ),
        );
      }
    }

    if (meanings.isEmpty) return null;
    return DictionaryEntry(
      word: word,
      languageLabel: languageLabel,
      meanings: meanings,
    );
  }

  Future<DictionaryEntry?> _lookupFreeDictionaryEn(String word) async {
    final encoded = Uri.encodeComponent(word);
    final uri = Uri.parse(
      'https://api.dictionaryapi.dev/api/v2/entries/en/$encoded',
    );
    final response = await _client
        .get(uri, headers: _headers)
        .timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) return null;

    final decoded = jsonDecode(response.body);
    if (decoded is! List || decoded.isEmpty) return null;
    final first = decoded.first;
    if (first is! Map<String, dynamic>) return null;

    String? phonetic = (first['phonetic'] as String?)?.trim();
    if ((phonetic == null || phonetic.isEmpty) &&
        first['phonetics'] is List) {
      for (final pItem in first['phonetics'] as List<dynamic>) {
        if (pItem is Map<String, dynamic>) {
          final candidate = (pItem['text'] as String?)?.trim();
          if (candidate != null && candidate.isNotEmpty) {
            phonetic = candidate;
            break;
          }
        }
      }
    }

    final rawMeanings = first['meanings'] as List<dynamic>? ?? const <dynamic>[];
    final meanings = <DictionaryMeaning>[];
    for (final rawMeaning in rawMeanings) {
      if (rawMeaning is! Map<String, dynamic>) continue;
      final pos = (rawMeaning['partOfSpeech'] as String? ?? 'Definição').trim();
      final rawDefs = rawMeaning['definitions'] as List<dynamic>? ?? const <dynamic>[];
      final defs = <String>[];
      String? example;
      for (final rawDef in rawDefs) {
        if (rawDef is! Map<String, dynamic>) continue;
        final text = (rawDef['definition'] as String? ?? '').trim();
        if (text.isNotEmpty) {
          defs.add(text);
        }
        if (example == null) {
          final candidateEx = (rawDef['example'] as String?)?.trim();
          if (candidateEx != null && candidateEx.isNotEmpty) {
            example = candidateEx;
          }
        }
        if (defs.length >= 4) break;
      }
      if (defs.isNotEmpty) {
        meanings.add(
          DictionaryMeaning(
            partOfSpeech: pos.isEmpty ? 'Definição' : pos,
            definitions: defs,
            example: example,
          ),
        );
      }
    }

    if (meanings.isEmpty) return null;
    return DictionaryEntry(
      word: (first['word'] as String? ?? word).trim(),
      phonetic: (phonetic == null || phonetic.isEmpty) ? null : phonetic,
      languageLabel: 'Inglês',
      meanings: meanings,
    );
  }
}
