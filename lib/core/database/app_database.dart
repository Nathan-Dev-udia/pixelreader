import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../models/book.dart';
import '../../models/shelf.dart';
import '../../models/wishlist_item.dart';
import '../services/storage_scanner.dart';

/// Banco de dados SQLite local para indexação da biblioteca e progresso de leitura.
class AppDatabase {
  AppDatabase._();

  static final AppDatabase instance = AppDatabase._();

  static const _dbName = 'pixelreader.db';
  static const _dbVersion = 6;
  static const _booksTable = 'books';
  static const _shelvesTable = 'shelves';
  static const _shelfBooksTable = 'shelf_books';
  static const _wishlistTable = 'wishlist_items';
  static const _wishlistFoldersTable = 'wishlist_folders';
  static const _wishlistFolderItemsTable = 'wishlist_folder_items';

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
            genre TEXT,
            published_year INTEGER,
            rating REAL,
            ratings_count INTEGER,
            is_favorite INTEGER NOT NULL DEFAULT 0
          )
        ''');
        await db.execute('''
          CREATE TABLE $_shelvesTable (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL UNIQUE,
            created_at INTEGER NOT NULL,
            cover_path TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE $_shelfBooksTable (
            shelf_id INTEGER NOT NULL,
            book_path TEXT NOT NULL,
            added_at INTEGER NOT NULL,
            PRIMARY KEY (shelf_id, book_path)
          )
        ''');
        await db.execute('''
          CREATE TABLE $_wishlistTable (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            title TEXT NOT NULL,
            author TEXT,
            synopsis TEXT,
            genre TEXT,
            published_year INTEGER,
            rating REAL,
            ratings_count INTEGER,
            cover_url TEXT,
            source TEXT NOT NULL,
            is_favorite INTEGER NOT NULL DEFAULT 0,
            added_at INTEGER NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE $_wishlistFoldersTable (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL UNIQUE,
            created_at INTEGER NOT NULL,
            cover_path TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE $_wishlistFolderItemsTable (
            folder_id INTEGER NOT NULL,
            item_id INTEGER NOT NULL,
            added_at INTEGER NOT NULL,
            PRIMARY KEY (folder_id, item_id)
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
        if (oldVersion < 4) {
          await db.execute('ALTER TABLE $_booksTable ADD COLUMN genre TEXT');
          await db.execute('''
            CREATE TABLE IF NOT EXISTS $_shelvesTable (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              name TEXT NOT NULL UNIQUE,
              created_at INTEGER NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE IF NOT EXISTS $_shelfBooksTable (
              shelf_id INTEGER NOT NULL,
              book_path TEXT NOT NULL,
              added_at INTEGER NOT NULL,
              PRIMARY KEY (shelf_id, book_path)
            )
          ''');
        }
        if (oldVersion < 5) {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS $_wishlistTable (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              title TEXT NOT NULL,
              author TEXT,
              synopsis TEXT,
              genre TEXT,
              published_year INTEGER,
              rating REAL,
              ratings_count INTEGER,
              cover_url TEXT,
              source TEXT NOT NULL,
              is_favorite INTEGER NOT NULL DEFAULT 0,
              added_at INTEGER NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE IF NOT EXISTS $_wishlistFoldersTable (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              name TEXT NOT NULL UNIQUE,
              created_at INTEGER NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE IF NOT EXISTS $_wishlistFolderItemsTable (
              folder_id INTEGER NOT NULL,
              item_id INTEGER NOT NULL,
              added_at INTEGER NOT NULL,
              PRIMARY KEY (folder_id, item_id)
            )
          ''');
        }
        if (oldVersion < 6) {
          await db.execute(
            'ALTER TABLE $_shelvesTable ADD COLUMN cover_path TEXT',
          );
          await db.execute(
            'ALTER TABLE $_wishlistFoldersTable ADD COLUMN cover_path TEXT',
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
        batch.delete(
          _shelfBooksTable,
          where: 'book_path = ?',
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
    String? genre,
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
        'genre': genre,
        'published_year': publishedYear,
        'rating': rating,
        'ratings_count': ratingsCount,
      },
      where: 'path = ?',
      whereArgs: <Object?>[path],
    );
  }

  Future<void> clearBookMetadata({
    required String path,
    required String defaultTitle,
  }) async {
    final db = await database;
    await db.update(
      _booksTable,
      <String, Object?>{
        'title': defaultTitle,
        'author': null,
        'synopsis': null,
        'genre': null,
        'published_year': null,
        'rating': null,
        'ratings_count': null,
        'custom_cover_path': null,
      },
      where: 'path = ?',
      whereArgs: <Object?>[path],
    );
  }

  Future<List<Shelf>> getAllShelves() async {
    final db = await database;
    final rows = await db.query(
      _shelvesTable,
      orderBy: 'name COLLATE NOCASE ASC',
    );
    return rows.map(Shelf.fromMap).toList(growable: false);
  }

  Future<Map<int, Set<String>>> getAllShelfMemberships() async {
    final db = await database;
    final rows = await db.query(_shelfBooksTable);
    final result = <int, Set<String>>{};
    for (final row in rows) {
      final shelfId = (row['shelf_id'] as num?)?.toInt();
      final bookPath = row['book_path'] as String?;
      if (shelfId == null || bookPath == null) continue;
      result.putIfAbsent(shelfId, () => <String>{}).add(bookPath);
    }
    return result;
  }

  Future<Shelf> createShelf(String name) async {
    final db = await database;
    final trimmed = name.trim();
    final now = DateTime.now().millisecondsSinceEpoch;
    final id = await db.insert(
      _shelvesTable,
      <String, Object?>{
        'name': trimmed,
        'created_at': now,
      },
    );
    return Shelf(id: id, name: trimmed, createdAt: now);
  }

  Future<void> renameShelf({
    required int shelfId,
    required String name,
  }) async {
    final db = await database;
    await db.update(
      _shelvesTable,
      <String, Object?>{'name': name.trim()},
      where: 'id = ?',
      whereArgs: <Object?>[shelfId],
    );
  }

  Future<void> updateShelfCoverPath({
    required int shelfId,
    required String? coverPath,
  }) async {
    final db = await database;
    await db.update(
      _shelvesTable,
      <String, Object?>{'cover_path': coverPath},
      where: 'id = ?',
      whereArgs: <Object?>[shelfId],
    );
  }

  Future<void> deleteShelf(int shelfId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete(
        _shelfBooksTable,
        where: 'shelf_id = ?',
        whereArgs: <Object?>[shelfId],
      );
      await txn.delete(
        _shelvesTable,
        where: 'id = ?',
        whereArgs: <Object?>[shelfId],
      );
    });
  }

  Future<void> setBookInShelf({
    required int shelfId,
    required String bookPath,
    required bool included,
  }) async {
    final db = await database;
    if (included) {
      await db.insert(
        _shelfBooksTable,
        <String, Object?>{
          'shelf_id': shelfId,
          'book_path': bookPath,
          'added_at': DateTime.now().millisecondsSinceEpoch,
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    } else {
      await db.delete(
        _shelfBooksTable,
        where: 'shelf_id = ? AND book_path = ?',
        whereArgs: <Object?>[shelfId, bookPath],
      );
    }
  }

  Future<List<WishlistItem>> getAllWishlistItems() async {
    final db = await database;
    final rows = await db.query(
      _wishlistTable,
      orderBy: 'is_favorite DESC, added_at DESC',
    );
    return rows.map(WishlistItem.fromMap).toList(growable: false);
  }

  Future<WishlistItem> insertWishlistItem(WishlistItem item) async {
    final db = await database;
    final id = await db.insert(_wishlistTable, item.toMap());
    return item.copyWith(id: id);
  }

  Future<void> deleteWishlistItem(int id) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete(
        _wishlistFolderItemsTable,
        where: 'item_id = ?',
        whereArgs: <Object?>[id],
      );
      await txn.delete(
        _wishlistTable,
        where: 'id = ?',
        whereArgs: <Object?>[id],
      );
    });
  }

  Future<void> toggleWishlistFavorite({
    required int id,
    required bool isFavorite,
  }) async {
    final db = await database;
    await db.update(
      _wishlistTable,
      <String, Object?>{'is_favorite': isFavorite ? 1 : 0},
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }

  Future<List<WishlistFolder>> getAllWishlistFolders() async {
    final db = await database;
    final rows = await db.query(
      _wishlistFoldersTable,
      orderBy: 'name COLLATE NOCASE ASC',
    );
    return rows.map(WishlistFolder.fromMap).toList(growable: false);
  }

  Future<Map<int, Set<int>>> getAllWishlistFolderMemberships() async {
    final db = await database;
    final rows = await db.query(_wishlistFolderItemsTable);
    final result = <int, Set<int>>{};
    for (final row in rows) {
      final folderId = (row['folder_id'] as num?)?.toInt();
      final itemId = (row['item_id'] as num?)?.toInt();
      if (folderId == null || itemId == null) continue;
      result.putIfAbsent(folderId, () => <int>{}).add(itemId);
    }
    return result;
  }

  Future<WishlistFolder> createWishlistFolder(String name) async {
    final db = await database;
    final trimmed = name.trim();
    final now = DateTime.now().millisecondsSinceEpoch;
    final id = await db.insert(
      _wishlistFoldersTable,
      <String, Object?>{
        'name': trimmed,
        'created_at': now,
      },
    );
    return WishlistFolder(id: id, name: trimmed, createdAt: now);
  }

  Future<void> renameWishlistFolder({
    required int folderId,
    required String name,
  }) async {
    final db = await database;
    await db.update(
      _wishlistFoldersTable,
      <String, Object?>{'name': name.trim()},
      where: 'id = ?',
      whereArgs: <Object?>[folderId],
    );
  }

  Future<void> updateWishlistFolderCoverPath({
    required int folderId,
    required String? coverPath,
  }) async {
    final db = await database;
    await db.update(
      _wishlistFoldersTable,
      <String, Object?>{'cover_path': coverPath},
      where: 'id = ?',
      whereArgs: <Object?>[folderId],
    );
  }

  Future<void> deleteWishlistFolder(int folderId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete(
        _wishlistFolderItemsTable,
        where: 'folder_id = ?',
        whereArgs: <Object?>[folderId],
      );
      await txn.delete(
        _wishlistFoldersTable,
        where: 'id = ?',
        whereArgs: <Object?>[folderId],
      );
    });
  }

  Future<void> setWishlistItemInFolder({
    required int folderId,
    required int itemId,
    required bool included,
  }) async {
    final db = await database;
    if (included) {
      await db.insert(
        _wishlistFolderItemsTable,
        <String, Object?>{
          'folder_id': folderId,
          'item_id': itemId,
          'added_at': DateTime.now().millisecondsSinceEpoch,
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    } else {
      await db.delete(
        _wishlistFolderItemsTable,
        where: 'folder_id = ? AND item_id = ?',
        whereArgs: <Object?>[folderId, itemId],
      );
    }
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
