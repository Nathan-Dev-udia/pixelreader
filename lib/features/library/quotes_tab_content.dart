import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../controllers/library_controller.dart';
import '../../controllers/settings_controller.dart';
import '../../core/database/app_database.dart';
import '../../core/services/quotes_export_service.dart';
import '../../models/book.dart';
import '../../models/reading_annotation.dart';
import '../reader/epub_reader_screen.dart';
import '../reader/reader_screen.dart';
import '../reader/widgets/quote_editor_sheet.dart';

enum _QuoteCardAction { copy, edit, delete }

/// Aba global de citações e destaques reunidos de todos os livros na biblioteca.
class QuotesTabContent extends StatefulWidget {
  const QuotesTabContent({
    super.key,
    required this.settingsController,
    required this.libraryController,
    this.database,
  });

  final SettingsController settingsController;
  final LibraryController libraryController;
  final AppDatabase? database;

  @override
  State<QuotesTabContent> createState() => QuotesTabContentState();
}

class QuotesTabContentState extends State<QuotesTabContent> {
  final TextEditingController _searchController = TextEditingController();

  List<BookQuote> _quotes = const <BookQuote>[];
  bool _isLoading = true;
  bool _hasLoadedOnce = false;
  String? _loadError;
  HighlightColor? _selectedColor;
  String? _selectedBookKey;

  AppDatabase get _db => widget.database ?? AppDatabase.instance;

  @override
  void initState() {
    super.initState();
    reload();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// Recarrega todas as citações salvas no banco local.
  Future<void> reload() async {
    if (mounted && !_hasLoadedOnce) {
      setState(() {
        _isLoading = true;
        _loadError = null;
      });
    }
    try {
      final quotes = await _db.getAllQuotes();
      if (!mounted) return;
      setState(() {
        _quotes = quotes;
        _isLoading = false;
        _hasLoadedOnce = true;
        _loadError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _hasLoadedOnce = true;
        _loadError = 'Não foi possível carregar as citações: $error';
      });
    }
  }

  List<QuoteWithBook> _resolveItems() {
    final allBooks = widget.libraryController.allBooks;
    final byFingerprint = <String, Book>{};
    for (final book in allBooks) {
      final fp = book.fingerprint;
      if (fp != null && fp.isNotEmpty) {
        byFingerprint.putIfAbsent(fp, () => book);
      }
    }

    return _quotes.map((quote) {
      var book = widget.libraryController.findBookByPath(quote.bookPath);
      if (book == null &&
          quote.bookFingerprint != null &&
          quote.bookFingerprint!.isNotEmpty) {
        book = byFingerprint[quote.bookFingerprint!];
      }
      if (book != null && book.isHidden) {
        book = null;
      }
      return QuoteWithBook(quote: quote, book: book);
    }).toList(growable: false);
  }

  List<QuoteWithBook> _filterItems(List<QuoteWithBook> allItems) {
    final query = _searchController.text.trim().toLowerCase();
    return allItems.where((item) {
      if (_selectedColor != null && item.quote.color != _selectedColor) {
        return false;
      }
      if (_selectedBookKey != null && item.bookKey != _selectedBookKey) {
        return false;
      }
      if (query.isEmpty) return true;
      return item.quote.quoteText.toLowerCase().contains(query) ||
          (item.quote.note?.toLowerCase().contains(query) ?? false) ||
          item.bookTitle.toLowerCase().contains(query) ||
          (item.bookAuthor?.toLowerCase().contains(query) ?? false);
    }).toList(growable: false);
  }

  List<({String key, String title, int count})> _collectBooks(
    List<QuoteWithBook> items,
  ) {
    final counts = <String, int>{};
    final titles = <String, String>{};
    for (final item in items) {
      titles.putIfAbsent(item.bookKey, () => item.bookTitle);
      counts[item.bookKey] = (counts[item.bookKey] ?? 0) + 1;
    }
    final list = counts.entries
        .map((e) => (key: e.key, title: titles[e.key]!, count: e.value))
        .toList(growable: false);
    list.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    return list;
  }

  void _clearFilters() {
    setState(() {
      _searchController.clear();
      _selectedColor = null;
      _selectedBookKey = null;
    });
  }

  Future<void> _pickBookFilter(
    List<({String key, String title, int count})> books,
  ) async {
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
                leading: const Icon(Icons.library_books_outlined),
                title: const Text('Todos os livros'),
                selected: _selectedBookKey == null,
                onTap: () => Navigator.of(sheetContext).pop(''),
              ),
              const Divider(height: 1),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: books.length,
                  itemBuilder: (context, index) {
                    final entry = books[index];
                    return ListTile(
                      leading: const Icon(Icons.menu_book_outlined),
                      title: Text(
                        entry.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: Text('${entry.count}'),
                      selected: _selectedBookKey == entry.key,
                      onTap: () => Navigator.of(sheetContext).pop(entry.key),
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
    setState(() {
      _selectedBookKey = chosen.isEmpty ? null : chosen;
    });
  }

  Future<void> _openQuoteInBook(QuoteWithBook item) async {
    final book = item.book;
    if (book == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Este livro não está disponível na biblioteca atual.'),
        ),
      );
      return;
    }

    final targetBook = book.copyWith(
      currentPage: item.quote.pageNumber,
      chapterProgress: item.quote.chapterProgress,
    );

    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => book.format == BookFormat.epub
            ? EpubReaderScreen(
                book: targetBook,
                settingsController: widget.settingsController,
                libraryController: widget.libraryController,
              )
            : ReaderScreen(
                book: targetBook,
                settingsController: widget.settingsController,
                libraryController: widget.libraryController,
              ),
      ),
    );
    if (mounted) {
      await reload();
    }
  }

  Future<void> _copySingleQuote(QuoteWithBook item) async {
    final text = formatQuotesAsPlainText(<QuoteWithBook>[item]);
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Citação copiada para a área de transferência.')),
    );
  }

  Future<void> _editQuote(BookQuote quote) async {
    final id = quote.id;
    if (id == null) return;
    final result = await QuoteEditorSheet.show(
      context,
      quoteText: quote.quoteText,
      initialColor: quote.color,
      initialNote: quote.note,
    );
    if (result == null) return;
    await _db.updateQuote(
      id: id,
      note: result.note,
      color: result.color,
    );
    await reload();
  }

  Future<void> _deleteQuote(BookQuote quote) async {
    final id = quote.id;
    if (id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Excluir citação'),
        content: const Text(
          'Deseja remover esta citação permanentemente?',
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
    if (confirmed != true) return;
    await _db.deleteQuote(id);
    await reload();
  }

  /// Abre o painel de exportação para as citações visíveis pelos filtros atuais.
  Future<void> showExportSheet() async {
    final items = _filterItems(_resolveItems());
    if (items.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nenhuma citação para exportar.')),
      );
      return;
    }

    final countLabel = items.length == 1
        ? 'Exportar 1 citação'
        : 'Exportar ${items.length} citações';

    final action = await showModalBottomSheet<String>(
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
                title: Text(
                  countLabel,
                  style: Theme.of(sheetContext).textTheme.titleMedium?.copyWith(
                        fontFamily: 'serif',
                        fontWeight: FontWeight.w600,
                      ),
                ),
                subtitle: const Text(
                  'Usa os filtros selecionados na aba Citações',
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.copy_all_rounded),
                title: const Text('Copiar como texto'),
                onTap: () => Navigator.of(sheetContext).pop('copy_txt'),
              ),
              ListTile(
                leading: const Icon(Icons.code_rounded),
                title: const Text('Copiar como Markdown'),
                onTap: () => Navigator.of(sheetContext).pop('copy_md'),
              ),
              ListTile(
                leading: const Icon(Icons.description_outlined),
                title: const Text('Salvar arquivo (.md)'),
                onTap: () => Navigator.of(sheetContext).pop('save_md'),
              ),
              ListTile(
                leading: const Icon(Icons.text_snippet_outlined),
                title: const Text('Salvar arquivo (.txt)'),
                onTap: () => Navigator.of(sheetContext).pop('save_txt'),
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );

    if (!mounted || action == null) return;
    switch (action) {
      case 'copy_txt':
        await Clipboard.setData(
          ClipboardData(text: formatQuotesAsPlainText(items)),
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Citações copiadas em texto simples.')),
          );
        }
      case 'copy_md':
        await Clipboard.setData(
          ClipboardData(text: formatQuotesAsMarkdown(items)),
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Citações copiadas em Markdown.')),
          );
        }
      case 'save_md':
        await _saveExportFile(
          fileName: 'citacoes_pixelreader.md',
          mimeType: 'text/markdown',
          content: formatQuotesAsMarkdown(items),
        );
      case 'save_txt':
        await _saveExportFile(
          fileName: 'citacoes_pixelreader.txt',
          mimeType: 'text/plain',
          content: formatQuotesAsPlainText(items),
        );
    }
  }

  Future<void> _saveExportFile({
    required String fileName,
    required String mimeType,
    required String content,
  }) async {
    try {
      final savedUri = await FilePicker.saveFile(
        dialogTitle: 'Salvar citações',
        fileName: fileName,
        bytes: Uint8List.fromList(utf8.encode(content)),
        mimeType: mimeType,
      );
      if (!mounted) return;
      if (savedUri == null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Arquivo "$fileName" salvo com sucesso.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não foi possível salvar o arquivo: $error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    final allItems = _resolveItems();
    final filteredItems = _filterItems(allItems);
    final bookEntries = _collectBooks(allItems);
    String? selectedBookLabel;
    if (_selectedBookKey != null) {
      for (final entry in bookEntries) {
        if (entry.key == _selectedBookKey) {
          selectedBookLabel = entry.title;
          break;
        }
      }
    }

    return RefreshIndicator(
      onRefresh: reload,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: <Widget>[
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                  child: TextField(
                    controller: _searchController,
                    onChanged: (_) => setState(() {}),
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: 'Buscar citações, notas ou livros...',
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      suffixIcon: _searchController.text.isEmpty
                          ? null
                          : IconButton(
                              onPressed: () {
                                _searchController.clear();
                                setState(() {});
                              },
                              icon: const Icon(Icons.close_rounded, size: 18),
                            ),
                      filled: true,
                      fillColor: colorScheme.surfaceContainerLow,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        vertical: 10,
                        horizontal: 14,
                      ),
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
                  ),
                ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: <Widget>[
                      FilterChip(
                        selected:
                            _selectedColor == null && _selectedBookKey == null,
                        label: Text('Todas (${allItems.length})'),
                        onSelected: (_) => setState(() {
                          _selectedColor = null;
                          _selectedBookKey = null;
                        }),
                      ),
                      if (bookEntries.length > 1) ...<Widget>[
                        const SizedBox(width: 8),
                        FilterChip(
                          selected: _selectedBookKey != null,
                          avatar: const Icon(Icons.menu_book_outlined, size: 16),
                          label: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 160),
                            child: Text(
                              selectedBookLabel != null
                                  ? 'Livro: $selectedBookLabel'
                                  : 'Livro: Todos',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          onSelected: (_) => _pickBookFilter(bookEntries),
                        ),
                      ],
                      for (final color in HighlightColor.values) ...<Widget>[
                        const SizedBox(width: 8),
                        FilterChip(
                          selected: _selectedColor == color,
                          avatar: Container(
                            width: 12,
                            height: 12,
                            decoration: BoxDecoration(
                              color: Color(color.colorValue),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: colorScheme.onSurface.withValues(
                                  alpha: 0.25,
                                ),
                              ),
                            ),
                          ),
                          label: Text(color.label),
                          onSelected: (_) => setState(() {
                            _selectedColor =
                                _selectedColor == color ? null : color;
                          }),
                        ),
                      ],
                    ],
                  ),
                ),
                if (_loadError != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                    child: Text(
                      _loadError!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.error,
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
              ],
            ),
          ),
          if (filteredItems.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        Icons.format_quote_rounded,
                        size: 44,
                        color: colorScheme.primary.withValues(alpha: 0.7),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        allItems.isEmpty
                            ? 'Nenhuma citação salva ainda'
                            : 'Nenhuma citação encontrada',
                        style: theme.textTheme.titleMedium,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        allItems.isEmpty
                            ? 'Selecione trechos durante a leitura e toque em "Destacar / Citar" para reuni-los aqui.'
                            : 'Tente limpar a busca ou escolher outro filtro.',
                        style: theme.textTheme.bodySmall,
                        textAlign: TextAlign.center,
                      ),
                      if (allItems.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 14),
                        OutlinedButton.icon(
                          onPressed: _clearFilters,
                          icon: const Icon(Icons.filter_alt_off_outlined),
                          label: const Text('Limpar filtros'),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final item = filteredItems[index];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _QuoteCard(
                        item: item,
                        onTap: () => _openQuoteInBook(item),
                        onCopy: () => _copySingleQuote(item),
                        onEdit: () => _editQuote(item.quote),
                        onDelete: () => _deleteQuote(item.quote),
                      ),
                    );
                  },
                  childCount: filteredItems.length,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _QuoteCard extends StatelessWidget {
  const _QuoteCard({
    required this.item,
    required this.onTap,
    required this.onCopy,
    required this.onEdit,
    required this.onDelete,
  });

  final QuoteWithBook item;
  final VoidCallback onTap;
  final VoidCallback onCopy;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final quote = item.quote;
    final accentColor = Color(quote.color.colorValue);

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Container(width: 5, color: accentColor),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 6, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              item.bookTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontFamily: 'serif',
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: colorScheme.surfaceContainerLow,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              item.locationLabel,
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          PopupMenuButton<_QuoteCardAction>(
                            tooltip: 'Opções da citação',
                            iconSize: 18,
                            padding: EdgeInsets.zero,
                            onSelected: (action) {
                              switch (action) {
                                case _QuoteCardAction.copy:
                                  onCopy();
                                case _QuoteCardAction.edit:
                                  onEdit();
                                case _QuoteCardAction.delete:
                                  onDelete();
                              }
                            },
                            itemBuilder: (context) =>
                                const <PopupMenuEntry<_QuoteCardAction>>[
                              PopupMenuItem<_QuoteCardAction>(
                                value: _QuoteCardAction.copy,
                                child: Text('Copiar citação'),
                              ),
                              PopupMenuItem<_QuoteCardAction>(
                                value: _QuoteCardAction.edit,
                                child: Text('Editar cor ou nota'),
                              ),
                              PopupMenuItem<_QuoteCardAction>(
                                value: _QuoteCardAction.delete,
                                child: Text('Excluir'),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '“${quote.quoteText}”',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontFamily: 'serif',
                          height: 1.45,
                        ),
                      ),
                      if (quote.note != null && quote.note!.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 8),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: accentColor.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            quote.note!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurface.withValues(
                                alpha: 0.88,
                              ),
                            ),
                          ),
                        ),
                      ],
                      if (item.bookAuthor != null) ...<Widget>[
                        const SizedBox(height: 8),
                        Text(
                          item.bookAuthor!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
