import '../core/theme/app_theme.dart';
import 'reader_typography.dart';

/// Preferências portáveis do usuário sincronizadas na nuvem.
class CloudSettingsPayload {
  const CloudSettingsPayload({
    required this.appThemeStyle,
    required this.readingTheme,
    required this.libraryViewMode,
    required this.shelvesGridView,
    required this.typography,
    required this.ttsRate,
    required this.ttsPitch,
    this.ttsVoiceName,
    required this.ttsEngine,
    required this.updatedAt,
  });

  final AppThemeStyle appThemeStyle;
  final ReadingTheme readingTheme;
  final LibraryViewMode libraryViewMode;
  final bool shelvesGridView;
  final ReaderTypographySettings typography;
  final double ttsRate;
  final double ttsPitch;
  final String? ttsVoiceName;
  final String ttsEngine;
  final int updatedAt;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'appThemeStyle': appThemeStyle.storageKey,
      'readingTheme': readingTheme.storageKey,
      'libraryViewMode': libraryViewMode.storageKey,
      'shelvesGridView': shelvesGridView,
      'readerFontFamily': typography.fontFamily.storageKey,
      'readerFontSize': typography.fontSize,
      'readerLineHeight': typography.lineHeight,
      'readerParagraphSpacing': typography.paragraphSpacing,
      'readerHorizontalPadding': typography.horizontalPadding,
      'readerJustified': typography.justified,
      'readerPageTurnAnimation': typography.pageTurnAnimation,
      'ttsRate': ttsRate,
      'ttsPitch': ttsPitch,
      'ttsVoiceName': ttsVoiceName,
      'ttsEngine': ttsEngine,
      'updatedAt': updatedAt,
    };
  }

  factory CloudSettingsPayload.fromJson(Map<String, dynamic> json) {
    const defaults = ReaderTypographySettings.defaults;
    final rawEngine = (json['ttsEngine'] as String?)?.trim();
    final ttsEngine =
        (rawEngine == 'edge' || rawEngine == 'piper') ? rawEngine! : 'system';
    final rawVoice = (json['ttsVoiceName'] as String?)?.trim();
    return CloudSettingsPayload(
      appThemeStyle: AppThemeStyle.fromKey(json['appThemeStyle'] as String?),
      readingTheme: ReadingTheme.fromKey(json['readingTheme'] as String?),
      libraryViewMode:
          LibraryViewMode.fromKey(json['libraryViewMode'] as String?),
      shelvesGridView: json['shelvesGridView'] as bool? ?? false,
      typography: ReaderTypographySettings(
        fontFamily:
            ReaderFontFamily.fromKey(json['readerFontFamily'] as String?),
        fontSize:
            ((json['readerFontSize'] as num?)?.toDouble() ?? defaults.fontSize)
                .clamp(14.0, 28.0),
        lineHeight:
            ((json['readerLineHeight'] as num?)?.toDouble() ??
                    defaults.lineHeight)
                .clamp(1.2, 2.2),
        paragraphSpacing:
            ((json['readerParagraphSpacing'] as num?)?.toDouble() ??
                    defaults.paragraphSpacing)
                .clamp(6.0, 28.0),
        horizontalPadding:
            ((json['readerHorizontalPadding'] as num?)?.toDouble() ??
                    defaults.horizontalPadding)
                .clamp(12.0, 44.0),
        justified: json['readerJustified'] as bool? ?? defaults.justified,
        pageTurnAnimation:
            json['readerPageTurnAnimation'] as bool? ??
            defaults.pageTurnAnimation,
      ),
      ttsRate: ((json['ttsRate'] as num?)?.toDouble() ?? 1.0).clamp(0.5, 2.0),
      ttsPitch: ((json['ttsPitch'] as num?)?.toDouble() ?? 1.0).clamp(0.7, 1.4),
      ttsVoiceName: (rawVoice == null || rawVoice.isEmpty) ? null : rawVoice,
      ttsEngine: ttsEngine,
      updatedAt: (json['updatedAt'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Metadados, progresso e status de leitura de um livro identificados por fingerprint.
class CloudBookEntry {
  const CloudBookEntry({
    required this.fingerprint,
    required this.title,
    this.pageCount = 0,
    this.currentPage = 1,
    this.chapterProgress = 0.0,
    this.lastReadAt,
    this.author,
    this.synopsis,
    this.genre,
    this.series,
    this.seriesIndex,
    this.publishedYear,
    this.rating,
    this.ratingsCount,
    this.isFavorite = false,
    this.isRead = false,
    this.finishedAt,
    this.isHidden = false,
    this.shelfNames = const <String>[],
    this.updatedAt = 0,
  });

  final String fingerprint;
  final String title;
  final int pageCount;
  final int currentPage;
  final double chapterProgress;
  final int? lastReadAt;
  final String? author;
  final String? synopsis;
  final String? genre;
  final String? series;
  final double? seriesIndex;
  final int? publishedYear;
  final double? rating;
  final int? ratingsCount;
  final bool isFavorite;
  final bool isRead;
  final int? finishedAt;
  final bool isHidden;
  final List<String> shelfNames;
  final int updatedAt;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'fingerprint': fingerprint,
      'title': title,
      'pageCount': pageCount,
      'currentPage': currentPage,
      'chapterProgress': chapterProgress,
      'lastReadAt': lastReadAt,
      'author': author,
      'synopsis': synopsis,
      'genre': genre,
      'series': series,
      'seriesIndex': seriesIndex,
      'publishedYear': publishedYear,
      'rating': rating,
      'ratingsCount': ratingsCount,
      'isFavorite': isFavorite,
      'isRead': isRead,
      'finishedAt': finishedAt,
      'isHidden': isHidden,
      'shelfNames': shelfNames,
      'updatedAt': updatedAt,
    };
  }

  factory CloudBookEntry.fromJson(Map<String, dynamic> json) {
    final rawShelves = json['shelfNames'] as List<dynamic>? ?? const <dynamic>[];
    return CloudBookEntry(
      fingerprint: (json['fingerprint'] as String? ?? '').trim(),
      title: (json['title'] as String? ?? '').trim(),
      pageCount: (json['pageCount'] as num?)?.toInt() ?? 0,
      currentPage: (json['currentPage'] as num?)?.toInt() ?? 1,
      chapterProgress: (json['chapterProgress'] as num?)?.toDouble() ?? 0.0,
      lastReadAt: (json['lastReadAt'] as num?)?.toInt(),
      author: json['author'] as String?,
      synopsis: json['synopsis'] as String?,
      genre: json['genre'] as String?,
      series: json['series'] as String?,
      seriesIndex: (json['seriesIndex'] as num?)?.toDouble(),
      publishedYear: (json['publishedYear'] as num?)?.toInt(),
      rating: (json['rating'] as num?)?.toDouble(),
      ratingsCount: (json['ratingsCount'] as num?)?.toInt(),
      isFavorite: json['isFavorite'] as bool? ?? false,
      isRead: json['isRead'] as bool? ?? false,
      finishedAt: (json['finishedAt'] as num?)?.toInt(),
      isHidden: json['isHidden'] as bool? ?? false,
      shelfNames: rawShelves
          .whereType<String>()
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList(growable: false),
      updatedAt: (json['updatedAt'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Prateleira sincronizada por nome com lista ordenada de fingerprints.
class CloudShelfEntry {
  const CloudShelfEntry({
    required this.name,
    required this.createdAt,
    this.bookFingerprints = const <String>[],
  });

  final String name;
  final int createdAt;
  final List<String> bookFingerprints;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'name': name,
      'createdAt': createdAt,
      'bookFingerprints': bookFingerprints,
    };
  }

  factory CloudShelfEntry.fromJson(Map<String, dynamic> json) {
    final rawFps =
        json['bookFingerprints'] as List<dynamic>? ?? const <dynamic>[];
    return CloudShelfEntry(
      name: (json['name'] as String? ?? '').trim(),
      createdAt: (json['createdAt'] as num?)?.toInt() ?? 0,
      bookFingerprints: rawFps
          .whereType<String>()
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList(growable: false),
    );
  }
}

/// Marcador de página sincronizado por fingerprint do livro.
class CloudBookmarkEntry {
  const CloudBookmarkEntry({
    required this.bookFingerprint,
    required this.pageNumber,
    this.chapterProgress = 0.0,
    required this.label,
    required this.createdAt,
  });

  final String bookFingerprint;
  final int pageNumber;
  final double chapterProgress;
  final String label;
  final int createdAt;

  String get dedupeKey => '$bookFingerprint|$pageNumber|$createdAt|$label';

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'bookFingerprint': bookFingerprint,
      'pageNumber': pageNumber,
      'chapterProgress': chapterProgress,
      'label': label,
      'createdAt': createdAt,
    };
  }

  factory CloudBookmarkEntry.fromJson(Map<String, dynamic> json) {
    return CloudBookmarkEntry(
      bookFingerprint: (json['bookFingerprint'] as String? ?? '').trim(),
      pageNumber: (json['pageNumber'] as num?)?.toInt() ?? 1,
      chapterProgress: (json['chapterProgress'] as num?)?.toDouble() ?? 0.0,
      label: (json['label'] as String? ?? '').trim(),
      createdAt: (json['createdAt'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Citação/destaque sincronizado por fingerprint do livro.
class CloudQuoteEntry {
  const CloudQuoteEntry({
    required this.bookFingerprint,
    required this.pageNumber,
    this.chapterProgress = 0.0,
    required this.quoteText,
    this.note,
    this.color = 'yellow',
    required this.createdAt,
  });

  final String bookFingerprint;
  final int pageNumber;
  final double chapterProgress;
  final String quoteText;
  final String? note;
  final String color;
  final int createdAt;

  String get dedupeKey => '$bookFingerprint|$pageNumber|$createdAt|$quoteText';

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'bookFingerprint': bookFingerprint,
      'pageNumber': pageNumber,
      'chapterProgress': chapterProgress,
      'quoteText': quoteText,
      'note': note,
      'color': color,
      'createdAt': createdAt,
    };
  }

  factory CloudQuoteEntry.fromJson(Map<String, dynamic> json) {
    final rawNote = (json['note'] as String?)?.trim();
    return CloudQuoteEntry(
      bookFingerprint: (json['bookFingerprint'] as String? ?? '').trim(),
      pageNumber: (json['pageNumber'] as num?)?.toInt() ?? 1,
      chapterProgress: (json['chapterProgress'] as num?)?.toDouble() ?? 0.0,
      quoteText: (json['quoteText'] as String? ?? '').trim(),
      note: (rawNote == null || rawNote.isEmpty) ? null : rawNote,
      color: (json['color'] as String? ?? 'yellow').trim(),
      createdAt: (json['createdAt'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Pasta da lista de desejos sincronizada por nome.
class CloudWishlistFolderEntry {
  const CloudWishlistFolderEntry({
    required this.name,
    required this.createdAt,
  });

  final String name;
  final int createdAt;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'name': name,
      'createdAt': createdAt,
    };
  }

  factory CloudWishlistFolderEntry.fromJson(Map<String, dynamic> json) {
    return CloudWishlistFolderEntry(
      name: (json['name'] as String? ?? '').trim(),
      createdAt: (json['createdAt'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Item da lista de desejos sincronizado por chave natural (título + autor).
class CloudWishlistItemEntry {
  const CloudWishlistItemEntry({
    required this.title,
    this.author,
    this.synopsis,
    this.genre,
    this.series,
    this.seriesIndex,
    this.publishedYear,
    this.rating,
    this.ratingsCount,
    this.coverUrl,
    required this.source,
    this.isFavorite = false,
    required this.addedAt,
    this.folderNames = const <String>[],
  });

  final String title;
  final String? author;
  final String? synopsis;
  final String? genre;
  final String? series;
  final double? seriesIndex;
  final int? publishedYear;
  final double? rating;
  final int? ratingsCount;
  final String? coverUrl;
  final String source;
  final bool isFavorite;
  final int addedAt;
  final List<String> folderNames;

  String get naturalKey =>
      '${title.trim().toLowerCase()}|${(author ?? '').trim().toLowerCase()}';

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'title': title,
      'author': author,
      'synopsis': synopsis,
      'genre': genre,
      'series': series,
      'seriesIndex': seriesIndex,
      'publishedYear': publishedYear,
      'rating': rating,
      'ratingsCount': ratingsCount,
      'coverUrl': coverUrl,
      'source': source,
      'isFavorite': isFavorite,
      'addedAt': addedAt,
      'folderNames': folderNames,
    };
  }

  factory CloudWishlistItemEntry.fromJson(Map<String, dynamic> json) {
    final rawFolders =
        json['folderNames'] as List<dynamic>? ?? const <dynamic>[];
    return CloudWishlistItemEntry(
      title: (json['title'] as String? ?? '').trim(),
      author: json['author'] as String?,
      synopsis: json['synopsis'] as String?,
      genre: json['genre'] as String?,
      series: json['series'] as String?,
      seriesIndex: (json['seriesIndex'] as num?)?.toDouble(),
      publishedYear: (json['publishedYear'] as num?)?.toInt(),
      rating: (json['rating'] as num?)?.toDouble(),
      ratingsCount: (json['ratingsCount'] as num?)?.toInt(),
      coverUrl: json['coverUrl'] as String?,
      source: (json['source'] as String? ?? 'Catálogo online').trim(),
      isFavorite: json['isFavorite'] as bool? ?? false,
      addedAt: (json['addedAt'] as num?)?.toInt() ?? 0,
      folderNames: rawFolders
          .whereType<String>()
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList(growable: false),
    );
  }
}

/// Snapshot consolidado de sincronização na nuvem (dividido em 4 documentos Firestore).
class CloudSyncData {
  const CloudSyncData({
    this.schemaVersion = currentSchemaVersion,
    this.updatedAt = 0,
    this.books = const <String, CloudBookEntry>{},
    this.shelves = const <CloudShelfEntry>[],
    this.bookmarks = const <CloudBookmarkEntry>[],
    this.quotes = const <CloudQuoteEntry>[],
    this.wishlistItems = const <CloudWishlistItemEntry>[],
    this.wishlistFolders = const <CloudWishlistFolderEntry>[],
    this.deletedShelves = const <String, int>{},
    this.deletedBookmarks = const <String, int>{},
    this.deletedQuotes = const <String, int>{},
    this.deletedWishlistFolders = const <String, int>{},
    this.deletedWishlistItems = const <String, int>{},
    this.settings,
  });

  static const int currentSchemaVersion = 1;

  final int schemaVersion;
  final int updatedAt;
  final Map<String, CloudBookEntry> books;
  final List<CloudShelfEntry> shelves;
  final List<CloudBookmarkEntry> bookmarks;
  final List<CloudQuoteEntry> quotes;
  final List<CloudWishlistItemEntry> wishlistItems;
  final List<CloudWishlistFolderEntry> wishlistFolders;
  final Map<String, int> deletedShelves;
  final Map<String, int> deletedBookmarks;
  final Map<String, int> deletedQuotes;
  final Map<String, int> deletedWishlistFolders;
  final Map<String, int> deletedWishlistItems;
  final CloudSettingsPayload? settings;

  bool get isEmpty =>
      books.isEmpty &&
      shelves.isEmpty &&
      bookmarks.isEmpty &&
      quotes.isEmpty &&
      wishlistItems.isEmpty &&
      wishlistFolders.isEmpty &&
      deletedShelves.isEmpty &&
      deletedBookmarks.isEmpty &&
      deletedQuotes.isEmpty &&
      deletedWishlistFolders.isEmpty &&
      deletedWishlistItems.isEmpty &&
      settings == null;

  CloudSyncData copyWith({
    int? schemaVersion,
    int? updatedAt,
    Map<String, CloudBookEntry>? books,
    List<CloudShelfEntry>? shelves,
    List<CloudBookmarkEntry>? bookmarks,
    List<CloudQuoteEntry>? quotes,
    List<CloudWishlistItemEntry>? wishlistItems,
    List<CloudWishlistFolderEntry>? wishlistFolders,
    Map<String, int>? deletedShelves,
    Map<String, int>? deletedBookmarks,
    Map<String, int>? deletedQuotes,
    Map<String, int>? deletedWishlistFolders,
    Map<String, int>? deletedWishlistItems,
    CloudSettingsPayload? settings,
  }) {
    return CloudSyncData(
      schemaVersion: schemaVersion ?? this.schemaVersion,
      updatedAt: updatedAt ?? this.updatedAt,
      books: books ?? this.books,
      shelves: shelves ?? this.shelves,
      bookmarks: bookmarks ?? this.bookmarks,
      quotes: quotes ?? this.quotes,
      wishlistItems: wishlistItems ?? this.wishlistItems,
      wishlistFolders: wishlistFolders ?? this.wishlistFolders,
      deletedShelves: deletedShelves ?? this.deletedShelves,
      deletedBookmarks: deletedBookmarks ?? this.deletedBookmarks,
      deletedQuotes: deletedQuotes ?? this.deletedQuotes,
      deletedWishlistFolders:
          deletedWishlistFolders ?? this.deletedWishlistFolders,
      deletedWishlistItems: deletedWishlistItems ?? this.deletedWishlistItems,
      settings: settings ?? this.settings,
    );
  }

  Map<String, dynamic> toBooksDoc() {
    return <String, dynamic>{
      'schemaVersion': schemaVersion,
      'updatedAt': updatedAt,
      'books': <String, dynamic>{
        for (final entry in books.entries) entry.key: entry.value.toJson(),
      },
    };
  }

  Map<String, dynamic> toShelvesDoc() {
    return <String, dynamic>{
      'schemaVersion': schemaVersion,
      'updatedAt': updatedAt,
      'shelves': shelves.map((s) => s.toJson()).toList(growable: false),
      if (deletedShelves.isNotEmpty) 'deletedShelves': deletedShelves,
    };
  }

  Map<String, dynamic> toAnnotationsDoc() {
    return <String, dynamic>{
      'schemaVersion': schemaVersion,
      'updatedAt': updatedAt,
      'bookmarks': bookmarks.map((b) => b.toJson()).toList(growable: false),
      'quotes': quotes.map((q) => q.toJson()).toList(growable: false),
      if (deletedBookmarks.isNotEmpty) 'deletedBookmarks': deletedBookmarks,
      if (deletedQuotes.isNotEmpty) 'deletedQuotes': deletedQuotes,
    };
  }

  Map<String, dynamic> toWishlistAndSettingsDoc() {
    return <String, dynamic>{
      'schemaVersion': schemaVersion,
      'updatedAt': updatedAt,
      'wishlistItems':
          wishlistItems.map((i) => i.toJson()).toList(growable: false),
      'wishlistFolders':
          wishlistFolders.map((f) => f.toJson()).toList(growable: false),
      if (deletedWishlistFolders.isNotEmpty)
        'deletedWishlistFolders': deletedWishlistFolders,
      if (deletedWishlistItems.isNotEmpty)
        'deletedWishlistItems': deletedWishlistItems,
      if (settings != null) 'settings': settings!.toJson(),
    };
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'schemaVersion': schemaVersion,
      'updatedAt': updatedAt,
      'books': <String, dynamic>{
        for (final entry in books.entries) entry.key: entry.value.toJson(),
      },
      'shelves': shelves.map((s) => s.toJson()).toList(growable: false),
      'bookmarks': bookmarks.map((b) => b.toJson()).toList(growable: false),
      'quotes': quotes.map((q) => q.toJson()).toList(growable: false),
      'wishlistItems':
          wishlistItems.map((i) => i.toJson()).toList(growable: false),
      'wishlistFolders':
          wishlistFolders.map((f) => f.toJson()).toList(growable: false),
      if (deletedShelves.isNotEmpty) 'deletedShelves': deletedShelves,
      if (deletedBookmarks.isNotEmpty) 'deletedBookmarks': deletedBookmarks,
      if (deletedQuotes.isNotEmpty) 'deletedQuotes': deletedQuotes,
      if (deletedWishlistFolders.isNotEmpty)
        'deletedWishlistFolders': deletedWishlistFolders,
      if (deletedWishlistItems.isNotEmpty)
        'deletedWishlistItems': deletedWishlistItems,
      if (settings != null) 'settings': settings!.toJson(),
    };
  }

  factory CloudSyncData.fromJson(Map<String, dynamic> json) {
    return CloudSyncData.fromFirestoreDocs(
      booksDoc: json,
      shelvesDoc: json,
      annotationsDoc: json,
      wishlistAndSettingsDoc: json,
    );
  }

  factory CloudSyncData.fromFirestoreDocs({
    Map<String, dynamic>? booksDoc,
    Map<String, dynamic>? shelvesDoc,
    Map<String, dynamic>? annotationsDoc,
    Map<String, dynamic>? wishlistAndSettingsDoc,
  }) {
    final books = <String, CloudBookEntry>{};
    final rawBooks = booksDoc?['books'];
    if (rawBooks is Map) {
      for (final entry in rawBooks.entries) {
        final key = entry.key.toString().trim();
        final value = entry.value;
        if (key.isEmpty || value is! Map) continue;
        final parsed = CloudBookEntry.fromJson(
          Map<String, dynamic>.from(value),
        );
        final fp = parsed.fingerprint.isNotEmpty ? parsed.fingerprint : key;
        books[fp] = CloudBookEntry(
          fingerprint: fp,
          title: parsed.title,
          pageCount: parsed.pageCount,
          currentPage: parsed.currentPage,
          chapterProgress: parsed.chapterProgress,
          lastReadAt: parsed.lastReadAt,
          author: parsed.author,
          synopsis: parsed.synopsis,
          genre: parsed.genre,
          series: parsed.series,
          seriesIndex: parsed.seriesIndex,
          publishedYear: parsed.publishedYear,
          rating: parsed.rating,
          ratingsCount: parsed.ratingsCount,
          isFavorite: parsed.isFavorite,
          isRead: parsed.isRead,
          finishedAt: parsed.finishedAt,
          isHidden: parsed.isHidden,
          shelfNames: parsed.shelfNames,
          updatedAt: parsed.updatedAt,
        );
      }
    }

    final shelves = <CloudShelfEntry>[];
    final rawShelves = shelvesDoc?['shelves'];
    if (rawShelves is List) {
      for (final item in rawShelves) {
        if (item is! Map) continue;
        final parsed = CloudShelfEntry.fromJson(
          Map<String, dynamic>.from(item),
        );
        if (parsed.name.isNotEmpty) {
          shelves.add(parsed);
        }
      }
    }

    final bookmarks = <CloudBookmarkEntry>[];
    final rawBookmarks = annotationsDoc?['bookmarks'];
    if (rawBookmarks is List) {
      for (final item in rawBookmarks) {
        if (item is! Map) continue;
        final parsed = CloudBookmarkEntry.fromJson(
          Map<String, dynamic>.from(item),
        );
        if (parsed.bookFingerprint.isNotEmpty) {
          bookmarks.add(parsed);
        }
      }
    }

    final quotes = <CloudQuoteEntry>[];
    final rawQuotes = annotationsDoc?['quotes'];
    if (rawQuotes is List) {
      for (final item in rawQuotes) {
        if (item is! Map) continue;
        final parsed = CloudQuoteEntry.fromJson(
          Map<String, dynamic>.from(item),
        );
        if (parsed.bookFingerprint.isNotEmpty &&
            parsed.quoteText.isNotEmpty) {
          quotes.add(parsed);
        }
      }
    }

    final wishlistFolders = <CloudWishlistFolderEntry>[];
    final rawFolders = wishlistAndSettingsDoc?['wishlistFolders'];
    if (rawFolders is List) {
      for (final item in rawFolders) {
        if (item is! Map) continue;
        final parsed = CloudWishlistFolderEntry.fromJson(
          Map<String, dynamic>.from(item),
        );
        if (parsed.name.isNotEmpty) {
          wishlistFolders.add(parsed);
        }
      }
    }

    final wishlistItems = <CloudWishlistItemEntry>[];
    final rawItems = wishlistAndSettingsDoc?['wishlistItems'];
    if (rawItems is List) {
      for (final item in rawItems) {
        if (item is! Map) continue;
        final parsed = CloudWishlistItemEntry.fromJson(
          Map<String, dynamic>.from(item),
        );
        if (parsed.title.isNotEmpty) {
          wishlistItems.add(parsed);
        }
      }
    }

    CloudSettingsPayload? settings;
    final rawSettings = wishlistAndSettingsDoc?['settings'];
    if (rawSettings is Map) {
      settings = CloudSettingsPayload.fromJson(
        Map<String, dynamic>.from(rawSettings),
      );
    }

    var maxUpdatedAt = 0;
    for (final doc in <Map<String, dynamic>?>[
      booksDoc,
      shelvesDoc,
      annotationsDoc,
      wishlistAndSettingsDoc,
    ]) {
      final ts = (doc?['updatedAt'] as num?)?.toInt() ?? 0;
      if (ts > maxUpdatedAt) maxUpdatedAt = ts;
    }

    return CloudSyncData(
      schemaVersion:
          (booksDoc?['schemaVersion'] as num?)?.toInt() ?? currentSchemaVersion,
      updatedAt: maxUpdatedAt,
      books: books,
      shelves: shelves,
      bookmarks: bookmarks,
      quotes: quotes,
      wishlistItems: wishlistItems,
      wishlistFolders: wishlistFolders,
      deletedShelves: _parseTombstones(shelvesDoc?['deletedShelves']),
      deletedBookmarks: _parseTombstones(annotationsDoc?['deletedBookmarks']),
      deletedQuotes: _parseTombstones(annotationsDoc?['deletedQuotes']),
      deletedWishlistFolders: _parseTombstones(
        wishlistAndSettingsDoc?['deletedWishlistFolders'],
      ),
      deletedWishlistItems: _parseTombstones(
        wishlistAndSettingsDoc?['deletedWishlistItems'],
      ),
      settings: settings,
    );
  }

  static Map<String, int> _parseTombstones(dynamic raw) {
    if (raw is! Map) return const <String, int>{};
    final result = <String, int>{};
    for (final entry in raw.entries) {
      final key = entry.key.toString().trim();
      final ts = (entry.value as num?)?.toInt() ?? 0;
      if (key.isNotEmpty && ts > 0) {
        result[key] = ts;
      }
    }
    return result;
  }
}
