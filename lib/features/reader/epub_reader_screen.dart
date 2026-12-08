import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../controllers/library_controller.dart';
import '../../controllers/settings_controller.dart';
import '../../core/database/app_database.dart';
import '../../core/services/cover_service.dart';
import '../../core/services/epub_parser.dart';
import '../../core/services/saf_storage_service.dart';
import '../../core/services/tts_service.dart';
import '../../core/services/tts_text_chunker.dart';
import '../../core/services/volume_key_service.dart';
import '../../core/theme/app_theme.dart';
import '../../models/book.dart';
import '../../models/reader_typography.dart';
import '../../models/reading_annotation.dart';
import 'epub_paginator.dart';
import 'jump_history.dart';
import 'widgets/dictionary_sheet.dart';
import 'widgets/quote_editor_sheet.dart';
import 'widgets/reader_annotations_sheet.dart';
import 'widgets/reader_appearance_sheet.dart';
import 'widgets/reader_orientation_sheet.dart';
import 'widgets/reader_page_turn_transition.dart';
import 'widgets/reader_tts_bar.dart';
import 'widgets/translation_sheet.dart';

enum _EpubMenuAction {
  listen,
  appearance,
  annotations,
  dictionary,
  translate,
  orientation,
  favorite,
}

class _EpubSearchMatch {
  const _EpubSearchMatch({
    required this.chapterIndex,
    required this.chapterTitle,
    required this.snippet,
  });

  final int chapterIndex;
  final String chapterTitle;
  final String snippet;
}

/// Leitor paginado estilo Kindle para arquivos EPUB: deslize lateral entre páginas
/// e capítulos, toque central para ocultar/exibir menus e painel Aa completo.
class EpubReaderScreen extends StatefulWidget {
  const EpubReaderScreen({
    super.key,
    required this.book,
    required this.settingsController,
    required this.libraryController,
    this.initialBookData,
  });

  final Book book;
  final SettingsController settingsController;
  final LibraryController libraryController;
  final EpubBookData? initialBookData;

  @override
  State<EpubReaderScreen> createState() => _EpubReaderScreenState();
}

class _EpubReaderScreenState extends State<EpubReaderScreen> {
  final JumpHistory _jumpHistory = JumpHistory();
  final TextEditingController _searchController = TextEditingController();

  PageController? _pageController;
  EpubBookData? _bookData;
  String? _loadError;
  bool _isLoading = true;
  bool _isReady = false;
  late int _currentChapter;
  late int _chapterCount;
  int _currentPageInChapter = 0;
  double? _pendingInitialChapterProgress;
  bool _pendingOpenLastPage = false;
  bool _isTransitioningChapter = false;
  late bool _isFavorite;
  bool _showControls = true;
  bool _showSearchBar = false;
  ReaderOrientation _orientation = ReaderOrientation.auto;
  List<_EpubSearchMatch> _searchMatches = const <_EpubSearchMatch>[];
  List<BookBookmark> _bookmarks = const <BookBookmark>[];
  List<BookQuote> _quotes = const <BookQuote>[];
  Timer? _saveDebounce;

  // Cache de paginação do capítulo atual e capítulos recentes
  final Map<int, List<EpubPage>> _chapterPagesCache = <int, List<EpubPage>>{};
  int? _cachedChapterIndex;
  double? _cachedWidth;
  double? _cachedHeight;
  TextScaler? _cachedTextScaler;
  ReaderTypographySettings? _cachedTypography;
  List<EpubPage> _cachedPages = const <EpubPage>[];
  bool? _lockedIsLandscape;
  double? _lockedTopInset;
  double? _lockedBottomInset;
  StreamSubscription<VolumeKeyDirection>? _volumeKeySub;

  @override
  void initState() {
    super.initState();
    CoverService.instance.pause();
    _currentChapter = widget.book.currentPage < 1 ? 1 : widget.book.currentPage;
    _chapterCount = widget.book.pageCount;
    _pendingInitialChapterProgress = widget.book.chapterProgress > 0
        ? widget.book.chapterProgress.clamp(0.0, 1.0)
        : null;
    _isFavorite = widget.book.isFavorite;

    if (widget.initialBookData != null) {
      final parsed = widget.initialBookData!;
      final total = parsed.chapters.length;
      _bookData = parsed;
      _chapterCount = total;
      _currentChapter = total > 0 ? _currentChapter.clamp(1, total) : 1;
      _isLoading = false;
      _isReady = total > 0;
    } else {
      _loadBook();
    }
    TtsService.instance.ensureListening();
    TtsService.instance.addListener(_onTtsChanged);
    _volumeKeySub = VolumeKeyService.instance.events.listen(_onVolumeKey);
    _syncVolumeKeyInterception();
    _loadAnnotations();
  }

  void _syncVolumeKeyInterception() {
    VolumeKeyService.instance.setEnabled(
      _isReady && !_showControls && !_showSearchBar,
    );
  }

  void _onVolumeKey(VolumeKeyDirection direction) {
    if (!mounted || !_isReady || _showControls || _showSearchBar) return;
    if (direction == VolumeKeyDirection.next) {
      _goToNextPage(
        hasPrevChapter: _currentChapter > 1,
        hasNextChapter: _currentChapter < _chapterCount,
        pageCount: _cachedPages.length,
      );
    } else {
      _goToPreviousPage(hasPrevChapter: _currentChapter > 1);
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

  bool get _isCurrentChapterBookmarked =>
      _bookmarks.any((b) => b.pageNumber == _currentChapter);

  Future<List<BookBookmark>> _toggleCurrentBookmark() async {
    try {
      BookBookmark? match;
      for (final b in _bookmarks) {
        if (b.pageNumber == _currentChapter) {
          match = b;
          break;
        }
      }
      final wasBookmarked = match != null && match.id != null;
      if (wasBookmarked) {
        await AppDatabase.instance.deleteBookmark(match.id!);
      } else {
        final chapterTitle = (_bookData != null &&
                _currentChapter >= 1 &&
                _currentChapter <= _bookData!.chapters.length)
            ? _bookData!.chapters[_currentChapter - 1].title
            : 'Capítulo $_currentChapter';
        await AppDatabase.instance.insertBookmark(
          BookBookmark(
            bookPath: widget.book.path,
            bookFingerprint: widget.book.fingerprint,
            pageNumber: _currentChapter,
            chapterProgress: _currentChapterProgress,
            label: chapterTitle.trim().isNotEmpty
                ? chapterTitle.trim()
                : 'Capítulo $_currentChapter',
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
                wasBookmarked ? 'Marcador removido' : 'Capítulo marcado',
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
          pageNumber: _currentChapter,
          chapterProgress: _currentChapterProgress,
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
      bookTitle: _bookData?.title ?? widget.book.title,
      unitLabel: 'Capítulo',
      currentPage: _currentChapter,
      isCurrentPageBookmarked: _isCurrentChapterBookmarked,
      bookmarks: _bookmarks,
      quotes: _quotes,
      onToggleCurrentBookmark: _toggleCurrentBookmark,
      onJumpToPage: (chapter) => _goToChapter(chapter, recordHistory: true),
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
            pageNumber: _currentChapter,
            chapterProgress: _currentChapterProgress,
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
    _volumeKeySub?.cancel();
    VolumeKeyService.instance.setEnabled(false);
    TtsService.instance.removeListener(_onTtsChanged);
    _saveDebounce?.cancel();
    _pageController?.dispose();
    _searchController.dispose();
    _persistProgressDeferred();
    CoverService.instance.resume();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations(const <DeviceOrientation>[]);
    super.dispose();
  }

  Future<void> _loadBook() async {
    try {
      final readablePath = await SafStorageService.resolveReadablePath(
        widget.book.path,
        fileSize: widget.book.fileSize,
        modifiedAt: widget.book.modifiedAt,
      );
      final parsed = await EpubParser.parseFile(
        readablePath,
        fallbackTitle: widget.book.title,
      );
      if (!mounted) return;
      final total = parsed.chapters.length;
      setState(() {
        _bookData = parsed;
        _chapterCount = total;
        _currentChapter = total > 0 ? _currentChapter.clamp(1, total) : 1;
        _isLoading = false;
        _isReady = total > 0;
      });
      _syncVolumeKeyInterception();
      if (total > 0) {
        _persistProgress();
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = '$error';
        _isLoading = false;
      });
    }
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

  double get _currentChapterProgress {
    if (_cachedPages.length <= 1) return 0.0;
    return (_currentPageInChapter / (_cachedPages.length - 1)).clamp(0.0, 1.0);
  }

  void _scheduleSaveProgress() {
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 350), _persistProgress);
  }

  void _persistProgress() {
    if (!_isReady) return;
    widget.libraryController.updateReadingProgress(
      path: widget.book.path,
      currentPage: _currentChapter,
      pageCount: _chapterCount,
      chapterProgress: _currentChapterProgress,
    );
  }

  void _persistProgressDeferred() {
    if (!_isReady) return;
    final controller = widget.libraryController;
    final path = widget.book.path;
    final current = _currentChapter;
    final total = _chapterCount;
    final chapterProgress = _currentChapterProgress;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      controller.updateReadingProgress(
        path: path,
        currentPage: current,
        pageCount: total,
        chapterProgress: chapterProgress,
      );
    });
  }

  void _goToChapter(
    int chapterNumber, {
    bool openAtLastPage = false,
    bool recordHistory = false,
  }) {
    if (!_isReady || _chapterCount <= 0) return;
    final target = chapterNumber.clamp(1, _chapterCount);
    if (target == _currentChapter && !_pendingOpenLastPage && !openAtLastPage) {
      return;
    }
    if (recordHistory) {
      _jumpHistory.recordJump(fromPage: _currentChapter, toPage: target);
    }
    _isTransitioningChapter = true;
    setState(() {
      _currentChapter = target;
      _currentPageInChapter = 0;
      _pendingInitialChapterProgress = null;
      _pendingOpenLastPage = openAtLastPage;
      _cachedChapterIndex = null;
    });
    _scheduleSaveProgress();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _isTransitioningChapter = false;
    });
  }

  void _jumpBack() {
    final previous = _jumpHistory.pop();
    if (previous == null) return;
    _goToChapter(previous, recordHistory: false);
  }

  void _goToPreviousPage({required bool hasPrevChapter}) {
    if (_isTransitioningChapter) return;
    final animated = widget.settingsController.typography.pageTurnAnimation;
    if (_currentPageInChapter > 0) {
      final targetViewIndex =
          (_currentPageInChapter - 1) + (hasPrevChapter ? 1 : 0);
      _pageController?.animateToPage(
        targetViewIndex,
        duration: Duration(milliseconds: animated ? 380 : 220),
        curve: animated ? Curves.easeInOutCubic : Curves.easeOutCubic,
      );
    } else if (_currentChapter > 1) {
      _goToChapter(_currentChapter - 1, openAtLastPage: true);
    }
  }

  void _goToNextPage({
    required bool hasPrevChapter,
    required bool hasNextChapter,
    required int pageCount,
  }) {
    if (_isTransitioningChapter) return;
    final animated = widget.settingsController.typography.pageTurnAnimation;
    if (_currentPageInChapter < pageCount - 1) {
      final targetViewIndex =
          (_currentPageInChapter + 1) + (hasPrevChapter ? 1 : 0);
      _pageController?.animateToPage(
        targetViewIndex,
        duration: Duration(milliseconds: animated ? 380 : 220),
        curve: animated ? Curves.easeInOutCubic : Curves.easeOutCubic,
      );
    } else if (_currentChapter < _chapterCount) {
      _goToChapter(_currentChapter + 1);
    }
  }

  void _onTtsChanged() {
    if (!mounted) return;
    final ttsState = TtsService.instance.state;
    if (_isReady &&
        ttsState.isActiveForBook(widget.book.path) &&
        ttsState.pageNumber >= 1 &&
        ttsState.pageNumber <= _chapterCount &&
        ttsState.pageNumber != _currentChapter) {
      _goToChapter(ttsState.pageNumber, recordHistory: false);
      return;
    }
    setState(() {});
  }

  Future<void> _handleListenPressed() async {
    if (!_isReady || _bookData == null || _bookData!.chapters.isEmpty) return;
    final tts = TtsService.instance;
    if (tts.state.isActiveForBook(widget.book.path)) {
      await tts.togglePlayPause();
      return;
    }

    final chapters = _bookData!.chapters;
    final startIndex = (_currentChapter - 1).clamp(0, chapters.length - 1);
    final currentHasText = chapters[startIndex].blocks.any(
      (block) => block.plainText.trim().isNotEmpty,
    );
    if (!currentHasText) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Esta página contém apenas imagem; avance para um capítulo com texto para ouvir.',
          ),
        ),
      );
      return;
    }
    final allChunks = <TtsChunk>[];

    for (var i = startIndex; i < chapters.length; i++) {
      final chapter = chapters[i];
      final paragraphs = chapter.blocks
          .map((block) => block.plainText)
          .where((text) => text.trim().isNotEmpty);
      allChunks.addAll(
        splitTextIntoTtsChunks(paragraphs, pageNumber: i + 1),
      );
    }

    if (allChunks.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Não foi possível extrair texto deste capítulo.'),
        ),
      );
      return;
    }

    const batchSize = 250;
    final initialBatch = allChunks.take(batchSize).toList(growable: false);
    final started = await tts.startQueue(
      bookPath: widget.book.path,
      bookTitle: _bookData?.title ?? widget.book.title,
      bookAuthor: _bookData?.author ?? widget.book.author ?? '',
      unitLabel: 'Capítulo',
      chunks: initialBatch,
      rate: widget.settingsController.ttsRate,
      pitch: widget.settingsController.ttsPitch,
      voiceName: widget.settingsController.ttsVoiceName,
      engine: widget.settingsController.ttsEngine,
    );

    if (started && allChunks.length > batchSize) {
      unawaited(
        _appendRemainingEpubChunks(allChunks, startOffset: batchSize),
      );
    }
  }

  Future<void> _appendRemainingEpubChunks(
    List<TtsChunk> allChunks, {
    required int startOffset,
  }) async {
    const batchSize = 250;
    for (var offset = startOffset; offset < allChunks.length; offset += batchSize) {
      if (!mounted) return;
      if (!TtsService.instance.state.isActiveForBook(widget.book.path)) {
        return;
      }
      final end = math.min<int>(allChunks.length, offset + batchSize);
      await TtsService.instance.appendChunks(
        bookPath: widget.book.path,
        chunks: allChunks.sublist(offset, end),
      );
    }
  }

  List<EpubPage> _ensurePagesForViewport({
    required EpubChapter chapter,
    required double contentWidth,
    required double contentHeight,
    required ReaderTypographySettings typography,
    required TextScaler textScaler,
  }) {
    final chapterChanged = _cachedChapterIndex != _currentChapter;
    final layoutChanged = _cachedWidth != contentWidth ||
        _cachedHeight != contentHeight ||
        _cachedTextScaler != textScaler ||
        !_sameTypography(_cachedTypography, typography);

    if (!chapterChanged && !layoutChanged) {
      return _cachedPages;
    }

    final previousPageCount = _cachedPages.length;
    final previousPageIndex = _currentPageInChapter;

    if (layoutChanged) {
      _chapterPagesCache.clear();
    }

    var pages = _chapterPagesCache[_currentChapter];
    if (pages == null) {
      pages = EpubPaginator.paginateChapter(
        chapter,
        maxWidth: contentWidth,
        maxHeight: contentHeight,
        typography: typography,
        textScaler: textScaler,
      );
      if (_chapterPagesCache.length >= 12) {
        _chapterPagesCache.remove(_chapterPagesCache.keys.first);
      }
      _chapterPagesCache[_currentChapter] = pages;
    }

    int targetPage;
    if (_pendingOpenLastPage) {
      targetPage = math.max(0, pages.length - 1);
      _pendingOpenLastPage = false;
      _pendingInitialChapterProgress = null;
    } else if (_pendingInitialChapterProgress != null) {
      final initialProgress = _pendingInitialChapterProgress!;
      _pendingInitialChapterProgress = null;
      targetPage = pages.length > 1
          ? (initialProgress * (pages.length - 1))
              .round()
              .clamp(0, pages.length - 1)
          : 0;
    } else if (chapterChanged) {
      targetPage = 0;
    } else if (previousPageCount > 1 && pages.length > 1) {
      final ratio = previousPageIndex / (previousPageCount - 1);
      targetPage = (ratio * (pages.length - 1)).round().clamp(0, pages.length - 1);
    } else {
      targetPage = 0;
    }

    _cachedChapterIndex = _currentChapter;
    _cachedWidth = contentWidth;
    _cachedHeight = contentHeight;
    _cachedTextScaler = textScaler;
    _cachedTypography = typography;
    _cachedPages = pages;
    _currentPageInChapter = targetPage;

    final hasPrevChapter = _currentChapter > 1;
    final targetViewIndex = targetPage + (hasPrevChapter ? 1 : 0);

    if (_pageController == null || chapterChanged) {
      final oldController = _pageController;
      _pageController = PageController(initialPage: targetViewIndex);
      if (oldController != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          oldController.dispose();
        });
      }
    } else if (_pageController!.hasClients) {
      _isTransitioningChapter = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_pageController != null && _pageController!.hasClients) {
          _pageController!.jumpToPage(targetViewIndex);
        }
        _isTransitioningChapter = false;
      });
    }

    return pages;
  }

  bool _sameTypography(
    ReaderTypographySettings? a,
    ReaderTypographySettings b,
  ) {
    if (a == null) return false;
    return a.fontFamily == b.fontFamily &&
        a.fontSize == b.fontSize &&
        a.lineHeight == b.lineHeight &&
        a.paragraphSpacing == b.paragraphSpacing &&
        a.horizontalPadding == b.horizontalPadding &&
        a.justified == b.justified;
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

  void _toggleFavorite() {
    setState(() {
      _isFavorite = !_isFavorite;
    });
    widget.libraryController.toggleFavorite(
      widget.book.copyWith(isFavorite: !_isFavorite),
    );
  }

  Future<void> _openChaptersSheet() async {
    final bookData = _bookData;
    if (bookData == null || bookData.chapters.isEmpty) return;
    final selectedChapter = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) {
        final theme = Theme.of(context);
        final colorScheme = theme.colorScheme;
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.62,
          minChildSize: 0.35,
          maxChildSize: 0.9,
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
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
                  child: Row(
                    children: <Widget>[
                      Text('Sumário', style: theme.textTheme.titleLarge),
                      const Spacer(),
                      Text(
                        '${bookData.chapters.length} capítulos',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: ListView.separated(
                    controller: scrollController,
                    itemCount: bookData.chapters.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final chapter = bookData.chapters[index];
                      final chapterNumber = index + 1;
                      final isCurrent = chapterNumber == _currentChapter;
                      return ListTile(
                        selected: isCurrent,
                        leading: Text(
                          '$chapterNumber',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: isCurrent
                                ? colorScheme.primary
                                : colorScheme.onSurface.withValues(alpha: 0.6),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        title: Text(
                          chapter.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'serif',
                            fontWeight:
                                isCurrent ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                        onTap: () => Navigator.of(context).pop(chapterNumber),
                      );
                    },
                  ),
                ),
              ],
            );
          },
        );
      },
    );

    if (selectedChapter != null && mounted) {
      _goToChapter(selectedChapter, recordHistory: true);
    }
  }

  void _runSearch(String query) {
    final trimmed = query.trim().toLowerCase();
    final bookData = _bookData;
    if (trimmed.isEmpty || bookData == null) {
      setState(() {
        _searchMatches = const <_EpubSearchMatch>[];
      });
      return;
    }

    final results = <_EpubSearchMatch>[];
    for (var i = 0; i < bookData.chapters.length; i++) {
      final chapter = bookData.chapters[i];
      final full = chapter.plainText;
      final lower = full.toLowerCase();
      var start = 0;
      while (true) {
        final idx = lower.indexOf(trimmed, start);
        if (idx == -1) break;
        final s = (idx - 34).clamp(0, full.length);
        final e = (idx + trimmed.length + 42).clamp(0, full.length);
        final snippet = full
            .substring(s, e)
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
        results.add(
          _EpubSearchMatch(
            chapterIndex: i + 1,
            chapterTitle: chapter.title,
            snippet:
                '${s > 0 ? '...' : ''}$snippet${e < full.length ? '...' : ''}',
          ),
        );
        if (results.length >= 150) break;
        start = idx + trimmed.length;
      }
      if (results.length >= 150) break;
    }

    setState(() {
      _searchMatches = results;
    });
  }

  Future<void> _openSearchMatchesSheet() async {
    if (_searchMatches.isEmpty) return;
    final selectedChapter = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) {
        final theme = Theme.of(context);
        final colorScheme = theme.colorScheme;
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.6,
          minChildSize: 0.35,
          maxChildSize: 0.9,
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
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
                  child: Row(
                    children: <Widget>[
                      Text('Ocorrências', style: theme.textTheme.titleLarge),
                      const Spacer(),
                      Text(
                        '${_searchMatches.length} encontradas',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: ListView.separated(
                    controller: scrollController,
                    itemCount: _searchMatches.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final match = _searchMatches[index];
                      return ListTile(
                        leading: Text(
                          'Cap. ${match.chapterIndex}',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colorScheme.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        title: Text(
                          match.snippet,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          match.chapterTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: () =>
                            Navigator.of(context).pop(match.chapterIndex),
                      );
                    },
                  ),
                ),
              ],
            );
          },
        );
      },
    );

    if (selectedChapter != null && mounted) {
      _goToChapter(selectedChapter, recordHistory: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.settingsController,
      builder: (context, _) {
        final readingTheme = widget.settingsController.readingTheme;
        final typography = widget.settingsController.typography;
        final pageBg = readingTheme.readerPageBackground;
        final pageText = readingTheme.readerTextColor;
        final ttsState = TtsService.instance.state;
        final isTtsActive = ttsState.isActiveForBook(widget.book.path);
        final progressPercent = _chapterCount > 1
            ? (((_currentChapter - 1) / (_chapterCount - 1)) * 100)
                .clamp(0, 100)
                .round()
            : (_isReady ? 100 : 0);

        final chapter = (_bookData != null &&
                _bookData!.chapters.isNotEmpty &&
                _currentChapter >= 1 &&
                _currentChapter <= _bookData!.chapters.length)
            ? _bookData!.chapters[_currentChapter - 1]
            : null;

        return Scaffold(
          backgroundColor: pageBg,
          body: Stack(
            children: <Widget>[
              Positioned.fill(
                child: _buildBody(
                  chapter: chapter,
                  pageBg: pageBg,
                  pageText: pageText,
                  typography: typography,
                  progressPercent: progressPercent,
                ),
              ),
              if (_showSearchBar)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: _EpubSearchBar(
                    controller: _searchController,
                    matchCount: _searchMatches.length,
                    readingTheme: readingTheme,
                    onChanged: _runSearch,
                    onShowMatches: _openSearchMatchesSheet,
                    onClose: () {
                      _searchController.clear();
                      setState(() {
                        _showSearchBar = false;
                        _searchMatches = const <_EpubSearchMatch>[];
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
                  child: _EpubTopBar(
                    title: _bookData?.title ?? widget.book.title,
                    isReady: _isReady,
                    isFavorite: _isFavorite,
                    isBookmarked: _isCurrentChapterBookmarked,
                    orientation: _orientation,
                    readingTheme: readingTheme,
                    isTtsActive: isTtsActive,
                    canListen: isTtsActive ||
                        (_bookData != null &&
                            _currentChapter >= 1 &&
                            _currentChapter <= _bookData!.chapters.length &&
                            _bookData!.chapters[_currentChapter - 1].blocks.any(
                              (b) => b.plainText.trim().isNotEmpty,
                            )),
                    onBack: () => Navigator.of(context).pop(),
                    onToggleBookmark: () {
                      _toggleCurrentBookmark();
                    },
                    onOpenAnnotations: _openAnnotationsSheet,
                    onOpenDictionary: () =>
                        DictionarySheet.show(context, initialWord: ''),
                    onOpenTranslate: () => TranslationSheet.show(context),
                    onToggleTts: _handleListenPressed,
                    onOpenSearch: () {
                      setState(() {
                        _showSearchBar = true;
                        _showControls = true;
                      });
                      _syncVolumeKeyInterception();
                    },
                    onOpenChapters: _openChaptersSheet,
                    onOpenAppearance: () => ReaderAppearanceSheet.show(
                      context,
                      settingsController: widget.settingsController,
                    ),
                    onToggleFavorite: _toggleFavorite,
                    onSelectOrientation: _selectOrientation,
                  ),
                ),
              if (_jumpHistory.isNotEmpty)
                Positioned(
                  left: 16,
                  bottom: (_showControls ? 118 : 42) + (isTtsActive ? 96 : 0),
                  child: Material(
                    color: readingTheme.chromeBackground.withValues(alpha: 0.94),
                    elevation: 4,
                    borderRadius: BorderRadius.circular(24),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(24),
                      onTap: _jumpBack,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(
                            color: readingTheme.chromeForeground
                                .withValues(alpha: 0.2),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(
                              Icons.undo_rounded,
                              size: 17,
                              color: readingTheme.chromeForeground,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Voltar cap. ${_jumpHistory.lastPage}',
                              style: TextStyle(
                                color: readingTheme.chromeForeground,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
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
                        _EpubBottomBar(
                          currentChapter: _currentChapter,
                          chapterCount: _chapterCount,
                          progressPercent: progressPercent,
                          readingTheme: readingTheme,
                          onChapterChanged: _goToChapter,
                          onPrevChapter: _currentChapter > 1
                              ? () => _goToChapter(_currentChapter - 1)
                              : null,
                          onNextChapter: _currentChapter < _chapterCount
                              ? () => _goToChapter(_currentChapter + 1)
                              : null,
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

  Widget _buildBody({
    required EpubChapter? chapter,
    required Color pageBg,
    required Color pageText,
    required ReaderTypographySettings typography,
    required int progressPercent,
  }) {
    if (_isLoading) {
      return Center(
        child: CircularProgressIndicator(color: pageText),
      );
    }

    if (_loadError != null || chapter == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(Icons.error_outline_rounded, size: 42, color: pageText),
              const SizedBox(height: 12),
              Text(
                'Não foi possível abrir este EPUB',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'serif',
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: pageText,
                ),
              ),
              if (_loadError != null) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  _loadError!,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    color: pageText.withValues(alpha: 0.72),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              FilledButton.tonal(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Voltar'),
              ),
            ],
          ),
        ),
      );
    }

    final safePadding = MediaQuery.paddingOf(context);
    final viewPadding = MediaQuery.viewPaddingOf(context);
    final textScaler = MediaQuery.textScalerOf(context);
    final measuredTop = math.max(safePadding.top, viewPadding.top) + 20.0;
    final measuredBottom = math.max(safePadding.bottom, viewPadding.bottom) + 42.0;
    final textAlign =
        typography.justified ? TextAlign.justify : TextAlign.start;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isLandscape = constraints.maxWidth > constraints.maxHeight;
        if (_lockedIsLandscape != isLandscape) {
          _lockedIsLandscape = isLandscape;
          _lockedTopInset = null;
          _lockedBottomInset = null;
        }
        final topInset = math.max(_lockedTopInset ?? 0.0, measuredTop);
        final bottomInset = math.max(_lockedBottomInset ?? 0.0, measuredBottom);
        _lockedTopInset = topInset;
        _lockedBottomInset = bottomInset;

        final contentWidth = math.min(
          680.0,
          math.max(120.0, constraints.maxWidth - typography.horizontalPadding * 2),
        );
        final contentHeight = math.max(
          140.0,
          constraints.maxHeight - topInset - bottomInset,
        );

        final pages = _ensurePagesForViewport(
          chapter: chapter,
          contentWidth: contentWidth,
          contentHeight: contentHeight,
          typography: typography,
          textScaler: textScaler,
        );

        final hasPrevChapter = _currentChapter > 1;
        final hasNextChapter = _currentChapter < _chapterCount;
        final totalItems =
            pages.length + (hasPrevChapter ? 1 : 0) + (hasNextChapter ? 1 : 0);

        return Stack(
          children: <Widget>[
            ReaderSelectableRegion(
              onHighlightQuote: _highlightSelectedText,
              onDefineWord: (selected) => DictionarySheet.show(
                context,
                initialWord: selected,
              ),
              onTranslateText: (selected) => TranslationSheet.show(
                context,
                initialText: selected,
              ),
              onShortTapUp: (localPosition) {
                final dx = localPosition.dx;
                if (dx < constraints.maxWidth * 0.20) {
                  _goToPreviousPage(hasPrevChapter: hasPrevChapter);
                } else if (dx > constraints.maxWidth * 0.80) {
                  _goToNextPage(
                    hasPrevChapter: hasPrevChapter,
                    hasNextChapter: hasNextChapter,
                    pageCount: pages.length,
                  );
                } else {
                  _toggleControls();
                }
              },
              child: PageView.builder(
                key: ValueKey<int>(_currentChapter),
                controller: _pageController,
                itemCount: totalItems,
                onPageChanged: (viewIndex) {
                  if (_isTransitioningChapter) return;
                  if (hasPrevChapter && viewIndex == 0) {
                    _goToChapter(_currentChapter - 1, openAtLastPage: true);
                    return;
                  }
                  if (hasNextChapter && viewIndex == totalItems - 1) {
                    _goToChapter(_currentChapter + 1);
                    return;
                  }
                  final pageIndex = viewIndex - (hasPrevChapter ? 1 : 0);
                  if (pageIndex >= 0 &&
                      pageIndex < pages.length &&
                      pageIndex != _currentPageInChapter) {
                    setState(() {
                      _currentPageInChapter = pageIndex;
                    });
                    _scheduleSaveProgress();
                  }
                },
                itemBuilder: (context, viewIndex) {
                  if ((hasPrevChapter && viewIndex == 0) ||
                      (hasNextChapter && viewIndex == totalItems - 1)) {
                    return Container(
                      color: pageBg,
                      alignment: Alignment.center,
                      child: Text(
                        viewIndex == 0
                            ? 'Capítulo anterior...'
                            : 'Próximo capítulo...',
                        style: TextStyle(
                          fontFamily: 'serif',
                          fontSize: 14,
                          color: pageText.withValues(alpha: 0.55),
                        ),
                      ),
                    );
                  }

                  final pageIndex = viewIndex - (hasPrevChapter ? 1 : 0);
                  final page = pages[pageIndex];

                  return ReaderPageTurnItem(
                    controller: _pageController!,
                    index: viewIndex,
                    enabled: typography.pageTurnAnimation,
                    pageBackgroundColor: pageBg,
                    child: Container(
                      color: pageBg,
                      padding: EdgeInsets.fromLTRB(
                        typography.horizontalPadding,
                        topInset,
                        typography.horizontalPadding,
                        bottomInset,
                      ),
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: SizedBox(
                          width: contentWidth,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              for (var i = 0; i < page.blocks.length; i++)
                                _buildBlock(
                                  block: page.blocks[i],
                                  isFirstOnPage: i == 0,
                                  isLastOnPage: i == page.blocks.length - 1,
                                  textColor: pageText,
                                  typography: typography,
                                  textAlign: textAlign,
                                  maxImageHeight: math.min(
                                    contentHeight * 0.72,
                                    420.0,
                                  ),
                                  chapterQuotes: _quotes
                                      .where((q) => q.pageNumber == _currentChapter)
                                      .toList(growable: false),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            if (!_showControls)
              Positioned(
                left: typography.horizontalPadding,
                right: typography.horizontalPadding,
                bottom: math.max(safePadding.bottom, viewPadding.bottom) + 12,
                child: IgnorePointer(
                  child: Row(
                    children: <Widget>[
                      Text(
                        'Cap. $_currentChapter/$_chapterCount • Pág. ${_currentPageInChapter + 1}/${pages.length}',
                        style: TextStyle(
                          fontSize: 11,
                          color: pageText.withValues(alpha: 0.52),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '$progressPercent%',
                        style: TextStyle(
                          fontSize: 11,
                          color: pageText.withValues(alpha: 0.52),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildBlock({
    required EpubBlock block,
    required bool isFirstOnPage,
    required bool isLastOnPage,
    required Color textColor,
    required ReaderTypographySettings typography,
    required TextAlign textAlign,
    required double maxImageHeight,
    required List<BookQuote> chapterQuotes,
  }) {
    if (block.type == EpubBlockType.image && block.imageBytes != null) {
      final bottomPad = isLastOnPage ? 0.0 : typography.paragraphSpacing;
      return Padding(
        padding: EdgeInsets.only(bottom: bottomPad),
        child: Center(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxImageHeight),
              child: Image.memory(
                block.imageBytes!,
                fit: BoxFit.contain,
                gaplessPlayback: true,
              ),
            ),
          ),
        ),
      );
    }

    final baseStyle = typography.toBaseTextStyle(color: textColor);

    if (block.type == EpubBlockType.heading1 ||
        block.type == EpubBlockType.heading2) {
      final isH1 = block.type == EpubBlockType.heading1;
      final topPad = isFirstOnPage ? 0.0 : (isH1 ? 18.0 : 12.0);
      return Padding(
        padding: EdgeInsets.only(
          top: topPad,
          bottom: isLastOnPage ? 0.0 : typography.paragraphSpacing + 4,
        ),
        child: Text(
          block.plainText,
          textAlign: TextAlign.center,
          style: baseStyle.copyWith(
            fontSize: typography.fontSize + (isH1 ? 6 : 3),
            fontWeight: FontWeight.w600,
            height: 1.3,
          ),
        ),
      );
    }

    final spans = block.runs
        .expand(
          (run) => buildHighlightedTextSpans(
            text: run.text,
            quotes: chapterQuotes,
            style: TextStyle(
              fontWeight: run.bold ? FontWeight.w700 : null,
              fontStyle: run.italic ? FontStyle.italic : null,
            ),
          ),
        )
        .toList(growable: false);

    final bottomPad = isLastOnPage ? 0.0 : typography.paragraphSpacing;

    if (block.type == EpubBlockType.quote) {
      return Padding(
        padding: EdgeInsets.only(
          left: 14,
          bottom: bottomPad,
        ),
        child: Container(
          padding: const EdgeInsets.only(left: 12),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(
                color: textColor.withValues(alpha: 0.3),
                width: 2.5,
              ),
            ),
          ),
          child: Text.rich(
            TextSpan(style: baseStyle, children: spans),
            textAlign: textAlign,
          ),
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.only(bottom: bottomPad),
      child: Text.rich(
        TextSpan(style: baseStyle, children: spans),
        textAlign: textAlign,
      ),
    );
  }
}

class _EpubTopBar extends StatelessWidget {
  const _EpubTopBar({
    required this.title,
    required this.isReady,
    required this.isFavorite,
    required this.isBookmarked,
    required this.orientation,
    required this.readingTheme,
    required this.isTtsActive,
    required this.canListen,
    required this.onBack,
    required this.onToggleBookmark,
    required this.onOpenAnnotations,
    required this.onOpenDictionary,
    required this.onOpenTranslate,
    required this.onToggleTts,
    required this.onOpenSearch,
    required this.onOpenChapters,
    required this.onOpenAppearance,
    required this.onToggleFavorite,
    required this.onSelectOrientation,
  });

  final String title;
  final bool isReady;
  final bool isFavorite;
  final bool isBookmarked;
  final ReaderOrientation orientation;
  final ReadingTheme readingTheme;
  final bool isTtsActive;
  final bool canListen;
  final VoidCallback onBack;
  final VoidCallback onToggleBookmark;
  final VoidCallback onOpenAnnotations;
  final VoidCallback onOpenDictionary;
  final VoidCallback onOpenTranslate;
  final VoidCallback onToggleTts;
  final VoidCallback onOpenSearch;
  final VoidCallback onOpenChapters;
  final VoidCallback onOpenAppearance;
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
                    ? 'Remover marcador deste capítulo'
                    : 'Marcar capítulo',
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
                tooltip: 'Sumário',
                onPressed: isReady ? onOpenChapters : null,
                icon: Icon(Icons.toc_rounded, color: fg),
              ),
              PopupMenuButton<_EpubMenuAction>(
                tooltip: 'Mais opções',
                icon: Icon(Icons.more_vert_rounded, color: fg),
                onSelected: (action) {
                  switch (action) {
                    case _EpubMenuAction.listen:
                      onToggleTts();
                    case _EpubMenuAction.appearance:
                      onOpenAppearance();
                    case _EpubMenuAction.annotations:
                      onOpenAnnotations();
                    case _EpubMenuAction.dictionary:
                      onOpenDictionary();
                    case _EpubMenuAction.translate:
                      onOpenTranslate();
                    case _EpubMenuAction.orientation:
                      onSelectOrientation();
                    case _EpubMenuAction.favorite:
                      onToggleFavorite();
                  }
                },
                itemBuilder: (context) => <PopupMenuEntry<_EpubMenuAction>>[
                  PopupMenuItem<_EpubMenuAction>(
                    value: _EpubMenuAction.listen,
                    enabled: isReady && canListen,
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
                            !canListen
                                ? 'Ouvir livro (página sem texto)'
                                : isTtsActive
                                    ? 'Pausar / Retomar voz'
                                    : 'Ouvir livro (voz)',
                          ),
                        ),
                      ],
                    ),
                  ),
                  const PopupMenuItem<_EpubMenuAction>(
                    value: _EpubMenuAction.appearance,
                    child: Row(
                      children: <Widget>[
                        Icon(Icons.text_fields_rounded, size: 20),
                        SizedBox(width: 10),
                        Text('Fonte e layout (Aa)'),
                      ],
                    ),
                  ),
                  const PopupMenuItem<_EpubMenuAction>(
                    value: _EpubMenuAction.annotations,
                    child: Row(
                      children: <Widget>[
                        Icon(Icons.bookmarks_outlined, size: 20),
                        SizedBox(width: 10),
                        Text('Marcadores e citações'),
                      ],
                    ),
                  ),
                  const PopupMenuItem<_EpubMenuAction>(
                    value: _EpubMenuAction.dictionary,
                    child: Row(
                      children: <Widget>[
                        Icon(Icons.menu_book_outlined, size: 20),
                        SizedBox(width: 10),
                        Text('Dicionário'),
                      ],
                    ),
                  ),
                  const PopupMenuItem<_EpubMenuAction>(
                    value: _EpubMenuAction.translate,
                    child: Row(
                      children: <Widget>[
                        Icon(Icons.translate_rounded, size: 20),
                        SizedBox(width: 10),
                        Text('Traduzir'),
                      ],
                    ),
                  ),
                  PopupMenuItem<_EpubMenuAction>(
                    value: _EpubMenuAction.orientation,
                    child: Row(
                      children: <Widget>[
                        Icon(orientation.icon, size: 20),
                        const SizedBox(width: 10),
                        Text('Orientação (${orientation.label})'),
                      ],
                    ),
                  ),
                  PopupMenuItem<_EpubMenuAction>(
                    value: _EpubMenuAction.favorite,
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

class _EpubSearchBar extends StatelessWidget {
  const _EpubSearchBar({
    required this.controller,
    required this.matchCount,
    required this.readingTheme,
    required this.onChanged,
    required this.onShowMatches,
    required this.onClose,
  });

  final TextEditingController controller;
  final int matchCount;
  final ReadingTheme readingTheme;
  final ValueChanged<String> onChanged;
  final VoidCallback onShowMatches;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final fg = readingTheme.chromeForeground;
    return Material(
      color: readingTheme.chromeBackground.withValues(alpha: 0.97),
      elevation: 3,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
          child: Row(
            children: <Widget>[
              IconButton(
                tooltip: 'Fechar busca',
                onPressed: onClose,
                icon: Icon(Icons.close_rounded, color: fg),
              ),
              Expanded(
                child: TextField(
                  controller: controller,
                  autofocus: true,
                  onChanged: onChanged,
                  style: TextStyle(color: fg, fontSize: 15),
                  decoration: InputDecoration(
                    hintText: 'Buscar no livro...',
                    hintStyle: TextStyle(color: fg.withValues(alpha: 0.55)),
                    border: InputBorder.none,
                    isDense: true,
                  ),
                ),
              ),
              if (controller.text.trim().isNotEmpty)
                TextButton(
                  onPressed: matchCount > 0 ? onShowMatches : null,
                  child: Text(
                    '$matchCount',
                    style: TextStyle(
                      color: fg,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EpubBottomBar extends StatelessWidget {
  const _EpubBottomBar({
    required this.currentChapter,
    required this.chapterCount,
    required this.progressPercent,
    required this.readingTheme,
    required this.onChapterChanged,
    required this.onPrevChapter,
    required this.onNextChapter,
  });

  final int currentChapter;
  final int chapterCount;
  final int progressPercent;
  final ReadingTheme readingTheme;
  final ValueChanged<int> onChapterChanged;
  final VoidCallback? onPrevChapter;
  final VoidCallback? onNextChapter;

  @override
  Widget build(BuildContext context) {
    final fg = readingTheme.chromeForeground;
    final hasMultiple = chapterCount > 1;
    final sliderValue =
        hasMultiple ? currentChapter.clamp(1, chapterCount).toDouble() : 1.0;

    return Material(
      color: readingTheme.chromeBackground.withValues(alpha: 0.95),
      elevation: 4,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Text(
                    chapterCount > 0
                        ? 'Capítulo $currentChapter de $chapterCount'
                        : 'Carregando...',
                    style: TextStyle(
                      color: fg,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  if (chapterCount > 0)
                    Text(
                      '$progressPercent%',
                      style: TextStyle(
                        color: fg.withValues(alpha: 0.78),
                        fontSize: 13,
                      ),
                    ),
                ],
              ),
              Row(
                children: <Widget>[
                  IconButton(
                    tooltip: 'Capítulo anterior',
                    onPressed: onPrevChapter,
                    icon: Icon(
                      Icons.chevron_left_rounded,
                      color: onPrevChapter != null
                          ? fg
                          : fg.withValues(alpha: 0.3),
                    ),
                  ),
                  Expanded(
                    child: Slider(
                      value: sliderValue,
                      min: 1,
                      max: hasMultiple ? chapterCount.toDouble() : 1,
                      divisions: hasMultiple && chapterCount <= 50
                          ? chapterCount - 1
                          : null,
                      onChanged: hasMultiple
                          ? (value) => onChapterChanged(value.round())
                          : null,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Próximo capítulo',
                    onPressed: onNextChapter,
                    icon: Icon(
                      Icons.chevron_right_rounded,
                      color: onNextChapter != null
                          ? fg
                          : fg.withValues(alpha: 0.3),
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
