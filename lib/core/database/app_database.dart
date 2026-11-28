import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../models/book.dart';
import '../services/storage_scanner.dart';

/// Banco de dados SQLite local para indexação da biblioteca e progresso de leitura.
class AppDatabase {
  AppDatabase._();

  static final AppDatabase instance = AppDatabase._();

  static const _dbName = 'pixelreader.db';
  static const _dbVersion = 3;
  static const _booksTable = 'books';

  Database? _database;

  Future<Database> get database async {
    if (_database != null) return _database!;
    final dbDir = await getDatabasesPath();
    final dbPath = p.join(dbDir, _dbName);
    _database = await openDatabase(
      dbPath,
      version: _dbVersion,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE $_booksTable (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            path TEXT NOT NULL UNIQUE,
            title TEXT NOT NULL,
            folder_path TEXT NOT NULL,
            file_size INTEGER NOT NULL,
            modified_at INTEGER NOT NULL,
            page_count INTEGER NOT NULL DEFAULT 0,
            current_page INTEGER NOT NULL DEFAULT 1,
            chapter_progress REAL NOT NULL DEFAULT 0.0,
            last_read_at INTEGER,
            cover_path TEXT,
            custom_cover_path TEXT,
            author TEXT,
            synopsis TEXT,
            published_year INTEGER,
            rating REAL,
            ratings_count INTEGER,
            is_favorite INTEGER NOT NULL DEFAULT 0
          )
        ''');
        await db.execute(
          'CREATE INDEX idx_books_last_read ON $_booksTable (last_read_at DESC)',
        );
        await db.execute(
          'CREATE INDEX idx_books_title ON $_booksTable (title COLLATE NOCASE)',
        );
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute(
            'ALTER TABLE $_booksTable ADD COLUMN chapter_progress REAL NOT NULL DEFAULT 0.0',
          );
        }
        if (oldVersion < 3) {
          await db.execute(
            'ALTER TABLE $_booksTable ADD COLUMN custom_cover_path TEXT',
          );
          await db.execute('ALTER TABLE $_booksTable ADD COLUMN author TEXT');
          await db.execute(
            'ALTER TABLE $_booksTable ADD COLUMN synopsis TEXT',
          );
          await db.execute(
            'ALTER TABLE $_booksTable ADD COLUMN published_year INTEGER',
          );
          await db.execute('ALTER TABLE $_booksTable ADD COLUMN rating REAL');
          await db.execute(
            'ALTER TABLE $_booksTable ADD COLUMN ratings_count INTEGER',
          );
        }
      },
    );
    return _database!;
  }

  Future<List<Book>> getAllBooks() async {
    final db = await database;
    final rows = await db.query(
      _booksTable,
      orderBy: 'CASE WHEN last_read_at IS NULL THEN 1 ELSE 0 END, '
          'last_read_at DESC, title COLLATE NOCASE ASC',
    );
    return rows.map(Book.fromMap).toList(growable: false);
  }

  /// Sincroniza os arquivos encontrados em uma única transação, preservando
  /// progresso de leitura, capas e favoritos de documentos já catalogados.
  Future<void> syncScannedFiles({
    required List<ScannedPdf> scannedFiles,
    required List<String> activeRoots,
    required bool scannedAllStorage,
  }) async {
    final db = await database;

    await db.transaction((txn) async {
      final existingRows = await txn.query(
        _booksTable,
        columns: <String>['id', 'path', 'folder_path'],
      );
      final existingPaths = <String>{};
      final pathsToRemove = <String>[];
      final scannedPathSet = scannedFiles.map((file) => file.path).toSet();

      for (final row in existingRows) {
        final existingPath = row['path'] as String;
        existingPaths.add(existingPath);

        if (!scannedPathSet.contains(existingPath)) {
          if (scannedAllStorage || _belongsToAnyRoot(existingPath, activeRoots)) {
            pathsToRemove.add(existingPath);
          } else if (activeRoots.isEmpty) {
            pathsToRemove.add(existingPath);
          }
        } else if (!scannedAllStorage && activeRoots.isNotEmpty) {
          if (!_belongsToAnyRoot(existingPath, activeRoots)) {
            pathsToRemove.add(existingPath);
          }
        }
      }

      if (!scannedAllStorage && activeRoots.isNotEmpty) {
        for (final row in existingRows) {
          final existingPath = row['path'] as String;
          if (!_belongsToAnyRoot(existingPath, activeRoots) &&
              !pathsToRemove.contains(existingPath)) {
            pathsToRemove.add(existingPath);
          }
        }
      }

      final batch = txn.batch();

      for (final path in pathsToRemove) {
        batch.delete(
          _booksTable,
          where: 'path = ?',
          whereArgs: <Object?>[path],
        );
      }

      for (final file in scannedFiles) {
        if (existingPaths.contains(file.path)) {
          batch.update(
            _booksTable,
            <String, Object?>{
              'folder_path': file.folderPath,
              'file_size': file.fileSize,
              'modified_at': file.modifiedAt,
            },
            where: 'path = ?',
            whereArgs: <Object?>[file.path],
          );
        } else {
          batch.insert(
            _booksTable,
            <String, Object?>{
              'path': file.path,
              'title': file.title,
              'folder_path': file.folderPath,
              'file_size': file.fileSize,
              'modified_at': file.modifiedAt,
              'page_count': 0,
              'current_page': 1,
              'is_favorite': 0,
            },
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }
      }

      await batch.commit(noResult: true);
    });
  }

  Future<void> updateReadingProgress({
    required String path,
    required int currentPage,
    required int pageCount,
    required int lastReadAt,
    double chapterProgress = 0.0,
  }) async {
    final db = await database;
    await db.update(
      _booksTable,
      <String, Object?>{
        'current_page': currentPage,
        'page_count': pageCount,
        'chapter_progress': chapterProgress,
        'last_read_at': lastReadAt,
      },
      where: 'path = ?',
      whereArgs: <Object?>[path],
    );
  }

  Future<void> updateCoverPath({
    required String path,
    required String? coverPath,
  }) async {
    final db = await database;
    await db.update(
      _booksTable,
      <String, Object?>{'cover_path': coverPath},
      where: 'path = ?',
      whereArgs: <Object?>[path],
    );
  }

  Future<void> updateCustomCoverPath({
    required String path,
    required String? customCoverPath,
  }) async {
    final db = await database;
    await db.update(
      _booksTable,
      <String, Object?>{'custom_cover_path': customCoverPath},
      where: 'path = ?',
      whereArgs: <Object?>[path],
    );
  }

  Future<void> updateBookMetadata({
    required String path,
    required String title,
    String? author,
    String? synopsis,
    int? publishedYear,
    double? rating,
    int? ratingsCount,
  }) async {
    final db = await database;
    await db.update(
      _booksTable,
      <String, Object?>{
        'title': title,
        'author': author,
        'synopsis': synopsis,
        'published_year': publishedYear,
        'rating': rating,
        'ratings_count': ratingsCount,
      },
      where: 'path = ?',
      whereArgs: <Object?>[path],
    );
  }

  Future<void> toggleFavorite({
    required String path,
    required bool isFavorite,
  }) async {
    final db = await database;
    await db.update(
      _booksTable,
      <String, Object?>{'is_favorite': isFavorite ? 1 : 0},
      where: 'path = ?',
      whereArgs: <Object?>[path],
    );
  }

  Future<void> clearAllCovers() async {
    final db = await database;
    await db.update(_booksTable, <String, Object?>{'cover_path': null});
  }

  bool _belongsToAnyRoot(String filePath, List<String> roots) {
    final normalizedFile = _normalize(filePath);
    for (final root in roots) {
      final normalizedRoot = _normalize(root);
      if (normalizedFile == normalizedRoot ||
          normalizedFile.startsWith('$normalizedRoot/')) {
        return true;
      }
    }
    return false;
  }

  String _normalize(String input) {
    var path = input.replaceAll('\\', '/');
    while (path.length > 1 && path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    return path;
  }
}
