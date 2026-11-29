const Map<String, String> _pdfLigatureReplacements = <String, String>{
  '\uFB00': 'ff',
  '\uFB01': 'fi',
  '\uFB02': 'fl',
  '\uFB03': 'ffi',
  '\uFB04': 'ffl',
  '\uFB05': 'st',
  '\uFB06': 'st',
};

/// Decompõe ligaduras tipográficas comuns em PDFs (como `ﬁ`, `ﬂ`, `ﬀ`) e remove
/// caracteres invisíveis de quebra para evitar quadrados faltantes na fonte.
String normalizePdfExtractedText(String rawText) {
  var result = rawText;
  _pdfLigatureReplacements.forEach((ligature, replacement) {
    result = result.replaceAll(ligature, replacement);
  });
  return result
      .replaceAll(RegExp(r'\u00AD\r?\n'), '')
      .replaceAll('\u00AD', '')
      .replaceAll(RegExp(r'[\u200B\u200C\u200D\uFEFF]'), '')
      .replaceAll('\u00A0', ' ');
}

/// Reorganiza o texto extraído de uma página PDF em parágrafos fluidos
/// para leitura confortável em coluna única (Modo Reflow).
List<String> formatPdfTextForReflow(String rawText) {
  final cleaned = normalizePdfExtractedText(rawText);
  final normalized =
      cleaned.replaceAll('\r\n', '\n').replaceAll('\r', '\n').trim();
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
