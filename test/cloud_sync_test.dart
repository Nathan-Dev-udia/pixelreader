import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:pixelreader/app.dart';
import 'package:pixelreader/controllers/library_controller.dart';
import 'package:pixelreader/controllers/settings_controller.dart';
import 'package:pixelreader/core/database/app_database.dart';
import 'package:pixelreader/core/services/firebase_sync_service.dart';
import 'package:pixelreader/core/services/settings_service.dart';
import 'package:pixelreader/core/theme/app_theme.dart';
import 'package:pixelreader/features/auth/cloud_login_screen.dart';
import 'package:pixelreader/models/book.dart';
import 'package:pixelreader/models/cloud_sync_payload.dart';
import 'package:pixelreader/models/reader_typography.dart';
import 'package:pixelreader/models/shelf.dart';
import 'package:pixelreader/models/wishlist_item.dart';

class _FakeCloudBackend implements CloudSyncBackend {
  _FakeCloudBackend({
    CloudSyncUser? initialUser,
    this.remoteData,
  }) : _currentUser = initialUser;

  final StreamController<CloudSyncUser?> _authController =
      StreamController<CloudSyncUser?>.broadcast();

  CloudSyncUser? _currentUser;
  CloudSyncData? remoteData;
  CloudSyncData? lastSavedData;
  int fetchCount = 0;
  int saveCount = 0;
  bool throwOnFetch = false;
  bool throwOnSave = false;

  @override
  CloudSyncUser? get currentUser => _currentUser;

  @override
  Stream<CloudSyncUser?> authStateChanges() => _authController.stream;

  @override
  Future<CloudSyncUser?> signInWithGoogle() async {
    _currentUser = const CloudSyncUser(
      uid: 'uid-123',
      email: 'leitor@pixelreader.app',
      displayName: 'Leitor Teste',
    );
    _authController.add(_currentUser);
    return _currentUser;
  }

  @override
  Future<void> signOut() async {
    _currentUser = null;
    _authController.add(null);
  }

  @override
  Future<CloudSyncData?> fetchSyncData(String uid) async {
    fetchCount++;
    if (throwOnFetch) {
      throw Exception('offline');
    }
    return remoteData;
  }

  @override
  Future<void> saveSyncData(String uid, CloudSyncData data) async {
    saveCount++;
    if (throwOnSave) {
      throw Exception('offline');
    }
    lastSavedData = data;
    remoteData = data;
  }

  void dispose() {
    unawaited(_authController.close());
  }
}

class _FakeSyncDatabase implements AppDatabase {
  @override
  VoidCallback? onUserDataChanged;

  CloudSyncData localSnapshot = const CloudSyncData();
  CloudSyncData? lastMergedRemote;
  bool mergeReturnsChanged = false;
  int resetForAccountSwitchCount = 0;
  List<Book> books = const <Book>[];

  @override
  Future<void> resetCloudSyncedDataForAccountSwitch() async {
    resetForAccountSwitchCount++;
    localSnapshot = const CloudSyncData();
  }

  @override
  Future<CloudSyncData> exportCloudSyncData({
    CloudSettingsPayload? settings,
  }) async {
    return localSnapshot.copyWith(settings: settings);
  }

  @override
  Future<bool> mergeCloudSyncData(CloudSyncData remote) async {
    lastMergedRemote = remote;
    if (mergeReturnsChanged) {
      final mergedBooks = <String, CloudBookEntry>{
        ...localSnapshot.books,
        ...remote.books,
      };
      localSnapshot = localSnapshot.copyWith(books: mergedBooks);
    }
    return mergeReturnsChanged;
  }

  @override
  Future<List<Book>> getAllBooks() async => books;

  @override
  Future<List<Shelf>> getAllShelves() async => const <Shelf>[];

  @override
  Future<Map<int, List<String>>> getAllShelfMemberships() async =>
      <int, List<String>>{};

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
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('CloudSyncData serialization', () {
    test('round-trips all 4 Firestore docs accurately', () {
      const payload = CloudSyncData(
        updatedAt: 1700000000000,
        books: <String, CloudBookEntry>{
          'fp_dune': CloudBookEntry(
            fingerprint: 'fp_dune',
            title: 'Duna',
            pageCount: 680,
            currentPage: 680,
            chapterProgress: 1.0,
            lastReadAt: 1700000000000,
            author: 'Frank Herbert',
            genre: 'Ficção Científica',
            series: 'Duna',
            seriesIndex: 1.0,
            publishedYear: 1965,
            rating: 4.8,
            ratingsCount: 1200,
            isFavorite: true,
            isRead: true,
            finishedAt: 1700000000000,
            shelfNames: <String>['Favoritos', 'Sci-Fi'],
            updatedAt: 1700000000000,
          ),
        },
        shelves: <CloudShelfEntry>[
          CloudShelfEntry(
            name: 'Sci-Fi',
            createdAt: 1699000000000,
            bookFingerprints: <String>['fp_dune'],
          ),
        ],
        bookmarks: <CloudBookmarkEntry>[
          CloudBookmarkEntry(
            bookFingerprint: 'fp_dune',
            pageNumber: 120,
            chapterProgress: 0.25,
            label: 'Capítulo 5',
            createdAt: 1699500000000,
          ),
        ],
        quotes: <CloudQuoteEntry>[
          CloudQuoteEntry(
            bookFingerprint: 'fp_dune',
            pageNumber: 42,
            quoteText: 'O medo é o assassino da mente.',
            note: 'Clássico',
            color: 'blue',
            createdAt: 1699600000000,
          ),
        ],
        wishlistFolders: <CloudWishlistFolderEntry>[
          CloudWishlistFolderEntry(name: 'Ler em 2027', createdAt: 1699700000000),
        ],
        wishlistItems: <CloudWishlistItemEntry>[
          CloudWishlistItemEntry(
            title: 'O Messias de Duna',
            author: 'Frank Herbert',
            source: 'Google Books',
            isFavorite: true,
            addedAt: 1699800000000,
            folderNames: <String>['Ler em 2027'],
          ),
        ],
        deletedShelves: <String, int>{'antiga': 1699900000000},
        deletedBookmarks: <String, int>{'fp_dune|10|1699100000000|Velho': 1699910000000},
        deletedQuotes: <String, int>{'fp_dune|11|1699200000000|Apagada': 1699920000000},
        deletedWishlistFolders: <String, int>{'pasta antiga': 1699930000000},
        deletedWishlistItems: <String, int>{'livro antigo|autor': 1699940000000},
        settings: CloudSettingsPayload(
          appThemeStyle: AppThemeStyle.dark,
          readingTheme: ReadingTheme.sepia,
          libraryViewMode: LibraryViewMode.grid,
          shelvesGridView: true,
          typography: ReaderTypographySettings(
            fontFamily: ReaderFontFamily.lato,
            fontSize: 20.0,
            lineHeight: 1.7,
            paragraphSpacing: 14.0,
            horizontalPadding: 28.0,
            justified: false,
            pageTurnAnimation: false,
          ),
          ttsRate: 1.25,
          ttsPitch: 1.1,
          ttsVoiceName: 'pt-BR-Francisca',
          ttsEngine: 'edge',
          updatedAt: 1700000000000,
        ),
      );

      final restored = CloudSyncData.fromFirestoreDocs(
        booksDoc: payload.toBooksDoc(),
        shelvesDoc: payload.toShelvesDoc(),
        annotationsDoc: payload.toAnnotationsDoc(),
        wishlistAndSettingsDoc: payload.toWishlistAndSettingsDoc(),
      );

      expect(restored.books.length, 1);
      final dune = restored.books['fp_dune']!;
      expect(dune.title, 'Duna');
      expect(dune.isRead, isTrue);
      expect(dune.finishedAt, 1700000000000);
      expect(dune.shelfNames, <String>['Favoritos', 'Sci-Fi']);
      expect(restored.shelves.single.bookFingerprints, <String>['fp_dune']);
      expect(restored.bookmarks.single.label, 'Capítulo 5');
      expect(restored.quotes.single.color, 'blue');
      expect(restored.wishlistFolders.single.name, 'Ler em 2027');
      expect(restored.wishlistItems.single.folderNames, <String>['Ler em 2027']);
      expect(restored.deletedShelves, <String, int>{'antiga': 1699900000000});
      expect(
        restored.deletedBookmarks,
        <String, int>{'fp_dune|10|1699100000000|Velho': 1699910000000},
      );
      expect(
        restored.deletedQuotes,
        <String, int>{'fp_dune|11|1699200000000|Apagada': 1699920000000},
      );
      expect(
        restored.deletedWishlistFolders,
        <String, int>{'pasta antiga': 1699930000000},
      );
      expect(
        restored.deletedWishlistItems,
        <String, int>{'livro antigo|autor': 1699940000000},
      );
      expect(restored.settings?.appThemeStyle, AppThemeStyle.dark);
      expect(restored.settings?.ttsEngine, 'edge');
      expect(restored.settings?.typography.fontSize, 20.0);
    });
  });

  group('SettingsController cloud settings merge', () {
    test('applies newer remote settings and ignores older snapshots', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final service = await SettingsService.create();
      final controller = SettingsController(service);

      await controller.setAppThemeStyle(AppThemeStyle.paper);
      final localTs = controller.exportCloudSettings().updatedAt;
      expect(localTs, greaterThan(0));

      final olderRemote = CloudSettingsPayload(
        appThemeStyle: AppThemeStyle.dark,
        readingTheme: ReadingTheme.night,
        libraryViewMode: LibraryViewMode.compactList,
        shelvesGridView: true,
        typography: ReaderTypographySettings.defaults,
        ttsRate: 1.5,
        ttsPitch: 1.0,
        ttsEngine: 'system',
        updatedAt: localTs - 1000,
      );
      expect(await controller.applyCloudSettings(olderRemote), isFalse);
      expect(controller.appThemeStyle, AppThemeStyle.paper);

      final newerRemote = CloudSettingsPayload(
        appThemeStyle: AppThemeStyle.dark,
        readingTheme: ReadingTheme.night,
        libraryViewMode: LibraryViewMode.compactList,
        shelvesGridView: true,
        typography: ReaderTypographySettings.defaults.copyWith(fontSize: 22.0),
        ttsRate: 1.4,
        ttsPitch: 1.05,
        ttsEngine: 'piper',
        updatedAt: localTs + 5000,
      );
      expect(await controller.applyCloudSettings(newerRemote), isTrue);
      expect(controller.appThemeStyle, AppThemeStyle.dark);
      expect(controller.readingTheme, ReadingTheme.night);
      expect(controller.libraryViewMode, LibraryViewMode.compactList);
      expect(controller.shelvesGridView, isTrue);
      expect(controller.typography.fontSize, 22.0);
      expect(controller.ttsEngine, 'piper');
    });
  });

  group('FirebaseSyncService', () {
    test('signInWithGoogle pulls remote, merges, reloads library, and pushes', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final settingsService = await SettingsService.create();
      final settingsController = SettingsController(settingsService);
      final fakeDb = _FakeSyncDatabase()
        ..mergeReturnsChanged = true
        ..localSnapshot = const CloudSyncData(
          books: <String, CloudBookEntry>{
            'fp_local': CloudBookEntry(
              fingerprint: 'fp_local',
              title: 'Livro Local',
              isRead: true,
              finishedAt: 1700000001000,
              updatedAt: 1700000001000,
            ),
          },
        );
      final fakeBackend = _FakeCloudBackend(
        remoteData: const CloudSyncData(
          updatedAt: 1700000002000,
          books: <String, CloudBookEntry>{
            'fp_remote': CloudBookEntry(
              fingerprint: 'fp_remote',
              title: 'Livro da Nuvem',
              isRead: true,
              finishedAt: 1700000002000,
              updatedAt: 1700000002000,
            ),
          },
        ),
      );

      final libraryController = LibraryController(
        settings: settingsController,
        database: fakeDb,
      );
      final syncService = FirebaseSyncService.forTesting(
        database: fakeDb,
        backend: fakeBackend,
        libraryController: libraryController,
        settingsController: settingsController,
      );

      expect(syncService.isSignedIn, isFalse);
      final signedIn = await syncService.signInWithGoogle();
      expect(signedIn, isTrue);
      expect(syncService.isSignedIn, isTrue);
      expect(syncService.userEmail, 'leitor@pixelreader.app');
      expect(fakeBackend.fetchCount, greaterThanOrEqualTo(1));
      expect(fakeBackend.saveCount, greaterThanOrEqualTo(1));
      expect(fakeDb.lastMergedRemote?.books.containsKey('fp_remote'), isTrue);
      expect(
        fakeBackend.lastSavedData?.books.keys,
        containsAll(<String>['fp_local', 'fp_remote']),
      );

      syncService.dispose();
      fakeBackend.dispose();
    });

    test('schedulePush coalesces mutations and handles offline errors safely', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final settingsService = await SettingsService.create();
      final settingsController = SettingsController(settingsService);
      final fakeDb = _FakeSyncDatabase()
        ..localSnapshot = const CloudSyncData(
          books: <String, CloudBookEntry>{
            'fp_1': CloudBookEntry(
              fingerprint: 'fp_1',
              title: 'Livro 1',
              updatedAt: 100,
            ),
          },
        );
      final fakeBackend = _FakeCloudBackend(
        initialUser: const CloudSyncUser(
          uid: 'uid-1',
          email: 'user@example.com',
        ),
      )..throwOnSave = true;

      final syncService = FirebaseSyncService.forTesting(
        database: fakeDb,
        backend: fakeBackend,
        settingsController: settingsController,
        debounceDuration: const Duration(milliseconds: 20),
      );

      fakeDb.onUserDataChanged?.call();
      fakeDb.onUserDataChanged?.call();
      fakeDb.onUserDataChanged?.call();
      expect(syncService.hasPendingPush, isTrue);

      await Future<void>.delayed(const Duration(milliseconds: 80));

      expect(fakeBackend.saveCount, 1);
      expect(syncService.hasPendingPush, isTrue);
      expect(syncService.lastError, isNotNull);

      fakeBackend.throwOnSave = false;
      final ok = await syncService.syncNow();
      expect(ok, isTrue);
      expect(syncService.hasPendingPush, isFalse);
      expect(syncService.lastError, isNull);

      syncService.dispose();
      fakeBackend.dispose();
    });

    test('asks before switching accounts and resets local synced data on replace', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'cloud_last_synced_uid': 'uid-old',
      });
      final settingsService = await SettingsService.create();
      final settingsController = SettingsController(settingsService);
      final fakeDb = _FakeSyncDatabase()
        ..localSnapshot = const CloudSyncData(
          books: <String, CloudBookEntry>{
            'fp_old': CloudBookEntry(
              fingerprint: 'fp_old',
              title: 'Livro da Conta Antiga',
              updatedAt: 100,
            ),
          },
        );
      final fakeBackend = _FakeCloudBackend(
        remoteData: const CloudSyncData(
          books: <String, CloudBookEntry>{
            'fp_new': CloudBookEntry(
              fingerprint: 'fp_new',
              title: 'Livro da Conta Nova',
              updatedAt: 200,
            ),
          },
        ),
      );
      final libraryController = LibraryController(
        settings: settingsController,
        database: fakeDb,
      );
      final syncService = FirebaseSyncService.forTesting(
        database: fakeDb,
        backend: fakeBackend,
        libraryController: libraryController,
        settingsController: settingsController,
      );

      String? promptedLabel;
      final cancelled = await syncService.signInWithGoogle(
        onAccountSwitchConfirm: (label) async {
          promptedLabel = label;
          return AccountSwitchChoice.cancel;
        },
      );
      expect(cancelled, isFalse);
      expect(promptedLabel, 'leitor@pixelreader.app');
      expect(syncService.isSignedIn, isFalse);
      expect(fakeDb.resetForAccountSwitchCount, 0);
      expect(fakeBackend.saveCount, 0);
      expect(settingsController.lastSyncedUid, 'uid-old');

      final replaced = await syncService.signInWithGoogle(
        onAccountSwitchConfirm: (_) async =>
            AccountSwitchChoice.replaceLocalWithCloud,
      );
      expect(replaced, isTrue);
      expect(syncService.isSignedIn, isTrue);
      expect(fakeDb.resetForAccountSwitchCount, 1);
      expect(settingsController.lastSyncedUid, 'uid-123');
      expect(
        fakeBackend.lastSavedData?.books.containsKey('fp_old'),
        isFalse,
      );

      // Re-autenticar na mesma conta não deve pedir confirmação de troca.
      await syncService.signOut();
      var promptedAgain = false;
      final sameAccountOk = await syncService.signInWithGoogle(
        onAccountSwitchConfirm: (_) async {
          promptedAgain = true;
          return AccountSwitchChoice.cancel;
        },
      );
      expect(sameAccountOk, isTrue);
      expect(promptedAgain, isFalse);

      syncService.dispose();
      fakeBackend.dispose();
    });
  });

  group('CloudLoginScreen', () {
    testWidgets(
      'shows warning dialog when skipping login and transitions to HomeShell',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final settingsService = await SettingsService.create();
        final settingsController = SettingsController(settingsService);
        final fakeDb = _FakeSyncDatabase();
        final fakeBackend = _FakeCloudBackend();
        final libraryController = LibraryController(
          settings: settingsController,
          database: fakeDb,
        );
        final syncService = FirebaseSyncService.forTesting(
          database: fakeDb,
          backend: fakeBackend,
          libraryController: libraryController,
          settingsController: settingsController,
        );

        await tester.pumpWidget(
          PixelReaderApp(
            settingsController: settingsController,
            libraryController: libraryController,
            cloudSync: syncService,
          ),
        );

        expect(find.text('Entrar com Google'), findsOneWidget);
        expect(find.byType(GmailLogoIcon), findsOneWidget);
        expect(find.text('Continuar sem entrar'), findsOneWidget);
        expect(
          find.textContaining('Retrospectiva anual'),
          findsOneWidget,
        );

        final skipFinder = find.text('Continuar sem entrar');
        await tester.ensureVisible(skipFinder);
        await tester.pump(const Duration(milliseconds: 350));
        await tester.tap(skipFinder);
        await tester.pump(const Duration(milliseconds: 350));

        expect(find.text('Continuar sem conta?'), findsOneWidget);
        expect(
          find.textContaining('aba Perfil'),
          findsOneWidget,
        );

        await tester.tap(find.text('Continuar sem conta'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(settingsController.hasSkippedCloudLogin, isTrue);
        expect(find.text('Perfil'), findsOneWidget);
        expect(find.text('Continuar sem entrar'), findsNothing);

        syncService.dispose();
        fakeBackend.dispose();
      },
    );

    testWidgets(
      'signs in with Google from login screen and transitions to HomeShell',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final settingsService = await SettingsService.create();
        final settingsController = SettingsController(settingsService);
        final fakeDb = _FakeSyncDatabase();
        final fakeBackend = _FakeCloudBackend();
        final libraryController = LibraryController(
          settings: settingsController,
          database: fakeDb,
        );
        final syncService = FirebaseSyncService.forTesting(
          database: fakeDb,
          backend: fakeBackend,
          libraryController: libraryController,
          settingsController: settingsController,
        );

        await tester.pumpWidget(
          PixelReaderApp(
            settingsController: settingsController,
            libraryController: libraryController,
            cloudSync: syncService,
          ),
        );

        final signInFinder = find.text('Entrar com Google');
        await tester.ensureVisible(signInFinder);
        await tester.pump(const Duration(milliseconds: 350));
        await tester.tap(signInFinder);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(syncService.isSignedIn, isTrue);
        expect(find.text('Perfil'), findsOneWidget);
        expect(find.text('Continuar sem entrar'), findsNothing);

        syncService.dispose();
        fakeBackend.dispose();
      },
    );
  });
}
