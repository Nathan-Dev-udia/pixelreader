import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../controllers/library_controller.dart';
import '../../controllers/settings_controller.dart';
import '../../models/cloud_sync_payload.dart';
import '../database/app_database.dart';

/// Ação escolhida pelo usuário ao entrar com uma conta Google diferente da
/// última conta sincronizada no aparelho.
enum AccountSwitchChoice {
  replaceLocalWithCloud,
  mergeWithLocal,
  cancel,
}

/// Dados mínimos do usuário autenticado na nuvem.
class CloudSyncUser {
  const CloudSyncUser({
    required this.uid,
    this.email,
    this.displayName,
    this.photoUrl,
  });

  final String uid;
  final String? email;
  final String? displayName;
  final String? photoUrl;

  factory CloudSyncUser.fromFirebaseUser(User user) {
    return CloudSyncUser(
      uid: user.uid,
      email: user.email,
      displayName: user.displayName,
      photoUrl: user.photoURL,
    );
  }
}

/// Abstração do backend de autenticação e armazenamento na nuvem (permite testes
/// unitários sem dependências nativas do Firebase).
abstract class CloudSyncBackend {
  CloudSyncUser? get currentUser;

  Stream<CloudSyncUser?> authStateChanges();

  Future<CloudSyncUser?> signInWithGoogle();

  Future<void> signOut();

  Future<CloudSyncData?> fetchSyncData(String uid);

  Future<void> saveSyncData(String uid, CloudSyncData data);
}

class _FirebaseCloudSyncBackend implements CloudSyncBackend {
  _FirebaseCloudSyncBackend({
    FirebaseAuth? auth,
    FirebaseFirestore? firestore,
    GoogleSignIn? googleSignIn,
  }) : _auth = auth ?? FirebaseAuth.instance,
       _firestore = firestore ?? FirebaseFirestore.instance,
       _googleSignIn =
           googleSignIn ??
           GoogleSignIn(scopes: const <String>['email', 'profile']);

  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;
  final GoogleSignIn _googleSignIn;

  static const String _usersCollection = 'users';
  static const String _syncSubcollection = 'sync';
  static const String _docBooks = 'books';
  static const String _docShelves = 'shelves';
  static const String _docAnnotations = 'annotations';
  static const String _docWishlistAndSettings = 'wishlist_and_settings';

  @override
  CloudSyncUser? get currentUser {
    final user = _auth.currentUser;
    return user == null ? null : CloudSyncUser.fromFirebaseUser(user);
  }

  @override
  Stream<CloudSyncUser?> authStateChanges() {
    return _auth.authStateChanges().map(
      (user) => user == null ? null : CloudSyncUser.fromFirebaseUser(user),
    );
  }

  @override
  Future<CloudSyncUser?> signInWithGoogle() async {
    // Limpa o cache da última conta selecionada no GoogleSignIn para forçar
    // o Android a exibir o seletor com todas as contas Google do aparelho.
    try {
      await _googleSignIn.signOut();
    } catch (_) {}
    final account = await _googleSignIn.signIn();
    if (account == null) return null;

    final googleAuth = await account.authentication;
    final credential = GoogleAuthProvider.credential(
      accessToken: googleAuth.accessToken,
      idToken: googleAuth.idToken,
    );
    final userCred = await _auth.signInWithCredential(credential);
    final user = userCred.user;
    return user == null ? null : CloudSyncUser.fromFirebaseUser(user);
  }

  @override
  Future<void> signOut() async {
    try {
      await _googleSignIn.signOut();
    } catch (_) {}
    await _auth.signOut();
  }

  CollectionReference<Map<String, dynamic>> _syncCollection(String uid) {
    return _firestore
        .collection(_usersCollection)
        .doc(uid)
        .collection(_syncSubcollection);
  }

  @override
  Future<CloudSyncData?> fetchSyncData(String uid) async {
    final col = _syncCollection(uid);
    final snapshots = await Future.wait(<Future<DocumentSnapshot<Map<String, dynamic>>>>[
      col.doc(_docBooks).get(),
      col.doc(_docShelves).get(),
      col.doc(_docAnnotations).get(),
      col.doc(_docWishlistAndSettings).get(),
    ]);

    final anyExists = snapshots.any((snap) => snap.exists);
    if (!anyExists) return null;

    return CloudSyncData.fromFirestoreDocs(
      booksDoc: snapshots[0].data(),
      shelvesDoc: snapshots[1].data(),
      annotationsDoc: snapshots[2].data(),
      wishlistAndSettingsDoc: snapshots[3].data(),
    );
  }

  @override
  Future<void> saveSyncData(String uid, CloudSyncData data) async {
    final col = _syncCollection(uid);
    final batch = _firestore.batch();
    batch.set(col.doc(_docBooks), data.toBooksDoc());
    batch.set(col.doc(_docShelves), data.toShelvesDoc());
    batch.set(col.doc(_docAnnotations), data.toAnnotationsDoc());
    batch.set(
      col.doc(_docWishlistAndSettings),
      data.toWishlistAndSettingsDoc(),
    );
    await batch.commit();
  }
}

/// Serviço de autenticação e sincronização automática local-first (SQLite + Firestore).
class FirebaseSyncService extends ChangeNotifier {
  FirebaseSyncService._({
    AppDatabase? database,
    CloudSyncBackend? backend,
    Duration debounceDuration = const Duration(seconds: 5),
  }) : _database = database ?? AppDatabase.instance,
       _backend = backend,
       _debounceDuration = debounceDuration {
    if (backend != null) {
      _isAvailable = true;
      _currentUser = backend.currentUser;
    }
  }

  @visibleForTesting
  factory FirebaseSyncService.forTesting({
    required AppDatabase database,
    required CloudSyncBackend backend,
    LibraryController? libraryController,
    SettingsController? settingsController,
    Duration debounceDuration = const Duration(milliseconds: 50),
  }) {
    final service = FirebaseSyncService._(
      database: database,
      backend: backend,
      debounceDuration: debounceDuration,
    );
    service._libraryController = libraryController;
    service._settingsController = settingsController;
    service._bindDatabaseAndAuth();
    return service;
  }

  static final FirebaseSyncService instance = FirebaseSyncService._();

  final AppDatabase _database;
  final Duration _debounceDuration;

  CloudSyncBackend? _backend;
  LibraryController? _libraryController;
  SettingsController? _settingsController;
  StreamSubscription<CloudSyncUser?>? _authSubscription;
  Timer? _pushDebounce;

  bool _isAvailable = false;
  bool _isBusy = false;
  bool _isSyncing = false;
  bool _hasPendingPush = false;
  bool _resyncRequested = false;
  CloudSyncUser? _currentUser;
  DateTime? _lastSyncedAt;
  String? _lastError;

  bool get isAvailable => _isAvailable;
  bool get isSignedIn => _isAvailable && _currentUser != null;
  bool get isBusy => _isBusy;
  bool get isSyncing => _isSyncing;
  bool get hasPendingPush => _hasPendingPush;
  String? get userId => _currentUser?.uid;
  String? get userEmail => _currentUser?.email;
  String? get userDisplayName => _currentUser?.displayName;
  String? get userPhotoUrl => _currentUser?.photoUrl;
  DateTime? get lastSyncedAt => _lastSyncedAt;
  String? get lastError => _lastError;

  /// Inicializa o serviço após `Firebase.initializeApp`.
  Future<void> initialize({
    required bool firebaseInitialized,
    LibraryController? libraryController,
    SettingsController? settingsController,
  }) async {
    attachControllers(
      libraryController: libraryController,
      settingsController: settingsController,
    );

    if (!firebaseInitialized) {
      _isAvailable = false;
      notifyListeners();
      return;
    }

    try {
      _backend ??= _FirebaseCloudSyncBackend();
      _isAvailable = true;
      _currentUser = _backend!.currentUser;
      _bindDatabaseAndAuth();
      notifyListeners();
    } catch (error) {
      _isAvailable = false;
      _lastError = 'Serviço de nuvem indisponível: $error';
      notifyListeners();
    }
  }

  void attachControllers({
    LibraryController? libraryController,
    SettingsController? settingsController,
  }) {
    if (libraryController != null) {
      _libraryController = libraryController;
    }
    if (settingsController != null) {
      _settingsController = settingsController;
    }
  }

  void _bindDatabaseAndAuth() {
    _database.onUserDataChanged = schedulePush;
    unawaited(_authSubscription?.cancel());
    _authSubscription = _backend?.authStateChanges().listen((user) {
      final previousUid = _currentUser?.uid;
      _currentUser = user;
      notifyListeners();
      if (!_isBusy && user != null && user.uid != previousUid) {
        unawaited(syncNow());
      }
    });
  }

  /// Faz login com Google no Firebase Auth e dispara a sincronização inicial.
  Future<bool> signInWithGoogle({
    Future<AccountSwitchChoice> Function(String accountLabel)?
    onAccountSwitchConfirm,
  }) async {
    if (!_isAvailable || _backend == null) {
      _lastError = 'Firebase não configurado neste build.';
      notifyListeners();
      return false;
    }
    if (_isBusy) return false;

    _isBusy = true;
    _lastError = null;
    notifyListeners();

    try {
      final previousSyncedUid = _settingsController?.lastSyncedUid;
      final user = await _backend!.signInWithGoogle();
      if (user == null) {
        return false;
      }

      if (previousSyncedUid != null &&
          previousSyncedUid.isNotEmpty &&
          previousSyncedUid != user.uid &&
          onAccountSwitchConfirm != null) {
        final accountLabel =
            (user.email != null && user.email!.trim().isNotEmpty)
            ? user.email!.trim()
            : ((user.displayName != null && user.displayName!.trim().isNotEmpty)
                  ? user.displayName!.trim()
                  : 'nova conta');
        final choice = await onAccountSwitchConfirm(accountLabel);
        switch (choice) {
          case AccountSwitchChoice.cancel:
            try {
              await _backend!.signOut();
            } catch (_) {}
            _currentUser = null;
            return false;
          case AccountSwitchChoice.replaceLocalWithCloud:
            await _database.resetCloudSyncedDataForAccountSwitch();
            await _libraryController?.reloadFromDatabase();
          case AccountSwitchChoice.mergeWithLocal:
            break;
        }
      }

      _currentUser = user;
      await _settingsController?.setLastSyncedUid(user.uid);
      notifyListeners();
      await syncNow();
      return true;
    } on FirebaseAuthException catch (error) {
      _lastError = _friendlyAuthError(error);
      return false;
    } catch (error) {
      _lastError = 'Não foi possível entrar com o Google: $error';
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// Desconecta da conta Google / Firebase mantendo todos os dados locais intactos.
  Future<void> signOut() async {
    if (!_isAvailable || _backend == null || _isBusy) return;

    _pushDebounce?.cancel();
    _isBusy = true;
    _lastError = null;
    notifyListeners();

    try {
      await _backend!.signOut();
      _currentUser = null;
      _hasPendingPush = false;
    } catch (error) {
      _lastError = 'Erro ao sair da conta: $error';
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// Agenda uma sincronização com debounce para coalescer viradas de página
  /// e edições consecutivas. Falha silenciosamente se offline.
  void schedulePush() {
    if (!_isAvailable || !isSignedIn || _backend == null) return;
    _hasPendingPush = true;
    _pushDebounce?.cancel();
    _pushDebounce = Timer(_debounceDuration, () {
      unawaited(syncNow());
    });
  }

  /// Executa pull do Firestore -> merge local -> push consolidado.
  Future<bool> syncNow({
    LibraryController? libraryController,
    SettingsController? settingsController,
  }) async {
    attachControllers(
      libraryController: libraryController,
      settingsController: settingsController,
    );

    final backend = _backend;
    final user = _currentUser;
    if (!_isAvailable || backend == null || user == null) {
      return false;
    }

    if (_isSyncing) {
      _resyncRequested = true;
      return false;
    }

    _pushDebounce?.cancel();
    _isSyncing = true;
    _lastError = null;
    notifyListeners();

    var succeeded = false;
    try {
      final remote = await backend.fetchSyncData(user.uid);
      if (remote != null) {
        final dbChanged = await _database.mergeCloudSyncData(remote);
        var settingsChanged = false;
        if (remote.settings != null && _settingsController != null) {
          settingsChanged = await _settingsController!.applyCloudSettings(
            remote.settings!,
          );
        }
        if (dbChanged && _libraryController != null) {
          await _libraryController!.reloadFromDatabase();
        }
        if (settingsChanged) {
          // SettingsController já notifica listeners internamente.
        }
      }

      final localSnapshot = await _database.exportCloudSyncData(
        settings: _settingsController?.exportCloudSettings(),
      );
      if (!localSnapshot.isEmpty || remote == null) {
        await backend.saveSyncData(user.uid, localSnapshot);
      }

      _lastSyncedAt = DateTime.now();
      _hasPendingPush = false;
      _lastError = null;
      await _settingsController?.setLastSyncedUid(user.uid);
      succeeded = true;
    } catch (error) {
      _hasPendingPush = true;
      _lastError = _friendlySyncError(error);
    } finally {
      _isSyncing = false;
      notifyListeners();
    }

    if (_resyncRequested) {
      _resyncRequested = false;
      if (isSignedIn) {
        unawaited(syncNow());
      }
    }

    return succeeded;
  }

  String _friendlyAuthError(FirebaseAuthException error) {
    return switch (error.code) {
      'network-request-failed' =>
        'Sem conexão com a internet. Tente novamente quando estiver online.',
      'account-exists-with-different-credential' =>
        'Já existe uma conta associada a este e-mail com outro método.',
      'invalid-credential' =>
        'Credencial Google inválida ou configuração SHA-1 pendente no Firebase.',
      'user-disabled' => 'Esta conta foi desativada no Firebase.',
      _ => error.message ?? 'Falha na autenticação (${error.code}).',
    };
  }

  String _friendlySyncError(Object error) {
    if (error is FirebaseException) {
      return switch (error.code) {
        'unavailable' =>
          'Sem conexão com a nuvem no momento. Os dados locais continuam salvos.',
        'permission-denied' =>
          'Sem permissão para acessar o Firestore (verifique as regras de segurança).',
        _ => 'Falha ao sincronizar (${error.code}).',
      };
    }
    return 'Não foi possível sincronizar agora: $error';
  }

  @override
  void dispose() {
    _pushDebounce?.cancel();
    unawaited(_authSubscription?.cancel());
    super.dispose();
  }
}
