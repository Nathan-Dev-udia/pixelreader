import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../controllers/library_controller.dart';
import '../../controllers/settings_controller.dart';
import '../../core/services/app_update_service.dart';
import '../../core/services/external_file_intent_service.dart';
import '../../core/services/file_fingerprint.dart';
import '../../core/services/firebase_sync_service.dart';
import '../../core/services/tts_service.dart';
import '../../models/book.dart';
import '../folders/folders_screen.dart';
import '../library/library_screen.dart';
import '../reader/epub_reader_screen.dart';
import '../reader/reader_screen.dart';
import '../settings/settings_screen.dart';
import '../update/app_update_dialog.dart';
import '../wishlist/wishlist_screen.dart';
import 'reading_now_screen.dart';

/// Estrutura principal de navegação em 4 abas:
/// Início, Biblioteca, Quero ler (Lista de desejos) e Perfil.
class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.settingsController,
    required this.libraryController,
  });

  final SettingsController settingsController;
  final LibraryController libraryController;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  final AppUpdateService _updateService = AppUpdateService();
  int _selectedIndex = 0;
  String? _lastSavedTtsBookPath;
  int _lastSavedTtsPage = -1;
  StreamSubscription<ExternalOpenFileRequest>? _externalFileSub;
  StreamSubscription<String>? _playUpdateEventsSub;
  bool _playDownloadedPromptVisible = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    TtsService.instance.ensureListening();
    TtsService.instance.addListener(_onGlobalTtsChanged);
    if (!kIsWeb && Platform.isAndroid) {
      _externalFileSub = ExternalFileIntentService.instance.onFileOpened
          .listen((req) {
            unawaited(_openExternalBook(req));
          });
      if (AppUpdateService.isPlayInAppUpdateEnabled) {
        _playUpdateEventsSub = _updateService.onPlayUpdateEvents.listen((event) {
          if (event == 'downloaded' && mounted) {
            _showPlayUpdateDownloadedSnackBar();
          }
        });
      }
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkAppUpdatesOnStartup();
      if (!kIsWeb && Platform.isAndroid) {
        unawaited(_consumeInitialExternalFile());
      }
    });
  }

  @override
  void dispose() {
    unawaited(_externalFileSub?.cancel());
    unawaited(_playUpdateEventsSub?.cancel());
    WidgetsBinding.instance.removeObserver(this);
    TtsService.instance.removeListener(_onGlobalTtsChanged);
    super.dispose();
  }

  Future<void> _consumeInitialExternalFile() async {
    final pending =
        await ExternalFileIntentService.instance.consumePendingFile();
    if (pending != null && mounted) {
      await _openExternalBook(pending);
    }
  }

  Future<void> _openExternalBook(ExternalOpenFileRequest request) async {
    if (!mounted) return;
    final file = File(request.path);
    if (!await file.exists()) return;

    final fingerprint = computeFileFingerprintSync(file);
    Book? existingBook;
    for (final book in widget.libraryController.allBooks) {
      if (book.path == request.path ||
          (fingerprint != null && book.fingerprint == fingerprint)) {
        existingBook = book;
        break;
      }
    }

    final bookToOpen =
        existingBook ??
        Book(
          path: request.path,
          title: request.title,
          folderPath: file.parent.path,
          fileSize: request.fileSize > 0
              ? request.fileSize
              : await file.length(),
          modifiedAt: request.modifiedAt,
          fingerprint: fingerprint,
        );

    if (!mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => (request.isEpub || bookToOpen.format == BookFormat.epub)
            ? EpubReaderScreen(
                book: bookToOpen,
                settingsController: widget.settingsController,
                libraryController: widget.libraryController,
              )
            : ReaderScreen(
                book: bookToOpen,
                settingsController: widget.settingsController,
                libraryController: widget.libraryController,
              ),
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final sync = FirebaseSyncService.instance;
      if (sync.isSignedIn && sync.hasPendingPush) {
        unawaited(
          sync.syncNow(
            libraryController: widget.libraryController,
            settingsController: widget.settingsController,
          ),
        );
      }
      if (!kDebugMode &&
          !kIsWeb &&
          Platform.isAndroid &&
          AppUpdateService.isPlayInAppUpdateEnabled) {
        unawaited(_checkPlayStoreUpdatesSilently(startIfAvailable: false));
      }
    }
  }

  void _onGlobalTtsChanged() {
    final ttsState = TtsService.instance.state;
    if (!ttsState.isActive ||
        ttsState.status == TtsStatus.error ||
        ttsState.bookPath == null ||
        ttsState.pageNumber <= 0) {
      return;
    }
    if (ttsState.bookPath == _lastSavedTtsBookPath &&
        ttsState.pageNumber == _lastSavedTtsPage) {
      return;
    }
    _lastSavedTtsBookPath = ttsState.bookPath;
    _lastSavedTtsPage = ttsState.pageNumber;

    Book? existingBook;
    for (final item in widget.libraryController.allBooks) {
      if (item.path == ttsState.bookPath) {
        existingBook = item;
        break;
      }
    }
    unawaited(
      widget.libraryController.updateReadingProgress(
        path: ttsState.bookPath!,
        currentPage: ttsState.pageNumber,
        pageCount: existingBook?.pageCount ?? 0,
      ),
    );
  }

  void _showPlayUpdateDownloadedSnackBar() {
    if (!mounted || _playDownloadedPromptVisible) return;
    _playDownloadedPromptVisible = true;
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(days: 1),
        content: const Text('Atualização baixada e pronta para instalar.'),
        action: SnackBarAction(
          label: 'Reiniciar',
          onPressed: () {
            unawaited(_updateService.completePlayStoreUpdate());
          },
        ),
      ),
    ).closed.whenComplete(() {
      _playDownloadedPromptVisible = false;
    });
  }

  Future<void> _checkPlayStoreUpdatesSilently({
    required bool startIfAvailable,
  }) async {
    try {
      final info = await _updateService.checkPlayStoreUpdate();
      if (!mounted) return;
      switch (info.status) {
        case PlayUpdateCheckStatus.downloaded:
          _showPlayUpdateDownloadedSnackBar();
        case PlayUpdateCheckStatus.inProgress:
          await _updateService.startPlayStoreUpdate(immediate: true);
        case PlayUpdateCheckStatus.updateAvailable:
          if (startIfAvailable) {
            await _updateService.startPlayStoreUpdate();
          }
        case PlayUpdateCheckStatus.disabled:
        case PlayUpdateCheckStatus.upToDate:
        case PlayUpdateCheckStatus.notOwned:
        case PlayUpdateCheckStatus.error:
          break;
      }
    } catch (_) {
      // Verificação silenciosa em segundo plano.
    }
  }

  Future<void> _checkAppUpdatesOnStartup() async {
    if (kDebugMode || kIsWeb || !Platform.isAndroid || !mounted) return;
    if (AppUpdateService.isPlayInAppUpdateEnabled) {
      await _checkPlayStoreUpdatesSilently(startIfAvailable: true);
      return;
    }
    if (!AppUpdateService.isSelfUpdateEnabled) return;
    try {
      final whatsNew = await _updateService.consumeWhatsNewIfUpdated();
      if (!mounted) return;
      if (whatsNew != null) {
        await showDialog<void>(
          context: context,
          builder: (context) => WhatsNewDialog(info: whatsNew),
        );
        return;
      }

      final update = await _updateService.checkForUpdate();
      if (!mounted || !update.hasUpdate) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AppUpdateDialog(
          updateInfo: update,
          updateService: _updateService,
        ),
      );
    } catch (_) {
      // Verificação silenciosa em segundo plano na inicialização.
    }
  }

  void _openFoldersScreen() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => FoldersScreen(
          settingsController: widget.settingsController,
          libraryController: widget.libraryController,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      ReadingNowScreen(
        settingsController: widget.settingsController,
        libraryController: widget.libraryController,
        onOpenLibraryTab: () => setState(() => _selectedIndex = 1),
        onOpenFolders: _openFoldersScreen,
      ),
      LibraryScreen(
        settingsController: widget.settingsController,
        libraryController: widget.libraryController,
        onOpenFoldersTab: _openFoldersScreen,
      ),
      WishlistScreen(
        settingsController: widget.settingsController,
        libraryController: widget.libraryController,
      ),
      SettingsScreen(
        settingsController: widget.settingsController,
        libraryController: widget.libraryController,
      ),
    ];

    return Scaffold(
      body: IndexedStack(
        index: _selectedIndex,
        children: pages,
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (index) {
          setState(() => _selectedIndex = index);
        },
        destinations: const <NavigationDestination>[
          NavigationDestination(
            icon: Icon(Icons.auto_stories_outlined),
            selectedIcon: Icon(Icons.auto_stories_rounded),
            label: 'Início',
          ),
          NavigationDestination(
            icon: Icon(Icons.library_books_outlined),
            selectedIcon: Icon(Icons.library_books_rounded),
            label: 'Biblioteca',
          ),
          NavigationDestination(
            icon: Icon(Icons.favorite_outline_rounded),
            selectedIcon: Icon(Icons.favorite_rounded),
            label: 'Quero ler',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline_rounded),
            selectedIcon: Icon(Icons.person_rounded),
            label: 'Perfil',
          ),
        ],
      ),
    );
  }
}
