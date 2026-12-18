import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:pixelreader/app.dart';
import 'package:pixelreader/controllers/library_controller.dart';
import 'package:pixelreader/controllers/settings_controller.dart';
import 'package:pixelreader/core/database/app_database.dart';
import 'package:pixelreader/core/services/app_update_service.dart';
import 'package:pixelreader/core/services/book_metadata_service.dart';
import 'package:pixelreader/core/services/dictionary_service.dart';
import 'package:pixelreader/core/services/edge_tts_client.dart';
import 'package:pixelreader/core/services/epub_parser.dart';
import 'package:pixelreader/core/services/file_fingerprint.dart';
import 'package:pixelreader/core/services/google_drive_service.dart';
import 'package:pixelreader/core/services/piper_voice_manager.dart';
import 'package:pixelreader/core/services/quotes_export_service.dart';
import 'package:pixelreader/core/services/saf_storage_service.dart';
import 'package:pixelreader/core/services/settings_service.dart';
import 'package:pixelreader/core/services/translation_service.dart';
import 'package:pixelreader/core/services/tts_service.dart';
import 'package:pixelreader/core/services/tts_text_chunker.dart';
import 'package:pixelreader/core/theme/app_theme.dart';
import 'package:pixelreader/features/library/book_details_screen.dart';
import 'package:pixelreader/features/reader/epub_paginator.dart';
import 'package:pixelreader/features/reader/epub_reader_screen.dart';
import 'package:pixelreader/features/reader/jump_history.dart';
import 'package:pixelreader/features/reader/pdf_reflow_formatter.dart';
import 'package:pixelreader/features/reader/reader_screen.dart';
import 'package:pixelreader/features/reader/widgets/reader_annotations_sheet.dart';
import 'package:pixelreader/features/reader/widgets/reader_orientation_sheet.dart';
import 'package:pixelreader/features/update/app_update_dialog.dart';
import 'package:pixelreader/models/book.dart';
import 'package:pixelreader/models/drive_item.dart';
import 'package:pixelreader/models/reader_typography.dart';
import 'package:pixelreader/models/reading_annotation.dart';
import 'package:pixelreader/models/shelf.dart';
import 'package:pixelreader/models/wishlist_item.dart';

class _MemoryLibraryController extends LibraryController {
  _MemoryLibraryController({required super.settings});

  int? lastSavedPage;
  int? lastSavedPageCount;
  double? lastSavedChapterProgress;
  String? lastClearedMetadataPath;

  @override
  Future<void> updateReadingProgress({
    required String path,
    required int currentPage,
    required int pageCount,
    double chapterProgress = 0.0,
  }) async {
    lastSavedPage = currentPage;
    lastSavedPageCount = pageCount;
    lastSavedChapterProgress = chapterProgress;
  }

  @override
  Future<void> updateBookMetadata({
    required String path,
    required String title,
    String? author,
    String? synopsis,
    String? genre,
    String? series,
    double? seriesIndex,
    bool clearSeries = false,
    int? publishedYear,
    double? rating,
    int? ratingsCount,
    String? coverUrl,
  }) async {}

  @override
  Future<void> clearBookMetadata({
    required String path,
    required String defaultTitle,
  }) async {
    lastClearedMetadataPath = path;
  }
}

class _FakeShelfDatabase implements AppDatabase {
  final List<({int shelfId, List<String> paths})> reorders =
      <({int shelfId, List<String> paths})>[];
  List<Book> books = const <Book>[];
  List<Shelf> shelves = const <Shelf>[];
  Map<int, List<String>> memberships = <int, List<String>>{};

  @override
  Future<List<Book>> getAllBooks() async => books;

  @override
  Future<List<Shelf>> getAllShelves() async => shelves;

  @override
  Future<Map<int, List<String>>> getAllShelfMemberships() async => memberships;

  @override
  Future<List<WishlistItem>> getAllWishlistItems() async =>
      const <WishlistItem>[];

  @override
  Future<List<WishlistFolder>> getAllWishlistFolders() async =>
      const <WishlistFolder>[];

  @override
  Future<Map<int, Set<int>>> getAllWishlistFolderMemberships() async =>
      <int, Set<int>>{};

  @override
  Future<void> reorderShelfBooks({
    required int shelfId,
    required List<String> orderedBookPaths,
  }) async {
    reorders.add((
      shelfId: shelfId,
      paths: List<String>.from(orderedBookPaths),
    ));
  }

  bool? lastSavedIsRead;
  int? lastSavedFinishedAt;

  @override
  Future<void> updateReadingProgress({
    required String path,
    required int currentPage,
    required int pageCount,
    required int lastReadAt,
    double chapterProgress = 0.0,
    bool? isRead,
    int? finishedAt,
  }) async {
    lastSavedIsRead = isRead;
    lastSavedFinishedAt = finishedAt;
  }

  @override
  Future<void> setBookReadStatus({
    required String path,
    required bool isRead,
    int? finishedAt,
  }) async {
    lastSavedIsRead = isRead;
    lastSavedFinishedAt = finishedAt;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('Book model', () {
    test('calculates reading progress and formatted size accurately', () {
      const book = Book(
        path: '/storage/emulated/0/Livros/Clean_Code.pdf',
        title: 'Clean Code',
        folderPath: '/storage/emulated/0/Livros',
        fileSize: 2048 * 1024,
        modifiedAt: 1700000000000,
        pageCount: 101,
        currentPage: 51,
        lastReadAt: 1700000001000,
      );

      expect(book.progress, closeTo(0.5, 0.001));
      expect(book.progressPercent, 50);
      expect(book.folderName, 'Livros');
      expect(book.formattedSize, '2.0 MB');
      expect(book.hasStarted, isTrue);
    });

    test('serializes to and from SQLite map', () {
      const original = Book(
        id: 7,
        path: '/storage/emulated/0/Docs/Manual.pdf',
        title: 'Manual',
        folderPath: '/storage/emulated/0/Docs',
        fileSize: 512000,
        modifiedAt: 1700000000000,
        pageCount: 40,
        currentPage: 12,
        chapterProgress: 0.45,
        lastReadAt: 1700000050000,
        coverPath: '/tmp/cover.png',
        customCoverPath: '/tmp/custom_cover.jpg',
        author: 'Rick Riordan',
        synopsis: 'Uma aventura mitológica.',
        genre: 'Fantasia, Mitologia',
        publishedYear: 2005,
        rating: 4.8,
        ratingsCount: 320,
        isFavorite: true,
      );

      final restored = Book.fromMap(original.toMap());
      expect(restored.id, original.id);
      expect(restored.path, original.path);
      expect(restored.title, original.title);
      expect(restored.pageCount, original.pageCount);
      expect(restored.currentPage, original.currentPage);
      expect(restored.chapterProgress, closeTo(0.45, 0.001));
      expect(restored.coverPath, original.coverPath);
      expect(restored.customCoverPath, original.customCoverPath);
      expect(restored.effectiveCoverPath, '/tmp/custom_cover.jpg');
      expect(restored.author, 'Rick Riordan');
      expect(restored.synopsis, 'Uma aventura mitológica.');
      expect(restored.genre, 'Fantasia, Mitologia');
      expect(restored.publishedYear, 2005);
      expect(restored.rating, closeTo(4.8, 0.001));
      expect(restored.ratingsCount, 320);
      expect(restored.isFavorite, isTrue);
      expect(restored.hasCustomMetadata, isTrue);

      final cleared = restored.copyWith(title: 'Manual', clearMetadata: true);
      expect(cleared.hasCustomMetadata, isFalse);
      expect(cleared.author, isNull);
      expect(cleared.genre, isNull);
      expect(cleared.customCoverPath, isNull);
    });

    test('Shelf serializes to and from SQLite map', () {
      const shelf = Shelf(
        id: 3,
        name: 'Fantasia',
        createdAt: 1700000000000,
        coverPath: '/tmp/shelf_cover.jpg',
      );
      final restored = Shelf.fromMap(shelf.toMap());
      expect(restored.id, 3);
      expect(restored.name, 'Fantasia');
      expect(restored.createdAt, 1700000000000);
      expect(restored.coverPath, '/tmp/shelf_cover.jpg');
      expect(restored.copyWith(clearCoverPath: true).coverPath, isNull);
    });

    test('WishlistItem and WishlistFolder serialize to and from SQLite map', () {
      const item = WishlistItem(
        id: 11,
        title: 'A Guerra dos Furacões',
        author: 'Thea Guanzon',
        synopsis: 'Fantasia épica.',
        genre: 'Fantasia, Romance',
        publishedYear: 2024,
        rating: 4.8,
        ratingsCount: 150,
        coverUrl: 'https://example.com/cover.jpg',
        localCoverPath: '/tmp/wishlist_11.jpg',
        source: 'Apple Books',
        isFavorite: true,
        addedAt: 1700000000000,
      );
      final restoredItem = WishlistItem.fromMap(item.toMap());
      expect(restoredItem.id, 11);
      expect(restoredItem.title, 'A Guerra dos Furacões');
      expect(restoredItem.genre, 'Fantasia, Romance');
      expect(restoredItem.localCoverPath, '/tmp/wishlist_11.jpg');
      expect(restoredItem.copyWith(clearLocalCoverPath: true).localCoverPath, isNull);
      expect(restoredItem.isFavorite, isTrue);

      const folder = WishlistFolder(
        id: 2,
        name: 'Próximas compras',
        createdAt: 1700000000000,
        coverPath: '/tmp/wishlist_folder.jpg',
      );
      final restoredFolder = WishlistFolder.fromMap(folder.toMap());
      expect(restoredFolder.id, 2);
      expect(restoredFolder.name, 'Próximas compras');
      expect(restoredFolder.coverPath, '/tmp/wishlist_folder.jpg');
      expect(restoredFolder.copyWith(clearCoverPath: true).coverPath, isNull);
    });

    test('SettingsController persists shelvesGridView preference', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final service = await SettingsService.create();
      final controller = SettingsController(service);
      expect(controller.shelvesGridView, isFalse);

      await controller.setShelvesGridView(true);
      expect(controller.shelvesGridView, isTrue);
      expect(service.getShelvesGridView(), isTrue);

      await controller.setAppThemeStyle(AppThemeStyle.day);
      expect(controller.appThemeStyle, AppThemeStyle.day);
      expect(controller.appThemeMode, ThemeMode.light);
      expect(service.getAppThemeStyle(), AppThemeStyle.day);
      expect(AppThemeStyle.fromKey('light'), AppThemeStyle.paper);
    });
  });

  group('ReadingTheme', () {
    test('resolves known keys and falls back to day', () {
      expect(ReadingTheme.fromKey('sepia'), ReadingTheme.sepia);
      expect(ReadingTheme.fromKey('night'), ReadingTheme.night);
      expect(ReadingTheme.fromKey('console'), ReadingTheme.console);
      expect(ReadingTheme.fromKey('unknown'), ReadingTheme.day);
    });
  });

  group('JumpHistory', () {
    test('records non-adjacent jumps, avoids consecutive duplicates and caps size', () {
      final history = JumpHistory(maxEntries: 3);

      // Salto adjacente não deve ser registrado
      history.recordJump(fromPage: 5, toPage: 6);
      expect(history.isEmpty, isTrue);

      // Salto real deve ser empilhado
      history.recordJump(fromPage: 5, toPage: 42);
      expect(history.lastPage, 5);

      // Origem repetida consecutivamente é ignorada
      history.recordJump(fromPage: 5, toPage: 80);
      expect(history.length, 1);

      // Limite máximo descarta o item mais antigo
      history.recordJump(fromPage: 12, toPage: 90);
      history.recordJump(fromPage: 20, toPage: 110);
      history.recordJump(fromPage: 35, toPage: 140);
      expect(history.length, 3);
      expect(history.pop(), 35);
      expect(history.pop(), 20);
      expect(history.pop(), 12);
      expect(history.pop(), isNull);
    });
  });

  testWidgets('PixelReaderApp renders main navigation shell', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final settingsService = await SettingsService.create();
    final settingsController = SettingsController(settingsService);
    final libraryController = LibraryController(settings: settingsController);

    await tester.pumpWidget(
      PixelReaderApp(
        settingsController: settingsController,
        libraryController: libraryController,
      ),
    );

    expect(find.text('Lendo agora'), findsOneWidget);
    expect(find.text('Início'), findsOneWidget);
    expect(find.text('Biblioteca'), findsOneWidget);
    expect(find.text('Quero ler'), findsOneWidget);
    expect(find.text('Perfil'), findsOneWidget);

    await tester.tap(find.text('Biblioteca'));
    await tester.pump();
    expect(find.text('Livros'), findsAtLeastNWidgets(1));
    expect(find.text('Prateleiras'), findsOneWidget);

    await tester.tap(find.text('Quero ler'));
    await tester.pump();
    expect(find.text('Lista de desejos'), findsOneWidget);
    expect(find.text('Pastas'), findsOneWidget);

    await tester.tap(find.text('Perfil'));
    await tester.pump();
    expect(find.text('Pastas de leitura'), findsOneWidget);
    expect(find.text('Aparência da interface'), findsOneWidget);
  });

  testWidgets('ReaderScreen initializes without throwing before viewer is ready', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final settingsService = await SettingsService.create();
    final settingsController = SettingsController(settingsService);
    final libraryController = LibraryController(settings: settingsController);

    const sampleBook = Book(
      path: '/tmp/nonexistent_sample.pdf',
      title: 'Livro de Teste',
      folderPath: '/tmp',
      fileSize: 1024,
      modifiedAt: 1700000000000,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ReaderScreen(
          book: sampleBook,
          settingsController: settingsController,
          libraryController: libraryController,
        ),
      ),
    );

    expect(find.text('Livro de Teste'), findsOneWidget);
    expect(find.text('Abrindo documento...'), findsOneWidget);
  });

  testWidgets('ReaderScreen pushes and pops cleanly without locked-tree errors', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final settingsService = await SettingsService.create();
    final settingsController = SettingsController(settingsService);
    final libraryController = LibraryController(settings: settingsController);

    const sampleBook = Book(
      path: '/tmp/nonexistent_nav.pdf',
      title: 'Livro Navegacao',
      folderPath: '/tmp',
      fileSize: 2048,
      modifiedAt: 1700000000000,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: AnimatedBuilder(
          animation: libraryController,
          builder: (context, _) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () {
                  Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (_) => ReaderScreen(
                        book: sampleBook,
                        settingsController: settingsController,
                        libraryController: libraryController,
                      ),
                    ),
                  );
                },
                child: const Text('Abrir'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Livro Navegacao'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Abrir'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ReaderScreen switches reading themes without unmounting PdfViewer', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final settingsService = await SettingsService.create();
    final settingsController = SettingsController(settingsService);
    final libraryController = LibraryController(settings: settingsController);

    const sampleBook = Book(
      path: '/tmp/nonexistent_theme.pdf',
      title: 'Livro Temas',
      folderPath: '/tmp',
      fileSize: 2048,
      modifiedAt: 1700000000000,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ReaderScreen(
          book: sampleBook,
          settingsController: settingsController,
          libraryController: libraryController,
        ),
      ),
    );

    for (final label in <String>['Sépia', 'Noite', 'Console', 'Dia']) {
      await tester.tap(find.text(label));
      await tester.pump();
    }

    expect(find.text('Livro Temas'), findsOneWidget);
    expect(settingsController.readingTheme, ReadingTheme.day);
    expect(tester.takeException(), isNull);
  });

  group('Hybrid EPUB and PDF Reflow', () {
    test('Book detects pdf and epub formats accurately', () {
      const pdfBook = Book(
        path: '/livros/manual.PDF',
        title: 'Manual',
        folderPath: '/livros',
        fileSize: 100,
        modifiedAt: 0,
      );
      const epubBook = Book(
        path: '/livros/romance.epub',
        title: 'Romance',
        folderPath: '/livros',
        fileSize: 100,
        modifiedAt: 0,
      );

      expect(pdfBook.format, BookFormat.pdf);
      expect(pdfBook.formatLabel, 'PDF');
      expect(epubBook.format, BookFormat.epub);
      expect(epubBook.formatLabel, 'EPUB');
    });

    test('formatPdfTextForReflow dehyphenates and merges lines cleanly', () {
      const raw = 'Era uma noite fria e desprop-\nositada na cidade.\n'
          'Ninguém imaginava o que viria.\n\n'
          'Segundo parágrafo curto.';
      final paragraphs = formatPdfTextForReflow(raw);

      expect(paragraphs.length, 2);
      expect(
        paragraphs[0],
        'Era uma noite fria e despropositada na cidade. Ninguém imaginava o que viria.',
      );
      expect(paragraphs[1], 'Segundo parágrafo curto.');

      const ligatureRaw =
          'a\uFB01nal, con\uFB01rma\u00E7\u00E3o, re\uFB02etem, pro\uFB01ssional, '
          'o\uFB00line, o\uFB03ce, ba\uFB04e';
      expect(
        formatPdfTextForReflow(ligatureRaw).single,
        'afinal, confirmação, refletem, profissional, offline, office, baffle',
      );
    });

    test('ReaderTypographySettings copyWith updates targeted fields', () async {
      const defaults = ReaderTypographySettings.defaults;
      final updated = defaults.copyWith(
        fontFamily: ReaderFontFamily.sans,
        fontSize: 22,
        justified: false,
        pageTurnAnimation: true,
      );

      expect(defaults.pageTurnAnimation, isFalse);
      expect(updated.fontFamily, ReaderFontFamily.sans);
      expect(updated.fontSize, 22);
      expect(updated.justified, isFalse);
      expect(updated.pageTurnAnimation, isTrue);
      expect(updated.lineHeight, defaults.lineHeight);
      expect(ReaderFontFamily.fromKey('literaria'), ReaderFontFamily.literaria);
      expect(ReaderFontFamily.fromKey('classica'), ReaderFontFamily.classica);
      expect(ReaderFontFamily.fromKey('slab'), ReaderFontFamily.slab);
      expect(ReaderFontFamily.fromKey('lato'), ReaderFontFamily.lato);

      SharedPreferences.setMockInitialValues(<String, Object>{});
      final settingsService = await SettingsService.create();
      final controller = SettingsController(settingsService);
      await controller.updateTypography(updated);
      expect(settingsService.getReaderTypography().pageTurnAnimation, isTrue);
    });

    test('EpubParser parses minimal EPUB archive with chapters and italics', () {
      final archive = Archive();

      void addText(String path, String content) {
        final bytes = utf8.encode(content);
        archive.addFile(ArchiveFile(path, bytes.length, bytes));
      }

      addText(
        'META-INF/container.xml',
        '''<?xml version="1.0"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>''',
      );

      addText(
        'OEBPS/content.opf',
        '''<?xml version="1.0" encoding="utf-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="2.0">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:title>O Mistério do Vale</dc:title>
    <dc:creator>Autor Teste</dc:creator>
  </metadata>
  <manifest>
    <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
    <item id="ch1" href="ch1.xhtml" media-type="application/xhtml+xml"/>
  </manifest>
  <spine toc="ncx">
    <itemref idref="ch1"/>
  </spine>
</package>''',
      );

      addText(
        'OEBPS/toc.ncx',
        '''<?xml version="1.0" encoding="utf-8"?>
<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">
  <navMap>
    <navPoint id="n1" playOrder="1">
      <navLabel><text>Capítulo 1: A Chegada</text></navLabel>
      <content src="ch1.xhtml"/>
    </navPoint>
  </navMap>
</ncx>''',
      );

      addText(
        'OEBPS/ch1.xhtml',
        '''<?xml version="1.0" encoding="utf-8"?>
<html xmlns="http://www.w3.org/1999/xhtml">
  <body>
    <h1>Cap&iacute;tulo Um</h1>
    <p>Eram as &uacute;ltimas pessoas que n&atilde;o faziam perfura&ccedil;&otilde;es, com <em>&#234;nfase</em> e aten&#xE7;&atilde;o.</p>
  </body>
</html>''',
      );

      final epubBytes = Uint8List.fromList(ZipEncoder().encode(archive));
      final parsed = EpubParser.parseBytes(epubBytes);

      expect(parsed.title, 'O Mistério do Vale');
      expect(parsed.author, 'Autor Teste');
      expect(parsed.chapters.length, 1);
      expect(parsed.chapters.first.title, 'Capítulo 1: A Chegada');
      expect(parsed.chapters.first.blocks.length, 2);
      expect(parsed.chapters.first.blocks[0].plainText, 'Capítulo Um');
      expect(parsed.chapters.first.blocks[1].runs.any((r) => r.italic), isTrue);
      expect(
        parsed.chapters.first.blocks[1].plainText,
        'Eram as últimas pessoas que não faziam perfurações, com ênfase e atenção.',
      );
    });

    test('EpubPaginator splits long chapter into pages without losing text', () {
      final longSentence = List<String>.filled(
        40,
        'palavra longa para testar paginação horizontal',
      ).join(' ');

      final chapter = EpubChapter(
        index: 0,
        title: 'Capítulo Longo',
        blocks: <EpubBlock>[
          const EpubBlock(
            type: EpubBlockType.heading1,
            runs: <EpubTextRun>[EpubTextRun('Capítulo Longo')],
          ),
          EpubBlock(
            type: EpubBlockType.paragraph,
            runs: <EpubTextRun>[
              EpubTextRun(longSentence),
              const EpubTextRun(' trecho em itálico.', italic: true),
            ],
          ),
        ],
      );

      final pages = EpubPaginator.paginateChapter(
        chapter,
        maxWidth: 300,
        maxHeight: 280,
        typography: ReaderTypographySettings.defaults,
        textScaler: const TextScaler.linear(1.25),
      );

      expect(pages.length, greaterThan(1));
      final combined = pages
          .expand((page) => page.blocks)
          .map((block) => block.plainText)
          .join(' ');
      expect(combined, contains('Capítulo Longo'));
      expect(combined, contains('trecho em itálico.'));
      expect(
        pages.last.blocks.any((b) => b.runs.any((r) => r.italic)),
        isTrue,
      );
    });

    testWidgets('EpubReaderScreen toggles controls on center tap and swipes pages', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final settingsService = await SettingsService.create();
      final settingsController = SettingsController(settingsService);
      final libraryController = _MemoryLibraryController(
        settings: settingsController,
      );

      final longParagraph = List<String>.filled(
        70,
        'Texto corrido de exemplo para gerar múltiplas páginas horizontais.',
      ).join(' ');

      final bookData = EpubBookData(
        title: 'Livro Teste Paginado',
        author: 'Autor',
        chapters: <EpubChapter>[
          EpubChapter(
            index: 0,
            title: 'Cap 1',
            blocks: <EpubBlock>[
              EpubBlock(
                type: EpubBlockType.paragraph,
                runs: <EpubTextRun>[EpubTextRun(longParagraph)],
              ),
            ],
          ),
        ],
      );

      const sampleBook = Book(
        path: '/tmp/sample_paged.epub',
        title: 'Livro Teste Paginado',
        folderPath: '/tmp',
        fileSize: 1024,
        modifiedAt: 1700000000000,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(useMaterial3: true),
          home: EpubReaderScreen(
            book: sampleBook,
            settingsController: settingsController,
            libraryController: libraryController,
            initialBookData: bookData,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Barras visíveis inicialmente
      expect(find.text('Capítulo 1 de 1'), findsOneWidget);

      // Toque no centro oculta barras e exibe rodapé discreto
      await tester.tap(find.byType(PageView));
      await tester.pumpAndSettle();
      expect(find.text('Capítulo 1 de 1'), findsNothing);
      expect(find.textContaining('Cap. 1/1 • Pág. 1/'), findsOneWidget);

      // Desliza para a esquerda (> 50% da largura de 800px) para avançar para a página 2
      await tester.drag(find.byType(PageView), const Offset(-500, 0));
      await tester.pumpAndSettle();
      expect(find.textContaining('Cap. 1/1 • Pág. 2/'), findsOneWidget);

      // Toque no centro exibe barras novamente
      await tester.tap(find.byType(PageView));
      await tester.pumpAndSettle();
      expect(find.text('Capítulo 1 de 1'), findsOneWidget);

      // Aguarda debounce e confirma que salvou chapterProgress > 0
      await tester.pump(const Duration(milliseconds: 450));
      expect(libraryController.lastSavedChapterProgress, isNotNull);
      expect(libraryController.lastSavedChapterProgress!, greaterThan(0.0));
    });

    testWidgets('EpubReaderScreen resumes exact page inside chapter from chapterProgress', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final settingsService = await SettingsService.create();
      final settingsController = SettingsController(settingsService);
      final libraryController = _MemoryLibraryController(
        settings: settingsController,
      );

      final longParagraph = List<String>.filled(
        90,
        'Parágrafo longo para gerar várias páginas e retomar exatamente onde parou.',
      ).join(' ');

      final bookData = EpubBookData(
        title: 'Livro Retomada',
        author: 'Autor',
        chapters: <EpubChapter>[
          EpubChapter(
            index: 0,
            title: 'Cap 1',
            blocks: <EpubBlock>[
              EpubBlock(
                type: EpubBlockType.paragraph,
                runs: <EpubTextRun>[EpubTextRun(longParagraph)],
              ),
            ],
          ),
        ],
      );

      const resumedBook = Book(
        path: '/tmp/resumed_book.epub',
        title: 'Livro Retomada',
        folderPath: '/tmp',
        fileSize: 2048,
        modifiedAt: 1700000000000,
        currentPage: 1,
        pageCount: 1,
        chapterProgress: 0.6,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(useMaterial3: true),
          home: EpubReaderScreen(
            book: resumedBook,
            settingsController: settingsController,
            libraryController: libraryController,
            initialBookData: bookData,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Oculta as barras para conferir o indicador de página exata no rodapé
      await tester.tap(find.byType(PageView));
      await tester.pumpAndSettle();
      expect(find.textContaining('Cap. 1/1 • Pág. 1/'), findsNothing);
      expect(find.textContaining('Cap. 1/1 • Pág.'), findsOneWidget);
    });

    test('EpubPaginator handles massive single TOC block with newlines quickly', () {
      final tocText = List<String>.generate(
        300,
        (i) => 'Capítulo ${i + 1}: O Mistério da Página ${i + 10}',
      ).join('\n');
      final chapter = EpubChapter(
        index: 0,
        title: 'Sumário',
        blocks: <EpubBlock>[
          EpubBlock(
            type: EpubBlockType.paragraph,
            runs: <EpubTextRun>[EpubTextRun(tocText)],
          ),
        ],
      );

      final pages = EpubPaginator.paginateChapter(
        chapter,
        maxWidth: 320,
        maxHeight: 520,
        typography: ReaderTypographySettings.defaults,
      );

      expect(pages.length, greaterThan(5));
      expect(pages.expand((p) => p.blocks).map((b) => b.plainText).join('\n'), contains('Capítulo 300'));
    });

    testWidgets('EpubReaderScreen transitions smoothly on rapid swipes and corner taps across chapters', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final settingsService = await SettingsService.create();
      final settingsController = SettingsController(settingsService);
      final libraryController = _MemoryLibraryController(
        settings: settingsController,
      );

      final longSumario = List<String>.generate(
        26,
        (i) => 'Item do Sumário Número ${i + 1} com título longo',
      ).join('\n');

      final bookData = EpubBookData(
        title: 'Saga Teste',
        author: 'Autor',
        chapters: <EpubChapter>[
          EpubChapter(
            index: 0,
            title: 'Sumário',
            blocks: <EpubBlock>[
              EpubBlock(
                type: EpubBlockType.paragraph,
                runs: <EpubTextRun>[EpubTextRun(longSumario)],
              ),
            ],
          ),
          const EpubChapter(
            index: 1,
            title: 'Capítulo 1',
            blocks: <EpubBlock>[
              EpubBlock(
                type: EpubBlockType.paragraph,
                runs: <EpubTextRun>[EpubTextRun('Texto curto do capítulo 1.')],
              ),
            ],
          ),
        ],
      );

      const epubBook = Book(
        path: '/tmp/saga_teste.epub',
        title: 'Saga Teste',
        folderPath: '/tmp',
        fileSize: 4096,
        modifiedAt: 1700000000000,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(useMaterial3: true),
          home: EpubReaderScreen(
            book: epubBook,
            settingsController: settingsController,
            libraryController: libraryController,
            initialBookData: bookData,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Capítulo 1 de 2'), findsOneWidget);

      // Avança até o capítulo 2 via toques no canto e deslize horizontal
      final size = tester.getSize(find.byType(PageView));
      for (var i = 0; i < 6; i++) {
        if (find.text('Capítulo 2 de 2').evaluate().isNotEmpty) break;
        await tester.tapAt(Offset(size.width * 0.90, size.height * 0.50));
        await tester.pumpAndSettle();
      }

      expect(find.text('Capítulo 2 de 2'), findsOneWidget);
      expect(find.textContaining('Texto curto do capítulo 1.'), findsOneWidget);

      // Toca rapidamente no canto esquerdo para voltar ao capítulo 1 sem travar
      for (var i = 0; i < 3; i++) {
        await tester.tapAt(Offset(size.width * 0.10, size.height * 0.50));
        await tester.pump(const Duration(milliseconds: 80));
      }
      await tester.pumpAndSettle();
      expect(find.text('Capítulo 1 de 2'), findsOneWidget);
    });

    testWidgets('EpubReaderScreen keeps exact same pagination when system insets shrink on menu hide', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final settingsService = await SettingsService.create();
      final settingsController = SettingsController(settingsService);
      final libraryController = _MemoryLibraryController(
        settings: settingsController,
      );

      final paragraphs = List<String>.generate(
        24,
        (i) => 'Parágrafo ${i + 1}: texto de referência para manter o corte exato entre páginas mesmo ao ocultar os menus.',
      );

      final bookData = EpubBookData(
        title: 'Livro Estável',
        author: 'Autor',
        chapters: <EpubChapter>[
          EpubChapter(
            index: 0,
            title: 'Cap 1',
            blocks: paragraphs
                .map(
                  (p) => EpubBlock(
                    type: EpubBlockType.paragraph,
                    runs: <EpubTextRun>[EpubTextRun(p)],
                  ),
                )
                .toList(growable: false),
          ),
        ],
      );

      const stableBook = Book(
        path: '/tmp/stable_insets.epub',
        title: 'Livro Estável',
        folderPath: '/tmp',
        fileSize: 2048,
        modifiedAt: 1700000000000,
      );

      tester.view.padding = const FakeViewPadding(top: 36, bottom: 48);
      tester.view.viewPadding = const FakeViewPadding(top: 36, bottom: 48);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewPadding);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(useMaterial3: true),
          home: EpubReaderScreen(
            book: stableBook,
            settingsController: settingsController,
            libraryController: libraryController,
            initialBookData: bookData,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Avança para a página 2 ainda com controles visíveis
      await tester.drag(find.byType(PageView), const Offset(-500, 0));
      await tester.pumpAndSettle();

      // Registra os textos visíveis da página 2 antes de ocultar o menu
      final visibleTextsBefore = tester
          .widgetList<RichText>(
            find.descendant(
              of: find.byType(PageView),
              matching: find.byType(RichText),
            ),
          )
          .map((t) => t.text.toPlainText())
          .where((s) => s.startsWith('Parágrafo '))
          .toList(growable: false);
      expect(visibleTextsBefore, isNotEmpty);

      // Simula perda dos paddings do sistema no modo imersivo + toque para ocultar menu
      tester.view.padding = FakeViewPadding.zero;
      tester.view.viewPadding = FakeViewPadding.zero;
      await tester.tap(find.byType(PageView));
      await tester.pumpAndSettle();

      final visibleTextsAfter = tester
          .widgetList<RichText>(
            find.descendant(
              of: find.byType(PageView),
              matching: find.byType(RichText),
            ),
          )
          .map((t) => t.text.toPlainText())
          .where((s) => s.startsWith('Parágrafo '))
          .toList(growable: false);
      expect(visibleTextsAfter, visibleTextsBefore);
    });

    testWidgets('ReaderOrientationSheet fits cleanly in landscape viewport', (tester) async {
      tester.view.physicalSize = const Size(800, 360);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () {
                    ReaderOrientationSheet.show(
                      context,
                      current: ReaderOrientation.auto,
                    );
                  },
                  child: const Text('Orientação'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Orientação'));
      await tester.pumpAndSettle();

      expect(find.text('Orientação da tela'), findsOneWidget);
      expect(find.text('Paisagem (Esquerda)'), findsOneWidget);
      expect(find.text('Paisagem (Direita)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Book Metadata and Details', () {
    test('cleanSearchQueryFromFilename strips suffixes and noise', () {
      expect(
        cleanSearchQueryFromFilename('O_Ladrao_de_Raios - Rick Riordan (2).pdf'),
        'O Ladrao de Raios Rick Riordan',
      );
      expect(
        cleanSearchQueryFromFilename('AGuerraDosFuracoes.pdf'),
        'A Guerra Dos Furacoes',
      );
    });

    test('appleBooksCountryCode maps locales to Apple Books store countries', () {
      expect(appleBooksCountryCode('pt-BR'), 'br');
      expect(appleBooksCountryCode('pt'), 'br');
      expect(appleBooksCountryCode('pt-PT'), 'pt');
      expect(appleBooksCountryCode('en-US'), 'us');
      expect(appleBooksCountryCode('es'), 'es');
    });

    test('parseAppleBooksResponse cleans synopsis and upgrades cover resolution', () {
      const jsonStr = '''{
        "results": [
          {
            "trackName": "A guerra dos furacões",
            "artistName": "Thea Guanzon",
            "releaseDate": "2024-07-03T07:00:00Z",
            "description": "<b>Fantasia</b> best-se\u00ADller<br /><br />Um romance arrebatador &amp; intenso.",
            "averageUserRating": 4.8,
            "userRatingCount": 320,
            "genres": ["Fantasia", "Livros", "Romance"],
            "artworkUrl100": "https://is1-ssl.mzstatic.com/image/thumb/book/100x100bb.jpg"
          }
        ]
      }''';

      final results = parseAppleBooksResponse(jsonStr, language: 'pt');
      expect(results.length, 1);
      expect(results.first.title, 'A guerra dos furacões');
      expect(results.first.source, 'Apple Books');
      expect(results.first.author, 'Thea Guanzon');
      expect(results.first.genre, 'Fantasia, Romance');
      expect(results.first.publishedYear, 2024);
      expect(results.first.rating, closeTo(4.8, 0.001));
      expect(results.first.ratingsCount, 320);
      expect(results.first.language, 'pt');
      expect(
        results.first.synopsis,
        'Fantasia best-seller\n\nUm romance arrebatador & intenso.',
      );
      expect(
        results.first.coverUrl,
        'https://is1-ssl.mzstatic.com/image/thumb/book/600x600bb.jpg',
      );
      expect(
        cleanHtmlSynopsis('&#34;Este livro&#34; &amp; &#x27;teste&#x27; &mdash; ok'),
        '"Este livro" & \'teste\' — ok',
      );
    });

    test('parseAppleBooksResponse translates English genres to Portuguese and deduplicates', () {
      const jsonStr = '''{
        "results": [
          {
            "trackName": "O Ladrão de Raios",
            "artistName": "Rick Riordan",
            "genres": ["Fiction for Young Adults", "Young Adult", "Fiction & Literature"]
          }
        ]
      }''';

      final results = parseAppleBooksResponse(jsonStr, language: 'pt');
      expect(results.length, 1);
      expect(results.first.genre, 'Ficção juvenil');
      expect(
        localizeGenresToPortuguese(
          'Fiction for Young Adults, Young Adult, Fiction & Literature',
        ),
        'Ficção juvenil',
      );
    });

    test('parseGoogleBooksResponse extracts title, author, year, rating and https cover', () {
      const jsonStr = '''{
        "items": [
          {
            "volumeInfo": {
              "title": "O Ladrão de Raios",
              "authors": ["Rick Riordan"],
              "publishedDate": "2010-08-12",
              "description": "Percy Jackson descobre que é um semideus.",
              "averageRating": 4.7,
              "ratingsCount": 1450,
              "imageLinks": {
                "thumbnail": "http://books.google.com/books/content?id=123&zoom=1&edge=curl"
              }
            }
          }
        ]
      }''';

      final results = parseGoogleBooksResponse(jsonStr);
      expect(results.length, 1);
      expect(results.first.title, 'O Ladrão de Raios');
      expect(results.first.author, 'Rick Riordan');
      expect(results.first.publishedYear, 2010);
      expect(results.first.rating, closeTo(4.7, 0.001));
      expect(results.first.ratingsCount, 1450);
      expect(
        results.first.coverUrl,
        'https://books.google.com/books/content?id=123&zoom=2',
      );
    });

    test('parseOpenLibraryResponse extracts cover_i URL and metadata', () {
      const jsonStr = '''{
        "docs": [
          {
            "key": "/works/OL82560W",
            "title": "The Lightning Thief",
            "author_name": ["Rick Riordan"],
            "first_publish_year": 2005,
            "cover_i": 8231991,
            "ratings_average": 4.3,
            "ratings_count": 900,
            "language": ["por", "eng"]
          }
        ]
      }''';

      final results = parseOpenLibraryResponse(jsonStr);
      expect(results.length, 1);
      expect(results.first.workKey, '/works/OL82560W');
      expect(results.first.author, 'Rick Riordan');
      expect(results.first.publishedYear, 2005);
      expect(results.first.language, 'por');
      expect(
        results.first.coverUrl,
        'https://covers.openlibrary.org/b/id/8231991-L.jpg',
      );
    });

    test('parseOpenLibraryEditionCoverIds extracts unique positive cover IDs', () {
      const jsonStr = '''{
        "entries": [
          {"covers": [15259478, 15254532]},
          {"covers": [-1, 15259478, 15165889]},
          {"title": "Sem capa"}
        ]
      }''';

      expect(
        parseOpenLibraryEditionCoverIds(jsonStr),
        <int>[15259478, 15254532, 15165889],
      );
    });

    test('openLibraryLanguageCode maps ISO 639-1 to 639-2 codes', () {
      expect(openLibraryLanguageCode('pt'), 'por');
      expect(openLibraryLanguageCode('pt-BR'), 'por');
      expect(openLibraryLanguageCode('en_US'), 'eng');
      expect(openLibraryLanguageCode('es'), 'spa');
      expect(openLibraryLanguageCode('xx'), isNull);
    });

    test(
      'BookMetadataService prioritizes Apple Books localized store with US fallback',
      () async {
        final requestedUris = <Uri>[];
        final mockClient = MockClient((request) async {
          requestedUris.add(request.url);
          final host = request.url.host;
          if (host == 'itunes.apple.com') {
            final country = request.url.queryParameters['country'];
            if (country == 'br') {
              return http.Response(
                jsonEncode(<String, Object?>{
                  'results': <Map<String, Object?>>[
                    <String, Object?>{
                      'trackName': 'A guerra dos furacões',
                      'artistName': 'Thea Guanzon',
                      'releaseDate': '2024-07-03T07:00:00Z',
                      'artworkUrl100':
                          'https://is1-ssl.mzstatic.com/image/100x100bb.jpg',
                    },
                  ],
                }),
                200,
                headers: <String, String>{
                  'content-type': 'application/json; charset=utf-8',
                },
              );
            }
            return http.Response(
              jsonEncode(<String, Object?>{
                'results': <Map<String, Object?>>[
                  <String, Object?>{
                    'trackName': 'The Hurricane Wars',
                    'artistName': 'Thea Guanzon',
                    'releaseDate': '2023-10-03T07:00:00Z',
                  },
                ],
              }),
              200,
              headers: <String, String>{
                'content-type': 'application/json; charset=utf-8',
              },
            );
          }

          return http.Response(
            jsonEncode(<String, Object?>{
              'docs': <Map<String, Object?>>[
                <String, Object?>{
                  'title': 'The Hurricane Wars (OL)',
                  'author_name': <String>['Thea Guanzon'],
                  'language': <String>['eng'],
                },
              ],
            }),
            200,
            headers: <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        });

        final service = BookMetadataService(client: mockClient);
        final results = await service.searchMetadata(
          'A Guerra dos Furacões',
          languageCode: 'pt-BR',
        );

        expect(
          requestedUris.any(
            (u) =>
                u.host == 'itunes.apple.com' &&
                u.queryParameters['country'] == 'br' &&
                u.queryParameters['media'] == 'ebook',
          ),
          isTrue,
        );
        expect(
          requestedUris.any(
            (u) =>
                u.host == 'itunes.apple.com' &&
                u.queryParameters['country'] == 'us',
          ),
          isTrue,
        );
        expect(results.length, 3);
        expect(results.first.title, 'A guerra dos furacões');
        expect(results.first.source, 'Apple Books');
        expect(results.first.language, 'pt');
        expect(results[1].title, 'The Hurricane Wars (OL)');
        expect(results[2].title, 'The Hurricane Wars');
      },
    );

    test(
      'BookMetadataService enriches Apple Books rating from Open Library and fetches edition covers',
      () async {
        final mockClient = MockClient((request) async {
          if (request.url.host == 'itunes.apple.com') {
            final isUs = request.url.queryParameters['country'] == 'us';
            return http.Response(
              jsonEncode(<String, Object?>{
                'results': <Map<String, Object?>>[
                  <String, Object?>{
                    'trackName':
                        isUs ? 'The Hurricane Wars' : 'A guerra dos furacões',
                    'artistName': 'Thea Guanzon',
                    'releaseDate': '2024-07-03T07:00:00Z',
                    'artworkUrl100': isUs
                        ? 'https://is2-ssl.mzstatic.com/image/thumb/v4/aa/same-cover.jpg/100x100bb.jpg'
                        : 'https://is1-ssl.mzstatic.com/image/thumb/v4/bb/same-cover.jpg/100x100bb.jpg',
                  },
                ],
              }),
              200,
              headers: <String, String>{
                'content-type': 'application/json; charset=utf-8',
              },
            );
          }

          if (request.url.path == '/works/OL34023561W/editions.json') {
            return http.Response(
              jsonEncode(<String, Object?>{
                'entries': <Map<String, Object?>>[
                  <String, Object?>{
                    'covers': <int>[14421764, 15259478],
                  },
                  <String, Object?>{
                    'covers': <int>[15254532],
                  },
                ],
              }),
              200,
              headers: <String, String>{
                'content-type': 'application/json; charset=utf-8',
              },
            );
          }

          return http.Response(
            jsonEncode(<String, Object?>{
              'docs': <Map<String, Object?>>[
                <String, Object?>{
                  'key': '/works/OL34023561W',
                  'title': 'The Hurricane Wars',
                  'author_name': <String>['Thea Guanzon'],
                  'cover_i': 14421764,
                  'ratings_average': 4.65,
                  'ratings_count': 42,
                },
              ],
            }),
            200,
            headers: <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        });

        final service = BookMetadataService(client: mockClient);
        final metadata = await service.searchMetadata(
          'A guerra dos furacões',
          languageCode: 'pt-BR',
        );
        expect(metadata.first.title, 'A guerra dos furacões');
        expect(metadata.first.rating, closeTo(4.65, 0.001));
        expect(metadata.first.ratingsCount, 42);

        final covers = await service.searchAlternativeCovers(
          'A guerra dos furacões',
          languageCode: 'pt-BR',
        );
        expect(
          covers.map((c) => c.imageUrl).toList(),
          <String>[
            'https://is1-ssl.mzstatic.com/image/thumb/v4/bb/same-cover.jpg/600x600bb.jpg',
            'https://covers.openlibrary.org/b/id/14421764-L.jpg',
            'https://covers.openlibrary.org/b/id/15259478-L.jpg',
            'https://covers.openlibrary.org/b/id/15254532-L.jpg',
          ],
        );
      },
    );

    testWidgets('BookDetailsScreen renders metadata, synopsis and action buttons', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final settingsService = await SettingsService.create();
      final settingsController = SettingsController(settingsService);
      final libraryController = _MemoryLibraryController(
        settings: settingsController,
      );

      const book = Book(
        path: '/tmp/detalhes.pdf',
        title: 'A Pirâmide Vermelha',
        folderPath: '/tmp/Livros',
        fileSize: 3500000,
        modifiedAt: 1700000000000,
        author: 'Rick Riordan',
        genre: 'Fantasia, Mitologia',
        publishedYear: 2010,
        rating: 4.6,
        ratingsCount: 210,
        synopsis: 'Os irmãos Carter e Sadie enfrentam deuses egípcios.',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: BookDetailsScreen(
            bookPath: book.path,
            initialBook: book,
            settingsController: settingsController,
            libraryController: libraryController,
          ),
        ),
      );

      expect(find.text('A Pirâmide Vermelha'), findsAtLeastNWidgets(1));
      expect(find.text('Rick Riordan'), findsOneWidget);
      expect(find.text('Fantasia, Mitologia'), findsOneWidget);
      expect(find.text('2010'), findsOneWidget);
      expect(find.text('4.6 (210)'), findsOneWidget);
      expect(find.text('Buscar metadados'), findsOneWidget);
      expect(find.text('Capas alternativas'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Excluir metadados'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Excluir metadados'), findsOneWidget);
    });
  });

  group('GitHub App Updater', () {
    test('isSelfUpdateEnabledForFlavor isolates self-update to github flavor', () {
      expect(AppUpdateService.isSelfUpdateEnabledForFlavor('play'), isFalse);
      expect(AppUpdateService.isSelfUpdateEnabledForFlavor('github'), isTrue);
      expect(AppUpdateService.isSelfUpdateEnabledForFlavor(null), isFalse);
    });

    test('isPlayInAppUpdateEnabledForFlavor isolates Play updates to play flavor', () {
      expect(AppUpdateService.isPlayInAppUpdateEnabledForFlavor('play'), isTrue);
      expect(
        AppUpdateService.isPlayInAppUpdateEnabledForFlavor('github'),
        isFalse,
      );
      expect(AppUpdateService.isPlayInAppUpdateEnabledForFlavor(null), isFalse);
    });

    test('PlayUpdateInfo.fromChannelMap parses all statuses', () {
      final available = PlayUpdateInfo.fromChannelMap(<Object?, Object?>{
        'status': 'update_available',
        'availableVersionCode': 42,
        'flexibleAllowed': true,
        'immediateAllowed': false,
      });
      expect(available.status, PlayUpdateCheckStatus.updateAvailable);
      expect(available.availableVersionCode, 42);
      expect(available.flexibleAllowed, isTrue);
      expect(available.immediateAllowed, isFalse);

      expect(
        PlayUpdateInfo.fromChannelMap(<Object?, Object?>{
          'status': 'downloaded',
        }).status,
        PlayUpdateCheckStatus.downloaded,
      );
      expect(
        PlayUpdateInfo.fromChannelMap(<Object?, Object?>{
          'status': 'in_progress',
        }).status,
        PlayUpdateCheckStatus.inProgress,
      );
      expect(
        PlayUpdateInfo.fromChannelMap(<Object?, Object?>{
          'status': 'up_to_date',
        }).status,
        PlayUpdateCheckStatus.upToDate,
      );
      expect(
        PlayUpdateInfo.fromChannelMap(<Object?, Object?>{
          'status': 'not_owned',
          'message': 'not owned',
        }).status,
        PlayUpdateCheckStatus.notOwned,
      );
      expect(
        PlayUpdateInfo.fromChannelMap(<Object?, Object?>{
          'status': 'disabled',
        }).status,
        PlayUpdateCheckStatus.disabled,
      );
      expect(
        PlayUpdateInfo.fromChannelMap(<Object?, Object?>{
          'status': 'error',
          'message': 'boom',
        }).errorMessage,
        'boom',
      );
      expect(
        PlayUpdateInfo.fromChannelMap(null).status,
        PlayUpdateCheckStatus.error,
      );
    });

    test('parseBuildNumberFromTag extracts numeric CI build number', () {
      expect(AppUpdateService.parseBuildNumberFromTag('v1.0.14'), 14);
      expect(AppUpdateService.parseBuildNumberFromTag('1.0.4+9'), 9);
      expect(AppUpdateService.parseBuildNumberFromTag(''), isNull);
    });

    test('parseReleasePayload detects newer build and picks arm64 APK', () {
      final info = AppUpdateService.parseReleasePayload(
        <String, dynamic>{
          'tag_name': 'v1.0.12',
          'name': 'PixelReader v1.0.12 (Android arm64)',
          'body': '- Novo leitor híbrido\n- Lista de desejos',
          'assets': <Map<String, dynamic>>[
            <String, dynamic>{
              'name': 'PixelReader-universal.apk',
              'browser_download_url': 'https://example.com/universal.apk',
              'size': 20000000,
            },
            <String, dynamic>{
              'name': 'PixelReader-arm64.apk',
              'browser_download_url': 'https://example.com/PixelReader-arm64.apk',
              'size': 15000000,
            },
          ],
        },
        currentVersion: '1.0.0+1',
        currentBuildNumber: 1,
      );

      expect(info.hasUpdate, isTrue);
      expect(info.latestTag, 'v1.0.12');
      expect(info.latestBuildNumber, 12);
      expect(info.assetName, 'PixelReader-arm64.apk');
      expect(
        info.downloadUrl,
        'https://example.com/PixelReader-arm64.apk',
      );
      expect(info.releaseNotes, contains('Lista de desejos'));
    });

    testWidgets('AppUpdateDialog and WhatsNewDialog render release notes cleanly', (tester) async {
      const updateInfo = AppUpdateInfo(
        currentVersion: '1.0.0+1',
        currentBuildNumber: 1,
        latestTag: 'v1.0.5',
        latestBuildNumber: 5,
        releaseName: 'PixelReader v1.0.5',
        releaseNotes: '- Suporte a prateleiras\n- Lista de desejos',
        downloadUrl: 'https://example.com/PixelReader-arm64.apk',
        assetName: 'PixelReader-arm64.apk',
        assetSizeBytes: 12000000,
        hasUpdate: true,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppUpdateDialog(
              updateInfo: updateInfo,
              updateService: AppUpdateService(),
            ),
          ),
        ),
      );
      expect(find.text('Nova atualização'), findsOneWidget);
      expect(find.text('Atualizar agora'), findsOneWidget);
      expect(find.textContaining('Lista de desejos'), findsOneWidget);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: WhatsNewDialog(
              info: WhatsNewInfo(
                versionLabel: 'v1.0.5',
                releaseName: 'PixelReader v1.0.5',
                releaseNotes: '- Melhorias no leitor EPUB',
              ),
            ),
          ),
        ),
      );
      expect(find.text('Novidades da atualização'), findsOneWidget);
      expect(find.text('O que há de novo'), findsOneWidget);
      expect(find.text('• Melhorias no leitor EPUB'), findsOneWidget);
      expect(find.text('Começar a ler'), findsOneWidget);

      expect(
        formatReleaseNotesForDisplay(
          '**Full Changelog**: https://github.com/Nathan-Dev-udia/pixelreader/compare/v1.0.4...v1.0.5',
        ),
        isEmpty,
      );
      expect(
        formatReleaseNotesForDisplay(
          '- Nova animação de página\n**Full Changelog**: https://github.com/a/b/compare/v1...v2',
        ),
        '• Nova animação de página',
      );
    });
  });

  group('TTS (leitura por voz)', () {
    test('splitTextIntoTtsChunks filters empties and splits by sentence', () {
      final chunks = splitTextIntoTtsChunks(
        const <String>[
          '   ',
          'Primeira frase curta.',
          'Esta é a segunda frase com tamanho médio. Aqui começa outra frase importante que precisa caber separada! E termina agora.',
        ],
        pageNumber: 7,
        maxChars: 65,
      );

      expect(chunks, isNotEmpty);
      expect(chunks.first.text, 'Primeira frase curta.');
      expect(chunks.every((chunk) => chunk.pageNumber == 7), isTrue);
      expect(chunks.every((chunk) => chunk.text.length <= 65), isTrue);
    });

    test('splitTextIntoTtsChunks falls back safely on unbroken tokens', () {
      final longToken = 'palavra' * 20;
      final chunks = splitTextIntoTtsChunks(
        <String>[longToken],
        pageNumber: 3,
        maxChars: 40,
      );

      expect(chunks.length, greaterThan(1));
      expect(chunks.every((chunk) => chunk.text.length <= 40), isTrue);
      expect(chunks.map((c) => c.text).join(), longToken);
      expect(chunks.every((chunk) => chunk.pageNumber == 3), isTrue);
    });

    test('TtsPlaybackState.fromMap parses fields and clamps rate/pitch', () {
      final state = TtsPlaybackState.fromMap(<Object?, Object?>{
        'status': 'playing',
        'bookPath': '/storage/emulated/0/Books/dom.epub',
        'bookTitle': 'Dom Casmurro',
        'bookAuthor': 'Machado de Assis',
        'unitLabel': 'Capítulo',
        'pageNumber': 4,
        'chunkIndex': 2,
        'totalChunks': 15,
        'currentText': 'Capítulo 4.',
        'rate': 3.5,
        'pitch': 0.2,
        'voiceName': 'pt-br-x-afs-local',
      });

      expect(state.status, TtsStatus.playing);
      expect(state.isPlaying, isTrue);
      expect(state.isActiveForBook('/storage/emulated/0/Books/dom.epub'), isTrue);
      expect(state.pageNumber, 4);
      expect(state.chunkIndex, 2);
      expect(state.totalChunks, 15);
      expect(state.rate, 2.0);
      expect(state.pitch, 0.7);
      expect(state.voiceName, 'pt-br-x-afs-local');
    });

    test('SettingsController persists TTS rate, pitch and voice name', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final service = await SettingsService.create();
      final controller = SettingsController(service);

      expect(controller.ttsRate, 1.0);
      expect(controller.ttsPitch, 1.0);
      expect(controller.ttsVoiceName, isNull);

      await controller.setTtsRate(1.35);
      await controller.setTtsPitch(1.1);
      await controller.setTtsVoiceName('pt-br-x-afs-local');

      final reloaded = SettingsController(await SettingsService.create());
      expect(reloaded.ttsRate, 1.35);
      expect(reloaded.ttsPitch, 1.1);
      expect(reloaded.ttsVoiceName, 'pt-br-x-afs-local');

      await reloaded.setTtsVoiceName(null);
      final cleared = SettingsController(await SettingsService.create());
      expect(cleared.ttsVoiceName, isNull);
    });
  });

  group('Google Drive Sync', () {
    test('DriveItem parses folder, pdf, epub and unsupported types', () {
      final folder = DriveItem.fromApiJson(<String, dynamic>{
        'id': 'fld_1',
        'name': 'Fantasia',
        'mimeType': DriveItem.folderMimeType,
        'parents': <String>['root'],
      });
      final epub = DriveItem.fromApiJson(<String, dynamic>{
        'id': 'file_epub',
        'name': 'Duna.epub',
        'mimeType': 'application/epub+zip',
        'size': '2097152',
      });
      final pdf = DriveItem.fromApiJson(<String, dynamic>{
        'id': 'file_pdf',
        'name': 'O Hobbit.PDF',
        'mimeType': 'application/octet-stream',
        'size': 512000,
      });
      final doc = DriveItem.fromApiJson(<String, dynamic>{
        'id': 'file_doc',
        'name': 'Notas.docx',
        'mimeType': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      });

      expect(folder.isFolder, isTrue);
      expect(folder.isSupportedBook, isFalse);

      expect(epub.isEpub, isTrue);
      expect(epub.isSupportedBook, isTrue);
      expect(epub.formatLabel, 'EPUB');
      expect(epub.displayTitle, 'Duna');
      expect(epub.formattedSize, '2.0 MB');

      expect(pdf.isPdf, isTrue);
      expect(pdf.isSupportedBook, isTrue);
      expect(pdf.formatLabel, 'PDF');
      expect(pdf.displayTitle, 'O Hobbit');
      expect(pdf.formattedSize, '500 KB');

      expect(doc.isSupportedBook, isFalse);
    });

    test('DriveBookSyncEntry merges newer timestamps and preserves metadata', () {
      const older = DriveBookSyncEntry(
        fileId: 'abc',
        fileName: 'duna.epub',
        title: 'Duna',
        author: 'Frank Herbert',
        synopsis: 'Em Arrakis...',
        currentPage: 2,
        pageCount: 20,
        updatedAt: 1000,
      );
      const newer = DriveBookSyncEntry(
        fileId: 'abc',
        fileName: 'duna.epub',
        title: 'Duna',
        currentPage: 5,
        pageCount: 20,
        isFavorite: true,
        updatedAt: 2000,
      );

      final merged = older.mergeWith(newer);
      expect(merged.currentPage, 5);
      expect(merged.isFavorite, isTrue);
      expect(merged.author, 'Frank Herbert');
      expect(merged.synopsis, 'Em Arrakis...');
      expect(merged.updatedAt, 2000);
    });

    test('GoogleDriveService extracts fileId, lists folders and syncs appDataFolder', () async {
      expect(
        GoogleDriveService.extractDriveFileIdFromPath(
          '/data/user/0/com.ondapixel.pixelreader/files/drive_books/1AbC_99.epub',
        ),
        '1AbC_99',
      );
      expect(
        GoogleDriveService.extractDriveFileIdFromPath(
          '/storage/emulated/0/Books/local.pdf',
        ),
        isNull,
      );

      final tempDir = Directory.systemTemp.createTempSync('pixelreader_drive_test_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      String? uploadedSyncBody;
      var syncCreatedOnServer = false;

      final mockClient = MockClient((request) async {
        final uri = request.url;
        if (request.method == 'GET' &&
            uri.path == '/drive/v3/files' &&
            uri.queryParameters['spaces'] == 'drive') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'files': <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'f_epub',
                  'name': 'Fundacao.epub',
                  'mimeType': 'application/epub+zip',
                  'size': '1048576',
                },
                <String, dynamic>{
                  'id': 'dir_scifi',
                  'name': 'Ficcao',
                  'mimeType': DriveItem.folderMimeType,
                },
                <String, dynamic>{
                  'id': 'ignored_img',
                  'name': 'foto.png',
                  'mimeType': 'image/png',
                },
              ],
            }),
            200,
          );
        }

        if (request.method == 'GET' &&
            uri.path == '/drive/v3/files' &&
            uri.queryParameters['spaces'] == 'appDataFolder') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'files': syncCreatedOnServer
                  ? <Map<String, dynamic>>[
                      <String, dynamic>{'id': 'sync_1', 'name': 'pixelreader_sync.json'},
                    ]
                  : <Map<String, dynamic>>[],
            }),
            200,
          );
        }

        if (request.method == 'GET' && uri.path == '/drive/v3/files/sync_1') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'version': 1,
              'books': <String, dynamic>{
                'f_epub': const DriveBookSyncEntry(
                  fileId: 'f_epub',
                  fileName: 'Fundacao.epub',
                  title: 'Fundação',
                  author: 'Isaac Asimov',
                  currentPage: 3,
                  pageCount: 15,
                  updatedAt: 500,
                ).toJson(),
              },
            }),
            200,
          );
        }

        if (request.method == 'POST' && uri.path == '/upload/drive/v3/files') {
          syncCreatedOnServer = true;
          uploadedSyncBody = request.body;
          return http.Response(
            jsonEncode(<String, dynamic>{'id': 'sync_1'}),
            200,
          );
        }

        if (request.method == 'PATCH' &&
            uri.path == '/upload/drive/v3/files/sync_1') {
          uploadedSyncBody = request.body;
          return http.Response(
            jsonEncode(<String, dynamic>{'id': 'sync_1'}),
            200,
          );
        }

        return http.Response('Not found: ${request.method} $uri', 404);
      });

      final service = GoogleDriveService.forTesting(
        httpClient: mockClient,
        authHeadersProvider: () async => <String, String>{
          'Authorization': 'Bearer test-token',
        },
        baseDir: tempDir,
      );

      final items = await service.listFolder('root');
      expect(items.length, 2);
      expect(items.first.isFolder, isTrue);
      expect(items.first.name, 'Ficcao');
      expect(items.last.isEpub, isTrue);
      expect(items.last.id, 'f_epub');

      syncCreatedOnServer = true;
      await service.pullSyncMetadata();
      final pulled = service.entryForFileId('f_epub');
      expect(pulled, isNotNull);
      expect(pulled!.title, 'Fundação');
      expect(pulled.author, 'Isaac Asimov');
      expect(pulled.currentPage, 3);

      await service.upsertSyncEntry(
        pulled.copyWith(currentPage: 7, updatedAt: 9000),
        syncImmediately: true,
      );
      expect(uploadedSyncBody, isNotNull);
      expect(uploadedSyncBody!, contains('"currentPage":7'));
      expect(service.entryForFileId('f_epub')?.currentPage, 7);
    });
  });

  group('Multi-engine TTS & Voice Organization', () {
    test('EdgeTtsClient.generateSecMsGecV2 matches deterministic v2 hex format', () {
      final tokenA = EdgeTtsClient.generateSecMsGecV2(unixTimestamp: 1700000000);
      final tokenB = EdgeTtsClient.generateSecMsGecV2(unixTimestamp: 1700000000);
      final tokenDifferentWindow = EdgeTtsClient.generateSecMsGecV2(
        unixTimestamp: 1700000600,
      );

      expect(tokenA, tokenB);
      expect(tokenA, isNot(tokenDifferentWindow));
      expect(
        tokenA,
        '2CD23A2CA0B2595A-F3C846C370E05F9CC83ACC5F995C5F5D87A4D0F14CE8936A0F902E64099E38A2',
      );
      expect(
        EdgeTtsClient.formatSsmlVoiceName('pt-BR-FranciscaNeural'),
        'Microsoft Server Speech Text to Speech Voice (pt-BR, FranciscaNeural)',
      );
      expect(
        EdgeTtsClient.formatSsmlVoiceName('pt-BR-ThalitaMultilingualNeural'),
        'Microsoft Server Speech Text to Speech Voice (pt-BR, ThalitaMultilingualNeural)',
      );
      expect(
        const TtsPlaybackState(
          status: TtsStatus.error,
          bookPath: '/a.epub',
        ).isActiveForBook('/a.epub'),
        isTrue,
      );
    });

    test('filterDeduplicatedSystemVoices drops *-language aliases and formats friendly labels', () {
      const voices = <TtsVoiceInfo>[
        TtsVoiceInfo(
          name: 'pt-BR-language',
          locale: 'pt-BR',
          displayLabel: 'português (Brasil) • pt-BR-language',
        ),
        TtsVoiceInfo(
          name: 'pt-br-x-afs-local',
          locale: 'pt-BR',
          displayLabel: 'português (Brasil) • pt-br-x-afs-local',
        ),
        TtsVoiceInfo(
          name: 'pt-br-x-ptd-local',
          locale: 'pt-BR',
          displayLabel: 'português (Brasil) • pt-br-x-ptd-local',
        ),
        TtsVoiceInfo(
          name: 'en-au-language',
          locale: 'en-AU',
          displayLabel: 'inglês (Austrália) • en-au-language',
        ),
      ];

      final deduplicated = filterDeduplicatedSystemVoices(voices);
      expect(deduplicated.length, 3);
      expect(
        deduplicated.any((v) => v.name == 'pt-BR-language'),
        isFalse,
      );
      expect(
        deduplicated.any((v) => v.name == 'en-au-language'),
        isTrue,
      );
      expect(
        formatFriendlySystemVoiceName(deduplicated[0]),
        'Google Brasil • Feminina 1 (Padrão)',
      );
      expect(
        formatFriendlySystemVoiceName(deduplicated[1]),
        'Google Brasil • Masculina',
      );
    });

    test('SettingsController persists ttsEngine across system, edge, and piper', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final controller = SettingsController(await SettingsService.create());
      expect(controller.ttsEngine, 'system');

      await controller.setTtsEngine('edge');
      expect(controller.ttsEngine, 'edge');
      var reloaded = SettingsController(await SettingsService.create());
      expect(reloaded.ttsEngine, 'edge');

      await reloaded.setTtsEngine('piper');
      reloaded = SettingsController(await SettingsService.create());
      expect(reloaded.ttsEngine, 'piper');
    });

    test('Edge and Piper voice catalogs include grouped pt-BR voices', () {
      final edgePtBr = kEdgeTtsVoices
          .where((v) => v.languageGroup == TtsLanguageGroup.ptBr)
          .toList();
      final piperPtBr = kPiperVoiceCatalog
          .where((v) => v.languageGroup == TtsLanguageGroup.ptBr)
          .toList();

      expect(edgePtBr.any((v) => v.id == 'pt-BR-FranciscaNeural'), isTrue);
      expect(edgePtBr.any((v) => v.id == 'pt-BR-AntonioNeural'), isTrue);
      expect(
        piperPtBr.any((v) => v.id == 'vits-piper-pt_BR-faber-medium'),
        isTrue,
      );
    });
  });

  group('Library Management & Fingerprinting', () {
    test('computeFileFingerprintSync matches identical moved content and detects edits', () {
      final dir = Directory.systemTemp.createTempSync('pixelreader_fp_test_');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });

      final payload = List<int>.generate(90000, (i) => (i * 17 + 3) % 256);
      final fileA = File('${dir.path}/pasta_a/livro.pdf')
        ..createSync(recursive: true)
        ..writeAsBytesSync(payload);
      final fileB = File('${dir.path}/pasta_b/mesmo_livro_renomeado.pdf')
        ..createSync(recursive: true)
        ..writeAsBytesSync(payload);

      final modifiedPayload = List<int>.from(payload)
        ..[payload.length - 10] = (payload[payload.length - 10] + 1) % 256;
      final fileC = File('${dir.path}/pasta_b/modificado.pdf')
        ..writeAsBytesSync(modifiedPayload);

      final fpA = computeFileFingerprintSync(fileA);
      final fpB = computeFileFingerprintSync(fileB);
      final fpC = computeFileFingerprintSync(fileC);

      expect(fpA, isNotNull);
      expect(fpA, fpB);
      expect(fpC, isNotNull);
      expect(fpC, isNot(fpA));
    });

    test('Book map serialization preserves isHidden and fingerprint', () {
      const book = Book(
        path: '/storage/emulated/0/Docs/manual.pdf',
        title: 'Manual',
        folderPath: '/storage/emulated/0/Docs',
        fileSize: 4096,
        modifiedAt: 1700000000000,
        isHidden: true,
        fingerprint: '1000_abcd1234ef567890',
      );

      final restored = Book.fromMap(book.toMap());
      expect(restored.isHidden, isTrue);
      expect(restored.fingerprint, '1000_abcd1234ef567890');
    });

    test('SettingsController keeps scanAllStorage disabled and clearAllSources resets folders', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'scan_all_storage': true,
      });
      final controller = SettingsController(await SettingsService.create());
      expect(controller.scanAllStorage, isFalse);
      expect(controller.hasSourcesConfigured, isFalse);

      await controller.addWatchedFolder('/storage/emulated/0/Books');
      await controller.setScanAllStorage(true);

      expect(controller.scanAllStorage, isFalse);
      expect(controller.hasSourcesConfigured, isTrue);

      await controller.clearAllSources();
      expect(controller.watchedFolders, isEmpty);
      expect(controller.scanAllStorage, isFalse);
      expect(controller.hasSourcesConfigured, isFalse);
    });
  });

  group('Bookmarks, Quotes & Dictionary', () {
    test('BookBookmark and BookQuote serialize and resolve HighlightColor cleanly', () {
      expect(HighlightColor.fromKey('green'), HighlightColor.green);
      expect(HighlightColor.fromKey('unknown'), HighlightColor.yellow);

      const bookmark = BookBookmark(
        id: 4,
        bookPath: '/books/duna.epub',
        bookFingerprint: '99_abc',
        pageNumber: 3,
        chapterProgress: 0.45,
        label: 'Capítulo 3',
        createdAt: 1700000100,
      );
      final restoredBookmark = BookBookmark.fromMap(bookmark.toMap());
      expect(restoredBookmark.id, 4);
      expect(restoredBookmark.bookFingerprint, '99_abc');
      expect(restoredBookmark.pageNumber, 3);
      expect(restoredBookmark.chapterProgress, closeTo(0.45, 0.001));
      expect(restoredBookmark.label, 'Capítulo 3');

      const quote = BookQuote(
        id: 9,
        bookPath: '/books/duna.epub',
        bookFingerprint: '99_abc',
        pageNumber: 5,
        quoteText: 'O medo é o assassino da mente.',
        note: 'Frase clássica',
        color: HighlightColor.blue,
        createdAt: 1700000200,
      );
      final restoredQuote = BookQuote.fromMap(quote.toMap());
      expect(restoredQuote.id, 9);
      expect(restoredQuote.quoteText, 'O medo é o assassino da mente.');
      expect(restoredQuote.note, 'Frase clássica');
      expect(restoredQuote.color, HighlightColor.blue);
    });

    test('DictionaryService normalizes words, strips HTML and parses Wiktionary/FreeDictionary', () async {
      expect(
        DictionaryService.normalizeLookupWord('  "efêmero," '),
        'efêmero',
      );
      expect(
        DictionaryService.stripHtml('Que dura <i>pouco</i> &amp; rápido.'),
        'Que dura pouco & rápido.',
      );

      final client = MockClient((request) async {
        if (request.url.host == 'pt.wiktionary.org') {
          if (request.url.path.endsWith('/ef%C3%AAmero')) {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'pt': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'partOfSpeech': 'Adjetivo',
                    'language': 'Português',
                    'definitions': <Map<String, dynamic>>[
                      <String, dynamic>{
                        'definition': 'Que tem <b>curta</b> duração.',
                        'examples': <String>['Uma fama <i>efêmera</i>.'],
                      },
                    ],
                  },
                ],
              }),
              200,
              headers: const <String, String>{
                'content-type': 'application/json; charset=utf-8',
              },
            );
          }
          return http.Response('', 404);
        }

        if (request.url.host == 'api.dictionaryapi.dev') {
          return http.Response(
            jsonEncode(<Map<String, dynamic>>[
              <String, dynamic>{
                'word': 'serendipity',
                'phonetic': '/ˌsɛɹ.ənˈdɪp.ɪ.ti/',
                'meanings': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'partOfSpeech': 'noun',
                    'definitions': <Map<String, dynamic>>[
                      <String, dynamic>{
                        'definition': 'Finding good things unexpectedly.',
                        'example': 'Meeting her was pure serendipity.',
                      },
                    ],
                  },
                ],
              },
            ]),
            200,
            headers: const <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }

        return http.Response('', 404);
      });

      final service = DictionaryService(client: client);
      final ptEntry = await service.lookup('efêmero!');
      expect(ptEntry, isNotNull);
      expect(ptEntry!.languageLabel, 'Português');
      expect(ptEntry.meanings.first.partOfSpeech, 'Adjetivo');
      expect(ptEntry.meanings.first.definitions.first, 'Que tem curta duração.');
      expect(ptEntry.meanings.first.example, 'Uma fama efêmera.');

      final enEntry = await service.lookup('Serendipity');
      expect(enEntry, isNotNull);
      expect(enEntry!.languageLabel, 'Inglês');
      expect(enEntry.phonetic, '/ˌsɛɹ.ənˈdɪp.ɪ.ti/');
      expect(
        enEntry.meanings.first.definitions.first,
        'Finding good things unexpectedly.',
      );
    });

    test('buildHighlightedTextSpans highlights saved quotes accurately', () {
      final spans = buildHighlightedTextSpans(
        text: 'Antes do destaque e depois.',
        quotes: const <BookQuote>[
          BookQuote(
            bookPath: '/a.epub',
            pageNumber: 1,
            quoteText: 'do destaque',
            color: HighlightColor.pink,
            createdAt: 1,
          ),
        ],
      );

      expect(spans.length, 3);
      expect((spans[0] as TextSpan).text, 'Antes ');
      expect((spans[0] as TextSpan).style?.backgroundColor, isNull);
      expect((spans[1] as TextSpan).text, 'do destaque');
      expect((spans[1] as TextSpan).style?.backgroundColor, isNotNull);
      expect((spans[2] as TextSpan).text, ' e depois.');
    });

    test('EpubParser extracts embedded images and EpubPaginator paginates them safely', () {
      final archive = Archive();

      void addText(String path, String content) {
        final bytes = utf8.encode(content);
        archive.addFile(ArchiveFile(path, bytes.length, bytes));
      }

      addText(
        'META-INF/container.xml',
        '''<?xml version="1.0"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>''',
      );

      addText(
        'OEBPS/content.opf',
        '''<?xml version="1.0" encoding="utf-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="2.0">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:title>Livro Ilustrado</dc:title>
    <dc:creator>Autor</dc:creator>
  </metadata>
  <manifest>
    <item id="cov" href="cover.xhtml" media-type="application/xhtml+xml"/>
    <item id="ch1" href="ch1.xhtml" media-type="application/xhtml+xml"/>
    <item id="img1" href="images/cover.png" media-type="image/png"/>
  </manifest>
  <spine>
    <itemref idref="cov"/>
    <itemref idref="ch1"/>
  </spine>
</package>''',
      );

      addText(
        'OEBPS/cover.xhtml',
        '''<?xml version="1.0" encoding="utf-8"?>
<html xmlns="http://www.w3.org/1999/xhtml">
  <body><div><img src="images/cover.png" alt="Capa"/></div></body>
</html>''',
      );

      addText(
        'OEBPS/ch1.xhtml',
        '''<?xml version="1.0" encoding="utf-8"?>
<html xmlns="http://www.w3.org/1999/xhtml">
  <body>
    <p>Parágrafo antes da imagem.</p>
    <p><img src="images/cover.png" alt="Ilustração"/></p>
  </body>
</html>''',
      );

      final fakePng = Uint8List.fromList(<int>[137, 80, 78, 71, 13, 10, 26, 10]);
      archive.addFile(
        ArchiveFile('OEBPS/images/cover.png', fakePng.length, fakePng),
      );

      final zipBytes = Uint8List.fromList(ZipEncoder().encode(archive));
      final parsed = EpubParser.parseBytes(zipBytes);

      expect(parsed.chapters.length, 2);
      expect(parsed.chapters[0].blocks.single.type, EpubBlockType.image);
      expect(parsed.chapters[0].blocks.single.imageBytes, fakePng);
      expect(parsed.chapters[1].blocks.any((b) => b.type == EpubBlockType.image), isTrue);

      final pages = EpubPaginator.paginateChapter(
        parsed.chapters[1],
        maxWidth: 320,
        maxHeight: 500,
        typography: ReaderTypographySettings.defaults,
      );
      expect(pages, isNotEmpty);
      expect(
        pages.expand((p) => p.blocks).any((b) => b.type == EpubBlockType.image),
        isTrue,
      );
    });

    test('TranslationService parses Google Translate JSON and MyMemory fallback', () async {
      final parsed = parseGoogleTranslateResponse(
        jsonEncode(<dynamic>[
          <dynamic>[
            <dynamic>['It did not start with you.', 'Não começou com você.', null, null, 1],
          ],
          null,
          'pt',
        ]),
        originalText: 'Não começou com você.',
        targetLang: 'en',
      );
      expect(parsed, isNotNull);
      expect(parsed!.translatedText, 'It did not start with you.');
      expect(parsed.detectedSourceLang, 'pt');

      final fallbackClient = MockClient((request) async {
        if (request.url.host == 'translate.googleapis.com') {
          return http.Response('', 503);
        }
        if (request.url.host == 'api.mymemory.translated.net') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'responseData': <String, dynamic>{
                'translatedText': 'Bom dia, mundo!',
              },
            }),
            200,
            headers: const <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }
        return http.Response('', 404);
      });

      final service = TranslationService(client: fallbackClient);
      final result = await service.translate('Good morning, world!', targetLang: 'pt');
      expect(result.translatedText, 'Bom dia, mundo!');
      expect(result.provider, 'MyMemory');
    });

    test('extractBookGenres normaliza, traduz e remove duplicatas', () {
      expect(extractBookGenres(null), isEmpty);
      expect(extractBookGenres('   '), isEmpty);
      expect(
        extractBookGenres('Fantasy, Young Adult, fantasia, Mystery'),
        <String>['Fantasia', 'Ficção juvenil', 'Mistério'],
      );
    });

    test('formatQuotesAsMarkdown e formatQuotesAsPlainText agrupam por livro', () {
      const pdfBook = Book(
        path: '/books/dom_casmurro.pdf',
        title: 'Dom Casmurro',
        folderPath: '/books',
        fileSize: 1024,
        modifiedAt: 1000,
        author: 'Machado de Assis',
      );
      const epubBook = Book(
        path: '/books/duna.epub',
        title: 'Duna',
        folderPath: '/books',
        fileSize: 2048,
        modifiedAt: 2000,
        author: 'Frank Herbert',
      );

      final items = <QuoteWithBook>[
        const QuoteWithBook(
          book: pdfBook,
          quote: BookQuote(
            id: 1,
            bookPath: '/books/dom_casmurro.pdf',
            pageNumber: 42,
            quoteText: 'Capitu, olhos de ressaca.',
            note: 'Cena clássica',
            color: HighlightColor.yellow,
            createdAt: 1000,
          ),
        ),
        const QuoteWithBook(
          book: epubBook,
          quote: BookQuote(
            id: 2,
            bookPath: '/books/duna.epub',
            pageNumber: 3,
            quoteText: 'O medo é o assassino da mente.',
            color: HighlightColor.blue,
            createdAt: 2000,
          ),
        ),
      ];

      final md = formatQuotesAsMarkdown(items);
      expect(md, contains('## Dom Casmurro'));
      expect(md, contains('_Machado de Assis_'));
      expect(md, contains('> Capitu, olhos de ressaca.'));
      expect(md, contains('**Nota:** Cena clássica'));
      expect(md, contains('_Pág. 42 • Amarelo_'));
      expect(md, contains('## Duna'));
      expect(md, contains('_Cap. 3 • Azul_'));

      final txt = formatQuotesAsPlainText(items);
      expect(txt, contains('Dom Casmurro — Machado de Assis'));
      expect(txt, contains('"Capitu, olhos de ressaca."'));
      expect(txt, contains('Nota: Cena clássica'));
      expect(txt, contains('(Pág. 42 • Amarelo)'));
      expect(txt, contains('Duna — Frank Herbert'));
      expect(txt, contains('(Cap. 3 • Azul)'));
    });

    test('temas da aplicacao ocultam o checkmark dos chips selecionados', () {
      expect(AppTheme.light().chipTheme.showCheckmark, isFalse);
      expect(AppTheme.day().chipTheme.showCheckmark, isFalse);
      expect(AppTheme.dark().chipTheme.showCheckmark, isFalse);
    });

    test('formatPdfTextForReflow corrige ligaduras quebradas e remove rodape .indd', () {
      const raw = '''
sombras fl oresciam sobre a geada até que... fi nalmente...

O rosto marrom- -claro sob a luz in\u001Fcandescente e in\uE001candescente.

Ele se impeliu para a frente, sua arma bloqueando o que teria sido um golpe MIOL O_AGuerraDosFracoes_155x230mm_PxB_v3. indd 9 IOLO_AGuerraDosFracoes_155x230m m_PxB_v3.indd 9 14/05/2024 17:40 4/05/2024 17:40
''';
      final paragraphs = formatPdfTextForReflow(raw);
      expect(paragraphs.length, 3);
      expect(paragraphs[0], contains('floresciam'));
      expect(paragraphs[0], contains('finalmente'));
      expect(paragraphs[1], contains('marrom-claro'));
      expect(paragraphs[1], contains('incandescente e incandescente'));
      expect(
        paragraphs[2],
        'Ele se impeliu para a frente, sua arma bloqueando o que teria sido um golpe',
      );
    });

    test('computeLandscapeCropScale calcula zoom para recortar margens laterais', () {
      final padded = computeLandscapeCropScale(
        pageWidth: 600,
        contentLeft: 80,
        contentRight: 520,
      );
      expect(padded, greaterThan(1.2));
      expect(padded, lessThanOrEqualTo(1.35));

      final fullBleed = computeLandscapeCropScale(
        pageWidth: 600,
        contentLeft: 0,
        contentRight: 600,
      );
      expect(fullBleed, 1.0);

      final scannedPage = computeLandscapeCropScale(pageWidth: 600);
      expect(scannedPage, 1.12);
    });

    test('LibraryController preserva ordem personalizada de livros na prateleira', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final settings = SettingsController(await SettingsService.create());
      final db = _FakeShelfDatabase()
        ..books = const <Book>[
          Book(
            path: '/books/a.pdf',
            title: 'Livro A',
            folderPath: '/books',
            fileSize: 100,
            modifiedAt: 1,
          ),
          Book(
            path: '/books/b.pdf',
            title: 'Livro B',
            folderPath: '/books',
            fileSize: 100,
            modifiedAt: 2,
          ),
          Book(
            path: '/books/c.pdf',
            title: 'Livro C',
            folderPath: '/books',
            fileSize: 100,
            modifiedAt: 3,
          ),
        ]
        ..shelves = const <Shelf>[
          Shelf(id: 1, name: 'Favoritas', createdAt: 1),
        ]
        ..memberships = <int, List<String>>{
          1: <String>['/books/a.pdf', '/books/b.pdf', '/books/c.pdf'],
        };

      final controller = LibraryController(settings: settings, database: db);
      await controller.initialize();

      expect(
        controller.booksInShelf(1).map((b) => b.title).toList(),
        <String>['Livro A', 'Livro B', 'Livro C'],
      );

      await controller.reorderBooksInShelf(shelfId: 1, oldIndex: 2, newIndex: 0);

      expect(
        controller.booksInShelf(1).map((b) => b.title).toList(),
        <String>['Livro C', 'Livro A', 'Livro B'],
      );
      expect(db.reorders.length, 1);
      expect(
        db.reorders.single.paths,
        <String>['/books/c.pdf', '/books/a.pdf', '/books/b.pdf'],
      );
    });

    test('formatReleaseNotesForDisplay remove marcadores Markdown extras', () {
      const raw = '''
# Novidades desta versão
> Destaque de leitura
- **Aba global de Citações** com exportação em `.md` e [saiba mais](https://example.com)
**Full Changelog**: https://github.com/user/repo/compare/v1...v2
''';
      final cleaned = formatReleaseNotesForDisplay(raw);
      expect(cleaned, isNot(contains('#')));
      expect(cleaned, isNot(contains('**')));
      expect(cleaned, isNot(contains('`')));
      expect(cleaned, isNot(contains('https://')));
      expect(cleaned, isNot(contains('> ')));
      expect(cleaned, contains('Novidades desta versão'));
      expect(cleaned, contains('Destaque de leitura'));
      expect(
        cleaned,
        contains(
          '• Aba global de Citações com exportação em .md e saiba mais',
        ),
      );
    });

    test('extractBookSeries detecta serie e numero em multiplos padroes', () {
      final got = extractBookSeries(
        title: 'A Guerra dos Tronos (As Crônicas de Gelo e Fogo, Livro 1)',
      );
      expect(got.series, 'As Crônicas de Gelo e Fogo');
      expect(got.seriesIndex, 1.0);

      final saxonPt = extractBookSeries(
        title: 'O Último Reino: Vol. 1 da série Crônicas Saxônicas',
      );
      expect(saxonPt.series, 'Crônicas Saxônicas');
      expect(saxonPt.seriesIndex, 1.0);

      final openLib = extractBookSeries(
        title: 'The Last Kingdom',
        subjects: const <String>['Fiction', 'series:The_Saxon_Stories'],
      );
      expect(openLib.series, 'The Saxon Stories');
      expect(openLib.seriesIndex, isNull);

      final google = extractBookSeries(
        title: 'A Tormenta de Espadas',
        subtitle: 'As Crônicas de Gelo e Fogo, Livro 3',
        googleSeriesInfo: const <String, dynamic>{
          'volumeSeries': <Map<String, dynamic>>[
            <String, dynamic>{'orderNumber': 3},
          ],
        },
      );
      expect(google.series, 'As Crônicas de Gelo e Fogo');
      expect(google.seriesIndex, 3.0);
    });

    test('Book serializa serie e formata formattedSeries corretamente', () {
      const wholeBook = Book(
        path: '/books/got1.epub',
        title: 'A Guerra dos Tronos',
        folderPath: '/books',
        fileSize: 1024,
        modifiedAt: 1000,
        series: 'As Crônicas de Gelo e Fogo',
        seriesIndex: 1.0,
      );
      expect(wholeBook.formattedSeries, 'As Crônicas de Gelo e Fogo • Livro 1');
      expect(wholeBook.hasCustomMetadata, isTrue);

      final restored = Book.fromMap(wholeBook.toMap());
      expect(restored.series, 'As Crônicas de Gelo e Fogo');
      expect(restored.seriesIndex, 1.0);
      expect(restored.formattedSeries, 'As Crônicas de Gelo e Fogo • Livro 1');

      const novella = Book(
        path: '/books/got15.epub',
        title: 'Conto Intermediário',
        folderPath: '/books',
        fileSize: 512,
        modifiedAt: 2000,
        series: 'As Crônicas de Gelo e Fogo',
        seriesIndex: 1.5,
      );
      expect(novella.formattedSeries, 'As Crônicas de Gelo e Fogo • Livro 1.5');

      const noIndex = Book(
        path: '/books/saxon.epub',
        title: 'O Último Reino',
        folderPath: '/books',
        fileSize: 512,
        modifiedAt: 3000,
        series: 'Crônicas Saxônicas',
      );
      expect(noIndex.formattedSeries, 'Crônicas Saxônicas');
    });

    test('normalizeIsbnQuery e extractIsbnFromText validam e extraem ISBNs', () {
      expect(normalizeIsbnQuery('978-0-306-40615-7'), '9780306406157');
      expect(normalizeIsbnQuery('ISBN: 978 0 306 40615 7'), '9780306406157');
      expect(normalizeIsbnQuery('0-306-40615-2'), '0306406152');
      expect(normalizeIsbnQuery('9780306406150'), isNull);
      expect(normalizeIsbnQuery('Tormenta 20 RPG'), isNull);

      const fichaCatalografica = '''
CIP-BRASIL. CATALOGAÇÃO NA PUBLICAÇÃO
Telefone: 5511999998888
CNPJ 12.345.678/0001-99
ISBN: 978-0-306-40615-7
Jambô Editora
''';
      expect(extractIsbnFromText(fichaCatalografica), '9780306406157');
      expect(
        extractIsbnFromText('Código interno 1234567890 sem prefixo'),
        isNull,
      );
    });

    test(
      'BookMetadataService prioriza Apple Books e usa Google Books / ISBN sem conflitar',
      () async {
        final requestedUrls = <Uri>[];
        const jsonHeaders = <String, String>{
          'content-type': 'application/json; charset=utf-8',
        };
        final mockClient = MockClient((request) async {
          requestedUrls.add(request.url);
          if (request.url.host == 'itunes.apple.com') {
            final term = request.url.queryParameters['term'] ?? '';
            if (term.contains('Tormenta20')) {
              return http.Response(
                jsonEncode(<String, Object?>{'results': const <Object>[]}),
                200,
                headers: jsonHeaders,
              );
            }
            return http.Response(
              jsonEncode(<String, Object?>{
                'results': <Map<String, Object?>>[
                  <String, Object?>{
                    'trackName': 'Duna',
                    'artistName': 'Frank Herbert',
                  },
                ],
              }),
              200,
              headers: jsonHeaders,
            );
          }
          if (request.url.host == 'www.googleapis.com') {
            final q = request.url.queryParameters['q'] ?? '';
            if (q == 'isbn:9780306406157') {
              return http.Response(
                jsonEncode(<String, Object?>{
                  'items': <Map<String, Object?>>[
                    <String, Object?>{
                      'volumeInfo': <String, Object?>{
                        'title': 'Tormenta20: Livro Básico',
                        'authors': <String>['Guilherme Dei Svaldi'],
                        'categories': <String>['Games & Activities'],
                      },
                    },
                  ],
                }),
                200,
                headers: jsonHeaders,
              );
            }
            if (q.contains('Duna')) {
              return http.Response(
                jsonEncode(<String, Object?>{
                  'items': <Map<String, Object?>>[
                    <String, Object?>{
                      'volumeInfo': <String, Object?>{
                        'title': 'Duna',
                        'authors': <String>['Frank Herbert'],
                      },
                    },
                    <String, Object?>{
                      'volumeInfo': <String, Object?>{
                        'title': 'Dune: Adventures in the Imperium RPG',
                        'authors': <String>['Modiphius'],
                      },
                    },
                  ],
                }),
                200,
                headers: jsonHeaders,
              );
            }
            return http.Response(
              jsonEncode(<String, Object?>{
                'items': <Map<String, Object?>>[
                  <String, Object?>{
                    'volumeInfo': <String, Object?>{
                      'title': 'Tormenta20: Edição Jogo do Ano',
                      'authors': <String>['Jambô Editora'],
                    },
                  },
                ],
              }),
              200,
              headers: jsonHeaders,
            );
          }
          return http.Response(
            jsonEncode(<String, Object?>{'docs': const <Object>[]}),
            200,
            headers: jsonHeaders,
          );
        });

        final service = BookMetadataService(client: mockClient);

        // Livro normal: Apple Books vem primeiro e duplicata idêntica do Google Books é filtrada.
        final normal = await service.searchMetadata('Duna', languageCode: 'pt-BR');
        expect(normal.first.source, 'Apple Books');
        expect(normal.first.title, 'Duna');
        expect(normal.where((c) => c.title == 'Duna').length, 1);
        expect(
          normal.any((c) => c.title == 'Dune: Adventures in the Imperium RPG'),
          isTrue,
        );

        // Livro de RPG ausente na Apple Books: encontra via Google Books.
        final rpg = await service.searchMetadata('Tormenta20', languageCode: 'pt-BR');
        expect(rpg.any((c) => c.source == 'Google Books'), isTrue);
        expect(rpg.first.title, 'Tormenta20: Edição Jogo do Ano');

        // Busca por ISBN consulta Google Books (`isbn:...`) e Open Library sem chamar Apple Books.
        requestedUrls.clear();
        final byIsbn = await service.searchMetadata('978-0-306-40615-7');
        expect(byIsbn.first.title, 'Tormenta20: Livro Básico');
        expect(
          requestedUrls.any((u) => u.host == 'itunes.apple.com'),
          isFalse,
        );
        expect(
          requestedUrls.any(
            (u) =>
                u.host == 'www.googleapis.com' &&
                u.queryParameters['q'] == 'isbn:9780306406157',
          ),
          isTrue,
        );
        expect(
          requestedUrls.any((u) => u.host == 'brasilapi.com.br'),
          isFalse,
        );
      },
    );

    test('parseBrasilApiIsbnResponse e searchMetadata suportam ISBN brasileiro (CBL)', () async {
      final parsed = parseBrasilApiIsbnResponse(
        jsonEncode(<String, Object?>{
          'isbn': '9788589134552',
          'title': 'Mutantes & Malfeitores',
          'subtitle': 'Manual do Herói',
          'authors': <String>[],
          'publisher': 'Jambô Editora',
          'synopsis': '<p>Sistema completo de super-heróis em RPG.</p>',
          'subjects': <String>['Fantasy', 'Games'],
          'year': 2013,
          'cover_url': 'https://example.com/mm3e.jpg',
        }),
      );
      expect(parsed, isNotNull);
      expect(parsed!.title, 'Mutantes & Malfeitores');
      expect(parsed.author, 'Jambô Editora');
      expect(parsed.synopsis, 'Sistema completo de super-heróis em RPG.');
      expect(parsed.publishedYear, 2013);
      expect(parsed.source, 'BrasilAPI (CBL)');
      expect(parsed.coverUrl, 'https://example.com/mm3e.jpg');

      final requestedHosts = <String>[];
      const jsonHeaders = <String, String>{
        'content-type': 'application/json; charset=utf-8',
      };
      final client = MockClient((request) async {
        requestedHosts.add(request.url.host);
        if (request.url.host == 'brasilapi.com.br') {
          return http.Response(
            jsonEncode(<String, Object?>{
              'title': 'Mutantes & Malfeitores (3ª Edição)',
              'publisher': 'Jambô Editora',
              'year': 2013,
            }),
            200,
            headers: jsonHeaders,
          );
        }
        return http.Response(
          jsonEncode(<String, Object?>{'items': const <Object>[], 'docs': const <Object>[]}),
          200,
          headers: jsonHeaders,
        );
      });

      final service = BookMetadataService(client: client);
      final results = await service.searchMetadata('978-85-89134-55-2');
      expect(requestedHosts.contains('brasilapi.com.br'), isTrue);
      expect(results.first.source, 'BrasilAPI (CBL)');
      expect(results.first.title, 'Mutantes & Malfeitores (3ª Edição)');
    });

    test('Book e LibraryController registram status Lido (>=98% e manual) e filtram Lidos', () async {
      const finishedBook = Book(
        path: '/books/lido.pdf',
        title: 'Livro Concluído',
        folderPath: '/books',
        fileSize: 500,
        modifiedAt: 1000,
        pageCount: 100,
        currentPage: 99,
        isRead: true,
        finishedAt: 1700000123000,
      );
      final restored = Book.fromMap(finishedBook.toMap());
      expect(restored.isRead, isTrue);
      expect(restored.finishedAt, 1700000123000);

      SharedPreferences.setMockInitialValues(<String, Object>{});
      final settings = SettingsController(await SettingsService.create());
      final db = _FakeShelfDatabase()
        ..books = const <Book>[
          Book(
            path: '/books/lido_auto.pdf',
            title: 'Quase Lá',
            folderPath: '/books',
            fileSize: 100,
            modifiedAt: 1,
            pageCount: 100,
            currentPage: 50,
          ),
          Book(
            path: '/books/em_progresso.pdf',
            title: 'No Meio',
            folderPath: '/books',
            fileSize: 100,
            modifiedAt: 2,
            pageCount: 100,
            currentPage: 40,
          ),
        ];

      final controller = LibraryController(settings: settings, database: db);
      await controller.initialize();

      // Antes de 98% nao marca como lido.
      await controller.updateReadingProgress(
        path: '/books/lido_auto.pdf',
        currentPage: 95,
        pageCount: 100,
      );
      expect(controller.findBookByPath('/books/lido_auto.pdf')!.isRead, isFalse);
      expect(db.lastSavedIsRead, isNull);

      // A partir de 98% (pagina 99 de 100 = 99%) classifica automaticamente como Lido.
      await controller.updateReadingProgress(
        path: '/books/lido_auto.pdf',
        currentPage: 99,
        pageCount: 100,
      );
      final autoReadBook = controller.findBookByPath('/books/lido_auto.pdf')!;
      expect(autoReadBook.isRead, isTrue);
      expect(autoReadBook.finishedAt, isNotNull);
      expect(db.lastSavedIsRead, isTrue);

      // Filtro Lidos retorna apenas os livros concluídos.
      controller.setReadOnly(true);
      expect(controller.readBooksCount, 1);
      expect(
        controller.visibleBooks.map((b) => b.title).toList(),
        <String>['Quase Lá'],
      );
    });
  });

  group('SafStorageService helpers', () {
    test('identifies content URIs and EPUB extensions including encoded URIs', () {
      const safPdf =
          'content://com.android.externalstorage.documents/tree/primary%3ALivros/document/primary%3ALivros%2FManual%20RPG.pdf';
      const safEpub =
          'content://com.android.externalstorage.documents/tree/primary%3ALivros/document/primary%3ALivros%2FDuna%20%5B2024%5D.epub';

      expect(SafStorageService.isContentUri(safPdf), isTrue);
      expect(SafStorageService.isContentUri('/storage/emulated/0/Livros/a.pdf'), isFalse);

      expect(SafStorageService.isEpubPath(safEpub), isTrue);
      expect(SafStorageService.isEpubPath(safPdf), isFalse);
      expect(SafStorageService.isEpubPath('/books/duna.EPUB'), isTrue);

      const epubBook = Book(
        path: safEpub,
        title: 'Duna',
        folderPath: 'Livros',
        fileSize: 2048,
        modifiedAt: 1700000000000,
      );
      const pdfBook = Book(
        path: safPdf,
        title: 'Manual RPG',
        folderPath: 'Livros',
        fileSize: 4096,
        modifiedAt: 1700000000000,
      );
      expect(epubBook.format, BookFormat.epub);
      expect(pdfBook.format, BookFormat.pdf);
    });

    test('formats SAF folder titles, subtitles, display paths and default titles', () {
      const internalSubfolderTree =
          'content://com.android.externalstorage.documents/tree/primary%3ADocuments%2FLivros%20RPG';
      const internalRootTree =
          'content://com.android.externalstorage.documents/tree/primary%3A';
      const sdCardTree =
          'content://com.android.externalstorage.documents/tree/1A2B-3C4D%3ABooks';
      const safDocUri =
          'content://com.android.externalstorage.documents/tree/primary%3ALivros/document/primary%3ALivros%2FMeu_Livro_De_RPG.epub';

      expect(
        SafStorageService.formatFolderTitle(internalSubfolderTree),
        'Livros RPG',
      );
      expect(
        SafStorageService.formatFolderSubtitle(internalSubfolderTree),
        'Armazenamento interno/Documents/Livros RPG',
      );
      expect(
        SafStorageService.formatFolderTitle(internalRootTree),
        'Armazenamento interno',
      );
      expect(
        SafStorageService.formatFolderSubtitle(internalRootTree),
        'Armazenamento interno',
      );
      expect(
        SafStorageService.formatFolderTitle(sdCardTree),
        'Books',
      );
      expect(
        SafStorageService.formatFolderSubtitle(sdCardTree),
        'Armazenamento externo (1A2B-3C4D)/Books',
      );
      expect(
        SafStorageService.formatDisplayPath(safDocUri),
        'Armazenamento interno/Livros/Meu_Livro_De_RPG.epub',
      );
      expect(
        SafStorageService.extractDefaultTitle(safDocUri),
        'Meu Livro De RPG',
      );

      expect(
        SafStorageService.formatFolderTitle('/home/nathan/Livros'),
        'Livros',
      );
      expect(
        SafStorageService.formatDisplayPath('/home/nathan/Livros/Guia.pdf'),
        '/home/nathan/Livros/Guia.pdf',
      );
      expect(
        SafStorageService.extractDefaultTitle('/home/nathan/Livros/Guia_RPG.pdf'),
        'Guia RPG',
      );
    });
  });
}
