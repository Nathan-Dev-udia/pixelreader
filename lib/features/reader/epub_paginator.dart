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

    final pending = _prepareBlocksForPagination(chapter.blocks);
    var cursor = 0;
    var safetyCounter = 0;
    final maxIterations = math.max(5000, pending.length * 40);

    while (cursor < pending.length) {
      if (++safetyCounter > maxIterations) {
        for (var i = cursor; i < pending.length; i++) {
          if (currentBlocks.isNotEmpty) {
            pages.add(EpubPage(currentBlocks));
            currentBlocks = <EpubBlock>[];
          }
          pages.add(EpubPage(<EpubBlock>[pending[i]]));
        }
        break;
      }

      final block = pending[cursor];
      if (block.type == EpubBlockType.image) {
        final bottomPadding = typography.paragraphSpacing;
        final estimatedHeight = currentBlocks.isEmpty
            ? math.min(safeHeight * 0.72, 420.0)
            : math.min(safeHeight * 0.45, 240.0);
        if (currentBlocks.isNotEmpty &&
            usedHeight + estimatedHeight > safeHeight) {
          pages.add(EpubPage(currentBlocks));
          currentBlocks = <EpubBlock>[];
          usedHeight = 0.0;
          continue;
        }
        currentBlocks.add(block);
        usedHeight += estimatedHeight + bottomPadding;
        cursor++;
        continue;
      }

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

        if (split != null &&
            split.tail.map((r) => r.text.length).fold<int>(0, (a, b) => a + b) <
                block.plainText.length) {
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
        if (split != null &&
            split.tail.map((r) => r.text.length).fold<int>(0, (a, b) => a + b) <
                block.plainText.length) {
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

  static List<EpubBlock> _prepareBlocksForPagination(List<EpubBlock> rawBlocks) {
    final result = <EpubBlock>[];
    for (final block in rawBlocks) {
      if (block.type == EpubBlockType.image ||
          block.type == EpubBlockType.heading1 ||
          block.type == EpubBlockType.heading2) {
        result.add(block);
        continue;
      }
      final text = block.plainText;
      if (text.length <= 800) {
        result.add(block);
        continue;
      }

      if (text.contains('\n')) {
        result.addAll(_splitBlockAtNewlines(block));
      } else if (text.length > 2200) {
        result.addAll(_splitHugeBlockByLength(block, targetChars: 1600));
      } else {
        result.add(block);
      }
    }
    return result;
  }

  static List<EpubBlock> _splitBlockAtNewlines(EpubBlock block) {
    final segments = <List<EpubTextRun>>[];
    var current = <EpubTextRun>[];

    for (final run in block.runs) {
      if (!run.text.contains('\n')) {
        current.add(run);
        continue;
      }
      final parts = run.text.split('\n');
      for (var i = 0; i < parts.length; i++) {
        if (parts[i].isNotEmpty) {
          current.add(EpubTextRun(parts[i], bold: run.bold, italic: run.italic));
        }
        if (i < parts.length - 1) {
          if (current.isNotEmpty) {
            segments.add(_trimTrailingSpace(_trimLeadingSpace(current)));
            current = <EpubTextRun>[];
          }
        }
      }
    }
    if (current.isNotEmpty) {
      segments.add(_trimTrailingSpace(_trimLeadingSpace(current)));
    }

    final output = <EpubBlock>[];
    for (final seg in segments) {
      if (seg.isEmpty) continue;
      final subBlock = EpubBlock(type: block.type, runs: seg);
      if (subBlock.plainText.length > 2200) {
        output.addAll(_splitHugeBlockByLength(subBlock, targetChars: 1600));
      } else {
        output.add(subBlock);
      }
    }
    return output.isEmpty ? <EpubBlock>[block] : output;
  }

  static List<EpubBlock> _splitHugeBlockByLength(
    EpubBlock block, {
    required int targetChars,
  }) {
    final output = <EpubBlock>[];
    var remaining = block;
    while (remaining.plainText.length > targetChars) {
      final text = remaining.plainText;
      var splitAt = targetChars.clamp(1, text.length - 1);
      while (splitAt > 1 && !_isWhitespace(text[splitAt])) {
        splitAt--;
      }
      if (splitAt <= 1) {
        splitAt = targetChars.clamp(1, text.length - 1);
      }
      final parts = _splitRunsAt(remaining.runs, splitAt);
      if (parts.head.isEmpty || parts.tail.isEmpty) break;
      final headBlock = EpubBlock(type: remaining.type, runs: parts.head);
      final tailBlock = EpubBlock(type: remaining.type, runs: parts.tail);
      if (tailBlock.plainText.length >= remaining.plainText.length) break;
      output.add(headBlock);
      remaining = tailBlock;
    }
    if (remaining.runs.isNotEmpty) {
      output.add(remaining);
    }
    return output.isEmpty ? <EpubBlock>[block] : output;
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
