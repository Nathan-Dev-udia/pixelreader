import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../models/book.dart';
import '../../models/cloud_sync_payload.dart';
import '../../models/reading_annotation.dart';
import '../../models/shelf.dart';
import '../../models/wishlist_item.dart';
import '../services/storage_scanner.dart';

/// Banco de dados SQLite local para indexação da biblioteca e progresso de leitura.
class AppDatabase {
  AppDatabase._([this._database]);

  @visibleForTesting
  factory AppDatabase.forTesting(Database db) => AppDatabase._(db);

  static final AppDatabase instance = AppDatabase._();

  static const _dbName = 'pixelreader.db';
  static const _dbVersion = 14;
  static const _booksTable = 'books';
  static const _bookHistoryTable = 'book_history';
  static const _bookmarksTable = 'book_bookmarks';
  static const _quotesTable = 'book_quotes';
  static const _shelvesTable = 'shelves';
  static const _shelfBooksTable = 'shelf_books';
  static const _wishlistTable = 'wishlist_items';
  static const _wishlistFoldersTable = 'wishlist_folders';
  static const _wishlistFolderItemsTable = 'wishlist_folder_items';
  static const _syncTombstonesTable = 'sync_tombstones';
  static const _tombstoneShelf = 'shelf';
  static const _tombstoneBookmark = 'bookmark';
  static const _tombstoneQuote = 'quote';
  static const _tombstoneWishlistFolder = 'wishlist_folder';
  static const _tombstoneWishlistItem = 'wishlist_item';

  Database? _database;

  /// Notificado após alterações de dados do usuário (progresso, metadados,
  /// prateleiras, anotações, wishlist) para agendar sincronização em nuvem.
  VoidCallback? onUserDataChanged;

  void _notifyUserDataChanged() {
    onUserDataChanged?.call();
  }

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
            series TEXT,
            series_index REAL,
            published_year INTEGER,
            rating REAL,
            ratings_count INTEGER,
            is_favorite INTEGER NOT NULL DEFAULT 0,
            is_read INTEGER NOT NULL DEFAULT 0,
            finished_at INTEGER,
            is_hidden INTEGER NOT NULL DEFAULT 0,
            file_fingerprint TEXT,
            updated_at INTEGER
          )
        ''');
        await db.execute('''
          CREATE TABLE $_bookHistoryTable (
            fingerprint TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            page_count INTEGER NOT NULL DEFAULT 0,
            current_page INTEGER NOT NULL DEFAULT 1,
            chapter_progress REAL NOT NULL DEFAULT 0.0,
            last_read_at INTEGER,
            custom_cover_path TEXT,
            author TEXT,
            synopsis TEXT,
            genre TEXT,
            series TEXT,
            series_index REAL,
            published_year INTEGER,
            rating REAL,
            ratings_count INTEGER,
            is_favorite INTEGER NOT NULL DEFAULT 0,
            is_read INTEGER NOT NULL DEFAULT 0,
            finished_at INTEGER,
            is_hidden INTEGER NOT NULL DEFAULT 0,
            shelf_ids_json TEXT,
            updated_at INTEGER NOT NULL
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
            position INTEGER NOT NULL DEFAULT 0,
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
            series TEXT,
            series_index REAL,
            published_year INTEGER,
            rating REAL,
            ratings_count INTEGER,
            cover_url TEXT,
            local_cover_path TEXT,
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
        await db.execute('''
          CREATE TABLE $_bookmarksTable (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            book_path TEXT NOT NULL,
            book_fingerprint TEXT,
            page_number INTEGER NOT NULL,
            chapter_progress REAL NOT NULL DEFAULT 0.0,
            label TEXT NOT NULL,
            created_at INTEGER NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE $_quotesTable (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            book_path TEXT NOT NULL,
            book_fingerprint TEXT,
            page_number INTEGER NOT NULL,
            chapter_progress REAL NOT NULL DEFAULT 0.0,
            quote_text TEXT NOT NULL,
            note TEXT,
            color TEXT NOT NULL DEFAULT 'yellow',
            created_at INTEGER NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE $_syncTombstonesTable (
            entity_type TEXT NOT NULL,
            entity_key TEXT NOT NULL,
            deleted_at INTEGER NOT NULL,
            PRIMARY KEY (entity_type, entity_key)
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
        if (oldVersion < 7) {
          await db.execute(
            'ALTER TABLE $_booksTable ADD COLUMN is_hidden INTEGER NOT NULL DEFAULT 0',
          );
          await db.execute(
            'ALTER TABLE $_booksTable ADD COLUMN file_fingerprint TEXT',
          );
          await db.execute('''
            CREATE TABLE IF NOT EXISTS $_bookHistoryTable (
              fingerprint TEXT PRIMARY KEY,
              title TEXT NOT NULL,
              page_count INTEGER NOT NULL DEFAULT 0,
              current_page INTEGER NOT NULL DEFAULT 1,
              chapter_progress REAL NOT NULL DEFAULT 0.0,
              last_read_at INTEGER,
              custom_cover_path TEXT,
              author TEXT,
              synopsis TEXT,
              genre TEXT,
              published_year INTEGER,
              rating REAL,
              ratings_count INTEGER,
              is_favorite INTEGER NOT NULL DEFAULT 0,
              is_hidden INTEGER NOT NULL DEFAULT 0,
              shelf_ids_json TEXT,
              updated_at INTEGER NOT NULL
            )
          ''');
        }
        if (oldVersion < 8) {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS $_bookmarksTable (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              book_path TEXT NOT NULL,
              book_fingerprint TEXT,
              page_number INTEGER NOT NULL,
              chapter_progress REAL NOT NULL DEFAULT 0.0,
              label TEXT NOT NULL,
              created_at INTEGER NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE IF NOT EXISTS $_quotesTable (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              book_path TEXT NOT NULL,
              book_fingerprint TEXT,
              page_number INTEGER NOT NULL,
              chapter_progress REAL NOT NULL DEFAULT 0.0,
              quote_text TEXT NOT NULL,
              note TEXT,
              color TEXT NOT NULL DEFAULT 'yellow',
              created_at INTEGER NOT NULL
            )
          ''');
        }
        if (oldVersion < 9) {
          await _addColumnIfMissing(
            db,
            table: _shelfBooksTable,
            column: 'position',
            definition: 'INTEGER NOT NULL DEFAULT 0',
          );
        }
        if (oldVersion < 10) {
          await _addColumnIfMissing(
            db,
            table: _booksTable,
            column: 'series',
            definition: 'TEXT',
          );
          await _addColumnIfMissing(
            db,
            table: _booksTable,
            column: 'series_index',
            definition: 'REAL',
          );
          await _addColumnIfMissing(
            db,
            table: _bookHistoryTable,
            column: 'series',
            definition: 'TEXT',
          );
          await _addColumnIfMissing(
            db,
            table: _bookHistoryTable,
            column: 'series_index',
            definition: 'REAL',
          );
        }
        if (oldVersion < 11) {
          await _addColumnIfMissing(
            db,
            table: _wishlistTable,
            column: 'local_cover_path',
            definition: 'TEXT',
          );
        }
        if (oldVersion < 12) {
          await _addColumnIfMissing(
            db,
            table: _booksTable,
            column: 'is_read',
            definition: 'INTEGER NOT NULL DEFAULT 0',
          );
          await _addColumnIfMissing(
            db,
            table: _booksTable,
            column: 'finished_at',
            definition: 'INTEGER',
          );
          await _addColumnIfMissing(
            db,
            table: _bookHistoryTable,
            column: 'is_read',
            definition: 'INTEGER NOT NULL DEFAULT 0',
          );
          await _addColumnIfMissing(
            db,
            table: _bookHistoryTable,
            column: 'finished_at',
            definition: 'INTEGER',
          );
        }
        if (oldVersion < 13) {
          await _addColumnIfMissing(
            db,
            table: _booksTable,
            column: 'updated_at',
            definition: 'INTEGER',
          );
        }
        if (oldVersion < 14) {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS $_syncTombstonesTable (
              entity_type TEXT NOT NULL,
              entity_key TEXT NOT NULL,
              deleted_at INTEGER NOT NULL,
              PRIMARY KEY (entity_type, entity_key)
            )
          ''');
        }
      },
    );
    return _database!;
  }

  Future<void> _recordTombstone(
    DatabaseExecutor db, {
    required String entityType,
    required String entityKey,
    required int deletedAt,
  }) async {
    final normalizedKey = entityKey.trim();
    if (normalizedKey.isEmpty || deletedAt <= 0) return;
    await db.insert(
      _syncTombstonesTable,
      <String, Object?>{
        'entity_type': entityType,
        'entity_key': normalizedKey,
        'deleted_at': deletedAt,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> _clearTombstone(
    DatabaseExecutor db, {
    required String entityType,
    required String entityKey,
  }) async {
    final normalizedKey = entityKey.trim();
    if (normalizedKey.isEmpty) return;
    await db.delete(
      _syncTombstonesTable,
      where: 'entity_type = ? AND entity_key = ?',
      whereArgs: <Object?>[entityType, normalizedKey],
    );
  }

  Future<void> _addColumnIfMissing(
    Database db, {
    required String table,
    required String column,
    required String definition,
  }) async {
    final columns = await db.rawQuery('PRAGMA table_info($table)');
    final exists = columns.any((row) => row['name'] == column);
    if (!exists) {
      await db.execute('ALTER TABLE $table ADD COLUMN $column $definition');
    }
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

  Future<void> upsertBook(Book book) async {
    final db = await database;
    final existing = await db.query(
      _booksTable,
      columns: <String>['id'],
      where: 'path = ?',
      whereArgs: <Object?>[book.path],
      limit: 1,
    );
    final map = book.toMap()..remove('id');
    if (existing.isEmpty) {
      await db.insert(_booksTable, map, conflictAlgorithm: ConflictAlgorithm.replace);
    } else {
      await db.update(
        _booksTable,
        map,
        where: 'path = ?',
        whereArgs: <Object?>[book.path],
      );
    }
  }

  Future<void> deleteBookByPath(String path) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete(
        _booksTable,
        where: 'path = ?',
        whereArgs: <Object?>[path],
      );
      await txn.delete(
        _shelfBooksTable,
        where: 'book_path = ?',
        whereArgs: <Object?>[path],
      );
    });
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

        // Livros sincronizados/baixados do Google Drive ficam fora das pastas locais.
        if (existingPath.replaceAll('\\', '/').contains('/drive_books/')) {
          continue;
        }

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
          if (existingPath.replaceAll('\\', '/').contains('/drive_books/')) {
            continue;
          }
          if (!_belongsToAnyRoot(existingPath, activeRoots) &&
              !pathsToRemove.contains(existingPath)) {
            pathsToRemove.add(existingPath);
          }
        }
      }

      final batch = txn.batch();
      final now = DateTime.now().millisecondsSinceEpoch;

      if (pathsToRemove.isNotEmpty) {
        final fullRemovedRows = await txn.query(
          _booksTable,
          where:
              'path IN (${List<String>.filled(pathsToRemove.length, '?').join(',')})',
          whereArgs: pathsToRemove,
        );
        final shelfMembershipRows = await txn.query(
          _shelfBooksTable,
          where:
              'book_path IN (${List<String>.filled(pathsToRemove.length, '?').join(',')})',
          whereArgs: pathsToRemove,
        );
        final shelvesByPath = <String, List<int>>{};
        for (final row in shelfMembershipRows) {
          final path = row['book_path'] as String;
          final shelfId = (row['shelf_id'] as num).toInt();
          shelvesByPath.putIfAbsent(path, () => <int>[]).add(shelfId);
        }
        for (final row in fullRemovedRows) {
          final path = row['path'] as String;
          _snapshotBookRowToHistory(
            batch: batch,
            row: row,
            shelfIds: shelvesByPath[path] ?? const <int>[],
            now: now,
          );
        }
      }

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

      final existingShelfRows = await txn.query(
        _shelvesTable,
        columns: <String>['id'],
      );
      final validShelfIds = existingShelfRows
          .map((r) => (r['id'] as num).toInt())
          .toSet();

      final missingFingerprints = scannedFiles
          .where((f) => !existingPaths.contains(f.path) && f.fingerprint != null)
          .map((f) => f.fingerprint!)
          .toSet()
          .toList(growable: false);
      final historyByFingerprint = <String, Map<String, Object?>>{};
      if (missingFingerprints.isNotEmpty) {
        final historyRows = await txn.query(
          _bookHistoryTable,
          where:
              'fingerprint IN (${List<String>.filled(missingFingerprints.length, '?').join(',')})',
          whereArgs: missingFingerprints,
        );
        for (final row in historyRows) {
          final fp = row['fingerprint'] as String?;
          if (fp != null && fp.isNotEmpty) {
            historyByFingerprint[fp] = row;
          }
        }
      }

      for (final file in scannedFiles) {
        if (existingPaths.contains(file.path)) {
          batch.update(
            _booksTable,
            <String, Object?>{
              'folder_path': file.folderPath,
              'file_size': file.fileSize,
              'modified_at': file.modifiedAt,
              if (file.fingerprint != null)
                'file_fingerprint': file.fingerprint,
            },
            where: 'path = ?',
            whereArgs: <Object?>[file.path],
          );
        } else {
          final history = file.fingerprint != null
              ? historyByFingerprint[file.fingerprint!]
              : null;
          if (history != null) {
            batch.insert(
              _booksTable,
              <String, Object?>{
                'path': file.path,
                'title': (history['title'] as String?) ?? file.title,
                'folder_path': file.folderPath,
                'file_size': file.fileSize,
                'modified_at': file.modifiedAt,
                'page_count': (history['page_count'] as num?)?.toInt() ?? 0,
                'current_page': (history['current_page'] as num?)?.toInt() ?? 1,
                'chapter_progress':
                    (history['chapter_progress'] as num?)?.toDouble() ?? 0.0,
                'last_read_at': (history['last_read_at'] as num?)?.toInt(),
                'custom_cover_path': history['custom_cover_path'] as String?,
                'author': history['author'] as String?,
                'synopsis': history['synopsis'] as String?,
                'genre': history['genre'] as String?,
                'series': history['series'] as String?,
                'series_index': (history['series_index'] as num?)?.toDouble(),
                'published_year':
                    (history['published_year'] as num?)?.toInt(),
                'rating': (history['rating'] as num?)?.toDouble(),
                'ratings_count':
                    (history['ratings_count'] as num?)?.toInt(),
                'is_favorite':
                    (history['is_favorite'] as num?)?.toInt() ?? 0,
                'is_read': (history['is_read'] as num?)?.toInt() ?? 0,
                'finished_at': (history['finished_at'] as num?)?.toInt(),
                'is_hidden': (history['is_hidden'] as num?)?.toInt() ?? 0,
                'file_fingerprint': file.fingerprint,
              },
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );
            final rawShelfJson = history['shelf_ids_json'] as String?;
            if (rawShelfJson != null && rawShelfJson.isNotEmpty) {
              try {
                final decoded = jsonDecode(rawShelfJson);
                if (decoded is List) {
                  for (final idVal in decoded) {
                    final shelfId = (idVal as num).toInt();
                    if (validShelfIds.contains(shelfId)) {
                      batch.insert(
                        _shelfBooksTable,
                        <String, Object?>{
                          'shelf_id': shelfId,
                          'book_path': file.path,
                          'added_at': now,
                        },
                        conflictAlgorithm: ConflictAlgorithm.ignore,
                      );
                    }
                  }
                }
              } catch (_) {
              }
            }
            if (file.fingerprint != null) {
              batch.update(
                _bookmarksTable,
                <String, Object?>{'book_path': file.path},
                where: 'book_fingerprint = ?',
                whereArgs: <Object?>[file.fingerprint!],
              );
              batch.update(
                _quotesTable,
                <String, Object?>{'book_path': file.path},
                where: 'book_fingerprint = ?',
                whereArgs: <Object?>[file.fingerprint!],
              );
            }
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
                'is_hidden': 0,
                'file_fingerprint': file.fingerprint,
              },
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );
          }
        }
      }

      await batch.commit(noResult: true);
    });
  }

  void _snapshotBookRowToHistory({
    required Batch batch,
    required Map<String, Object?> row,
    required List<int> shelfIds,
    required int now,
  }) {
    final fingerprint = (row['file_fingerprint'] as String?)?.trim();
    if (fingerprint == null || fingerprint.isEmpty) return;

    final hasData = row['last_read_at'] != null ||
        ((row['current_page'] as num?)?.toInt() ?? 1) > 1 ||
        ((row['is_favorite'] as num?)?.toInt() ?? 0) == 1 ||
        ((row['is_read'] as num?)?.toInt() ?? 0) == 1 ||
        ((row['is_hidden'] as num?)?.toInt() ?? 0) == 1 ||
        (row['author'] as String?)?.isNotEmpty == true ||
        (row['synopsis'] as String?)?.isNotEmpty == true ||
        (row['genre'] as String?)?.isNotEmpty == true ||
        (row['series'] as String?)?.isNotEmpty == true ||
        row['series_index'] != null ||
        row['published_year'] != null ||
        row['rating'] != null ||
        (row['custom_cover_path'] as String?)?.isNotEmpty == true ||
        shelfIds.isNotEmpty;

    if (!hasData) return;

    batch.insert(
      _bookHistoryTable,
      <String, Object?>{
        'fingerprint': fingerprint,
        'title': row['title'] as String? ?? '',
        'page_count': (row['page_count'] as num?)?.toInt() ?? 0,
        'current_page': (row['current_page'] as num?)?.toInt() ?? 1,
        'chapter_progress':
            (row['chapter_progress'] as num?)?.toDouble() ?? 0.0,
        'last_read_at': (row['last_read_at'] as num?)?.toInt(),
        'custom_cover_path': row['custom_cover_path'] as String?,
        'author': row['author'] as String?,
        'synopsis': row['synopsis'] as String?,
        'genre': row['genre'] as String?,
        'series': row['series'] as String?,
        'series_index': (row['series_index'] as num?)?.toDouble(),
        'published_year': (row['published_year'] as num?)?.toInt(),
        'rating': (row['rating'] as num?)?.toDouble(),
        'ratings_count': (row['ratings_count'] as num?)?.toInt(),
        'is_favorite': (row['is_favorite'] as num?)?.toInt() ?? 0,
        'is_read': (row['is_read'] as num?)?.toInt() ?? 0,
        'finished_at': (row['finished_at'] as num?)?.toInt(),
        'is_hidden': (row['is_hidden'] as num?)?.toInt() ?? 0,
        'shelf_ids_json': jsonEncode(shelfIds),
        'updated_at': now,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> setBookHidden({
    required String path,
    required bool isHidden,
  }) async {
    final db = await database;
    final hiddenVal = isHidden ? 1 : 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.transaction((txn) async {
      final rows = await txn.query(
        _booksTable,
        columns: <String>['file_fingerprint'],
        where: 'path = ?',
        whereArgs: <Object?>[path],
        limit: 1,
      );
      final fp = rows.isNotEmpty ? rows.first['file_fingerprint'] as String? : null;
      await txn.update(
        _booksTable,
        <String, Object?>{'is_hidden': hiddenVal, 'updated_at': now},
        where: 'path = ?',
        whereArgs: <Object?>[path],
      );
      if (fp != null && fp.isNotEmpty) {
        await txn.update(
          _bookHistoryTable,
          <String, Object?>{'is_hidden': hiddenVal, 'updated_at': now},
          where: 'fingerprint = ?',
          whereArgs: <Object?>[fp],
        );
      }
    });
    _notifyUserDataChanged();
  }

  Future<void> restoreAllHiddenBooks() async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.transaction((txn) async {
      await txn.update(
        _booksTable,
        <String, Object?>{'is_hidden': 0, 'updated_at': now},
        where: 'is_hidden = 1',
      );
      await txn.update(
        _bookHistoryTable,
        <String, Object?>{'is_hidden': 0, 'updated_at': now},
        where: 'is_hidden = 1',
      );
    });
    _notifyUserDataChanged();
  }

  Future<void> deleteBookAndForgetHistory(String path) async {
    final db = await database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        _booksTable,
        columns: <String>['file_fingerprint'],
        where: 'path = ?',
        whereArgs: <Object?>[path],
        limit: 1,
      );
      final fp = rows.isNotEmpty ? rows.first['file_fingerprint'] as String? : null;
      await txn.delete(
        _booksTable,
        where: 'path = ?',
        whereArgs: <Object?>[path],
      );
      await txn.delete(
        _shelfBooksTable,
        where: 'book_path = ?',
        whereArgs: <Object?>[path],
      );
      if (fp != null && fp.isNotEmpty) {
        await txn.delete(
          _bookHistoryTable,
          where: 'fingerprint = ?',
          whereArgs: <Object?>[fp],
        );
        await txn.delete(
          _bookmarksTable,
          where: 'book_path = ? OR book_fingerprint = ?',
          whereArgs: <Object?>[path, fp],
        );
        await txn.delete(
          _quotesTable,
          where: 'book_path = ? OR book_fingerprint = ?',
          whereArgs: <Object?>[path, fp],
        );
      } else {
        await txn.delete(
          _bookmarksTable,
          where: 'book_path = ?',
          whereArgs: <Object?>[path],
        );
        await txn.delete(
          _quotesTable,
          where: 'book_path = ?',
          whereArgs: <Object?>[path],
        );
      }
    });
    _notifyUserDataChanged();
  }

  Future<void> clearLibraryKeepHistory() async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.transaction((txn) async {
      final allRows = await txn.query(_booksTable);
      final membershipRows = await txn.query(_shelfBooksTable);
      final shelvesByPath = <String, List<int>>{};
      for (final row in membershipRows) {
        final path = row['book_path'] as String;
        final shelfId = (row['shelf_id'] as num).toInt();
        shelvesByPath.putIfAbsent(path, () => <int>[]).add(shelfId);
      }
      final batch = txn.batch();
      for (final row in allRows) {
        final path = row['path'] as String;
        _snapshotBookRowToHistory(
          batch: batch,
          row: row,
          shelfIds: shelvesByPath[path] ?? const <int>[],
          now: now,
        );
      }
      batch.delete(_booksTable);
      batch.delete(_shelfBooksTable);
      await batch.commit(noResult: true);
    });
  }

  Future<void> resetAllLibraryData() async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete(_booksTable);
      await txn.delete(_shelfBooksTable);
      await txn.delete(_bookHistoryTable);
      await txn.delete(_bookmarksTable);
      await txn.delete(_quotesTable);
    });
    _notifyUserDataChanged();
  }

  /// Limpa os dados de nuvem/usuário ao trocar de conta Google mantendo os
  /// arquivos indexados no aparelho (`path`, `folder_path`, `file_fingerprint`)
  /// para reconectar automaticamente com o backup da nova conta.
  Future<void> resetCloudSyncedDataForAccountSwitch() async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete(_bookHistoryTable);
      await txn.delete(_shelfBooksTable);
      await txn.delete(_shelvesTable);
      await txn.delete(_bookmarksTable);
      await txn.delete(_quotesTable);
      await txn.delete(_wishlistFolderItemsTable);
      await txn.delete(_wishlistFoldersTable);
      await txn.delete(_wishlistTable);
      await txn.delete(_syncTombstonesTable);
      await txn.update(
        _booksTable,
        <String, Object?>{
          'current_page': 1,
          'chapter_progress': 0.0,
          'last_read_at': null,
          'author': null,
          'synopsis': null,
          'genre': null,
          'series': null,
          'series_index': null,
          'published_year': null,
          'rating': null,
          'ratings_count': null,
          'is_favorite': 0,
          'is_read': 0,
          'finished_at': null,
          'is_hidden': 0,
          'updated_at': null,
        },
      );
    });
  }

  Future<List<BookBookmark>> getBookmarksForBook(
    String bookPath, {
    String? fingerprint,
  }) async {
    final db = await database;
    final hasFp = fingerprint != null && fingerprint.isNotEmpty;
    final rows = await db.query(
      _bookmarksTable,
      where: hasFp ? '(book_path = ? OR book_fingerprint = ?)' : 'book_path = ?',
      whereArgs: hasFp ? <Object?>[bookPath, fingerprint] : <Object?>[bookPath],
      orderBy: 'page_number ASC, chapter_progress ASC, created_at DESC',
    );
    return rows.map(BookBookmark.fromMap).toList(growable: false);
  }

  Future<BookBookmark> insertBookmark(BookBookmark bookmark) async {
    final db = await database;
    final map = bookmark.toMap()..remove('id');
    final id = await db.insert(_bookmarksTable, map);
    _notifyUserDataChanged();
    return bookmark.copyWith(id: id);
  }

  Future<void> deleteBookmark(int id) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.transaction((txn) async {
      final rows = await txn.query(
        _bookmarksTable,
        where: 'id = ?',
        whereArgs: <Object?>[id],
        limit: 1,
      );
      if (rows.isNotEmpty) {
        final row = rows.first;
        var fp = (row['book_fingerprint'] as String?)?.trim() ?? '';
        if (fp.isEmpty) {
          final bookPath = row['book_path'] as String? ?? '';
          if (bookPath.isNotEmpty) {
            final bookRows = await txn.query(
              _booksTable,
              columns: <String>['file_fingerprint'],
              where: 'path = ?',
              whereArgs: <Object?>[bookPath],
              limit: 1,
            );
            fp = (bookRows.firstOrNull?['file_fingerprint'] as String?)
                    ?.trim() ??
                '';
          }
        }
        if (fp.isNotEmpty) {
          final page = (row['page_number'] as num?)?.toInt() ?? 1;
          final createdAt = (row['created_at'] as num?)?.toInt() ?? 0;
          final label = (row['label'] as String? ?? '').trim();
          await _recordTombstone(
            txn,
            entityType: _tombstoneBookmark,
            entityKey: '$fp|$page|$createdAt|$label',
            deletedAt: now,
          );
        }
      }
      await txn.delete(
        _bookmarksTable,
        where: 'id = ?',
        whereArgs: <Object?>[id],
      );
    });
    _notifyUserDataChanged();
  }

  Future<List<BookQuote>> getAllQuotes() async {
    final db = await database;
    final rows = await db.query(
      _quotesTable,
      orderBy: 'created_at DESC',
    );
    return rows.map(BookQuote.fromMap).toList(growable: false);
  }

  Future<List<BookQuote>> getQuotesForBook(
    String bookPath, {
    String? fingerprint,
  }) async {
    final db = await database;
    final hasFp = fingerprint != null && fingerprint.isNotEmpty;
    final rows = await db.query(
      _quotesTable,
      where: hasFp ? '(book_path = ? OR book_fingerprint = ?)' : 'book_path = ?',
      whereArgs: hasFp ? <Object?>[bookPath, fingerprint] : <Object?>[bookPath],
      orderBy: 'page_number ASC, created_at DESC',
    );
    return rows.map(BookQuote.fromMap).toList(growable: false);
  }

  Future<BookQuote> insertQuote(BookQuote quote) async {
    final db = await database;
    final map = quote.toMap()..remove('id');
    final id = await db.insert(_quotesTable, map);
    _notifyUserDataChanged();
    return quote.copyWith(id: id);
  }

  Future<void> updateQuote({
    required int id,
    String? note,
    required HighlightColor color,
  }) async {
    final db = await database;
    final trimmed = note?.trim();
    await db.update(
      _quotesTable,
      <String, Object?>{
        'note': (trimmed == null || trimmed.isEmpty) ? null : trimmed,
        'color': color.storageKey,
      },
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
    _notifyUserDataChanged();
  }

  Future<void> deleteQuote(int id) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.transaction((txn) async {
      final rows = await txn.query(
        _quotesTable,
        where: 'id = ?',
        whereArgs: <Object?>[id],
        limit: 1,
      );
      if (rows.isNotEmpty) {
        final row = rows.first;
        var fp = (row['book_fingerprint'] as String?)?.trim() ?? '';
        if (fp.isEmpty) {
          final bookPath = row['book_path'] as String? ?? '';
          if (bookPath.isNotEmpty) {
            final bookRows = await txn.query(
              _booksTable,
              columns: <String>['file_fingerprint'],
              where: 'path = ?',
              whereArgs: <Object?>[bookPath],
              limit: 1,
            );
            fp = (bookRows.firstOrNull?['file_fingerprint'] as String?)
                    ?.trim() ??
                '';
          }
        }
        final quoteText = (row['quote_text'] as String? ?? '').trim();
        if (fp.isNotEmpty && quoteText.isNotEmpty) {
          final page = (row['page_number'] as num?)?.toInt() ?? 1;
          final createdAt = (row['created_at'] as num?)?.toInt() ?? 0;
          await _recordTombstone(
            txn,
            entityType: _tombstoneQuote,
            entityKey: '$fp|$page|$createdAt|$quoteText',
            deletedAt: now,
          );
        }
      }
      await txn.delete(
        _quotesTable,
        where: 'id = ?',
        whereArgs: <Object?>[id],
      );
    });
    _notifyUserDataChanged();
  }

  Future<void> updateReadingProgress({
    required String path,
    required int currentPage,
    required int pageCount,
    required int lastReadAt,
    double chapterProgress = 0.0,
    bool? isRead,
    int? finishedAt,
  }) async {
    final db = await database;
    await db.update(
      _booksTable,
      <String, Object?>{
        'current_page': currentPage,
        'page_count': pageCount,
        'chapter_progress': chapterProgress,
        'last_read_at': lastReadAt,
        'updated_at': lastReadAt,
        if (isRead != null) 'is_read': isRead ? 1 : 0,
        'finished_at': ?finishedAt,
      },
      where: 'path = ?',
      whereArgs: <Object?>[path],
    );
    _notifyUserDataChanged();
  }

  Future<void> setBookReadStatus({
    required String path,
    required bool isRead,
    int? finishedAt,
  }) async {
    final db = await database;
    await db.update(
      _booksTable,
      <String, Object?>{
        'is_read': isRead ? 1 : 0,
        'finished_at': isRead ? finishedAt : null,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'path = ?',
      whereArgs: <Object?>[path],
    );
    _notifyUserDataChanged();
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
    String? series,
    double? seriesIndex,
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
        'series': series,
        'series_index': seriesIndex,
        'published_year': publishedYear,
        'rating': rating,
        'ratings_count': ratingsCount,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'path = ?',
      whereArgs: <Object?>[path],
    );
    _notifyUserDataChanged();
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
        'series': null,
        'series_index': null,
        'published_year': null,
        'rating': null,
        'ratings_count': null,
        'custom_cover_path': null,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'path = ?',
      whereArgs: <Object?>[path],
    );
    _notifyUserDataChanged();
  }

  Future<List<Shelf>> getAllShelves() async {
    final db = await database;
    final rows = await db.query(
      _shelvesTable,
      orderBy: 'name COLLATE NOCASE ASC',
    );
    return rows.map(Shelf.fromMap).toList(growable: false);
  }

  Future<Map<int, List<String>>> getAllShelfMemberships() async {
    final db = await database;
    final rows = await db.query(
      _shelfBooksTable,
      orderBy: 'position ASC, added_at ASC',
    );
    final result = <int, List<String>>{};
    for (final row in rows) {
      final shelfId = (row['shelf_id'] as num?)?.toInt();
      final bookPath = row['book_path'] as String?;
      if (shelfId == null || bookPath == null) continue;
      final list = result.putIfAbsent(shelfId, () => <String>[]);
      if (!list.contains(bookPath)) {
        list.add(bookPath);
      }
    }
    return result;
  }

  Future<Shelf> createShelf(String name) async {
    final db = await database;
    final trimmed = name.trim();
    final now = DateTime.now().millisecondsSinceEpoch;
    final id = await db.transaction((txn) async {
      await _clearTombstone(
        txn,
        entityType: _tombstoneShelf,
        entityKey: trimmed.toLowerCase(),
      );
      return txn.insert(
        _shelvesTable,
        <String, Object?>{
          'name': trimmed,
          'created_at': now,
        },
      );
    });
    _notifyUserDataChanged();
    return Shelf(id: id, name: trimmed, createdAt: now);
  }

  Future<void> renameShelf({
    required int shelfId,
    required String name,
  }) async {
    final db = await database;
    final trimmed = name.trim();
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.transaction((txn) async {
      final rows = await txn.query(
        _shelvesTable,
        columns: <String>['name'],
        where: 'id = ?',
        whereArgs: <Object?>[shelfId],
        limit: 1,
      );
      final oldName = (rows.firstOrNull?['name'] as String?)?.trim();
      if (oldName != null &&
          oldName.isNotEmpty &&
          oldName.toLowerCase() != trimmed.toLowerCase()) {
        await _recordTombstone(
          txn,
          entityType: _tombstoneShelf,
          entityKey: oldName.toLowerCase(),
          deletedAt: now,
        );
      }
      await _clearTombstone(
        txn,
        entityType: _tombstoneShelf,
        entityKey: trimmed.toLowerCase(),
      );
      await txn.update(
        _shelvesTable,
        <String, Object?>{'name': trimmed},
        where: 'id = ?',
        whereArgs: <Object?>[shelfId],
      );
    });
    _notifyUserDataChanged();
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
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.transaction((txn) async {
      final rows = await txn.query(
        _shelvesTable,
        columns: <String>['name'],
        where: 'id = ?',
        whereArgs: <Object?>[shelfId],
        limit: 1,
      );
      final name = (rows.firstOrNull?['name'] as String?)?.trim();
      if (name != null && name.isNotEmpty) {
        await _recordTombstone(
          txn,
          entityType: _tombstoneShelf,
          entityKey: name.toLowerCase(),
          deletedAt: now,
        );
      }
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
    _notifyUserDataChanged();
  }

  Future<void> setBookInShelf({
    required int shelfId,
    required String bookPath,
    required bool included,
  }) async {
    final db = await database;
    if (included) {
      final maxRows = await db.rawQuery(
        'SELECT COALESCE(MAX(position), -1) + 1 AS next_pos '
        'FROM $_shelfBooksTable WHERE shelf_id = ?',
        <Object?>[shelfId],
      );
      final nextPos = (maxRows.first['next_pos'] as num?)?.toInt() ?? 0;
      await db.insert(
        _shelfBooksTable,
        <String, Object?>{
          'shelf_id': shelfId,
          'book_path': bookPath,
          'added_at': DateTime.now().millisecondsSinceEpoch,
          'position': nextPos,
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
    _notifyUserDataChanged();
  }

  Future<void> reorderShelfBooks({
    required int shelfId,
    required List<String> orderedBookPaths,
  }) async {
    final db = await database;
    await db.transaction((txn) async {
      for (var i = 0; i < orderedBookPaths.length; i++) {
        await txn.update(
          _shelfBooksTable,
          <String, Object?>{'position': i},
          where: 'shelf_id = ? AND book_path = ?',
          whereArgs: <Object?>[shelfId, orderedBookPaths[i]],
        );
      }
    });
    _notifyUserDataChanged();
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
    final naturalKey =
        '${item.title.trim().toLowerCase()}|${(item.author ?? '').trim().toLowerCase()}';
    final id = await db.transaction((txn) async {
      await _clearTombstone(
        txn,
        entityType: _tombstoneWishlistItem,
        entityKey: naturalKey,
      );
      return txn.insert(_wishlistTable, item.toMap());
    });
    _notifyUserDataChanged();
    return item.copyWith(id: id);
  }

  Future<void> deleteWishlistItem(int id) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.transaction((txn) async {
      final rows = await txn.query(
        _wishlistTable,
        columns: <String>['title', 'author'],
        where: 'id = ?',
        whereArgs: <Object?>[id],
        limit: 1,
      );
      if (rows.isNotEmpty) {
        final title = (rows.first['title'] as String? ?? '').trim().toLowerCase();
        final author =
            (rows.first['author'] as String? ?? '').trim().toLowerCase();
        if (title.isNotEmpty) {
          await _recordTombstone(
            txn,
            entityType: _tombstoneWishlistItem,
            entityKey: '$title|$author',
            deletedAt: now,
          );
        }
      }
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
    _notifyUserDataChanged();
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
    _notifyUserDataChanged();
  }

  Future<void> updateWishlistLocalCoverPath({
    required int id,
    required String? localCoverPath,
  }) async {
    final db = await database;
    await db.update(
      _wishlistTable,
      <String, Object?>{'local_cover_path': localCoverPath},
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
    final id = await db.transaction((txn) async {
      await _clearTombstone(
        txn,
        entityType: _tombstoneWishlistFolder,
        entityKey: trimmed.toLowerCase(),
      );
      return txn.insert(
        _wishlistFoldersTable,
        <String, Object?>{
          'name': trimmed,
          'created_at': now,
        },
      );
    });
    _notifyUserDataChanged();
    return WishlistFolder(id: id, name: trimmed, createdAt: now);
  }

  Future<void> renameWishlistFolder({
    required int folderId,
    required String name,
  }) async {
    final db = await database;
    final trimmed = name.trim();
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.transaction((txn) async {
      final rows = await txn.query(
        _wishlistFoldersTable,
        columns: <String>['name'],
        where: 'id = ?',
        whereArgs: <Object?>[folderId],
        limit: 1,
      );
      final oldName = (rows.firstOrNull?['name'] as String?)?.trim();
      if (oldName != null &&
          oldName.isNotEmpty &&
          oldName.toLowerCase() != trimmed.toLowerCase()) {
        await _recordTombstone(
          txn,
          entityType: _tombstoneWishlistFolder,
          entityKey: oldName.toLowerCase(),
          deletedAt: now,
        );
      }
      await _clearTombstone(
        txn,
        entityType: _tombstoneWishlistFolder,
        entityKey: trimmed.toLowerCase(),
      );
      await txn.update(
        _wishlistFoldersTable,
        <String, Object?>{'name': trimmed},
        where: 'id = ?',
        whereArgs: <Object?>[folderId],
      );
    });
    _notifyUserDataChanged();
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
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.transaction((txn) async {
      final rows = await txn.query(
        _wishlistFoldersTable,
        columns: <String>['name'],
        where: 'id = ?',
        whereArgs: <Object?>[folderId],
        limit: 1,
      );
      final name = (rows.firstOrNull?['name'] as String?)?.trim();
      if (name != null && name.isNotEmpty) {
        await _recordTombstone(
          txn,
          entityType: _tombstoneWishlistFolder,
          entityKey: name.toLowerCase(),
          deletedAt: now,
        );
      }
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
    _notifyUserDataChanged();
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
    _notifyUserDataChanged();
  }

  Future<void> toggleFavorite({
    required String path,
    required bool isFavorite,
  }) async {
    final db = await database;
    await db.update(
      _booksTable,
      <String, Object?>{
        'is_favorite': isFavorite ? 1 : 0,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'path = ?',
      whereArgs: <Object?>[path],
    );
    _notifyUserDataChanged();
  }

  Future<void> clearAllCovers() async {
    final db = await database;
    await db.update(_booksTable, <String, Object?>{'cover_path': null});
  }

  /// Exporta todo o estado sincronizável (livros por fingerprint, prateleiras,
  /// marcadores, citações e lista de desejos) sem caminhos locais de arquivo.
  Future<CloudSyncData> exportCloudSyncData({
    CloudSettingsPayload? settings,
  }) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;

    final bookRows = await db.query(_booksTable);
    final historyRows = await db.query(_bookHistoryTable);
    final shelfRows = await db.query(
      _shelvesTable,
      orderBy: 'name COLLATE NOCASE ASC',
    );
    final shelfBookRows = await db.query(
      _shelfBooksTable,
      orderBy: 'position ASC, added_at ASC',
    );
    final bookmarkRows = await db.query(
      _bookmarksTable,
      orderBy: 'created_at ASC',
    );
    final quoteRows = await db.query(
      _quotesTable,
      orderBy: 'created_at ASC',
    );
    final wishlistRows = await db.query(
      _wishlistTable,
      orderBy: 'added_at ASC',
    );
    final wishlistFolderRows = await db.query(
      _wishlistFoldersTable,
      orderBy: 'name COLLATE NOCASE ASC',
    );
    final wishlistFolderItemRows = await db.query(_wishlistFolderItemsTable);
    final tombstoneRows = await db.query(_syncTombstonesTable);

    final deletedShelves = <String, int>{};
    final deletedBookmarks = <String, int>{};
    final deletedQuotes = <String, int>{};
    final deletedWishlistFolders = <String, int>{};
    final deletedWishlistItems = <String, int>{};
    for (final row in tombstoneRows) {
      final type = row['entity_type'] as String?;
      final key = (row['entity_key'] as String?)?.trim();
      final ts = (row['deleted_at'] as num?)?.toInt() ?? 0;
      if (key == null || key.isEmpty || ts <= 0) continue;
      switch (type) {
        case _tombstoneShelf:
          deletedShelves[key] = ts;
        case _tombstoneBookmark:
          deletedBookmarks[key] = ts;
        case _tombstoneQuote:
          deletedQuotes[key] = ts;
        case _tombstoneWishlistFolder:
          deletedWishlistFolders[key] = ts;
        case _tombstoneWishlistItem:
          deletedWishlistItems[key] = ts;
      }
    }

    final shelfNameById = <int, String>{};
    for (final row in shelfRows) {
      final id = (row['id'] as num?)?.toInt();
      final name = (row['name'] as String?)?.trim();
      if (id != null && name != null && name.isNotEmpty) {
        shelfNameById[id] = name;
      }
    }

    final fpByBookPath = <String, String>{};
    for (final row in bookRows) {
      final path = row['path'] as String?;
      final fp = (row['file_fingerprint'] as String?)?.trim();
      if (path != null && fp != null && fp.isNotEmpty) {
        fpByBookPath[path] = fp;
      }
    }

    final shelfNamesByBookPath = <String, List<String>>{};
    final shelfFingerprintsByShelfId = <int, List<String>>{};
    for (final row in shelfBookRows) {
      final shelfId = (row['shelf_id'] as num?)?.toInt();
      final bookPath = row['book_path'] as String?;
      if (shelfId == null || bookPath == null) continue;
      final shelfName = shelfNameById[shelfId];
      if (shelfName != null) {
        final list = shelfNamesByBookPath.putIfAbsent(
          bookPath,
          () => <String>[],
        );
        if (!list.contains(shelfName)) list.add(shelfName);
      }
      final fp = fpByBookPath[bookPath];
      if (fp != null && fp.isNotEmpty) {
        final fpList = shelfFingerprintsByShelfId.putIfAbsent(
          shelfId,
          () => <String>[],
        );
        if (!fpList.contains(fp)) fpList.add(fp);
      }
    }

    final booksMap = <String, CloudBookEntry>{};

    for (final row in historyRows) {
      final fp = (row['fingerprint'] as String?)?.trim();
      if (fp == null || fp.isEmpty) continue;
      final shelfNames = <String>[];
      final rawShelfJson = row['shelf_ids_json'] as String?;
      if (rawShelfJson != null && rawShelfJson.isNotEmpty) {
        try {
          final decoded = jsonDecode(rawShelfJson);
          if (decoded is List) {
            for (final idVal in decoded) {
              if (idVal is num) {
                final name = shelfNameById[idVal.toInt()];
                if (name != null && !shelfNames.contains(name)) {
                  shelfNames.add(name);
                }
              }
            }
          }
        } catch (_) {}
      }
      booksMap[fp] = CloudBookEntry(
        fingerprint: fp,
        title: (row['title'] as String? ?? '').trim(),
        pageCount: (row['page_count'] as num?)?.toInt() ?? 0,
        currentPage: (row['current_page'] as num?)?.toInt() ?? 1,
        chapterProgress: (row['chapter_progress'] as num?)?.toDouble() ?? 0.0,
        lastReadAt: (row['last_read_at'] as num?)?.toInt(),
        author: row['author'] as String?,
        synopsis: row['synopsis'] as String?,
        genre: row['genre'] as String?,
        series: row['series'] as String?,
        seriesIndex: (row['series_index'] as num?)?.toDouble(),
        publishedYear: (row['published_year'] as num?)?.toInt(),
        rating: (row['rating'] as num?)?.toDouble(),
        ratingsCount: (row['ratings_count'] as num?)?.toInt(),
        isFavorite: ((row['is_favorite'] as num?)?.toInt() ?? 0) == 1,
        isRead: ((row['is_read'] as num?)?.toInt() ?? 0) == 1,
        finishedAt: (row['finished_at'] as num?)?.toInt(),
        isHidden: ((row['is_hidden'] as num?)?.toInt() ?? 0) == 1,
        shelfNames: shelfNames,
        updatedAt: (row['updated_at'] as num?)?.toInt() ?? 0,
      );
    }

    for (final row in bookRows) {
      final fp = (row['file_fingerprint'] as String?)?.trim();
      if (fp == null || fp.isEmpty) continue;
      final path = row['path'] as String? ?? '';
      final shelfNames = List<String>.from(
        shelfNamesByBookPath[path] ?? const <String>[],
      );
      final prev = booksMap[fp];
      final rowUpdatedAt = (row['updated_at'] as num?)?.toInt() ?? 0;
      final lastReadAt = (row['last_read_at'] as num?)?.toInt();
      final finishedAt = (row['finished_at'] as num?)?.toInt();
      final isFavorite = ((row['is_favorite'] as num?)?.toInt() ?? 0) == 1;
      final isRead = ((row['is_read'] as num?)?.toInt() ?? 0) == 1;
      final isHidden = ((row['is_hidden'] as num?)?.toInt() ?? 0) == 1;
      final currentPage = (row['current_page'] as num?)?.toInt() ?? 1;

      var effectiveUpdatedAt = math.max(
        rowUpdatedAt,
        math.max(
          lastReadAt ?? 0,
          math.max(finishedAt ?? 0, prev?.updatedAt ?? 0),
        ),
      );
      final hasUserData = lastReadAt != null ||
          currentPage > 1 ||
          isFavorite ||
          isRead ||
          isHidden ||
          shelfNames.isNotEmpty ||
          (row['author'] as String?)?.isNotEmpty == true ||
          (row['synopsis'] as String?)?.isNotEmpty == true ||
          (row['genre'] as String?)?.isNotEmpty == true ||
          (row['series'] as String?)?.isNotEmpty == true ||
          row['published_year'] != null ||
          row['rating'] != null;
      if (effectiveUpdatedAt == 0 && hasUserData) {
        effectiveUpdatedAt = (row['modified_at'] as num?)?.toInt() ?? 1;
      }

      booksMap[fp] = CloudBookEntry(
        fingerprint: fp,
        title: (row['title'] as String? ?? '').trim(),
        pageCount: (row['page_count'] as num?)?.toInt() ?? 0,
        currentPage: currentPage,
        chapterProgress: (row['chapter_progress'] as num?)?.toDouble() ?? 0.0,
        lastReadAt: lastReadAt,
        author: row['author'] as String?,
        synopsis: row['synopsis'] as String?,
        genre: row['genre'] as String?,
        series: row['series'] as String?,
        seriesIndex: (row['series_index'] as num?)?.toDouble(),
        publishedYear: (row['published_year'] as num?)?.toInt(),
        rating: (row['rating'] as num?)?.toDouble(),
        ratingsCount: (row['ratings_count'] as num?)?.toInt(),
        isFavorite: isFavorite,
        isRead: isRead || (prev?.isRead ?? false),
        finishedAt: finishedAt ?? prev?.finishedAt,
        isHidden: isHidden,
        shelfNames: shelfNames,
        updatedAt: effectiveUpdatedAt,
      );
    }

    final shelves = <CloudShelfEntry>[];
    for (final row in shelfRows) {
      final id = (row['id'] as num?)?.toInt();
      final name = (row['name'] as String?)?.trim();
      if (id == null || name == null || name.isEmpty) continue;
      final fps = List<String>.from(
        shelfFingerprintsByShelfId[id] ?? const <String>[],
      );
      for (final book in booksMap.values) {
        if (book.shelfNames.any((n) => n.toLowerCase() == name.toLowerCase()) &&
            !fps.contains(book.fingerprint)) {
          fps.add(book.fingerprint);
        }
      }
      shelves.add(
        CloudShelfEntry(
          name: name,
          createdAt: (row['created_at'] as num?)?.toInt() ?? 0,
          bookFingerprints: fps,
        ),
      );
    }

    final bookmarks = <CloudBookmarkEntry>[];
    final seenBookmarks = <String>{};
    for (final row in bookmarkRows) {
      final rawFp = (row['book_fingerprint'] as String?)?.trim();
      final bookPath = row['book_path'] as String? ?? '';
      final fp = (rawFp != null && rawFp.isNotEmpty)
          ? rawFp
          : (fpByBookPath[bookPath] ?? '');
      if (fp.isEmpty) continue;
      final entry = CloudBookmarkEntry(
        bookFingerprint: fp,
        pageNumber: (row['page_number'] as num?)?.toInt() ?? 1,
        chapterProgress: (row['chapter_progress'] as num?)?.toDouble() ?? 0.0,
        label: (row['label'] as String? ?? '').trim(),
        createdAt: (row['created_at'] as num?)?.toInt() ?? 0,
      );
      if (seenBookmarks.add(entry.dedupeKey)) {
        bookmarks.add(entry);
      }
    }

    final quotes = <CloudQuoteEntry>[];
    final seenQuotes = <String>{};
    for (final row in quoteRows) {
      final rawFp = (row['book_fingerprint'] as String?)?.trim();
      final bookPath = row['book_path'] as String? ?? '';
      final fp = (rawFp != null && rawFp.isNotEmpty)
          ? rawFp
          : (fpByBookPath[bookPath] ?? '');
      final quoteText = (row['quote_text'] as String? ?? '').trim();
      if (fp.isEmpty || quoteText.isEmpty) continue;
      final rawNote = (row['note'] as String?)?.trim();
      final entry = CloudQuoteEntry(
        bookFingerprint: fp,
        pageNumber: (row['page_number'] as num?)?.toInt() ?? 1,
        chapterProgress: (row['chapter_progress'] as num?)?.toDouble() ?? 0.0,
        quoteText: quoteText,
        note: (rawNote == null || rawNote.isEmpty) ? null : rawNote,
        color: (row['color'] as String? ?? 'yellow').trim(),
        createdAt: (row['created_at'] as num?)?.toInt() ?? 0,
      );
      if (seenQuotes.add(entry.dedupeKey)) {
        quotes.add(entry);
      }
    }

    final wishlistFolderNameById = <int, String>{};
    final wishlistFolders = <CloudWishlistFolderEntry>[];
    for (final row in wishlistFolderRows) {
      final id = (row['id'] as num?)?.toInt();
      final name = (row['name'] as String?)?.trim();
      if (id == null || name == null || name.isEmpty) continue;
      wishlistFolderNameById[id] = name;
      wishlistFolders.add(
        CloudWishlistFolderEntry(
          name: name,
          createdAt: (row['created_at'] as num?)?.toInt() ?? 0,
        ),
      );
    }

    final folderNamesByWishlistItemId = <int, List<String>>{};
    for (final row in wishlistFolderItemRows) {
      final folderId = (row['folder_id'] as num?)?.toInt();
      final itemId = (row['item_id'] as num?)?.toInt();
      if (folderId == null || itemId == null) continue;
      final folderName = wishlistFolderNameById[folderId];
      if (folderName == null) continue;
      final list = folderNamesByWishlistItemId.putIfAbsent(
        itemId,
        () => <String>[],
      );
      if (!list.contains(folderName)) list.add(folderName);
    }

    final wishlistItems = <CloudWishlistItemEntry>[];
    for (final row in wishlistRows) {
      final id = (row['id'] as num?)?.toInt();
      final title = (row['title'] as String? ?? '').trim();
      if (title.isEmpty) continue;
      wishlistItems.add(
        CloudWishlistItemEntry(
          title: title,
          author: row['author'] as String?,
          synopsis: row['synopsis'] as String?,
          genre: row['genre'] as String?,
          series: row['series'] as String?,
          seriesIndex: (row['series_index'] as num?)?.toDouble(),
          publishedYear: (row['published_year'] as num?)?.toInt(),
          rating: (row['rating'] as num?)?.toDouble(),
          ratingsCount: (row['ratings_count'] as num?)?.toInt(),
          coverUrl: row['cover_url'] as String?,
          source: (row['source'] as String? ?? 'Catálogo online').trim(),
          isFavorite: ((row['is_favorite'] as num?)?.toInt() ?? 0) == 1,
          addedAt: (row['added_at'] as num?)?.toInt() ?? 0,
          folderNames: id == null
              ? const <String>[]
              : List<String>.from(
                  folderNamesByWishlistItemId[id] ?? const <String>[],
                ),
        ),
      );
    }

    return CloudSyncData(
      updatedAt: now,
      books: booksMap,
      shelves: shelves,
      bookmarks: bookmarks,
      quotes: quotes,
      wishlistItems: wishlistItems,
      wishlistFolders: wishlistFolders,
      deletedShelves: deletedShelves,
      deletedBookmarks: deletedBookmarks,
      deletedQuotes: deletedQuotes,
      deletedWishlistFolders: deletedWishlistFolders,
      deletedWishlistItems: deletedWishlistItems,
      settings: settings,
    );
  }

  /// Mescla um snapshot remoto no banco local sem perder caminhos locais nem
  /// regredir registros de leitura concluída (`is_read` / `finished_at`).
  /// Retorna `true` se houve alteração no banco local.
  Future<bool> mergeCloudSyncData(CloudSyncData remote) async {
    if (remote.isEmpty) return false;
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    var changed = false;

    await db.transaction((txn) async {
      // 0. Carregar e mesclar tombstones de exclusão (local + remoto).
      final tombstoneRows = await txn.query(_syncTombstonesTable);
      final tombstones = <String, Map<String, int>>{
        _tombstoneShelf: <String, int>{},
        _tombstoneBookmark: <String, int>{},
        _tombstoneQuote: <String, int>{},
        _tombstoneWishlistFolder: <String, int>{},
        _tombstoneWishlistItem: <String, int>{},
      };
      for (final row in tombstoneRows) {
        final type = row['entity_type'] as String?;
        final key = (row['entity_key'] as String?)?.trim();
        final ts = (row['deleted_at'] as num?)?.toInt() ?? 0;
        if (type != null &&
            key != null &&
            key.isNotEmpty &&
            ts > 0 &&
            tombstones.containsKey(type)) {
          tombstones[type]![key] = ts;
        }
      }

      Future<void> mergeRemoteTombstones(
        String type,
        Map<String, int> incoming,
      ) async {
        final target = tombstones[type]!;
        for (final entry in incoming.entries) {
          final key = entry.key.trim();
          final ts = entry.value;
          if (key.isEmpty || ts <= 0) continue;
          final current = target[key] ?? 0;
          if (ts > current) {
            target[key] = ts;
            await _recordTombstone(
              txn,
              entityType: type,
              entityKey: key,
              deletedAt: ts,
            );
          }
        }
      }

      await mergeRemoteTombstones(_tombstoneShelf, remote.deletedShelves);
      await mergeRemoteTombstones(_tombstoneBookmark, remote.deletedBookmarks);
      await mergeRemoteTombstones(_tombstoneQuote, remote.deletedQuotes);
      await mergeRemoteTombstones(
        _tombstoneWishlistFolder,
        remote.deletedWishlistFolders,
      );
      await mergeRemoteTombstones(
        _tombstoneWishlistItem,
        remote.deletedWishlistItems,
      );

      bool isTombstoned(String type, String key, [int createdAt = 0]) {
        final deletedAt = tombstones[type]?[key];
        if (deletedAt == null) return false;
        return createdAt <= 0 || deletedAt >= createdAt;
      }

      // 1. Aplicar exclusões e garantir prateleiras válidas referenciadas pelo remoto.
      final shelfRows = await txn.query(_shelvesTable);
      final shelfIdByLowerName = <String, int>{};
      for (final row in shelfRows) {
        final id = (row['id'] as num?)?.toInt();
        final name = (row['name'] as String?)?.trim();
        final createdAt = (row['created_at'] as num?)?.toInt() ?? 0;
        if (id == null || name == null || name.isEmpty) continue;
        final lower = name.toLowerCase();
        if (isTombstoned(_tombstoneShelf, lower, createdAt)) {
          await txn.delete(
            _shelfBooksTable,
            where: 'shelf_id = ?',
            whereArgs: <Object?>[id],
          );
          await txn.delete(
            _shelvesTable,
            where: 'id = ?',
            whereArgs: <Object?>[id],
          );
          changed = true;
          continue;
        }
        if (tombstones[_tombstoneShelf]!.containsKey(lower)) {
          tombstones[_tombstoneShelf]!.remove(lower);
          await _clearTombstone(
            txn,
            entityType: _tombstoneShelf,
            entityKey: lower,
          );
        }
        shelfIdByLowerName[lower] = id;
      }

      Future<int?> ensureShelf(
        String rawName, {
        int? createdAt,
        bool allowIfTombstoneAbsentOnly = false,
      }) async {
        final trimmed = rawName.trim();
        if (trimmed.isEmpty) return null;
        final lower = trimmed.toLowerCase();
        final existingId = shelfIdByLowerName[lower];
        if (existingId != null) return existingId;
        if (allowIfTombstoneAbsentOnly &&
            tombstones[_tombstoneShelf]!.containsKey(lower)) {
          return null;
        }
        if (isTombstoned(_tombstoneShelf, lower, createdAt ?? 0)) {
          return null;
        }
        if (tombstones[_tombstoneShelf]!.containsKey(lower)) {
          tombstones[_tombstoneShelf]!.remove(lower);
          await _clearTombstone(
            txn,
            entityType: _tombstoneShelf,
            entityKey: lower,
          );
        }
        final id = await txn.insert(
          _shelvesTable,
          <String, Object?>{
            'name': trimmed,
            'created_at': (createdAt != null && createdAt > 0) ? createdAt : now,
          },
        );
        shelfIdByLowerName[lower] = id;
        changed = true;
        return id;
      }

      for (final remoteShelf in remote.shelves) {
        await ensureShelf(remoteShelf.name, createdAt: remoteShelf.createdAt);
      }
      for (final remoteBook in remote.books.values) {
        for (final shelfName in remoteBook.shelfNames) {
          await ensureShelf(shelfName, allowIfTombstoneAbsentOnly: true);
        }
      }

      // 2. Carregar estado local de livros, histórico e vínculos de prateleiras.
      final bookRows = await txn.query(_booksTable);
      final historyRows = await txn.query(_bookHistoryTable);
      final shelfBookRows = await txn.query(_shelfBooksTable);

      final booksByFp = <String, List<Map<String, Object?>>>{};
      final fpByPath = <String, String>{};
      for (final row in bookRows) {
        final path = row['path'] as String?;
        final fp = (row['file_fingerprint'] as String?)?.trim();
        if (path != null && fp != null && fp.isNotEmpty) {
          fpByPath[path] = fp;
          booksByFp.putIfAbsent(fp, () => <Map<String, Object?>>[]).add(row);
        }
      }

      final historyByFp = <String, Map<String, Object?>>{};
      for (final row in historyRows) {
        final fp = (row['fingerprint'] as String?)?.trim();
        if (fp != null && fp.isNotEmpty) {
          historyByFp[fp] = row;
        }
      }

      final shelfIdsByBookPath = <String, Set<int>>{};
      final maxPosByShelfId = <int, int>{};
      for (final row in shelfBookRows) {
        final shelfId = (row['shelf_id'] as num?)?.toInt();
        final bookPath = row['book_path'] as String?;
        final pos = (row['position'] as num?)?.toInt() ?? 0;
        if (shelfId == null || bookPath == null) continue;
        shelfIdsByBookPath.putIfAbsent(bookPath, () => <int>{}).add(shelfId);
        final prevMax = maxPosByShelfId[shelfId] ?? -1;
        if (pos > prevMax) maxPosByShelfId[shelfId] = pos;
      }

      Future<void> addBookPathToShelf(int shelfId, String bookPath) async {
        final existing = shelfIdsByBookPath.putIfAbsent(
          bookPath,
          () => <int>{},
        );
        if (existing.contains(shelfId)) return;
        final nextPos = (maxPosByShelfId[shelfId] ?? -1) + 1;
        maxPosByShelfId[shelfId] = nextPos;
        await txn.insert(
          _shelfBooksTable,
          <String, Object?>{
            'shelf_id': shelfId,
            'book_path': bookPath,
            'added_at': now,
            'position': nextPos,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        existing.add(shelfId);
        changed = true;
      }

      // 3. Mesclar livros por fingerprint.
      for (final remoteBook in remote.books.values) {
        final fp = remoteBook.fingerprint.trim();
        if (fp.isEmpty) continue;

        final localHistory = historyByFp[fp];
        final localBooks =
            booksByFp[fp] ?? const <Map<String, Object?>>[];
        final remoteShelfIds = <int>{
          for (final name in remoteBook.shelfNames)
            if (shelfIdByLowerName.containsKey(name.trim().toLowerCase()))
              shelfIdByLowerName[name.trim().toLowerCase()]!,
        };

        if (localHistory == null && localBooks.isEmpty) {
          await txn.insert(
            _bookHistoryTable,
            <String, Object?>{
              'fingerprint': fp,
              'title': remoteBook.title,
              'page_count': remoteBook.pageCount,
              'current_page': remoteBook.currentPage,
              'chapter_progress': remoteBook.chapterProgress,
              'last_read_at': remoteBook.lastReadAt,
              'custom_cover_path': null,
              'author': remoteBook.author,
              'synopsis': remoteBook.synopsis,
              'genre': remoteBook.genre,
              'series': remoteBook.series,
              'series_index': remoteBook.seriesIndex,
              'published_year': remoteBook.publishedYear,
              'rating': remoteBook.rating,
              'ratings_count': remoteBook.ratingsCount,
              'is_favorite': remoteBook.isFavorite ? 1 : 0,
              'is_read': remoteBook.isRead ? 1 : 0,
              'finished_at': remoteBook.finishedAt,
              'is_hidden': remoteBook.isHidden ? 1 : 0,
              'shelf_ids_json': jsonEncode(remoteShelfIds.toList()),
              'updated_at': remoteBook.updatedAt > 0 ? remoteBook.updatedAt : now,
            },
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
          changed = true;
          continue;
        }

        final primaryLocal = localBooks.isNotEmpty ? localBooks.first : localHistory!;
        var localUpdatedAt = (localHistory?['updated_at'] as num?)?.toInt() ?? 0;
        for (final row in localBooks) {
          final ts = math.max(
            (row['updated_at'] as num?)?.toInt() ?? 0,
            math.max(
              (row['last_read_at'] as num?)?.toInt() ?? 0,
              (row['finished_at'] as num?)?.toInt() ?? 0,
            ),
          );
          if (ts > localUpdatedAt) localUpdatedAt = ts;
        }

        final remoteWins = remoteBook.updatedAt > localUpdatedAt;

        final localIsRead =
            ((localHistory?['is_read'] as num?)?.toInt() ?? 0) == 1 ||
            localBooks.any((r) => ((r['is_read'] as num?)?.toInt() ?? 0) == 1);
        final localFinishedAt = localBooks
                .map((r) => (r['finished_at'] as num?)?.toInt())
                .whereType<int>()
                .firstOrNull ??
            (localHistory?['finished_at'] as num?)?.toInt();

        final mergedIsRead = localIsRead || remoteBook.isRead;
        final mergedFinishedAt = mergedIsRead
            ? (remoteWins
                  ? (remoteBook.finishedAt ?? localFinishedAt)
                  : (localFinishedAt ?? remoteBook.finishedAt))
            : null;

        final localLastReadAt =
            (primaryLocal['last_read_at'] as num?)?.toInt();
        final localCurrentPage =
            (primaryLocal['current_page'] as num?)?.toInt() ?? 1;
        final localPageCount =
            (primaryLocal['page_count'] as num?)?.toInt() ?? 0;
        final localChapterProgress =
            (primaryLocal['chapter_progress'] as num?)?.toDouble() ?? 0.0;

        final localUntouchedProgress =
            localLastReadAt == null && localCurrentPage <= 1;
        final remoteHasProgress =
            remoteBook.lastReadAt != null || remoteBook.currentPage > 1;
        final takeRemoteProgress =
            remoteWins || (localUntouchedProgress && remoteHasProgress);

        final mergedPageCount = takeRemoteProgress && remoteBook.pageCount > 0
            ? remoteBook.pageCount
            : (localPageCount > 0 ? localPageCount : remoteBook.pageCount);
        final mergedCurrentPage = takeRemoteProgress
            ? remoteBook.currentPage
            : localCurrentPage;
        final mergedChapterProgress = takeRemoteProgress
            ? remoteBook.chapterProgress
            : localChapterProgress;
        final mergedLastReadAt = takeRemoteProgress
            ? (remoteBook.lastReadAt ?? localLastReadAt)
            : (localLastReadAt ?? remoteBook.lastReadAt);

        String pickTitle() {
          final localTitle = (primaryLocal['title'] as String? ?? '').trim();
          if (remoteWins && remoteBook.title.isNotEmpty) {
            return remoteBook.title;
          }
          return localTitle.isNotEmpty ? localTitle : remoteBook.title;
        }

        String? pickString(String? localVal, String? remoteVal) {
          final l = localVal?.trim();
          final r = remoteVal?.trim();
          if (remoteWins) {
            return (r != null && r.isNotEmpty)
                ? r
                : ((l != null && l.isNotEmpty) ? l : null);
          }
          return (l != null && l.isNotEmpty)
              ? l
              : ((r != null && r.isNotEmpty) ? r : null);
        }

        final mergedTitle = pickTitle();
        final mergedAuthor =
            pickString(primaryLocal['author'] as String?, remoteBook.author);
        final mergedSynopsis = pickString(
          primaryLocal['synopsis'] as String?,
          remoteBook.synopsis,
        );
        final mergedGenre =
            pickString(primaryLocal['genre'] as String?, remoteBook.genre);
        final mergedSeries =
            pickString(primaryLocal['series'] as String?, remoteBook.series);
        final localSeriesIndex =
            (primaryLocal['series_index'] as num?)?.toDouble();
        final mergedSeriesIndex = remoteWins
            ? (remoteBook.seriesIndex ?? localSeriesIndex)
            : (localSeriesIndex ?? remoteBook.seriesIndex);
        final localPublishedYear =
            (primaryLocal['published_year'] as num?)?.toInt();
        final mergedPublishedYear = remoteWins
            ? (remoteBook.publishedYear ?? localPublishedYear)
            : (localPublishedYear ?? remoteBook.publishedYear);
        final localRating = (primaryLocal['rating'] as num?)?.toDouble();
        final mergedRating = remoteWins
            ? (remoteBook.rating ?? localRating)
            : (localRating ?? remoteBook.rating);
        final localRatingsCount =
            (primaryLocal['ratings_count'] as num?)?.toInt();
        final mergedRatingsCount = remoteWins
            ? (remoteBook.ratingsCount ?? localRatingsCount)
            : (localRatingsCount ?? remoteBook.ratingsCount);

        final localFavorite =
            ((primaryLocal['is_favorite'] as num?)?.toInt() ?? 0) == 1;
        final mergedFavorite =
            remoteWins ? remoteBook.isFavorite : localFavorite;
        final localHidden =
            ((primaryLocal['is_hidden'] as num?)?.toInt() ?? 0) == 1;
        final mergedHidden = remoteWins ? remoteBook.isHidden : localHidden;
        final mergedUpdatedAt = math.max(localUpdatedAt, remoteBook.updatedAt);

        final localHistoryShelfIds = <int>{};
        final rawShelfJson = localHistory?['shelf_ids_json'] as String?;
        if (rawShelfJson != null && rawShelfJson.isNotEmpty) {
          try {
            final decoded = jsonDecode(rawShelfJson);
            if (decoded is List) {
              for (final idVal in decoded) {
                if (idVal is num) localHistoryShelfIds.add(idVal.toInt());
              }
            }
          } catch (_) {}
        }
        final mergedShelfIds = <int>{...localHistoryShelfIds, ...remoteShelfIds};
        for (final bookRow in localBooks) {
          final path = bookRow['path'] as String?;
          if (path != null) {
            mergedShelfIds.addAll(shelfIdsByBookPath[path] ?? const <int>{});
          }
        }

        for (final bookRow in localBooks) {
          final path = bookRow['path'] as String?;
          if (path == null) continue;

          final needsBookUpdate =
              (bookRow['title'] as String? ?? '') != mergedTitle ||
              ((bookRow['page_count'] as num?)?.toInt() ?? 0) != mergedPageCount ||
              ((bookRow['current_page'] as num?)?.toInt() ?? 1) !=
                  mergedCurrentPage ||
              ((bookRow['chapter_progress'] as num?)?.toDouble() ?? 0.0) !=
                  mergedChapterProgress ||
              (bookRow['last_read_at'] as num?)?.toInt() != mergedLastReadAt ||
              (bookRow['author'] as String?) != mergedAuthor ||
              (bookRow['synopsis'] as String?) != mergedSynopsis ||
              (bookRow['genre'] as String?) != mergedGenre ||
              (bookRow['series'] as String?) != mergedSeries ||
              (bookRow['series_index'] as num?)?.toDouble() !=
                  mergedSeriesIndex ||
              (bookRow['published_year'] as num?)?.toInt() !=
                  mergedPublishedYear ||
              (bookRow['rating'] as num?)?.toDouble() != mergedRating ||
              (bookRow['ratings_count'] as num?)?.toInt() !=
                  mergedRatingsCount ||
              (((bookRow['is_favorite'] as num?)?.toInt() ?? 0) == 1) !=
                  mergedFavorite ||
              (((bookRow['is_read'] as num?)?.toInt() ?? 0) == 1) !=
                  mergedIsRead ||
              (bookRow['finished_at'] as num?)?.toInt() != mergedFinishedAt ||
              (((bookRow['is_hidden'] as num?)?.toInt() ?? 0) == 1) !=
                  mergedHidden;

          if (needsBookUpdate) {
            await txn.update(
              _booksTable,
              <String, Object?>{
                'title': mergedTitle,
                'page_count': mergedPageCount,
                'current_page': mergedCurrentPage,
                'chapter_progress': mergedChapterProgress,
                'last_read_at': mergedLastReadAt,
                'author': mergedAuthor,
                'synopsis': mergedSynopsis,
                'genre': mergedGenre,
                'series': mergedSeries,
                'series_index': mergedSeriesIndex,
                'published_year': mergedPublishedYear,
                'rating': mergedRating,
                'ratings_count': mergedRatingsCount,
                'is_favorite': mergedFavorite ? 1 : 0,
                'is_read': mergedIsRead ? 1 : 0,
                'finished_at': mergedFinishedAt,
                'is_hidden': mergedHidden ? 1 : 0,
                'updated_at': mergedUpdatedAt > 0 ? mergedUpdatedAt : now,
              },
              where: 'path = ?',
              whereArgs: <Object?>[path],
            );
            changed = true;
          }

          for (final shelfId in mergedShelfIds) {
            await addBookPathToShelf(shelfId, path);
          }
        }

        if (localHistory != null || localBooks.isEmpty) {
          final nextShelfJson = jsonEncode(mergedShelfIds.toList());
          final needsHistoryUpdate =
              localHistory == null ||
              (localHistory['title'] as String? ?? '') != mergedTitle ||
              ((localHistory['current_page'] as num?)?.toInt() ?? 1) !=
                  mergedCurrentPage ||
              (((localHistory['is_read'] as num?)?.toInt() ?? 0) == 1) !=
                  mergedIsRead ||
              (localHistory['finished_at'] as num?)?.toInt() !=
                  mergedFinishedAt ||
              (((localHistory['is_favorite'] as num?)?.toInt() ?? 0) == 1) !=
                  mergedFavorite ||
              (localHistory['shelf_ids_json'] as String?) != nextShelfJson;

          if (needsHistoryUpdate) {
            await txn.insert(
              _bookHistoryTable,
              <String, Object?>{
                'fingerprint': fp,
                'title': mergedTitle,
                'page_count': mergedPageCount,
                'current_page': mergedCurrentPage,
                'chapter_progress': mergedChapterProgress,
                'last_read_at': mergedLastReadAt,
                'custom_cover_path':
                    localHistory?['custom_cover_path'] as String?,
                'author': mergedAuthor,
                'synopsis': mergedSynopsis,
                'genre': mergedGenre,
                'series': mergedSeries,
                'series_index': mergedSeriesIndex,
                'published_year': mergedPublishedYear,
                'rating': mergedRating,
                'ratings_count': mergedRatingsCount,
                'is_favorite': mergedFavorite ? 1 : 0,
                'is_read': mergedIsRead ? 1 : 0,
                'finished_at': mergedFinishedAt,
                'is_hidden': mergedHidden ? 1 : 0,
                'shelf_ids_json': nextShelfJson,
                'updated_at': mergedUpdatedAt > 0 ? mergedUpdatedAt : now,
              },
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
            changed = true;
          }
        }
      }

      // 4. Garantir vínculos das prateleiras remotas para livros locais existentes.
      for (final remoteShelf in remote.shelves) {
        final shelfId = shelfIdByLowerName[remoteShelf.name.trim().toLowerCase()];
        if (shelfId == null) continue;
        for (final fp in remoteShelf.bookFingerprints) {
          final matchingBooks = booksByFp[fp];
          if (matchingBooks != null) {
            for (final bookRow in matchingBooks) {
              final path = bookRow['path'] as String?;
              if (path != null) {
                await addBookPathToShelf(shelfId, path);
              }
            }
          }
        }
      }

      // 5. Mesclar marcadores sem duplicação e respeitando tombstones.
      final existingBookmarkRows = await txn.query(_bookmarksTable);
      final existingBookmarkKeys = <String>{};
      for (final row in existingBookmarkRows) {
        final id = (row['id'] as num?)?.toInt();
        final rawFp = (row['book_fingerprint'] as String?)?.trim();
        final path = row['book_path'] as String? ?? '';
        final fp = (rawFp != null && rawFp.isNotEmpty)
            ? rawFp
            : (fpByPath[path] ?? '');
        final page = (row['page_number'] as num?)?.toInt() ?? 1;
        final createdAt = (row['created_at'] as num?)?.toInt() ?? 0;
        final label = (row['label'] as String? ?? '').trim();
        final key = '$fp|$page|$createdAt|$label';
        if (id != null &&
            fp.isNotEmpty &&
            tombstones[_tombstoneBookmark]!.containsKey(key)) {
          await txn.delete(
            _bookmarksTable,
            where: 'id = ?',
            whereArgs: <Object?>[id],
          );
          changed = true;
          continue;
        }
        existingBookmarkKeys.add(key);
      }
      for (final remoteBm in remote.bookmarks) {
        if (remoteBm.bookFingerprint.isEmpty) continue;
        if (tombstones[_tombstoneBookmark]!.containsKey(remoteBm.dedupeKey)) {
          continue;
        }
        if (!existingBookmarkKeys.add(remoteBm.dedupeKey)) continue;
        final localPath =
            (booksByFp[remoteBm.bookFingerprint]?.firstOrNull?['path']
                    as String?) ??
                '';
        await txn.insert(
          _bookmarksTable,
          <String, Object?>{
            'book_path': localPath,
            'book_fingerprint': remoteBm.bookFingerprint,
            'page_number': remoteBm.pageNumber,
            'chapter_progress': remoteBm.chapterProgress,
            'label': remoteBm.label,
            'created_at': remoteBm.createdAt,
          },
        );
        changed = true;
      }

      // 6. Mesclar citações sem duplicação e respeitando tombstones.
      final existingQuoteRows = await txn.query(_quotesTable);
      final existingQuoteKeys = <String>{};
      for (final row in existingQuoteRows) {
        final id = (row['id'] as num?)?.toInt();
        final rawFp = (row['book_fingerprint'] as String?)?.trim();
        final path = row['book_path'] as String? ?? '';
        final fp = (rawFp != null && rawFp.isNotEmpty)
            ? rawFp
            : (fpByPath[path] ?? '');
        final page = (row['page_number'] as num?)?.toInt() ?? 1;
        final createdAt = (row['created_at'] as num?)?.toInt() ?? 0;
        final quoteText = (row['quote_text'] as String? ?? '').trim();
        final key = '$fp|$page|$createdAt|$quoteText';
        if (id != null &&
            fp.isNotEmpty &&
            tombstones[_tombstoneQuote]!.containsKey(key)) {
          await txn.delete(
            _quotesTable,
            where: 'id = ?',
            whereArgs: <Object?>[id],
          );
          changed = true;
          continue;
        }
        existingQuoteKeys.add(key);
      }
      for (final remoteQuote in remote.quotes) {
        if (remoteQuote.bookFingerprint.isEmpty ||
            remoteQuote.quoteText.isEmpty) {
          continue;
        }
        if (tombstones[_tombstoneQuote]!.containsKey(remoteQuote.dedupeKey)) {
          continue;
        }
        if (!existingQuoteKeys.add(remoteQuote.dedupeKey)) continue;
        final localPath =
            (booksByFp[remoteQuote.bookFingerprint]?.firstOrNull?['path']
                    as String?) ??
                '';
        await txn.insert(
          _quotesTable,
          <String, Object?>{
            'book_path': localPath,
            'book_fingerprint': remoteQuote.bookFingerprint,
            'page_number': remoteQuote.pageNumber,
            'chapter_progress': remoteQuote.chapterProgress,
            'quote_text': remoteQuote.quoteText,
            'note': remoteQuote.note,
            'color': remoteQuote.color,
            'created_at': remoteQuote.createdAt,
          },
        );
        changed = true;
      }

      // 7. Mesclar pastas e itens da lista de desejos respeitando tombstones.
      final existingWishlistFolderRows = await txn.query(_wishlistFoldersTable);
      final wishlistFolderIdByLowerName = <String, int>{};
      for (final row in existingWishlistFolderRows) {
        final id = (row['id'] as num?)?.toInt();
        final name = (row['name'] as String?)?.trim();
        final createdAt = (row['created_at'] as num?)?.toInt() ?? 0;
        if (id == null || name == null || name.isEmpty) continue;
        final lower = name.toLowerCase();
        if (isTombstoned(_tombstoneWishlistFolder, lower, createdAt)) {
          await txn.delete(
            _wishlistFolderItemsTable,
            where: 'folder_id = ?',
            whereArgs: <Object?>[id],
          );
          await txn.delete(
            _wishlistFoldersTable,
            where: 'id = ?',
            whereArgs: <Object?>[id],
          );
          changed = true;
          continue;
        }
        if (tombstones[_tombstoneWishlistFolder]!.containsKey(lower)) {
          tombstones[_tombstoneWishlistFolder]!.remove(lower);
          await _clearTombstone(
            txn,
            entityType: _tombstoneWishlistFolder,
            entityKey: lower,
          );
        }
        wishlistFolderIdByLowerName[lower] = id;
      }

      Future<int?> ensureWishlistFolder(
        String rawName, {
        int? createdAt,
        bool allowIfTombstoneAbsentOnly = false,
      }) async {
        final trimmed = rawName.trim();
        if (trimmed.isEmpty) return null;
        final lower = trimmed.toLowerCase();
        final existingId = wishlistFolderIdByLowerName[lower];
        if (existingId != null) return existingId;
        if (allowIfTombstoneAbsentOnly &&
            tombstones[_tombstoneWishlistFolder]!.containsKey(lower)) {
          return null;
        }
        if (isTombstoned(_tombstoneWishlistFolder, lower, createdAt ?? 0)) {
          return null;
        }
        if (tombstones[_tombstoneWishlistFolder]!.containsKey(lower)) {
          tombstones[_tombstoneWishlistFolder]!.remove(lower);
          await _clearTombstone(
            txn,
            entityType: _tombstoneWishlistFolder,
            entityKey: lower,
          );
        }
        final id = await txn.insert(
          _wishlistFoldersTable,
          <String, Object?>{
            'name': trimmed,
            'created_at': (createdAt != null && createdAt > 0) ? createdAt : now,
          },
        );
        wishlistFolderIdByLowerName[lower] = id;
        changed = true;
        return id;
      }

      for (final folder in remote.wishlistFolders) {
        await ensureWishlistFolder(folder.name, createdAt: folder.createdAt);
      }

      final existingWishlistRows = await txn.query(_wishlistTable);
      final wishlistIdByNaturalKey = <String, int>{};
      for (final row in existingWishlistRows) {
        final id = (row['id'] as num?)?.toInt();
        final title = (row['title'] as String? ?? '').trim().toLowerCase();
        final author = (row['author'] as String? ?? '').trim().toLowerCase();
        final addedAt = (row['added_at'] as num?)?.toInt() ?? 0;
        if (id == null || title.isEmpty) continue;
        final key = '$title|$author';
        if (isTombstoned(_tombstoneWishlistItem, key, addedAt)) {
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
          changed = true;
          continue;
        }
        if (tombstones[_tombstoneWishlistItem]!.containsKey(key)) {
          tombstones[_tombstoneWishlistItem]!.remove(key);
          await _clearTombstone(
            txn,
            entityType: _tombstoneWishlistItem,
            entityKey: key,
          );
        }
        wishlistIdByNaturalKey[key] = id;
      }

      final existingFolderItemRows = await txn.query(_wishlistFolderItemsTable);
      final existingFolderItemPairs = <String>{
        for (final row in existingFolderItemRows)
          '${(row['folder_id'] as num?)?.toInt()}|${(row['item_id'] as num?)?.toInt()}',
      };

      for (final item in remote.wishlistItems) {
        if (item.title.trim().isEmpty) continue;
        var itemId = wishlistIdByNaturalKey[item.naturalKey];
        if (itemId == null) {
          if (isTombstoned(
            _tombstoneWishlistItem,
            item.naturalKey,
            item.addedAt,
          )) {
            continue;
          }
          if (tombstones[_tombstoneWishlistItem]!.containsKey(item.naturalKey)) {
            tombstones[_tombstoneWishlistItem]!.remove(item.naturalKey);
            await _clearTombstone(
              txn,
              entityType: _tombstoneWishlistItem,
              entityKey: item.naturalKey,
            );
          }
          itemId = await txn.insert(
            _wishlistTable,
            <String, Object?>{
              'title': item.title,
              'author': item.author,
              'synopsis': item.synopsis,
              'genre': item.genre,
              'series': item.series,
              'series_index': item.seriesIndex,
              'published_year': item.publishedYear,
              'rating': item.rating,
              'ratings_count': item.ratingsCount,
              'cover_url': item.coverUrl,
              'local_cover_path': null,
              'source': item.source,
              'is_favorite': item.isFavorite ? 1 : 0,
              'added_at': item.addedAt > 0 ? item.addedAt : now,
            },
          );
          wishlistIdByNaturalKey[item.naturalKey] = itemId;
          changed = true;
        }

        for (final folderName in item.folderNames) {
          final folderId = await ensureWishlistFolder(
            folderName,
            allowIfTombstoneAbsentOnly: true,
          );
          if (folderId == null) continue;
          final pairKey = '$folderId|$itemId';
          if (existingFolderItemPairs.add(pairKey)) {
            await txn.insert(
              _wishlistFolderItemsTable,
              <String, Object?>{
                'folder_id': folderId,
                'item_id': itemId,
                'added_at': now,
              },
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );
            changed = true;
          }
        }
      }
    });

    return changed;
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
