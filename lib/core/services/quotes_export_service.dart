import '../../models/book.dart';
import '../../models/reading_annotation.dart';

/// Combina uma citação salva com os dados do livro correspondente na biblioteca.
class QuoteWithBook {
  const QuoteWithBook({
    required this.quote,
    this.book,
  });

  final BookQuote quote;
  final Book? book;

  /// Identificador lógico do livro para agrupamento e filtragem.
  String get bookKey {
    final fp = book?.fingerprint ?? quote.bookFingerprint;
    if (fp != null && fp.isNotEmpty) return 'fp:$fp';
    return 'path:${book?.path ?? quote.bookPath}';
  }

  /// Título do livro, usando o nome do arquivo como fallback se não estiver indexado.
  String get bookTitle {
    final explicit = book?.title.trim();
    if (explicit != null && explicit.isNotEmpty) return explicit;
    return _fallbackBookTitle(quote.bookPath);
  }

  String? get bookAuthor {
    final author = book?.author?.trim();
    return (author == null || author.isEmpty) ? null : author;
  }

  /// Rótulo curto da localização da citação (Capítulo no EPUB, Página no PDF).
  String get locationLabel {
    final isEpub = book?.format == BookFormat.epub ||
        quote.bookPath.toLowerCase().endsWith('.epub');
    return '${isEpub ? 'Cap.' : 'Pág.'} ${quote.pageNumber}';
  }
}

String _fallbackBookTitle(String path) {
  final normalized = path.replaceAll('\\', '/');
  final fileName = normalized.split('/').last.trim();
  if (fileName.isEmpty) return 'Livro desconhecido';
  final dotIndex = fileName.lastIndexOf('.');
  if (dotIndex > 0) {
    return fileName.substring(0, dotIndex);
  }
  return fileName;
}

Map<String, List<QuoteWithBook>> _groupByBook(List<QuoteWithBook> items) {
  final grouped = <String, List<QuoteWithBook>>{};
  for (final item in items) {
    grouped.putIfAbsent(item.bookKey, () => <QuoteWithBook>[]).add(item);
  }
  return grouped;
}

/// Formata uma lista de citações agrupada por livro em Markdown legível.
String formatQuotesAsMarkdown(List<QuoteWithBook> items) {
  if (items.isEmpty) return '';
  final buffer = StringBuffer('# Citações e destaques\n');
  final grouped = _groupByBook(items);

  for (final group in grouped.values) {
    final first = group.first;
    buffer.writeln();
    buffer.writeln('## ${first.bookTitle}');
    if (first.bookAuthor != null) {
      buffer.writeln('_${first.bookAuthor!}_');
    }

    for (final item in group) {
      final quote = item.quote;
      buffer.writeln();
      final quoteLines = quote.quoteText.split('\n');
      for (final line in quoteLines) {
        buffer.writeln('> $line');
      }
      if (quote.note != null && quote.note!.trim().isNotEmpty) {
        buffer.writeln();
        buffer.writeln('**Nota:** ${quote.note!.trim()}');
      }
      buffer.writeln();
      buffer.writeln('_${item.locationLabel} • ${quote.color.label}_');
    }
  }

  return buffer.toString().trimRight();
}

/// Formata uma lista de citações agrupada por livro em texto simples.
String formatQuotesAsPlainText(List<QuoteWithBook> items) {
  if (items.isEmpty) return '';
  final buffer = StringBuffer('CITAÇÕES E DESTAQUES\n');
  final grouped = _groupByBook(items);

  for (final group in grouped.values) {
    final first = group.first;
    final header = first.bookAuthor != null
        ? '${first.bookTitle} — ${first.bookAuthor!}'
        : first.bookTitle;
    buffer.writeln();
    buffer.writeln(header);
    buffer.writeln('=' * header.length.clamp(8, 48));

    for (final item in group) {
      final quote = item.quote;
      buffer.writeln();
      buffer.writeln('"${quote.quoteText}"');
      if (quote.note != null && quote.note!.trim().isNotEmpty) {
        buffer.writeln('Nota: ${quote.note!.trim()}');
      }
      buffer.writeln('(${item.locationLabel} • ${quote.color.label})');
    }
  }

  return buffer.toString().trimRight();
}
