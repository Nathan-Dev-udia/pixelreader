import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Mapeia um código de idioma ISO 639-1 (ex.: `'pt'`) para o código ISO 639-2
/// esperado pela Open Library Search API (ex.: `'por'`).
String? openLibraryLanguageCode(String languageCode) {
  final normalized =
      languageCode.trim().split(RegExp(r'[-_]')).first.toLowerCase();
  const map = <String, String>{
    'pt': 'por',
    'es': 'spa',
    'en': 'eng',
    'fr': 'fre',
    'de': 'ger',
    'it': 'ita',
  };
  return map[normalized];
}

/// Mapeia o idioma/locale do aparelho para o código de loja da Apple Books API.
String appleBooksCountryCode(String languageCode) {
  final normalized = languageCode.trim().toLowerCase();
  if (normalized == 'pt-pt' || normalized == 'pt_pt') {
    return 'pt';
  }
  final base = normalized.split(RegExp(r'[-_]')).first;
  switch (base) {
    case 'pt':
      return 'br';
    case 'es':
      return 'es';
    case 'fr':
      return 'fr';
    case 'de':
      return 'de';
    case 'it':
      return 'it';
    default:
      return 'us';
  }
}

/// Resultado candidato de metadados retornado por Google Books ou Open Library.
class BookMetadataCandidate {
  const BookMetadataCandidate({
    required this.title,
    required this.source,
    this.author,
    this.synopsis,
    this.genre,
    this.series,
    this.seriesIndex,
    this.publishedYear,
    this.rating,
    this.ratingsCount,
    this.coverUrl,
    this.language,
    this.workKey,
  });

  final String title;
  final String source;
  final String? author;
  final String? synopsis;
  final String? genre;
  final String? series;
  final double? seriesIndex;
  final int? publishedYear;
  final double? rating;
  final int? ratingsCount;
  final String? coverUrl;
  final String? language;
  final String? workKey;
}

/// Opção de capa alternativa encontrada online.
class AlternativeCoverOption {
  const AlternativeCoverOption({
    required this.imageUrl,
    required this.source,
    this.label,
  });

  final String imageUrl;
  final String source;
  final String? label;
}

/// Limpa nomes de arquivo comuns (ex.: `O Ladrao de Raios - Rick Riordan (2)`)
/// para melhorar a precisão da busca online.
String cleanSearchQueryFromFilename(String rawTitle) {
  var cleaned = rawTitle
      .replaceAll(RegExp(r'\.(pdf|epub)$', caseSensitive: false), '')
      .replaceAll('_', ' ')
      .replaceAll(RegExp(r'\s*[\(\[]\s*\d+\s*[\)\]]'), ' ')
      .replaceAll(RegExp(r'\s+-\s+'), ' ')
      .replaceAllMapped(
        RegExp(r'([a-zà-öø-ÿ])([A-ZÀ-ÖØ-Þ])'),
        (match) => '${match.group(1)} ${match.group(2)}',
      )
      .replaceAllMapped(
        RegExp(r'([A-ZÀ-ÖØ-Þ])([A-ZÀ-ÖØ-Þ][a-zà-öø-ÿ])'),
        (match) => '${match.group(1)} ${match.group(2)}',
      )
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (cleaned.isEmpty) {
    cleaned = rawTitle.trim();
  }
  return cleaned;
}

bool _isValidIsbn13(String digits) {
  if (digits.length != 13) return false;
  if (!digits.startsWith('978') && !digits.startsWith('979')) return false;
  var sum = 0;
  for (var i = 0; i < 12; i++) {
    final code = digits.codeUnitAt(i);
    if (code < 48 || code > 57) return false;
    final digit = code - 48;
    sum += i.isEven ? digit : digit * 3;
  }
  final checkCode = digits.codeUnitAt(12);
  if (checkCode < 48 || checkCode > 57) return false;
  final expected = (10 - (sum % 10)) % 10;
  return (checkCode - 48) == expected;
}

bool _isValidIsbn10(String code) {
  if (code.length != 10) return false;
  var sum = 0;
  for (var i = 0; i < 10; i++) {
    final c = code.codeUnitAt(i);
    int val;
    if (c >= 48 && c <= 57) {
      val = c - 48;
    } else if (i == 9 && (c == 88 || c == 120)) {
      val = 10;
    } else {
      return false;
    }
    sum += (10 - i) * val;
  }
  return sum % 11 == 0;
}

/// Normaliza uma consulta de ISBN (ISBN-10 ou ISBN-13), validando dígito
/// verificador. Retorna apenas os dígitos/X em maiúsculas ou `null` se inválido.
String? normalizeIsbnQuery(String query) {
  var cleaned = query.trim();
  if (cleaned.isEmpty) return null;
  cleaned = cleaned.replaceFirst(
    RegExp(r'^ISBN(?:-10|-13)?\s*[:#]?\s*', caseSensitive: false),
    '',
  );
  cleaned = cleaned.replaceAll(RegExp(r'[\s\-–—]+'), '').toUpperCase();
  if (_isValidIsbn13(cleaned) || _isValidIsbn10(cleaned)) {
    return cleaned;
  }
  return null;
}

/// Extrai o primeiro ISBN-13 ou ISBN-10 válido encontrado em textos de ficha
/// catalográfica ou página de créditos de um livro/PDF.
String? extractIsbnFromText(String rawText) {
  if (rawText.trim().isEmpty) return null;

  final labeledPattern = RegExp(
    r'ISBN(?:-10|-13)?\s*[:#]?\s*([0-9][0-9\s\-–—]{8,19}[0-9Xx])',
    caseSensitive: false,
  );
  for (final match in labeledPattern.allMatches(rawText)) {
    final candidate = normalizeIsbnQuery(match.group(1)!);
    if (candidate != null) return candidate;
  }

  final isbn13Pattern = RegExp(r'\b(97[89](?:[\s\-–—]?\d){10})\b');
  for (final match in isbn13Pattern.allMatches(rawText)) {
    final candidate = normalizeIsbnQuery(match.group(1)!);
    if (candidate != null) return candidate;
  }

  return null;
}

/// Faz parse puro do JSON da Apple Books (iTunes Search API).
List<BookMetadataCandidate> parseAppleBooksResponse(
  String body, {
  String? language,
}) {
  final decoded = jsonDecode(body);
  if (decoded is! Map<String, dynamic>) return const <BookMetadataCandidate>[];
  final items = decoded['results'];
  if (items is! List) return const <BookMetadataCandidate>[];

  final results = <BookMetadataCandidate>[];
  for (final rawItem in items) {
    if (rawItem is! Map<String, dynamic>) continue;
    final title = ((rawItem['trackName'] as String?) ??
                (rawItem['trackCensoredName'] as String?))
            ?.trim() ??
        '';
    if (title.isEmpty) continue;

    final rawAuthor = (rawItem['artistName'] as String?)?.trim();
    final author =
        (rawAuthor != null && rawAuthor.isNotEmpty) ? rawAuthor : null;

    final rawDescription = rawItem['description'] as String?;
    final synopsis = rawDescription != null
        ? cleanHtmlSynopsis(rawDescription)
        : null;
    final genre = _extractGenres(rawItem['genres'], language: language);
    final extractedSeries = extractBookSeries(
      title: title,
      subjects: rawItem['genres'] as List<dynamic>?,
    );

    final publishedYear = _parseYear(rawItem['releaseDate'] as String?);
    final rating = (rawItem['averageUserRating'] as num?)?.toDouble();
    final ratingsCount = (rawItem['userRatingCount'] as num?)?.toInt();

    final rawCover = (rawItem['artworkUrl100'] as String?) ??
        (rawItem['artworkUrl60'] as String?);
    final coverUrl = (rawCover != null && rawCover.trim().isNotEmpty)
        ? _normalizeAppleCoverUrl(rawCover.trim())
        : null;

    results.add(
      BookMetadataCandidate(
        title: title,
        source: 'Apple Books',
        author: author,
        synopsis: (synopsis != null && synopsis.isNotEmpty) ? synopsis : null,
        genre: genre,
        series: extractedSeries.series,
        seriesIndex: extractedSeries.seriesIndex,
        publishedYear: publishedYear,
        rating: rating,
        ratingsCount: ratingsCount,
        coverUrl: coverUrl,
        language: language,
      ),
    );
  }
  return results;
}

/// Faz parse puro do JSON da Google Books API para testes e uso em produção.
List<BookMetadataCandidate> parseGoogleBooksResponse(String body) {
  final decoded = jsonDecode(body);
  if (decoded is! Map<String, dynamic>) return const <BookMetadataCandidate>[];
  final items = decoded['items'];
  if (items is! List) return const <BookMetadataCandidate>[];

  final results = <BookMetadataCandidate>[];
  for (final rawItem in items) {
    if (rawItem is! Map<String, dynamic>) continue;
    final info = rawItem['volumeInfo'];
    if (info is! Map<String, dynamic>) continue;

    final title = (info['title'] as String?)?.trim() ?? '';
    if (title.isEmpty) continue;

    String? author;
    final authors = info['authors'];
    if (authors is List && authors.isNotEmpty) {
      final list = authors
          .whereType<String>()
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList(growable: false);
      if (list.isNotEmpty) {
        author = list.join(', ');
      }
    }

    final rawSynopsis = (info['description'] as String?)?.trim();
    final synopsis = rawSynopsis != null && rawSynopsis.isNotEmpty
        ? cleanHtmlSynopsis(rawSynopsis)
        : null;
    final rawLanguage = (info['language'] as String?)?.trim();
    final language =
        (rawLanguage != null && rawLanguage.isNotEmpty) ? rawLanguage : null;
    final genre = _extractGenres(info['categories'], language: 'pt');
    final subtitle = (info['subtitle'] as String?)?.trim();
    final extractedSeries = extractBookSeries(
      title: title,
      subtitle: subtitle,
      subjects: info['categories'] as List<dynamic>?,
      googleSeriesInfo: info['seriesInfo'] as Map<String, dynamic>?,
    );
    final publishedYear = _parseYear(info['publishedDate'] as String?);
    final rating = (info['averageRating'] as num?)?.toDouble();
    final ratingsCount = (info['ratingsCount'] as num?)?.toInt();

    String? coverUrl;
    final imageLinks = info['imageLinks'];
    if (imageLinks is Map<String, dynamic>) {
      final rawUrl = (imageLinks['extraLarge'] as String?) ??
          (imageLinks['large'] as String?) ??
          (imageLinks['medium'] as String?) ??
          (imageLinks['thumbnail'] as String?) ??
          (imageLinks['smallThumbnail'] as String?);
      if (rawUrl != null && rawUrl.isNotEmpty) {
        coverUrl = _normalizeGoogleCoverUrl(rawUrl);
      }
    }

    results.add(
      BookMetadataCandidate(
        title: title,
        source: 'Google Books',
        author: author,
        synopsis: (synopsis != null && synopsis.isNotEmpty) ? synopsis : null,
        genre: genre,
        series: extractedSeries.series,
        seriesIndex: extractedSeries.seriesIndex,
        publishedYear: publishedYear,
        rating: rating,
        ratingsCount: ratingsCount,
        coverUrl: coverUrl,
        language: language,
      ),
    );
  }
  return results;
}

/// Faz parse puro do JSON da Open Library Search API.
List<BookMetadataCandidate> parseOpenLibraryResponse(String body) {
  final decoded = jsonDecode(body);
  if (decoded is! Map<String, dynamic>) return const <BookMetadataCandidate>[];
  final docs = decoded['docs'];
  if (docs is! List) return const <BookMetadataCandidate>[];

  final results = <BookMetadataCandidate>[];
  for (final doc in docs) {
    if (doc is! Map<String, dynamic>) continue;
    final title = (doc['title'] as String?)?.trim() ?? '';
    if (title.isEmpty) continue;

    String? author;
    final authors = doc['author_name'];
    if (authors is List && authors.isNotEmpty) {
      final list = authors
          .whereType<String>()
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList(growable: false);
      if (list.isNotEmpty) {
        author = list.join(', ');
      }
    }

    final year = (doc['first_publish_year'] as num?)?.toInt();
    final rating = (doc['ratings_average'] as num?)?.toDouble();
    final ratingsCount = (doc['ratings_count'] as num?)?.toInt();
    final coverId = (doc['cover_i'] as num?)?.toInt();
    final coverUrl = coverId != null
        ? 'https://covers.openlibrary.org/b/id/$coverId-L.jpg'
        : null;
    final rawLang = doc['language'];
    String? language;
    if (rawLang is List && rawLang.isNotEmpty) {
      final first = rawLang.first?.toString().trim();
      if (first != null && first.isNotEmpty) language = first;
    } else if (rawLang is String && rawLang.trim().isNotEmpty) {
      language = rawLang.trim();
    }

    final rawKey = (doc['key'] as String?)?.trim();
    final workKey =
        (rawKey != null && rawKey.startsWith('/works/')) ? rawKey : null;
    final genre = _extractGenres(doc['subject'], language: 'pt');
    final extractedSeries = extractBookSeries(
      title: title,
      subtitle: (doc['subtitle'] as String?)?.trim(),
      subjects: doc['subject'] as List<dynamic>?,
    );

    results.add(
      BookMetadataCandidate(
        title: title,
        source: 'Open Library',
        author: author,
        genre: genre,
        series: extractedSeries.series,
        seriesIndex: extractedSeries.seriesIndex,
        publishedYear: year,
        rating: rating,
        ratingsCount: ratingsCount,
        coverUrl: coverUrl,
        language: language,
        workKey: workKey,
      ),
    );
  }
  return results;
}

/// Faz parse puro do JSON retornado pela BrasilAPI (`/api/isbn/v1/{isbn}`, base CBL).
BookMetadataCandidate? parseBrasilApiIsbnResponse(String body) {
  final decoded = jsonDecode(body);
  if (decoded is! Map<String, dynamic>) return null;

  final title = (decoded['title'] as String?)?.trim() ?? '';
  if (title.isEmpty) return null;

  final subtitle = (decoded['subtitle'] as String?)?.trim();
  String? author;
  final rawAuthors = decoded['authors'];
  if (rawAuthors is List) {
    final list = rawAuthors
        .whereType<String>()
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
    if (list.isNotEmpty) {
      author = list.join(', ');
    }
  }
  if (author == null || author.isEmpty) {
    final publisher = (decoded['publisher'] as String?)?.trim();
    if (publisher != null && publisher.isNotEmpty) {
      author = publisher;
    }
  }

  final rawSynopsis = (decoded['synopsis'] as String?)?.trim();
  final synopsis = (rawSynopsis != null && rawSynopsis.isNotEmpty)
      ? cleanHtmlSynopsis(rawSynopsis)
      : null;

  final subjects = decoded['subjects'] as List<dynamic>?;
  final genre = _extractGenres(subjects, language: 'pt');
  final extractedSeries = extractBookSeries(
    title: title,
    subtitle: subtitle,
    subjects: subjects,
  );
  final year = (decoded['year'] as num?)?.toInt();
  final rawCover = (decoded['cover_url'] as String?)?.trim();
  final coverUrl = (rawCover != null && rawCover.isNotEmpty) ? rawCover : null;

  return BookMetadataCandidate(
    title: title,
    source: 'BrasilAPI (CBL)',
    author: author,
    synopsis: (synopsis != null && synopsis.isNotEmpty) ? synopsis : null,
    genre: genre,
    series: extractedSeries.series,
    seriesIndex: extractedSeries.seriesIndex,
    publishedYear: year,
    coverUrl: coverUrl,
    language: 'pt',
  );
}

/// Extrai IDs únicos de capas a partir do JSON de edições (`/works/<id>/editions.json`)
/// da Open Library.
List<int> parseOpenLibraryEditionCoverIds(String body) {
  final decoded = jsonDecode(body);
  if (decoded is! Map<String, dynamic>) return const <int>[];
  final entries = decoded['entries'];
  if (entries is! List) return const <int>[];

  final seen = <int>{};
  final coverIds = <int>[];
  for (final entry in entries) {
    if (entry is! Map<String, dynamic>) continue;
    final covers = entry['covers'];
    if (covers is! List) continue;
    for (final rawId in covers) {
      if (rawId is num) {
        final id = rawId.toInt();
        if (id > 0 && seen.add(id)) {
          coverIds.add(id);
        }
      }
    }
  }
  return coverIds;
}

/// Normaliza e traduz uma string de gêneros (separados por vírgula) para português.
String? localizeGenresToPortuguese(String? rawGenre) {
  if (rawGenre == null || rawGenre.trim().isEmpty) return null;
  final parts = rawGenre
      .split(',')
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty)
      .toList(growable: false);
  return _extractGenres(parts, language: 'pt');
}

/// Extrai a lista de gêneros normalizados e únicos de um livro para exibição/filtro.
List<String> extractBookGenres(String? rawGenre) {
  final localized = localizeGenresToPortuguese(rawGenre);
  if (localized == null || localized.isEmpty) return const <String>[];
  final seen = <String>{};
  final result = <String>[];
  for (final part in localized.split(',')) {
    final trimmed = part.trim();
    if (trimmed.isEmpty) continue;
    if (seen.add(trimmed.toLowerCase())) {
      result.add(trimmed);
    }
  }
  return result;
}

String? _cleanExtractedSeriesName(String? raw) {
  if (raw == null) return null;
  var cleaned = raw.replaceAll('_', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  cleaned = cleaned.replaceFirst(
    RegExp(r'^(?:da série|da saga|da trilogia|of the series|of|de)\s+',
        caseSensitive: false),
    '',
  );
  cleaned = cleaned
      .replaceFirst(RegExp(r'^[,;:\-–—\s]+'), '')
      .replaceFirst(RegExp(r'[,;:\-–—\.\s]+$'), '')
      .trim();
  if (cleaned.length < 3 || RegExp(r'^\d+$').hasMatch(cleaned)) {
    return null;
  }
  const ignored = <String>{
    'edição',
    'edicao',
    'edition',
    'illustrated',
    'ilustrado',
    'unabridged',
    'box',
  };
  if (ignored.contains(cleaned.toLowerCase())) return null;
  return cleaned;
}

({String? series, double? seriesIndex}) _parseSeriesSegment(String segment) {
  final text = segment.trim();
  if (text.isEmpty) return (series: null, seriesIndex: null);

  final afterName = RegExp(
    r'^(.+?)\s*(?:[,–—:-])?\s*(?:Livro|Book|Vol\.?|Volume|Parte|Part|Tomo|#)\s*(\d+(?:\.\d+)?)$',
    caseSensitive: false,
  ).firstMatch(text);
  if (afterName != null) {
    final name = _cleanExtractedSeriesName(afterName.group(1));
    final idx = double.tryParse(afterName.group(2)!);
    if (name != null) return (series: name, seriesIndex: idx);
  }

  final beforeName = RegExp(
    r'^(?:Livro|Book|Vol\.?|Volume|Parte|Part|Tomo|#)\s*(\d+(?:\.\d+)?)\s*(?:da série|da saga|da trilogia|de|of|from|:|[-–—])?\s+(.+)$',
    caseSensitive: false,
  ).firstMatch(text);
  if (beforeName != null) {
    final idx = double.tryParse(beforeName.group(1)!);
    final name = _cleanExtractedSeriesName(beforeName.group(2));
    if (name != null) return (series: name, seriesIndex: idx);
  }

  return (series: null, seriesIndex: null);
}

/// Detecta nome de série e número do volume a partir do título, subtítulo,
/// subjects da Open Library e `seriesInfo` da Google Books API.
({String? series, double? seriesIndex}) extractBookSeries({
  String? title,
  String? subtitle,
  List<dynamic>? subjects,
  Map<String, dynamic>? googleSeriesInfo,
}) {
  double? googleOrder;
  if (googleSeriesInfo != null) {
    final volumeSeries = googleSeriesInfo['volumeSeries'];
    if (volumeSeries is List && volumeSeries.isNotEmpty) {
      final first = volumeSeries.first;
      if (first is Map<String, dynamic>) {
        googleOrder = (first['orderNumber'] as num?)?.toDouble();
      }
    }
  }

  String? foundSeries;
  double? foundIndex;

  void adopt(({String? series, double? seriesIndex}) candidate) {
    if (foundSeries == null && candidate.series != null) {
      foundSeries = candidate.series;
      foundIndex ??= candidate.seriesIndex;
    } else if (foundSeries != null &&
        foundIndex == null &&
        candidate.seriesIndex != null) {
      foundIndex = candidate.seriesIndex;
    }
  }

  for (final source in <String?>[title, subtitle]) {
    if (source == null || source.trim().isEmpty) continue;
    for (final match in RegExp(r'\(([^()]+)\)').allMatches(source)) {
      adopt(_parseSeriesSegment(match.group(1)!));
    }
    for (final match in RegExp(r'\[([^\[\]]+)\]').allMatches(source)) {
      adopt(_parseSeriesSegment(match.group(1)!));
    }

    final ofSeriesMatch = RegExp(
      r'(?:^|[:–—-])\s*(?:Livro|Book|Vol\.?|Volume|Tomo)\s*(\d+(?:\.\d+)?)\s+(?:da série|da saga|da trilogia|de|of|from)\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(source.trim());
    if (ofSeriesMatch != null) {
      adopt((
        series: _cleanExtractedSeriesName(ofSeriesMatch.group(2)),
        seriesIndex: double.tryParse(ofSeriesMatch.group(1)!),
      ));
    }
  }

  if (foundSeries == null && subtitle != null && subtitle.trim().isNotEmpty) {
    final trimmedSub = subtitle.trim();
    adopt(_parseSeriesSegment(trimmedSub));
    if (foundSeries == null) {
      final explicitPrefix = RegExp(
        r'^(?:Série|Saga|Trilogia)\s+(.+?)(?:\s*[,–—:-]?\s*(?:Livro|Book|Vol\.?|Volume|#)?\s*(\d+(?:\.\d+)?))?$',
        caseSensitive: false,
      ).firstMatch(trimmedSub);
      if (explicitPrefix != null) {
        adopt((
          series: _cleanExtractedSeriesName(explicitPrefix.group(1)),
          seriesIndex: explicitPrefix.group(2) != null
              ? double.tryParse(explicitPrefix.group(2)!)
              : null,
        ));
      }
    }
  }

  if (foundSeries == null && subjects != null) {
    for (final raw in subjects) {
      final text = raw?.toString().trim() ?? '';
      if (text.toLowerCase().startsWith('series:')) {
        final cleaned = _cleanExtractedSeriesName(text.substring(7));
        if (cleaned != null) {
          foundSeries = cleaned;
          break;
        }
      }
    }
  }

  foundIndex ??= googleOrder;
  return (series: foundSeries, seriesIndex: foundIndex);
}

String? _extractGenres(dynamic rawGenres, {String? language}) {
  if (rawGenres is! List) return null;
  const genericLabels = <String>{
    'livros',
    'books',
    'book',
    'livro',
    'ebooks',
    'e-books',
    'ficção e literatura',
    'fiction & literature',
    'general',
  };
  const ptTranslations = <String, String>{
    'fiction for young adults': 'Ficção juvenil',
    'young adult': 'Ficção juvenil',
    'young adult fiction': 'Ficção juvenil',
    'juvenile fiction': 'Ficção juvenil',
    'children & teens': 'Infantojuvenil',
    'fantasy': 'Fantasia',
    'science fiction & fantasy': 'Ficção científica e fantasia',
    'science fiction': 'Ficção científica',
    'mysteries & thrillers': 'Mistério e suspense',
    'mystery & thrillers': 'Mistério e suspense',
    'mystery': 'Mistério',
    'thrillers': 'Suspense',
    'horror': 'Terror',
    'classics': 'Clássicos',
    'historical': 'Ficção histórica',
    'historical fiction': 'Ficção histórica',
    'nonfiction': 'Não ficção',
    'non-fiction': 'Não ficção',
    'biographies & memoirs': 'Biografias e memórias',
    'history': 'História',
    'philosophy': 'Filosofia',
    'psychology': 'Psicologia',
    'self-improvement': 'Desenvolvimento pessoal',
    'self-help': 'Desenvolvimento pessoal',
    'business & personal finance': 'Negócios e finanças',
    'computers & internet': 'Tecnologia',
    'computers': 'Tecnologia',
    'action & adventure': 'Ação e aventura',
    'adventure': 'Aventura',
    'comics & graphic novels': 'Quadrinhos',
    'poetry': 'Poesia',
    'paranormal romance': 'Romance paranormal',
    'literary': 'Literatura',
    'fiction': 'Ficção',
  };

  final translateToPt =
      language == null || language.trim().toLowerCase().startsWith('pt');
  final picked = <String>[];
  final seen = <String>{};
  for (final raw in rawGenres) {
    final text = raw?.toString().trim() ?? '';
    if (text.isEmpty) continue;
    final lower = text.toLowerCase();
    if (genericLabels.contains(lower)) continue;
    final localized =
        translateToPt ? (ptTranslations[lower] ?? text) : text;
    if (seen.add(localized.toLowerCase())) {
      picked.add(localized);
      if (picked.length == 3) break;
    }
  }
  return picked.isEmpty ? null : picked.join(', ');
}

int? _parseYear(String? rawDate) {
  if (rawDate == null || rawDate.isEmpty) return null;
  final match = RegExp(r'(\d{4})').firstMatch(rawDate);
  if (match == null) return null;
  return int.tryParse(match.group(1)!);
}

String _normalizeAppleCoverUrl(String url) {
  return url
      .replaceFirst('http://', 'https://')
      .replaceFirst(RegExp(r'/\d+x\d+bb(?=\.)'), '/600x600bb');
}

String _decodeHtmlEntitiesPass(String input) {
  var result = input
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&mdash;', '—')
      .replaceAll('&ndash;', '–')
      .replaceAll('&hellip;', '…')
      .replaceAll('&ldquo;', '“')
      .replaceAll('&rdquo;', '”')
      .replaceAll('&lsquo;', '‘')
      .replaceAll('&rsquo;', '’')
      .replaceAll('&amp;', '&');

  result = result.replaceAllMapped(RegExp(r'&#(\d+);'), (match) {
    final code = int.tryParse(match.group(1)!);
    if (code == null || code <= 0 || code > 0x10FFFF) return match.group(0)!;
    return String.fromCharCode(code);
  });

  result = result.replaceAllMapped(
    RegExp(r'&#x([0-9a-fA-F]+);'),
    (match) {
      final code = int.tryParse(match.group(1)!, radix: 16);
      if (code == null || code <= 0 || code > 0x10FFFF) return match.group(0)!;
      return String.fromCharCode(code);
    },
  );
  return result;
}

/// Limpa HTML e decodifica entidades (`&#34;`, `&#x27;`, `&mdash;`, etc.)
/// em sinopses obtidas de metadados ou EPUBs.
String cleanHtmlSynopsis(String raw) {
  var text = raw.replaceAll('\u00AD', '');
  text = text.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');
  text = text.replaceAll(RegExp(r'</p>', caseSensitive: false), '\n');
  text = text.replaceAll(RegExp(r'<[^>]+>'), '');
  text = _decodeHtmlEntitiesPass(_decodeHtmlEntitiesPass(text));
  text = text.replaceAll(RegExp(r'\n{3,}'), '\n\n');
  return text.trim();
}

String _normalizeGoogleCoverUrl(String url) {
  var normalized = url.replaceFirst('http://', 'https://');
  normalized = normalized.replaceAll('&edge=curl', '');
  if (normalized.contains('zoom=1')) {
    normalized = normalized.replaceFirst('zoom=1', 'zoom=2');
  }
  return normalized;
}

Uint8List? _encodeCustomCoverJpg(Uint8List rawBytes) {
  final decoded = img.decodeImage(rawBytes);
  if (decoded == null) return null;
  final resized = decoded.width > 400
      ? img.copyResize(
          decoded,
          width: 400,
          interpolation: img.Interpolation.average,
        )
      : decoded;
  return Uint8List.fromList(img.encodeJpg(resized, quality: 88));
}

/// Serviço para buscar metadados e capas alternativas online (Apple Books + Open Library)
/// sem exigir login ou chave de API.
class BookMetadataService {
  BookMetadataService({http.Client? client})
      : _client = client ?? http.Client();

  final http.Client _client;
  static const Duration _timeout = Duration(seconds: 18);
  static const int _minLocalizedResults = 4;

  String _resolveLanguageCode(String? languageCode) {
    final trimmed = languageCode?.trim() ?? '';
    return trimmed.isNotEmpty ? trimmed : 'pt-BR';
  }

  String _shortLanguageCode(String languageCode) {
    final normalized =
        languageCode.trim().split(RegExp(r'[-_]')).first.toLowerCase();
    return normalized.isNotEmpty ? normalized : 'pt';
  }

  Set<String> _normalizedTokens(String input) {
    final tokens = input
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9à-öø-ÿ\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    final long = tokens.where((w) => w.length >= 3).toSet();
    return long.isNotEmpty ? long : tokens.toSet();
  }

  bool _tokensOverlap(String a, String b) {
    final setA = _normalizedTokens(a);
    final setB = _normalizedTokens(b);
    if (setA.isEmpty || setB.isEmpty) return false;
    return setA.any(setB.contains);
  }

  List<BookMetadataCandidate> _enrichMissingRatings(
    List<BookMetadataCandidate> primary,
    List<BookMetadataCandidate> openLibrary,
  ) {
    final rated = openLibrary.where((e) => e.rating != null).toList();
    if (rated.isEmpty) return primary;

    return primary.map((item) {
      if (item.rating != null) return item;
      BookMetadataCandidate? match;
      for (final ol in rated) {
        final hasBothAuthors = item.author != null &&
            item.author!.trim().isNotEmpty &&
            ol.author != null &&
            ol.author!.trim().isNotEmpty;
        final matches = hasBothAuthors
            ? _tokensOverlap(item.author!, ol.author!)
            : _tokensOverlap(item.title, ol.title);
        if (matches) {
          match = ol;
          break;
        }
      }
      if (match == null) return item;
      return BookMetadataCandidate(
        title: item.title,
        source: item.source,
        author: item.author,
        synopsis: item.synopsis,
        genre: item.genre ?? match.genre,
        series: item.series ?? match.series,
        seriesIndex: item.seriesIndex ?? match.seriesIndex,
        publishedYear: item.publishedYear ?? match.publishedYear,
        rating: match.rating,
        ratingsCount: match.ratingsCount ?? item.ratingsCount,
        coverUrl: item.coverUrl,
        language: item.language,
        workKey: item.workKey,
      );
    }).toList();
  }

  /// Complementa a avaliação (nota e contagem) a partir da Open Library caso
  /// o candidato selecionado da Apple Books não possua rating preenchido.
  Future<BookMetadataCandidate> enrichCandidateRating(
    BookMetadataCandidate candidate,
  ) async {
    if (candidate.rating != null) return candidate;
    final query = '${candidate.title} ${candidate.author ?? ''}'.trim();
    if (query.isEmpty) return candidate;
    final olResults = await _fetchOpenLibrary(query, limit: 5);
    return _enrichMissingRatings(
      <BookMetadataCandidate>[candidate],
      olResults,
    ).first;
  }

  void _appendUniqueCandidates(
    List<List<BookMetadataCandidate>> batches,
    List<BookMetadataCandidate> target,
    Set<String> seen,
  ) {
    for (final list in batches) {
      for (final item in list) {
        final key =
            '${item.title.toLowerCase()}|${(item.author ?? '').toLowerCase()}|${item.source}';
        if (seen.add(key)) {
          target.add(item);
        }
      }
    }
  }

  String _coverDedupeKey(String url) {
    final uri = Uri.tryParse(url);
    if (uri != null && uri.host.contains('mzstatic.com')) {
      final segments =
          uri.pathSegments.where((s) => s.isNotEmpty).toList(growable: false);
      if (segments.length >= 2) {
        return 'mz:${segments[segments.length - 2].toLowerCase()}';
      }
    }
    return url;
  }

  void _appendUniqueCoversFromCandidates(
    List<List<BookMetadataCandidate>> batches,
    List<AlternativeCoverOption> target,
    Set<String> seenKeys,
  ) {
    for (final list in batches) {
      for (final item in list) {
        final url = item.coverUrl;
        if (url == null || url.isEmpty) continue;
        if (seenKeys.add(_coverDedupeKey(url))) {
          final yearSuffix =
              item.publishedYear != null ? ' (${item.publishedYear})' : '';
          target.add(
            AlternativeCoverOption(
              imageUrl: url,
              source: item.source,
              label: '${item.title}$yearSuffix',
            ),
          );
        }
      }
    }
  }

  void _appendUniqueCoverOptions(
    List<AlternativeCoverOption> options,
    List<AlternativeCoverOption> target,
    Set<String> seenKeys,
  ) {
    for (final option in options) {
      if (seenKeys.add(_coverDedupeKey(option.imageUrl))) {
        target.add(option);
      }
    }
  }

  Future<List<BookMetadataCandidate>> searchMetadata(
    String query, {
    String? languageCode,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const <BookMetadataCandidate>[];

    final isbn = normalizeIsbnQuery(trimmed);
    if (isbn != null) {
      final isBrazilian = _isBrazilianIsbn(isbn);
      final isbnBatches =
          await Future.wait(<Future<List<BookMetadataCandidate>>>[
        if (isBrazilian) _fetchBrasilApiIsbn(isbn),
        _fetchGoogleBooks(isbn, limit: 8, isIsbn: true),
        _fetchOpenLibrary('isbn:$isbn', limit: 6),
      ]);
      final merged = <BookMetadataCandidate>[];
      final seen = <String>{};
      _appendUniqueCandidates(
        isbnBatches,
        merged,
        seen,
      );
      return merged;
    }

    final effectiveLocale = _resolveLanguageCode(languageCode);
    final shortLang = _shortLanguageCode(effectiveLocale);
    final countryCode = appleBooksCountryCode(effectiveLocale);

    final localized =
        await Future.wait(<Future<List<BookMetadataCandidate>>>[
      _fetchAppleBooks(
        trimmed,
        limit: 10,
        countryCode: countryCode,
        language: shortLang,
      ),
      _fetchOpenLibrary(trimmed, limit: 8),
      _fetchGoogleBooks(trimmed, limit: 8, language: shortLang),
    ]);

    final appleLocalized = _enrichMissingRatings(localized[0], localized[1]);
    final olResults = localized[1];
    final googleResults = localized[2];

    final merged = <BookMetadataCandidate>[];
    final seen = <String>{};
    _appendUniqueCandidates(
      <List<BookMetadataCandidate>>[appleLocalized, olResults],
      merged,
      seen,
    );

    if (merged.length < _minLocalizedResults && countryCode != 'us') {
      final global = await _fetchAppleBooks(
        trimmed,
        limit: 10,
        countryCode: 'us',
        language: 'en',
      );
      final enrichedGlobal = _enrichMissingRatings(global, olResults);
      _appendUniqueCandidates(
        <List<BookMetadataCandidate>>[enrichedGlobal],
        merged,
        seen,
      );
    }

    final seenPairs = merged
        .map(
          (item) =>
              '${item.title.trim().toLowerCase()}|${(item.author ?? '').trim().toLowerCase()}',
        )
        .toSet();
    for (final item in googleResults) {
      final pairKey =
          '${item.title.trim().toLowerCase()}|${(item.author ?? '').trim().toLowerCase()}';
      if (seenPairs.add(pairKey)) {
        merged.add(item);
      }
    }
    return merged;
  }

  Future<List<AlternativeCoverOption>> searchAlternativeCovers(
    String query, {
    String? languageCode,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const <AlternativeCoverOption>[];

    final effectiveLocale = _resolveLanguageCode(languageCode);
    final shortLang = _shortLanguageCode(effectiveLocale);
    final countryCode = appleBooksCountryCode(effectiveLocale);

    final futures = <Future<List<BookMetadataCandidate>>>[
      _fetchAppleBooks(
        trimmed,
        limit: 12,
        countryCode: countryCode,
        language: shortLang,
      ),
      _fetchOpenLibrary(trimmed, limit: 8),
      if (countryCode != 'us')
        _fetchAppleBooks(
          trimmed,
          limit: 10,
          countryCode: 'us',
          language: 'en',
        ),
    ];

    final batches = await Future.wait(futures);
    final applePrimary = batches[0];
    final openLibraryResults = batches[1];
    final appleGlobal = batches.length > 2
        ? batches[2]
        : const <BookMetadataCandidate>[];

    final covers = <AlternativeCoverOption>[];
    final seenKeys = <String>{};
    _appendUniqueCoversFromCandidates(
      <List<BookMetadataCandidate>>[
        applePrimary,
        appleGlobal,
        openLibraryResults,
      ],
      covers,
      seenKeys,
    );

    final workEntries = <BookMetadataCandidate>[];
    final seenWorkKeys = <String>{};
    for (final item in openLibraryResults) {
      final key = item.workKey;
      if (key != null && seenWorkKeys.add(key)) {
        workEntries.add(item);
        if (workEntries.length == 2) break;
      }
    }

    if (workEntries.isNotEmpty) {
      final editionBatches = await Future.wait(
        workEntries.map(
          (item) => _fetchOpenLibraryEditionCovers(
            item.workKey!,
            title: item.title,
            limit: 30,
          ),
        ),
      );
      for (final batch in editionBatches) {
        _appendUniqueCoverOptions(batch, covers, seenKeys);
      }
    }

    return covers;
  }

  Future<String?> downloadAndSaveCustomCover({
    required String bookPath,
    required String imageUrl,
    String? previousCustomCoverPath,
  }) async {
    final response =
        await _client.get(Uri.parse(imageUrl)).timeout(_timeout);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return null;
    }

    final jpgBytes = await compute(_encodeCustomCoverJpg, response.bodyBytes);
    if (jpgBytes == null) return null;

    final supportDir = await getApplicationSupportDirectory();
    final coversDir = Directory(p.join(supportDir.path, 'custom_covers'));
    if (!await coversDir.exists()) {
      await coversDir.create(recursive: true);
    }

    final hash = _fnv1aHash(bookPath);
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final targetPath = p.join(coversDir.path, '${hash}_$stamp.jpg');
    await File(targetPath).writeAsBytes(jpgBytes, flush: true);

    if (previousCustomCoverPath != null &&
        previousCustomCoverPath.isNotEmpty &&
        previousCustomCoverPath != targetPath) {
      final oldFile = File(previousCustomCoverPath);
      if (await oldFile.exists()) {
        try {
          await oldFile.delete();
        } catch (_) {}
      }
    }

    return targetPath;
  }

  Future<void> deleteCustomCoverFile(String? customCoverPath) async {
    if (customCoverPath == null || customCoverPath.isEmpty) return;
    final file = File(customCoverPath);
    if (await file.exists()) {
      try {
        await file.delete();
      } catch (_) {}
    }
  }

  String? _appleBooksLangParam(String? language) {
    if (language == null) return null;
    switch (language.trim().toLowerCase()) {
      case 'pt':
        return 'pt_br';
      case 'es':
        return 'es_es';
      case 'fr':
        return 'fr_fr';
      case 'de':
        return 'de_de';
      case 'it':
        return 'it_it';
      default:
        return null;
    }
  }

  Future<List<BookMetadataCandidate>> _fetchAppleBooks(
    String query, {
    required int limit,
    required String countryCode,
    String? language,
  }) async {
    try {
      final langParam = _appleBooksLangParam(language);
      final uri = Uri.https(
        'itunes.apple.com',
        '/search',
        <String, String>{
          'term': query,
          'media': 'ebook',
          'country': countryCode,
          'limit': '$limit',
          'lang': ?langParam,
        },
      );
      final response = await _client.get(uri).timeout(_timeout);
      if (response.statusCode != 200) return const <BookMetadataCandidate>[];
      return parseAppleBooksResponse(
        utf8.decode(response.bodyBytes),
        language: language,
      );
    } catch (_) {
      return const <BookMetadataCandidate>[];
    }
  }

  bool _isBrazilianIsbn(String isbn) {
    return isbn.startsWith('97885') ||
        isbn.startsWith('97865') ||
        isbn.startsWith('85') ||
        isbn.startsWith('65');
  }

  Future<List<BookMetadataCandidate>> _fetchBrasilApiIsbn(String isbn) async {
    if (!_isBrazilianIsbn(isbn)) return const <BookMetadataCandidate>[];
    try {
      final uri = Uri.https('brasilapi.com.br', '/api/isbn/v1/$isbn');
      final response = await _client.get(uri).timeout(_timeout);
      if (response.statusCode != 200) return const <BookMetadataCandidate>[];
      final parsed = parseBrasilApiIsbnResponse(utf8.decode(response.bodyBytes));
      return parsed == null
          ? const <BookMetadataCandidate>[]
          : <BookMetadataCandidate>[parsed];
    } catch (_) {
      return const <BookMetadataCandidate>[];
    }
  }

  Future<List<BookMetadataCandidate>> _fetchGoogleBooks(
    String query, {
    int limit = 8,
    String? language,
    bool isIsbn = false,
  }) async {
    try {
      final params = <String, String>{
        'q': isIsbn ? 'isbn:$query' : query,
        'maxResults': '$limit',
        'printType': 'books',
        if (!isIsbn && language != null && language.isNotEmpty)
          'langRestrict': language,
      };
      final uri = Uri.https('www.googleapis.com', '/books/v1/volumes', params);
      final response = await _client.get(uri).timeout(_timeout);
      if (response.statusCode != 200) return const <BookMetadataCandidate>[];
      return parseGoogleBooksResponse(utf8.decode(response.bodyBytes));
    } catch (_) {
      return const <BookMetadataCandidate>[];
    }
  }

  Future<List<BookMetadataCandidate>> _fetchOpenLibrary(
    String query, {
    required int limit,
  }) async {
    try {
      final params = <String, String>{
        'q': query,
        'limit': '$limit',
        'fields':
            'key,title,author_name,first_publish_year,cover_i,ratings_average,ratings_count,language',
      };
      final uri = Uri.https(
        'openlibrary.org',
        '/search.json',
        params,
      );
      final response = await _client.get(uri).timeout(_timeout);
      if (response.statusCode != 200) return const <BookMetadataCandidate>[];
      return parseOpenLibraryResponse(utf8.decode(response.bodyBytes));
    } catch (_) {
      return const <BookMetadataCandidate>[];
    }
  }

  Future<List<AlternativeCoverOption>> _fetchOpenLibraryEditionCovers(
    String workKey, {
    String? title,
    int limit = 30,
  }) async {
    try {
      final normalizedPath = workKey.startsWith('/') ? workKey : '/$workKey';
      final uri = Uri.https(
        'openlibrary.org',
        '$normalizedPath/editions.json',
        <String, String>{'limit': '$limit'},
      );
      final response = await _client.get(uri).timeout(_timeout);
      if (response.statusCode != 200) return const <AlternativeCoverOption>[];
      final ids =
          parseOpenLibraryEditionCoverIds(utf8.decode(response.bodyBytes));
      return ids
          .map(
            (id) => AlternativeCoverOption(
              imageUrl: 'https://covers.openlibrary.org/b/id/$id-L.jpg',
              source: 'Open Library',
              label: title,
            ),
          )
          .toList(growable: false);
    } catch (_) {
      return const <AlternativeCoverOption>[];
    }
  }

  String _fnv1aHash(String input) {
    var hash = 0x811c9dc5;
    for (final unit in input.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }
}
