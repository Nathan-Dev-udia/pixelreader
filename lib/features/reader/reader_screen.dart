import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../controllers/library_controller.dart';
import '../../controllers/settings_controller.dart';
import '../../core/database/app_database.dart';
import '../../core/services/cover_service.dart';
import '../../core/services/saf_storage_service.dart';
import '../../core/services/tts_service.dart';
import '../../core/services/tts_text_chunker.dart';
import '../../core/services/volume_key_service.dart';
import '../../core/theme/app_theme.dart';
import '../../models/book.dart';
import '../../models/reader_typography.dart';
import '../../models/reading_annotation.dart';
import 'jump_history.dart';
import 'pdf_reflow_formatter.dart';
import 'widgets/dictionary_sheet.dart';
import 'widgets/quote_editor_sheet.dart';
import 'widgets/reader_annotations_sheet.dart';
import 'widgets/reader_appearance_sheet.dart';
import 'widgets/reader_orientation_sheet.dart';
import 'widgets/reader_outline_sheet.dart';
import 'widgets/reader_page_turn_transition.dart';
import 'widgets/reader_search_bar.dart';
import 'widgets/reader_thumbnails_sheet.dart';
import 'widgets/reader_tts_bar.dart';
import 'widgets/translation_sheet.dart';

enum _ReaderMenuAction {
  listen,
  toggleReflow,
  appearance,
  outline,
  annotations,
  dictionary,
  translate,
  orientation,
  favorite,
}

/// Calcula o fator de zoom para recortar margens laterais brancas de uma página
/// PDF no modo paisagem, preservando pequena folga lateral para leitura.
double computeLandscapeCropScale({
  required double pageWidth,
  double? contentLeft,
  double? contentRight,
}) {
  if (pageWidth <= 0) return 1.0;
  if (contentLeft == null || contentRight == null) {
    return 1.12;
  }
  final span = (contentRight - contentLeft).clamp(0.0, pageWidth);
  if (span <= 0) return 1.12;
  final paddedWidth =
      (span + pageWidth * 0.04).clamp(pageWidth * 0.4, pageWidth);
  return (pageWidth / paddedWidth).clamp(1.0, 1.35);
}

/// Tela de leitura em tela cheia estilo Kindle com barras retráteis,
/// temas de conforto visual, sumário, miniaturas, busca e histórico de saltos.
class ReaderScreen extends StatefulWidget {
  const ReaderScreen({
    super.key,
    required this.book,
    required this.settingsController,
    required this.libraryController,
  });

  final Book book;
  final SettingsController settingsController;
  final LibraryController libraryController;

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> {
  static const ColorFilter _identityColorFilter = ColorFilter.matrix(<double>[
    1, 0, 0, 0, 0,
    0, 1, 0, 0, 0,
    0, 0, 1, 0, 0,
    0, 0, 0, 1, 0,
  ]);

  final PdfViewerController _viewerController = PdfViewerController();
  final JumpHistory _jumpHistory = JumpHistory();
  final Map<int, List<String>> _reflowCache = <int, List<String>>{};
  final Set<int> _loadingReflowPages = <int>{};

  PageController? _reflowPageController;
  PdfTextSearcher? _textSearcher;
  PdfDocument? _document;
  List<PdfOutlineNode> _outline = const <PdfOutlineNode>[];
  late int _currentPage;
  late int _pageCount;
  late bool _isFavorite;
  bool _showControls = true;
  bool _showSearchBar = false;
  bool _isReady = false;
  bool _reflowMode = false;
  bool _shownReflowDisclaimer = false;
  bool _syncingReflowPage = false;
  bool _suppressAutoJumpRecord = false;
  ReaderOrientation _orientation = ReaderOrientation.auto;
  Orientation? _lastViewportOrientation;
  Timer? _saveDebounce;
  bool _preparingTts = false;
  int _ttsLoadSession = 0;
  List<BookBookmark> _bookmarks = const <BookBookmark>[];
  List<BookQuote> _quotes = const <BookQuote>[];
  StreamSubscription<VolumeKeyDirection>? _volumeKeySub;
  String? _resolvedFilePath;
  String? _resolveError;

  @override
  void initState() {
    super.initState();
    CoverService.instance.pause();
    _currentPage = widget.book.currentPage < 1 ? 1 : widget.book.currentPage;
    _pageCount = widget.book.pageCount;
    _isFavorite = widget.book.isFavorite;
    if (!SafStorageService.isContentUri(widget.book.path)) {
      _resolvedFilePath = widget.book.path;
    } else {
      _resolveBookFile();
    }
    TtsService.instance.ensureListening();
    TtsService.instance.addListener(_onTtsChanged);
    _volumeKeySub = VolumeKeyService.instance.events.listen(_onVolumeKey);
    _syncVolumeKeyInterception();
    _loadAnnotations();
  }

  Future<void> _resolveBookFile() async {
    try {
      final path = await SafStorageService.resolveReadablePath(
        widget.book.path,
        fileSize: widget.book.fileSize,
        modifiedAt: widget.book.modifiedAt,
      );
      if (!mounted) return;
      setState(() {
        _resolvedFilePath = path;
        _resolveError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _resolveError = '$error';
      });
    }
  }

  void _syncVolumeKeyInterception() {
    VolumeKeyService.instance.setEnabled(
      _isReady && !_showControls && !_showSearchBar,
    );
  }

  void _onVolumeKey(VolumeKeyDirection direction) {
    if (!mounted || !_isReady || _showControls || _showSearchBar) return;
    if (direction == VolumeKeyDirection.next && _currentPage < _pageCount) {
      unawaited(_jumpToPage(_currentPage + 1, recordHistory: false));
    } else if (direction == VolumeKeyDirection.previous && _currentPage > 1) {
      unawaited(_jumpToPage(_currentPage - 1, recordHistory: false));
    }
  }

  Future<void> _loadAnnotations() async {
    try {
      final results = await Future.wait<dynamic>(<Future<dynamic>>[
        AppDatabase.instance.getBookmarksForBook(
          widget.book.path,
          fingerprint: widget.book.fingerprint,
        ),
        AppDatabase.instance.getQuotesForBook(
          widget.book.path,
          fingerprint: widget.book.fingerprint,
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

  bool get _isCurrentPageBookmarked =>
      _bookmarks.any((b) => b.pageNumber == _currentPage);

  Future<List<BookBookmark>> _toggleCurrentBookmark() async {
    try {
      BookBookmark? match;
      for (final b in _bookmarks) {
        if (b.pageNumber == _currentPage) {
          match = b;
          break;
        }
      }
      final wasBookmarked = match != null && match.id != null;
      if (wasBookmarked) {
        await AppDatabase.instance.deleteBookmark(match.id!);
      } else {
        await AppDatabase.instance.insertBookmark(
          BookBookmark(
            bookPath: widget.book.path,
            bookFingerprint: widget.book.fingerprint,
            pageNumber: _currentPage,
            label: 'Página $_currentPage',
            createdAt: DateTime.now().millisecondsSinceEpoch,
          ),
        );
      }
      final refreshed = await AppDatabase.instance.getBookmarksForBook(
        widget.book.path,
        fingerprint: widget.book.fingerprint,
      );
      if (mounted) {
        setState(() {
          _bookmarks = refreshed;
        });
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(
            SnackBar(
              behavior: SnackBarBehavior.floating,
              duration: const Duration(milliseconds: 1800),
              content: Text(
                wasBookmarked
                    ? 'Marcador removido'
                    : 'Página $_currentPage marcada',
              ),
            ),
          );
      }
      return refreshed;
    } catch (_) {
      return _bookmarks;
    }
  }

  Future<void> _highlightSelectedText(String rawText) async {
    final text = rawText.trim();
    if (text.isEmpty) return;
    final editorResult = await QuoteEditorSheet.show(
      context,
      quoteText: text,
    );
    if (editorResult == null || !mounted) return;

    try {
      await AppDatabase.instance.insertQuote(
        BookQuote(
          bookPath: widget.book.path,
          bookFingerprint: widget.book.fingerprint,
          pageNumber: _currentPage,
          quoteText: editorResult.quoteText,
          note: editorResult.note,
          color: editorResult.color,
          createdAt: DateTime.now().millisecondsSinceEpoch,
        ),
      );
      final refreshed = await AppDatabase.instance.getQuotesForBook(
        widget.book.path,
        fingerprint: widget.book.fingerprint,
      );
      if (mounted) {
        setState(() {
          _quotes = refreshed;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Citação salva!')),
        );
      }
    } catch (_) {
    }
  }

  Future<void> _openAnnotationsSheet() async {
    await ReaderAnnotationsSheet.show(
      context,
      bookTitle: widget.book.title,
      unitLabel: 'Página',
      currentPage: _currentPage,
      isCurrentPageBookmarked: _isCurrentPageBookmarked,
      bookmarks: _bookmarks,
      quotes: _quotes,
      onToggleCurrentBookmark: _toggleCurrentBookmark,
      onJumpToPage: (page) => _jumpToPage(page),
      onDeleteBookmark: (bookmark) async {
        if (bookmark.id != null) {
          await AppDatabase.instance.deleteBookmark(bookmark.id!);
        }
        final refreshed = await AppDatabase.instance.getBookmarksForBook(
          widget.book.path,
          fingerprint: widget.book.fingerprint,
        );
        if (mounted) {
          setState(() => _bookmarks = refreshed);
        }
        return refreshed;
      },
      onAddManualQuote: (editorResult) async {
        await AppDatabase.instance.insertQuote(
          BookQuote(
            bookPath: widget.book.path,
            bookFingerprint: widget.book.fingerprint,
            pageNumber: _currentPage,
            quoteText: editorResult.quoteText,
            note: editorResult.note,
            color: editorResult.color,
            createdAt: DateTime.now().millisecondsSinceEpoch,
          ),
        );
        final refreshed = await AppDatabase.instance.getQuotesForBook(
          widget.book.path,
          fingerprint: widget.book.fingerprint,
        );
        if (mounted) {
          setState(() => _quotes = refreshed);
        }
        return refreshed;
      },
      onUpdateQuote: (quote, editorResult) async {
        if (quote.id != null) {
          await AppDatabase.instance.updateQuote(
            id: quote.id!,
            note: editorResult.note,
            color: editorResult.color,
          );
        }
        final refreshed = await AppDatabase.instance.getQuotesForBook(
          widget.book.path,
          fingerprint: widget.book.fingerprint,
        );
        if (mounted) {
          setState(() => _quotes = refreshed);
        }
        return refreshed;
      },
      onDeleteQuote: (quote) async {
        if (quote.id != null) {
          await AppDatabase.instance.deleteQuote(quote.id!);
        }
        final refreshed = await AppDatabase.instance.getQuotesForBook(
          widget.book.path,
          fingerprint: widget.book.fingerprint,
        );
        if (mounted) {
          setState(() => _quotes = refreshed);
        }
        return refreshed;
      },
      onOpenDictionary: () => DictionarySheet.show(context, initialWord: ''),
    );
  }

  @override
  void dispose() {
    _ttsLoadSession++;
    _volumeKeySub?.cancel();
    VolumeKeyService.instance.setEnabled(false);
    TtsService.instance.removeListener(_onTtsChanged);
    _saveDebounce?.cancel();
    _reflowPageController?.dispose();
    _textSearcher?.dispose();
    _persistProgressDeferred();
    CoverService.instance.resume();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations(const <DeviceOrientation>[]);
    super.dispose();
  }

  void _paintSearchMatches(Canvas canvas, Rect pageRect, PdfPage page) {
    _textSearcher?.pageTextMatchPaintCallback(canvas, pageRect, page);
  }

  void _toggleControls() {
    if (_showSearchBar) return;
    setState(() {
      _showControls = !_showControls;
    });
    _syncVolumeKeyInterception();
    SystemChrome.setEnabledSystemUIMode(
      _showControls ? SystemUiMode.edgeToEdge : SystemUiMode.immersiveSticky,
    );
  }

  void _scheduleSaveProgress() {
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 400), _persistProgress);
  }

  void _persistProgress() {
    if (!_isReady) return;
    widget.libraryController.updateReadingProgress(
      path: widget.book.path,
      currentPage: _currentPage,
      pageCount: _pageCount,
    );
  }

  void _persistProgressDeferred() {
    if (!_isReady) return;
    final controller = widget.libraryController;
    final path = widget.book.path;
    final currentPage = _currentPage;
    final pageCount = _pageCount;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      controller.updateReadingProgress(
        path: path,
        currentPage: currentPage,
        pageCount: pageCount,
      );
    });
  }

  Future<void> _loadOutline(PdfDocument document) async {
    try {
      final nodes = await document.loadOutline();
      if (!mounted) return;
      setState(() {
        _outline = nodes;
      });
    } catch (_) {
      // Alguns PDFs malformados podem falhar ao ler o sumário; segue sem bloquear a leitura.
    }
  }

  Future<void> _selectOrientation() async {
    final selected = await ReaderOrientationSheet.show(
      context,
      current: _orientation,
    );
    if (selected == null || !mounted) return;
    setState(() {
      _orientation = selected;
    });
    await selected.apply();
  }

  Future<void> _fitPdfToCurrentOrientation({required bool isLandscape}) async {
    await Future<void>.delayed(const Duration(milliseconds: 120));
    if (!mounted || !_isReady || _reflowMode || !_viewerController.isReady) {
      return;
    }
    if (_currentPage < 1 || _currentPage > _pageCount) return;

    Matrix4? matrix;
    if (isLandscape) {
      matrix = await _calcLandscapeCroppedMatrix(_currentPage);
      matrix ??= _viewerController.calcMatrixFitWidthForPage(
        pageNumber: _currentPage,
      );
    } else {
      matrix = _viewerController.calcMatrixForFit(pageNumber: _currentPage);
    }
    if (matrix == null) return;

    _suppressAutoJumpRecord = true;
    try {
      await _viewerController.goTo(
        matrix,
        duration: const Duration(milliseconds: 180),
      );
    } finally {
      _suppressAutoJumpRecord = false;
    }
  }

  Future<Matrix4?> _calcLandscapeCroppedMatrix(int pageNumber) async {
    final doc = _document;
    if (doc == null || pageNumber < 1 || pageNumber > doc.pages.length) {
      return null;
    }
    final layouts = _viewerController.layout.pageLayouts;
    if (pageNumber > layouts.length) return null;

    final docPage = doc.pages[pageNumber - 1];
    final pageLayout = layouts[pageNumber - 1];
    final viewSize = _viewerController.viewSize;
    if (pageLayout.width <= 0 || viewSize.width <= 0) return null;

    double? contentLeft;
    double? contentRight;
    try {
      final rawText = await docPage.loadText();
      if (rawText != null && rawText.charRects.isNotEmpty) {
        final fullText = rawText.fullText;
        for (var i = 0; i < rawText.charRects.length; i++) {
          if (i < fullText.length && fullText.codeUnitAt(i) <= 32) {
            continue;
          }
          final rect = rawText.charRects[i];
          if (rect.right <= rect.left) continue;
          contentLeft =
              contentLeft == null ? rect.left : math.min(contentLeft, rect.left);
          contentRight = contentRight == null
              ? rect.right
              : math.max(contentRight, rect.right);
        }
      }
    } catch (_) {
    }

    if (!mounted || !_viewerController.isReady) return null;

    final cropScale = computeLandscapeCropScale(
      pageWidth: docPage.width,
      contentLeft: contentLeft,
      contentRight: contentRight,
    );
    final zoom = (viewSize.width / pageLayout.width) * cropScale;
    final normalizedCenterX = (contentLeft != null &&
            contentRight != null &&
            docPage.width > 0)
        ? (((contentLeft + contentRight) / 2.0) / docPage.width)
            .clamp(0.0, 1.0)
        : 0.5;
    final targetX = pageLayout.left + pageLayout.width * normalizedCenterX;
    final targetY = pageLayout.top + (viewSize.height / 2.0) / zoom;
    return _viewerController.calcMatrixFor(
      Offset(targetX, targetY),
      zoom: zoom,
      viewSize: viewSize,
    );
  }

  void _toggleFavorite() {
    setState(() {
      _isFavorite = !_isFavorite;
    });
    widget.libraryController.toggleFavorite(
      widget.book.copyWith(isFavorite: !_isFavorite),
    );
  }

  Future<void> _jumpToPage(int page, {bool recordHistory = false}) async {
    if (!_isReady || _pageCount <= 0) return;
    final clamped = page.clamp(1, _pageCount);
    if (recordHistory) {
      _jumpHistory.recordJump(fromPage: _currentPage, toPage: clamped);
    }
    _suppressAutoJumpRecord = true;
    setState(() {
      _currentPage = clamped;
    });
    if (_reflowMode) {
      _preloadReflowAround(clamped);
      _syncReflowControllerToPage(clamped);
    }
    try {
      await _viewerController.goToPage(
        pageNumber: clamped,
        duration: Duration.zero,
      );
    } finally {
      _suppressAutoJumpRecord = false;
    }
    _scheduleSaveProgress();
  }

  Future<void> _jumpBack() async {
    final targetPage = _jumpHistory.pop();
    if (targetPage == null || !_isReady || _pageCount <= 0) return;
    final clamped = targetPage.clamp(1, _pageCount);
    _suppressAutoJumpRecord = true;
    setState(() {
      _currentPage = clamped;
    });
    if (_reflowMode) {
      _preloadReflowAround(clamped);
      _syncReflowControllerToPage(clamped);
    }
    try {
      await _viewerController.goToPage(
        pageNumber: clamped,
        duration: Duration.zero,
      );
    } finally {
      _suppressAutoJumpRecord = false;
    }
    _scheduleSaveProgress();
  }

  void _syncReflowControllerToPage(int pageNumber) {
    final controller = _reflowPageController;
    if (controller == null || !controller.hasClients) return;
    final maxIndex = math.max<int>(0, _pageCount - 1);
    final targetIndex = (pageNumber - 1).clamp(0, maxIndex);
    final currentIndex =
        (controller.page ?? controller.initialPage.toDouble()).round();
    if (widget.settingsController.typography.pageTurnAnimation &&
        (targetIndex - currentIndex).abs() == 1) {
      unawaited(
        controller.animateToPage(
          targetIndex,
          duration: const Duration(milliseconds: 380),
          curve: Curves.easeInOutCubic,
        ),
      );
      return;
    }
    _syncingReflowPage = true;
    controller.jumpToPage(targetIndex);
    _syncingReflowPage = false;
  }

  void _onReflowPageChanged(int pageIndex) {
    if (_syncingReflowPage || !_isReady || _pageCount <= 0) return;
    final targetPage = (pageIndex + 1).clamp(1, _pageCount);
    if (targetPage == _currentPage) return;
    setState(() {
      _currentPage = targetPage;
    });
    _preloadReflowAround(targetPage);
    _scheduleSaveProgress();
  }

  Future<void> _toggleReflowMode() async {
    if (!_isReady) return;
    final nextMode = !_reflowMode;
    if (nextMode) {
      final maxIndex = math.max<int>(0, _pageCount - 1);
      final initialIndex = (_currentPage - 1).clamp(0, maxIndex);
      _reflowPageController?.dispose();
      _reflowPageController = PageController(initialPage: initialIndex);
    }
    setState(() {
      _reflowMode = nextMode;
    });

    if (nextMode) {
      _preloadReflowAround(_currentPage);
      if (mounted && !_shownReflowDisclaimer) {
        _shownReflowDisclaimer = true;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            duration: Duration(seconds: 4),
            content: Text(
              'Modo Leitura reorganiza o texto corrido. Deslize para os lados para trocar de página.',
            ),
          ),
        );
      }
    } else {
      await _viewerController.goToPage(
        pageNumber: _currentPage,
        duration: Duration.zero,
      );
    }
  }

  void _preloadReflowAround(int centerPage) {
    _loadReflowPage(centerPage);
    if (centerPage + 1 <= _pageCount) {
      _loadReflowPage(centerPage + 1);
    }
    if (centerPage - 1 >= 1) {
      _loadReflowPage(centerPage - 1);
    }
  }

  Future<void> _loadReflowPage(int pageNumber) async {
    final doc = _document;
    if (doc == null || pageNumber < 1 || pageNumber > doc.pages.length) {
      return;
    }
    if (_reflowCache.containsKey(pageNumber) ||
        _loadingReflowPages.contains(pageNumber)) {
      return;
    }

    setState(() {
      _loadingReflowPages.add(pageNumber);
    });
    try {
      final rawText = await doc.pages[pageNumber - 1].loadText();
      if (!mounted) return;
      final paragraphs = formatPdfTextForReflow(rawText?.fullText ?? '');
      setState(() {
        _reflowCache[pageNumber] = paragraphs;
        _loadingReflowPages.remove(pageNumber);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _reflowCache[pageNumber] = const <String>[];
        _loadingReflowPages.remove(pageNumber);
      });
    }
  }

  void _onTtsChanged() {
    if (!mounted) return;
    final ttsState = TtsService.instance.state;
    if (_isReady &&
        ttsState.isActiveForBook(widget.book.path) &&
        ttsState.pageNumber > 0 &&
        ttsState.pageNumber <= _pageCount &&
        ttsState.pageNumber != _currentPage) {
      _syncReaderToTtsPage(ttsState.pageNumber);
      return;
    }
    setState(() {});
  }

  void _syncReaderToTtsPage(int pageNumber) {
    final clamped = pageNumber.clamp(1, _pageCount);
    _suppressAutoJumpRecord = true;
    setState(() {
      _currentPage = clamped;
    });
    if (_reflowMode) {
      _preloadReflowAround(clamped);
      _syncReflowControllerToPage(clamped);
    }
    unawaited(
      _viewerController
          .goToPage(pageNumber: clamped, duration: Duration.zero)
          .whenComplete(() {
            _suppressAutoJumpRecord = false;
          }),
    );
    _scheduleSaveProgress();
  }

  Future<List<TtsChunk>> _extractPdfChunksForPage(
    PdfDocument doc,
    int pageNumber,
  ) async {
    if (pageNumber < 1 || pageNumber > doc.pages.length) {
      return const <TtsChunk>[];
    }
    try {
      final rawText = await doc.pages[pageNumber - 1].loadText();
      final paragraphs = formatPdfTextForReflow(rawText?.fullText ?? '');
      if (paragraphs.isEmpty) return const <TtsChunk>[];
      return splitTextIntoTtsChunks(paragraphs, pageNumber: pageNumber);
    } catch (_) {
      return const <TtsChunk>[];
    }
  }

  Future<void> _handleListenPressed() async {
    if (!_isReady || _document == null) return;
    final tts = TtsService.instance;
    if (tts.state.isActiveForBook(widget.book.path)) {
      await tts.togglePlayPause();
      return;
    }
    if (_reflowMode &&
        _reflowCache.containsKey(_currentPage) &&
        (_reflowCache[_currentPage]?.isEmpty ?? false)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Esta página contém apenas imagem; avance para uma página com texto para ouvir.',
            ),
          ),
        );
      }
      return;
    }
    if (_preparingTts) return;

    final session = ++_ttsLoadSession;
    final doc = _document!;
    final startPage = _currentPage.clamp(1, _pageCount);
    final initialEndPage = math.min<int>(_pageCount, startPage + 24);

    setState(() {
      _preparingTts = true;
    });

    try {
      final initialChunks = <TtsChunk>[];
      var lastScannedPage = startPage - 1;

      for (var page = startPage; page <= initialEndPage; page++) {
        if (!mounted || session != _ttsLoadSession) return;
        final pageChunks = await _extractPdfChunksForPage(doc, page);
        initialChunks.addAll(pageChunks);
        lastScannedPage = page;
      }

      // Caso as primeiras páginas sejam apenas imagens/capa, procura um pouco adiante.
      if (initialChunks.isEmpty && lastScannedPage < _pageCount) {
        final fallbackEnd = math.min<int>(_pageCount, lastScannedPage + 25);
        for (var page = lastScannedPage + 1; page <= fallbackEnd; page++) {
          if (!mounted || session != _ttsLoadSession) return;
          final pageChunks = await _extractPdfChunksForPage(doc, page);
          initialChunks.addAll(pageChunks);
          lastScannedPage = page;
          if (initialChunks.isNotEmpty) break;
        }
      }

      if (!mounted || session != _ttsLoadSession) return;

      if (initialChunks.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Este PDF não possui texto selecionável para leitura por voz.',
            ),
          ),
        );
        return;
      }

      final started = await tts.startQueue(
        bookPath: widget.book.path,
        bookTitle: widget.book.title,
        bookAuthor: widget.book.author ?? '',
        unitLabel: 'Página',
        chunks: initialChunks,
        rate: widget.settingsController.ttsRate,
        pitch: widget.settingsController.ttsPitch,
        voiceName: widget.settingsController.ttsVoiceName,
        engine: widget.settingsController.ttsEngine,
      );

      if (started && lastScannedPage < _pageCount) {
        unawaited(
          _appendRemainingPdfPages(
            doc,
            startPage: lastScannedPage + 1,
            session: session,
          ),
        );
      }
    } finally {
      if (mounted && session == _ttsLoadSession) {
        setState(() {
          _preparingTts = false;
        });
      }
    }
  }

  Future<void> _appendRemainingPdfPages(
    PdfDocument doc, {
    required int startPage,
    required int session,
  }) async {
    final batch = <TtsChunk>[];
    for (var page = startPage; page <= _pageCount; page++) {
      if (!mounted || session != _ttsLoadSession) return;
      if (!TtsService.instance.state.isActiveForBook(widget.book.path)) {
        return;
      }
      final pageChunks = await _extractPdfChunksForPage(doc, page);
      batch.addAll(pageChunks);
      if (batch.length >= 60 || page == _pageCount) {
        if (batch.isNotEmpty) {
          await TtsService.instance.appendChunks(
            bookPath: widget.book.path,
            chunks: List<TtsChunk>.from(batch),
          );
          batch.clear();
        }
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    }
  }

  Future<void> _openOutline() async {
    if (!_isReady) return;
    final selected = await ReaderOutlineSheet.show(
      context,
      outline: _outline,
      currentPage: _currentPage,
    );
    if (selected?.dest == null || !mounted) return;
    _jumpHistory.recordJump(
      fromPage: _currentPage,
      toPage: selected!.dest!.pageNumber,
    );
    _suppressAutoJumpRecord = true;
    setState(() {});
    try {
      await _viewerController.goToDest(selected.dest);
    } finally {
      _suppressAutoJumpRecord = false;
    }
  }

  Future<void> _openThumbnails() async {
    final doc = _document;
    if (!_isReady || doc == null) return;
    final selectedPage = await ReaderThumbnailsSheet.show(
      context,
      document: doc,
      currentPage: _currentPage,
    );
    if (selectedPage == null || !mounted) return;
    await _jumpToPage(selectedPage, recordHistory: true);
  }

  Future<void> _openGoToPageDialog() async {
    if (!_isReady || _pageCount <= 1) return;
    final controller = TextEditingController(text: '$_currentPage');
    final targetPage = await showDialog<int>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Ir para página'),
          content: TextField(
            controller: controller,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: <TextInputFormatter>[
              FilteringTextInputFormatter.digitsOnly,
            ],
            decoration: InputDecoration(
              hintText: '1 a $_pageCount',
              helperText: 'Total de páginas: $_pageCount',
            ),
            onSubmitted: (value) {
              final parsed = int.tryParse(value.trim());
              if (parsed != null) {
                Navigator.of(context).pop(parsed);
              }
            },
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () {
                final parsed = int.tryParse(controller.text.trim());
                if (parsed != null) {
                  Navigator.of(context).pop(parsed);
                }
              },
              child: const Text('Ir'),
            ),
          ],
        );
      },
    );
    controller.dispose();

    if (targetPage == null || !mounted) return;
    await _jumpToPage(targetPage, recordHistory: true);
  }

  @override
  Widget build(BuildContext context) {
    final currentViewportOrientation = MediaQuery.orientationOf(context);
    if (_isReady &&
        !_reflowMode &&
        _lastViewportOrientation != currentViewportOrientation) {
      final wasNull = _lastViewportOrientation == null;
      _lastViewportOrientation = currentViewportOrientation;
      if (currentViewportOrientation == Orientation.landscape || !wasNull) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _fitPdfToCurrentOrientation(
            isLandscape: currentViewportOrientation == Orientation.landscape,
          );
        });
      }
    }

    return AnimatedBuilder(
      animation: widget.settingsController,
      builder: (context, _) {
        final readingTheme = widget.settingsController.readingTheme;
        if (_resolveError != null) {
          return Scaffold(
            backgroundColor: readingTheme.viewerBackground,
            appBar: AppBar(
              title: Text(
                widget.book.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const Icon(Icons.error_outline_rounded, size: 48),
                    const SizedBox(height: 12),
                    Text(
                      'Não foi possível abrir o documento',
                      style: Theme.of(context).textTheme.titleMedium,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _resolveError!,
                      style: Theme.of(context).textTheme.bodySmall,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    FilledButton.tonal(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Voltar'),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        final resolvedFilePath = _resolvedFilePath;
        if (resolvedFilePath == null) {
          return Scaffold(
            backgroundColor: readingTheme.viewerBackground,
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const CircularProgressIndicator(),
                  const SizedBox(height: 16),
                  Text(
                    'Preparando documento...',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: readingTheme.chromeForeground,
                        ),
                  ),
                ],
              ),
            ),
          );
        }

        final colorFilter = readingTheme.pageColorFilter;
        final ttsState = TtsService.instance.state;
        final isTtsActive = ttsState.isActiveForBook(widget.book.path);
        final progressPercent = _pageCount > 1
            ? (((_currentPage - 1) / (_pageCount - 1)) * 100)
                .clamp(0, 100)
                .round()
            : (_isReady ? 100 : 0);

        final Widget viewer = ColorFiltered(
          colorFilter: colorFilter ?? _identityColorFilter,
          child: PdfViewer.file(
            resolvedFilePath,
            controller: _viewerController,
            initialPageNumber: _currentPage,
            params: PdfViewerParams(
              margin:
                  currentViewportOrientation == Orientation.landscape ? 0.0 : 8.0,
              backgroundColor: readingTheme.viewerBackground,
              pagePaintCallbacks: <PdfViewerPagePaintCallback>[
                _paintSearchMatches,
              ],
              customizeContextMenuItems: (params, items) {
                if (params.contextMenuFor != PdfViewerPart.selectedText ||
                    !params.textSelectionDelegate.isCopyAllowed) {
                  return;
                }

                Future<String> consumeSelection() async {
                  final raw =
                      await params.textSelectionDelegate.getSelectedText();
                  params.dismissContextMenu();
                  unawaited(params.textSelectionDelegate.clearTextSelection());
                  return normalizePdfExtractedText(raw).trim();
                }

                items.insert(
                  0,
                  ContextMenuButtonItem(
                    label: 'Traduzir',
                    onPressed: () async {
                      final cleaned = await consumeSelection();
                      if (cleaned.isEmpty || !mounted) return;
                      await TranslationSheet.show(
                        this.context,
                        initialText: cleaned,
                      );
                    },
                  ),
                );
                items.insert(
                  0,
                  ContextMenuButtonItem(
                    label: 'Significado',
                    onPressed: () async {
                      final cleaned = await consumeSelection();
                      if (cleaned.isEmpty || !mounted) return;
                      await DictionarySheet.show(
                        this.context,
                        initialWord: cleaned,
                      );
                    },
                  ),
                );
                items.insert(
                  0,
                  ContextMenuButtonItem(
                    label: 'Destacar / Citar',
                    onPressed: () async {
                      final cleaned = await consumeSelection();
                      if (cleaned.isEmpty || !mounted) return;
                      await _highlightSelectedText(cleaned);
                    },
                  ),
                );
              },
              errorBannerBuilder: (context, error, stackTrace, documentRef) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          Icons.error_outline_rounded,
                          size: 44,
                          color: readingTheme.chromeForeground,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Não foi possível abrir este PDF',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'serif',
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                            color: readingTheme.chromeForeground,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '$error',
                          textAlign: TextAlign.center,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            color: readingTheme.chromeForeground
                                .withValues(alpha: 0.75),
                          ),
                        ),
                        const SizedBox(height: 16),
                        FilledButton.tonal(
                          onPressed: () => Navigator.of(context).pop(),
                          child: const Text('Voltar'),
                        ),
                      ],
                    ),
                  ),
                );
              },
              onViewerReady: (document, controller) {
                if (!mounted) return;
                if (controller.isReady) {
                  _textSearcher?.dispose();
                  _textSearcher = PdfTextSearcher(controller);
                }
                final total = document.pages.length;
                setState(() {
                  _document = document;
                  _pageCount = total;
                  _currentPage = total > 0 ? _currentPage.clamp(1, total) : 1;
                  _isReady = true;
                  _lastViewportOrientation = MediaQuery.orientationOf(context);
                });
                _syncVolumeKeyInterception();
                _persistProgress();
                _loadOutline(document);
                if (_lastViewportOrientation == Orientation.landscape &&
                    !_reflowMode) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    _fitPdfToCurrentOrientation(isLandscape: true);
                  });
                }
              },
              onPageChanged: (pageNumber) {
                if (!mounted || pageNumber == null) return;
                if (_currentPage != pageNumber) {
                  if (!_suppressAutoJumpRecord) {
                    _jumpHistory.recordJump(
                      fromPage: _currentPage,
                      toPage: pageNumber,
                    );
                  }
                  setState(() {
                    _currentPage = pageNumber;
                  });
                  _scheduleSaveProgress();
                }
              },
              onGeneralTap: (context, controller, details) {
                if (details.type == PdfViewerGeneralTapType.tap) {
                  _toggleControls();
                }
                return false;
              },
            ),
          ),
        );

        return Scaffold(
          backgroundColor: _reflowMode
              ? readingTheme.readerPageBackground
              : readingTheme.viewerBackground,
          body: Stack(
            children: <Widget>[
              Positioned.fill(
                child: Visibility(
                  visible: !_reflowMode,
                  maintainState: true,
                  child: viewer,
                ),
              ),
              if (_reflowMode && _reflowPageController != null)
                Positioned.fill(
                  child: _PdfReflowBody(
                    document: _document,
                    pageController: _reflowPageController!,
                    pageCount: _pageCount,
                    reflowCache: _reflowCache,
                    loadingPages: _loadingReflowPages,
                    readingTheme: readingTheme,
                    typography: widget.settingsController.typography,
                    quotes: _quotes,
                    onHighlightQuote: _highlightSelectedText,
                    onDefineWord: (selected) => DictionarySheet.show(
                      context,
                      initialWord: selected,
                    ),
                    onTranslateText: (selected) => TranslationSheet.show(
                      context,
                      initialText: selected,
                    ),
                    onTap: _toggleControls,
                    onPageChanged: _onReflowPageChanged,
                    onJumpToPage: (page) => _jumpToPage(page),
                    onExitReflow: _toggleReflowMode,
                  ),
                ),
              if (_showSearchBar && _textSearcher != null)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: ReaderSearchBar(
                    searcher: _textSearcher!,
                    readingTheme: readingTheme,
                    onWillJumpToPage: (targetPage) {
                      _jumpHistory.recordJump(
                        fromPage: _currentPage,
                        toPage: targetPage,
                      );
                      setState(() {});
                    },
                    onClose: () {
                      setState(() {
                        _showSearchBar = false;
                      });
                      _syncVolumeKeyInterception();
                    },
                  ),
                )
              else if (_showControls)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: _ReaderTopBar(
                    title: widget.book.title,
                    isReady: _isReady,
                    reflowMode: _reflowMode,
                    isFavorite: _isFavorite,
                    isBookmarked: _isCurrentPageBookmarked,
                    orientation: _orientation,
                    readingTheme: readingTheme,
                    isTtsActive: isTtsActive,
                    preparingTts: _preparingTts,
                    canListen: isTtsActive ||
                        !(_reflowMode &&
                            _reflowCache.containsKey(_currentPage) &&
                            (_reflowCache[_currentPage]?.isEmpty ?? false)),
                    onBack: () => Navigator.of(context).pop(),
                    onToggleBookmark: () {
                      _toggleCurrentBookmark();
                    },
                    onOpenAnnotations: _openAnnotationsSheet,
                    onOpenDictionary: () =>
                        DictionarySheet.show(context, initialWord: ''),
                    onOpenTranslate: () => TranslationSheet.show(context),
                    onToggleTts: _handleListenPressed,
                    onToggleReflow: _toggleReflowMode,
                    onOpenAppearance: () => ReaderAppearanceSheet.show(
                      context,
                      settingsController: widget.settingsController,
                    ),
                    onOpenSearch: () {
                      if (_textSearcher == null) return;
                      if (_reflowMode) {
                        _toggleReflowMode();
                      }
                      setState(() {
                        _showSearchBar = true;
                        _showControls = true;
                      });
                      _syncVolumeKeyInterception();
                    },
                    onOpenOutline: _openOutline,
                    onOpenThumbnails: _openThumbnails,
                    onToggleFavorite: _toggleFavorite,
                    onSelectOrientation: _selectOrientation,
                  ),
                ),
              if (_jumpHistory.isNotEmpty)
                Positioned(
                  left: 16,
                  bottom: (_showControls ? 156 : 24) + (isTtsActive ? 96 : 0),
                  child: _JumpBackPill(
                    pageNumber: _jumpHistory.lastPage!,
                    readingTheme: readingTheme,
                    onPressed: _jumpBack,
                  ),
                ),
              if (isTtsActive || _showControls)
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      if (isTtsActive)
                        ReaderTtsBar(
                          state: ttsState,
                          readingTheme: readingTheme,
                          settingsController: widget.settingsController,
                          includeBottomSafeArea: !_showControls,
                        ),
                      if (_showControls)
                        _ReaderBottomBar(
                          currentPage: _currentPage,
                          pageCount: _pageCount,
                          progressPercent: progressPercent,
                          activeTheme: readingTheme,
                          onPageChanged: (page) => _jumpToPage(page),
                          onTapPageLabel: _openGoToPageDialog,
                          onThemeSelected:
                              widget.settingsController.setReadingTheme,
                        ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _JumpBackPill extends StatelessWidget {
  const _JumpBackPill({
    required this.pageNumber,
    required this.readingTheme,
    required this.onPressed,
  });

  final int pageNumber;
  final ReadingTheme readingTheme;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final fg = readingTheme.chromeForeground;
    return Material(
      color: readingTheme.chromeBackground.withValues(alpha: 0.94),
      elevation: 4,
      borderRadius: BorderRadius.circular(24),
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: onPressed,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: fg.withValues(alpha: 0.2)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(Icons.undo_rounded, size: 17, color: fg),
              const SizedBox(width: 6),
              Text(
                'Voltar pág. $pageNumber',
                style: TextStyle(
                  color: fg,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReaderTopBar extends StatelessWidget {
  const _ReaderTopBar({
    required this.title,
    required this.isReady,
    required this.reflowMode,
    required this.isFavorite,
    required this.isBookmarked,
    required this.orientation,
    required this.readingTheme,
    required this.isTtsActive,
    required this.preparingTts,
    required this.canListen,
    required this.onBack,
    required this.onToggleBookmark,
    required this.onOpenAnnotations,
    required this.onOpenDictionary,
    required this.onOpenTranslate,
    required this.onToggleTts,
    required this.onToggleReflow,
    required this.onOpenAppearance,
    required this.onOpenSearch,
    required this.onOpenOutline,
    required this.onOpenThumbnails,
    required this.onToggleFavorite,
    required this.onSelectOrientation,
  });

  final String title;
  final bool isReady;
  final bool reflowMode;
  final bool isFavorite;
  final bool isBookmarked;
  final ReaderOrientation orientation;
  final ReadingTheme readingTheme;
  final bool isTtsActive;
  final bool preparingTts;
  final bool canListen;
  final VoidCallback onBack;
  final VoidCallback onToggleBookmark;
  final VoidCallback onOpenAnnotations;
  final VoidCallback onOpenDictionary;
  final VoidCallback onOpenTranslate;
  final VoidCallback onToggleTts;
  final VoidCallback onToggleReflow;
  final VoidCallback onOpenAppearance;
  final VoidCallback onOpenSearch;
  final VoidCallback onOpenOutline;
  final VoidCallback onOpenThumbnails;
  final VoidCallback onToggleFavorite;
  final VoidCallback onSelectOrientation;

  @override
  Widget build(BuildContext context) {
    final fg = readingTheme.chromeForeground;
    return Material(
      color: readingTheme.chromeBackground.withValues(alpha: 0.95),
      elevation: 2,
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: 56,
          child: Row(
            children: <Widget>[
              IconButton(
                tooltip: 'Voltar para biblioteca',
                onPressed: onBack,
                icon: Icon(Icons.arrow_back_rounded, color: fg),
              ),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'serif',
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: fg,
                  ),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: isBookmarked
                    ? 'Remover marcador desta página'
                    : 'Marcar página',
                onPressed: isReady ? onToggleBookmark : null,
                icon: Icon(
                  isBookmarked
                      ? Icons.bookmark_rounded
                      : Icons.bookmark_border_rounded,
                  color: isBookmarked
                      ? Theme.of(context).colorScheme.primary
                      : fg,
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Buscar no livro',
                onPressed: isReady ? onOpenSearch : null,
                icon: Icon(Icons.search_rounded, color: fg),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Miniaturas de páginas',
                onPressed: isReady ? onOpenThumbnails : null,
                icon: Icon(Icons.grid_view_rounded, color: fg),
              ),
              PopupMenuButton<_ReaderMenuAction>(
                tooltip: 'Mais opções',
                icon: Icon(Icons.more_vert_rounded, color: fg),
                onSelected: (action) {
                  switch (action) {
                    case _ReaderMenuAction.listen:
                      onToggleTts();
                    case _ReaderMenuAction.toggleReflow:
                      onToggleReflow();
                    case _ReaderMenuAction.appearance:
                      onOpenAppearance();
                    case _ReaderMenuAction.outline:
                      onOpenOutline();
                    case _ReaderMenuAction.annotations:
                      onOpenAnnotations();
                    case _ReaderMenuAction.dictionary:
                      onOpenDictionary();
                    case _ReaderMenuAction.translate:
                      onOpenTranslate();
                    case _ReaderMenuAction.orientation:
                      onSelectOrientation();
                    case _ReaderMenuAction.favorite:
                      onToggleFavorite();
                  }
                },
                itemBuilder: (context) => <PopupMenuEntry<_ReaderMenuAction>>[
                  PopupMenuItem<_ReaderMenuAction>(
                    value: _ReaderMenuAction.listen,
                    enabled: isReady && !preparingTts && canListen,
                    child: Row(
                      children: <Widget>[
                        Icon(
                          Icons.headphones_rounded,
                          size: 20,
                          color: isTtsActive
                              ? Theme.of(context).colorScheme.primary
                              : null,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            preparingTts
                                ? 'Preparando voz...'
                                : !canListen
                                    ? 'Ouvir livro (página sem texto)'
                                    : isTtsActive
                                        ? 'Pausar / Retomar voz'
                                        : 'Ouvir livro (voz)',
                          ),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuItem<_ReaderMenuAction>(
                    value: _ReaderMenuAction.toggleReflow,
                    enabled: isReady,
                    child: Row(
                      children: <Widget>[
                        Icon(
                          reflowMode
                              ? Icons.picture_as_pdf_outlined
                              : Icons.article_outlined,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          reflowMode
                              ? 'Voltar ao Modo Documento'
                              : 'Modo Leitura (Reflow)',
                        ),
                      ],
                    ),
                  ),
                  if (reflowMode)
                    const PopupMenuItem<_ReaderMenuAction>(
                      value: _ReaderMenuAction.appearance,
                      child: Row(
                        children: <Widget>[
                          Icon(Icons.text_fields_rounded, size: 20),
                          SizedBox(width: 10),
                          Text('Fonte e layout (Aa)'),
                        ],
                      ),
                    ),
                  PopupMenuItem<_ReaderMenuAction>(
                    value: _ReaderMenuAction.outline,
                    enabled: isReady,
                    child: const Row(
                      children: <Widget>[
                        Icon(Icons.toc_rounded, size: 20),
                        SizedBox(width: 10),
                        Text('Sumário'),
                      ],
                    ),
                  ),
                  const PopupMenuItem<_ReaderMenuAction>(
                    value: _ReaderMenuAction.annotations,
                    child: Row(
                      children: <Widget>[
                        Icon(Icons.bookmarks_outlined, size: 20),
                        SizedBox(width: 10),
                        Text('Marcadores e citações'),
                      ],
                    ),
                  ),
                  const PopupMenuItem<_ReaderMenuAction>(
                    value: _ReaderMenuAction.dictionary,
                    child: Row(
                      children: <Widget>[
                        Icon(Icons.menu_book_outlined, size: 20),
                        SizedBox(width: 10),
                        Text('Dicionário'),
                      ],
                    ),
                  ),
                  const PopupMenuItem<_ReaderMenuAction>(
                    value: _ReaderMenuAction.translate,
                    child: Row(
                      children: <Widget>[
                        Icon(Icons.translate_rounded, size: 20),
                        SizedBox(width: 10),
                        Text('Traduzir'),
                      ],
                    ),
                  ),
                  PopupMenuItem<_ReaderMenuAction>(
                    value: _ReaderMenuAction.orientation,
                    child: Row(
                      children: <Widget>[
                        Icon(orientation.icon, size: 20),
                        const SizedBox(width: 10),
                        Text('Orientação (${orientation.label})'),
                      ],
                    ),
                  ),
                  PopupMenuItem<_ReaderMenuAction>(
                    value: _ReaderMenuAction.favorite,
                    child: Row(
                      children: <Widget>[
                        Icon(
                          isFavorite
                              ? Icons.star_rounded
                              : Icons.star_border_rounded,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Text(isFavorite ? 'Remover favorito' : 'Favoritar'),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReaderBottomBar extends StatelessWidget {
  const _ReaderBottomBar({
    required this.currentPage,
    required this.pageCount,
    required this.progressPercent,
    required this.activeTheme,
    required this.onPageChanged,
    required this.onTapPageLabel,
    required this.onThemeSelected,
  });

  final int currentPage;
  final int pageCount;
  final int progressPercent;
  final ReadingTheme activeTheme;
  final ValueChanged<int> onPageChanged;
  final VoidCallback onTapPageLabel;
  final ValueChanged<ReadingTheme> onThemeSelected;

  @override
  Widget build(BuildContext context) {
    final fg = activeTheme.chromeForeground;
    final hasMultiplePages = pageCount > 1;
    final sliderValue =
        hasMultiplePages ? currentPage.clamp(1, pageCount).toDouble() : 1.0;

    return Material(
      color: activeTheme.chromeBackground.withValues(alpha: 0.95),
      elevation: 4,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                children: <Widget>[
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: hasMultiplePages ? onTapPageLabel : null,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 2,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            pageCount > 0
                                ? 'Página $currentPage de $pageCount'
                                : 'Abrindo documento...',
                            style: TextStyle(
                              color: fg,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (hasMultiplePages) ...<Widget>[
                            const SizedBox(width: 4),
                            Icon(
                              Icons.edit_outlined,
                              size: 14,
                              color: fg.withValues(alpha: 0.7),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const Spacer(),
                  if (pageCount > 0)
                    Text(
                      '$progressPercent%',
                      style: TextStyle(
                        color: fg.withValues(alpha: 0.78),
                        fontSize: 13,
                      ),
                    ),
                ],
              ),
              Slider(
                value: sliderValue,
                min: 1,
                max: hasMultiplePages ? pageCount.toDouble() : 1,
                divisions: hasMultiplePages && pageCount <= 50
                    ? pageCount - 1
                    : null,
                onChanged: hasMultiplePages
                    ? (value) => onPageChanged(value.round())
                    : null,
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: ReadingTheme.values.map((themeOption) {
                  final isSelected = themeOption == activeTheme;
                  return Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => onThemeSelected(themeOption),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          decoration: BoxDecoration(
                            color: themeOption.swatchColor,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: isSelected
                                  ? Theme.of(context).colorScheme.primary
                                  : fg.withValues(alpha: 0.25),
                              width: isSelected ? 2 : 1,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            themeOption.label,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: isSelected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: themeOption.chromeForeground,
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(growable: false),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PdfReflowBody extends StatelessWidget {
  const _PdfReflowBody({
    required this.document,
    required this.pageController,
    required this.pageCount,
    required this.reflowCache,
    required this.loadingPages,
    required this.readingTheme,
    required this.typography,
    required this.quotes,
    required this.onHighlightQuote,
    required this.onDefineWord,
    required this.onTranslateText,
    required this.onTap,
    required this.onPageChanged,
    required this.onJumpToPage,
    required this.onExitReflow,
  });

  final PdfDocument? document;
  final PageController pageController;
  final int pageCount;
  final Map<int, List<String>> reflowCache;
  final Set<int> loadingPages;
  final ReadingTheme readingTheme;
  final ReaderTypographySettings typography;
  final List<BookQuote> quotes;
  final ValueChanged<String> onHighlightQuote;
  final ValueChanged<String> onDefineWord;
  final ValueChanged<String> onTranslateText;
  final VoidCallback onTap;
  final ValueChanged<int> onPageChanged;
  final ValueChanged<int> onJumpToPage;
  final VoidCallback onExitReflow;

  @override
  Widget build(BuildContext context) {
    final bg = readingTheme.readerPageBackground;
    final fg = readingTheme.readerTextColor;
    final textStyle = typography.toBaseTextStyle(color: fg);
    final textAlign =
        typography.justified ? TextAlign.justify : TextAlign.start;

    return PageView.builder(
      controller: pageController,
      itemCount: pageCount,
      onPageChanged: onPageChanged,
      itemBuilder: (context, index) {
        final pageNumber = index + 1;
        final isLoading =
            loadingPages.contains(pageNumber) || !reflowCache.containsKey(pageNumber);
        final paragraphs = reflowCache[pageNumber] ?? const <String>[];

        final Widget pageChild;
        if (isLoading) {
          pageChild = GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Container(
              color: bg,
              alignment: Alignment.center,
              child: CircularProgressIndicator(color: fg),
            ),
          );
        } else if (paragraphs.isEmpty && document != null) {
          pageChild = GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Container(
              color: bg,
              padding: EdgeInsets.fromLTRB(
                typography.horizontalPadding,
                84,
                typography.horizontalPadding,
                110,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: Column(
                    children: <Widget>[
                      Expanded(
                        child: Center(
                          child: Container(
                            clipBehavior: Clip.antiAlias,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: fg.withValues(alpha: 0.14),
                              ),
                            ),
                            child: ColorFiltered(
                              colorFilter:
                                  readingTheme.pageColorFilter ??
                                  const ColorFilter.mode(
                                    Colors.transparent,
                                    BlendMode.dst,
                                  ),
                              child: PdfPageView(
                                document: document!,
                                pageNumber: pageNumber,
                                maximumDpi: 150,
                                decoration: const BoxDecoration(
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: fg.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          'Página ilustrada • Leitura por voz indisponível nesta página',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 11,
                            color: fg.withValues(alpha: 0.72),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: <Widget>[
                          OutlinedButton.icon(
                            onPressed: pageNumber > 1
                                ? () => onJumpToPage(pageNumber - 1)
                                : null,
                            icon: const Icon(Icons.chevron_left_rounded),
                            label: Text(
                              pageNumber > 1
                                  ? 'Pág. ${pageNumber - 1}'
                                  : 'Anterior',
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: pageNumber < pageCount
                                ? () => onJumpToPage(pageNumber + 1)
                                : null,
                            icon: const Icon(Icons.chevron_right_rounded),
                            label: Text(
                              pageNumber < pageCount
                                  ? 'Pág. ${pageNumber + 1}'
                                  : 'Próxima',
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        } else if (paragraphs.isEmpty) {
          pageChild = GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Container(
              color: bg,
              padding: const EdgeInsets.all(28),
              alignment: Alignment.center,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(Icons.image_search_rounded, size: 42, color: fg),
                    const SizedBox(height: 12),
                    Text(
                      'Esta página não possui texto extraível',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'serif',
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: fg,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Páginas apenas com imagem ou PDFs escaneados devem ser lidos no Modo Documento.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        color: fg.withValues(alpha: 0.78),
                      ),
                    ),
                    const SizedBox(height: 16),
                    FilledButton.tonal(
                      onPressed: onExitReflow,
                      child: const Text('Voltar ao Modo Documento'),
                    ),
                  ],
                ),
              ),
            ),
          );
        } else {
          pageChild = ReaderSelectableRegion(
            onHighlightQuote: onHighlightQuote,
            onDefineWord: onDefineWord,
            onTranslateText: onTranslateText,
            onShortTapUp: (_) => onTap(),
            child: Container(
              color: bg,
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  typography.horizontalPadding,
                  84,
                  typography.horizontalPadding,
                  156,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 680),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        ...paragraphs.map(
                          (paragraph) => Padding(
                            padding: EdgeInsets.only(
                              bottom: typography.paragraphSpacing,
                            ),
                            child: Text.rich(
                              TextSpan(
                                children: buildHighlightedTextSpans(
                                  text: paragraph,
                                  quotes: quotes
                                      .where((q) => q.pageNumber == pageNumber)
                                      .toList(growable: false),
                                  style: textStyle,
                                ),
                              ),
                              textAlign: textAlign,
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: <Widget>[
                            OutlinedButton.icon(
                              onPressed: pageNumber > 1
                                  ? () => onJumpToPage(pageNumber - 1)
                                  : null,
                              icon: const Icon(Icons.chevron_left_rounded),
                              label: Text(
                                pageNumber > 1
                                    ? 'Pág. ${pageNumber - 1}'
                                    : 'Anterior',
                              ),
                            ),
                            OutlinedButton.icon(
                              onPressed: pageNumber < pageCount
                                  ? () => onJumpToPage(pageNumber + 1)
                                  : null,
                              icon: const Icon(Icons.chevron_right_rounded),
                              label: Text(
                                pageNumber < pageCount
                                    ? 'Pág. ${pageNumber + 1}'
                                    : 'Próxima',
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        return ReaderPageTurnItem(
          controller: pageController,
          index: index,
          enabled: typography.pageTurnAnimation,
          pageBackgroundColor: bg,
          child: pageChild,
        );
      },
    );
  }
}
