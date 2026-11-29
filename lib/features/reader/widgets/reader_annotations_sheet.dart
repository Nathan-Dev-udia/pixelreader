import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/services/dictionary_service.dart';
import '../../../models/reading_annotation.dart';
import 'quote_editor_sheet.dart';

/// Região selecionável compartilhada pelos leitores EPUB e PDF Reflow,
/// adicionando "Destacar / Citar" e "Significado" ao menu de seleção nativo
/// e preservando toques curtos para controles/virada de página.
class ReaderSelectableRegion extends StatefulWidget {
  const ReaderSelectableRegion({
    super.key,
    required this.child,
    required this.onHighlightQuote,
    required this.onDefineWord,
    this.onTranslateText,
    this.onShortTapUp,
  });

  final Widget child;
  final ValueChanged<String> onHighlightQuote;
  final ValueChanged<String> onDefineWord;
  final ValueChanged<String>? onTranslateText;
  final ValueChanged<Offset>? onShortTapUp;

  @override
  State<ReaderSelectableRegion> createState() => _ReaderSelectableRegionState();
}

class _ReaderSelectableRegionState extends State<ReaderSelectableRegion> {
  String _selectedText = '';
  int? _downPointer;
  Offset? _downPosition;
  DateTime? _downTime;
  bool _hadSelectionOnDown = false;

  void _resetPointerTracking() {
    _downPointer = null;
    _downPosition = null;
    _downTime = null;
    _hadSelectionOnDown = false;
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        _downPointer = event.pointer;
        _downPosition = event.localPosition;
        _downTime = DateTime.now();
        _hadSelectionOnDown = _selectedText.isNotEmpty;
      },
      onPointerCancel: (_) => _resetPointerTracking(),
      onPointerUp: (event) {
        final onShortTapUp = widget.onShortTapUp;
        if (onShortTapUp != null &&
            _downPointer == event.pointer &&
            !_hadSelectionOnDown &&
            _downPosition != null &&
            _downTime != null) {
          final distance = (event.localPosition - _downPosition!).distance;
          final elapsed = DateTime.now().difference(_downTime!);
          if (distance < 12.0 && elapsed < const Duration(milliseconds: 400)) {
            onShortTapUp(event.localPosition);
          }
        }
        _resetPointerTracking();
      },
      child: SelectionArea(
        onSelectionChanged: (content) {
          _selectedText = content?.plainText.trim() ?? '';
        },
        contextMenuBuilder: (context, selectableRegionState) {
          final buttons = List<ContextMenuButtonItem>.from(
            selectableRegionState.contextMenuButtonItems,
          );
          final selected = _selectedText;
          if (selected.isNotEmpty) {
            if (widget.onTranslateText != null) {
              buttons.insert(
                0,
                ContextMenuButtonItem(
                  label: 'Traduzir',
                  onPressed: () {
                    ContextMenuController.removeAny();
                    selectableRegionState.hideToolbar();
                    widget.onTranslateText!(selected);
                  },
                ),
              );
            }
            if (DictionaryService.normalizeLookupWord(selected).isNotEmpty) {
              buttons.insert(
                0,
                ContextMenuButtonItem(
                  label: 'Significado',
                  onPressed: () {
                    ContextMenuController.removeAny();
                    selectableRegionState.hideToolbar();
                    widget.onDefineWord(selected);
                  },
                ),
              );
            }
            buttons.insert(
              0,
              ContextMenuButtonItem(
                label: 'Destacar / Citar',
                onPressed: () {
                  ContextMenuController.removeAny();
                  selectableRegionState.hideToolbar();
                  widget.onHighlightQuote(selected);
                },
              ),
            );
          }
          return AdaptiveTextSelectionToolbar.buttonItems(
            anchors: selectableRegionState.contextMenuAnchors,
            buttonItems: buttons,
          );
        },
        child: widget.child,
      ),
    );
  }
}

/// Constrói spans com destaque suave de marca-texto para citações salvas na página.
List<InlineSpan> buildHighlightedTextSpans({
  required String text,
  required List<BookQuote> quotes,
  TextStyle? style,
}) {
  if (text.isEmpty || quotes.isEmpty) {
    return <InlineSpan>[TextSpan(text: text, style: style)];
  }

  final spans = <({int start, int end, HighlightColor color})>[];
  for (final quote in quotes) {
    final needle = quote.quoteText.trim();
    if (needle.length < 2) continue;

    if (needle.length > text.length &&
        text.trim().length >= 8 &&
        needle.contains(text.trim())) {
      spans.add((start: 0, end: text.length, color: quote.color));
      continue;
    }

    var searchFrom = 0;
    while (searchFrom < text.length) {
      final idx = text.indexOf(needle, searchFrom);
      if (idx < 0) break;
      spans.add((start: idx, end: idx + needle.length, color: quote.color));
      searchFrom = idx + needle.length;
    }
  }

  if (spans.isEmpty) {
    return <InlineSpan>[TextSpan(text: text, style: style)];
  }

  spans.sort((a, b) => a.start.compareTo(b.start));

  final result = <InlineSpan>[];
  var cursor = 0;
  for (final range in spans) {
    if (range.end <= cursor) continue;
    final start = range.start < cursor ? cursor : range.start;
    if (start > cursor) {
      result.add(
        TextSpan(text: text.substring(cursor, start), style: style),
      );
    }
    final highlightColor = Color(range.color.colorValue).withValues(alpha: 0.34);
    result.add(
      TextSpan(
        text: text.substring(start, range.end),
        style: style != null
            ? style.copyWith(backgroundColor: highlightColor)
            : TextStyle(backgroundColor: highlightColor),
      ),
    );
    cursor = range.end;
  }

  if (cursor < text.length) {
    result.add(TextSpan(text: text.substring(cursor), style: style));
  }
  return result;
}

/// Painel com duas abas (Marcadores e Citações & Notas) para consultar,
/// editar, copiar e saltar rapidamente para anotações do livro.
class ReaderAnnotationsSheet extends StatefulWidget {
  const ReaderAnnotationsSheet({
    super.key,
    required this.bookTitle,
    required this.unitLabel,
    required this.currentPage,
    required this.isCurrentPageBookmarked,
    required this.initialBookmarks,
    required this.initialQuotes,
    required this.onToggleCurrentBookmark,
    required this.onJumpToPage,
    required this.onDeleteBookmark,
    required this.onUpdateQuote,
    required this.onDeleteQuote,
    this.onAddManualQuote,
    this.onOpenDictionary,
    this.initialTabIndex = 0,
  });

  static Future<void> show(
    BuildContext context, {
    required String bookTitle,
    required String unitLabel,
    required int currentPage,
    required bool isCurrentPageBookmarked,
    required List<BookBookmark> bookmarks,
    required List<BookQuote> quotes,
    required Future<List<BookBookmark>> Function() onToggleCurrentBookmark,
    required ValueChanged<int> onJumpToPage,
    required Future<List<BookBookmark>> Function(BookBookmark) onDeleteBookmark,
    required Future<List<BookQuote>> Function(BookQuote, QuoteEditorResult)
    onUpdateQuote,
    required Future<List<BookQuote>> Function(BookQuote) onDeleteQuote,
    Future<List<BookQuote>> Function(QuoteEditorResult)? onAddManualQuote,
    VoidCallback? onOpenDictionary,
    int initialTabIndex = 0,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => ReaderAnnotationsSheet(
        bookTitle: bookTitle,
        unitLabel: unitLabel,
        currentPage: currentPage,
        isCurrentPageBookmarked: isCurrentPageBookmarked,
        initialBookmarks: bookmarks,
        initialQuotes: quotes,
        onToggleCurrentBookmark: onToggleCurrentBookmark,
        onJumpToPage: onJumpToPage,
        onDeleteBookmark: onDeleteBookmark,
        onUpdateQuote: onUpdateQuote,
        onDeleteQuote: onDeleteQuote,
        onAddManualQuote: onAddManualQuote,
        onOpenDictionary: onOpenDictionary,
        initialTabIndex: initialTabIndex,
      ),
    );
  }

  final String bookTitle;
  final String unitLabel;
  final int currentPage;
  final bool isCurrentPageBookmarked;
  final List<BookBookmark> initialBookmarks;
  final List<BookQuote> initialQuotes;
  final Future<List<BookBookmark>> Function() onToggleCurrentBookmark;
  final ValueChanged<int> onJumpToPage;
  final Future<List<BookBookmark>> Function(BookBookmark) onDeleteBookmark;
  final Future<List<BookQuote>> Function(BookQuote, QuoteEditorResult)
  onUpdateQuote;
  final Future<List<BookQuote>> Function(BookQuote) onDeleteQuote;
  final Future<List<BookQuote>> Function(QuoteEditorResult)? onAddManualQuote;
  final VoidCallback? onOpenDictionary;
  final int initialTabIndex;

  @override
  State<ReaderAnnotationsSheet> createState() => _ReaderAnnotationsSheetState();
}

class _ReaderAnnotationsSheetState extends State<ReaderAnnotationsSheet>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  late List<BookBookmark> _bookmarks;
  late List<BookQuote> _quotes;
  late bool _currentBookmarked;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 1),
    );
    _bookmarks = List<BookBookmark>.from(widget.initialBookmarks);
    _quotes = List<BookQuote>.from(widget.initialQuotes);
    _currentBookmarked = widget.isCurrentPageBookmarked;
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _handleToggleCurrent() async {
    final updated = await widget.onToggleCurrentBookmark();
    if (!mounted) return;
    setState(() {
      _bookmarks = updated;
      _currentBookmarked = !_currentBookmarked;
    });
  }

  Future<void> _handleDeleteBookmark(BookBookmark bookmark) async {
    final updated = await widget.onDeleteBookmark(bookmark);
    if (!mounted) return;
    setState(() {
      _bookmarks = updated;
      _currentBookmarked =
          _bookmarks.any((b) => b.pageNumber == widget.currentPage);
    });
  }

  Future<void> _handleAddManualQuote() async {
    if (widget.onAddManualQuote == null) return;
    final result = await QuoteEditorSheet.show(
      context,
      quoteText: '',
      allowEditingQuote: true,
    );
    if (result == null || !mounted) return;
    final updated = await widget.onAddManualQuote!(result);
    if (!mounted) return;
    setState(() {
      _quotes = updated;
    });
  }

  Future<void> _handleEditQuote(BookQuote quote) async {
    final result = await QuoteEditorSheet.show(
      context,
      quoteText: quote.quoteText,
      initialColor: quote.color,
      initialNote: quote.note,
    );
    if (result == null || !mounted) return;
    final updated = await widget.onUpdateQuote(quote, result);
    if (!mounted) return;
    setState(() {
      _quotes = updated;
    });
  }

  Future<void> _handleDeleteQuote(BookQuote quote) async {
    final updated = await widget.onDeleteQuote(quote);
    if (!mounted) return;
    setState(() {
      _quotes = updated;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return SafeArea(
      top: false,
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.72,
        minChildSize: 0.45,
        maxChildSize: 0.92,
        builder: (context, _) {
          return Column(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 12, 4),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            'Marcadores e Citações',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontFamily: 'serif',
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            widget.bookTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (widget.onOpenDictionary != null)
                      IconButton(
                        tooltip: 'Abrir dicionário',
                        onPressed: () {
                          Navigator.of(context).pop();
                          widget.onOpenDictionary!();
                        },
                        icon: const Icon(Icons.menu_book_outlined),
                      ),
                  ],
                ),
              ),
              TabBar(
                controller: _tabController,
                tabs: <Widget>[
                  Tab(text: 'Marcadores (${_bookmarks.length})'),
                  Tab(text: 'Citações (${_quotes.length})'),
                ],
              ),
              Expanded(
                child: TabBarView(
                  controller: _tabController,
                  children: <Widget>[
                    _buildBookmarksTab(theme, colorScheme),
                    _buildQuotesTab(theme, colorScheme),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildBookmarksTab(ThemeData theme, ColorScheme colorScheme) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: <Widget>[
        if (widget.currentPage > 0)
          FilledButton.tonalIcon(
            onPressed: _handleToggleCurrent,
            icon: Icon(
              _currentBookmarked
                  ? Icons.bookmark_remove_outlined
                  : Icons.bookmark_add_outlined,
            ),
            label: Text(
              _currentBookmarked
                  ? 'Remover marcador (${widget.unitLabel} ${widget.currentPage})'
                  : 'Marcar ${widget.unitLabel} ${widget.currentPage}',
            ),
          ),
        const SizedBox(height: 12),
        if (_bookmarks.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
            child: Text(
              'Nenhum marcador salvo ainda. Toque no ícone de marcador na barra superior enquanto lê para salvar uma página.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          )
        else
          for (final bookmark in _bookmarks)
            Card(
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 6),
              color: colorScheme.surfaceContainerLow,
              child: ListTile(
                leading: Icon(
                  Icons.bookmark_rounded,
                  color: colorScheme.primary,
                ),
                title: Text(
                  bookmark.label.isNotEmpty
                      ? bookmark.label
                      : '${widget.unitLabel} ${bookmark.pageNumber}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text('${widget.unitLabel} ${bookmark.pageNumber}'),
                trailing: IconButton(
                  tooltip: 'Excluir marcador',
                  onPressed: () => _handleDeleteBookmark(bookmark),
                  icon: const Icon(Icons.delete_outline_rounded, size: 20),
                ),
                onTap: () {
                  Navigator.of(context).pop();
                  widget.onJumpToPage(bookmark.pageNumber);
                },
              ),
            ),
      ],
    );
  }

  Widget _buildQuotesTab(ThemeData theme, ColorScheme colorScheme) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: <Widget>[
        if (widget.onAddManualQuote != null) ...<Widget>[
          OutlinedButton.icon(
            onPressed: _handleAddManualQuote,
            icon: const Icon(Icons.add_comment_outlined, size: 18),
            label: const Text('Adicionar citação ou nota manual'),
          ),
          const SizedBox(height: 12),
        ],
        if (_quotes.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
            child: Text(
              'Nenhuma citação salva ainda.\n\nNo leitor EPUB ou no Modo Leitura do PDF, selecione qualquer trecho do texto e toque em "Destacar / Citar".',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          )
        else
          for (final quote in _quotes)
            Card(
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 10),
              color: colorScheme.surfaceContainerLow,
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () {
                  Navigator.of(context).pop();
                  widget.onJumpToPage(quote.pageNumber);
                },
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              color: Color(quote.color.colorValue),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '${widget.unitLabel} ${quote.pageNumber}',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: colorScheme.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const Spacer(),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: 'Copiar citação',
                            onPressed: () {
                              Clipboard.setData(
                                ClipboardData(text: quote.quoteText),
                              );
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Citação copiada.'),
                                ),
                              );
                            },
                            icon: const Icon(Icons.copy_rounded, size: 18),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: 'Editar nota e cor',
                            onPressed: () => _handleEditQuote(quote),
                            icon: const Icon(Icons.edit_outlined, size: 18),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: 'Excluir citação',
                            onPressed: () => _handleDeleteQuote(quote),
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              size: 18,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.only(left: 10),
                        decoration: BoxDecoration(
                          border: Border(
                            left: BorderSide(
                              color: Color(quote.color.colorValue),
                              width: 3,
                            ),
                          ),
                        ),
                        child: Text(
                          '"${quote.quoteText}"',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontStyle: FontStyle.italic,
                            height: 1.4,
                          ),
                        ),
                      ),
                      if (quote.note != null && quote.note!.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: colorScheme.surfaceContainerHighest
                                .withValues(alpha: 0.55),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            quote.note!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              height: 1.35,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
      ],
    );
  }
}
