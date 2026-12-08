import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

class _VisibleOutlineItem {
  const _VisibleOutlineItem({
    required this.node,
    required this.path,
    required this.depth,
    required this.hasChildren,
    required this.isExpanded,
  });

  final PdfOutlineNode node;
  final String path;
  final int depth;
  final bool hasChildren;
  final bool isExpanded;
}

/// Exibe o sumário embutido do PDF com capítulos recolhidos por padrão
/// e expansão hierárquica por seção.
class ReaderOutlineSheet extends StatefulWidget {
  const ReaderOutlineSheet({
    super.key,
    required this.outline,
    this.currentPage,
  });

  final List<PdfOutlineNode> outline;
  final int? currentPage;

  static Future<PdfOutlineNode?> show(
    BuildContext context, {
    required List<PdfOutlineNode> outline,
    int? currentPage,
  }) {
    return showModalBottomSheet<PdfOutlineNode>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => ReaderOutlineSheet(
        outline: outline,
        currentPage: currentPage,
      ),
    );
  }

  @override
  State<ReaderOutlineSheet> createState() => _ReaderOutlineSheetState();
}

class _ReaderOutlineSheetState extends State<ReaderOutlineSheet> {
  final Set<String> _expandedPaths = <String>{};
  int _totalItemCount = 0;
  Set<String> _allExpandablePaths = <String>{};
  String? _activePath;

  @override
  void initState() {
    super.initState();
    _recomputeMetadata();
  }

  @override
  void didUpdateWidget(covariant ReaderOutlineSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.outline, widget.outline) ||
        oldWidget.currentPage != widget.currentPage) {
      _recomputeMetadata();
    }
  }

  void _recomputeMetadata() {
    var count = 0;
    final expandable = <String>{};
    String? bestPath;
    final currentPage = widget.currentPage;

    void walk(List<PdfOutlineNode> nodes, String prefix) {
      for (var i = 0; i < nodes.length; i++) {
        final node = nodes[i];
        final path = prefix.isEmpty ? '$i' : '$prefix.$i';
        count++;
        if (node.children.isNotEmpty) {
          expandable.add(path);
        }
        final pageNum = node.dest?.pageNumber;
        if (currentPage != null && pageNum != null && pageNum <= currentPage) {
          bestPath = path;
        }
        if (node.children.isNotEmpty) {
          walk(node.children, path);
        }
      }
    }

    walk(widget.outline, '');
    _totalItemCount = count;
    _allExpandablePaths = expandable;
    _activePath = bestPath;
    _expandedPaths.removeWhere((p) => !expandable.contains(p));
  }

  List<_VisibleOutlineItem> _buildVisibleItems(
    List<PdfOutlineNode> nodes, {
    String prefix = '',
    int depth = 0,
  }) {
    final items = <_VisibleOutlineItem>[];
    for (var i = 0; i < nodes.length; i++) {
      final node = nodes[i];
      final path = prefix.isEmpty ? '$i' : '$prefix.$i';
      final hasChildren = node.children.isNotEmpty;
      final isExpanded = hasChildren && _expandedPaths.contains(path);

      items.add(
        _VisibleOutlineItem(
          node: node,
          path: path,
          depth: depth,
          hasChildren: hasChildren,
          isExpanded: isExpanded,
        ),
      );

      if (isExpanded) {
        items.addAll(
          _buildVisibleItems(
            node.children,
            prefix: path,
            depth: depth + 1,
          ),
        );
      }
    }
    return items;
  }

  void _toggleExpanded(String path) {
    setState(() {
      if (!_expandedPaths.remove(path)) {
        _expandedPaths.add(path);
      }
    });
  }

  void _toggleExpandAll() {
    setState(() {
      if (_expandedPaths.isNotEmpty) {
        _expandedPaths.clear();
      } else {
        _expandedPaths.addAll(_allExpandablePaths);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final visibleItems = _buildVisibleItems(widget.outline);
    final hasAnyExpanded = _expandedPaths.isNotEmpty;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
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
              padding: const EdgeInsets.fromLTRB(20, 12, 12, 10),
              child: Row(
                children: <Widget>[
                  Text(
                    'Sumário',
                    style: theme.textTheme.titleLarge,
                  ),
                  const Spacer(),
                  if (_totalItemCount > 0)
                    Text(
                      '$_totalItemCount itens',
                      style: theme.textTheme.bodySmall,
                    ),
                  if (_allExpandablePaths.isNotEmpty) ...<Widget>[
                    const SizedBox(width: 4),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: hasAnyExpanded
                          ? 'Recolher tudo'
                          : 'Expandir tudo',
                      icon: Icon(
                        hasAnyExpanded
                            ? Icons.unfold_less_rounded
                            : Icons.unfold_more_rounded,
                        size: 20,
                      ),
                      onPressed: _toggleExpandAll,
                    ),
                  ],
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: visibleItems.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(
                              Icons.toc_rounded,
                              size: 40,
                              color: colorScheme.primary.withValues(alpha: 0.7),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'Este PDF não possui sumário embutido',
                              style: theme.textTheme.titleMedium,
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Use as miniaturas ou a barra de páginas para navegar rapidamente.',
                              style: theme.textTheme.bodySmall,
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.builder(
                      controller: scrollController,
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                      itemCount: visibleItems.length,
                      itemBuilder: (context, index) {
                        final item = visibleItems[index];
                        final pageNum = item.node.dest?.pageNumber;
                        final canNavigate = item.node.dest != null;
                        final isActive = _activePath == item.path;
                        final containsActive =
                            !item.isExpanded &&
                            _activePath != null &&
                            _activePath!.startsWith('${item.path}.');

                        final VoidCallback? mainTap = canNavigate
                            ? () => Navigator.of(context).pop(item.node)
                            : (item.hasChildren
                                  ? () => _toggleExpanded(item.path)
                                  : null);

                        final Color cardColor = isActive
                            ? colorScheme.primary.withValues(alpha: 0.14)
                            : colorScheme.surfaceContainer;

                        final Color borderColor = (isActive || containsActive)
                            ? colorScheme.primary.withValues(alpha: 0.45)
                            : colorScheme.outlineVariant.withValues(
                                alpha: 0.65,
                              );

                        final Color titleColor;
                        if (!canNavigate && !item.hasChildren) {
                          titleColor = colorScheme.onSurface.withValues(
                            alpha: 0.45,
                          );
                        } else if (isActive) {
                          titleColor = colorScheme.primary;
                        } else {
                          titleColor = colorScheme.onSurface;
                        }

                        final titleText = item.node.title.trim().isEmpty
                            ? 'Sem título'
                            : item.node.title.trim();

                        return Padding(
                          padding: EdgeInsets.only(
                            left: item.depth.clamp(0, 5) * 14.0,
                            bottom: 5,
                          ),
                          child: Material(
                            color: cardColor,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                              side: BorderSide(color: borderColor),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 48),
                              child: Row(
                                children: <Widget>[
                                  Expanded(
                                    child: InkWell(
                                      onTap: mainTap,
                                      child: Padding(
                                        padding: const EdgeInsets.fromLTRB(
                                          14,
                                          12,
                                          8,
                                          12,
                                        ),
                                        child: Text(
                                          titleText,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontFamily: item.depth == 0
                                                ? 'serif'
                                                : null,
                                            fontWeight:
                                                (item.depth == 0 || isActive)
                                                ? FontWeight.w600
                                                : FontWeight.w400,
                                            fontSize: item.depth == 0 ? 15 : 14,
                                            color: titleColor,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (item.hasChildren)
                                    Tooltip(
                                      message: item.isExpanded
                                          ? 'Recolher subcapítulos'
                                          : 'Expandir subcapítulos',
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(8),
                                        onTap: () => _toggleExpanded(item.path),
                                        child: SizedBox(
                                          width: 40,
                                          height: 44,
                                          child: Center(
                                            child: AnimatedRotation(
                                              turns: item.isExpanded
                                                  ? 0.5
                                                  : 0.0,
                                              duration: const Duration(
                                                milliseconds: 180,
                                              ),
                                              child: Icon(
                                                Icons
                                                    .keyboard_arrow_down_rounded,
                                                size: 22,
                                                color: colorScheme
                                                    .onSurfaceVariant,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  if (pageNum != null)
                                    InkWell(
                                      onTap: mainTap,
                                      child: Padding(
                                        padding: const EdgeInsets.fromLTRB(
                                          4,
                                          12,
                                          14,
                                          12,
                                        ),
                                        child: ConstrainedBox(
                                          constraints: const BoxConstraints(
                                            minWidth: 32,
                                          ),
                                          child: Text(
                                            '$pageNum',
                                            textAlign: TextAlign.right,
                                            style: theme.textTheme.bodySmall
                                                ?.copyWith(
                                                  color: isActive
                                                      ? colorScheme.primary
                                                      : colorScheme
                                                            .onSurfaceVariant,
                                                  fontWeight: isActive
                                                      ? FontWeight.w600
                                                      : FontWeight.w500,
                                                ),
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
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
