import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../controllers/library_controller.dart';
import '../../controllers/settings_controller.dart';
import '../../core/services/collection_cover_service.dart';
import '../../models/book.dart';
import '../../models/shelf.dart';
import '../library/book_details_screen.dart';
import '../library/widgets/book_cover.dart';
import '../reader/epub_reader_screen.dart';
import '../reader/reader_screen.dart';

/// Abre um painel para marcar em quais prateleiras o livro participa (ou criar uma nova).
Future<void> showBookShelvesSheet({
  required BuildContext context,
  required Book book,
  required LibraryController libraryController,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (sheetContext) {
      return _BookShelvesPickerSheet(
        book: book,
        libraryController: libraryController,
      );
    },
  );
}

Future<String?> _promptShelfNameDialog({
  required BuildContext context,
  required String title,
  String initialName = '',
  String confirmLabel = 'Salvar',
}) {
  return showDialog<String>(
    context: context,
    builder: (dialogContext) => _ShelfNameDialog(
      title: title,
      initialName: initialName,
      confirmLabel: confirmLabel,
    ),
  );
}

class _ShelfNameDialog extends StatefulWidget {
  const _ShelfNameDialog({
    required this.title,
    required this.initialName,
    required this.confirmLabel,
  });

  final String title;
  final String initialName;
  final String confirmLabel;

  @override
  State<_ShelfNameDialog> createState() => _ShelfNameDialogState();
}

class _ShelfNameDialogState extends State<_ShelfNameDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final trimmed = _controller.text.trim();
    if (trimmed.isNotEmpty) {
      Navigator.of(context).pop(trimmed);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(
          hintText: 'Ex.: Fantasia, Faculdade, Mangás...',
          border: OutlineInputBorder(),
          isDense: true,
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

class _BookShelvesPickerSheet extends StatelessWidget {
  const _BookShelvesPickerSheet({
    required this.book,
    required this.libraryController,
  });

  final Book book;
  final LibraryController libraryController;

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return AnimatedBuilder(
      animation: libraryController,
      builder: (context, _) {
        final shelves = libraryController.shelves;
        final memberIds = libraryController.shelfIdsForBook(book.path);

        return Padding(
          padding: EdgeInsets.only(bottom: bottomInset),
          child: SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                ListTile(
                  title: const Text(
                    'Organizar em prateleiras',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    book.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: TextButton.icon(
                    onPressed: () async {
                      final name = await _promptShelfNameDialog(
                        context: context,
                        title: 'Nova prateleira',
                        confirmLabel: 'Criar',
                      );
                      if (name == null) return;
                      final shelf = await libraryController.createShelf(name);
                      if (shelf != null) {
                        await libraryController.toggleBookInShelf(
                          shelfId: shelf.id,
                          bookPath: book.path,
                        );
                      }
                    },
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Nova'),
                  ),
                ),
                const Divider(height: 1),
                if (shelves.isEmpty)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(24, 24, 24, 32),
                    child: Text(
                      'Nenhuma prateleira criada ainda. Toque em "+ Nova" para criar a primeira.',
                      textAlign: TextAlign.center,
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 340),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: shelves.length,
                      itemBuilder: (context, index) {
                        final shelf = shelves[index];
                        final checked = memberIds.contains(shelf.id);
                        return CheckboxListTile(
                          value: checked,
                          title: Text(shelf.name),
                          subtitle: Text(
                            '${libraryController.bookCountInShelf(shelf.id)} item(ns)',
                          ),
                          onChanged: (_) => libraryController.toggleBookInShelf(
                            shelfId: shelf.id,
                            bookPath: book.path,
                          ),
                        );
                      },
                    ),
                  ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Aba de Prateleiras com AppBar própria.
class ShelvesScreen extends StatelessWidget {
  const ShelvesScreen({
    super.key,
    required this.settingsController,
    required this.libraryController,
  });

  final SettingsController settingsController;
  final LibraryController libraryController;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Prateleiras')),
      body: ShelvesTabContent(
        settingsController: settingsController,
        libraryController: libraryController,
      ),
    );
  }
}

/// Conteúdo incorporável da aba Prateleiras (sem AppBar própria) para usar em abas.
class ShelvesTabContent extends StatelessWidget {
  const ShelvesTabContent({
    super.key,
    required this.settingsController,
    required this.libraryController,
  });

  final SettingsController settingsController;
  final LibraryController libraryController;

  Future<void> _createShelf(BuildContext context) async {
    final name = await _promptShelfNameDialog(
      context: context,
      title: 'Nova prateleira',
      confirmLabel: 'Criar',
    );
    if (name == null) return;
    await libraryController.createShelf(name);
  }

  Future<void> _renameShelf(BuildContext context, Shelf shelf) async {
    final name = await _promptShelfNameDialog(
      context: context,
      title: 'Renomear prateleira',
      initialName: shelf.name,
    );
    if (name == null) return;
    await libraryController.renameShelf(shelfId: shelf.id, name: name);
  }

  Future<void> _deleteShelf(BuildContext context, Shelf shelf) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Excluir prateleira'),
        content: Text(
          'Excluir a prateleira "${shelf.name}"? Os arquivos no aparelho não serão apagados.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Excluir'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await CollectionCoverService.deleteCollectionCover(shelf.coverPath);
      await libraryController.deleteShelf(shelf.id);
    }
  }

  Future<void> _pickShelfCover(Shelf shelf) async {
    final path = await CollectionCoverService.pickAndSaveCollectionCover(
      prefix: 'shelf',
      id: shelf.id,
      previousPath: shelf.coverPath,
    );
    if (path != null) {
      await libraryController.updateShelfCoverPath(
        shelfId: shelf.id,
        coverPath: path,
      );
    }
  }

  Future<void> _removeShelfCover(Shelf shelf) async {
    await CollectionCoverService.deleteCollectionCover(shelf.coverPath);
    await libraryController.updateShelfCoverPath(
      shelfId: shelf.id,
      coverPath: null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[
        libraryController,
        settingsController,
      ]),
      builder: (context, _) {
        final shelves = libraryController.shelves;
        final isGrid = settingsController.shelvesGridView;

        return Scaffold(
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => _createShelf(context),
            icon: const Icon(Icons.create_new_folder_outlined),
            label: const Text('Nova prateleira'),
          ),
          body: shelves.isEmpty
              ? Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(28),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 380),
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
                              Icons.collections_bookmark_outlined,
                              size: 36,
                              color: colorScheme.primary,
                            ),
                          ),
                          const SizedBox(height: 18),
                          Text(
                            'Organize seus livros por prateleiras',
                            style: theme.textTheme.headlineSmall,
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Crie listas ou pastas virtuais para separar gêneros, séries, artigos ou documentos de trabalho sem mover arquivos.',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colorScheme.onSurface.withValues(alpha: 0.78),
                              height: 1.45,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              : isGrid
                  ? GridView.builder(
                      padding: EdgeInsets.fromLTRB(
                        16,
                        12,
                        16,
                        96 + bottomInset,
                      ),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        mainAxisSpacing: 14,
                        crossAxisSpacing: 14,
                        childAspectRatio: 0.78,
                      ),
                      itemCount: shelves.length,
                      itemBuilder: (context, index) {
                        final shelf = shelves[index];
                        final books = libraryController.booksInShelf(shelf.id);
                        return _ShelfGridCard(
                          shelf: shelf,
                          books: books,
                          onTap: () => Navigator.of(context).push<void>(
                            MaterialPageRoute<void>(
                              builder: (context) => _ShelfDetailScreen(
                                shelfId: shelf.id,
                                settingsController: settingsController,
                                libraryController: libraryController,
                              ),
                            ),
                          ),
                          onPickCover: () => _pickShelfCover(shelf),
                          onRemoveCover: () => _removeShelfCover(shelf),
                          onRename: () => _renameShelf(context, shelf),
                          onDelete: () => _deleteShelf(context, shelf),
                        );
                      },
                    )
                  : ListView.separated(
                      padding: EdgeInsets.fromLTRB(
                        16,
                        12,
                        16,
                        96 + bottomInset,
                      ),
                      itemCount: shelves.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final shelf = shelves[index];
                        final books = libraryController.booksInShelf(shelf.id);
                        return _ShelfCard(
                          shelf: shelf,
                          books: books,
                          onTap: () => Navigator.of(context).push<void>(
                            MaterialPageRoute<void>(
                              builder: (context) => _ShelfDetailScreen(
                                shelfId: shelf.id,
                                settingsController: settingsController,
                                libraryController: libraryController,
                              ),
                            ),
                          ),
                          onPickCover: () => _pickShelfCover(shelf),
                          onRemoveCover: () => _removeShelfCover(shelf),
                          onRename: () => _renameShelf(context, shelf),
                          onDelete: () => _deleteShelf(context, shelf),
                        );
                      },
                    ),
        );
      },
    );
  }
}

bool _hasValidCoverFile(String? path) =>
    path != null && path.isNotEmpty && File(path).existsSync();

class _ShelfCard extends StatelessWidget {
  const _ShelfCard({
    required this.shelf,
    required this.books,
    required this.onTap,
    required this.onPickCover,
    required this.onRemoveCover,
    required this.onRename,
    required this.onDelete,
  });

  final Shelf shelf;
  final List<Book> books;
  final VoidCallback onTap;
  final VoidCallback onPickCover;
  final VoidCallback onRemoveCover;
  final VoidCallback onRename;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final previewBooks = books.take(3).toList(growable: false);
    final countLabel = books.length == 1 ? '1 livro' : '${books.length} livros';
    final hasCustomCover = _hasValidCoverFile(shelf.coverPath);

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: <Widget>[
              if (hasCustomCover)
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(
                    width: 60,
                    height: 76,
                    child: Image.file(
                      File(shelf.coverPath!),
                      fit: BoxFit.cover,
                      cacheWidth: 320,
                    ),
                  ),
                )
              else if (previewBooks.isEmpty)
                Container(
                  width: 56,
                  height: 76,
                  decoration: BoxDecoration(
                    color: colorScheme.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    Icons.collections_bookmark_outlined,
                    color: colorScheme.primary,
                  ),
                )
              else
                SizedBox(
                  width: 56 + (previewBooks.length - 1) * 10,
                  height: 76,
                  child: Stack(
                    children: <Widget>[
                      for (int i = previewBooks.length - 1; i >= 0; i--)
                        Positioned(
                          left: i * 10.0,
                          top: 0,
                          bottom: 0,
                          width: 52,
                          child: BookCover(
                            book: previewBooks[i],
                            borderRadius: 6,
                          ),
                        ),
                    ],
                  ),
                ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      shelf.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontFamily: 'serif',
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(countLabel, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                onSelected: (value) {
                  if (value == 'cover') onPickCover();
                  if (value == 'remove_cover') onRemoveCover();
                  if (value == 'rename') onRename();
                  if (value == 'delete') onDelete();
                },
                itemBuilder: (context) => <PopupMenuEntry<String>>[
                  const PopupMenuItem<String>(
                    value: 'cover',
                    child: Text('Escolher imagem'),
                  ),
                  if (hasCustomCover)
                    const PopupMenuItem<String>(
                      value: 'remove_cover',
                      child: Text('Remover imagem'),
                    ),
                  const PopupMenuItem<String>(
                    value: 'rename',
                    child: Text('Renomear'),
                  ),
                  const PopupMenuItem<String>(
                    value: 'delete',
                    child: Text('Excluir'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ShelfGridCard extends StatelessWidget {
  const _ShelfGridCard({
    required this.shelf,
    required this.books,
    required this.onTap,
    required this.onPickCover,
    required this.onRemoveCover,
    required this.onRename,
    required this.onDelete,
  });

  final Shelf shelf;
  final List<Book> books;
  final VoidCallback onTap;
  final VoidCallback onPickCover;
  final VoidCallback onRemoveCover;
  final VoidCallback onRename;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final hasCustomCover = _hasValidCoverFile(shelf.coverPath);
    final countLabel = books.length == 1 ? '1 livro' : '${books.length} livros';

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  if (hasCustomCover)
                    Image.file(
                      File(shelf.coverPath!),
                      fit: BoxFit.cover,
                      cacheWidth: 480,
                    )
                  else if (books.isNotEmpty)
                    Container(
                      color: colorScheme.surfaceContainerLow,
                      padding: const EdgeInsets.all(10),
                      child: BookCover(book: books.first, borderRadius: 6),
                    )
                  else
                    Container(
                      color: colorScheme.primary.withValues(alpha: 0.10),
                      alignment: Alignment.center,
                      child: Icon(
                        Icons.collections_bookmark_outlined,
                        size: 38,
                        color: colorScheme.primary,
                      ),
                    ),
                  Positioned(
                    top: 4,
                    right: 4,
                    child: Material(
                      color: colorScheme.surface.withValues(alpha: 0.85),
                      shape: const CircleBorder(),
                      child: PopupMenuButton<String>(
                        iconSize: 18,
                        padding: EdgeInsets.zero,
                        onSelected: (value) {
                          if (value == 'cover') onPickCover();
                          if (value == 'remove_cover') onRemoveCover();
                          if (value == 'rename') onRename();
                          if (value == 'delete') onDelete();
                        },
                        itemBuilder: (context) => <PopupMenuEntry<String>>[
                          const PopupMenuItem<String>(
                            value: 'cover',
                            child: Text('Escolher imagem'),
                          ),
                          if (hasCustomCover)
                            const PopupMenuItem<String>(
                              value: 'remove_cover',
                              child: Text('Remover imagem'),
                            ),
                          const PopupMenuItem<String>(
                            value: 'rename',
                            child: Text('Renomear'),
                          ),
                          const PopupMenuItem<String>(
                            value: 'delete',
                            child: Text('Excluir'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    shelf.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontFamily: 'serif',
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(countLabel, style: theme.textTheme.bodySmall),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ShelfDetailScreen extends StatefulWidget {
  const _ShelfDetailScreen({
    required this.shelfId,
    required this.settingsController,
    required this.libraryController,
  });

  final int shelfId;
  final SettingsController settingsController;
  final LibraryController libraryController;

  @override
  State<_ShelfDetailScreen> createState() => _ShelfDetailScreenState();
}

class _ShelfDetailScreenState extends State<_ShelfDetailScreen>
    with SingleTickerProviderStateMixin {
  bool _isEditing = false;
  late final AnimationController _wiggleController;

  @override
  void initState() {
    super.initState();
    _wiggleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    );
  }

  @override
  void dispose() {
    _wiggleController.dispose();
    super.dispose();
  }

  void _setEditing(bool editing) {
    if (_isEditing == editing) return;
    setState(() {
      _isEditing = editing;
    });
    if (editing) {
      _wiggleController.repeat();
    } else {
      _wiggleController.stop();
      _wiggleController.reset();
    }
  }

  Future<void> _openBook(BuildContext context, Book book) async {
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

  Future<void> _confirmAndRemoveBook(Book book) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remover da prateleira'),
        content: Text(
          'Deseja remover "${book.title}" desta prateleira?',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Remover'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await widget.libraryController.toggleBookInShelf(
      shelfId: widget.shelfId,
      bookPath: book.path,
    );
    if (mounted &&
        widget.libraryController.booksInShelf(widget.shelfId).isEmpty &&
        _isEditing) {
      _setEditing(false);
    }
  }

  Future<void> _openAddBooksSheet(BuildContext context, Shelf shelf) async {
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetContext) {
        final bottomInset = MediaQuery.paddingOf(sheetContext).bottom;
        return AnimatedBuilder(
          animation: widget.libraryController,
          builder: (context, _) {
            final allBooks = widget.libraryController.allBooks;
            final currentMembers = widget.libraryController
                .booksInShelf(widget.shelfId)
                .map((b) => b.path)
                .toSet();

            return DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.72,
              minChildSize: 0.45,
              maxChildSize: 0.92,
              builder: (context, scrollController) {
                return Column(
                  children: <Widget>[
                    ListTile(
                      title: Text(
                        'Adicionar livros em "${shelf.name}"',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    const Divider(height: 1),
                    Expanded(
                      child: allBooks.isEmpty
                          ? const Center(
                              child: Padding(
                                padding: EdgeInsets.all(24),
                                child: Text(
                                  'Nenhum livro na biblioteca ainda.',
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            )
                          : ListView.builder(
                              controller: scrollController,
                              padding: EdgeInsets.only(bottom: 16 + bottomInset),
                              itemCount: allBooks.length,
                              itemBuilder: (context, index) {
                                final book = allBooks[index];
                                final checked =
                                    currentMembers.contains(book.path);
                                return CheckboxListTile(
                                  value: checked,
                                  title: Text(
                                    book.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Text(
                                    book.author != null &&
                                            book.author!.isNotEmpty
                                        ? '${book.author!} • ${book.formatLabel}'
                                        : '${book.folderName} • ${book.formatLabel}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  onChanged: (_) => widget.libraryController
                                      .toggleBookInShelf(
                                    shelfId: widget.shelfId,
                                    bookPath: book.path,
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }

  Future<void> _showItemActions(
    BuildContext context,
    Book book,
  ) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              leading: const Icon(Icons.menu_book_rounded),
              title: Text(book.hasStarted ? 'Continuar lendo' : 'Abrir livro'),
              onTap: () => Navigator.of(sheetContext).pop('open'),
            ),
            ListTile(
              leading: const Icon(Icons.info_outline_rounded),
              title: const Text('Ver detalhes'),
              onTap: () => Navigator.of(sheetContext).pop('details'),
            ),
            ListTile(
              leading: const Icon(Icons.playlist_remove_rounded),
              title: const Text('Remover desta prateleira'),
              onTap: () => Navigator.of(sheetContext).pop('remove'),
            ),
          ],
        ),
      ),
    );
    if (!context.mounted || action == null) return;
    switch (action) {
      case 'open':
        await _openBook(context, book);
      case 'details':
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
      case 'remove':
        await _confirmAndRemoveBook(book);
    }
  }

  double _wiggleAngle(int index) {
    if (!_isEditing) return 0.0;
    final t = _wiggleController.value;
    const activePortion = 0.28;
    if (t > activePortion) return 0.0;
    final localT = t / activePortion;
    final envelope = 1.0 - localT;
    final direction = index.isEven ? 1.0 : -1.0;
    return direction * math.sin(localT * math.pi * 4) * 0.032 * envelope;
  }

  Widget _buildGridTileContent(
    BuildContext context,
    Book book,
    int index, {
    bool isDragFeedback = false,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              BookCover(
                book: book,
                onCoverResolved: (coverPath) {
                  widget.libraryController.updateCoverPath(
                    path: book.path,
                    coverPath: coverPath,
                  );
                },
              ),
              if (!_isEditing && book.isFavorite)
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
              if (_isEditing && !isDragFeedback)
                Positioned(
                  top: 5,
                  right: 5,
                  child: Material(
                    color: colorScheme.errorContainer,
                    shape: const CircleBorder(),
                    elevation: 2,
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => _confirmAndRemoveBook(book),
                      child: Padding(
                        padding: const EdgeInsets.all(5),
                        child: Icon(
                          Icons.close_rounded,
                          size: 15,
                          color: colorScheme.onErrorContainer,
                        ),
                      ),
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
    );
  }

  Widget _buildGridTile(BuildContext context, Book book, int index) {
    final colorScheme = Theme.of(context).colorScheme;
    final normalTile = InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: _isEditing ? null : () => _openBook(context, book),
      onLongPress: _isEditing ? null : () => _showItemActions(context, book),
      child: _buildGridTileContent(context, book, index),
    );

    if (!_isEditing) {
      return normalTile;
    }

    return DragTarget<int>(
      onWillAcceptWithDetails: (details) => details.data != index,
      onAcceptWithDetails: (details) {
        widget.libraryController.reorderBooksInShelf(
          shelfId: widget.shelfId,
          oldIndex: details.data,
          newIndex: index,
        );
      },
      builder: (context, candidateData, _) {
        final isHovered = candidateData.isNotEmpty;
        final wigglingTile = AnimatedBuilder(
          animation: _wiggleController,
          builder: (context, child) {
            return Transform.rotate(
              angle: _wiggleAngle(index),
              child: child,
            );
          },
          child: Container(
            decoration: isHovered
                ? BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: colorScheme.primary,
                      width: 2,
                    ),
                    color: colorScheme.primary.withValues(alpha: 0.08),
                  )
                : null,
            child: normalTile,
          ),
        );

        return LongPressDraggable<int>(
          data: index,
          delay: const Duration(milliseconds: 140),
          feedback: Material(
            color: Colors.transparent,
            child: SizedBox(
              width: 120,
              height: 245,
              child: Opacity(
                opacity: 0.9,
                child: _buildGridTileContent(
                  context,
                  book,
                  index,
                  isDragFeedback: true,
                ),
              ),
            ),
          ),
          childWhenDragging: Opacity(
            opacity: 0.3,
            child: normalTile,
          ),
          child: wigglingTile,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return AnimatedBuilder(
      animation: widget.libraryController,
      builder: (context, _) {
        Shelf? shelf;
        for (final item in widget.libraryController.shelves) {
          if (item.id == widget.shelfId) {
            shelf = item;
            break;
          }
        }
        if (shelf == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Prateleira')),
            body: const Center(child: Text('Prateleira removida.')),
          );
        }

        final activeShelf = shelf;
        final books = widget.libraryController.booksInShelf(widget.shelfId);
        final hasCover = _hasValidCoverFile(activeShelf.coverPath);

        return Scaffold(
          appBar: AppBar(
            title: Text(activeShelf.name),
            actions: <Widget>[
              if (books.isNotEmpty || _isEditing)
                IconButton(
                  tooltip: _isEditing
                      ? 'Concluir organização'
                      : 'Organizar ou remover livros',
                  icon: Icon(
                    _isEditing ? Icons.check_rounded : Icons.edit_outlined,
                  ),
                  onPressed: () => _setEditing(!_isEditing),
                ),
              if (!_isEditing) ...<Widget>[
                IconButton(
                  tooltip: 'Escolher imagem da prateleira',
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                  onPressed: () async {
                    final path =
                        await CollectionCoverService.pickAndSaveCollectionCover(
                      prefix: 'shelf',
                      id: activeShelf.id,
                      previousPath: activeShelf.coverPath,
                    );
                    if (path != null) {
                      await widget.libraryController.updateShelfCoverPath(
                        shelfId: activeShelf.id,
                        coverPath: path,
                      );
                    }
                  },
                ),
                if (hasCover)
                  IconButton(
                    tooltip: 'Remover imagem da prateleira',
                    icon: const Icon(Icons.hide_image_outlined),
                    onPressed: () async {
                      await CollectionCoverService.deleteCollectionCover(
                        activeShelf.coverPath,
                      );
                      await widget.libraryController.updateShelfCoverPath(
                        shelfId: activeShelf.id,
                        coverPath: null,
                      );
                    },
                  ),
              ],
            ],
          ),
          floatingActionButton: _isEditing
              ? null
              : FloatingActionButton.extended(
                  onPressed: () => _openAddBooksSheet(context, activeShelf),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Adicionar livros'),
                ),
          body: books.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'Esta prateleira está vazia.\nToque em "Adicionar livros" para incluir títulos aqui.',
                      style: theme.textTheme.bodyMedium,
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : Column(
                  children: <Widget>[
                    if (_isEditing)
                      Container(
                        width: double.infinity,
                        color: colorScheme.surfaceContainerLow,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        child: Text(
                          'Segure e arraste para reordenar os livros ou toque no X para remover.',
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                    Expanded(
                      child: GridView.builder(
                        padding: EdgeInsets.fromLTRB(
                          16,
                          12,
                          16,
                          96 + MediaQuery.paddingOf(context).bottom,
                        ),
                        gridDelegate:
                            const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 155,
                          mainAxisSpacing: 16,
                          crossAxisSpacing: 14,
                          childAspectRatio: 0.48,
                        ),
                        itemCount: books.length,
                        itemBuilder: (context, index) {
                          return _buildGridTile(context, books[index], index);
                        },
                      ),
                    ),
                  ],
                ),
        );
      },
    );
  }
}
