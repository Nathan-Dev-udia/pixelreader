import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../models/book.dart';
import '../../models/reading_annotation.dart';
import '../../models/shelf.dart';
import '../../models/wishlist_item.dart';
import '../services/storage_scanner.dart';

/// Banco de dados SQLite local para indexação da biblioteca e progresso de leitura.
class AppDatabase {
  AppDatabase._();

  static final AppDatabase instance = AppDatabase._();

  static const _dbName = 'pixelreader.db';
  static const _dbVersion = 12;
  static const _booksTable = 'books';
  static const _bookHistoryTable = 'book_history';
  static const _bookmarksTable = 'book_bookmarks';
  static const _quotesTable = 'book_quotes';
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
            series TEXT,
            series_index REAL,
            published_year INTEGER,
            rating REAL,
            ratings_count INTEGER,
            is_favorite INTEGER NOT NULL DEFAULT 0,
            is_read INTEGER NOT NULL DEFAULT 0,
            finished_at INTEGER,
            is_hidden INTEGER NOT NULL DEFAULT 0,
            file_fingerprint TEXT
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
      },
    );
    return _database!;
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
    await db.transaction((txn) async {
      await txn.update(
        _booksTable,
        <String, Object?>{'is_hidden': hiddenVal},
        where: 'path = ?',
        whereArgs: <Object?>[path],
      );
      final rows = await txn.query(
        _booksTable,
        columns: <String>['file_fingerprint'],
        where: 'path = ?',
        whereArgs: <Object?>[path],
        limit: 1,
      );
      final fp = rows.isNotEmpty ? rows.first['file_fingerprint'] as String? : null;
      if (fp != null && fp.isNotEmpty) {
        await txn.update(
          _bookHistoryTable,
          <String, Object?>{'is_hidden': hiddenVal},
          where: 'fingerprint = ?',
          whereArgs: <Object?>[fp],
        );
      }
    });
  }

  Future<void> restoreAllHiddenBooks() async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.update(
        _booksTable,
        <String, Object?>{'is_hidden': 0},
        where: 'is_hidden = 1',
      );
      await txn.update(
        _bookHistoryTable,
        <String, Object?>{'is_hidden': 0},
        where: 'is_hidden = 1',
      );
    });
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
    return bookmark.copyWith(id: id);
  }

  Future<void> deleteBookmark(int id) async {
    final db = await database;
    await db.delete(
      _bookmarksTable,
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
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
  }

  Future<void> deleteQuote(int id) async {
    final db = await database;
    await db.delete(
      _quotesTable,
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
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
        if (isRead != null) 'is_read': isRead ? 1 : 0,
        'finished_at': ?finishedAt,
      },
      where: 'path = ?',
      whereArgs: <Object?>[path],
    );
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
        'series': null,
        'series_index': null,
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
