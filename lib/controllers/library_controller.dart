import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../core/database/app_database.dart';
import '../core/services/book_metadata_service.dart';
import '../core/services/cover_service.dart';
import '../core/services/firebase_sync_service.dart';
import '../core/services/google_drive_service.dart';
import '../core/services/permission_service.dart';
import '../core/services/saf_storage_service.dart';
import '../core/services/storage_scanner.dart';
import '../models/book.dart';
import '../models/shelf.dart';
import '../models/wishlist_item.dart';
import 'settings_controller.dart';

enum LibrarySortOrder {
  recent('recent', 'Recentes'),
  title('title', 'Título (A-Z)'),
  modified('modified', 'Mais novos');

  const LibrarySortOrder(this.key, this.label);

  final String key;
  final String label;
}

/// Controla o carregamento da biblioteca local, filtros e progresso de leitura.
class LibraryController extends ChangeNotifier {
  LibraryController({
    required SettingsController settings,
    AppDatabase? database,
    CoverService? coverService,
    GoogleDriveService? driveService,
    FirebaseSyncService? cloudSync,
  })  : _settings = settings,
        _database = database ?? AppDatabase.instance,
        _coverService = coverService ?? CoverService.instance,
        _driveService = driveService ?? GoogleDriveService.instance,
        _cloudSync = cloudSync ?? FirebaseSyncService.instance;

  final SettingsController _settings;
  final AppDatabase _database;
  final CoverService _coverService;
  final GoogleDriveService _driveService;
  final FirebaseSyncService _cloudSync;

  List<Book> _allBooks = const <Book>[];
  List<Shelf> _shelves = const <Shelf>[];
  Map<int, List<String>> _shelfBookPaths = <int, List<String>>{};
  List<WishlistItem> _wishlistItems = const <WishlistItem>[];
  List<WishlistFolder> _wishlistFolders = const <WishlistFolder>[];
  Map<int, Set<int>> _wishlistFolderItemIds = <int, Set<int>>{};
  String _searchQuery = '';
  bool _favoritesOnly = false;
  bool _readOnly = false;
  String? _selectedGenre;
  String? _selectedSeries;
  LibrarySortOrder _sortOrder = LibrarySortOrder.recent;
  bool _isLoading = true;
  bool _isScanning = false;
  bool _hasPermission = true;
  String? _lastError;
  final Set<int> _cachingWishlistCovers = <int>{};

  List<Book> get allBooks =>
      _allBooks.where((book) => !book.isHidden).toList(growable: false);
  List<Book> get hiddenBooks =>
      _allBooks.where((book) => book.isHidden).toList(growable: false);
  List<Shelf> get shelves => _shelves;
  List<WishlistItem> get wishlistItems => _wishlistItems;
  List<WishlistFolder> get wishlistFolders => _wishlistFolders;

  List<WishlistItem> wishlistItemsInFolder(int folderId) {
    final ids = _wishlistFolderItemIds[folderId];
    if (ids == null || ids.isEmpty) return const <WishlistItem>[];
    return _wishlistItems
        .where((item) => item.id != null && ids.contains(item.id))
        .toList(growable: false);
  }

  Set<int> wishlistFolderIdsForItem(int itemId) {
    final ids = <int>{};
    for (final entry in _wishlistFolderItemIds.entries) {
      if (entry.value.contains(itemId)) {
        ids.add(entry.key);
      }
    }
    return ids;
  }

  int wishlistCountInFolder(int folderId) {
    final ids = _wishlistFolderItemIds[folderId];
    if (ids == null || ids.isEmpty) return 0;
    return _wishlistItems
        .where((item) => item.id != null && ids.contains(item.id))
        .length;
  }

  bool isCandidateInWishlist(BookMetadataCandidate candidate) {
    final targetTitle = candidate.title.trim().toLowerCase();
    final targetAuthor = (candidate.author ?? '').trim().toLowerCase();
    for (final item in _wishlistItems) {
      if (item.title.trim().toLowerCase() == targetTitle &&
          (item.author ?? '').trim().toLowerCase() == targetAuthor) {
        return true;
      }
    }
    return false;
  }

  List<Book> booksInShelf(int shelfId) {
    final paths = _shelfBookPaths[shelfId];
    if (paths == null || paths.isEmpty) return const <Book>[];
    final visibleByPath = <String, Book>{
      for (final book in _allBooks)
        if (!book.isHidden) book.path: book,
    };
    final result = <Book>[];
    for (final path in paths) {
      final book = visibleByPath[path];
      if (book != null) result.add(book);
    }
    return result;
  }

  Set<int> shelfIdsForBook(String bookPath) {
    final ids = <int>{};
    for (final entry in _shelfBookPaths.entries) {
      if (entry.value.contains(bookPath)) {
        ids.add(entry.key);
      }
    }
    return ids;
  }

  int bookCountInShelf(int shelfId) {
    final paths = _shelfBookPaths[shelfId];
    if (paths == null || paths.isEmpty) return 0;
    return _allBooks
        .where((book) => !book.isHidden && paths.contains(book.path))
        .length;
  }

  Book? findBookByPath(String path) {
    for (final book in _allBooks) {
      if (book.path == path) return book;
    }
    return null;
  }
  String get searchQuery => _searchQuery;
  bool get favoritesOnly => _favoritesOnly;
  bool get readOnly => _readOnly;
  int get readBooksCount =>
      _allBooks.where((book) => !book.isHidden && book.isRead).length;
  String? get selectedGenre => _selectedGenre;
  String? get selectedSeries => _selectedSeries;
  LibrarySortOrder get sortOrder => _sortOrder;

  /// Lista de séries presentes nos livros visíveis com sua contagem de volumes.
  List<({String name, int count})> get availableSeries {
    final counts = <String, int>{};
    final labels = <String, String>{};
    for (final book in _allBooks) {
      if (book.isHidden) continue;
      final raw = book.series?.trim();
      if (raw == null || raw.isEmpty) continue;
      final key = raw.toLowerCase();
      labels.putIfAbsent(key, () => raw);
      counts[key] = (counts[key] ?? 0) + 1;
    }
    final entries = counts.entries
        .map((entry) => (name: labels[entry.key]!, count: entry.value))
        .toList(growable: false);
    entries.sort((a, b) {
      final countCmp = b.count.compareTo(a.count);
      if (countCmp != 0) return countCmp;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return entries;
  }

  /// Lista de gêneros presentes nos livros visíveis com sua contagem de livros.
  List<({String name, int count})> get availableGenres {
    final counts = <String, int>{};
    final labels = <String, String>{};
    for (final book in _allBooks) {
      if (book.isHidden) continue;
      for (final genre in extractBookGenres(book.genre)) {
        final key = genre.toLowerCase();
        labels.putIfAbsent(key, () => genre);
        counts[key] = (counts[key] ?? 0) + 1;
      }
    }
    final entries = counts.entries
        .map((entry) => (name: labels[entry.key]!, count: entry.value))
        .toList(growable: false);
    entries.sort((a, b) {
      final countCmp = b.count.compareTo(a.count);
      if (countCmp != 0) return countCmp;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return entries;
  }
  bool get isLoading => _isLoading;
  bool get isScanning => _isScanning;
  bool get hasPermission => _hasPermission;
  String? get lastError => _lastError;

  /// Livro mais recentemente aberto para o card "Continuar lendo".
  Book? get continueReadingBook {
    Book? latest;
    for (final book in _allBooks) {
      if (book.isHidden || book.lastReadAt == null) continue;
      if (latest == null || book.lastReadAt! > latest.lastReadAt!) {
        latest = book;
      }
    }
    return latest;
  }

  /// Livros já abertos ordenados do mais recente para o mais antigo.
  List<Book> get recentlyOpenedBooks {
    final opened = _allBooks
        .where((book) => !book.isHidden && book.lastReadAt != null)
        .toList(growable: true);
    opened.sort((a, b) => b.lastReadAt!.compareTo(a.lastReadAt!));
    return opened;
  }

  /// Lista filtrada e ordenada pronta para renderização na biblioteca.
  List<Book> get visibleBooks {
    final query = _searchQuery.trim().toLowerCase();
    final selectedGenreLower = _selectedGenre?.trim().toLowerCase();
    final selectedSeriesLower = _selectedSeries?.trim().toLowerCase();
    final filtered = _allBooks.where((book) {
      if (book.isHidden) return false;
      if (_favoritesOnly && !book.isFavorite) return false;
      if (_readOnly && !book.isRead) return false;
      if (selectedGenreLower != null && selectedGenreLower.isNotEmpty) {
        final matchesGenre = extractBookGenres(book.genre)
            .any((genre) => genre.toLowerCase() == selectedGenreLower);
        if (!matchesGenre) return false;
      }
      if (selectedSeriesLower != null && selectedSeriesLower.isNotEmpty) {
        final bookSeries = book.series?.trim().toLowerCase();
        if (bookSeries != selectedSeriesLower) return false;
      }
      if (query.isEmpty) return true;
      return book.title.toLowerCase().contains(query) ||
          book.folderName.toLowerCase().contains(query) ||
          (book.author?.toLowerCase().contains(query) ?? false) ||
          (book.genre?.toLowerCase().contains(query) ?? false) ||
          (book.series?.toLowerCase().contains(query) ?? false);
    }).toList(growable: true);

    if (selectedSeriesLower != null && selectedSeriesLower.isNotEmpty) {
      filtered.sort((a, b) {
        final aIdx = a.seriesIndex;
        final bIdx = b.seriesIndex;
        if (aIdx != null && bIdx != null) {
          final cmp = aIdx.compareTo(bIdx);
          if (cmp != 0) return cmp;
        } else if (aIdx != null) {
          return -1;
        } else if (bIdx != null) {
          return 1;
        }
        return a.title.toLowerCase().compareTo(b.title.toLowerCase());
      });
      return filtered;
    }

    filtered.sort((a, b) {
      switch (_sortOrder) {
        case LibrarySortOrder.recent:
          final aRead = a.lastReadAt;
          final bRead = b.lastReadAt;
          if (aRead != null && bRead != null) {
            return bRead.compareTo(aRead);
          }
          if (aRead != null) return -1;
          if (bRead != null) return 1;
          return a.title.toLowerCase().compareTo(b.title.toLowerCase());
        case LibrarySortOrder.title:
          return a.title.toLowerCase().compareTo(b.title.toLowerCase());
        case LibrarySortOrder.modified:
          return b.modifiedAt.compareTo(a.modifiedAt);
      }
    });

    return filtered;
  }

  /// Recarrega os dados locais do SQLite após um merge da nuvem.
  Future<void> reloadFromDatabase() async {
    _allBooks = await _database.getAllBooks();
    _shelves = await _database.getAllShelves();
    _shelfBookPaths = await _database.getAllShelfMemberships();
    _wishlistItems = await _database.getAllWishlistItems();
    _wishlistFolders = await _database.getAllWishlistFolders();
    _wishlistFolderItemIds =
        await _database.getAllWishlistFolderMemberships();
    notifyListeners();
  }

  /// Carrega imediatamente o cache do SQLite e inicia sincronização se houver origem.
  Future<void> initialize() async {
    _isLoading = true;
    notifyListeners();

    try {
      _allBooks = await _database.getAllBooks();
      _shelves = await _database.getAllShelves();
      _shelfBookPaths = await _database.getAllShelfMemberships();
      _wishlistItems = await _database.getAllWishlistItems();
      _wishlistFolders = await _database.getAllWishlistFolders();
      _wishlistFolderItemIds =
          await _database.getAllWishlistFolderMemberships();
      _hasPermission = await PermissionService.hasStoragePermission();
    } catch (error) {
      _lastError = 'Falha ao carregar biblioteca local: $error';
    } finally {
      _isLoading = false;
      notifyListeners();
    }

    if (_settings.hasSourcesConfigured && _hasPermission) {
      await refreshLibrary();
    }

    if (_cloudSync.isSignedIn) {
      unawaited(
        _cloudSync.syncNow(
          libraryController: this,
          settingsController: _settings,
        ),
      );
    }
  }

  Future<void> checkPermission() async {
    _hasPermission = await PermissionService.hasStoragePermission();
    notifyListeners();
  }

  Future<bool> requestPermissionAndScan() async {
    final granted = await PermissionService.requestStoragePermission();
    _hasPermission = granted;
    notifyListeners();
    if (granted && _settings.hasSourcesConfigured) {
      await refreshLibrary();
    }
    return granted;
  }

  Future<void> refreshLibrary() async {
    if (_isScanning) return;

    _hasPermission = await PermissionService.hasStoragePermission();
    if (!_hasPermission && _settings.hasSourcesConfigured) {
      notifyListeners();
      return;
    }

    _isScanning = true;
    _lastError = null;
    notifyListeners();

    try {
      final scanned = await StorageScanner.scan(
        folders: _settings.watchedFolders,
        scanAllStorage: false,
      );

      await _database.syncScannedFiles(
        scannedFiles: scanned,
        activeRoots: _settings.watchedFolders,
        scannedAllStorage: false,
      );

      _allBooks = await _database.getAllBooks();
    } catch (error) {
      _lastError = 'Erro ao escanear documentos: $error';
    } finally {
      _isScanning = false;
      notifyListeners();
    }
  }

  void setSearchQuery(String query) {
    if (_searchQuery == query) return;
    _searchQuery = query;
    notifyListeners();
  }

  void setFavoritesOnly(bool value) {
    if (_favoritesOnly == value) return;
    _favoritesOnly = value;
    notifyListeners();
  }

  void setReadOnly(bool value) {
    if (_readOnly == value) return;
    _readOnly = value;
    notifyListeners();
  }

  void setSelectedGenre(String? genre) {
    final trimmed = genre?.trim();
    final normalized = (trimmed == null || trimmed.isEmpty) ? null : trimmed;
    final nextValue = normalized != null &&
            _selectedGenre?.toLowerCase() == normalized.toLowerCase()
        ? null
        : normalized;
    if (_selectedGenre == nextValue) return;
    _selectedGenre = nextValue;
    notifyListeners();
  }

  void setSelectedSeries(String? series, {bool toggleIfSame = true}) {
    final trimmed = series?.trim();
    final normalized = (trimmed == null || trimmed.isEmpty) ? null : trimmed;
    final nextValue = toggleIfSame &&
            normalized != null &&
            _selectedSeries?.toLowerCase() == normalized.toLowerCase()
        ? null
        : normalized;
    if (_selectedSeries == nextValue) return;
    _selectedSeries = nextValue;
    notifyListeners();
  }

  void clearFilters() {
    if (!_favoritesOnly &&
        !_readOnly &&
        _selectedGenre == null &&
        _selectedSeries == null) {
      return;
    }
    _favoritesOnly = false;
    _readOnly = false;
    _selectedGenre = null;
    _selectedSeries = null;
    notifyListeners();
  }

  void setSortOrder(LibrarySortOrder order) {
    if (_sortOrder == order) return;
    _sortOrder = order;
    notifyListeners();
  }

  Future<void> updateReadingProgress({
    required String path,
    required int currentPage,
    required int pageCount,
    double chapterProgress = 0.0,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final safeTotal = pageCount < 0 ? 0 : pageCount;
    final safePage = safeTotal > 0 ? currentPage.clamp(1, safeTotal) : currentPage;
    final safeProgress = chapterProgress.clamp(0.0, 1.0);

    bool autoMarkedRead = false;
    _allBooks = _allBooks.map((book) {
      if (book.path != path) return book;
      final updated = book.copyWith(
        currentPage: safePage,
        pageCount: safeTotal > 0 ? safeTotal : book.pageCount,
        chapterProgress: safeProgress,
        lastReadAt: now,
      );
      if (!book.isRead &&
          updated.pageCount > 0 &&
          updated.progressPercent >= 98) {
        autoMarkedRead = true;
        return updated.copyWith(isRead: true, finishedAt: now);
      }
      return updated;
    }).toList(growable: false);
    notifyListeners();

    await _database.updateReadingProgress(
      path: path,
      currentPage: safePage,
      pageCount: safeTotal,
      lastReadAt: now,
      chapterProgress: safeProgress,
      isRead: autoMarkedRead ? true : null,
      finishedAt: autoMarkedRead ? now : null,
    );

    if (GoogleDriveService.extractDriveFileIdFromPath(path) != null) {
      final updated = _findBookByPath(path);
      if (updated != null) {
        unawaited(_driveService.syncFromLocalBook(updated));
      }
    }
    _cloudSync.schedulePush();
  }

  Book? _findBookByPath(String path) {
    for (final book in _allBooks) {
      if (book.path == path) return book;
    }
    return null;
  }

  Future<Book> registerDriveBook(Book book) async {
    await _database.upsertBook(book);
    final idx = _allBooks.indexWhere((b) => b.path == book.path);
    if (idx >= 0) {
      final updatedList = List<Book>.from(_allBooks);
      updatedList[idx] = book;
      _allBooks = updatedList;
    } else {
      _allBooks = <Book>[book, ..._allBooks];
    }
    notifyListeners();
    return book;
  }

  Future<void> removeBookByPath(String path) async {
    _allBooks =
        _allBooks.where((book) => book.path != path).toList(growable: false);
    _shelfBookPaths = <int, List<String>>{
      for (final entry in _shelfBookPaths.entries)
        entry.key: List<String>.from(entry.value)..remove(path),
    };
    notifyListeners();
    await _database.deleteBookByPath(path);
  }

  Future<void> updateCoverPath({
    required String path,
    required String coverPath,
  }) async {
    var changed = false;
    _allBooks = _allBooks.map((book) {
      if (book.path != path || book.coverPath == coverPath) return book;
      changed = true;
      return book.copyWith(coverPath: coverPath);
    }).toList(growable: false);

    if (changed) {
      notifyListeners();
      await _database.updateCoverPath(path: path, coverPath: coverPath);
    }
  }

  Future<void> updateCustomCoverPath({
    required String path,
    required String? customCoverPath,
  }) async {
    _allBooks = _allBooks.map((book) {
      if (book.path != path) return book;
      return book.copyWith(
        customCoverPath: customCoverPath,
        clearCustomCoverPath: customCoverPath == null,
      );
    }).toList(growable: false);
    notifyListeners();

    await _database.updateCustomCoverPath(
      path: path,
      customCoverPath: customCoverPath,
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
    bool clearSeries = false,
    int? publishedYear,
    double? rating,
    int? ratingsCount,
    String? coverUrl,
  }) async {
    _allBooks = _allBooks.map((book) {
      if (book.path != path) return book;
      return book.copyWith(
        title: title,
        author: author,
        synopsis: synopsis,
        genre: genre,
        series: series,
        seriesIndex: seriesIndex,
        clearSeries: clearSeries,
        publishedYear: publishedYear,
        rating: rating,
        ratingsCount: ratingsCount,
      );
    }).toList(growable: false);
    notifyListeners();

    await _database.updateBookMetadata(
      path: path,
      title: title,
      author: author,
      synopsis: synopsis,
      genre: genre,
      series: clearSeries ? null : series,
      seriesIndex: clearSeries ? null : seriesIndex,
      publishedYear: publishedYear,
      rating: rating,
      ratingsCount: ratingsCount,
    );

    if (GoogleDriveService.extractDriveFileIdFromPath(path) != null) {
      final updated = _findBookByPath(path);
      if (updated != null) {
        unawaited(_driveService.syncFromLocalBook(updated, coverUrl: coverUrl));
      }
    }
  }

  Future<void> clearBookMetadata({
    required String path,
    required String defaultTitle,
  }) async {
    _allBooks = _allBooks.map((book) {
      if (book.path != path) return book;
      return book.copyWith(
        title: defaultTitle,
        clearMetadata: true,
      );
    }).toList(growable: false);
    notifyListeners();

    await _database.clearBookMetadata(
      path: path,
      defaultTitle: defaultTitle,
    );

    if (GoogleDriveService.extractDriveFileIdFromPath(path) != null) {
      final updated = _findBookByPath(path);
      if (updated != null) {
        unawaited(
          _driveService.syncFromLocalBook(
            updated,
            clearMetadata: true,
            clearCoverUrl: true,
          ),
        );
      }
    }
  }

  Future<Shelf?> createShelf(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return null;
    for (final existing in _shelves) {
      if (existing.name.toLowerCase() == trimmed.toLowerCase()) {
        return existing;
      }
    }
    final shelf = await _database.createShelf(trimmed);
    _shelves = <Shelf>[..._shelves, shelf]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    _shelfBookPaths.putIfAbsent(shelf.id, () => <String>[]);
    notifyListeners();
    return shelf;
  }

  Future<void> renameShelf({
    required int shelfId,
    required String name,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    _shelves = _shelves
        .map((s) => s.id == shelfId ? s.copyWith(name: trimmed) : s)
        .toList(growable: true)
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    notifyListeners();
    await _database.renameShelf(shelfId: shelfId, name: trimmed);
  }

  Future<void> deleteShelf(int shelfId) async {
    _shelves =
        _shelves.where((s) => s.id != shelfId).toList(growable: false);
    _shelfBookPaths = Map<int, List<String>>.from(_shelfBookPaths)
      ..remove(shelfId);
    notifyListeners();
    await _database.deleteShelf(shelfId);
  }

  Future<void> updateShelfCoverPath({
    required int shelfId,
    required String? coverPath,
  }) async {
    _shelves = _shelves
        .map(
          (s) => s.id == shelfId
              ? s.copyWith(
                  coverPath: coverPath,
                  clearCoverPath: coverPath == null,
                )
              : s,
        )
        .toList(growable: false);
    notifyListeners();
    await _database.updateShelfCoverPath(
      shelfId: shelfId,
      coverPath: coverPath,
    );
  }

  Future<void> toggleBookInShelf({
    required int shelfId,
    required String bookPath,
  }) async {
    final nextPaths = List<String>.from(_shelfBookPaths[shelfId] ?? <String>[]);
    final included = !nextPaths.contains(bookPath);
    if (included) {
      nextPaths.add(bookPath);
    } else {
      nextPaths.remove(bookPath);
    }
    _shelfBookPaths = Map<int, List<String>>.from(_shelfBookPaths)
      ..[shelfId] = nextPaths;
    notifyListeners();
    await _database.setBookInShelf(
      shelfId: shelfId,
      bookPath: bookPath,
      included: included,
    );
  }

  /// Reordena os livros visíveis dentro de uma prateleira e persiste a nova ordem.
  Future<void> reorderBooksInShelf({
    required int shelfId,
    required int oldIndex,
    required int newIndex,
  }) async {
    final currentBooks = booksInShelf(shelfId);
    if (oldIndex < 0 ||
        oldIndex >= currentBooks.length ||
        newIndex < 0 ||
        newIndex >= currentBooks.length ||
        oldIndex == newIndex) {
      return;
    }

    final reordered =
        currentBooks.map((book) => book.path).toList(growable: true);
    final movedPath = reordered.removeAt(oldIndex);
    reordered.insert(newIndex, movedPath);

    final hiddenPaths = (_shelfBookPaths[shelfId] ?? const <String>[])
        .where((path) => !reordered.contains(path));
    final fullOrder = <String>[...reordered, ...hiddenPaths];

    _shelfBookPaths = Map<int, List<String>>.from(_shelfBookPaths)
      ..[shelfId] = fullOrder;
    notifyListeners();
    await _database.reorderShelfBooks(
      shelfId: shelfId,
      orderedBookPaths: fullOrder,
    );
  }

  Future<void> toggleFavorite(Book book) async {
    final nextValue = !book.isFavorite;
    _allBooks = _allBooks.map((item) {
      if (item.path != book.path) return item;
      return item.copyWith(isFavorite: nextValue);
    }).toList(growable: false);
    notifyListeners();

    await _database.toggleFavorite(path: book.path, isFavorite: nextValue);

    if (GoogleDriveService.extractDriveFileIdFromPath(book.path) != null) {
      final updated = _findBookByPath(book.path);
      if (updated != null) {
        unawaited(_driveService.syncFromLocalBook(updated));
      }
    }
  }

  /// Alterna manualmente o status de livro lido, registrando ou limpando a data.
  Future<void> toggleBookRead(Book book, {int? finishedAt}) async {
    final nextRead = !book.isRead;
    final nextFinishedAt =
        nextRead ? (finishedAt ?? DateTime.now().millisecondsSinceEpoch) : null;
    _allBooks = _allBooks.map((item) {
      if (item.path != book.path) return item;
      return item.copyWith(
        isRead: nextRead,
        finishedAt: nextFinishedAt,
        clearFinishedAt: !nextRead,
      );
    }).toList(growable: false);
    notifyListeners();

    await _database.setBookReadStatus(
      path: book.path,
      isRead: nextRead,
      finishedAt: nextFinishedAt,
    );
    _cloudSync.schedulePush();
  }

  Future<void> clearCoverCache() async {
    await _coverService.clearCache();
    await _database.clearAllCovers();
    _allBooks = _allBooks
        .map((book) => book.copyWith(clearCoverPath: true))
        .toList(growable: false);
    notifyListeners();
  }

  Future<void> hideBook(Book book) async {
    await _setBookHidden(book, isHidden: true);
  }

  Future<void> restoreHiddenBook(Book book) async {
    await _setBookHidden(book, isHidden: false);
  }

  Future<void> _setBookHidden(Book book, {required bool isHidden}) async {
    _allBooks = _allBooks
        .map(
          (item) => item.path == book.path
              ? item.copyWith(isHidden: isHidden)
              : item,
        )
        .toList(growable: false);
    notifyListeners();
    await _database.setBookHidden(path: book.path, isHidden: isHidden);
  }

  Future<void> restoreAllHiddenBooks() async {
    _allBooks = _allBooks
        .map(
          (item) => item.isHidden ? item.copyWith(isHidden: false) : item,
        )
        .toList(growable: false);
    notifyListeners();
    await _database.restoreAllHiddenBooks();
  }

  /// Apaga o arquivo físico do aparelho e remove registro + histórico local.
  Future<String?> deleteBookFromDevice(Book book) async {
    if (SafStorageService.isContentUri(book.path)) {
      final deleted = await SafStorageService.deleteDocument(
        book.path,
        fileSize: book.fileSize,
        modifiedAt: book.modifiedAt,
      );
      if (!deleted) {
        return 'Não foi possível apagar o arquivo selecionado.';
      }
    } else {
      try {
        final file = File(book.path);
        if (await file.exists()) {
          await file.delete();
        }
      } on FileSystemException catch (error) {
        return 'Não foi possível apagar o arquivo: ${error.message}';
      }
    }

    final customCover = book.customCoverPath;
    if (customCover != null && customCover.isNotEmpty) {
      try {
        final coverFile = File(customCover);
        if (await coverFile.exists()) {
          await coverFile.delete();
        }
      } catch (_) {
      }
    }

    _allBooks = _allBooks
        .where((item) => item.path != book.path)
        .toList(growable: false);
    _shelfBookPaths = <int, List<String>>{
      for (final entry in _shelfBookPaths.entries)
        entry.key: List<String>.from(entry.value)..remove(book.path),
    };
    notifyListeners();
    await _database.deleteBookAndForgetHistory(book.path);
    return null;
  }

  /// Limpa a biblioteca e as pastas selecionadas preservando progresso,
  /// metadados, favoritos e prateleiras no histórico por assinatura do arquivo.
  Future<void> resetLibraryKeepProgress() async {
    await _database.clearLibraryKeepHistory();
    await _settings.clearAllSources();
    _allBooks = const <Book>[];
    _shelfBookPaths = <int, List<String>>{};
    notifyListeners();
  }

  /// Reseta completamente a biblioteca, histórico, progresso e capas em cache.
  Future<void> resetLibraryCompletely() async {
    await _database.resetAllLibraryData();
    await _settings.clearAllSources();
    await _coverService.clearCache();
    _allBooks = const <Book>[];
    _shelfBookPaths = <int, List<String>>{};
    notifyListeners();
  }

  Future<WishlistItem?> addCandidateToWishlist(
    BookMetadataCandidate candidate,
  ) async {
    final targetTitle = candidate.title.trim().toLowerCase();
    final targetAuthor = (candidate.author ?? '').trim().toLowerCase();
    for (final existing in _wishlistItems) {
      if (existing.title.trim().toLowerCase() == targetTitle &&
          (existing.author ?? '').trim().toLowerCase() == targetAuthor) {
        return existing;
      }
    }

    final item = WishlistItem(
      title: candidate.title,
      author: candidate.author,
      synopsis: candidate.synopsis,
      genre: candidate.genre,
      publishedYear: candidate.publishedYear,
      rating: candidate.rating,
      ratingsCount: candidate.ratingsCount,
      coverUrl: candidate.coverUrl,
      source: candidate.source,
      addedAt: DateTime.now().millisecondsSinceEpoch,
    );

    final inserted = await _database.insertWishlistItem(item);
    _wishlistItems = <WishlistItem>[inserted, ..._wishlistItems];
    notifyListeners();
    unawaited(ensureWishlistCoverCached(inserted));
    return inserted;
  }

  /// Baixa e salva localmente a capa de um item da lista de desejos para uso offline.
  Future<void> ensureWishlistCoverCached(WishlistItem item) async {
    final id = item.id;
    final url = item.coverUrl?.trim();
    if (id == null || url == null || url.isEmpty) return;

    final currentLocal = item.localCoverPath;
    if (currentLocal != null &&
        currentLocal.isNotEmpty &&
        File(currentLocal).existsSync()) {
      return;
    }
    if (!_cachingWishlistCovers.add(id)) return;

    try {
      final savedPath =
          await BookMetadataService().downloadAndSaveCustomCover(
        bookPath: 'wishlist_$id',
        imageUrl: url,
        previousCustomCoverPath: currentLocal,
      );
      if (savedPath == null) return;
      await _database.updateWishlistLocalCoverPath(
        id: id,
        localCoverPath: savedPath,
      );
      var changed = false;
      _wishlistItems = _wishlistItems.map((entry) {
        if (entry.id != id) return entry;
        changed = true;
        return entry.copyWith(localCoverPath: savedPath);
      }).toList(growable: false);
      if (changed) {
        notifyListeners();
      }
    } catch (_) {
    } finally {
      _cachingWishlistCovers.remove(id);
    }
  }

  Future<void> removeWishlistItem(int itemId) async {
    WishlistItem? removed;
    for (final item in _wishlistItems) {
      if (item.id == itemId) {
        removed = item;
        break;
      }
    }
    _wishlistItems =
        _wishlistItems.where((e) => e.id != itemId).toList(growable: false);
    _wishlistFolderItemIds = <int, Set<int>>{
      for (final entry in _wishlistFolderItemIds.entries)
        entry.key: Set<int>.from(entry.value)..remove(itemId),
    };
    notifyListeners();
    await _database.deleteWishlistItem(itemId);
    final localPath = removed?.localCoverPath;
    if (localPath != null && localPath.isNotEmpty) {
      final file = File(localPath);
      if (await file.exists()) {
        try {
          await file.delete();
        } catch (_) {}
      }
    }
  }

  Future<void> toggleWishlistFavorite(WishlistItem item) async {
    final id = item.id;
    if (id == null) return;
    final nextValue = !item.isFavorite;
    _wishlistItems = _wishlistItems.map((entry) {
      if (entry.id != id) return entry;
      return entry.copyWith(isFavorite: nextValue);
    }).toList(growable: true)
      ..sort((a, b) {
        if (a.isFavorite != b.isFavorite) {
          return a.isFavorite ? -1 : 1;
        }
        return b.addedAt.compareTo(a.addedAt);
      });
    notifyListeners();
    await _database.toggleWishlistFavorite(id: id, isFavorite: nextValue);
  }

  Future<WishlistFolder?> createWishlistFolder(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return null;
    for (final existing in _wishlistFolders) {
      if (existing.name.toLowerCase() == trimmed.toLowerCase()) {
        return existing;
      }
    }
    final folder = await _database.createWishlistFolder(trimmed);
    _wishlistFolders = <WishlistFolder>[..._wishlistFolders, folder]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    _wishlistFolderItemIds.putIfAbsent(folder.id, () => <int>{});
    notifyListeners();
    return folder;
  }

  Future<void> renameWishlistFolder({
    required int folderId,
    required String name,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    _wishlistFolders = _wishlistFolders
        .map((f) => f.id == folderId ? f.copyWith(name: trimmed) : f)
        .toList(growable: true)
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    notifyListeners();
    await _database.renameWishlistFolder(folderId: folderId, name: trimmed);
  }

  Future<void> deleteWishlistFolder(int folderId) async {
    _wishlistFolders =
        _wishlistFolders.where((f) => f.id != folderId).toList(growable: false);
    _wishlistFolderItemIds =
        Map<int, Set<int>>.from(_wishlistFolderItemIds)..remove(folderId);
    notifyListeners();
    await _database.deleteWishlistFolder(folderId);
  }

  Future<void> updateWishlistFolderCoverPath({
    required int folderId,
    required String? coverPath,
  }) async {
    _wishlistFolders = _wishlistFolders
        .map(
          (f) => f.id == folderId
              ? f.copyWith(
                  coverPath: coverPath,
                  clearCoverPath: coverPath == null,
                )
              : f,
        )
        .toList(growable: false);
    notifyListeners();
    await _database.updateWishlistFolderCoverPath(
      folderId: folderId,
      coverPath: coverPath,
    );
  }

  Future<void> toggleWishlistItemInFolder({
    required int folderId,
    required int itemId,
  }) async {
    final nextIds =
        Set<int>.from(_wishlistFolderItemIds[folderId] ?? <int>{});
    final included = !nextIds.contains(itemId);
    if (included) {
      nextIds.add(itemId);
    } else {
      nextIds.remove(itemId);
    }
    _wishlistFolderItemIds = Map<int, Set<int>>.from(_wishlistFolderItemIds)
      ..[folderId] = nextIds;
    notifyListeners();
    await _database.setWishlistItemInFolder(
      folderId: folderId,
      itemId: itemId,
      included: included,
    );
  }
}
