/// Trecho individual de texto associado a uma página ou capítulo do livro.
class TtsChunk {
  const TtsChunk({
    required this.text,
    required this.pageNumber,
  });

  final String text;
  final int pageNumber;

  Map<String, dynamic> toMap() => <String, dynamic>{
    'text': text,
    'pageNumber': pageNumber,
  };

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is TtsChunk &&
            other.text == text &&
            other.pageNumber == pageNumber);
  }

  @override
  int get hashCode => Object.hash(text, pageNumber);
}

final RegExp _whitespaceRun = RegExp(r'\s+');
final RegExp _sentenceBoundary = RegExp(r'(?<=[.!?;:])\s+');

/// Divide parágrafos em trechos adequados para o sintetizador nativo sem
/// cortar frases ao meio sempre que possível.
List<TtsChunk> splitTextIntoTtsChunks(
  Iterable<String> paragraphs, {
  required int pageNumber,
  int maxChars = 320,
}) {
  assert(maxChars > 20, 'maxChars deve ser maior que 20');
  final chunks = <TtsChunk>[];

  for (final raw in paragraphs) {
    final normalized = raw.replaceAll(_whitespaceRun, ' ').trim();
    if (normalized.isEmpty) continue;

    if (normalized.length <= maxChars) {
      chunks.add(TtsChunk(text: normalized, pageNumber: pageNumber));
      continue;
    }

    final sentences = normalized.split(_sentenceBoundary);
    final buffer = StringBuffer();

    void flushBuffer() {
      final value = buffer.toString().trim();
      if (value.isNotEmpty) {
        chunks.add(TtsChunk(text: value, pageNumber: pageNumber));
      }
      buffer.clear();
    }

    for (final rawSentence in sentences) {
      final sentence = rawSentence.trim();
      if (sentence.isEmpty) continue;

      if (sentence.length > maxChars) {
        flushBuffer();
        for (final piece in _splitLongSentence(sentence, maxChars)) {
          chunks.add(TtsChunk(text: piece, pageNumber: pageNumber));
        }
        continue;
      }

      if (buffer.isEmpty) {
        buffer.write(sentence);
      } else if (buffer.length + 1 + sentence.length <= maxChars) {
        buffer.write(' ');
        buffer.write(sentence);
      } else {
        flushBuffer();
        buffer.write(sentence);
      }
    }

    flushBuffer();
  }

  return chunks;
}

List<String> _splitLongSentence(String sentence, int maxChars) {
  final words = sentence.split(' ');
  final pieces = <String>[];
  final current = StringBuffer();

  for (final word in words) {
    if (word.isEmpty) continue;

    if (word.length > maxChars) {
      if (current.isNotEmpty) {
        pieces.add(current.toString());
        current.clear();
      }
      for (var i = 0; i < word.length; i += maxChars) {
        final end = (i + maxChars < word.length) ? i + maxChars : word.length;
        pieces.add(word.substring(i, end));
      }
      continue;
    }

    if (current.isEmpty) {
      current.write(word);
    } else if (current.length + 1 + word.length <= maxChars) {
      current.write(' ');
      current.write(word);
    } else {
      pieces.add(current.toString());
      current.clear();
      current.write(word);
    }
  }

  if (current.isNotEmpty) {
    pieces.add(current.toString());
  }

  return pieces;
}
