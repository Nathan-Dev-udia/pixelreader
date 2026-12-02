import 'package:flutter/material.dart';

import '../../controllers/library_controller.dart';
import '../../controllers/settings_controller.dart';
import '../../core/services/book_metadata_service.dart';
import '../../core/services/folder_picker_service.dart';
import '../../models/book.dart';
import '../library/book_details_screen.dart';
import '../library/widgets/book_cover.dart';
import '../reader/epub_reader_screen.dart';
import '../reader/reader_screen.dart';
import '../shelves/shelves_screen.dart';

/// Tela inicial estilo Apple Books ("Lendo agora") com o último livro aberto em
/// destaque e um carrossel horizontal com os livros lidos recentemente.
class ReadingNowScreen extends StatelessWidget {
  const ReadingNowScreen({
    super.key,
    required this.settingsController,
    required this.libraryController,
    required this.onOpenLibraryTab,
    required this.onOpenFolders,
  });

  final SettingsController settingsController;
  final LibraryController libraryController;
  final VoidCallback onOpenLibraryTab;
  final VoidCallback onOpenFolders;

  Future<void> _openBook(BuildContext context, Book book) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => book.format == BookFormat.epub
            ? EpubReaderScreen(
                book: book,
                settingsController: settingsController,
                libraryController: libraryController,
              )
            : ReaderScreen(
                book: book,
                settingsController: settingsController,
                libraryController: libraryController,
              ),
      ),
    );
  }

  Future<void> _openBookDetails(BuildContext context, Book book) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => BookDetailsScreen(
          bookPath: book.path,
          initialBook: book,
          settingsController: settingsController,
          libraryController: libraryController,
        ),
      ),
    );
  }

  Future<void> _showBookActionsSheet(BuildContext context, Book book) async {
    final theme = Theme.of(context);
    final action = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      builder: (sheetContext) {
        return SafeArea(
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
                onTap: () => Navigator.of(sheetContext).pop('open'),
              ),
              ListTile(
                leading: const Icon(Icons.info_outline_rounded),
                title: const Text('Ver detalhes'),
                subtitle: const Text(
                  'Sinopse, autor, gênero, avaliações e capas alternativas',
                ),
                onTap: () => Navigator.of(sheetContext).pop('details'),
              ),
              ListTile(
                leading: const Icon(Icons.collections_bookmark_outlined),
                title: const Text('Prateleiras'),
                subtitle: const Text('Adicionar ou remover de listas/pastas'),
                onTap: () => Navigator.of(sheetContext).pop('shelves'),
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
                onTap: () => Navigator.of(sheetContext).pop('favorite'),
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
                onTap: () => Navigator.of(sheetContext).pop('toggle_read'),
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );

    if (!context.mounted || action == null) return;
    switch (action) {
      case 'open':
        await _openBook(context, book);
      case 'details':
        await _openBookDetails(context, book);
      case 'shelves':
        await showBookShelvesSheet(
          context: context,
          book: book,
          libraryController: libraryController,
        );
      case 'favorite':
        await libraryController.toggleFavorite(book);
      case 'toggle_read':
        await libraryController.toggleBookRead(book);
    }
  }

  Future<void> _pickFolderDirectly() async {
    if (!libraryController.hasPermission) {
      final granted = await libraryController.requestPermissionAndScan();
      if (!granted) return;
    }
    final dir = await FolderPickerService.pickFolderPath();
    if (dir == null) return;
    await settingsController.addWatchedFolder(dir);
    await libraryController.refreshLibrary();
  }

  Future<void> _enableScanAllStorage() async {
    if (!libraryController.hasPermission) {
      final granted = await libraryController.requestPermissionAndScan();
      if (!granted) return;
    }
    await settingsController.setScanAllStorage(true);
    await libraryController.refreshLibrary();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[
        settingsController,
        libraryController,
      ]),
      builder: (context, _) {
        final recent = libraryController.recentlyOpenedBooks;
        final allBooks = libraryController.allBooks;
        final heroBook = recent.isNotEmpty
            ? recent.first
            : (allBooks.isNotEmpty ? allBooks.first : null);

        final List<Book> carouselBooks;
        final String carouselTitle;
        if (heroBook != null && allBooks.length > 1) {
          final unopened = allBooks
              .where((b) => b.path != heroBook.path && b.lastReadAt == null)
              .toList(growable: true)
            ..sort(
              (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
            );
          final recentOthers = recent
              .where((b) => b.path != heroBook.path)
              .toList(growable: false);
          carouselBooks = <Book>[...recentOthers, ...unopened];
          carouselTitle =
              recent.length > 1 ? 'ABERTOS RECENTEMENTE' : 'SEUS LIVROS';
        } else {
          carouselBooks = const <Book>[];
          carouselTitle = 'ABERTOS RECENTEMENTE';
        }

        return Scaffold(
          body: SafeArea(
            child: libraryController.isLoading
                ? ListView(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
                    children: <Widget>[
                      _buildEditorialHeader(context),
                      const Divider(height: 22),
                      const SizedBox(height: 120),
                      const Center(child: CircularProgressIndicator()),
                    ],
                  )
                : !settingsController.hasSourcesConfigured && allBooks.isEmpty
                    ? _buildOnboarding(context)
                    : RefreshIndicator(
                        onRefresh: libraryController.refreshLibrary,
                        child: ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
                          children: <Widget>[
                            _buildEditorialHeader(context),
                            const Divider(height: 22),
                            if (heroBook == null)
                              _buildNoBooksState(context)
                            else ...<Widget>[
                              _HeroBookShowcase(
                                book: heroBook,
                                onTap: () => _openBook(context, heroBook),
                                onMoreTap: () =>
                                    _showBookActionsSheet(context, heroBook),
                                onCoverResolved: (coverPath) {
                                  libraryController.updateCoverPath(
                                    path: heroBook.path,
                                    coverPath: coverPath,
                                  );
                                },
                              ),
                              if (carouselBooks.isNotEmpty) ...<Widget>[
                                const SizedBox(height: 22),
                                const Divider(height: 1),
                                const SizedBox(height: 14),
                                Row(
                                  children: <Widget>[
                                    Expanded(
                                      child: Text(
                                        carouselTitle,
                                        style: theme.textTheme.labelMedium
                                            ?.copyWith(
                                          letterSpacing: 0.9,
                                          fontWeight: FontWeight.w700,
                                          color: colorScheme.onSurface
                                              .withValues(alpha: 0.62),
                                        ),
                                      ),
                                    ),
                                    TextButton(
                                      onPressed: onOpenLibraryTab,
                                      child: const Text('Ver biblioteca'),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                SizedBox(
                                  height: 214,
                                  child: ListView.separated(
                                    scrollDirection: Axis.horizontal,
                                    itemCount: carouselBooks.length,
                                    separatorBuilder: (_, _) =>
                                        const SizedBox(width: 14),
                                    itemBuilder: (context, index) {
                                      final item = carouselBooks[index];
                                      return _RecentCarouselCard(
                                        book: item,
                                        onTap: () => _openBook(context, item),
                                        onLongPress: () =>
                                            _showBookActionsSheet(context, item),
                                        onMoreTap: () =>
                                            _showBookActionsSheet(context, item),
                                        onCoverResolved: (coverPath) {
                                          libraryController.updateCoverPath(
                                            path: item.path,
                                            coverPath: coverPath,
                                          );
                                        },
                                      );
                                    },
                                  ),
                                ),
                              ] else ...<Widget>[
                                const SizedBox(height: 20),
                                OutlinedButton.icon(
                                  onPressed: onOpenLibraryTab,
                                  icon: const Icon(Icons.library_books_outlined),
                                  label: const Text('Explorar biblioteca'),
                                ),
                              ],
                            ],
                          ],
                        ),
                      ),
          ),
        );
      },
    );
  }

  Widget _buildEditorialHeader(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: <Widget>[
        Expanded(
          child: Text(
            'Lendo agora',
            style: theme.textTheme.headlineMedium?.copyWith(
              fontFamily: 'serif',
              fontWeight: FontWeight.w700,
              letterSpacing: -0.4,
            ),
          ),
        ),
        if (libraryController.isScanning) ...<Widget>[
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 12),
        ],
        ClipRRect(
          borderRadius: BorderRadius.circular(9),
          child: Image.asset(
            'assets/images/app_logo.png',
            width: 36,
            height: 36,
            fit: BoxFit.cover,
          ),
        ),
      ],
    );
  }

  Widget _buildOnboarding(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
      children: <Widget>[
        _buildEditorialHeader(context),
        const Divider(height: 22),
        const SizedBox(height: 24),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Column(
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
                  'Escolha onde estão seus livros e PDFs ou habilite a leitura de todos os documentos do aparelho.',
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
                    onPressed: _pickFolderDirectly,
                    icon: const Icon(Icons.create_new_folder_outlined),
                    label: const Text('Escolher pasta de livros'),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _enableScanAllStorage,
                    icon: const Icon(Icons.storage_rounded),
                    label: const Text('Ler todos os documentos'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildNoBooksState(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 12),
      child: Column(
        children: <Widget>[
          Icon(
            Icons.menu_book_outlined,
            size: 48,
            color: theme.colorScheme.primary.withValues(alpha: 0.7),
          ),
          const SizedBox(height: 14),
          Text(
            'Nenhum livro encontrado',
            style: theme.textTheme.titleMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            'Adicione uma pasta com arquivos PDF ou EPUB para começar sua leitura.',
            style: theme.textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 18),
          FilledButton.tonalIcon(
            onPressed: onOpenFolders,
            icon: const Icon(Icons.folder_open_rounded),
            label: const Text('Gerenciar pastas'),
          ),
        ],
      ),
    );
  }
}

class _HeroBookShowcase extends StatelessWidget {
  const _HeroBookShowcase({
    required this.book,
    required this.onTap,
    required this.onMoreTap,
    required this.onCoverResolved,
  });

  final Book book;
  final VoidCallback onTap;
  final VoidCallback onMoreTap;
  final ValueChanged<String> onCoverResolved;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final hasProgress = book.hasStarted && book.pageCount > 0;
    final progressLabel =
        hasProgress ? '${book.progressPercent}% • lido' : 'Pronto para ler';

    final coverFrameColor =
        isDark ? const Color(0xFF0E1729) : const Color(0xFF152238);
    final pageColor =
        isDark ? const Color(0xFF1E2636) : const Color(0xFFFAF8F3);
    final pageEdgeColor =
        isDark ? const Color(0xFF2B3548) : const Color(0xFFE0DACB);
    final pageInk =
        isDark ? const Color(0xFFDCE4F0) : const Color(0xFF1A2233);
    final unit = book.format == BookFormat.epub ? 'Capítulo' : 'Página';
    final fallbackInfo = hasProgress
        ? '$unit ${book.currentPage} de ${book.pageCount}\n${book.folderName} • ${book.formattedSize}'
        : '${book.folderName} • ${book.formattedSize}\nToque no livro para iniciar a leitura.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          onLongPress: onMoreTap,
          child: Container(
            height: 238,
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(5, 5, 5, 6),
            decoration: BoxDecoration(
              color: coverFrameColor,
              borderRadius: BorderRadius.circular(12),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.16),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Container(width: 4, color: pageEdgeColor),
                  Expanded(
                    child: Container(
                      color: pageColor,
                      padding: const EdgeInsets.all(10),
                      child: Center(
                        child: AspectRatio(
                          aspectRatio: 0.68,
                          child: BookCover(
                            book: book,
                            borderRadius: 4,
                            cacheWidth: 600,
                            onCoverResolved: onCoverResolved,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Container(
                    width: 14,
                    decoration: BoxDecoration(
                      color: pageColor,
                      gradient: LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        colors: <Color>[
                          pageColor,
                          Colors.black.withValues(alpha: isDark ? 0.35 : 0.14),
                          Colors.black.withValues(alpha: isDark ? 0.15 : 0.04),
                          pageColor,
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: Container(
                      color: pageColor,
                      padding: const EdgeInsets.fromLTRB(8, 12, 12, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            (localizeGenresToPortuguese(book.genre) ??
                                    book.formatLabel)
                                .toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 9,
                              letterSpacing: 0.8,
                              fontWeight: FontWeight.w700,
                              color: colorScheme.primary,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            book.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'serif',
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              height: 1.2,
                              color: pageInk,
                            ),
                          ),
                          if (book.author != null &&
                              book.author!.isNotEmpty) ...<Widget>[
                            const SizedBox(height: 2),
                            Text(
                              book.author!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontStyle: FontStyle.italic,
                                color: pageInk.withValues(alpha: 0.72),
                              ),
                            ),
                          ],
                          const SizedBox(height: 7),
                          Container(
                            height: 1,
                            width: 28,
                            color: colorScheme.primary.withValues(alpha: 0.45),
                          ),
                          const SizedBox(height: 7),
                          Expanded(
                            child: Text(
                              (book.synopsis != null &&
                                      book.synopsis!.trim().isNotEmpty)
                                  ? book.synopsis!.trim()
                                  : fallbackInfo,
                              maxLines: 5,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'serif',
                                fontSize: 10.5,
                                height: 1.35,
                                color: pageInk.withValues(alpha: 0.78),
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            hasProgress
                                ? '${book.progressPercent}% lido'
                                : 'Toque para ler',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w600,
                              color: pageInk.withValues(alpha: 0.56),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Container(width: 4, color: pageEdgeColor),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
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
                  Text(
                    progressLabel,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Mais opções',
              onPressed: onMoreTap,
              icon: const Icon(Icons.more_horiz_rounded),
            ),
          ],
        ),
        if (hasProgress) ...<Widget>[
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: book.progress,
              minHeight: 4,
            ),
          ),
        ],
      ],
    );
  }
}

class _RecentCarouselCard extends StatelessWidget {
  const _RecentCarouselCard({
    required this.book,
    required this.onTap,
    required this.onLongPress,
    required this.onMoreTap,
    required this.onCoverResolved,
  });

  final Book book;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onMoreTap;
  final ValueChanged<String> onCoverResolved;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = book.hasStarted && book.pageCount > 0
        ? '${book.progressPercent}%'
        : 'Novo';

    return SizedBox(
      width: 112,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onTap,
            onLongPress: onLongPress,
            child: SizedBox(
              width: 112,
              height: 162,
              child: BookCover(
                book: book,
                borderRadius: 8,
                onCoverResolved: onCoverResolved,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: onMoreTap,
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(
                    Icons.more_horiz_rounded,
                    size: 18,
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
