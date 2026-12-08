import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../controllers/library_controller.dart';
import '../../controllers/settings_controller.dart';
import '../../core/database/app_database.dart';
import '../../core/services/book_metadata_service.dart';
import '../../core/services/collection_cover_service.dart';
import '../../core/services/saf_storage_service.dart';
import '../../models/book.dart';
import '../../models/reading_annotation.dart';
import '../reader/epub_reader_screen.dart';
import '../reader/reader_screen.dart';
import '../reader/widgets/dictionary_sheet.dart';
import '../reader/widgets/reader_annotations_sheet.dart';
import '../shelves/shelves_screen.dart';
import 'widgets/book_cover.dart';

String _formatShortDate(int millis) {
  final dt = DateTime.fromMillisecondsSinceEpoch(millis);
  final day = dt.day.toString().padLeft(2, '0');
  final month = dt.month.toString().padLeft(2, '0');
  return '$day/$month/${dt.year}';
}

/// Oculta o livro da biblioteca preservando o arquivo físico no aparelho
/// e oferece desfazer rápido pela SnackBar.
Future<void> hideBookWithUndo(
  BuildContext context, {
  required Book book,
  required LibraryController libraryController,
}) async {
  await libraryController.hideBook(book);
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(
      SnackBar(
        content: Text('"${book.title}" oculto da biblioteca.'),
        action: SnackBarAction(
          label: 'Desfazer',
          onPressed: () {
            libraryController.restoreHiddenBook(book);
          },
        ),
      ),
    );
}

/// Pede confirmação explícita antes de apagar o arquivo físico do telefone.
Future<bool> confirmAndDeleteBookFromDevice(
  BuildContext context, {
  required Book book,
  required LibraryController libraryController,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Excluir arquivo do aparelho?'),
      content: Text(
        'O arquivo "${book.title}" (${book.formattedSize}) será apagado permanentemente do armazenamento do telefone.\n\nSe quiser apenas tirá-lo da lista do app sem apagar o arquivo, use "Ocultar da biblioteca".',
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(dialogContext).colorScheme.error,
            foregroundColor: Theme.of(dialogContext).colorScheme.onError,
          ),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Excluir do aparelho'),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return false;

  final error = await libraryController.deleteBookFromDevice(book);
  if (!context.mounted) return error == null;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        error ?? 'Arquivo "${book.title}" excluído do aparelho.',
      ),
    ),
  );
  return error == null;
}

/// Tela de detalhes do livro: exibe metadados, sinopse, busca online
/// (Google Books + Open Library) e seleção de capas alternativas offline.
class BookDetailsScreen extends StatefulWidget {
  const BookDetailsScreen({
    super.key,
    required this.bookPath,
    required this.settingsController,
    required this.libraryController,
    this.initialBook,
    BookMetadataService? metadataService,
  }) : _metadataService = metadataService;

  final String bookPath;
  final SettingsController settingsController;
  final LibraryController libraryController;
  final Book? initialBook;
  final BookMetadataService? _metadataService;

  @override
  State<BookDetailsScreen> createState() => _BookDetailsScreenState();
}

class _BookDetailsScreenState extends State<BookDetailsScreen> {
  late final BookMetadataService _metadataService;
  bool _isBusy = false;
  List<BookBookmark> _bookmarks = const <BookBookmark>[];
  List<BookQuote> _quotes = const <BookQuote>[];

  @override
  void initState() {
    super.initState();
    _metadataService = widget._metadataService ?? BookMetadataService();
    _loadAnnotations();
  }

  Future<void> _loadAnnotations() async {
    final current = _currentBook;
    if (current == null) return;
    try {
      final results = await Future.wait<dynamic>(<Future<dynamic>>[
        AppDatabase.instance.getBookmarksForBook(
          current.path,
          fingerprint: current.fingerprint,
        ),
        AppDatabase.instance.getQuotesForBook(
          current.path,
          fingerprint: current.fingerprint,
        ),
      ]);
      if (!mounted) return;
      setState(() {
        _bookmarks = results[0] as List<BookBookmark>;
        _quotes = results[1] as List<BookQuote>;
      });
    } catch (_) {
    }
  }

  Book? get _currentBook =>
      widget.libraryController.findBookByPath(widget.bookPath) ??
      widget.initialBook;

  Future<void> _openReader(Book book) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => book.format == BookFormat.epub
            ? EpubReaderScreen(
                book: book,
                settingsController: widget.settingsController,
                libraryController: widget.libraryController,
              )
            : ReaderScreen(
                book: book,
                settingsController: widget.settingsController,
                libraryController: widget.libraryController,
              ),
      ),
    );
    await _loadAnnotations();
  }

  Future<void> _openAnnotations(Book book) async {
    final unit = book.format == BookFormat.epub ? 'Capítulo' : 'Página';
    await ReaderAnnotationsSheet.show(
      context,
      bookTitle: book.title,
      unitLabel: unit,
      currentPage: book.currentPage,
      isCurrentPageBookmarked:
          _bookmarks.any((b) => b.pageNumber == book.currentPage),
      bookmarks: _bookmarks,
      quotes: _quotes,
      onToggleCurrentBookmark: () async {
        BookBookmark? match;
        for (final b in _bookmarks) {
          if (b.pageNumber == book.currentPage) {
            match = b;
            break;
          }
        }
        if (match != null && match.id != null) {
          await AppDatabase.instance.deleteBookmark(match.id!);
        } else {
          await AppDatabase.instance.insertBookmark(
            BookBookmark(
              bookPath: book.path,
              bookFingerprint: book.fingerprint,
              pageNumber: book.currentPage,
              label: '$unit ${book.currentPage}',
              createdAt: DateTime.now().millisecondsSinceEpoch,
            ),
          );
        }
        await _loadAnnotations();
        return _bookmarks;
      },
      onJumpToPage: (targetPage) {
        _openReader(book.copyWith(currentPage: targetPage));
      },
      onDeleteBookmark: (bookmark) async {
        if (bookmark.id != null) {
          await AppDatabase.instance.deleteBookmark(bookmark.id!);
        }
        await _loadAnnotations();
        return _bookmarks;
      },
      onAddManualQuote: (editorResult) async {
        await AppDatabase.instance.insertQuote(
          BookQuote(
            bookPath: book.path,
            bookFingerprint: book.fingerprint,
            pageNumber: book.currentPage,
            quoteText: editorResult.quoteText,
            note: editorResult.note,
            color: editorResult.color,
            createdAt: DateTime.now().millisecondsSinceEpoch,
          ),
        );
        await _loadAnnotations();
        return _quotes;
      },
      onUpdateQuote: (quote, editorResult) async {
        if (quote.id != null) {
          await AppDatabase.instance.updateQuote(
            id: quote.id!,
            note: editorResult.note,
            color: editorResult.color,
          );
        }
        await _loadAnnotations();
        return _quotes;
      },
      onDeleteQuote: (quote) async {
        if (quote.id != null) {
          await AppDatabase.instance.deleteQuote(quote.id!);
        }
        await _loadAnnotations();
        return _quotes;
      },
      onOpenDictionary: () => DictionarySheet.show(context, initialWord: ''),
    );
  }

  Future<void> _editBookSeries(Book book) async {
    final seriesController = TextEditingController(text: book.series ?? '');
    final indexController = TextEditingController(
      text: book.seriesIndex == null
          ? ''
          : (book.seriesIndex! == book.seriesIndex!.roundToDouble()
              ? book.seriesIndex!.toInt().toString()
              : book.seriesIndex!.toString()),
    );

    final action = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Série do livro'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TextField(
              controller: seriesController,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Nome da série',
                hintText: 'Ex.: As Crônicas de Gelo e Fogo',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: indexController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Número do livro (opcional)',
                hintText: 'Ex.: 1',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ],
        ),
        actions: <Widget>[
          if (book.series != null && book.series!.isNotEmpty)
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop('clear'),
              child: const Text('Remover'),
            ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop('save'),
            child: const Text('Salvar'),
          ),
        ],
      ),
    );

    final rawSeries = seriesController.text.trim();
    final rawIndex = indexController.text.trim().replaceAll(',', '.');
    seriesController.dispose();
    indexController.dispose();

    if (!mounted || action == null) return;
    if (action == 'clear' || rawSeries.isEmpty) {
      await widget.libraryController.updateBookMetadata(
        path: book.path,
        title: book.title,
        author: book.author,
        synopsis: book.synopsis,
        genre: book.genre,
        clearSeries: true,
        publishedYear: book.publishedYear,
        rating: book.rating,
        ratingsCount: book.ratingsCount,
      );
      return;
    }

    final parsedIndex = double.tryParse(rawIndex);
    await widget.libraryController.updateBookMetadata(
      path: book.path,
      title: book.title,
      author: book.author,
      synopsis: book.synopsis,
      genre: book.genre,
      series: rawSeries,
      seriesIndex: parsedIndex,
      publishedYear: book.publishedYear,
      rating: book.rating,
      ratingsCount: book.ratingsCount,
    );
  }

  Future<String?> _detectPdfIsbn(Book book) async {
    if (book.format != BookFormat.pdf) return null;
    PdfDocument? doc;
    try {
      final readablePath = await SafStorageService.resolveReadablePath(
        book.path,
        fileSize: book.fileSize,
        modifiedAt: book.modifiedAt,
      );
      doc = await PdfDocument.openFile(readablePath);
      final limit = doc.pages.length < 8 ? doc.pages.length : 8;
      for (var i = 0; i < limit; i++) {
        final rawText = await doc.pages[i].loadText();
        final text = rawText?.fullText ?? '';
        final isbn = extractIsbnFromText(text);
        if (isbn != null) return isbn;
      }
    } catch (_) {
    } finally {
      await doc?.dispose();
    }
    return null;
  }

  Future<void> _pickGalleryCover(Book book) async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    try {
      final savedPath = await CollectionCoverService.pickAndSaveCollectionCover(
        prefix: 'book',
        id: book.id ?? book.path.hashCode.abs(),
        previousPath: book.customCoverPath,
      );
      if (savedPath != null) {
        await widget.libraryController.updateCustomCoverPath(
          path: book.path,
          customCoverPath: savedPath,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Capa personalizada aplicada!')),
          );
        }
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Não foi possível aplicar a imagem da galeria.'),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isBusy = false);
      }
    }
  }

  Future<void> _openManualMetadataEditor(Book book) async {
    final titleController = TextEditingController(text: book.title);
    final authorController = TextEditingController(text: book.author ?? '');
    final seriesController = TextEditingController(text: book.series ?? '');
    final seriesIndexController = TextEditingController(
      text: book.seriesIndex == null
          ? ''
          : (book.seriesIndex! == book.seriesIndex!.roundToDouble()
              ? book.seriesIndex!.toInt().toString()
              : book.seriesIndex!.toString()),
    );
    final genreController = TextEditingController(text: book.genre ?? '');
    final yearController = TextEditingController(
      text: book.publishedYear?.toString() ?? '',
    );
    final synopsisController = TextEditingController(text: book.synopsis ?? '');

    const quickGenres = <String>[
      'RPG',
      'Fantasia',
      'Ficção científica',
      'Suspense',
      'Terror',
      'Romance',
      'Aventura',
    ];

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) {
        final bottomInset = MediaQuery.viewInsetsOf(sheetContext).bottom +
            MediaQuery.paddingOf(sheetContext).bottom;
        return StatefulBuilder(
          builder: (context, setModalState) {
            final currentGenres = extractBookGenres(genreController.text)
                .map((g) => g.toLowerCase())
                .toSet();
            return Padding(
              padding: EdgeInsets.fromLTRB(20, 4, 20, 16 + bottomInset),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(
                      'Editar detalhes do livro',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontFamily: 'serif',
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: titleController,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        labelText: 'Título',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: authorController,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Autor / Editora',
                        hintText: 'Ex.: Wizards of the Coast, Jambô',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: <Widget>[
                        Expanded(
                          flex: 3,
                          child: TextField(
                            controller: seriesController,
                            textCapitalization: TextCapitalization.words,
                            decoration: const InputDecoration(
                              labelText: 'Série / Sistema',
                              hintText: 'Ex.: D&D 5e, Tormenta20',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 1,
                          child: TextField(
                            controller: seriesIndexController,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Nº',
                              hintText: '1',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: genreController,
                      onChanged: (_) => setModalState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Gênero(s)',
                        hintText: 'Ex.: RPG, Fantasia',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: quickGenres.map((genre) {
                        final selected =
                            currentGenres.contains(genre.toLowerCase());
                        return FilterChip(
                          label: Text(genre),
                          selected: selected,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) {
                            final list = genreController.text
                                .split(',')
                                .map((e) => e.trim())
                                .where((e) => e.isNotEmpty)
                                .toList(growable: true);
                            final idx = list.indexWhere(
                              (e) => e.toLowerCase() == genre.toLowerCase(),
                            );
                            if (idx >= 0) {
                              list.removeAt(idx);
                            } else {
                              list.add(genre);
                            }
                            genreController.text = list.join(', ');
                            setModalState(() {});
                          },
                        );
                      }).toList(growable: false),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: yearController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Ano de publicação',
                        hintText: 'Ex.: 2024',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: synopsisController,
                      maxLines: 4,
                      minLines: 2,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        labelText: 'Sinopse / Descrição',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(sheetContext).pop(false);
                        _pickGalleryCover(book);
                      },
                      icon: const Icon(Icons.add_photo_alternate_outlined),
                      label: const Text('Escolher capa da galeria'),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: <Widget>[
                        TextButton(
                          onPressed: () =>
                              Navigator.of(sheetContext).pop(false),
                          child: const Text('Cancelar'),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: () =>
                              Navigator.of(sheetContext).pop(true),
                          child: const Text('Salvar'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    final nextTitle = titleController.text.trim();
    final nextAuthor = authorController.text.trim();
    final nextSeries = seriesController.text.trim();
    final nextSeriesIndex = double.tryParse(
      seriesIndexController.text.trim().replaceAll(',', '.'),
    );
    final nextGenre = genreController.text.trim();
    final nextYear = int.tryParse(yearController.text.trim());
    final nextSynopsis = synopsisController.text.trim();

    titleController.dispose();
    authorController.dispose();
    seriesController.dispose();
    seriesIndexController.dispose();
    genreController.dispose();
    yearController.dispose();
    synopsisController.dispose();

    if (saved != true || !mounted) return;
    await widget.libraryController.updateBookMetadata(
      path: book.path,
      title: nextTitle.isEmpty ? book.title : nextTitle,
      author: nextAuthor.isEmpty ? null : nextAuthor,
      synopsis: nextSynopsis.isEmpty ? null : nextSynopsis,
      genre: nextGenre.isEmpty ? null : nextGenre,
      series: nextSeries.isEmpty ? null : nextSeries,
      seriesIndex: nextSeries.isEmpty ? null : nextSeriesIndex,
      clearSeries: nextSeries.isEmpty,
      publishedYear: nextYear,
      rating: book.rating,
      ratingsCount: book.ratingsCount,
    );

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Detalhes do livro atualizados.')),
      );
    }
  }

  Future<void> _openMetadataSearchSheet(Book book) async {
    final selected = await BookMetadataSearchSheet.show(
      context,
      initialQuery: cleanSearchQueryFromFilename(book.title),
      metadataService: _metadataService,
      detectedIsbnFuture: _detectPdfIsbn(book),
    );
    if (selected == null || !mounted) return;

    setState(() => _isBusy = true);
    try {
      final resolved = selected.rating == null
          ? await _metadataService.enrichCandidateRating(selected)
          : selected;

      await widget.libraryController.updateBookMetadata(
        path: book.path,
        title: resolved.title,
        author: resolved.author ?? book.author,
        synopsis: resolved.synopsis ?? book.synopsis,
        genre: resolved.genre ?? book.genre,
        series: resolved.series ?? book.series,
        seriesIndex: resolved.seriesIndex ?? book.seriesIndex,
        publishedYear: resolved.publishedYear ?? book.publishedYear,
        rating: resolved.rating ?? book.rating,
        ratingsCount: resolved.ratingsCount ?? book.ratingsCount,
        coverUrl: resolved.coverUrl,
      );

      if (resolved.coverUrl != null && resolved.coverUrl!.isNotEmpty) {
        final savedCover = await _metadataService.downloadAndSaveCustomCover(
          bookPath: book.path,
          imageUrl: resolved.coverUrl!,
          previousCustomCoverPath: book.customCoverPath,
        );
        if (savedCover != null) {
          await widget.libraryController.updateCustomCoverPath(
            path: book.path,
            customCoverPath: savedCover,
          );
        }
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Metadados atualizados com sucesso.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Não foi possível salvar os metadados.'),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isBusy = false);
      }
    }
  }

  Future<void> _openAlternativeCoversSheet(Book book) async {
    final queryParts = <String>[
      cleanSearchQueryFromFilename(book.title),
      if (book.author != null && book.author!.trim().isNotEmpty)
        book.author!.trim(),
    ];

    final selected = await showModalBottomSheet<AlternativeCoverOption>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => _AlternativeCoversSheet(
        initialQuery: queryParts.join(' '),
        metadataService: _metadataService,
        onPickFromGallery: () {
          Navigator.of(sheetContext).pop();
          _pickGalleryCover(book);
        },
      ),
    );
    if (selected == null || !mounted) return;

    setState(() => _isBusy = true);
    try {
      final savedPath = await _metadataService.downloadAndSaveCustomCover(
        bookPath: book.path,
        imageUrl: selected.imageUrl,
        previousCustomCoverPath: book.customCoverPath,
      );
      if (savedPath != null) {
        await widget.libraryController.updateCustomCoverPath(
          path: book.path,
          customCoverPath: savedPath,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Capa alternativa aplicada!')),
          );
        }
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Não foi possível baixar essa capa.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Erro ao baixar capa alternativa.')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isBusy = false);
      }
    }
  }

  Future<void> _showCoverPreview(Book book) async {
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black87,
      builder: (dialogContext) {
        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: EdgeInsets.zero,
          child: Stack(
            children: <Widget>[
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => Navigator.of(dialogContext).pop(),
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: GestureDetector(
                        onTap: () {},
                        child: InteractiveViewer(
                          minScale: 0.8,
                          maxScale: 4.0,
                          child: SizedBox(
                            width: 300,
                            height: 440,
                            child: BookCover(
                              book: book,
                              borderRadius: 12,
                              cacheWidth: 900,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              SafeArea(
                child: Align(
                  alignment: Alignment.topRight,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: IconButton.filled(
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.black54,
                        foregroundColor: Colors.white,
                      ),
                      tooltip: 'Fechar visualização',
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _restoreOriginalCover(Book book) async {
    await _metadataService.deleteCustomCoverFile(book.customCoverPath);
    await widget.libraryController.updateCustomCoverPath(
      path: book.path,
      customCoverPath: null,
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Capa original restaurada.')),
      );
    }
  }

  Future<void> _clearBookMetadata(Book book) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Excluir metadados'),
        content: const Text(
          'Remover autor, sinopse, gênero, ano, avaliações e capa baixada? O título voltará ao nome do arquivo.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Excluir'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _isBusy = true);
    try {
      await _metadataService.deleteCustomCoverFile(book.customCoverPath);
      await widget.libraryController.clearBookMetadata(
        path: book.path,
        defaultTitle: SafStorageService.extractDefaultTitle(book.path),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Metadados excluídos.')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isBusy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return AnimatedBuilder(
      animation: widget.libraryController,
      builder: (context, _) {
        final book = _currentBook;
        if (book == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Detalhes')),
            body: const Center(child: Text('Livro não encontrado.')),
          );
        }

        final unit = book.format == BookFormat.epub ? 'Capítulo' : 'Página';
        final progressText = book.hasStarted && book.pageCount > 0
            ? '$unit ${book.currentPage} de ${book.pageCount} (${book.progressPercent}%)'
            : (book.hasStarted ? '$unit ${book.currentPage}' : 'Não iniciado');

        return Scaffold(
          appBar: AppBar(
            title: const Text('Detalhes do livro'),
            actions: <Widget>[
              IconButton(
                tooltip: 'Editar detalhes manualmente',
                onPressed: _isBusy ? null : () => _openManualMetadataEditor(book),
                icon: const Icon(Icons.edit_outlined),
              ),
              IconButton(
                tooltip: 'Prateleiras',
                onPressed: () => showBookShelvesSheet(
                  context: context,
                  book: book,
                  libraryController: widget.libraryController,
                ),
                icon: const Icon(Icons.collections_bookmark_outlined),
              ),
              IconButton(
                tooltip: book.isFavorite ? 'Remover favorito' : 'Favoritar',
                onPressed: () => widget.libraryController.toggleFavorite(book),
                icon: Icon(
                  book.isFavorite
                      ? Icons.star_rounded
                      : Icons.star_border_rounded,
                ),
              ),
            ],
          ),
          body: Stack(
            children: <Widget>[
              ListView(
                padding: EdgeInsets.fromLTRB(
                  20,
                  12,
                  20,
                  32 + MediaQuery.paddingOf(context).bottom,
                ),
                children: <Widget>[
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: <Widget>[
                      SizedBox(
                        width: 196,
                        height: 288,
                        child: GestureDetector(
                          onTap: () => _showCoverPreview(book),
                          child: BookCover(
                            book: book,
                            borderRadius: 12,
                            cacheWidth: 600,
                            onCoverResolved: (coverPath) {
                              widget.libraryController.updateCoverPath(
                                path: book.path,
                                coverPath: coverPath,
                              );
                            },
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: colorScheme.primary.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          book.formatLabel,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colorScheme.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        book.title,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleLarge?.copyWith(
                          height: 1.25,
                        ),
                      ),
                      if (book.author != null &&
                          book.author!.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 6),
                        Text(
                          book.author!,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color:
                                colorScheme.onSurface.withValues(alpha: 0.8),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                      if (book.publishedYear != null ||
                          book.rating != null) ...<Widget>[
                        const SizedBox(height: 8),
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 12,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: <Widget>[
                            if (book.publishedYear != null)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Icon(
                                    Icons.calendar_today_outlined,
                                    size: 14,
                                    color: colorScheme.onSurface
                                        .withValues(alpha: 0.65),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    '${book.publishedYear}',
                                    style: theme.textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            if (book.rating != null)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  const Icon(
                                    Icons.star_rounded,
                                    size: 16,
                                    color: Color(0xFFD49A2A),
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    book.ratingsCount != null &&
                                            book.ratingsCount! > 0
                                        ? '${book.rating!.toStringAsFixed(1)} (${book.ratingsCount})'
                                        : book.rating!.toStringAsFixed(1),
                                    style:
                                        theme.textTheme.bodySmall?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          if (localizeGenresToPortuguese(book.genre)
                              case final localizedGenre?)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: colorScheme.secondary
                                    .withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                localizedGenre,
                                textAlign: TextAlign.center,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: colorScheme.secondary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          InkWell(
                            borderRadius: BorderRadius.circular(20),
                            onTap: () => _editBookSeries(book),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: book.formattedSeries != null
                                    ? colorScheme.primary
                                        .withValues(alpha: 0.12)
                                    : colorScheme.surfaceContainerLow,
                                borderRadius: BorderRadius.circular(20),
                                border: book.formattedSeries == null
                                    ? Border.all(
                                        color: colorScheme.outline
                                            .withValues(alpha: 0.45),
                                      )
                                    : null,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Icon(
                                    Icons.auto_awesome_motion_outlined,
                                    size: 14,
                                    color: book.formattedSeries != null
                                        ? colorScheme.primary
                                        : colorScheme.onSurface
                                            .withValues(alpha: 0.7),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    book.formattedSeries ?? 'Definir série',
                                    style:
                                        theme.textTheme.labelMedium?.copyWith(
                                      color: book.formattedSeries != null
                                          ? colorScheme.primary
                                          : colorScheme.onSurface
                                              .withValues(alpha: 0.78),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          InkWell(
                            borderRadius: BorderRadius.circular(20),
                            onTap: () =>
                                widget.libraryController.toggleBookRead(book),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: book.isRead
                                    ? colorScheme.primary
                                        .withValues(alpha: 0.14)
                                    : colorScheme.surfaceContainerLow,
                                borderRadius: BorderRadius.circular(20),
                                border: book.isRead
                                    ? null
                                    : Border.all(
                                        color: colorScheme.outline
                                            .withValues(alpha: 0.45),
                                      ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Icon(
                                    book.isRead
                                        ? Icons.check_circle_rounded
                                        : Icons.check_circle_outline_rounded,
                                    size: 14,
                                    color: book.isRead
                                        ? colorScheme.primary
                                        : colorScheme.onSurface
                                            .withValues(alpha: 0.7),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    book.isRead
                                        ? (book.finishedAt != null
                                            ? 'Lido • ${_formatShortDate(book.finishedAt!)}'
                                            : 'Lido')
                                        : 'Marcar como lido',
                                    style:
                                        theme.textTheme.labelMedium?.copyWith(
                                      color: book.isRead
                                          ? colorScheme.primary
                                          : colorScheme.onSurface
                                              .withValues(alpha: 0.78),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () => _openReader(book),
                      icon: const Icon(Icons.menu_book_rounded),
                      label: Text(
                        book.hasStarted ? 'Continuar lendo' : 'Abrir livro',
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 12,
                            ),
                          ),
                          onPressed: _isBusy
                              ? null
                              : () => _openMetadataSearchSheet(book),
                          icon: const Icon(Icons.travel_explore_rounded, size: 18),
                          label: const FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              'Buscar metadados',
                              maxLines: 1,
                              softWrap: false,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 12,
                            ),
                          ),
                          onPressed: _isBusy
                              ? null
                              : () => _openAlternativeCoversSheet(book),
                          icon: const Icon(Icons.photo_library_outlined, size: 18),
                          label: const FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              'Capas alternativas',
                              maxLines: 1,
                              softWrap: false,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_bookmarks.isNotEmpty || _quotes.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 16),
                    Card(
                      child: ListTile(
                        leading: Icon(
                          Icons.bookmarks_outlined,
                          color: colorScheme.primary,
                        ),
                        title: const Text('Marcadores e citações'),
                        subtitle: Text(
                          '${_bookmarks.length} ${_bookmarks.length == 1 ? 'marcador' : 'marcadores'} • '
                          '${_quotes.length} ${_quotes.length == 1 ? 'citação' : 'citações'}',
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => _openAnnotations(book),
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  Text(
                    'Sinopse',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontFamily: 'serif',
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        (book.synopsis != null && book.synopsis!.isNotEmpty)
                            ? cleanHtmlSynopsis(book.synopsis!)
                            : 'Nenhuma sinopse salva ainda. Toque em "Buscar metadados" para puxar autor, ano, avaliações e sinopse automaticamente.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          height: 1.5,
                          color: (book.synopsis != null &&
                                  book.synopsis!.isNotEmpty)
                              ? colorScheme.onSurface
                              : colorScheme.onSurface.withValues(alpha: 0.68),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'Informações do arquivo',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontFamily: 'serif',
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Card(
                    child: Column(
                      children: <Widget>[
                        ListTile(
                          dense: true,
                          leading: const Icon(Icons.trending_up_rounded),
                          title: const Text('Progresso'),
                          trailing: Text(progressText),
                        ),
                        const Divider(height: 1),
                        ListTile(
                          dense: true,
                          leading: const Icon(Icons.folder_outlined),
                          title: const Text('Pasta'),
                          trailing: Text(book.folderName),
                        ),
                        const Divider(height: 1),
                        ListTile(
                          dense: true,
                          leading: const Icon(Icons.data_usage_rounded),
                          title: const Text('Tamanho'),
                          trailing: Text(book.formattedSize),
                        ),
                        const Divider(height: 1),
                        ListTile(
                          dense: true,
                          leading: const Icon(Icons.insert_drive_file_outlined),
                          title: const Text('Caminho'),
                          subtitle: Text(
                            SafStorageService.formatDisplayPath(book.path),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if ((book.customCoverPath != null &&
                          book.customCoverPath!.isNotEmpty) ||
                      book.hasCustomMetadata) ...<Widget>[
                    const SizedBox(height: 20),
                    if (book.customCoverPath != null &&
                        book.customCoverPath!.isNotEmpty)
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: _isBusy
                              ? null
                              : () => _restoreOriginalCover(book),
                          icon: const Icon(Icons.restore_rounded, size: 18),
                          label: const Text('Restaurar capa original'),
                        ),
                      ),
                    if (book.customCoverPath != null &&
                        book.customCoverPath!.isNotEmpty &&
                        book.hasCustomMetadata)
                      const SizedBox(height: 10),
                      if (book.hasCustomMetadata)
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: colorScheme.error,
                              side: BorderSide(
                                color: colorScheme.error.withValues(alpha: 0.45),
                              ),
                            ),
                            onPressed: _isBusy
                                ? null
                                : () => _clearBookMetadata(book),
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              size: 18,
                            ),
                            label: const Text('Excluir metadados'),
                          ),
                        ),
                    ],
                    const SizedBox(height: 20),
                    const Divider(height: 1),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: _isBusy
                            ? null
                            : () async {
                                final navigator = Navigator.of(context);
                                await hideBookWithUndo(
                                  context,
                                  book: book,
                                  libraryController: widget.libraryController,
                                );
                                if (mounted) {
                                  navigator.pop();
                                }
                              },
                        icon: const Icon(Icons.visibility_off_outlined, size: 18),
                        label: const Text('Ocultar da biblioteca'),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: colorScheme.error,
                          side: BorderSide(
                            color: colorScheme.error.withValues(alpha: 0.45),
                          ),
                        ),
                        onPressed: _isBusy
                            ? null
                            : () async {
                                final navigator = Navigator.of(context);
                                final deleted = await confirmAndDeleteBookFromDevice(
                                  context,
                                  book: book,
                                  libraryController: widget.libraryController,
                                );
                                if (deleted && mounted) {
                                  navigator.pop();
                                }
                              },
                        icon: const Icon(
                          Icons.delete_forever_outlined,
                          size: 18,
                        ),
                        label: const Text('Excluir arquivo do aparelho'),
                      ),
                    ),
                ],
              ),
              if (_isBusy)
                Positioned.fill(
                  child: Container(
                    color: Colors.black26,
                    alignment: Alignment.center,
                    child: const CircularProgressIndicator(),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class BookMetadataSearchSheet extends StatefulWidget {
  const BookMetadataSearchSheet({
    super.key,
    required this.initialQuery,
    required this.metadataService,
    this.detectedIsbnFuture,
  });

  static Future<BookMetadataCandidate?> show(
    BuildContext context, {
    required String initialQuery,
    required BookMetadataService metadataService,
    Future<String?>? detectedIsbnFuture,
  }) {
    return showModalBottomSheet<BookMetadataCandidate>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => BookMetadataSearchSheet(
        initialQuery: initialQuery,
        metadataService: metadataService,
        detectedIsbnFuture: detectedIsbnFuture,
      ),
    );
  }

  final String initialQuery;
  final BookMetadataService metadataService;
  final Future<String?>? detectedIsbnFuture;

  @override
  State<BookMetadataSearchSheet> createState() => _BookMetadataSearchSheetState();
}

class _BookMetadataSearchSheetState extends State<BookMetadataSearchSheet> {
  late final TextEditingController _controller;
  List<BookMetadataCandidate> _results = const <BookMetadataCandidate>[];
  bool _isLoading = true;
  String? _detectedIsbn;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialQuery);
    widget.detectedIsbnFuture?.then((isbn) {
      if (!mounted || isbn == null) return;
      setState(() {
        _detectedIsbn = isbn;
      });
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _search();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final query = _controller.text.trim();
    if (query.isEmpty) {
      setState(() {
        _results = const <BookMetadataCandidate>[];
        _isLoading = false;
      });
      return;
    }

    setState(() => _isLoading = true);
    final items = await widget.metadataService.searchMetadata(query);
    if (!mounted) return;
    setState(() {
      _results = items;
      _isLoading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.78,
      minChildSize: 0.45,
      maxChildSize: 0.94,
      builder: (context, scrollController) {
        return Column(
          children: <Widget>[
            const SizedBox(height: 10),
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: colorScheme.outline.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => _search(),
                      decoration: const InputDecoration(
                        hintText: 'Título, autor ou ISBN...',
                        isDense: true,
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.search_rounded),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _isLoading ? null : _search,
                    child: const Text('Buscar'),
                  ),
                ],
              ),
            ),
            if (_detectedIsbn != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: ActionChip(
                    avatar: const Icon(Icons.qr_code_2_rounded, size: 16),
                    label: Text('ISBN detectado: $_detectedIsbn • Buscar'),
                    onPressed: _isLoading
                        ? null
                        : () {
                            _controller.text = _detectedIsbn!;
                            _search();
                          },
                  ),
                ),
              ),
            const Divider(height: 1),
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _results.isEmpty
                      ? const Center(
                          child: Padding(
                            padding: EdgeInsets.all(24),
                            child: Text(
                              'Nenhum resultado encontrado. Tente simplificar o nome ou incluir o autor.',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        )
                      : ListView.separated(
                          controller: scrollController,
                          padding: EdgeInsets.only(bottom: 16 + bottomInset),
                          itemCount: _results.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (context, index) {
                            final item = _results[index];
                            final metaParts = <String>[
                              if (item.author != null) item.author!,
                              if (item.series != null)
                                item.seriesIndex != null
                                    ? 'Série: ${item.series!} #${item.seriesIndex == item.seriesIndex!.roundToDouble() ? item.seriesIndex!.toInt() : item.seriesIndex}'
                                    : 'Série: ${item.series!}',
                              if (item.genre != null) item.genre!,
                              if (item.publishedYear != null)
                                '${item.publishedYear}',
                              if (item.rating != null)
                                '★ ${item.rating!.toStringAsFixed(1)}',
                              item.source,
                            ];

                            return ListTile(
                              leading: item.coverUrl != null
                                  ? ClipRRect(
                                      borderRadius: BorderRadius.circular(4),
                                      child: Image.network(
                                        item.coverUrl!,
                                        width: 42,
                                        height: 60,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, _, _) =>
                                            const Icon(Icons.book_outlined),
                                      ),
                                    )
                                  : const Icon(Icons.book_outlined),
                              title: Text(
                                item.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(
                                metaParts.join(' • '),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              onTap: () => Navigator.of(context).pop(item),
                            );
                          },
                        ),
            ),
          ],
        );
      },
    );
  }
}

class _AlternativeCoversSheet extends StatefulWidget {
  const _AlternativeCoversSheet({
    required this.initialQuery,
    required this.metadataService,
    this.onPickFromGallery,
  });

  final String initialQuery;
  final BookMetadataService metadataService;
  final VoidCallback? onPickFromGallery;

  @override
  State<_AlternativeCoversSheet> createState() =>
      _AlternativeCoversSheetState();
}

class _AlternativeCoversSheetState extends State<_AlternativeCoversSheet> {
  late final TextEditingController _controller;
  List<AlternativeCoverOption> _covers = const <AlternativeCoverOption>[];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialQuery);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _search();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final query = _controller.text.trim();
    if (query.isEmpty) {
      setState(() {
        _covers = const <AlternativeCoverOption>[];
        _isLoading = false;
      });
      return;
    }

    setState(() => _isLoading = true);
    final items = await widget.metadataService.searchAlternativeCovers(query);
    if (!mounted) return;
    setState(() {
      _covers = items;
      _isLoading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.78,
      minChildSize: 0.45,
      maxChildSize: 0.94,
      builder: (context, scrollController) {
        return Column(
          children: <Widget>[
            const SizedBox(height: 10),
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: colorScheme.outline.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => _search(),
                      decoration: const InputDecoration(
                        hintText: 'Buscar capas alternativas...',
                        isDense: true,
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.search_rounded),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _isLoading ? null : _search,
                    child: const Text('Buscar'),
                  ),
                ],
              ),
            ),
            if (widget.onPickFromGallery != null)
              ListTile(
                dense: true,
                leading: const Icon(Icons.add_photo_alternate_outlined),
                title: const Text('Escolher imagem da galeria'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: widget.onPickFromGallery,
              ),
            const Divider(height: 1),
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _covers.isEmpty
                      ? const Center(
                          child: Padding(
                            padding: EdgeInsets.all(24),
                            child: Text(
                              'Nenhuma capa encontrada para esta busca.',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        )
                      : GridView.builder(
                          controller: scrollController,
                          padding: EdgeInsets.fromLTRB(
                            16,
                            16,
                            16,
                            16 + bottomInset,
                          ),
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            mainAxisSpacing: 16,
                            crossAxisSpacing: 14,
                            childAspectRatio: 0.64,
                          ),
                          itemCount: _covers.length,
                          itemBuilder: (context, index) {
                            final cover = _covers[index];
                            return InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () => Navigator.of(context).pop(cover),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  Expanded(
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(8),
                                      child: Container(
                                        color: colorScheme.surfaceContainerLow,
                                        alignment: Alignment.center,
                                        child: Image.network(
                                          cover.imageUrl,
                                          fit: BoxFit.contain,
                                          errorBuilder: (_, _, _) => Container(
                                            color: colorScheme.surfaceContainer,
                                            alignment: Alignment.center,
                                            child: const Icon(
                                              Icons.broken_image_outlined,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    cover.source,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: theme.textTheme.labelSmall,
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
            ),
          ],
        );
      },
    );
  }
}
