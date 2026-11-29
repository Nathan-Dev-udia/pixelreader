import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../models/book.dart';
import '../../models/drive_item.dart';

/// Serviço de integração com o Google Drive e sincronização na pasta oculta
/// `appDataFolder` do usuário (`pixelreader_sync.json`).
class GoogleDriveService extends ChangeNotifier {
  GoogleDriveService._({
    http.Client? httpClient,
    Future<Map<String, String>> Function()? authHeadersProvider,
    Directory? baseDir,
  }) : _httpClient = httpClient ?? http.Client(),
       _authHeadersProvider = authHeadersProvider,
       _baseDirOverride = baseDir;

  @visibleForTesting
  factory GoogleDriveService.forTesting({
    http.Client? httpClient,
    Future<Map<String, String>> Function()? authHeadersProvider,
    Directory? baseDir,
  }) {
    return GoogleDriveService._(
      httpClient: httpClient,
      authHeadersProvider: authHeadersProvider,
      baseDir: baseDir,
    );
  }

  static final GoogleDriveService instance = GoogleDriveService._();

  static const List<String> _scopes = <String>[
    'https://www.googleapis.com/auth/drive.readonly',
    'https://www.googleapis.com/auth/drive.appdata',
  ];

  static const String _driveFilesBaseUrl =
      'https://www.googleapis.com/drive/v3/files';
  static const String _driveUploadUrl =
      'https://www.googleapis.com/upload/drive/v3/files';
  static const String _syncFileName = 'pixelreader_sync.json';
  static const String _localCacheFileName = 'drive_sync_cache.json';
  static const String _driveBooksDirName = 'drive_books';

  final http.Client _httpClient;
  final Future<Map<String, String>> Function()? _authHeadersProvider;
  final Directory? _baseDirOverride;

  GoogleSignIn? _googleSignIn;
  GoogleSignInAccount? _account;
  String? _syncFileId;
  bool _isBusy = false;
  bool _isSyncing = false;
  String? _lastError;
  int? _lastSyncedAt;
  Timer? _pushDebounce;
  bool _cacheLoaded = false;

  final Map<String, DriveBookSyncEntry> _syncMap =
      <String, DriveBookSyncEntry>{};

  bool get isSignedIn => _account != null || _authHeadersProvider != null;
  bool get isBusy => _isBusy;
  bool get isSyncing => _isSyncing;
  String? get userEmail => _account?.email;
  String? get userDisplayName => _account?.displayName;
  String? get userPhotoUrl => _account?.photoUrl;
  String? get lastError => _lastError;
  int? get lastSyncedAt => _lastSyncedAt;

  Map<String, DriveBookSyncEntry> get syncMap =>
      UnmodifiableMapView<String, DriveBookSyncEntry>(_syncMap);

  DriveBookSyncEntry? entryForFileId(String fileId) => _syncMap[fileId];

  /// Extrai o `fileId` quando o livro local pertence ao cache `/drive_books/`.
  static String? extractDriveFileIdFromPath(String path) {
    final normalized = path.replaceAll('\\', '/');
    final match = RegExp(
      r'/drive_books/([^/]+)\.(pdf|epub)$',
      caseSensitive: false,
    ).firstMatch(normalized);
    if (match == null) return null;
    final id = match.group(1)?.trim();
    return (id == null || id.isEmpty) ? null : id;
  }

  GoogleSignIn _ensureGoogleSignIn() {
    return _googleSignIn ??= GoogleSignIn(scopes: _scopes);
  }

  Future<Directory> _resolveBaseDir() async {
    if (_baseDirOverride != null) return _baseDirOverride;
    return getApplicationSupportDirectory();
  }

  Future<Directory> _resolveDriveBooksDir() async {
    final base = await _resolveBaseDir();
    final dir = Directory(p.join(base.path, _driveBooksDirName));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<File> _resolveLocalCacheFile() async {
    final base = await _resolveBaseDir();
    if (!await base.exists()) {
      await base.create(recursive: true);
    }
    return File(p.join(base.path, _localCacheFileName));
  }

  Future<bool> signInSilently() async {
    if (_authHeadersProvider != null) return true;
    await loadLocalSyncCache();
    try {
      final account = await _ensureGoogleSignIn().signInSilently();
      _account = account;
      _lastError = null;
      notifyListeners();
      return account != null;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> signIn() async {
    if (_authHeadersProvider != null) return true;
    _isBusy = true;
    _lastError = null;
    notifyListeners();
    try {
      final account = await _ensureGoogleSignIn().signIn();
      _account = account;
      if (account == null) {
        _lastError = null;
        return false;
      }
      final granted = await _ensureGoogleSignIn().requestScopes(_scopes);
      if (!granted) {
        _lastError =
            'Permissão de acesso ao Google Drive não concedida pelo usuário.';
        await _ensureGoogleSignIn().signOut();
        _account = null;
        return false;
      }
      return true;
    } on PlatformException catch (error) {
      _lastError = _friendlyAuthError(error);
      return false;
    } on MissingPluginException {
      _lastError = 'Login Google disponível apenas no aplicativo Android.';
      return false;
    } catch (error) {
      _lastError = 'Não foi possível conectar ao Google Drive: $error';
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<void> signOut() async {
    _pushDebounce?.cancel();
    try {
      await _googleSignIn?.signOut();
    } catch (_) {
      // Ignora erro caso plugin não esteja registrado.
    }
    _account = null;
    _syncFileId = null;
    _lastError = null;
    notifyListeners();
  }

  String _friendlyAuthError(PlatformException error) {
    final combined = '${error.code} ${error.message ?? ''}'.toLowerCase();
    if (combined.contains('10') ||
        combined.contains('developer') ||
        combined.contains('sign_in_failed')) {
      return 'Login Google não configurado para esta assinatura (verifique o ID do cliente OAuth Android e o SHA-1 no Google Cloud Console).';
    }
    if (combined.contains('network') || combined.contains('7:')) {
      return 'Sem conexão com a internet para conectar ao Google Drive.';
    }
    return error.message ?? 'Falha ao autenticar com o Google Drive.';
  }

  Future<Map<String, String>> _getAuthHeaders() async {
    if (_authHeadersProvider != null) {
      return _authHeadersProvider();
    }
    final account = _account;
    if (account == null) {
      throw StateError('Conta Google não conectada.');
    }
    return account.authHeaders;
  }

  Future<List<DriveItem>> listFolder([String folderId = 'root']) async {
    final escapedId = folderId.replaceAll("'", "\\'");
    final query =
        "'$escapedId' in parents and trashed = false and "
        "(mimeType = '${DriveItem.folderMimeType}' "
        "or mimeType = 'application/pdf' "
        "or mimeType = 'application/epub+zip' "
        "or fileExtension = 'pdf' "
        "or fileExtension = 'epub')";
    return _queryDriveFiles(query);
  }

  Future<List<DriveItem>> searchBooks(String queryText) async {
    final sanitized = queryText.trim().replaceAll("'", "\\'");
    if (sanitized.isEmpty) {
      return listFolder('root');
    }
    final query =
        "trashed = false and name contains '$sanitized' and "
        "(mimeType = 'application/pdf' "
        "or mimeType = 'application/epub+zip' "
        "or fileExtension = 'pdf' "
        "or fileExtension = 'epub')";
    return _queryDriveFiles(query);
  }

  Future<List<DriveItem>> _queryDriveFiles(String q) async {
    final headers = await _getAuthHeaders();
    final items = <DriveItem>[];
    String? pageToken;

    do {
      final params = <String, String>{
        'q': q,
        'fields':
            'nextPageToken,files(id,name,mimeType,size,modifiedTime,parents)',
        'orderBy': 'folder,name',
        'pageSize': '100',
        'spaces': 'drive',
        if (pageToken != null && pageToken.isNotEmpty) 'pageToken': pageToken,
      };
      final uri = Uri.parse(_driveFilesBaseUrl).replace(queryParameters: params);
      final response = await _httpClient.get(uri, headers: headers);
      if (response.statusCode == 401) {
        throw Exception('Sessão Google expirada. Faça login novamente.');
      }
      if (response.statusCode != 200) {
        throw Exception(
          'Erro ao listar arquivos do Drive (${response.statusCode}).',
        );
      }
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final rawFiles = body['files'] as List<dynamic>? ?? const <dynamic>[];
      for (final raw in rawFiles) {
        if (raw is! Map<String, dynamic>) continue;
        final item = DriveItem.fromApiJson(raw);
        if (item.id.isNotEmpty && (item.isFolder || item.isSupportedBook)) {
          items.add(item);
        }
      }
      pageToken = body['nextPageToken'] as String?;
    } while (pageToken != null && pageToken.isNotEmpty);

    items.sort((a, b) {
      if (a.isFolder != b.isFolder) {
        return a.isFolder ? -1 : 1;
      }
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return items;
  }

  Future<String?> getLocalCachedFilePath(DriveItem item) async {
    final dir = await _resolveDriveBooksDir();
    final file = File(p.join(dir.path, '${item.id}${item.extension}'));
    if (await file.exists()) {
      final length = await file.length();
      if (length > 0) return file.path;
    }
    return null;
  }

  Future<String> downloadBook(
    DriveItem item, {
    void Function(double progress)? onProgress,
  }) async {
    final dir = await _resolveDriveBooksDir();
    final finalFile = File(p.join(dir.path, '${item.id}${item.extension}'));
    final partFile = File('${finalFile.path}.part');
    if (await partFile.exists()) {
      await partFile.delete();
    }

    final headers = await _getAuthHeaders();
    final uri = Uri.parse('$_driveFilesBaseUrl/${item.id}?alt=media');
    final request = http.Request('GET', uri)..headers.addAll(headers);
    final streamed = await _httpClient.send(request);
    if (streamed.statusCode != 200) {
      throw Exception(
        'Falha ao baixar arquivo do Drive (${streamed.statusCode}).',
      );
    }

    final total = streamed.contentLength ?? (item.size > 0 ? item.size : 0);
    var received = 0;
    final sink = partFile.openWrite();
    try {
      await for (final chunk in streamed.stream) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0 && onProgress != null) {
          onProgress((received / total).clamp(0.0, 1.0));
        }
      }
      await sink.flush();
    } catch (error) {
      await sink.close();
      if (await partFile.exists()) {
        await partFile.delete();
      }
      rethrow;
    }
    await sink.close();

    if (await finalFile.exists()) {
      await finalFile.delete();
    }
    await partFile.rename(finalFile.path);
    return finalFile.path;
  }

  Future<void> deleteLocalCachedBook(DriveItem item) async {
    final dir = await _resolveDriveBooksDir();
    final file = File(p.join(dir.path, '${item.id}${item.extension}'));
    if (await file.exists()) {
      await file.delete();
    }
  }

  Future<void> loadLocalSyncCache() async {
    if (_cacheLoaded) return;
    _cacheLoaded = true;
    try {
      final file = await _resolveLocalCacheFile();
      if (!await file.exists()) return;
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      final booksMap = decoded['books'];
      if (booksMap is! Map<String, dynamic>) return;
      for (final entry in booksMap.entries) {
        final value = entry.value;
        if (value is! Map<String, dynamic>) continue;
        final parsed = DriveBookSyncEntry.fromJson(value);
        if (parsed.fileId.isNotEmpty) {
          _syncMap[parsed.fileId] = parsed;
        }
      }
      _lastSyncedAt = (decoded['updatedAt'] as num?)?.toInt();
      notifyListeners();
    } catch (_) {
      // Cache corrompido é ignorado e reconstruído na próxima sincronização.
    }
  }

  Future<void> _saveLocalSyncCache() async {
    try {
      final file = await _resolveLocalCacheFile();
      final payload = jsonEncode(<String, dynamic>{
        'version': 1,
        'updatedAt': _lastSyncedAt ?? DateTime.now().millisecondsSinceEpoch,
        'books': <String, dynamic>{
          for (final entry in _syncMap.entries) entry.key: entry.value.toJson(),
        },
      });
      await file.writeAsString(payload);
    } catch (_) {
      // Falha em disco no cache auxiliar não interrompe execução.
    }
  }

  Future<void> pullSyncMetadata() async {
    if (!isSignedIn) return;
    await loadLocalSyncCache();
    _isSyncing = true;
    _lastError = null;
    notifyListeners();

    try {
      final headers = await _getAuthHeaders();
      final listUri = Uri.parse(_driveFilesBaseUrl).replace(
        queryParameters: <String, String>{
          'spaces': 'appDataFolder',
          'q': "name = '$_syncFileName' and trashed = false",
          'fields': 'files(id,name,modifiedTime)',
          'pageSize': '10',
        },
      );
      final listResponse = await _httpClient.get(listUri, headers: headers);
      if (listResponse.statusCode != 200) {
        throw Exception(
          'Falha ao consultar sincronização (${listResponse.statusCode}).',
        );
      }

      final body = jsonDecode(listResponse.body) as Map<String, dynamic>;
      final files = body['files'] as List<dynamic>? ?? const <dynamic>[];
      if (files.isEmpty) {
        if (_syncMap.isNotEmpty) {
          await pushSyncMetadata();
        }
        return;
      }

      final firstFile = files.first as Map<String, dynamic>;
      final syncFileId = firstFile['id'] as String?;
      if (syncFileId == null || syncFileId.isEmpty) return;
      _syncFileId = syncFileId;

      final downloadUri = Uri.parse('$_driveFilesBaseUrl/$syncFileId?alt=media');
      final contentResponse = await _httpClient.get(
        downloadUri,
        headers: headers,
      );
      if (contentResponse.statusCode != 200) {
        throw Exception(
          'Falha ao baixar metadados sincronizados (${contentResponse.statusCode}).',
        );
      }

      final decoded = jsonDecode(contentResponse.body);
      if (decoded is Map<String, dynamic>) {
        final booksRaw = decoded['books'];
        var hadNewerLocalChanges = false;
        if (booksRaw is Map<String, dynamic>) {
          for (final rawEntry in booksRaw.entries) {
            final value = rawEntry.value;
            if (value is! Map<String, dynamic>) continue;
            final remote = DriveBookSyncEntry.fromJson(value);
            if (remote.fileId.isEmpty) continue;
            final local = _syncMap[remote.fileId];
            if (local == null) {
              _syncMap[remote.fileId] = remote;
            } else {
              final merged = local.mergeWith(remote);
              _syncMap[remote.fileId] = merged;
              if (local.updatedAt > remote.updatedAt) {
                hadNewerLocalChanges = true;
              }
            }
          }
        }
        _lastSyncedAt = DateTime.now().millisecondsSinceEpoch;
        await _saveLocalSyncCache();
        if (hadNewerLocalChanges) {
          await pushSyncMetadata();
        }
      }
    } catch (error) {
      _lastError = 'Erro ao sincronizar metadados no Drive: $error';
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  Future<void> pushSyncMetadata() async {
    if (!isSignedIn) return;
    _pushDebounce?.cancel();
    _isSyncing = true;
    notifyListeners();

    try {
      final headers = await _getAuthHeaders();
      final now = DateTime.now().millisecondsSinceEpoch;
      final payload = jsonEncode(<String, dynamic>{
        'version': 1,
        'updatedAt': now,
        'books': <String, dynamic>{
          for (final entry in _syncMap.entries) entry.key: entry.value.toJson(),
        },
      });

      if (_syncFileId == null || _syncFileId!.isEmpty) {
        // Garante que não criamos arquivo duplicado caso outro dispositivo já tenha criado.
        final probeUri = Uri.parse(_driveFilesBaseUrl).replace(
          queryParameters: <String, String>{
            'spaces': 'appDataFolder',
            'q': "name = '$_syncFileName' and trashed = false",
            'fields': 'files(id)',
            'pageSize': '1',
          },
        );
        final probeRes = await _httpClient.get(probeUri, headers: headers);
        if (probeRes.statusCode == 200) {
          final parsed = jsonDecode(probeRes.body) as Map<String, dynamic>;
          final existing = parsed['files'] as List<dynamic>? ?? const <dynamic>[];
          if (existing.isNotEmpty) {
            _syncFileId = (existing.first as Map<String, dynamic>)['id'] as String?;
          }
        }
      }

      if (_syncFileId != null && _syncFileId!.isNotEmpty) {
        final patchUri = Uri.parse(
          '$_driveUploadUrl/${_syncFileId!}?uploadType=media',
        );
        final patchHeaders = <String, String>{
          ...headers,
          'Content-Type': 'application/json; charset=UTF-8',
        };
        final response = await _httpClient.patch(
          patchUri,
          headers: patchHeaders,
          body: payload,
        );
        if (response.statusCode != 200) {
          throw Exception(
            'Falha ao atualizar appDataFolder (${response.statusCode}).',
          );
        }
      } else {
        const boundary = 'pixelreader_sync_boundary_8491';
        final metadataPart = jsonEncode(<String, dynamic>{
          'name': _syncFileName,
          'parents': <String>['appDataFolder'],
          'mimeType': 'application/json',
        });
        final multipartBody =
            '--$boundary\r\n'
            'Content-Type: application/json; charset=UTF-8\r\n\r\n'
            '$metadataPart\r\n'
            '--$boundary\r\n'
            'Content-Type: application/json; charset=UTF-8\r\n\r\n'
            '$payload\r\n'
            '--$boundary--\r\n';
        final postUri = Uri.parse('$_driveUploadUrl?uploadType=multipart');
        final postHeaders = <String, String>{
          ...headers,
          'Content-Type': 'multipart/related; boundary=$boundary',
        };
        final response = await _httpClient.post(
          postUri,
          headers: postHeaders,
          body: multipartBody,
        );
        if (response.statusCode != 200) {
          throw Exception(
            'Falha ao criar arquivo de sincronização (${response.statusCode}).',
          );
        }
        final created = jsonDecode(response.body) as Map<String, dynamic>;
        _syncFileId = created['id'] as String?;
      }

      _lastSyncedAt = now;
      _lastError = null;
      await _saveLocalSyncCache();
    } catch (error) {
      _lastError = 'Erro ao enviar metadados para o Drive: $error';
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  Future<void> upsertSyncEntry(
    DriveBookSyncEntry entry, {
    bool syncImmediately = false,
  }) async {
    _syncMap[entry.fileId] = entry;
    _lastSyncedAt = entry.updatedAt;
    await _saveLocalSyncCache();
    notifyListeners();

    if (!isSignedIn) return;
    if (syncImmediately) {
      await pushSyncMetadata();
    } else {
      _pushDebounce?.cancel();
      _pushDebounce = Timer(const Duration(seconds: 2), () {
        unawaited(pushSyncMetadata());
      });
    }
  }

  /// Atualiza a entrada sincronizada a partir de um [Book] local baixado do Drive.
  Future<void> syncFromLocalBook(
    Book book, {
    String? coverUrl,
    bool clearMetadata = false,
    bool clearCoverUrl = false,
  }) async {
    final fileId = extractDriveFileIdFromPath(book.path);
    if (fileId == null) return;

    final now = DateTime.now().millisecondsSinceEpoch;
    final existing = _syncMap[fileId];
    final baseFileName =
        existing?.fileName ?? p.basename(book.path);

    final updated = DriveBookSyncEntry(
      fileId: fileId,
      fileName: baseFileName,
      title: book.title,
      author: clearMetadata ? null : book.author,
      synopsis: clearMetadata ? null : book.synopsis,
      genre: clearMetadata ? null : book.genre,
      publishedYear: clearMetadata ? null : book.publishedYear,
      rating: clearMetadata ? null : book.rating,
      ratingsCount: clearMetadata ? null : book.ratingsCount,
      coverUrl: (clearMetadata || clearCoverUrl)
          ? null
          : (coverUrl ?? existing?.coverUrl),
      currentPage: book.currentPage,
      pageCount: book.pageCount,
      chapterProgress: book.chapterProgress,
      lastReadAt: book.lastReadAt,
      isFavorite: book.isFavorite,
      updatedAt: now,
    );

    await upsertSyncEntry(updated);
  }
}
