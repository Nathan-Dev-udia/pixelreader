import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

/// Tipo de bloco estrutural extraído de um capítulo EPUB.
enum EpubBlockType {
  heading1,
  heading2,
  paragraph,
  quote,
  image,
}

/// Trecho inline de texto com formatação básica (negrito / itálico).
class EpubTextRun {
  const EpubTextRun(
    this.text, {
    this.bold = false,
    this.italic = false,
  });

  final String text;
  final bool bold;
  final bool italic;
}

/// Bloco de conteúdo (título, parágrafo, citação ou imagem) dentro de um capítulo.
class EpubBlock {
  const EpubBlock({
    required this.type,
    this.runs = const <EpubTextRun>[],
    this.imageBytes,
    this.imageAlt,
  });

  final EpubBlockType type;
  final List<EpubTextRun> runs;
  final Uint8List? imageBytes;
  final String? imageAlt;

  String get plainText => runs.map((run) => run.text).join();
}

/// Capítulo individual pronto para renderização fluida.
class EpubChapter {
  const EpubChapter({
    required this.index,
    required this.title,
    required this.blocks,
  });

  final int index;
  final String title;
  final List<EpubBlock> blocks;

  String get plainText =>
      blocks.map((block) => block.plainText).join('\n\n');
}

/// Livro EPUB decodificado com metadados básicos e capítulos ordenados.
class EpubBookData {
  const EpubBookData({
    required this.title,
    required this.author,
    required this.chapters,
  });

  final String title;
  final String author;
  final List<EpubChapter> chapters;
}

class _ManifestItem {
  const _ManifestItem({
    required this.id,
    required this.href,
    required this.mediaType,
    required this.properties,
  });

  final String id;
  final String href;
  final String mediaType;
  final String properties;
}

class _ParseFileRequest {
  const _ParseFileRequest({
    required this.filePath,
    this.fallbackTitle,
  });

  final String filePath;
  final String? fallbackTitle;
}

/// Parser leve de arquivos EPUB executando em Isolate (`compute`).
class EpubParser {
  const EpubParser._();

  static Future<EpubBookData> parseFile(
    String filePath, {
    String? fallbackTitle,
  }) {
    return compute(
      _parseFileInIsolate,
      _ParseFileRequest(filePath: filePath, fallbackTitle: fallbackTitle),
    );
  }

  /// Faz parse direto a partir de bytes em memória (útil também em testes).
  static EpubBookData parseBytes(Uint8List bytes, {String? fallbackTitle}) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final files = _indexArchive(archive);

    final opfPath = _resolveOpfPath(files);
    if (opfPath == null) {
      throw const FormatException('Arquivo EPUB inválido: container.xml/OPF ausente.');
    }

    final opfEntry = _findEntry(files, opfPath);
    if (opfEntry == null) {
      throw FormatException('Arquivo OPF não encontrado: $opfPath');
    }

    final opfXml = _decodeHtmlEntities(
      _decodeUtf8(opfEntry.content as List<int>),
      preserveXmlCore: true,
    );
    final opfDoc = XmlDocument.parse(opfXml);
    final opfDir = p.posix.dirname(opfPath);

    var title = _firstTextByLocalName(opfDoc, 'title')?.trim() ?? '';
    if (title.isEmpty) {
      title = fallbackTitle ?? 'Livro EPUB';
    }
    final author = _firstTextByLocalName(opfDoc, 'creator')?.trim() ?? '';

    final manifestById = <String, _ManifestItem>{};
    final manifestByHref = <String, _ManifestItem>{};
    _ManifestItem? ncxItem;
    _ManifestItem? navItem;

    for (final item in _elementsByLocalName(opfDoc, 'item')) {
      final id = item.getAttribute('id') ?? '';
      final rawHref = item.getAttribute('href') ?? '';
      if (id.isEmpty || rawHref.isEmpty) continue;
      final resolvedHref = _resolveArchivePath(opfDir, rawHref);
      final mediaType = item.getAttribute('media-type') ?? '';
      final properties = item.getAttribute('properties') ?? '';

      final entry = _ManifestItem(
        id: id,
        href: resolvedHref,
        mediaType: mediaType,
        properties: properties,
      );
      manifestById[id] = entry;
      manifestByHref[resolvedHref.toLowerCase()] = entry;

      if (mediaType == 'application/x-dtbncx+xml') {
        ncxItem = entry;
      }
      if (properties.split(RegExp(r'\s+')).contains('nav')) {
        navItem = entry;
      }
    }

    final spineEl = _elementsByLocalName(opfDoc, 'spine').firstOrNull;
    final tocId = spineEl?.getAttribute('toc');
    if (tocId != null && manifestById.containsKey(tocId)) {
      ncxItem = manifestById[tocId];
    }

    final tocTitles = <String, String>{};
    if (navItem != null) {
      _collectNavTitles(files, navItem, tocTitles);
    }
    if (tocTitles.isEmpty && ncxItem != null) {
      _collectNcxTitles(files, ncxItem, tocTitles);
    }

    final spineItems = <_ManifestItem>[];
    for (final itemRef in _elementsByLocalName(opfDoc, 'itemref')) {
      final idRef = itemRef.getAttribute('idref');
      if (idRef == null) continue;
      final item = manifestById[idRef];
      if (item == null) continue;
      if (_isHtmlLike(item)) {
        spineItems.add(item);
      }
    }

    if (spineItems.isEmpty) {
      for (final item in manifestByHref.values) {
        if (_isHtmlLike(item)) {
          spineItems.add(item);
        }
      }
    }

    final chapters = <EpubChapter>[];
    for (final item in spineItems) {
      final archiveFile = _findEntry(files, item.href);
      if (archiveFile == null) continue;
      final rawHtml = _decodeUtf8(archiveFile.content as List<int>);
      final chapterDir = p.posix.dirname(item.href);
      final extracted = _extractBlocksFromHtml(
        rawHtml,
        files: files,
        chapterDir: chapterDir,
      );
      if (extracted.blocks.isEmpty) continue;

      final chapterIndex = chapters.length;
      final tocTitle = tocTitles[item.href.toLowerCase()];
      final chapterTitle = (tocTitle != null && tocTitle.isNotEmpty)
          ? tocTitle
          : (extracted.inferredTitle ?? 'Capítulo ${chapterIndex + 1}');

      chapters.add(
        EpubChapter(
          index: chapterIndex,
          title: chapterTitle,
          blocks: extracted.blocks,
        ),
      );
    }

    return EpubBookData(
      title: title,
      author: author,
      chapters: chapters,
    );
  }

  /// Extrai os bytes crus da imagem de capa embutida no EPUB, se houver.
  static Future<Uint8List?> extractCoverBytes(String filePath) {
    return compute(_extractCoverInIsolate, filePath);
  }
}

Future<EpubBookData> _parseFileInIsolate(_ParseFileRequest request) async {
  final bytes = await File(request.filePath).readAsBytes();
  final customFallback = request.fallbackTitle?.trim();
  final fallback = (customFallback != null && customFallback.isNotEmpty)
      ? customFallback
      : p.basenameWithoutExtension(request.filePath).replaceAll('_', ' ').trim();
  return EpubParser.parseBytes(bytes, fallbackTitle: fallback);
}

Future<Uint8List?> _extractCoverInIsolate(String filePath) async {
  try {
    final file = File(filePath);
    if (!await file.exists()) return null;
    final bytes = await file.readAsBytes();
    final archive = ZipDecoder().decodeBytes(bytes);
    final files = _indexArchive(archive);

    final opfPath = _resolveOpfPath(files);
    if (opfPath == null) return null;
    final opfEntry = _findEntry(files, opfPath);
    if (opfEntry == null) return null;

    final opfXml = _decodeHtmlEntities(
      _decodeUtf8(opfEntry.content as List<int>),
      preserveXmlCore: true,
    );
    final opfDoc = XmlDocument.parse(opfXml);
    final opfDir = p.posix.dirname(opfPath);

    final items = <_ManifestItem>[];
    final byId = <String, _ManifestItem>{};
    for (final item in _elementsByLocalName(opfDoc, 'item')) {
      final id = item.getAttribute('id') ?? '';
      final href = item.getAttribute('href') ?? '';
      if (id.isEmpty || href.isEmpty) continue;
      final manifestItem = _ManifestItem(
        id: id,
        href: _resolveArchivePath(opfDir, href),
        mediaType: item.getAttribute('media-type') ?? '',
        properties: item.getAttribute('properties') ?? '',
      );
      items.add(manifestItem);
      byId[id] = manifestItem;
    }

    _ManifestItem? coverItem;
    for (final item in items) {
      if (item.properties.split(RegExp(r'\s+')).contains('cover-image')) {
        coverItem = item;
        break;
      }
    }

    if (coverItem == null) {
      for (final meta in _elementsByLocalName(opfDoc, 'meta')) {
        if (meta.getAttribute('name') == 'cover') {
          final coverId = meta.getAttribute('content');
          if (coverId != null && byId.containsKey(coverId)) {
            coverItem = byId[coverId];
            break;
          }
        }
      }
    }

    coverItem ??= items.where((item) {
      return item.mediaType.startsWith('image/') &&
          (item.id.toLowerCase().contains('cover') ||
              item.href.toLowerCase().contains('cover'));
    }).firstOrNull;

    if (coverItem == null) return null;
    final coverFile = _findEntry(files, coverItem.href);
    if (coverFile == null) return null;
    return Uint8List.fromList(coverFile.content as List<int>);
  } catch (_) {
    return null;
  }
}

Map<String, ArchiveFile> _indexArchive(Archive archive) {
  final map = <String, ArchiveFile>{};
  for (final file in archive.files) {
    if (!file.isFile) continue;
    final normalized = _normalizeArchivePath(file.name);
    map[normalized.toLowerCase()] = file;
  }
  return map;
}

ArchiveFile? _findEntry(Map<String, ArchiveFile> files, String path) {
  return files[_normalizeArchivePath(path).toLowerCase()];
}

String _normalizeArchivePath(String rawPath) {
  var path = rawPath.replaceAll('\\', '/');
  while (path.startsWith('/')) {
    path = path.substring(1);
  }
  return p.posix.normalize(path);
}

String _resolveArchivePath(String baseDir, String rawHref) {
  final decoded = Uri.decodeFull(rawHref.split('#').first);
  if (baseDir == '.' || baseDir.isEmpty) {
    return _normalizeArchivePath(decoded);
  }
  return _normalizeArchivePath(p.posix.join(baseDir, decoded));
}

String? _resolveOpfPath(Map<String, ArchiveFile> files) {
  final container = _findEntry(files, 'META-INF/container.xml');
  if (container != null) {
    try {
      final doc = XmlDocument.parse(_decodeUtf8(container.content as List<int>));
      for (final rootfile in _elementsByLocalName(doc, 'rootfile')) {
        final fullPath = rootfile.getAttribute('full-path');
        if (fullPath != null && fullPath.isNotEmpty) {
          return _normalizeArchivePath(fullPath);
        }
      }
    } catch (_) {
      // Continua para fallback por extensão .opf
    }
  }
  for (final key in files.keys) {
    if (key.endsWith('.opf')) return key;
  }
  return null;
}

bool _isHtmlLike(_ManifestItem item) {
  final media = item.mediaType.toLowerCase();
  final href = item.href.toLowerCase();
  if (item.properties.split(RegExp(r'\s+')).contains('nav')) {
    return false;
  }
  return media.contains('html') ||
      href.endsWith('.xhtml') ||
      href.endsWith('.html') ||
      href.endsWith('.htm');
}

void _collectNavTitles(
  Map<String, ArchiveFile> files,
  _ManifestItem navItem,
  Map<String, String> out,
) {
  final file = _findEntry(files, navItem.href);
  if (file == null) return;
  try {
    final xmlText = _decodeHtmlEntities(
      _decodeUtf8(file.content as List<int>),
      preserveXmlCore: true,
    );
    final doc = XmlDocument.parse(xmlText);
    final navDir = p.posix.dirname(navItem.href);
    for (final link in _elementsByLocalName(doc, 'a')) {
      final href = link.getAttribute('href');
      final text = _collapseWhitespace(link.innerText);
      if (href == null || href.isEmpty || text.isEmpty) continue;
      final resolved = _resolveArchivePath(navDir, href).toLowerCase();
      out.putIfAbsent(resolved, () => text);
    }
  } catch (_) {}
}

void _collectNcxTitles(
  Map<String, ArchiveFile> files,
  _ManifestItem ncxItem,
  Map<String, String> out,
) {
  final file = _findEntry(files, ncxItem.href);
  if (file == null) return;
  try {
    final xmlText = _decodeHtmlEntities(
      _decodeUtf8(file.content as List<int>),
      preserveXmlCore: true,
    );
    final doc = XmlDocument.parse(xmlText);
    final ncxDir = p.posix.dirname(ncxItem.href);
    for (final navPoint in _elementsByLocalName(doc, 'navPoint')) {
      final label = _firstTextByLocalName(navPoint, 'text');
      final content = _elementsByLocalName(navPoint, 'content').firstOrNull;
      final src = content?.getAttribute('src');
      if (label == null || src == null || src.isEmpty) continue;
      final cleanLabel = _collapseWhitespace(label);
      if (cleanLabel.isEmpty) continue;
      final resolved = _resolveArchivePath(ncxDir, src).toLowerCase();
      out.putIfAbsent(resolved, () => cleanLabel);
    }
  } catch (_) {}
}

Iterable<XmlElement> _elementsByLocalName(XmlNode root, String localName) {
  return root.descendants.whereType<XmlElement>().where(
        (el) => el.name.local.toLowerCase() == localName.toLowerCase(),
      );
}

String? _firstTextByLocalName(XmlNode root, String localName) {
  final element = _elementsByLocalName(root, localName).firstOrNull;
  return element?.innerText;
}

class _ExtractedChapterContent {
  const _ExtractedChapterContent({
    required this.blocks,
    this.inferredTitle,
  });

  final List<EpubBlock> blocks;
  final String? inferredTitle;
}

String? _extractImageSourceAttr(XmlElement element) {
  for (final attr in element.attributes) {
    final local = attr.name.local.toLowerCase();
    if (local == 'src' || local == 'href') {
      final val = attr.value.trim();
      if (val.isNotEmpty) return val;
    }
  }
  return null;
}

_ExtractedChapterContent _extractBlocksFromHtml(
  String rawHtml, {
  Map<String, ArchiveFile> files = const <String, ArchiveFile>{},
  String chapterDir = '',
}) {
  final preprocessed = _decodeHtmlEntities(rawHtml, preserveXmlCore: true);
  try {
    final doc = XmlDocument.parse(preprocessed);
    final headTitle = _firstTextByLocalName(doc, 'title');
    final body = _elementsByLocalName(doc, 'body').firstOrNull ?? doc.rootElement;
    final blocks = <EpubBlock>[];
    String? headingTitle;

    void tryAddImageElement(XmlElement imgEl) {
      final rawSrc = _extractImageSourceAttr(imgEl);
      if (rawSrc == null || rawSrc.isEmpty) return;
      final cleanSrc = rawSrc.split('#').first.split('?').first.trim();
      if (cleanSrc.isEmpty || cleanSrc.startsWith('data:')) return;
      final resolved = _resolveArchivePath(chapterDir, cleanSrc);
      final file = _findEntry(files, resolved);
      if (file == null) return;
      final rawBytes = file.content;
      if (rawBytes.isEmpty) return;
      final alt = imgEl.getAttribute('alt')?.trim();
      blocks.add(
        EpubBlock(
          type: EpubBlockType.image,
          imageBytes: Uint8List.fromList(rawBytes),
          imageAlt: (alt != null && alt.isNotEmpty) ? alt : null,
        ),
      );
    }

    void walkBlock(XmlNode node) {
      if (node is! XmlElement) return;
      final tag = node.name.local.toLowerCase();
      if (tag == 'script' || tag == 'style' || tag == 'head') {
        return;
      }

      if (tag == 'img' || tag == 'image') {
        tryAddImageElement(node);
        return;
      }

      if (tag == 'svg') {
        for (final imgEl in _elementsByLocalName(node, 'image')) {
          tryAddImageElement(imgEl);
        }
        return;
      }

      if (tag == 'h1' || tag == 'h2' || tag == 'h3' || tag == 'h4') {
        final runs = _collectInlineRuns(node);
        final text = runs.map((r) => r.text).join().trim();
        if (text.isNotEmpty) {
          headingTitle ??= text;
          blocks.add(
            EpubBlock(
              type: tag == 'h1' ? EpubBlockType.heading1 : EpubBlockType.heading2,
              runs: _trimRuns(runs),
            ),
          );
        }
        return;
      }

      if (tag == 'blockquote') {
        final runs = _collectInlineRuns(node);
        final trimmed = _trimRuns(runs);
        if (trimmed.isNotEmpty) {
          blocks.add(EpubBlock(type: EpubBlockType.quote, runs: trimmed));
        }
        return;
      }

      final hasNestedImages =
          _elementsByLocalName(node, 'img').isNotEmpty ||
          _elementsByLocalName(node, 'image').isNotEmpty;

      if (tag == 'p' || tag == 'li' || tag == 'figcaption') {
        if (hasNestedImages) {
          for (final imgEl in _elementsByLocalName(node, 'img')) {
            tryAddImageElement(imgEl);
          }
          for (final imgEl in _elementsByLocalName(node, 'image')) {
            tryAddImageElement(imgEl);
          }
        }
        final runs = _collectInlineRuns(node);
        final trimmed = _trimRuns(runs);
        if (trimmed.isNotEmpty) {
          blocks.add(EpubBlock(type: EpubBlockType.paragraph, runs: trimmed));
        }
        return;
      }

      final hasBlockChild = node.children.whereType<XmlElement>().any(
            (child) => _isBlockTag(child.name.local.toLowerCase()),
          );

      if ((tag == 'div' || tag == 'section' || tag == 'article') &&
          !hasBlockChild &&
          !hasNestedImages) {
        final runs = _collectInlineRuns(node);
        final trimmed = _trimRuns(runs);
        if (trimmed.isNotEmpty) {
          blocks.add(EpubBlock(type: EpubBlockType.paragraph, runs: trimmed));
        }
        return;
      }

      for (final child in node.children) {
        walkBlock(child);
      }
    }

    for (final child in body.children) {
      walkBlock(child);
    }

    final cleanHeadTitle =
        headTitle != null ? _collapseWhitespace(headTitle) : null;
    final inferred = headingTitle ??
        ((cleanHeadTitle != null && cleanHeadTitle.isNotEmpty)
            ? cleanHeadTitle
            : null);

    return _ExtractedChapterContent(blocks: blocks, inferredTitle: inferred);
  } catch (_) {
    return _fallbackHtmlExtraction(rawHtml);
  }
}

bool _isBlockTag(String tag) {
  return const <String>{
    'p',
    'div',
    'section',
    'article',
    'blockquote',
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
    'ul',
    'ol',
    'li',
    'table',
    'header',
    'footer',
  }.contains(tag);
}

List<EpubTextRun> _collectInlineRuns(
  XmlNode node, {
  bool bold = false,
  bool italic = false,
}) {
  final runs = <EpubTextRun>[];

  void visit(XmlNode current, bool isBold, bool isItalic) {
    if (current is XmlText) {
      final normalized = current.value.replaceAll(RegExp(r'\s+'), ' ');
      if (normalized.isNotEmpty) {
        runs.add(EpubTextRun(normalized, bold: isBold, italic: isItalic));
      }
      return;
    }

    if (current is XmlCDATA) {
      final normalized = current.value.replaceAll(RegExp(r'\s+'), ' ');
      if (normalized.isNotEmpty) {
        runs.add(EpubTextRun(normalized, bold: isBold, italic: isItalic));
      }
      return;
    }

    if (current is! XmlElement) return;
    final tag = current.name.local.toLowerCase();
    if (tag == 'script' || tag == 'style') return;
    if (tag == 'br') {
      runs.add(EpubTextRun('\n', bold: isBold, italic: isItalic));
      return;
    }

    final nextBold = isBold || tag == 'b' || tag == 'strong';
    final nextItalic = isItalic || tag == 'i' || tag == 'em' || tag == 'cite';
    for (final child in current.children) {
      visit(child, nextBold, nextItalic);
    }
  }

  for (final child in node.children) {
    visit(child, bold, italic);
  }
  return runs;
}

List<EpubTextRun> _trimRuns(List<EpubTextRun> runs) {
  if (runs.isEmpty) return const <EpubTextRun>[];
  final merged = <EpubTextRun>[];
  for (final run in runs) {
    if (run.text.isEmpty) continue;
    if (merged.isNotEmpty &&
        merged.last.bold == run.bold &&
        merged.last.italic == run.italic) {
      final prev = merged.removeLast();
      merged.add(
        EpubTextRun(
          '${prev.text}${run.text}',
          bold: prev.bold,
          italic: prev.italic,
        ),
      );
    } else {
      merged.add(run);
    }
  }

  if (merged.isNotEmpty) {
    final first = merged.first;
    merged[0] = EpubTextRun(
      first.text.trimLeft(),
      bold: first.bold,
      italic: first.italic,
    );
  }
  if (merged.isNotEmpty) {
    final last = merged.last;
    merged[merged.length - 1] = EpubTextRun(
      last.text.trimRight(),
      bold: last.bold,
      italic: last.italic,
    );
  }

  return merged.where((run) => run.text.isNotEmpty).toList(growable: false);
}

_ExtractedChapterContent _fallbackHtmlExtraction(String rawHtml) {
  var text = rawHtml
      .replaceAll(RegExp(r'<script[^>]*>[\s\S]*?</script>', caseSensitive: false), '')
      .replaceAll(RegExp(r'<style[^>]*>[\s\S]*?</style>', caseSensitive: false), '')
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'</(p|div|h[1-6]|li|blockquote)>', caseSensitive: false), '\n\n')
      .replaceAll(RegExp(r'<[^>]+>'), ' ');

  text = _decodeHtmlEntities(text, preserveXmlCore: false);
  final paragraphs = text
      .split(RegExp(r'\n\s*\n+'))
      .map(_collapseWhitespace)
      .where((p) => p.isNotEmpty)
      .toList(growable: false);

  final blocks = paragraphs
      .map(
        (paragraph) => EpubBlock(
          type: EpubBlockType.paragraph,
          runs: <EpubTextRun>[EpubTextRun(paragraph)],
        ),
      )
      .toList(growable: false);

  return _ExtractedChapterContent(blocks: blocks);
}

const Map<String, String> _htmlNamedEntities = <String, String>{
  'nbsp': '\u00A0',
  'iexcl': '¡',
  'cent': '¢',
  'pound': '£',
  'curren': '¤',
  'yen': '¥',
  'brvbar': '¦',
  'sect': '§',
  'uml': '¨',
  'copy': '©',
  'ordf': 'ª',
  'laquo': '«',
  'not': '¬',
  'shy': '',
  'reg': '®',
  'macr': '¯',
  'deg': '°',
  'plusmn': '±',
  'sup2': '²',
  'sup3': '³',
  'acute': '´',
  'micro': 'µ',
  'para': '¶',
  'middot': '·',
  'cedil': '¸',
  'sup1': '¹',
  'ordm': 'º',
  'raquo': '»',
  'frac14': '¼',
  'frac12': '½',
  'frac34': '¾',
  'iquest': '¿',
  'Agrave': 'À',
  'Aacute': 'Á',
  'Acirc': 'Â',
  'Atilde': 'Ã',
  'Auml': 'Ä',
  'Aring': 'Å',
  'AElig': 'Æ',
  'Ccedil': 'Ç',
  'Egrave': 'È',
  'Eacute': 'É',
  'Ecirc': 'Ê',
  'Euml': 'Ë',
  'Igrave': 'Ì',
  'Iacute': 'Í',
  'Icirc': 'Î',
  'Iuml': 'Ï',
  'ETH': 'Ð',
  'Ntilde': 'Ñ',
  'Ograve': 'Ò',
  'Oacute': 'Ó',
  'Ocirc': 'Ô',
  'Otilde': 'Õ',
  'Ouml': 'Ö',
  'times': '×',
  'Oslash': 'Ø',
  'Ugrave': 'Ù',
  'Uacute': 'Ú',
  'Ucirc': 'Û',
  'Uuml': 'Ü',
  'Yacute': 'Ý',
  'THORN': 'Þ',
  'szlig': 'ß',
  'agrave': 'à',
  'aacute': 'á',
  'acirc': 'â',
  'atilde': 'ã',
  'auml': 'ä',
  'aring': 'å',
  'aelig': 'æ',
  'ccedil': 'ç',
  'egrave': 'è',
  'eacute': 'é',
  'ecirc': 'ê',
  'euml': 'ë',
  'igrave': 'ì',
  'iacute': 'í',
  'icirc': 'î',
  'iuml': 'ï',
  'eth': 'ð',
  'ntilde': 'ñ',
  'ograve': 'ò',
  'oacute': 'ó',
  'ocirc': 'ô',
  'otilde': 'õ',
  'ouml': 'ö',
  'divide': '÷',
  'oslash': 'ø',
  'ugrave': 'ù',
  'uacute': 'ú',
  'ucirc': 'û',
  'uuml': 'ü',
  'yacute': 'ý',
  'thorn': 'þ',
  'yuml': 'ÿ',
  'OElig': 'Œ',
  'oelig': 'œ',
  'Scaron': 'Š',
  'scaron': 'š',
  'Yuml': 'Ÿ',
  'circ': 'ˆ',
  'tilde': '˜',
  'ensp': ' ',
  'emsp': ' ',
  'thinsp': ' ',
  'ndash': '–',
  'mdash': '—',
  'lsquo': '‘',
  'rsquo': '’',
  'sbquo': '‚',
  'ldquo': '“',
  'rdquo': '”',
  'bdquo': '„',
  'dagger': '†',
  'Dagger': '‡',
  'bull': '•',
  'hellip': '…',
  'permil': '‰',
  'prime': '′',
  'Prime': '″',
  'lsaquo': '‹',
  'rsaquo': '›',
  'euro': '€',
  'trade': '™',
};

String _decodeHtmlEntities(String input, {required bool preserveXmlCore}) {
  if (!input.contains('&')) return input;
  return input.replaceAllMapped(
    RegExp(r'&(#x[0-9a-fA-F]+|#[0-9]+|[a-zA-Z][a-zA-Z0-9]+);'),
    (match) {
      final token = match.group(1)!;
      if (token.startsWith('#x') || token.startsWith('#X')) {
        final code = int.tryParse(token.substring(2), radix: 16);
        if (code == null || code <= 0) return match.group(0)!;
        if (preserveXmlCore && _isXmlCoreCode(code)) {
          return match.group(0)!;
        }
        return String.fromCharCode(code);
      }
      if (token.startsWith('#')) {
        final code = int.tryParse(token.substring(1));
        if (code == null || code <= 0) return match.group(0)!;
        if (preserveXmlCore && _isXmlCoreCode(code)) {
          return match.group(0)!;
        }
        return String.fromCharCode(code);
      }
      if (token == 'amp' ||
          token == 'lt' ||
          token == 'gt' ||
          token == 'quot' ||
          token == 'apos') {
        if (preserveXmlCore) return match.group(0)!;
        return switch (token) {
          'amp' => '&',
          'lt' => '<',
          'gt' => '>',
          'quot' => '"',
          'apos' => "'",
          _ => match.group(0)!,
        };
      }
      return _htmlNamedEntities[token] ?? match.group(0)!;
    },
  );
}

bool _isXmlCoreCode(int code) {
  return code == 34 || code == 38 || code == 39 || code == 60 || code == 62;
}

String _collapseWhitespace(String input) {
  return input.replaceAll(RegExp(r'\s+'), ' ').trim();
}

String _decodeUtf8(List<int> bytes) {
  return utf8.decode(bytes, allowMalformed: true);
}
