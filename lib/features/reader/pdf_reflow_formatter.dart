const Map<String, String> _pdfLigatureReplacements = <String, String>{
  '\uFB00': 'ff',
  '\uFB01': 'fi',
  '\uFB02': 'fl',
  '\uFB03': 'ffi',
  '\uFB04': 'ffl',
  '\uFB05': 'st',
  '\uFB06': 'st',
};

/// Decompõe ligaduras tipográficas comuns em PDFs (como `ﬁ`, `ﬂ`, `ﬀ`), remove
/// caracteres invisíveis/de controle (que viram quadrados □) e corrige quebras
/// artificiais de ligaduras ou hífens duplos.
String normalizePdfExtractedText(String rawText) {
  var result = rawText;
  _pdfLigatureReplacements.forEach((ligature, replacement) {
    result = result.replaceAll(ligature, replacement);
  });
  result = result
      .replaceAll(RegExp(r'\u00AD\r?\n'), '')
      .replaceAll('\u00AD', '')
      .replaceAll(RegExp(r'[\u200B\u200C\u200D\uFEFF\uFFFC\uFFFD]'), '')
      .replaceAll(RegExp(r'[\uE000-\uF8FF]'), '')
      .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]'), '')
      .replaceAll('\u00A0', ' ');

  // Corrige compostos com duplo hífen quebrado (ex.: "marrom- -claro" -> "marrom-claro").
  result = result.replaceAllMapped(
    RegExp(r'(\p{L})-\s+-(\p{L})', unicode: true),
    (match) => '${match.group(1)!}-${match.group(2)!}',
  );

  // Corrige ligaduras fi/fl extraídas com espaço extra (ex.: "fl oresciam", "fi nalmente").
  result = result.replaceAllMapped(
    RegExp(r'(?<=^|[\s“"‘(\[])(fi|fl|Fi|Fl) +([a-zà-öø-ÿ]{2,})'),
    (match) => '${match.group(1)!}${match.group(2)!}',
  );

  return result;
}

/// Remove rodapés técnicos de impressão/diagramação (ex.: slugs `.indd` e data/hora).
String _stripPrintSlugArtifacts(String text) {
  var result = text;
  result = result.replaceAllMapped(
    RegExp(r'\.\s+(indd|qxd|qxp)\b', caseSensitive: false),
    (match) => '.${match.group(1)!}',
  );

  // Une espaços internos após "_" em slugs quebrados antes da extensão.
  while (true) {
    final next = result.replaceAllMapped(
      RegExp(
        r'([A-Za-z0-9._-]+_[A-Za-z0-9._-]*)\s+([A-Za-z0-9._-]+\.(?:indd|qxd|qxp))',
        caseSensitive: false,
      ),
      (match) => '${match.group(1)!}${match.group(2)!}',
    );
    if (next == result) break;
    result = next;
  }

  // Une prefixo em caixa alta separado antes do "_" no slug (ex.: "MIOL O_...indd").
  result = result.replaceAllMapped(
    RegExp(
      r'\b([A-Z]{2,}[A-Z0-9]*)\s+([A-Za-z0-9]{1,6}_[A-Za-z0-9._-]+\.(?:indd|qxd|qxp))',
      caseSensitive: false,
    ),
    (match) => '${match.group(1)!}${match.group(2)!}',
  );

  // Remove o identificador do arquivo de diagramação + numeração/datas logo após.
  result = result.replaceAll(
    RegExp(
      r'(?:^|\s)[A-Za-z0-9][A-Za-z0-9._-]*\.(?:indd|qxd|qxp)\b(?:\s+\d{1,5})?(?:\s+\d{1,2}/\d{2}/\d{2,4}\s+\d{1,2}:\d{2})*',
      caseSensitive: false,
    ),
    ' ',
  );

  // Remove carimbos isolados de data e hora típicos do rodapé gráfico.
  result = result.replaceAll(
    RegExp(
      r'(?:^|\s)\d{1,2}/\d{2}/\d{2,4}\s+\d{1,2}:\d{2}(?:\s+\d{1,2}/\d{2}/\d{2,4}\s+\d{1,2}:\d{2})*(?=\s|$)',
    ),
    ' ',
  );

  return result.replaceAll(RegExp(r' {2,}'), ' ').trim();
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
    final text = _stripPrintSlugArtifacts(
      buffer.toString().replaceAll(RegExp(r'\s+'), ' ').trim(),
    );
    if (text.isNotEmpty) {
      paragraphs.add(text);
    }
    buffer.clear();
  }

  for (final rawLine in lines) {
    final line = _stripPrintSlugArtifacts(rawLine.trim());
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
