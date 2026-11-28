import 'package:flutter/material.dart';

import '../../controllers/library_controller.dart';
import '../../controllers/settings_controller.dart';
import '../../core/services/folder_picker_service.dart';
import '../../core/theme/app_theme.dart';
import '../../models/book.dart';
import '../reader/epub_reader_screen.dart';
import '../reader/reader_screen.dart';
import 'book_details_screen.dart';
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

class _LibraryScreenState extends State<LibraryScreen> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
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
                  'Sinopse, autor, avaliações e capas alternativas',
                ),
                onTap: () => Navigator.of(context).pop('details'),
              ),
              ListTile(
                leading: Icon(
                  book.isFavorite
                      ? Icons.bookmark_remove_outlined
                      : Icons.bookmark_add_outlined,
                ),
                title: Text(
                  book.isFavorite ? 'Remover dos favoritos' : 'Favoritar',
                ),
                onTap: () => Navigator.of(context).pop('favorite'),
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
      case 'favorite':
        await widget.libraryController.toggleFavorite(book);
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
        final continueBook = library.continueReadingBook;
        final showContinueCard = continueBook != null &&
            library.searchQuery.trim().isEmpty &&
            !library.favoritesOnly;

        return Scaffold(
          appBar: AppBar(
            title: const Text('PixelReader'),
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
            ],
          ),
          body: library.isLoading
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
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  _SearchBar(
                                    controller: _searchController,
                                    onChanged: library.setSearchQuery,
                                  ),
                                  const SizedBox(height: 10),
                                  Row(
                                    children: <Widget>[
                                      FilterChip(
                                        selected: !library.favoritesOnly,
                                        label: Text(
                                          'Todos (${library.allBooks.length})',
                                        ),
                                        onSelected: (_) =>
                                            library.setFavoritesOnly(false),
                                      ),
                                      const SizedBox(width: 8),
                                      FilterChip(
                                        selected: library.favoritesOnly,
                                        label: const Text('Favoritos'),
                                        avatar: const Icon(
                                          Icons.bookmark_outline_rounded,
                                          size: 16,
                                        ),
                                        onSelected: (_) => library
                                            .setFavoritesOnly(!library.favoritesOnly),
                                      ),
                                    ],
                                  ),
                                  if (library.lastError != null) ...<Widget>[
                                    const SizedBox(height: 10),
                                    Text(
                                      library.lastError!,
                                      style: theme.textTheme.bodySmall?.copyWith(
                                        color: colorScheme.error,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                          if (showContinueCard)
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                                child: _ContinueReadingCard(
                                  book: continueBook,
                                  onTap: () => _openBook(continueBook),
                                  onLongPress: () =>
                                      _showBookActionsSheet(continueBook),
                                  onCoverResolved: (coverPath) {
                                    library.updateCoverPath(
                                      path: continueBook.path,
                                      coverPath: coverPath,
                                    );
                                  },
                                ),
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
                                        library.favoritesOnly
                                            ? 'Nenhum livro favoritado ainda'
                                            : 'Nenhum PDF encontrado aqui',
                                        style: theme.textTheme.titleMedium,
                                        textAlign: TextAlign.center,
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        library.favoritesOnly
                                            ? 'Marque seus livros preferidos para encontrá-los rápido.'
                                            : 'Puxe para atualizar ou verifique as pastas configuradas.',
                                        style: theme.textTheme.bodySmall,
                                        textAlign: TextAlign.center,
                                      ),
                                      if (!library.favoritesOnly) ...<Widget>[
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
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: colorScheme.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Icon(
                  Icons.auto_stories_rounded,
                  size: 36,
                  color: colorScheme.primary,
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

class _ContinueReadingCard extends StatelessWidget {
  const _ContinueReadingCard({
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
    final unit = book.format == BookFormat.epub ? 'Capítulo' : 'Página';
    final pageText = book.pageCount > 0
        ? '$unit ${book.currentPage} de ${book.pageCount} (${book.progressPercent}%)'
        : '$unit ${book.currentPage}';

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: <Widget>[
              SizedBox(
                width: 66,
                height: 94,
                child: BookCover(
                  book: book,
                  onCoverResolved: onCoverResolved,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'CONTINUAR LENDO',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colorScheme.primary,
                        letterSpacing: 1.0,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      book.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontFamily: 'serif',
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (book.author != null &&
                        book.author!.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 2),
                      Text(
                        book.author!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                    const SizedBox(height: 6),
                    Text(pageText, style: theme.textTheme.bodySmall),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: book.pageCount > 0 ? book.progress : null,
                        minHeight: 4,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.arrow_forward_ios_rounded,
                size: 16,
                color: colorScheme.onSurface.withValues(alpha: 0.5),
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
                        Icons.bookmark_rounded,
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
          if (book.hasStarted && book.pageCount > 0) ...<Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: book.progress,
                minHeight: 3,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              '${book.progressPercent}% • ${book.folderName}',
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
                ? Icons.bookmark_rounded
                : Icons.bookmark_border_rounded,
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
                      ? Icons.bookmark_rounded
                      : Icons.bookmark_border_rounded,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
