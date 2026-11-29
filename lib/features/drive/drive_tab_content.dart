import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../controllers/library_controller.dart';
import '../../controllers/settings_controller.dart';
import '../../core/services/book_metadata_service.dart';
import '../../core/services/google_drive_service.dart';
import '../../models/book.dart';
import '../../models/drive_item.dart';
import '../library/book_details_screen.dart';
import '../reader/epub_reader_screen.dart';
import '../reader/reader_screen.dart';

class _DriveCrumb {
  const _DriveCrumb({required this.id, required this.name});

  final String id;
  final String name;
}

/// Sub-aba da Biblioteca para navegar pastas/livros (PDF e EPUB) no Google Drive
/// e sincronizar metadados e progresso via `appDataFolder`.
class DriveTabContent extends StatefulWidget {
  const DriveTabContent({
    super.key,
    required this.settingsController,
    required this.libraryController,
    GoogleDriveService? driveService,
  }) : _driveService = driveService;

  final SettingsController settingsController;
  final LibraryController libraryController;
  final GoogleDriveService? _driveService;

  @override
  State<DriveTabContent> createState() => _DriveTabContentState();
}

class _DriveTabContentState extends State<DriveTabContent> {
  final TextEditingController _searchController = TextEditingController();
  final BookMetadataService _metadataService = BookMetadataService();

  late final GoogleDriveService _driveService;
  List<_DriveCrumb> _breadcrumbs = const <_DriveCrumb>[
    _DriveCrumb(id: 'root', name: 'Meu Drive'),
  ];
  List<DriveItem> _items = const <DriveItem>[];
  Set<String> _cachedFileIds = <String>{};
  bool _loadingItems = false;
  String? _listError;
  String _activeSearchQuery = '';
  bool _initialLoadTriggered = false;

  @override
  void initState() {
    super.initState();
    _driveService = widget._driveService ?? GoogleDriveService.instance;
    _driveService.addListener(_onDriveServiceChanged);
    _initializeDrive();
  }

  @override
  void dispose() {
    _driveService.removeListener(_onDriveServiceChanged);
    _searchController.dispose();
    super.dispose();
  }

  void _onDriveServiceChanged() {
    if (!mounted) return;
    setState(() {});
  }

  Future<void> _initializeDrive() async {
    if (_initialLoadTriggered) return;
    _initialLoadTriggered = true;
    await _driveService.loadLocalSyncCache();
    final signedIn = _driveService.isSignedIn ||
        await _driveService.signInSilently();
    if (!mounted) return;
    if (signedIn) {
      await Future.wait(<Future<void>>[
        _loadCurrentFolder(),
        _driveService.pullSyncMetadata(),
      ]);
    }
  }

  Future<void> _handleSignIn() async {
    final ok = await _driveService.signIn();
    if (!mounted) return;
    if (ok) {
      _breadcrumbs = const <_DriveCrumb>[
        _DriveCrumb(id: 'root', name: 'Meu Drive'),
      ];
      _activeSearchQuery = '';
      _searchController.clear();
      await Future.wait(<Future<void>>[
        _loadCurrentFolder(),
        _driveService.pullSyncMetadata(),
      ]);
    }
  }

  Future<void> _handleSignOut() async {
    await _driveService.signOut();
    if (!mounted) return;
    setState(() {
      _items = const <DriveItem>[];
      _cachedFileIds = <String>{};
      _listError = null;
      _activeSearchQuery = '';
      _searchController.clear();
      _breadcrumbs = const <_DriveCrumb>[
        _DriveCrumb(id: 'root', name: 'Meu Drive'),
      ];
    });
  }

  Future<void> _loadCurrentFolder() async {
    if (!_driveService.isSignedIn) return;
    setState(() {
      _loadingItems = true;
      _listError = null;
    });
    try {
      final results = _activeSearchQuery.isNotEmpty
          ? await _driveService.searchBooks(_activeSearchQuery)
          : await _driveService.listFolder(_breadcrumbs.last.id);
      await _refreshItemsAndCacheState(results);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _listError = '$error'.replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() {
          _loadingItems = false;
        });
      }
    }
  }

  Future<void> _refreshItemsAndCacheState(List<DriveItem> items) async {
    final cachedIds = <String>{};
    for (final item in items) {
      if (!item.isSupportedBook) continue;
      final cachedPath = await _driveService.getLocalCachedFilePath(item);
      if (cachedPath != null) {
        cachedIds.add(item.id);
      }
    }
    if (!mounted) return;
    setState(() {
      _items = items;
      _cachedFileIds = cachedIds;
    });
  }

  Future<void> _syncAndReload() async {
    await Future.wait(<Future<void>>[
      _driveService.pullSyncMetadata(),
      _loadCurrentFolder(),
    ]);
  }

  void _openFolder(DriveItem folder) {
    setState(() {
      _activeSearchQuery = '';
      _searchController.clear();
      _breadcrumbs = <_DriveCrumb>[
        ..._breadcrumbs,
        _DriveCrumb(id: folder.id, name: folder.name),
      ];
    });
    _loadCurrentFolder();
  }

  void _jumpToBreadcrumb(int index) {
    if (index < 0 || index >= _breadcrumbs.length) return;
    setState(() {
      _activeSearchQuery = '';
      _searchController.clear();
      _breadcrumbs = _breadcrumbs.sublist(0, index + 1);
    });
    _loadCurrentFolder();
  }

  void _submitSearch(String value) {
    setState(() {
      _activeSearchQuery = value.trim();
    });
    _loadCurrentFolder();
  }

  Future<String?> _ensureDownloaded(DriveItem item) async {
    final existing = await _driveService.getLocalCachedFilePath(item);
    if (existing != null) return existing;
    if (!mounted) return null;

    final progress = ValueNotifier<double>(0.0);
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Baixando do Google Drive'),
          content: ValueListenableBuilder<double>(
            valueListenable: progress,
            builder: (_, value, _) {
              final percent = (value * 100).round();
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    item.displayTitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(dialogContext).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 14),
                  LinearProgressIndicator(value: value > 0 ? value : null),
                  const SizedBox(height: 8),
                  Text(
                    value > 0
                        ? '$percent% • ${item.formattedSize}'
                        : 'Conectando ao Drive...',
                    style: Theme.of(dialogContext).textTheme.bodySmall,
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );

    try {
      final path = await _driveService.downloadBook(
        item,
        onProgress: (value) => progress.value = value,
      );
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        setState(() {
          _cachedFileIds = Set<String>.from(_cachedFileIds)..add(item.id);
        });
      }
      return path;
    } catch (error) {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erro ao baixar livro: $error')),
        );
      }
      return null;
    } finally {
      progress.dispose();
    }
  }

  Future<Book> _materializeLocalBook(DriveItem item, String localPath) async {
    final syncEntry = _driveService.entryForFileId(item.id);
    final existing = widget.libraryController.findBookByPath(localPath);
    final fileSize = item.size > 0
        ? item.size
        : (await File(localPath).length());

    final book = Book(
      id: existing?.id,
      path: localPath,
      title: (syncEntry?.title.isNotEmpty == true)
          ? syncEntry!.title
          : (existing?.title ?? item.displayTitle),
      folderPath: p.dirname(localPath),
      fileSize: fileSize,
      modifiedAt: item.modifiedTime > 0
          ? item.modifiedTime
          : DateTime.now().millisecondsSinceEpoch,
      pageCount: (syncEntry != null && syncEntry.pageCount > 0)
          ? syncEntry.pageCount
          : (existing?.pageCount ?? 0),
      currentPage: (syncEntry != null && syncEntry.currentPage > 0)
          ? syncEntry.currentPage
          : (existing?.currentPage ?? 1),
      chapterProgress: syncEntry?.chapterProgress ??
          (existing?.chapterProgress ?? 0.0),
      lastReadAt: syncEntry?.lastReadAt ?? existing?.lastReadAt,
      coverPath: existing?.coverPath,
      customCoverPath: existing?.customCoverPath,
      author: syncEntry?.author ?? existing?.author,
      synopsis: syncEntry?.synopsis ?? existing?.synopsis,
      genre: syncEntry?.genre ?? existing?.genre,
      publishedYear: syncEntry?.publishedYear ?? existing?.publishedYear,
      rating: syncEntry?.rating ?? existing?.rating,
      ratingsCount: syncEntry?.ratingsCount ?? existing?.ratingsCount,
      isFavorite: syncEntry?.isFavorite ?? (existing?.isFavorite ?? false),
    );

    final registered = await widget.libraryController.registerDriveBook(book);

    if (syncEntry?.coverUrl != null &&
        syncEntry!.coverUrl!.isNotEmpty &&
        registered.customCoverPath == null) {
      unawaited(
        _metadataService
            .downloadAndSaveCustomCover(
              bookPath: localPath,
              imageUrl: syncEntry.coverUrl!,
            )
            .then((savedPath) {
              if (savedPath != null) {
                return widget.libraryController.updateCustomCoverPath(
                  path: localPath,
                  customCoverPath: savedPath,
                );
              }
            }),
      );
    }

    return registered;
  }

  Future<void> _openDriveBook(DriveItem item) async {
    final localPath = await _ensureDownloaded(item);
    if (localPath == null || !mounted) return;
    final book = await _materializeLocalBook(item, localPath);
    if (!mounted) return;

    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => book.format == BookFormat.epub
            ? EpubReaderScreen(
                book: book,
                settingsController: widget.settingsController,
                libraryController: widget.libraryController,
              )
            : ReaderScreen(
                book: book,
                settingsController: widget.settingsController,
                libraryController: widget.libraryController,
              ),
      ),
    );
  }

  Future<void> _searchMetadataForDriveItem(DriveItem item) async {
    final existingSync = _driveService.entryForFileId(item.id);
    final selected = await BookMetadataSearchSheet.show(
      context,
      initialQuery: cleanSearchQueryFromFilename(
        existingSync?.title ?? item.displayTitle,
      ),
      metadataService: _metadataService,
    );
    if (selected == null || !mounted) return;

    final resolved = selected.rating == null
        ? await _metadataService.enrichCandidateRating(selected)
        : selected;

    final now = DateTime.now().millisecondsSinceEpoch;
    final updatedEntry = DriveBookSyncEntry(
      fileId: item.id,
      fileName: item.name,
      title: resolved.title,
      author: resolved.author ?? existingSync?.author,
      synopsis: resolved.synopsis ?? existingSync?.synopsis,
      genre: resolved.genre ?? existingSync?.genre,
      publishedYear: resolved.publishedYear ?? existingSync?.publishedYear,
      rating: resolved.rating ?? existingSync?.rating,
      ratingsCount: resolved.ratingsCount ?? existingSync?.ratingsCount,
      coverUrl: resolved.coverUrl ?? existingSync?.coverUrl,
      currentPage: existingSync?.currentPage ?? 1,
      pageCount: existingSync?.pageCount ?? 0,
      chapterProgress: existingSync?.chapterProgress ?? 0.0,
      lastReadAt: existingSync?.lastReadAt,
      isFavorite: existingSync?.isFavorite ?? false,
      updatedAt: now,
    );

    await _driveService.upsertSyncEntry(updatedEntry, syncImmediately: true);

    final cachedPath = await _driveService.getLocalCachedFilePath(item);
    if (cachedPath != null) {
      await widget.libraryController.updateBookMetadata(
        path: cachedPath,
        title: updatedEntry.title,
        author: updatedEntry.author,
        synopsis: updatedEntry.synopsis,
        genre: updatedEntry.genre,
        publishedYear: updatedEntry.publishedYear,
        rating: updatedEntry.rating,
        ratingsCount: updatedEntry.ratingsCount,
        coverUrl: updatedEntry.coverUrl,
      );
      if (updatedEntry.coverUrl != null && updatedEntry.coverUrl!.isNotEmpty) {
        final localBook = widget.libraryController.findBookByPath(cachedPath);
        final savedCover = await _metadataService.downloadAndSaveCustomCover(
          bookPath: cachedPath,
          imageUrl: updatedEntry.coverUrl!,
          previousCustomCoverPath: localBook?.customCoverPath,
        );
        if (savedCover != null) {
          await widget.libraryController.updateCustomCoverPath(
            path: cachedPath,
            customCoverPath: savedCover,
          );
        }
      }
    }

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Metadados salvos e sincronizados no Google Drive.'),
        ),
      );
    }
  }

  Future<void> _clearMetadataForDriveItem(DriveItem item) async {
    final existingSync = _driveService.entryForFileId(item.id);
    if (existingSync != null) {
      await _driveService.upsertSyncEntry(
        existingSync.copyWith(
          title: item.displayTitle,
          clearMetadata: true,
          updatedAt: DateTime.now().millisecondsSinceEpoch,
        ),
        syncImmediately: true,
      );
    }
    final cachedPath = await _driveService.getLocalCachedFilePath(item);
    if (cachedPath != null) {
      await widget.libraryController.clearBookMetadata(
        path: cachedPath,
        defaultTitle: item.displayTitle,
      );
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Metadados removidos.')),
      );
    }
  }

  Future<void> _openDriveDetails(DriveItem item) async {
    final cachedPath = await _driveService.getLocalCachedFilePath(item);
    if (!mounted) return;
    if (cachedPath != null) {
      final book = await _materializeLocalBook(item, cachedPath);
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (context) => BookDetailsScreen(
            bookPath: book.path,
            initialBook: book,
            settingsController: widget.settingsController,
            libraryController: widget.libraryController,
          ),
        ),
      );
      return;
    }

    final syncEntry = _driveService.entryForFileId(item.id);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        final colorScheme = theme.colorScheme;
        final title = (syncEntry?.title.isNotEmpty == true)
            ? syncEntry!.title
            : item.displayTitle;
        return SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    _DriveBookThumbnail(
                      item: item,
                      coverUrl: syncEntry?.coverUrl,
                      width: 78,
                      height: 112,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            title,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (syncEntry?.author != null &&
                              syncEntry!.author!.isNotEmpty) ...<Widget>[
                            const SizedBox(height: 4),
                            Text(
                              syncEntry.author!,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                          const SizedBox(height: 6),
                          Text(
                            '${item.formatLabel} • ${item.formattedSize}'
                            '${syncEntry?.publishedYear != null ? ' • ${syncEntry!.publishedYear}' : ''}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                          if (syncEntry?.genre != null &&
                              syncEntry!.genre!.isNotEmpty) ...<Widget>[
                            const SizedBox(height: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: colorScheme.secondaryContainer,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                syncEntry.genre!,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: colorScheme.onSecondaryContainer,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
                if (syncEntry?.synopsis != null &&
                    syncEntry!.synopsis!.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 16),
                  Text(
                    syncEntry.synopsis!,
                    style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
                  ),
                ],
                const SizedBox(height: 18),
                FilledButton.icon(
                  onPressed: () {
                    Navigator.pop(sheetContext);
                    _openDriveBook(item);
                  },
                  icon: const Icon(Icons.download_rounded),
                  label: const Text('Baixar e ler'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(sheetContext);
                    _searchMetadataForDriveItem(item);
                  },
                  icon: const Icon(Icons.travel_explore_rounded),
                  label: const Text('Buscar metadados'),
                ),
                if (syncEntry?.hasMetadata == true) ...<Widget>[
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: () {
                      Navigator.pop(sheetContext);
                      _clearMetadataForDriveItem(item);
                    },
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      color: colorScheme.error,
                    ),
                    label: Text(
                      'Excluir metadados',
                      style: TextStyle(color: colorScheme.error),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _removeLocalDownload(DriveItem item) async {
    final cachedPath = await _driveService.getLocalCachedFilePath(item);
    await _driveService.deleteLocalCachedBook(item);
    if (cachedPath != null) {
      await widget.libraryController.removeBookByPath(cachedPath);
    }
    if (!mounted) return;
    setState(() {
      _cachedFileIds = Set<String>.from(_cachedFileIds)..remove(item.id);
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Arquivo local removido. Seus metadados e progresso continuam salvos no Drive.',
        ),
      ),
    );
  }

  Future<void> _showBookMenu(DriveItem item, {required bool isCached}) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      builder: (context) {
        final theme = Theme.of(context);
        return SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ListTile(
                leading: const Icon(Icons.menu_book_rounded),
                title: const Text('Abrir livro'),
                onTap: () => Navigator.pop(context, 'open'),
              ),
              ListTile(
                leading: const Icon(Icons.travel_explore_rounded),
                title: const Text('Buscar metadados'),
                onTap: () => Navigator.pop(context, 'search_metadata'),
              ),
              ListTile(
                leading: const Icon(Icons.info_outline_rounded),
                title: const Text('Detalhes / Sinopse'),
                onTap: () => Navigator.pop(context, 'details'),
              ),
              if (isCached)
                ListTile(
                  leading: Icon(
                    Icons.delete_outline_rounded,
                    color: theme.colorScheme.error,
                  ),
                  title: Text(
                    'Remover download local',
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                  onTap: () => Navigator.pop(context, 'remove_download'),
                ),
            ],
          ),
        );
      },
    );

    if (!mounted || action == null) return;
    switch (action) {
      case 'open':
        await _openDriveBook(item);
      case 'search_metadata':
        await _searchMetadataForDriveItem(item);
      case 'details':
        await _openDriveDetails(item);
      case 'remove_download':
        await _removeLocalDownload(item);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    if (!_driveService.isSignedIn) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    color: colorScheme.primaryContainer.withValues(alpha: 0.7),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.add_to_drive_rounded,
                    size: 36,
                    color: colorScheme.onPrimaryContainer,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Conectar ao Google Drive',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontFamily: 'serif',
                    fontWeight: FontWeight.w700,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  'Navegue pelas suas pastas do Drive para abrir seus PDFs e EPUBs. Os metadados e o progresso de leitura ficam salvos com segurança na pasta oculta do app no seu próprio Drive.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                  textAlign: TextAlign.center,
                ),
                if (_driveService.lastError != null) ...<Widget>[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: colorScheme.errorContainer.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      _driveService.lastError!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onErrorContainer,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: _driveService.isBusy ? null : _handleSignIn,
                  icon: _driveService.isBusy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.login_rounded),
                  label: Text(
                    _driveService.isBusy
                        ? 'Conectando...'
                        : 'Entrar com Google',
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Column(
      children: <Widget>[
        _buildAccountBar(theme, colorScheme),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          child: TextField(
            controller: _searchController,
            textInputAction: TextInputAction.search,
            onSubmitted: _submitSearch,
            decoration: InputDecoration(
              hintText: 'Buscar PDF ou EPUB no Drive...',
              isDense: true,
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _searchController.text.isNotEmpty ||
                      _activeSearchQuery.isNotEmpty
                  ? IconButton(
                      tooltip: 'Limpar busca',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () {
                        _searchController.clear();
                        _submitSearch('');
                      },
                    )
                  : null,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onChanged: (_) => setState(() {}),
          ),
        ),
        if (_activeSearchQuery.isEmpty) _buildBreadcrumbs(theme, colorScheme),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _syncAndReload,
            child: _buildBody(theme, colorScheme),
          ),
        ),
      ],
    );
  }

  Widget _buildAccountBar(ThemeData theme, ColorScheme colorScheme) {
    final email = _driveService.userEmail ?? 'Conta conectada';
    final display = _driveService.userDisplayName ?? email;
    final initial =
        display.isNotEmpty ? display.substring(0, 1).toUpperCase() : 'G';
    final syncLabel = _driveService.isSyncing
        ? 'Sincronizando metadados...'
        : _driveService.lastSyncedAt != null
            ? 'Sincronizado com seu Drive'
            : email;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
        border: Border(
          bottom: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.6),
          ),
        ),
      ),
      child: Row(
        children: <Widget>[
          CircleAvatar(
            radius: 16,
            backgroundImage: _driveService.userPhotoUrl != null
                ? NetworkImage(_driveService.userPhotoUrl!)
                : null,
            child: _driveService.userPhotoUrl == null
                ? Text(
                    initial,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  )
                : null,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  display,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  syncLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Sincronizar agora',
            onPressed: _driveService.isSyncing ? null : _syncAndReload,
            icon: _driveService.isSyncing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.sync_rounded),
          ),
          TextButton(
            onPressed: _handleSignOut,
            child: const Text('Sair'),
          ),
        ],
      ),
    );
  }

  Widget _buildBreadcrumbs(ThemeData theme, ColorScheme colorScheme) {
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: _breadcrumbs.length,
        separatorBuilder: (_, _) => Center(
          child: Icon(
            Icons.chevron_right_rounded,
            size: 18,
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        itemBuilder: (context, index) {
          final crumb = _breadcrumbs[index];
          final isCurrent = index == _breadcrumbs.length - 1;
          return Center(
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: isCurrent ? null : () => _jumpToBreadcrumb(index),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Text(
                  crumb.name,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: isCurrent
                        ? colorScheme.primary
                        : colorScheme.onSurfaceVariant,
                    fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildBody(ThemeData theme, ColorScheme colorScheme) {
    if (_loadingItems && _items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_listError != null && _items.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(24),
        children: <Widget>[
          const SizedBox(height: 36),
          Icon(Icons.cloud_off_rounded, size: 48, color: colorScheme.error),
          const SizedBox(height: 12),
          Text(
            _listError!,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
          Center(
            child: OutlinedButton.icon(
              onPressed: _loadCurrentFolder,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Tentar novamente'),
            ),
          ),
        ],
      );
    }

    if (_items.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(24),
        children: <Widget>[
          const SizedBox(height: 48),
          Icon(
            Icons.folder_open_rounded,
            size: 48,
            color: colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 12),
          Text(
            _activeSearchQuery.isNotEmpty
                ? 'Nenhum PDF ou EPUB encontrado para "$_activeSearchQuery".'
                : 'Nenhuma pasta ou livro PDF/EPUB nesta pasta do Drive.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
      itemCount: _items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 4),
      itemBuilder: (context, index) {
        final item = _items[index];
        if (item.isFolder) {
          return Card(
            elevation: 0,
            color: colorScheme.surfaceContainerLow,
            child: ListTile(
              leading: Icon(
                Icons.folder_rounded,
                color: colorScheme.primary,
                size: 30,
              ),
              title: Text(
                item.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => _openFolder(item),
            ),
          );
        }

        final syncEntry = _driveService.entryForFileId(item.id);
        final isCached = _cachedFileIds.contains(item.id);
        final displayTitle = (syncEntry?.title.isNotEmpty == true)
            ? syncEntry!.title
            : item.displayTitle;
        final subtitleParts = <String>[
          if (syncEntry?.author != null && syncEntry!.author!.isNotEmpty)
            syncEntry.author!,
          if (syncEntry != null && syncEntry.pageCount > 0)
            '${syncEntry.progressPercent}% • lido'
          else
            '${item.formatLabel} • ${item.formattedSize}',
        ];

        return Card(
          elevation: 0,
          color: colorScheme.surfaceContainerLow,
          child: ListTile(
            contentPadding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
            leading: _DriveBookThumbnail(
              item: item,
              coverUrl: syncEntry?.coverUrl,
              width: 44,
              height: 62,
            ),
            title: Text(
              displayTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    subtitleParts.join(' • '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (isCached) ...<Widget>[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      'Offline',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            trailing: IconButton(
              tooltip: 'Opções',
              icon: const Icon(Icons.more_vert_rounded),
              onPressed: () => _showBookMenu(item, isCached: isCached),
            ),
            onTap: () => _openDriveBook(item),
            onLongPress: () => _showBookMenu(item, isCached: isCached),
          ),
        );
      },
    );
  }
}

class _DriveBookThumbnail extends StatelessWidget {
  const _DriveBookThumbnail({
    required this.item,
    required this.coverUrl,
    required this.width,
    required this.height,
  });

  final DriveItem item;
  final String? coverUrl;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final fallback = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      alignment: Alignment.center,
      child: Text(
        item.formatLabel,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: colorScheme.onSecondaryContainer,
        ),
      ),
    );

    if (coverUrl == null || coverUrl!.isEmpty) {
      return fallback;
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.network(
        coverUrl!,
        width: width,
        height: height,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback,
      ),
    );
  }
}
