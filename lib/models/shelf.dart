/// Representa uma prateleira/lista criada pelo usuário para organizar livros e PDFs.
class Shelf {
  const Shelf({
    required this.id,
    required this.name,
    required this.createdAt,
    this.coverPath,
  });

  final int id;
  final String name;
  final int createdAt;
  final String? coverPath;

  Shelf copyWith({
    int? id,
    String? name,
    int? createdAt,
    String? coverPath,
    bool clearCoverPath = false,
  }) {
    return Shelf(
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

  factory Shelf.fromMap(Map<String, Object?> map) {
    return Shelf(
      id: (map['id'] as num).toInt(),
      name: map['name'] as String,
      createdAt: (map['created_at'] as num?)?.toInt() ?? 0,
      coverPath: map['cover_path'] as String?,
    );
  }
}
