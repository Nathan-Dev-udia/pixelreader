import 'package:flutter/foundation.dart';

import '../core/database/app_database.dart';
import '../core/services/cover_service.dart';
import '../core/services/permission_service.dart';
import '../core/services/storage_scanner.dart';
import '../models/book.dart';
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
  })  : _settings = settings,
        _database = database ?? AppDatabase.instance,
        _coverService = coverService ?? CoverService.instance;

  final SettingsController _settings;
  final AppDatabase _database;
  final CoverService _coverService;

  List<Book> _allBooks = const <Book>[];
  String _searchQuery = '';
  bool _favoritesOnly = false;
  LibrarySortOrder _sortOrder = LibrarySortOrder.recent;
  bool _isLoading = true;
  bool _isScanning = false;
  bool _hasPermission = true;
  String? _lastError;

  List<Book> get allBooks => _allBooks;

  Book? findBookByPath(String path) {
    for (final book in _allBooks) {
      if (book.path == path) return book;
    }
    return null;
  }
  String get searchQuery => _searchQuery;
  bool get favoritesOnly => _favoritesOnly;
  LibrarySortOrder get sortOrder => _sortOrder;
  bool get isLoading => _isLoading;
  bool get isScanning => _isScanning;
  bool get hasPermission => _hasPermission;
  String? get lastError => _lastError;

  /// Livro mais recentemente aberto para o card "Continuar lendo".
  Book? get continueReadingBook {
    Book? latest;
    for (final book in _allBooks) {
      if (book.lastReadAt == null) continue;
      if (latest == null || book.lastReadAt! > latest.lastReadAt!) {
        latest = book;
      }
    }
    return latest;
  }

  /// Lista filtrada e ordenada pronta para renderização na biblioteca.
  List<Book> get visibleBooks {
    final query = _searchQuery.trim().toLowerCase();
    final filtered = _allBooks.where((book) {
      if (_favoritesOnly && !book.isFavorite) return false;
      if (query.isEmpty) return true;
      return book.title.toLowerCase().contains(query) ||
          book.folderName.toLowerCase().contains(query);
    }).toList(growable: true);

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

  /// Carrega imediatamente o cache do SQLite e inicia sincronização se houver origem.
  Future<void> initialize() async {
    _isLoading = true;
    notifyListeners();

    try {
      _allBooks = await _database.getAllBooks();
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
        scanAllStorage: _settings.scanAllStorage,
      );

      await _database.syncScannedFiles(
        scannedFiles: scanned,
        activeRoots: _settings.watchedFolders,
        scannedAllStorage: _settings.scanAllStorage,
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

    _allBooks = _allBooks.map((book) {
      if (book.path != path) return book;
      return book.copyWith(
        currentPage: safePage,
        pageCount: safeTotal > 0 ? safeTotal : book.pageCount,
        chapterProgress: safeProgress,
        lastReadAt: now,
      );
    }).toList(growable: false);
    notifyListeners();

    await _database.updateReadingProgress(
      path: path,
      currentPage: safePage,
      pageCount: safeTotal,
      lastReadAt: now,
      chapterProgress: safeProgress,
    );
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
    int? publishedYear,
    double? rating,
    int? ratingsCount,
  }) async {
    _allBooks = _allBooks.map((book) {
      if (book.path != path) return book;
      return book.copyWith(
        title: title,
        author: author,
        synopsis: synopsis,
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
      publishedYear: publishedYear,
      rating: rating,
      ratingsCount: ratingsCount,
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
  }

  Future<void> clearCoverCache() async {
    await _coverService.clearCache();
    await _database.clearAllCovers();
    _allBooks = _allBooks
        .map((book) => book.copyWith(clearCoverPath: true))
        .toList(growable: false);
    notifyListeners();
  }
}
