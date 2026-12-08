import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:pixelreader/features/reader/widgets/reader_outline_sheet.dart';

PdfDest _dest(int page) => PdfDest(page, PdfDestCommand.xyz, null);

List<PdfOutlineNode> _sampleOutline() {
  return <PdfOutlineNode>[
    PdfOutlineNode(
      title: 'Introdução',
      dest: _dest(7),
      children: const <PdfOutlineNode>[],
    ),
    PdfOutlineNode(
      title: 'Capítulo Cinco: Talentos',
      dest: _dest(90),
      children: <PdfOutlineNode>[
        PdfOutlineNode(
          title: 'Adquirindo Talentos',
          dest: _dest(90),
          children: const <PdfOutlineNode>[],
        ),
        PdfOutlineNode(
          title: 'Descrições dos Talentos',
          dest: _dest(92),
          children: <PdfOutlineNode>[
            PdfOutlineNode(
              title: 'A - F',
              dest: _dest(92),
              children: const <PdfOutlineNode>[],
            ),
            PdfOutlineNode(
              title: 'G - L',
              dest: _dest(100),
              children: const <PdfOutlineNode>[],
            ),
          ],
        ),
      ],
    ),
    PdfOutlineNode(
      title: 'Seção sem página',
      dest: null,
      children: <PdfOutlineNode>[
        PdfOutlineNode(
          title: 'Subseção interna',
          dest: _dest(120),
          children: const <PdfOutlineNode>[],
        ),
      ],
    ),
  ];
}

void main() {
  group('ReaderOutlineSheet', () {
    testWidgets(
      'starts collapsed with only top-level chapters and displays total item count',
      (tester) async {
        final outline = _sampleOutline();

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ReaderOutlineSheet(outline: outline),
            ),
          ),
        );

        expect(find.text('Sumário'), findsOneWidget);
        expect(find.text('8 itens'), findsOneWidget);

        expect(find.text('Introdução'), findsOneWidget);
        expect(find.text('Capítulo Cinco: Talentos'), findsOneWidget);
        expect(find.text('Seção sem página'), findsOneWidget);

        // Subcapítulos ocultos inicialmente
        expect(find.text('Adquirindo Talentos'), findsNothing);
        expect(find.text('Descrições dos Talentos'), findsNothing);
        expect(find.text('A - F'), findsNothing);
        expect(find.text('Subseção interna'), findsNothing);
      },
    );

    testWidgets(
      'expands and collapses sections hierarchically via chevron',
      (tester) async {
        final outline = _sampleOutline();

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ReaderOutlineSheet(outline: outline),
            ),
          ),
        );

        // Expande "Capítulo Cinco: Talentos" (primeiro botão de expansão)
        await tester.tap(find.byTooltip('Expandir subcapítulos').first);
        await tester.pumpAndSettle();

        expect(find.text('Adquirindo Talentos'), findsOneWidget);
        expect(find.text('Descrições dos Talentos'), findsOneWidget);
        // Netos continuam ocultos
        expect(find.text('A - F'), findsNothing);
        expect(find.text('G - L'), findsNothing);

        // Expande "Descrições dos Talentos"
        await tester.tap(find.byTooltip('Expandir subcapítulos').first);
        await tester.pumpAndSettle();

        expect(find.text('A - F'), findsOneWidget);
        expect(find.text('G - L'), findsOneWidget);

        // Recolhe "Capítulo Cinco: Talentos"
        await tester.tap(find.byTooltip('Recolher subcapítulos').first);
        await tester.pumpAndSettle();

        expect(find.text('Adquirindo Talentos'), findsNothing);
        expect(find.text('Descrições dos Talentos'), findsNothing);
        expect(find.text('A - F'), findsNothing);
      },
    );

    testWidgets(
      'tapping a node title with dest pops with that node',
      (tester) async {
        final outline = _sampleOutline();
        PdfOutlineNode? selected;

        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () async {
                      selected = await ReaderOutlineSheet.show(
                        context,
                        outline: outline,
                        currentPage: 95,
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
        await tester.pumpAndSettle();

        await tester.tap(find.text('Capítulo Cinco: Talentos'));
        await tester.pumpAndSettle();

        expect(selected, isNotNull);
        expect(selected!.title, 'Capítulo Cinco: Talentos');
        expect(selected!.dest?.pageNumber, 90);
      },
    );

    testWidgets(
      'tapping a parent node without dest expands/collapses instead of popping',
      (tester) async {
        final outline = _sampleOutline();
        var popped = false;

        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () async {
                      await ReaderOutlineSheet.show(
                        context,
                        outline: outline,
                      );
                      popped = true;
                    },
                    child: const Text('Abrir'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Abrir'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Seção sem página'));
        await tester.pumpAndSettle();

        expect(popped, isFalse);
        expect(find.text('Subseção interna'), findsOneWidget);

        await tester.tap(find.text('Seção sem página'));
        await tester.pumpAndSettle();

        expect(popped, isFalse);
        expect(find.text('Subseção interna'), findsNothing);
      },
    );

    testWidgets(
      'expand all and collapse all header button toggles entire tree',
      (tester) async {
        final outline = _sampleOutline();

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ReaderOutlineSheet(outline: outline),
            ),
          ),
        );

        await tester.tap(find.byTooltip('Expandir tudo'));
        await tester.pumpAndSettle();

        expect(find.text('Adquirindo Talentos'), findsOneWidget);
        expect(find.text('Descrições dos Talentos'), findsOneWidget);
        expect(find.text('A - F'), findsOneWidget);
        expect(find.text('G - L'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Subseção interna'),
          100,
          scrollable: find.byType(Scrollable).last,
        );
        expect(find.text('Subseção interna'), findsOneWidget);

        await tester.tap(find.byTooltip('Recolher tudo'));
        await tester.pumpAndSettle();

        expect(find.text('Adquirindo Talentos'), findsNothing);
        expect(find.text('A - F'), findsNothing);
        expect(find.text('Subseção interna'), findsNothing);
      },
    );

    testWidgets('empty outline shows empty state message', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ReaderOutlineSheet(outline: <PdfOutlineNode>[]),
          ),
        ),
      );

      expect(
        find.text('Este PDF não possui sumário embutido'),
        findsOneWidget,
      );
    });
  });
}
