import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

class _FlatOutlineItem {
  const _FlatOutlineItem({
    required this.node,
    required this.depth,
  });

  final PdfOutlineNode node;
  final int depth;
}

/// Exibe o sumário embutido do PDF com indentação por nível de capítulo.
class ReaderOutlineSheet extends StatelessWidget {
  const ReaderOutlineSheet({
    super.key,
    required this.outline,
  });

  final List<PdfOutlineNode> outline;

  static Future<PdfOutlineNode?> show(
    BuildContext context, {
    required List<PdfOutlineNode> outline,
  }) {
    return showModalBottomSheet<PdfOutlineNode>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => ReaderOutlineSheet(outline: outline),
    );
  }

  List<_FlatOutlineItem> _flatten(
    List<PdfOutlineNode> nodes, [
    int depth = 0,
  ]) {
    final items = <_FlatOutlineItem>[];
    for (final node in nodes) {
      items.add(_FlatOutlineItem(node: node, depth: depth));
      if (node.children.isNotEmpty) {
        items.addAll(_flatten(node.children, depth + 1));
      }
    }
    return items;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final items = _flatten(outline);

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
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
              child: Row(
                children: <Widget>[
                  Text(
                    'Sumário',
                    style: theme.textTheme.titleLarge,
                  ),
                  const Spacer(),
                  if (items.isNotEmpty)
                    Text(
                      '${items.length} itens',
                      style: theme.textTheme.bodySmall,
                    ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: items.isEmpty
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
                  : ListView.separated(
                      controller: scrollController,
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final item = items[index];
                        final pageNum = item.node.dest?.pageNumber;
                        final leftPadding = 16.0 + (item.depth.clamp(0, 4) * 16.0);

                        return ListTile(
                          enabled: item.node.dest != null,
                          contentPadding: EdgeInsets.only(
                            left: leftPadding,
                            right: 16,
                          ),
                          title: Text(
                            item.node.title.trim().isEmpty
                                ? 'Sem título'
                                : item.node.title.trim(),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: item.depth == 0 ? 'serif' : null,
                              fontWeight: item.depth == 0
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              fontSize: item.depth == 0 ? 15 : 14,
                            ),
                          ),
                          trailing: pageNum != null
                              ? Text(
                                  'p. $pageNum',
                                  style: theme.textTheme.bodySmall,
                                )
                              : null,
                          onTap: item.node.dest == null
                              ? null
                              : () => Navigator.of(context).pop(item.node),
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
