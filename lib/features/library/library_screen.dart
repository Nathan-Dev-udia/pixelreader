import 'package:flutter/material.dart';

import '../../controllers/library_controller.dart';
import '../../controllers/settings_controller.dart';
import '../../core/services/folder_picker_service.dart';
import '../../core/theme/app_theme.dart';
import '../../models/book.dart';
import '../reader/epub_reader_screen.dart';
import '../reader/reader_screen.dart';
import '../shelves/shelves_screen.dart';
import 'book_details_screen.dart';
import 'quotes_tab_content.dart';
import 'widgets/book_cover.dart';

/// Tela principal da biblioteca estilo Kindle com modos de visualização e busca.
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({
    super.key,
    required this.settingsController,
    required this.libraryController,
    required this.onOpenFoldersTab,
  });

  final SettingsController settingsController;
  final LibraryController libraryController;
  final VoidCallback onOpenFoldersTab;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen>
    with SingleTickerProviderStateMixin {
  final TextEditingController _searchController = TextEditingController();
  final GlobalKey<QuotesTabContentState> _quotesTabKey =
      GlobalKey<QuotesTabContentState>();
  late final TabController _tabController;
  int _activeTabIndex = 0;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 3,
      vsync: this,
      animationDuration: const Duration(milliseconds: 140),
    );
    _tabController.addListener(() {
      if (_tabController.index == 2 && !_tabController.indexIsChanging) {
        _quotesTabKey.currentState?.reload();
      }
      if (mounted && _tabController.index != _activeTabIndex) {
        setState(() {
          _activeTabIndex = _tabController.index;
        });
      }
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openBook(Book book) async {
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

  Future<void> _openBookDetails(Book book) async {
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
  }

  Future<void> _showBookActionsSheet(Book book) async {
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
                title: Text(
                  book.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontFamily: 'serif',
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  book.author != null && book.author!.isNotEmpty
                      ? '${book.author!} • ${book.formatLabel}'
                      : '${book.folderName} • ${book.formatLabel}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.menu_book_rounded),
                title: Text(book.hasStarted ? 'Continuar lendo' : 'Abrir livro'),
                onTap: () => Navigator.of(context).pop('open'),
              ),
              ListTile(
                leading: const Icon(Icons.info_outline_rounded),
                title: const Text('Ver detalhes'),
                subtitle: const Text(
                  'Sinopse, autor, gênero, avaliações e capas alternativas',
                ),
                onTap: () => Navigator.of(context).pop('details'),
              ),
              ListTile(
                leading: const Icon(Icons.collections_bookmark_outlined),
                title: const Text('Prateleiras'),
                subtitle: const Text('Adicionar ou remover de listas/pastas'),
                onTap: () => Navigator.of(context).pop('shelves'),
              ),
              ListTile(
                leading: Icon(
                  book.isFavorite
                      ? Icons.star_rounded
                      : Icons.star_border_rounded,
                ),
                title: Text(
                  book.isFavorite ? 'Remover dos favoritos' : 'Favoritar',
                ),
                onTap: () => Navigator.of(context).pop('favorite'),
              ),
              ListTile(
                leading: Icon(
                  book.isRead
                      ? Icons.check_circle_rounded
                      : Icons.check_circle_outline_rounded,
                ),
                title: Text(
                  book.isRead ? 'Desmarcar como lido' : 'Marcar como lido',
                ),
                onTap: () => Navigator.of(context).pop('toggle_read'),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.visibility_off_outlined),
                title: const Text('Ocultar da biblioteca'),
                subtitle: const Text(
                  'Mantém o arquivo no aparelho; restaurável em Ajustes',
                ),
                onTap: () => Navigator.of(context).pop('hide'),
              ),
              ListTile(
                leading: Icon(
                  Icons.delete_forever_outlined,
                  color: theme.colorScheme.error,
                ),
                title: Text(
                  'Excluir do aparelho',
                  style: TextStyle(color: theme.colorScheme.error),
                ),
                subtitle: const Text(
                  'Apaga o arquivo do armazenamento do telefone',
                ),
                onTap: () => Navigator.of(context).pop('delete_device'),
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );

    if (!mounted || action == null) return;
    switch (action) {
      case 'open':
        await _openBook(book);
      case 'details':
        await _openBookDetails(book);
      case 'shelves':
        await showBookShelvesSheet(
          context: context,
          book: book,
          libraryController: widget.libraryController,
        );
      case 'favorite':
        await widget.libraryController.toggleFavorite(book);
      case 'toggle_read':
        await widget.libraryController.toggleBookRead(book);
      case 'hide':
        await hideBookWithUndo(
          context,
          book: book,
          libraryController: widget.libraryController,
        );
      case 'delete_device':
        await confirmAndDeleteBookFromDevice(
          context,
          book: book,
          libraryController: widget.libraryController,
        );
    }
  }

  Future<void> _pickFolderDirectly() async {
    if (!widget.libraryController.hasPermission) {
      final granted = await widget.libraryController.requestPermissionAndScan();
      if (!granted) return;
    }
    final dir = await FolderPickerService.pickFolderPath();
    if (dir == null) return;
    await widget.settingsController.addWatchedFolder(dir);
    await widget.libraryController.refreshLibrary();
  }

  Future<void> _enableScanAllStorage() async {
    if (!widget.libraryController.hasPermission) {
      final granted = await widget.libraryController.requestPermissionAndScan();
      if (!granted) return;
    }
    await widget.settingsController.setScanAllStorage(true);
    await widget.libraryController.refreshLibrary();
  }

  Future<void> _openSeriesPickerSheet(LibraryController library) async {
    final seriesList = library.availableSeries;
    if (seriesList.isEmpty) return;

    final chosen = await showModalBottomSheet<String?>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ListTile(
                leading: const Icon(Icons.auto_awesome_motion_outlined),
                title: const Text('Todas as séries'),
                selected: library.selectedSeries == null,
                onTap: () => Navigator.of(sheetContext).pop(''),
              ),
              const Divider(height: 1),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: seriesList.length,
                  itemBuilder: (context, index) {
                    final entry = seriesList[index];
                    return ListTile(
                      leading: const Icon(Icons.collections_bookmark_outlined),
                      title: Text(
                        entry.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: Text('${entry.count}'),
                      selected: library.selectedSeries?.toLowerCase() ==
                          entry.name.toLowerCase(),
                      onTap: () => Navigator.of(sheetContext).pop(entry.name),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );

    if (!mounted || chosen == null) return;
    library.setSelectedSeries(chosen.isEmpty ? null : chosen, toggleIfSame: false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[
        widget.settingsController,
        widget.libraryController,
      ]),
      builder: (context, _) {
        final library = widget.libraryController;
        final settings = widget.settingsController;
        final books = library.visibleBooks;

        final booksTab = library.isLoading
            ? const Center(child: CircularProgressIndicator())
            : !settings.hasSourcesConfigured && library.allBooks.isEmpty
                ? _EmptySetupState(
                    onPickFolder: _pickFolderDirectly,
                    onScanAll: _enableScanAllStorage,
                  )
                : RefreshIndicator(
                    onRefresh: library.refreshLibrary,
                    child: CustomScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      slivers: <Widget>[
                        SliverToBoxAdapter(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Padding(
                                padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                                child: _SearchBar(
                                  controller: _searchController,
                                  onChanged: library.setSearchQuery,
                                ),
                              ),
                              SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                padding: const EdgeInsets.symmetric(horizontal: 16),
                                child: Row(
                                  children: <Widget>[
                                    FilterChip(
                                      selected: !library.favoritesOnly &&
                                          !library.readOnly &&
                                          library.selectedGenre == null &&
                                          library.selectedSeries == null,
                                      label: Text(
                                        'Todos (${library.allBooks.length})',
                                      ),
                                      onSelected: (_) => library.clearFilters(),
                                    ),
                                    const SizedBox(width: 8),
                                    FilterChip(
                                      selected: library.favoritesOnly,
                                      label: const Text('Favoritos'),
                                      avatar: Icon(
                                        library.favoritesOnly
                                            ? Icons.star_rounded
                                            : Icons.star_border_rounded,
                                        size: 16,
                                      ),
                                      onSelected: (_) => library.setFavoritesOnly(
                                        !library.favoritesOnly,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    FilterChip(
                                      selected: library.readOnly,
                                      label: Text(
                                        library.readBooksCount > 0
                                            ? 'Lidos (${library.readBooksCount})'
                                            : 'Lidos',
                                      ),
                                      avatar: Icon(
                                        library.readOnly
                                            ? Icons.check_circle_rounded
                                            : Icons.check_circle_outline_rounded,
                                        size: 16,
                                      ),
                                      onSelected: (_) => library.setReadOnly(
                                        !library.readOnly,
                                      ),
                                    ),
                                    if (library.availableSeries.isNotEmpty) ...<Widget>[
                                      const SizedBox(width: 8),
                                      FilterChip(
                                        selected: library.selectedSeries != null,
                                        avatar: const Icon(
                                          Icons.auto_awesome_motion_outlined,
                                          size: 16,
                                        ),
                                        label: ConstrainedBox(
                                          constraints: const BoxConstraints(
                                            maxWidth: 160,
                                          ),
                                          child: Text(
                                            library.selectedSeries != null
                                                ? 'Série: ${library.selectedSeries!}'
                                                : 'Séries (${library.availableSeries.length})',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        onSelected: (_) =>
                                            _openSeriesPickerSheet(library),
                                      ),
                                    ],
                                    for (final genre
                                        in library.availableGenres) ...<Widget>[
                                      const SizedBox(width: 8),
                                      FilterChip(
                                        selected: library.selectedGenre
                                                ?.toLowerCase() ==
                                            genre.name.toLowerCase(),
                                        label: Text(
                                          '${genre.name} (${genre.count})',
                                        ),
                                        onSelected: (_) =>
                                            library.setSelectedGenre(genre.name),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              if (library.lastError != null)
                                Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(16, 10, 16, 0),
                                  child: Text(
                                    library.lastError!,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: colorScheme.error,
                                    ),
                                  ),
                                ),
                              const SizedBox(height: 12),
                            ],
                          ),
                        ),
                        if (books.isEmpty)
                          SliverFillRemaining(
                            hasScrollBody: false,
                            child: Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    Icon(
                                      Icons.menu_book_outlined,
                                      size: 42,
                                      color: colorScheme.primary
                                          .withValues(alpha: 0.7),
                                    ),
                                    const SizedBox(height: 12),
                                    Text(
                                      library.selectedSeries != null
                                          ? 'Nenhum livro encontrado nesta série'
                                          : library.selectedGenre != null
                                              ? 'Nenhum livro encontrado com este gênero'
                                              : library.readOnly
                                                  ? 'Nenhum livro marcado como lido'
                                                  : library.favoritesOnly
                                                      ? 'Nenhum livro favoritado ainda'
                                                      : 'Nenhum documento encontrado aqui',
                                      style: theme.textTheme.titleMedium,
                                      textAlign: TextAlign.center,
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      library.selectedSeries != null
                                          ? 'Nenhum livro corresponde à série "${library.selectedSeries!}".'
                                          : library.selectedGenre != null
                                              ? 'Nenhum livro corresponde ao filtro "${library.selectedGenre!}".'
                                              : library.readOnly
                                                  ? 'Livros concluídos (≥98%) ou marcados manualmente aparecerão aqui.'
                                                  : library.favoritesOnly
                                                      ? 'Marque seus livros preferidos para encontrá-los rápido.'
                                                      : 'Puxe para atualizar ou verifique as pastas configuradas.',
                                      style: theme.textTheme.bodySmall,
                                      textAlign: TextAlign.center,
                                    ),
                                    if (library.selectedSeries != null ||
                                        library.selectedGenre != null ||
                                        library.readOnly ||
                                        library.favoritesOnly) ...<Widget>[
                                      const SizedBox(height: 14),
                                      OutlinedButton.icon(
                                        onPressed: library.clearFilters,
                                        icon: const Icon(Icons.filter_alt_off_outlined),
                                        label: const Text('Limpar filtros'),
                                      ),
                                    ] else ...<Widget>[
                                      const SizedBox(height: 14),
                                      OutlinedButton.icon(
                                        onPressed: widget.onOpenFoldersTab,
                                        icon: const Icon(
                                          Icons.folder_open_rounded,
                                        ),
                                        label: const Text('Gerenciar pastas'),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          )
                        else
                          _buildBooksSliver(
                            books: books,
                            viewMode: settings.libraryViewMode,
                            library: library,
                          ),
                      ],
                    ),
                  );

        return Scaffold(
          appBar: AppBar(
            title: const Text('Biblioteca'),
            actions: <Widget>[
              if (library.isScanning)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12),
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              if (_tabController.index == 0) ...<Widget>[
                PopupMenuButton<LibrarySortOrder>(
                  tooltip: 'Ordenar por',
                  icon: const Icon(Icons.sort_rounded),
                  initialValue: library.sortOrder,
                  onSelected: library.setSortOrder,
                  itemBuilder: (context) => LibrarySortOrder.values
                      .map(
                        (order) => PopupMenuItem<LibrarySortOrder>(
                          value: order,
                          child: Row(
                            children: <Widget>[
                              if (library.sortOrder == order)
                                const Icon(Icons.check_rounded, size: 18)
                              else
                                const SizedBox(width: 18),
                              const SizedBox(width: 8),
                              Text(order.label),
                            ],
                          ),
                        ),
                      )
                      .toList(growable: false),
                ),
                PopupMenuButton<LibraryViewMode>(
                  tooltip: 'Modo de visualização',
                  icon: Icon(
                    switch (settings.libraryViewMode) {
                      LibraryViewMode.grid => Icons.grid_view_rounded,
                      LibraryViewMode.compactList => Icons.view_headline_rounded,
                      LibraryViewMode.detailedList => Icons.view_agenda_outlined,
                    },
                  ),
                  initialValue: settings.libraryViewMode,
                  onSelected: settings.setLibraryViewMode,
                  itemBuilder: (context) => LibraryViewMode.values
                      .map(
                        (mode) => PopupMenuItem<LibraryViewMode>(
                          value: mode,
                          child: Row(
                            children: <Widget>[
                              if (settings.libraryViewMode == mode)
                                const Icon(Icons.check_rounded, size: 18)
                              else
                                const SizedBox(width: 18),
                              const SizedBox(width: 8),
                              Text(mode.label),
                            ],
                          ),
                        ),
                      )
                      .toList(growable: false),
                ),
              ] else if (_tabController.index == 1)
                IconButton(
                  tooltip: settings.shelvesGridView
                      ? 'Exibir em lista'
                      : 'Exibir em grade',
                  icon: Icon(
                    settings.shelvesGridView
                        ? Icons.view_list_rounded
                        : Icons.grid_view_rounded,
                  ),
                  onPressed: () =>
                      settings.setShelvesGridView(!settings.shelvesGridView),
                )
              else
                IconButton(
                  tooltip: 'Exportar citações',
                  icon: const Icon(Icons.ios_share_rounded),
                  onPressed: () => _quotesTabKey.currentState?.showExportSheet(),
                ),
            ],
            bottom: TabBar(
              controller: _tabController,
              tabs: const <Widget>[
                Tab(text: 'Livros'),
                Tab(text: 'Prateleiras'),
                Tab(text: 'Citações'),
              ],
            ),
          ),
          body: TabBarView(
            controller: _tabController,
            children: <Widget>[
              _KeepAliveTab(child: booksTab),
              _KeepAliveTab(
                child: ShelvesTabContent(
                  settingsController: settings,
                  libraryController: library,
                ),
              ),
              _KeepAliveTab(
                child: QuotesTabContent(
                  key: _quotesTabKey,
                  settingsController: settings,
                  libraryController: library,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBooksSliver({
    required List<Book> books,
    required LibraryViewMode viewMode,
    required LibraryController library,
  }) {
    switch (viewMode) {
      case LibraryViewMode.grid:
        return SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          sliver: SliverGrid(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 155,
              mainAxisSpacing: 16,
              crossAxisSpacing: 14,
              childAspectRatio: 0.48,
            ),
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                final book = books[index];
                return _BookGridTile(
                  book: book,
                  onTap: () => _openBook(book),
                  onLongPress: () => _showBookActionsSheet(book),
                  onCoverResolved: (coverPath) {
                    library.updateCoverPath(
                      path: book.path,
                      coverPath: coverPath,
                    );
                  },
                );
              },
              childCount: books.length,
            ),
          ),
        );
      case LibraryViewMode.compactList:
        return SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                final book = books[index];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _BookCompactTile(
                    book: book,
                    onTap: () => _openBook(book),
                    onLongPress: () => _showBookActionsSheet(book),
                    onToggleFavorite: () => library.toggleFavorite(book),
                  ),
                );
              },
              childCount: books.length,
            ),
          ),
        );
      case LibraryViewMode.detailedList:
        return SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                final book = books[index];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _BookDetailedTile(
                    book: book,
                    onTap: () => _openBook(book),
                    onLongPress: () => _showBookActionsSheet(book),
                    onToggleFavorite: () => library.toggleFavorite(book),
                    onCoverResolved: (coverPath) {
                      library.updateCoverPath(
                        path: book.path,
                        coverPath: coverPath,
                      );
                    },
                  ),
                );
              },
              childCount: books.length,
            ),
          ),
        );
    }
  }
}

class _SearchBar extends StatelessWidget {
  const _SearchBar({
    required this.controller,
    required this.onChanged,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return TextField(
      controller: controller,
      onChanged: onChanged,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: 'Buscar livro ou pasta...',
        prefixIcon: const Icon(Icons.search_rounded, size: 20),
        suffixIcon: controller.text.isEmpty
            ? null
            : IconButton(
                onPressed: () {
                  controller.clear();
                  onChanged('');
                },
                icon: const Icon(Icons.close_rounded, size: 18),
              ),
        filled: true,
        fillColor: colorScheme.surfaceContainerLow,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(
            color: colorScheme.outline.withValues(alpha: 0.4),
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(
            color: colorScheme.outline.withValues(alpha: 0.4),
          ),
        ),
      ),
    );
  }
}

class _EmptySetupState extends StatelessWidget {
  const _EmptySetupState({
    required this.onPickFolder,
    required this.onScanAll,
  });

  final VoidCallback onPickFolder;
  final VoidCallback onScanAll;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: colorScheme.primary.withValues(alpha: 0.18),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: Image.asset(
                    'assets/images/app_logo.png',
                    width: 84,
                    height: 84,
                    fit: BoxFit.cover,
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'Sua estante está pronta',
                style: theme.textTheme.headlineSmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 10),
              Text(
                'Escolha uma ou mais pastas com seus PDFs para manter a biblioteca rápida e organizada, ou habilite a leitura de todos os documentos do aparelho.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurface.withValues(alpha: 0.78),
                  height: 1.45,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: onPickFolder,
                  icon: const Icon(Icons.create_new_folder_outlined),
                  label: const Text('Escolher pasta de livros'),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: onScanAll,
                  icon: const Icon(Icons.storage_rounded),
                  label: const Text('Ler todos os documentos'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BookGridTile extends StatelessWidget {
  const _BookGridTile({
    required this.book,
    required this.onTap,
    required this.onLongPress,
    required this.onCoverResolved,
  });

  final Book book;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final ValueChanged<String> onCoverResolved;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      onLongPress: onLongPress,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                BookCover(
                  book: book,
                  onCoverResolved: onCoverResolved,
                ),
                if (book.isFavorite)
                  Positioned(
                    top: 6,
                    right: 6,
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: colorScheme.surface.withValues(alpha: 0.9),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.star_rounded,
                        size: 14,
                        color: colorScheme.primary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 7),
          Text(
            book.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 3),
          if (book.isRead) ...<Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: const LinearProgressIndicator(
                value: 1.0,
                minHeight: 3,
              ),
            ),
            const SizedBox(height: 2),
            Row(
              children: <Widget>[
                Icon(
                  Icons.check_circle_rounded,
                  size: 12,
                  color: colorScheme.primary,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    'Lido',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 11,
                      color: colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ] else if (book.hasStarted && book.pageCount > 0) ...<Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: book.progress,
                minHeight: 3,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              '${book.progressPercent}% • lido',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
            ),
          ] else
            Text(
              '${book.folderName} • ${book.formattedSize}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
            ),
        ],
      ),
    );
  }
}

class _BookCompactTile extends StatelessWidget {
  const _BookCompactTile({
    required this.book,
    required this.onTap,
    required this.onLongPress,
    required this.onToggleFavorite,
  });

  final Book book;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onToggleFavorite;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final unitShort = book.format == BookFormat.epub ? 'Cap.' : 'Pág.';
    final subtitle = book.hasStarted && book.pageCount > 0
        ? '${book.folderName} • $unitShort ${book.currentPage}/${book.pageCount} (${book.progressPercent}%)'
        : '${book.folderName} • ${book.formattedSize}';

    return Card(
      child: ListTile(
        onTap: onTap,
        onLongPress: onLongPress,
        leading: Icon(
          book.format == BookFormat.epub
              ? Icons.auto_stories_outlined
              : Icons.picture_as_pdf_outlined,
        ),
        title: Text(
          book.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: IconButton(
          onPressed: onToggleFavorite,
          icon: Icon(
            book.isFavorite
                ? Icons.star_rounded
                : Icons.star_border_rounded,
          ),
        ),
      ),
    );
  }
}

class _BookDetailedTile extends StatelessWidget {
  const _BookDetailedTile({
    required this.book,
    required this.onTap,
    required this.onLongPress,
    required this.onToggleFavorite,
    required this.onCoverResolved,
  });

  final Book book;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onToggleFavorite;
  final ValueChanged<String> onCoverResolved;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: <Widget>[
              SizedBox(
                width: 56,
                height: 80,
                child: BookCover(
                  book: book,
                  onCoverResolved: onCoverResolved,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      book.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontFamily: 'serif',
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      book.author != null && book.author!.isNotEmpty
                          ? '${book.author!} • ${book.formattedSize}'
                          : '${book.folderName} • ${book.formattedSize}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall,
                    ),
                    if (book.hasStarted && book.pageCount > 0) ...<Widget>[
                      const SizedBox(height: 8),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(3),
                              child: LinearProgressIndicator(
                                value: book.progress,
                                minHeight: 4,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${book.progressPercent}%',
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                onPressed: onToggleFavorite,
                icon: Icon(
                  book.isFavorite
                      ? Icons.star_rounded
                      : Icons.star_border_rounded,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _KeepAliveTab extends StatefulWidget {
  const _KeepAliveTab({required this.child});

  final Widget child;

  @override
  State<_KeepAliveTab> createState() => _KeepAliveTabState();
}

class _KeepAliveTabState extends State<_KeepAliveTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
