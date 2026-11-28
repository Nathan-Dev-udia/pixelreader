import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../controllers/library_controller.dart';
import '../../controllers/settings_controller.dart';
import '../../core/services/cover_service.dart';
import '../../core/theme/app_theme.dart';
import '../../models/book.dart';
import 'jump_history.dart';
import 'widgets/reader_outline_sheet.dart';
import 'widgets/reader_search_bar.dart';
import 'widgets/reader_thumbnails_sheet.dart';

enum _OrientationLock {
  auto('Rotação livre', Icons.screen_rotation_rounded),
  portrait('Retrato travado', Icons.stay_current_portrait_rounded),
  landscape('Paisagem travada', Icons.stay_current_landscape_rounded);

  const _OrientationLock(this.tooltip, this.icon);

  final String tooltip;
  final IconData icon;
}

enum _ReaderMenuAction {
  orientation,
  favorite,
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

  PdfTextSearcher? _textSearcher;
  PdfDocument? _document;
  List<PdfOutlineNode> _outline = const <PdfOutlineNode>[];
  late int _currentPage;
  late int _pageCount;
  late bool _isFavorite;
  bool _showControls = true;
  bool _showSearchBar = false;
  bool _isReady = false;
  bool _suppressAutoJumpRecord = false;
  _OrientationLock _orientationLock = _OrientationLock.auto;
  Timer? _saveDebounce;

  @override
  void initState() {
    super.initState();
    CoverService.instance.pause();
    _currentPage = widget.book.currentPage < 1 ? 1 : widget.book.currentPage;
    _pageCount = widget.book.pageCount;
    _isFavorite = widget.book.isFavorite;
  }

  @override
  void dispose() {
    _saveDebounce?.cancel();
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

  Future<void> _cycleOrientationLock() async {
    final next = switch (_orientationLock) {
      _OrientationLock.auto => _OrientationLock.portrait,
      _OrientationLock.portrait => _OrientationLock.landscape,
      _OrientationLock.landscape => _OrientationLock.auto,
    };

    setState(() {
      _orientationLock = next;
    });

    switch (next) {
      case _OrientationLock.auto:
        await SystemChrome.setPreferredOrientations(
          const <DeviceOrientation>[],
        );
      case _OrientationLock.portrait:
        await SystemChrome.setPreferredOrientations(
          const <DeviceOrientation>[DeviceOrientation.portraitUp],
        );
      case _OrientationLock.landscape:
        await SystemChrome.setPreferredOrientations(
          const <DeviceOrientation>[
            DeviceOrientation.landscapeLeft,
            DeviceOrientation.landscapeRight,
          ],
        );
    }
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

  Future<void> _openOutline() async {
    if (!_isReady) return;
    final selected = await ReaderOutlineSheet.show(
      context,
      outline: _outline,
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
    return AnimatedBuilder(
      animation: widget.settingsController,
      builder: (context, _) {
        final readingTheme = widget.settingsController.readingTheme;
        final colorFilter = readingTheme.pageColorFilter;
        final progressPercent = _pageCount > 1
            ? (((_currentPage - 1) / (_pageCount - 1)) * 100)
                .clamp(0, 100)
                .round()
            : (_isReady ? 100 : 0);

        final Widget viewer = ColorFiltered(
          colorFilter: colorFilter ?? _identityColorFilter,
          child: PdfViewer.file(
            widget.book.path,
            controller: _viewerController,
            initialPageNumber: _currentPage,
            params: PdfViewerParams(
              backgroundColor: readingTheme.viewerBackground,
              pagePaintCallbacks: <PdfViewerPagePaintCallback>[
                _paintSearchMatches,
              ],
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
                });
                _persistProgress();
                _loadOutline(document);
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
          backgroundColor: readingTheme.viewerBackground,
          body: Stack(
            children: <Widget>[
              Positioned.fill(child: viewer),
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
                    isFavorite: _isFavorite,
                    orientationLock: _orientationLock,
                    readingTheme: readingTheme,
                    onBack: () => Navigator.of(context).pop(),
                    onOpenSearch: () {
                      if (_textSearcher == null) return;
                      setState(() {
                        _showSearchBar = true;
                        _showControls = true;
                      });
                    },
                    onOpenOutline: _openOutline,
                    onOpenThumbnails: _openThumbnails,
                    onToggleFavorite: _toggleFavorite,
                    onCycleOrientation: _cycleOrientationLock,
                  ),
                ),
              if (_jumpHistory.isNotEmpty)
                Positioned(
                  left: 16,
                  bottom: _showControls ? 156 : 24,
                  child: _JumpBackPill(
                    pageNumber: _jumpHistory.lastPage!,
                    readingTheme: readingTheme,
                    onPressed: _jumpBack,
                  ),
                ),
              if (_showControls)
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  child: _ReaderBottomBar(
                    currentPage: _currentPage,
                    pageCount: _pageCount,
                    progressPercent: progressPercent,
                    activeTheme: readingTheme,
                    onPageChanged: (page) => _jumpToPage(page),
                    onTapPageLabel: _openGoToPageDialog,
                    onThemeSelected: widget.settingsController.setReadingTheme,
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
    required this.isFavorite,
    required this.orientationLock,
    required this.readingTheme,
    required this.onBack,
    required this.onOpenSearch,
    required this.onOpenOutline,
    required this.onOpenThumbnails,
    required this.onToggleFavorite,
    required this.onCycleOrientation,
  });

  final String title;
  final bool isReady;
  final bool isFavorite;
  final _OrientationLock orientationLock;
  final ReadingTheme readingTheme;
  final VoidCallback onBack;
  final VoidCallback onOpenSearch;
  final VoidCallback onOpenOutline;
  final VoidCallback onOpenThumbnails;
  final VoidCallback onToggleFavorite;
  final VoidCallback onCycleOrientation;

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
                tooltip: 'Buscar no livro',
                onPressed: isReady ? onOpenSearch : null,
                icon: Icon(Icons.search_rounded, color: fg),
              ),
              IconButton(
                tooltip: 'Sumário',
                onPressed: isReady ? onOpenOutline : null,
                icon: Icon(Icons.toc_rounded, color: fg),
              ),
              IconButton(
                tooltip: 'Miniaturas de páginas',
                onPressed: isReady ? onOpenThumbnails : null,
                icon: Icon(Icons.grid_view_rounded, color: fg),
              ),
              PopupMenuButton<_ReaderMenuAction>(
                tooltip: 'Mais opções',
                icon: Icon(Icons.more_vert_rounded, color: fg),
                onSelected: (action) {
                  switch (action) {
                    case _ReaderMenuAction.orientation:
                      onCycleOrientation();
                    case _ReaderMenuAction.favorite:
                      onToggleFavorite();
                  }
                },
                itemBuilder: (context) => <PopupMenuEntry<_ReaderMenuAction>>[
                  PopupMenuItem<_ReaderMenuAction>(
                    value: _ReaderMenuAction.orientation,
                    child: Row(
                      children: <Widget>[
                        Icon(orientationLock.icon, size: 20),
                        const SizedBox(width: 10),
                        Text(orientationLock.tooltip),
                      ],
                    ),
                  ),
                  PopupMenuItem<_ReaderMenuAction>(
                    value: _ReaderMenuAction.favorite,
                    child: Row(
                      children: <Widget>[
                        Icon(
                          isFavorite
                              ? Icons.bookmark_rounded
                              : Icons.bookmark_border_rounded,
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
