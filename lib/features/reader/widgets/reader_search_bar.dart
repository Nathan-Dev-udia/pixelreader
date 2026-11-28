import 'dart:async';

import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../../core/theme/app_theme.dart';

/// Barra compacta de busca interna no PDF com navegação entre ocorrências
/// e lista de resultados com trecho de contexto.
class ReaderSearchBar extends StatefulWidget {
  const ReaderSearchBar({
    super.key,
    required this.searcher,
    required this.readingTheme,
    required this.onClose,
    required this.onWillJumpToPage,
  });

  final PdfTextSearcher searcher;
  final ReadingTheme readingTheme;
  final VoidCallback onClose;
  final ValueChanged<int> onWillJumpToPage;

  @override
  State<ReaderSearchBar> createState() => _ReaderSearchBarState();
}

class _ReaderSearchBarState extends State<ReaderSearchBar> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      final query = value.trim();
      if (query.isEmpty) {
        widget.searcher.resetTextSearch();
        return;
      }
      widget.searcher.startTextSearch(
        query,
        caseInsensitive: true,
        goToFirstMatch: true,
        searchImmediately: true,
      );
    });
  }

  Future<void> _goToPrevious() async {
    final matches = widget.searcher.matches;
    final current = widget.searcher.currentIndex;
    if (matches.isEmpty || current == null) return;
    final targetIndex = current > 0 ? current - 1 : matches.length - 1;
    widget.onWillJumpToPage(matches[targetIndex].pageNumber);
    await widget.searcher.goToPrevMatch();
  }

  Future<void> _goToNext() async {
    final matches = widget.searcher.matches;
    final current = widget.searcher.currentIndex;
    if (matches.isEmpty || current == null) return;
    final targetIndex = current < matches.length - 1 ? current + 1 : 0;
    widget.onWillJumpToPage(matches[targetIndex].pageNumber);
    await widget.searcher.goToNextMatch();
  }

  Future<void> _showMatchesSheet() async {
    final matches = widget.searcher.matches;
    if (matches.isEmpty) return;

    final selectedIndex = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => _SearchMatchesSheet(
        matches: matches,
        currentIndex: widget.searcher.currentIndex,
      ),
    );

    if (selectedIndex == null || !mounted) return;
    widget.onWillJumpToPage(matches[selectedIndex].pageNumber);
    await widget.searcher.goToMatchOfIndex(selectedIndex);
  }

  @override
  Widget build(BuildContext context) {
    final fg = widget.readingTheme.chromeForeground;
    final bg = widget.readingTheme.chromeBackground.withValues(alpha: 0.97);

    return ListenableBuilder(
      listenable: widget.searcher,
      builder: (context, _) {
        final searcher = widget.searcher;
        final matches = searcher.matches;
        final currentIndex = searcher.currentIndex;
        final hasQuery = _controller.text.trim().isNotEmpty;

        String statusLabel = '';
        if (hasQuery) {
          if (matches.isNotEmpty && currentIndex != null) {
            statusLabel = '${currentIndex + 1}/${matches.length}';
          } else if (!searcher.isSearching) {
            statusLabel = '0';
          }
        }

        return Material(
          color: bg,
          elevation: 3,
          child: SafeArea(
            bottom: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
                  child: Row(
                    children: <Widget>[
                      IconButton(
                        tooltip: 'Fechar busca',
                        onPressed: () {
                          searcher.resetTextSearch();
                          widget.onClose();
                        },
                        icon: Icon(Icons.close_rounded, color: fg),
                      ),
                      Expanded(
                        child: TextField(
                          controller: _controller,
                          focusNode: _focusNode,
                          onChanged: _onQueryChanged,
                          style: TextStyle(color: fg, fontSize: 15),
                          textInputAction: TextInputAction.search,
                          decoration: InputDecoration(
                            hintText: 'Buscar no documento...',
                            hintStyle: TextStyle(
                              color: fg.withValues(alpha: 0.55),
                            ),
                            border: InputBorder.none,
                            isDense: true,
                          ),
                        ),
                      ),
                      if (statusLabel.isNotEmpty)
                        InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: matches.isNotEmpty ? _showMatchesSheet : null,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 6,
                            ),
                            child: Text(
                              statusLabel,
                              style: TextStyle(
                                color: fg.withValues(alpha: 0.85),
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      IconButton(
                        tooltip: 'Lista de ocorrências',
                        onPressed:
                            matches.isNotEmpty ? _showMatchesSheet : null,
                        icon: Icon(
                          Icons.format_list_bulleted_rounded,
                          color: matches.isNotEmpty
                              ? fg
                              : fg.withValues(alpha: 0.35),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Ocorrência anterior',
                        onPressed: matches.isNotEmpty ? _goToPrevious : null,
                        icon: Icon(
                          Icons.keyboard_arrow_up_rounded,
                          color: matches.isNotEmpty
                              ? fg
                              : fg.withValues(alpha: 0.35),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Próxima ocorrência',
                        onPressed: matches.isNotEmpty ? _goToNext : null,
                        icon: Icon(
                          Icons.keyboard_arrow_down_rounded,
                          color: matches.isNotEmpty
                              ? fg
                              : fg.withValues(alpha: 0.35),
                        ),
                      ),
                    ],
                  ),
                ),
                if (searcher.isSearching)
                  LinearProgressIndicator(
                    value: searcher.searchProgress,
                    minHeight: 2,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SearchMatchesSheet extends StatelessWidget {
  const _SearchMatchesSheet({
    required this.matches,
    required this.currentIndex,
  });

  final List<PdfPageTextRange> matches;
  final int? currentIndex;

  String _buildSnippet(PdfPageTextRange match) {
    final text = match.pageText.fullText;
    const radius = 36;
    final start = (match.start - radius).clamp(0, text.length);
    final end = (match.end + radius).clamp(0, text.length);
    final raw = text.substring(start, end).replaceAll(RegExp(r'\s+'), ' ').trim();
    final prefix = start > 0 ? '...' : '';
    final suffix = end < text.length ? '...' : '';
    return '$prefix$raw$suffix';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.58,
      minChildSize: 0.35,
      maxChildSize: 0.9,
      builder: (context, scrollController) {
        return Column(
          children: <Widget>[
            const SizedBox(height: 10),
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: colorScheme.outline.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
              child: Row(
                children: <Widget>[
                  Text('Ocorrências', style: theme.textTheme.titleLarge),
                  const Spacer(),
                  Text(
                    '${matches.length} encontradas',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView.separated(
                controller: scrollController,
                itemCount: matches.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final match = matches[index];
                  final isCurrent = index == currentIndex;
                  return ListTile(
                    selected: isCurrent,
                    leading: Text(
                      'p. ${match.pageNumber}',
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: colorScheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    title: Text(
                      _buildSnippet(match),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium,
                    ),
                    onTap: () => Navigator.of(context).pop(index),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}
