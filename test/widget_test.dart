import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:pixelreader/app.dart';
import 'package:pixelreader/controllers/library_controller.dart';
import 'package:pixelreader/controllers/settings_controller.dart';
import 'package:pixelreader/core/services/settings_service.dart';
import 'package:pixelreader/core/theme/app_theme.dart';
import 'package:pixelreader/features/reader/jump_history.dart';
import 'package:pixelreader/features/reader/reader_screen.dart';
import 'package:pixelreader/models/book.dart';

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
        lastReadAt: 1700000050000,
        coverPath: '/tmp/cover.png',
        isFavorite: true,
      );

      final restored = Book.fromMap(original.toMap());
      expect(restored.id, original.id);
      expect(restored.path, original.path);
      expect(restored.title, original.title);
      expect(restored.pageCount, original.pageCount);
      expect(restored.currentPage, original.currentPage);
      expect(restored.coverPath, original.coverPath);
      expect(restored.isFavorite, isTrue);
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

    expect(find.text('PixelReader'), findsOneWidget);
    expect(find.text('Biblioteca'), findsOneWidget);
    expect(find.text('Pastas'), findsOneWidget);
    expect(find.text('Ajustes'), findsOneWidget);

    await tester.tap(find.text('Ajustes'));
    await tester.pump();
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
}
