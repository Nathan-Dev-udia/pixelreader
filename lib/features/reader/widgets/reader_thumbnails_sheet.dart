import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

/// Grade de miniaturas de páginas para navegação visual rápida em PDFs longos.
class ReaderThumbnailsSheet extends StatelessWidget {
  const ReaderThumbnailsSheet({
    super.key,
    required this.document,
    required this.currentPage,
  });

  final PdfDocument document;
  final int currentPage;

  static Future<int?> show(
    BuildContext context, {
    required PdfDocument document,
    required int currentPage,
  }) {
    return showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => ReaderThumbnailsSheet(
        document: document,
        currentPage: currentPage,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final pageCount = document.pages.length;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.72,
      minChildSize: 0.4,
      maxChildSize: 0.94,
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
                    'Miniaturas',
                    style: theme.textTheme.titleLarge,
                  ),
                  const Spacer(),
                  Text(
                    '$pageCount páginas',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: GridView.builder(
                controller: scrollController,
                padding: const EdgeInsets.all(16),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 140,
                  mainAxisSpacing: 14,
                  crossAxisSpacing: 12,
                  childAspectRatio: 0.68,
                ),
                itemCount: pageCount,
                itemBuilder: (context, index) {
                  final pageNumber = index + 1;
                  final isCurrent = pageNumber == currentPage;

                  return InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => Navigator.of(context).pop(pageNumber),
                    child: Column(
                      children: <Widget>[
                        Expanded(
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: isCurrent
                                    ? colorScheme.primary
                                    : colorScheme.outline.withValues(alpha: 0.6),
                                width: isCurrent ? 2.4 : 1,
                              ),
                              color: Colors.white,
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: PdfPageView(
                              document: document,
                              pageNumber: pageNumber,
                              maximumDpi: 72,
                              decoration: const BoxDecoration(
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          '$pageNumber',
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight:
                                isCurrent ? FontWeight.w700 : FontWeight.w500,
                            color: isCurrent
                                ? colorScheme.primary
                                : colorScheme.onSurface,
                          ),
                        ),
                      ],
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
