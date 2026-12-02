/// Representa um livro salvo na lista de desejos ("Quero ler").
class WishlistItem {
  const WishlistItem({
    this.id,
    required this.title,
    this.author,
    this.synopsis,
    this.genre,
    this.publishedYear,
    this.rating,
    this.ratingsCount,
    this.coverUrl,
    this.localCoverPath,
    required this.source,
    this.isFavorite = false,
    required this.addedAt,
  });

  final int? id;
  final String title;
  final String? author;
  final String? synopsis;
  final String? genre;
  final int? publishedYear;
  final double? rating;
  final int? ratingsCount;
  final String? coverUrl;
  final String? localCoverPath;
  final String source;
  final bool isFavorite;
  final int addedAt;

  WishlistItem copyWith({
    int? id,
    String? title,
    String? author,
    String? synopsis,
    String? genre,
    int? publishedYear,
    double? rating,
    int? ratingsCount,
    String? coverUrl,
    String? localCoverPath,
    bool clearLocalCoverPath = false,
    String? source,
    bool? isFavorite,
    int? addedAt,
  }) {
    return WishlistItem(
      id: id ?? this.id,
      title: title ?? this.title,
      author: author ?? this.author,
      synopsis: synopsis ?? this.synopsis,
      genre: genre ?? this.genre,
      publishedYear: publishedYear ?? this.publishedYear,
      rating: rating ?? this.rating,
      ratingsCount: ratingsCount ?? this.ratingsCount,
      coverUrl: coverUrl ?? this.coverUrl,
      localCoverPath: clearLocalCoverPath
          ? null
          : (localCoverPath ?? this.localCoverPath),
      source: source ?? this.source,
      isFavorite: isFavorite ?? this.isFavorite,
      addedAt: addedAt ?? this.addedAt,
    );
  }

  Map<String, Object?> toMap() {
    return <String, Object?>{
      if (id != null) 'id': id,
      'title': title,
      'author': author,
      'synopsis': synopsis,
      'genre': genre,
      'published_year': publishedYear,
      'rating': rating,
      'ratings_count': ratingsCount,
      'cover_url': coverUrl,
      'local_cover_path': localCoverPath,
      'source': source,
      'is_favorite': isFavorite ? 1 : 0,
      'added_at': addedAt,
    };
  }

  factory WishlistItem.fromMap(Map<String, Object?> map) {
    return WishlistItem(
      id: (map['id'] as num?)?.toInt(),
      title: map['title'] as String,
      author: map['author'] as String?,
      synopsis: map['synopsis'] as String?,
      genre: map['genre'] as String?,
      publishedYear: (map['published_year'] as num?)?.toInt(),
      rating: (map['rating'] as num?)?.toDouble(),
      ratingsCount: (map['ratings_count'] as num?)?.toInt(),
      coverUrl: map['cover_url'] as String?,
      localCoverPath: map['local_cover_path'] as String?,
      source: (map['source'] as String?) ?? 'Catálogo online',
      isFavorite: ((map['is_favorite'] as num?)?.toInt() ?? 0) == 1,
      addedAt: (map['added_at'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Pasta personalizada para organizar livros na lista de desejos.
class WishlistFolder {
  const WishlistFolder({
    required this.id,
    required this.name,
    required this.createdAt,
    this.coverPath,
  });

  final int id;
  final String name;
  final int createdAt;
  final String? coverPath;

  WishlistFolder copyWith({
    int? id,
    String? name,
    int? createdAt,
    String? coverPath,
    bool clearCoverPath = false,
  }) {
    return WishlistFolder(
      id: id ?? this.id,
      name: name ?? this.name,
      createdAt: createdAt ?? this.createdAt,
      coverPath: clearCoverPath ? null : (coverPath ?? this.coverPath),
    );
  }

  Map<String, Object?> toMap() {
    return <String, Object?>{
      'id': id,
      'name': name,
      'created_at': createdAt,
      'cover_path': coverPath,
    };
  }

  factory WishlistFolder.fromMap(Map<String, Object?> map) {
    return WishlistFolder(
      id: (map['id'] as num).toInt(),
      name: map['name'] as String,
      createdAt: (map['created_at'] as num?)?.toInt() ?? 0,
      coverPath: map['cover_path'] as String?,
    );
  }
}
