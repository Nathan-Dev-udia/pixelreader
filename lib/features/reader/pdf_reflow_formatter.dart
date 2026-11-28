/// Reorganiza o texto extraído de uma página PDF em parágrafos fluidos
/// para leitura confortável em coluna única (Modo Reflow).
List<String> formatPdfTextForReflow(String rawText) {
  final normalized = rawText.replaceAll('\r\n', '\n').replaceAll('\r', '\n').trim();
  if (normalized.isEmpty) return const <String>[];

  // Junta palavras quebradas por hífen no fim de linha (ex.: "desprop-\nositada").
  final dehyphenated = normalized.replaceAllMapped(
    RegExp(r'(\p{L})-\n(\p{L})', unicode: true),
    (match) => '${match.group(1)}${match.group(2)}',
  );

  final lines = dehyphenated.split('\n');
  final paragraphs = <String>[];
  final buffer = StringBuffer();

  void flushBuffer() {
    final text = buffer.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text.isNotEmpty) {
      paragraphs.add(text);
    }
    buffer.clear();
  }

  for (final rawLine in lines) {
    final line = rawLine.trim();
    if (line.isEmpty) {
      flushBuffer();
      continue;
    }

    if (buffer.isEmpty) {
      buffer.write(line);
      continue;
    }

    final current = buffer.toString();
    final endsSentence = RegExp(r'[.!?…:"]$').hasMatch(current);
    final startsNewParagraph =
        endsSentence && RegExp(r'^[A-ZÁÀÂÃÉÈÊÍÏÓÔÕÖÚÇ“"—–-]').hasMatch(line);

    if (startsNewParagraph && current.length > 80) {
      flushBuffer();
      buffer.write(line);
    } else {
      buffer.write(' ');
      buffer.write(line);
    }
  }

  flushBuffer();
  return paragraphs;
}
