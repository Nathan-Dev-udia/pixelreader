/// Cores disponíveis para destaque/citação de trechos no leitor.
enum HighlightColor {
  yellow('yellow', 'Amarelo', 0xFFFFEB3B),
  green('green', 'Verde', 0xFF81C784),
  blue('blue', 'Azul', 0xFF64B5F6),
  pink('pink', 'Rosa', 0xFFF48FB1);

  const HighlightColor(this.storageKey, this.label, this.colorValue);

  final String storageKey;
  final String label;
  final int colorValue;

  static HighlightColor fromKey(String? key) {
    return HighlightColor.values.firstWhere(
      (color) => color.storageKey == key,
      orElse: () => HighlightColor.yellow,
    );
  }
}

/// Marcador de página ou capítulo salvo pelo usuário em um livro.
class BookBookmark {
  const BookBookmark({
    this.id,
    required this.bookPath,
    this.bookFingerprint,
    required this.pageNumber,
    this.chapterProgress = 0.0,
    required this.label,
    required this.createdAt,
  });

  final int? id;
  final String bookPath;
  final String? bookFingerprint;
  final int pageNumber;
  final double chapterProgress;
  final String label;
  final int createdAt;

  BookBookmark copyWith({
    int? id,
    String? bookPath,
    String? bookFingerprint,
    int? pageNumber,
    double? chapterProgress,
    String? label,
    int? createdAt,
  }) {
    return BookBookmark(
      id: id ?? this.id,
      bookPath: bookPath ?? this.bookPath,
      bookFingerprint: bookFingerprint ?? this.bookFingerprint,
      pageNumber: pageNumber ?? this.pageNumber,
      chapterProgress: chapterProgress ?? this.chapterProgress,
      label: label ?? this.label,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, Object?> toMap() {
    return <String, Object?>{
      if (id != null) 'id': id,
      'book_path': bookPath,
      'book_fingerprint': bookFingerprint,
      'page_number': pageNumber,
      'chapter_progress': chapterProgress,
      'label': label,
      'created_at': createdAt,
    };
  }

  factory BookBookmark.fromMap(Map<String, Object?> map) {
    return BookBookmark(
      id: map['id'] as int?,
      bookPath: map['book_path'] as String,
      bookFingerprint: map['book_fingerprint'] as String?,
      pageNumber: (map['page_number'] as num).toInt(),
      chapterProgress: (map['chapter_progress'] as num?)?.toDouble() ?? 0.0,
      label: (map['label'] as String? ?? '').trim(),
      createdAt: (map['created_at'] as num).toInt(),
    );
  }
}

/// Trecho destacado / citação com cor e nota opcional em um livro.
class BookQuote {
  const BookQuote({
    this.id,
    required this.bookPath,
    this.bookFingerprint,
    required this.pageNumber,
    this.chapterProgress = 0.0,
    required this.quoteText,
    this.note,
    this.color = HighlightColor.yellow,
    required this.createdAt,
  });

  final int? id;
  final String bookPath;
  final String? bookFingerprint;
  final int pageNumber;
  final double chapterProgress;
  final String quoteText;
  final String? note;
  final HighlightColor color;
  final int createdAt;

  BookQuote copyWith({
    int? id,
    String? bookPath,
    String? bookFingerprint,
    int? pageNumber,
    double? chapterProgress,
    String? quoteText,
    String? note,
    bool clearNote = false,
    HighlightColor? color,
    int? createdAt,
  }) {
    return BookQuote(
      id: id ?? this.id,
      bookPath: bookPath ?? this.bookPath,
      bookFingerprint: bookFingerprint ?? this.bookFingerprint,
      pageNumber: pageNumber ?? this.pageNumber,
      chapterProgress: chapterProgress ?? this.chapterProgress,
      quoteText: quoteText ?? this.quoteText,
      note: clearNote ? null : (note ?? this.note),
      color: color ?? this.color,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, Object?> toMap() {
    return <String, Object?>{
      if (id != null) 'id': id,
      'book_path': bookPath,
      'book_fingerprint': bookFingerprint,
      'page_number': pageNumber,
      'chapter_progress': chapterProgress,
      'quote_text': quoteText,
      'note': note,
      'color': color.storageKey,
      'created_at': createdAt,
    };
  }

  factory BookQuote.fromMap(Map<String, Object?> map) {
    final rawNote = (map['note'] as String?)?.trim();
    return BookQuote(
      id: map['id'] as int?,
      bookPath: map['book_path'] as String,
      bookFingerprint: map['book_fingerprint'] as String?,
      pageNumber: (map['page_number'] as num).toInt(),
      chapterProgress: (map['chapter_progress'] as num?)?.toDouble() ?? 0.0,
      quoteText: (map['quote_text'] as String? ?? '').trim(),
      note: (rawNote == null || rawNote.isEmpty) ? null : rawNote,
      color: HighlightColor.fromKey(map['color'] as String?),
      createdAt: (map['created_at'] as num).toInt(),
    );
  }
}
