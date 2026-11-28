import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/services/epub_parser.dart';
import '../../models/reader_typography.dart';

/// Página individual produzida pelo paginador horizontal de capítulos EPUB.
class EpubPage {
  const EpubPage(this.blocks);

  final List<EpubBlock> blocks;
}

/// Divide um [EpubChapter] em páginas que cabem exatamente na área visível da tela,
/// respeitando o `textScaler` do sistema, preservando itálico/negrito e sem cortar palavras.
class EpubPaginator {
  const EpubPaginator._();

  static List<EpubPage> paginateChapter(
    EpubChapter chapter, {
    required double maxWidth,
    required double maxHeight,
    required ReaderTypographySettings typography,
    TextScaler textScaler = TextScaler.noScaling,
  }) {
    final safeWidth = math.max(120.0, maxWidth);
    final safeHeight = math.max(120.0, maxHeight - 16.0);
    final textAlign =
        typography.justified ? TextAlign.justify : TextAlign.start;

    final pages = <EpubPage>[];
    var currentBlocks = <EpubBlock>[];
    var usedHeight = 0.0;

    final pending = List<EpubBlock>.of(chapter.blocks);
    var cursor = 0;

    while (cursor < pending.length) {
      final block = pending[cursor];
      final isHeading = block.type == EpubBlockType.heading1 ||
          block.type == EpubBlockType.heading2;
      final isQuote = block.type == EpubBlockType.quote;
      final availableWidth =
          isQuote ? math.max(80.0, safeWidth - 28.5) : safeWidth;

      final topPadding = currentBlocks.isEmpty
          ? 0.0
          : (block.type == EpubBlockType.heading1
              ? 18.0
              : (block.type == EpubBlockType.heading2 ? 12.0 : 0.0));
      final bottomPadding = isHeading
          ? typography.paragraphSpacing + 4
          : typography.paragraphSpacing;

      final painter = _layoutBlock(
        block: block,
        typography: typography,
        textAlign: textAlign,
        maxWidth: availableWidth,
        textScaler: textScaler,
      );

      if (usedHeight + topPadding + painter.height <= safeHeight) {
        currentBlocks.add(block);
        usedHeight += topPadding + painter.height + bottomPadding;
        painter.dispose();
        cursor++;
        continue;
      }

      final remainingHeight = safeHeight - usedHeight - topPadding;
      final minLineHeight =
          textScaler.scale(typography.fontSize) * typography.lineHeight;

      if (!isHeading && remainingHeight >= minLineHeight) {
        final split = _findExactFittingSplit(
          block: block,
          painter: painter,
          typography: typography,
          textAlign: textAlign,
          maxWidth: availableWidth,
          maxHeight: remainingHeight,
          textScaler: textScaler,
        );

        if (split != null) {
          currentBlocks.add(EpubBlock(type: block.type, runs: split.head));
          pages.add(EpubPage(currentBlocks));
          currentBlocks = <EpubBlock>[];
          usedHeight = 0.0;
          pending[cursor] = EpubBlock(type: block.type, runs: split.tail);
          painter.dispose();
          continue;
        }
      }

      if (currentBlocks.isNotEmpty) {
        pages.add(EpubPage(currentBlocks));
        currentBlocks = <EpubBlock>[];
        usedHeight = 0.0;
        painter.dispose();
        continue;
      }

      // Bloco único maior que a altura inteira da página: divide forçadamente.
      if (!isHeading) {
        final split = _findExactFittingSplit(
          block: block,
          painter: painter,
          typography: typography,
          textAlign: textAlign,
          maxWidth: availableWidth,
          maxHeight: safeHeight,
          textScaler: textScaler,
          forceProgress: true,
        );
        if (split != null) {
          pages.add(
            EpubPage(<EpubBlock>[
              EpubBlock(type: block.type, runs: split.head),
            ]),
          );
          pending[cursor] = EpubBlock(type: block.type, runs: split.tail);
          painter.dispose();
          continue;
        }
      }

      painter.dispose();
      pages.add(EpubPage(<EpubBlock>[block]));
      cursor++;
    }

    if (currentBlocks.isNotEmpty) {
      pages.add(EpubPage(currentBlocks));
    }
    if (pages.isEmpty) {
      pages.add(const EpubPage(<EpubBlock>[]));
    }
    return pages;
  }

  static ({List<EpubTextRun> head, List<EpubTextRun> tail})?
      _findExactFittingSplit({
    required EpubBlock block,
    required TextPainter painter,
    required ReaderTypographySettings typography,
    required TextAlign textAlign,
    required double maxWidth,
    required double maxHeight,
    required TextScaler textScaler,
    bool forceProgress = false,
  }) {
    final metrics = painter.computeLineMetrics();
    if (metrics.isEmpty) return null;

    var fittedLineIndex = -1;
    var accHeight = 0.0;
    for (var i = 0; i < metrics.length; i++) {
      final lineHeight = metrics[i].height;
      if (accHeight + lineHeight <= maxHeight) {
        accHeight += lineHeight;
        fittedLineIndex = i;
      } else {
        break;
      }
    }

    if (fittedLineIndex < 0) {
      if (!forceProgress) return null;
      fittedLineIndex = 0;
    }

    final plainText = block.plainText;
    while (fittedLineIndex >= 0) {
      final targetLine = metrics[fittedLineIndex];
      final yProbe =
          math.max(1.0, targetLine.baseline - targetLine.ascent * 0.3);
      var splitOffset = painter
          .getPositionForOffset(Offset(maxWidth, yProbe))
          .offset
          .clamp(0, plainText.length);

      if (splitOffset > 0 &&
          splitOffset < plainText.length &&
          !_isWhitespace(plainText[splitOffset]) &&
          !_isWhitespace(plainText[splitOffset - 1])) {
        var back = splitOffset - 1;
        while (back > 0 && !_isWhitespace(plainText[back])) {
          back--;
        }
        if (back > 0) {
          splitOffset = back + 1;
        }
      }

      if (splitOffset > 0 && splitOffset < plainText.length) {
        final split = _splitRunsAt(block.runs, splitOffset);
        if (split.head.isNotEmpty && split.tail.isNotEmpty) {
          final headBlock = EpubBlock(type: block.type, runs: split.head);
          final headPainter = _layoutBlock(
            block: headBlock,
            typography: typography,
            textAlign: textAlign,
            maxWidth: maxWidth,
            textScaler: textScaler,
          );
          final headHeight = headPainter.height;
          headPainter.dispose();

          if (headHeight <= maxHeight || (forceProgress && fittedLineIndex == 0)) {
            return split;
          }
        }
      }

      if (!forceProgress && fittedLineIndex == 0) {
        return null;
      }
      fittedLineIndex--;
    }

    return null;
  }

  static TextPainter _layoutBlock({
    required EpubBlock block,
    required ReaderTypographySettings typography,
    required TextAlign textAlign,
    required double maxWidth,
    required TextScaler textScaler,
  }) {
    final baseStyle = typography.toBaseTextStyle();

    final TextSpan span;
    if (block.type == EpubBlockType.heading1 ||
        block.type == EpubBlockType.heading2) {
      final isH1 = block.type == EpubBlockType.heading1;
      span = TextSpan(
        text: block.plainText,
        style: baseStyle.copyWith(
          fontSize: typography.fontSize + (isH1 ? 6 : 3),
          fontWeight: FontWeight.w600,
          height: 1.3,
        ),
      );
    } else {
      span = TextSpan(
        style: baseStyle,
        children: block.runs
            .map(
              (run) => TextSpan(
                text: run.text,
                style: TextStyle(
                  fontWeight: run.bold ? FontWeight.w700 : null,
                  fontStyle: run.italic ? FontStyle.italic : null,
                ),
              ),
            )
            .toList(growable: false),
      );
    }

    final painter = TextPainter(
      text: span,
      textAlign: (block.type == EpubBlockType.heading1 ||
              block.type == EpubBlockType.heading2)
          ? TextAlign.center
          : textAlign,
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
    );
    painter.layout(maxWidth: maxWidth);
    return painter;
  }

  static bool _isWhitespace(String ch) {
    return ch == ' ' || ch == '\n' || ch == '\t';
  }

  static ({List<EpubTextRun> head, List<EpubTextRun> tail}) _splitRunsAt(
    List<EpubTextRun> runs,
    int splitOffset,
  ) {
    final head = <EpubTextRun>[];
    final tail = <EpubTextRun>[];
    var consumed = 0;

    for (final run in runs) {
      final len = run.text.length;
      if (consumed + len <= splitOffset) {
        head.add(run);
      } else if (consumed >= splitOffset) {
        tail.add(run);
      } else {
        final localSplit = splitOffset - consumed;
        final left = run.text.substring(0, localSplit);
        final right = run.text.substring(localSplit);
        if (left.isNotEmpty) {
          head.add(EpubTextRun(left, bold: run.bold, italic: run.italic));
        }
        if (right.isNotEmpty) {
          tail.add(EpubTextRun(right, bold: run.bold, italic: run.italic));
        }
      }
      consumed += len;
    }

    final trimmedHead = _trimTrailingSpace(head);
    final trimmedTail = _trimLeadingSpace(tail);
    return (head: trimmedHead, tail: trimmedTail);
  }

  static List<EpubTextRun> _trimTrailingSpace(List<EpubTextRun> runs) {
    if (runs.isEmpty) return const <EpubTextRun>[];
    final copy = List<EpubTextRun>.of(runs);
    while (copy.isNotEmpty) {
      final last = copy.last;
      final trimmed = last.text.trimRight();
      if (trimmed.isEmpty) {
        copy.removeLast();
      } else {
        copy[copy.length - 1] =
            EpubTextRun(trimmed, bold: last.bold, italic: last.italic);
        break;
      }
    }
    return copy;
  }

  static List<EpubTextRun> _trimLeadingSpace(List<EpubTextRun> runs) {
    if (runs.isEmpty) return const <EpubTextRun>[];
    final copy = List<EpubTextRun>.of(runs);
    while (copy.isNotEmpty) {
      final first = copy.first;
      final trimmed = first.text.trimLeft();
      if (trimmed.isEmpty) {
        copy.removeAt(0);
      } else {
        copy[0] = EpubTextRun(trimmed, bold: first.bold, italic: first.italic);
        break;
      }
    }
    return copy;
  }
}
