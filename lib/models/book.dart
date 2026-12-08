import '../core/services/saf_storage_service.dart';

/// Formatos de livro/documento suportados na biblioteca.
enum BookFormat {
  pdf,
  epub,
}

/// Representa um livro/documento indexado na biblioteca local.
class Book {
  const Book({
    this.id,
    required this.path,
    required this.title,
    required this.folderPath,
    required this.fileSize,
    required this.modifiedAt,
    this.pageCount = 0,
    this.currentPage = 1,
    this.chapterProgress = 0.0,
    this.lastReadAt,
    this.coverPath,
    this.customCoverPath,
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
    this.fingerprint,
  });

  final int? id;
  final String path;
  final String title;
  final String folderPath;
  final int fileSize;
  final int modifiedAt;
  final int pageCount;
  final int currentPage;
  final double chapterProgress;
  final int? lastReadAt;
  final String? coverPath;
  final String? customCoverPath;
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
  final String? fingerprint;

  /// Nome da série formatado com o número do livro quando disponível.
  String? get formattedSeries {
    final trimmed = series?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    if (seriesIndex == null) return trimmed;
    final idx = seriesIndex!;
    final numLabel = idx == idx.roundToDouble()
        ? idx.toInt().toString()
        : idx.toString();
    return '$trimmed • Livro $numLabel';
  }

  /// Indica se o livro possui metadados ou capa alternativa salvos.
  bool get hasCustomMetadata {
    return (author != null && author!.isNotEmpty) ||
        (synopsis != null && synopsis!.isNotEmpty) ||
        (genre != null && genre!.isNotEmpty) ||
        (series != null && series!.isNotEmpty) ||
        seriesIndex != null ||
        publishedYear != null ||
        rating != null ||
        (customCoverPath != null && customCoverPath!.isNotEmpty);
  }

  /// Caminho da capa priorizando a capa alternativa escolhida pelo usuário.
  String? get effectiveCoverPath {
    if (customCoverPath != null && customCoverPath!.isNotEmpty) {
      return customCoverPath;
    }
    return coverPath;
  }

  /// Formato detectado pela extensão do arquivo.
  BookFormat get format {
    return SafStorageService.isEpubPath(path)
        ? BookFormat.epub
        : BookFormat.pdf;
  }

  /// Rótulo curto do formato para exibição na interface.
  String get formatLabel => format == BookFormat.epub ? 'EPUB' : 'PDF';

  /// Retorna o progresso de leitura entre 0.0 e 1.0.
  double get progress {
    if (pageCount <= 0) return 0.0;
    if (pageCount == 1) return lastReadAt != null ? 1.0 : 0.0;
    final clamped = currentPage.clamp(1, pageCount);
    return ((clamped - 1) / (pageCount - 1)).clamp(0.0, 1.0);
  }

  /// Porcentagem inteira de leitura (0 a 100).
  int get progressPercent => (progress * 100).round();

  /// Indica se o usuário já abriu este documento ao menos uma vez.
  bool get hasStarted => lastReadAt != null;

  /// Nome curto da pasta pai para exibição na UI.
  String get folderName {
    final normalized = folderPath.replaceAll('\\', '/');
    final parts = normalized.split('/').where((part) => part.isNotEmpty).toList();
    return parts.isEmpty ? folderPath : parts.last;
  }

  /// Tamanho formatado de forma legível (B, KB, MB, GB).
  String get formattedSize {
    if (fileSize < 1024) return '$fileSize B';
    final kb = fileSize / 1024;
    if (kb < 1024) return '${kb.toStringAsFixed(0)} KB';
    final mb = kb / 1024;
    if (mb < 1024) return '${mb.toStringAsFixed(1)} MB';
    final gb = mb / 1024;
    return '${gb.toStringAsFixed(2)} GB';
  }

  Book copyWith({
    int? id,
    String? path,
    String? title,
    String? folderPath,
    int? fileSize,
    int? modifiedAt,
    int? pageCount,
    int? currentPage,
    double? chapterProgress,
    int? lastReadAt,
    bool clearLastReadAt = false,
    String? coverPath,
    bool clearCoverPath = false,
    String? customCoverPath,
    bool clearCustomCoverPath = false,
    String? author,
    String? synopsis,
    String? genre,
    String? series,
    double? seriesIndex,
    bool clearSeries = false,
    int? publishedYear,
    double? rating,
    int? ratingsCount,
    bool clearMetadata = false,
    bool? isFavorite,
    bool? isRead,
    int? finishedAt,
    bool clearFinishedAt = false,
    bool? isHidden,
    String? fingerprint,
  }) {
    return Book(
      id: id ?? this.id,
      path: path ?? this.path,
      title: title ?? this.title,
      folderPath: folderPath ?? this.folderPath,
      fileSize: fileSize ?? this.fileSize,
      modifiedAt: modifiedAt ?? this.modifiedAt,
      pageCount: pageCount ?? this.pageCount,
      currentPage: currentPage ?? this.currentPage,
      chapterProgress: chapterProgress ?? this.chapterProgress,
      lastReadAt: clearLastReadAt ? null : (lastReadAt ?? this.lastReadAt),
      coverPath: clearCoverPath ? null : (coverPath ?? this.coverPath),
      customCoverPath: (clearCustomCoverPath || clearMetadata)
          ? null
          : (customCoverPath ?? this.customCoverPath),
      author: clearMetadata ? null : (author ?? this.author),
      synopsis: clearMetadata ? null : (synopsis ?? this.synopsis),
      genre: clearMetadata ? null : (genre ?? this.genre),
      series: (clearMetadata || clearSeries) ? null : (series ?? this.series),
      seriesIndex: (clearMetadata || clearSeries)
          ? null
          : (seriesIndex ?? this.seriesIndex),
      publishedYear:
          clearMetadata ? null : (publishedYear ?? this.publishedYear),
      rating: clearMetadata ? null : (rating ?? this.rating),
      ratingsCount: clearMetadata ? null : (ratingsCount ?? this.ratingsCount),
      isFavorite: isFavorite ?? this.isFavorite,
      isRead: isRead ?? this.isRead,
      finishedAt: clearFinishedAt ? null : (finishedAt ?? this.finishedAt),
      isHidden: isHidden ?? this.isHidden,
      fingerprint: fingerprint ?? this.fingerprint,
    );
  }

  Map<String, Object?> toMap() {
    return <String, Object?>{
      if (id != null) 'id': id,
      'path': path,
      'title': title,
      'folder_path': folderPath,
      'file_size': fileSize,
      'modified_at': modifiedAt,
      'page_count': pageCount,
      'current_page': currentPage,
      'chapter_progress': chapterProgress,
      'last_read_at': lastReadAt,
      'cover_path': coverPath,
      'custom_cover_path': customCoverPath,
      'author': author,
      'synopsis': synopsis,
      'genre': genre,
      'series': series,
      'series_index': seriesIndex,
      'published_year': publishedYear,
      'rating': rating,
      'ratings_count': ratingsCount,
      'is_favorite': isFavorite ? 1 : 0,
      'is_read': isRead ? 1 : 0,
      'finished_at': finishedAt,
      'is_hidden': isHidden ? 1 : 0,
      'file_fingerprint': fingerprint,
    };
  }

  factory Book.fromMap(Map<String, Object?> map) {
    return Book(
      id: map['id'] as int?,
      path: map['path'] as String,
      title: map['title'] as String,
      folderPath: map['folder_path'] as String,
      fileSize: (map['file_size'] as num).toInt(),
      modifiedAt: (map['modified_at'] as num).toInt(),
      pageCount: (map['page_count'] as num?)?.toInt() ?? 0,
      currentPage: (map['current_page'] as num?)?.toInt() ?? 1,
      chapterProgress: (map['chapter_progress'] as num?)?.toDouble() ?? 0.0,
      lastReadAt: (map['last_read_at'] as num?)?.toInt(),
      coverPath: map['cover_path'] as String?,
      customCoverPath: map['custom_cover_path'] as String?,
      author: map['author'] as String?,
      synopsis: map['synopsis'] as String?,
      genre: map['genre'] as String?,
      series: map['series'] as String?,
      seriesIndex: (map['series_index'] as num?)?.toDouble(),
      publishedYear: (map['published_year'] as num?)?.toInt(),
      rating: (map['rating'] as num?)?.toDouble(),
      ratingsCount: (map['ratings_count'] as num?)?.toInt(),
      isFavorite: ((map['is_favorite'] as num?)?.toInt() ?? 0) == 1,
      isRead: ((map['is_read'] as num?)?.toInt() ?? 0) == 1,
      finishedAt: (map['finished_at'] as num?)?.toInt(),
      isHidden: ((map['is_hidden'] as num?)?.toInt() ?? 0) == 1,
      fingerprint: map['file_fingerprint'] as String?,
    );
  }
}
