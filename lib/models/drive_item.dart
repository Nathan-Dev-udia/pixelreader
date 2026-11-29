/// Item (pasta ou arquivo PDF/EPUB) listado no Google Drive do usuário.
class DriveItem {
  const DriveItem({
    required this.id,
    required this.name,
    required this.mimeType,
    this.size = 0,
    this.modifiedTime = 0,
    this.parentId,
  });

  static const String folderMimeType = 'application/vnd.google-apps.folder';

  final String id;
  final String name;
  final String mimeType;
  final int size;
  final int modifiedTime;
  final String? parentId;

  bool get isFolder => mimeType == folderMimeType;

  bool get isPdf =>
      mimeType == 'application/pdf' || name.toLowerCase().endsWith('.pdf');

  bool get isEpub =>
      mimeType == 'application/epub+zip' ||
      name.toLowerCase().endsWith('.epub');

  bool get isSupportedBook => !isFolder && (isPdf || isEpub);

  String get formatLabel => isEpub ? 'EPUB' : 'PDF';

  String get extension => isEpub ? '.epub' : '.pdf';

  /// Nome limpo sem extensão `.pdf` ou `.epub`.
  String get displayTitle {
    final trimmed = name.trim();
    final lower = trimmed.toLowerCase();
    if (lower.endsWith('.pdf') && trimmed.length > 4) {
      return trimmed.substring(0, trimmed.length - 4);
    }
    if (lower.endsWith('.epub') && trimmed.length > 5) {
      return trimmed.substring(0, trimmed.length - 5);
    }
    return trimmed;
  }

  /// Tamanho formatado de forma legível (B, KB, MB, GB).
  String get formattedSize {
    if (size <= 0) return 'Tamanho desconhecido';
    if (size < 1024) return '$size B';
    final kb = size / 1024;
    if (kb < 1024) return '${kb.toStringAsFixed(0)} KB';
    final mb = kb / 1024;
    if (mb < 1024) return '${mb.toStringAsFixed(1)} MB';
    final gb = mb / 1024;
    return '${gb.toStringAsFixed(2)} GB';
  }

  factory DriveItem.fromApiJson(Map<String, dynamic> json) {
    final rawSize = json['size'];
    final parsedSize = switch (rawSize) {
      int value => value,
      String value => int.tryParse(value) ?? 0,
      num value => value.toInt(),
      _ => 0,
    };

    final rawModified = json['modifiedTime'] as String?;
    final parsedModified = rawModified != null
        ? (DateTime.tryParse(rawModified)?.millisecondsSinceEpoch ?? 0)
        : 0;

    final rawParents = json['parents'];
    String? firstParent;
    if (rawParents is List && rawParents.isNotEmpty) {
      final candidate = rawParents.first;
      if (candidate is String && candidate.isNotEmpty) {
        firstParent = candidate;
      }
    }

    return DriveItem(
      id: (json['id'] as String? ?? '').trim(),
      name: (json['name'] as String? ?? '').trim(),
      mimeType: (json['mimeType'] as String? ?? '').trim(),
      size: parsedSize,
      modifiedTime: parsedModified,
      parentId: firstParent,
    );
  }
}

/// Metadados e progresso de leitura sincronizados no `appDataFolder` do Drive.
class DriveBookSyncEntry {
  const DriveBookSyncEntry({
    required this.fileId,
    required this.fileName,
    required this.title,
    this.author,
    this.synopsis,
    this.genre,
    this.publishedYear,
    this.rating,
    this.ratingsCount,
    this.coverUrl,
    this.currentPage = 1,
    this.pageCount = 0,
    this.chapterProgress = 0.0,
    this.lastReadAt,
    this.isFavorite = false,
    required this.updatedAt,
  });

  final String fileId;
  final String fileName;
  final String title;
  final String? author;
  final String? synopsis;
  final String? genre;
  final int? publishedYear;
  final double? rating;
  final int? ratingsCount;
  final String? coverUrl;
  final int currentPage;
  final int pageCount;
  final double chapterProgress;
  final int? lastReadAt;
  final bool isFavorite;
  final int updatedAt;

  bool get hasMetadata =>
      (author != null && author!.isNotEmpty) ||
      (synopsis != null && synopsis!.isNotEmpty) ||
      (genre != null && genre!.isNotEmpty) ||
      publishedYear != null ||
      rating != null ||
      (coverUrl != null && coverUrl!.isNotEmpty);

  double get progress {
    if (pageCount <= 0) return 0.0;
    if (pageCount == 1) return lastReadAt != null ? 1.0 : 0.0;
    final clamped = currentPage.clamp(1, pageCount);
    return ((clamped - 1) / (pageCount - 1)).clamp(0.0, 1.0);
  }

  int get progressPercent => (progress * 100).round();

  DriveBookSyncEntry copyWith({
    String? fileId,
    String? fileName,
    String? title,
    String? author,
    String? synopsis,
    String? genre,
    int? publishedYear,
    double? rating,
    int? ratingsCount,
    String? coverUrl,
    bool clearMetadata = false,
    bool clearCoverUrl = false,
    int? currentPage,
    int? pageCount,
    double? chapterProgress,
    int? lastReadAt,
    bool? isFavorite,
    int? updatedAt,
  }) {
    return DriveBookSyncEntry(
      fileId: fileId ?? this.fileId,
      fileName: fileName ?? this.fileName,
      title: title ?? this.title,
      author: clearMetadata ? null : (author ?? this.author),
      synopsis: clearMetadata ? null : (synopsis ?? this.synopsis),
      genre: clearMetadata ? null : (genre ?? this.genre),
      publishedYear:
          clearMetadata ? null : (publishedYear ?? this.publishedYear),
      rating: clearMetadata ? null : (rating ?? this.rating),
      ratingsCount: clearMetadata ? null : (ratingsCount ?? this.ratingsCount),
      coverUrl: (clearMetadata || clearCoverUrl)
          ? null
          : (coverUrl ?? this.coverUrl),
      currentPage: currentPage ?? this.currentPage,
      pageCount: pageCount ?? this.pageCount,
      chapterProgress: chapterProgress ?? this.chapterProgress,
      lastReadAt: lastReadAt ?? this.lastReadAt,
      isFavorite: isFavorite ?? this.isFavorite,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  /// Une dois snapshots preservando o mais recente e preenchendo lacunas em empate.
  DriveBookSyncEntry mergeWith(DriveBookSyncEntry other) {
    if (other.updatedAt > updatedAt) {
      return other.copyWith(
        author: other.author ?? author,
        synopsis: other.synopsis ?? synopsis,
        genre: other.genre ?? genre,
        publishedYear: other.publishedYear ?? publishedYear,
        rating: other.rating ?? rating,
        ratingsCount: other.ratingsCount ?? ratingsCount,
        coverUrl: other.coverUrl ?? coverUrl,
      );
    }
    if (updatedAt > other.updatedAt) {
      return copyWith(
        author: author ?? other.author,
        synopsis: synopsis ?? other.synopsis,
        genre: genre ?? other.genre,
        publishedYear: publishedYear ?? other.publishedYear,
        rating: rating ?? other.rating,
        ratingsCount: ratingsCount ?? other.ratingsCount,
        coverUrl: coverUrl ?? other.coverUrl,
      );
    }
    return copyWith(
      author: author ?? other.author,
      synopsis: synopsis ?? other.synopsis,
      genre: genre ?? other.genre,
      publishedYear: publishedYear ?? other.publishedYear,
      rating: rating ?? other.rating,
      ratingsCount: ratingsCount ?? other.ratingsCount,
      coverUrl: coverUrl ?? other.coverUrl,
      currentPage: currentPage >= other.currentPage
          ? currentPage
          : other.currentPage,
      pageCount: pageCount > 0 ? pageCount : other.pageCount,
      chapterProgress: chapterProgress >= other.chapterProgress
          ? chapterProgress
          : other.chapterProgress,
      lastReadAt: (lastReadAt ?? 0) >= (other.lastReadAt ?? 0)
          ? lastReadAt
          : other.lastReadAt,
      isFavorite: isFavorite || other.isFavorite,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'fileId': fileId,
    'fileName': fileName,
    'title': title,
    'author': author,
    'synopsis': synopsis,
    'genre': genre,
    'publishedYear': publishedYear,
    'rating': rating,
    'ratingsCount': ratingsCount,
    'coverUrl': coverUrl,
    'currentPage': currentPage,
    'pageCount': pageCount,
    'chapterProgress': chapterProgress,
    'lastReadAt': lastReadAt,
    'isFavorite': isFavorite,
    'updatedAt': updatedAt,
  };

  factory DriveBookSyncEntry.fromJson(Map<String, dynamic> json) {
    return DriveBookSyncEntry(
      fileId: (json['fileId'] as String? ?? '').trim(),
      fileName: (json['fileName'] as String? ?? '').trim(),
      title: (json['title'] as String? ?? '').trim(),
      author: json['author'] as String?,
      synopsis: json['synopsis'] as String?,
      genre: json['genre'] as String?,
      publishedYear: (json['publishedYear'] as num?)?.toInt(),
      rating: (json['rating'] as num?)?.toDouble(),
      ratingsCount: (json['ratingsCount'] as num?)?.toInt(),
      coverUrl: json['coverUrl'] as String?,
      currentPage: (json['currentPage'] as num?)?.toInt() ?? 1,
      pageCount: (json['pageCount'] as num?)?.toInt() ?? 0,
      chapterProgress: (json['chapterProgress'] as num?)?.toDouble() ?? 0.0,
      lastReadAt: (json['lastReadAt'] as num?)?.toInt(),
      isFavorite: json['isFavorite'] as bool? ?? false,
      updatedAt: (json['updatedAt'] as num?)?.toInt() ?? 0,
    );
  }
}
