import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dawr/core/data/callable_client.dart';
import 'package:dawr/core/data/firebase_error_mapper.dart';
import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/core/domain/live_snapshot.dart';
import 'package:dawr/features/auth/data/firebase_auth_repository.dart';
import 'package:dawr/features/auth/data/google_sign_in_adapter.dart';
import 'package:dawr/features/auth/domain/auth_models.dart';
import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuthException;

const emulatorProjectId = 'demo-dawr';
const emulatorApiKey = 'demo-dawr-api-key';
const _authPort = int.fromEnvironment(
  'DAWR_AUTH_EMULATOR_PORT',
  defaultValue: 9099,
);
const _firestorePort = int.fromEnvironment(
  'DAWR_FIRESTORE_EMULATOR_PORT',
  defaultValue: 8080,
);
const _functionsPort = int.fromEnvironment(
  'DAWR_FUNCTIONS_EMULATOR_PORT',
  defaultValue: 5001,
);
const emulatorAuthOrigin = 'http://127.0.0.1:$_authPort';
const emulatorFirestoreOrigin = 'http://127.0.0.1:$_firestorePort';
const emulatorFunctionsOrigin =
    'http://127.0.0.1:$_functionsPort/$emulatorProjectId/europe-west3';

/// Thin REST client talking strictly to the local Firebase Emulator Suite so
/// Dart VM tests can exercise the real `FirebaseAuthRepository` and
/// `DawrCallableClient` against live Auth, Firestore Access Rules, and
/// `europe-west3` Cloud Functions.
final class EmulatorSessionClient implements AuthSessionGateway {
  EmulatorSessionClient({HttpClient? http}) : _http = http ?? HttpClient();

  final HttpClient _http;
  final _authController = StreamController<AuthUser?>.broadcast();

  String? _idToken;
  String? _refreshToken;
  AuthUser? _currentUser;
  bool _hasGoogleProvider = false;
  int forceRefreshCount = 0;

  String? get idToken => _idToken;

  @override
  AuthUser? get currentUser => _currentUser;

  @override
  bool get currentUserHasGoogleProvider => _hasGoogleProvider;

  @override
  Stream<AuthUser?> authStateChanges() => _authController.stream;

  Future<Map<String, Object?>> postJson(
    String url,
    Map<String, Object?> body, {
    String? bearerToken,
  }) async {
    final request = await _http.postUrl(Uri.parse(url));
    request.headers.contentType = ContentType.json;
    if (bearerToken != null) {
      request.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer $bearerToken',
      );
    }
    request.write(jsonEncode(body));
    final response = await request.close();
    final raw = await utf8.decoder.bind(response).join();
    final decoded = raw.isEmpty ? <String, Object?>{} : jsonDecode(raw);
    if (decoded is! Map) {
      throw const ApiFailure(errorCode: 'internal_error');
    }
    final map = decoded.cast<String, Object?>();
    if (response.statusCode >= 400) {
      throw _EmulatorHttpError(response.statusCode, map);
    }
    return map;
  }

  Future<Map<String, Object?>?> getFirestoreDoc(
    String path, {
    bool userProfileScope = false,
    String? bearerTokenOverride,
  }) async {
    final token = bearerTokenOverride ?? _idToken;
    final request = await _http.getUrl(
      Uri.parse(
        '$emulatorFirestoreOrigin/v1/projects/$emulatorProjectId/databases/(default)/documents/$path',
      ),
    );
    if (token != null) {
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    }
    final response = await request.close();
    final raw = await utf8.decoder.bind(response).join();
    if (response.statusCode == 404) return null;
    final decoded = jsonDecode(raw) as Map<String, Object?>;
    if (response.statusCode == 403) {
      throw mapFirestoreErrorCode(
        'permission-denied',
        userProfileScope: userProfileScope,
      );
    }
    if (response.statusCode == 401) {
      throw const ApiFailure(errorCode: 'unauthenticated');
    }
    if (response.statusCode >= 400) {
      throw mapFirestoreErrorCode(
        'unavailable',
        userProfileScope: userProfileScope,
      );
    }
    return decodeFirestoreDocument(decoded);
  }

  Future<List<Map<String, Object?>>> queryFirestoreCollection(
    String collectionId, {
    required List<({String field, String op, Object value})> filters,
    String? bearerTokenOverride,
  }) async {
    final token = bearerTokenOverride ?? _idToken;
    final structuredFilters = filters
        .map(
          (f) => <String, Object?>{
            'fieldFilter': {
              'field': {'fieldPath': f.field},
              'op': f.op,
              'value': encodeFirestoreValue(f.value),
            },
          },
        )
        .toList();
    final where = structuredFilters.length == 1
        ? structuredFilters.single
        : {
            'compositeFilter': {'op': 'AND', 'filters': structuredFilters},
          };
    final request = await _http.postUrl(
      Uri.parse(
        '$emulatorFirestoreOrigin/v1/projects/$emulatorProjectId/databases/(default)/documents:runQuery',
      ),
    );
    request.headers.contentType = ContentType.json;
    if (token != null) {
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    }
    request.write(
      jsonEncode({
        'structuredQuery': {
          'from': [
            {'collectionId': collectionId},
          ],
          'where': where,
        },
      }),
    );
    final response = await request.close();
    final raw = await utf8.decoder.bind(response).join();
    if (response.statusCode == 403) {
      throw mapFirestoreErrorCode('permission-denied');
    }
    if (response.statusCode >= 400) {
      throw mapFirestoreErrorCode('unavailable');
    }
    final decoded = jsonDecode(raw) as List<Object?>;
    final docs = <Map<String, Object?>>[];
    for (final item in decoded) {
      if (item is Map && item['document'] is Map) {
        docs.add(
          decodeFirestoreDocument(
            (item['document'] as Map).cast<String, Object?>(),
          ),
        );
      }
    }
    return docs;
  }

  /// Invokes a real `europe-west3` Callable function using the exact Firebase
  /// Callable HTTPS wire format.
  Future<Object?> invokeCallable(
    String name,
    Map<String, Object?> data,
    Duration timeout,
  ) async {
    try {
      final response = await postJson('$emulatorFunctionsOrigin/$name', {
        'data': data,
      }, bearerToken: _idToken).timeout(timeout);
      return response['result'];
    } on _EmulatorHttpError catch (error) {
      final payload = error.body['error'];
      if (payload is Map) {
        final status = (payload['status'] as String? ?? 'INTERNAL')
            .toLowerCase()
            .replaceAll('_', '-');
        throw mapFunctionsErrorPayload(
          code: status,
          details: payload['details'],
        );
      }
      throw const ApiFailure(errorCode: 'internal_error');
    }
  }

  DawrCallableClient createCallableClient({bool Function()? isOffline}) =>
      DawrCallableClient.fromInvoker(invokeCallable, isOffline: isOffline);

  UserProfileGateway createProfileGateway() => _EmulatorProfileGateway(this);

  @override
  Future<AuthUser> createUserWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    try {
      final res = await postJson(
        '$emulatorAuthOrigin/identitytoolkit.googleapis.com/v1/accounts:signUp?key=$emulatorApiKey',
        {'email': email, 'password': password, 'returnSecureToken': true},
      );
      _idToken = res['idToken']! as String;
      _refreshToken = res['refreshToken']! as String;
      _hasGoogleProvider = false;
      final user = _buildAuthUser(
        res['localId']! as String,
        email: res['email'] as String?,
        emailVerified: false,
        hasPasswordProvider: true,
      );
      _setUser(user);
      return user;
    } on _EmulatorHttpError catch (error) {
      throw _mapRestAuthError(error);
    }
  }

  @override
  Future<AuthUser> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    try {
      final res = await postJson(
        '$emulatorAuthOrigin/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=$emulatorApiKey',
        {'email': email, 'password': password, 'returnSecureToken': true},
      );
      _idToken = res['idToken']! as String;
      _refreshToken = res['refreshToken']! as String;
      _hasGoogleProvider = false;
      final user = _buildAuthUser(
        res['localId']! as String,
        email: res['email'] as String?,
        displayName: res['displayName'] as String?,
        emailVerified: await _lookupEmailVerified(),
        hasPasswordProvider: true,
      );
      _setUser(user);
      return user;
    } on _EmulatorHttpError catch (error) {
      throw _mapRestAuthError(error);
    }
  }

  @override
  Future<AuthUser> signInWithGoogleTokens(GoogleSignInTokens tokens) async {
    try {
      final res = await postJson(
        '$emulatorAuthOrigin/identitytoolkit.googleapis.com/v1/accounts:signInWithIdp?key=$emulatorApiKey',
        {
          'postBody':
              'id_token=${Uri.encodeQueryComponent(tokens.idToken)}&providerId=google.com',
          'requestUri': 'http://localhost',
          'returnSecureToken': true,
          'returnIdpCredential': true,
        },
      );
      _idToken = res['idToken']! as String;
      _refreshToken = res['refreshToken']! as String;
      _hasGoogleProvider = true;
      final rawName = res['displayName'] as String?;
      final user = _buildAuthUser(
        res['localId']! as String,
        email: res['email'] as String?,
        displayName: rawName != null && rawName.isNotEmpty ? rawName : null,
        emailVerified: res['emailVerified'] == true,
        hasPasswordProvider: false,
      );
      _setUser(user);
      return user;
    } on _EmulatorHttpError catch (error) {
      throw _mapRestAuthError(error);
    }
  }

  @override
  Future<void> sendPasswordResetEmail(String email) async {
    try {
      await postJson(
        '$emulatorAuthOrigin/identitytoolkit.googleapis.com/v1/accounts:sendOobCode?key=$emulatorApiKey',
        {'requestType': 'PASSWORD_RESET', 'email': email},
      );
    } on _EmulatorHttpError catch (error) {
      throw _mapRestAuthError(error);
    }
  }

  @override
  Future<void> sendEmailVerification() async {
    final token = _idToken;
    if (token == null) {
      throw const ApiFailure(errorCode: 'unauthenticated');
    }
    try {
      await postJson(
        '$emulatorAuthOrigin/identitytoolkit.googleapis.com/v1/accounts:sendOobCode?key=$emulatorApiKey',
        {'requestType': 'VERIFY_EMAIL', 'idToken': token},
      );
    } on _EmulatorHttpError catch (error) {
      throw _mapRestAuthError(error);
    }
  }

  @override
  Future<AuthUser> reloadCurrentUser() async {
    final token = _idToken;
    if (token == null) {
      throw const ApiFailure(errorCode: 'unauthenticated');
    }
    try {
      final res = await postJson(
        '$emulatorAuthOrigin/identitytoolkit.googleapis.com/v1/accounts:lookup?key=$emulatorApiKey',
        {'idToken': token},
      );
      final users = res['users'] as List<Object?>?;
      if (users == null || users.isEmpty) {
        throw FirebaseAuthException(code: 'user-not-found');
      }
      final info = (users.first! as Map).cast<String, Object?>();
      final providers = (info['providerUserInfo'] as List<Object?>? ?? const [])
          .whereType<Map<Object?, Object?>>()
          .map((p) => p['providerId'])
          .whereType<String>()
          .toSet();
      _hasGoogleProvider = providers.contains('google.com');
      final rawName = info['displayName'] as String?;
      final user = AuthUser(
        uid: info['localId']! as String,
        email: info['email'] as String?,
        emailVerified: info['emailVerified'] == true,
        displayName: rawName != null && rawName.isNotEmpty ? rawName : null,
        lastAuthAt: _currentUser?.lastAuthAt ?? _decodeAuthTime(token),
        hasPasswordProvider: providers.contains('password'),
      );
      _setUser(user);
      return user;
    } on _EmulatorHttpError catch (error) {
      throw _mapRestAuthError(error);
    }
  }

  @override
  Future<void> forceRefreshIdToken() async {
    final refreshToken = _refreshToken;
    if (refreshToken == null) {
      throw const ApiFailure(errorCode: 'unauthenticated');
    }
    try {
      final request = await _http.postUrl(
        Uri.parse(
          '$emulatorAuthOrigin/securetoken.googleapis.com/v1/token?key=$emulatorApiKey',
        ),
      );
      request.headers.contentType = ContentType(
        'application',
        'x-www-form-urlencoded',
      );
      request.write(
        'grant_type=refresh_token&refresh_token=${Uri.encodeQueryComponent(refreshToken)}',
      );
      final response = await request.close();
      final raw = await utf8.decoder.bind(response).join();
      final map = (jsonDecode(raw) as Map).cast<String, Object?>();
      if (response.statusCode >= 400) {
        throw _mapRestAuthError(_EmulatorHttpError(response.statusCode, map));
      }
      _idToken = map['id_token']! as String;
      _refreshToken = map['refresh_token']! as String;
      forceRefreshCount++;
    } on _EmulatorHttpError catch (error) {
      throw _mapRestAuthError(error);
    }
  }

  @override
  Future<bool> hasRoleClaim() async {
    final token = _idToken;
    if (token == null) return false;
    final claims = decodeJwtPayload(token);
    final role = claims['role'];
    return role is String && AccountRole.fromWireValue(role) != null;
  }

  @override
  Future<AuthUser> reauthenticateWithPassword({
    required String password,
  }) async {
    final email = _currentUser?.email;
    if (email == null || email.isEmpty) {
      throw const ApiFailure(errorCode: 'unauthenticated');
    }
    return signInWithEmailAndPassword(email: email, password: password);
  }

  @override
  Future<AuthUser> reauthenticateWithGoogleTokens(GoogleSignInTokens tokens) =>
      signInWithGoogleTokens(tokens);

  @override
  Future<void> signOut() async {
    _idToken = null;
    _refreshToken = null;
    _hasGoogleProvider = false;
    _setUser(null);
  }

  Future<bool> _lookupEmailVerified() async {
    final token = _idToken;
    if (token == null) return false;
    try {
      final res = await postJson(
        '$emulatorAuthOrigin/identitytoolkit.googleapis.com/v1/accounts:lookup?key=$emulatorApiKey',
        {'idToken': token},
      );
      final users = res['users'] as List<Object?>?;
      if (users == null || users.isEmpty) return false;
      final info = (users.first! as Map).cast<String, Object?>();
      return info['emailVerified'] == true;
    } catch (_) {
      return false;
    }
  }

  AuthUser _buildAuthUser(
    String uid, {
    String? email,
    String? displayName,
    required bool emailVerified,
    required bool hasPasswordProvider,
  }) => AuthUser(
    uid: uid,
    email: email,
    emailVerified: emailVerified,
    displayName: displayName,
    lastAuthAt: _decodeAuthTime(_idToken!),
    hasPasswordProvider: hasPasswordProvider,
  );

  void _setUser(AuthUser? user) {
    _currentUser = user;
    if (!_authController.isClosed) {
      _authController.add(user);
    }
  }

  Future<void> dispose() async {
    await _authController.close();
    _http.close(force: true);
  }
}

/// Fake native Google adapter issuing Auth Emulator JSON OAuth tokens.
final class EmulatorGoogleSignInAdapter implements GoogleSignInAdapter {
  GoogleSignInAttempt nextAttempt = _defaultGoogleTokens(
    sub: 'google-sub-primary',
    email: 'google.user@example.com',
    name: 'Dawr User',
  );

  static GoogleSignInTokens tokensFor({
    required String sub,
    required String email,
    String? name,
  }) => _defaultGoogleTokens(sub: sub, email: email, name: name);

  static GoogleSignInTokens _defaultGoogleTokens({
    required String sub,
    required String email,
    String? name,
  }) {
    final claims = <String, Object?>{
      'sub': sub,
      'email': email,
      'email_verified': true,
      'name': ?name,
      'iss': 'https://accounts.google.com',
    };
    return GoogleSignInTokens(idToken: jsonEncode(claims));
  }

  @override
  Future<GoogleSignInAttempt> authenticate() async => nextAttempt;

  @override
  Future<void> signOut() async {}

  @override
  Future<void> disconnect() async {}
}

final class _EmulatorProfileGateway implements UserProfileGateway {
  _EmulatorProfileGateway(this._client);

  final EmulatorSessionClient _client;

  @override
  Stream<LiveSnapshot<UserAccount?>> watchUserProfile(String uid) =>
      Stream<LiveSnapshot<UserAccount?>>.multi((controller) {
        var cancelled = false;
        String? lastJson;
        Timer? timer;

        Future<void> poll() async {
          if (cancelled) return;
          try {
            final doc = await _client.getFirestoreDoc(
              'users/$uid',
              userProfileScope: true,
            );
            if (cancelled) return;
            final encoded = jsonEncode(
              doc?.map(
                (key, value) => MapEntry(
                  key,
                  value is DateTime ? value.toIso8601String() : value,
                ),
              ),
            );
            if (encoded == lastJson) return;
            lastJson = encoded;
            controller.add(
              LiveSnapshot<UserAccount?>(
                doc == null ? null : parseUserAccount(doc, fallbackUid: uid),
                isFromCache: false,
                serverAttempted: true,
              ),
            );
          } catch (error, stackTrace) {
            if (cancelled) return;
            controller.addError(error, stackTrace);
          }
        }

        unawaited(poll());
        timer = Timer.periodic(
          const Duration(milliseconds: 120),
          (_) => unawaited(poll()),
        );
        controller.onCancel = () {
          cancelled = true;
          timer?.cancel();
        };
      });
}

/// Clears Auth and Firestore emulator state and exposes Auth OOB code helpers.
final class EmulatorAdminHelper {
  EmulatorAdminHelper() : _http = HttpClient();

  final HttpClient _http;

  Future<void> resetAll() async {
    await _sendDelete(
      '$emulatorFirestoreOrigin/emulator/v1/projects/$emulatorProjectId/databases/(default)/documents',
    );
    await _sendDelete(
      '$emulatorAuthOrigin/emulator/v1/projects/$emulatorProjectId/accounts',
    );
  }

  Future<List<Map<String, Object?>>> listOobCodes() async {
    final request = await _http.getUrl(
      Uri.parse(
        '$emulatorAuthOrigin/emulator/v1/projects/$emulatorProjectId/oobCodes',
      ),
    );
    final response = await request.close();
    final raw = await utf8.decoder.bind(response).join();
    final decoded = jsonDecode(raw) as Map<String, Object?>;
    final list = decoded['oobCodes'] as List<Object?>? ?? const [];
    return list
        .whereType<Map<Object?, Object?>>()
        .map((e) => e.cast<String, Object?>())
        .toList();
  }

  Future<void> verifyEmail(String email) async {
    final codes = await listOobCodes();
    final match = codes.lastWhere(
      (c) =>
          c['requestType'] == 'VERIFY_EMAIL' &&
          (c['email'] as String?)?.toLowerCase() == email.trim().toLowerCase(),
      orElse: () => throw StateError('No VERIFY_EMAIL oobCode for $email'),
    );
    final request = await _http.postUrl(
      Uri.parse(
        '$emulatorAuthOrigin/identitytoolkit.googleapis.com/v1/accounts:update?key=$emulatorApiKey',
      ),
    );
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode({'oobCode': match['oobCode']}));
    final response = await request.close();
    await response.drain<void>();
  }

  Future<void> _sendDelete(String url) async {
    final request = await _http.deleteUrl(Uri.parse(url));
    final response = await request.close();
    await response.drain<void>();
  }

  void dispose() => _http.close(force: true);
}

Map<String, Object?> decodeJwtPayload(String jwt) {
  final parts = jwt.split('.');
  if (parts.length < 2) return const {};
  final normalized = base64Url.normalize(parts[1]);
  final decoded = utf8.decode(base64Url.decode(normalized));
  return (jsonDecode(decoded) as Map).cast<String, Object?>();
}

DateTime _decodeAuthTime(String jwt) {
  final payload = decodeJwtPayload(jwt);
  final authTime = payload['auth_time'];
  if (authTime is num) {
    return DateTime.fromMillisecondsSinceEpoch(
      authTime.toInt() * 1000,
      isUtc: true,
    );
  }
  return DateTime.now().toUtc();
}

Map<String, Object?> decodeFirestoreDocument(Map<String, Object?> doc) {
  final fields = (doc['fields'] as Map?)?.cast<String, Object?>() ?? const {};
  final out = <String, Object?>{};
  for (final entry in fields.entries) {
    out[entry.key] = _decodeFirestoreValue(entry.value);
  }
  return out;
}

Object? _decodeFirestoreValue(Object? raw) {
  if (raw is! Map) return null;
  if (raw.containsKey('stringValue')) return raw['stringValue'];
  if (raw.containsKey('booleanValue')) return raw['booleanValue'];
  if (raw.containsKey('integerValue')) {
    return int.tryParse(raw['integerValue'].toString());
  }
  if (raw.containsKey('doubleValue')) return raw['doubleValue'];
  if (raw.containsKey('nullValue')) return null;
  if (raw.containsKey('timestampValue')) {
    return DateTime.parse(raw['timestampValue']! as String).toUtc();
  }
  if (raw.containsKey('arrayValue')) {
    final values = (raw['arrayValue'] as Map)['values'] as List<Object?>?;
    return values?.map(_decodeFirestoreValue).toList() ?? <Object?>[];
  }
  if (raw.containsKey('mapValue')) {
    final fields =
        ((raw['mapValue'] as Map)['fields'] as Map?)?.cast<String, Object?>() ??
        const {};
    return {
      for (final entry in fields.entries)
        entry.key: _decodeFirestoreValue(entry.value),
    };
  }
  return null;
}

Map<String, Object?> encodeFirestoreValue(Object? value) {
  if (value == null) return {'nullValue': null};
  if (value is bool) return {'booleanValue': value};
  if (value is int) return {'integerValue': value.toString()};
  if (value is double) return {'doubleValue': value};
  if (value is String) return {'stringValue': value};
  if (value is List) {
    return {
      'arrayValue': {'values': value.map(encodeFirestoreValue).toList()},
    };
  }
  return {'stringValue': value.toString()};
}

FirebaseAuthException _mapRestAuthError(_EmulatorHttpError error) {
  final rawError = error.body['error'];
  final rawMessage = rawError is Map
      ? (rawError['message'] as String? ?? '')
      : '';
  final message = rawMessage.split(':').first.trim();
  final code = switch (message) {
    'EMAIL_EXISTS' => 'email-already-in-use',
    'INVALID_EMAIL' => 'invalid-email',
    'WEAK_PASSWORD' => 'weak-password',
    'INVALID_PASSWORD' => 'wrong-password',
    'EMAIL_NOT_FOUND' => 'user-not-found',
    'USER_NOT_FOUND' => 'user-not-found',
    'INVALID_LOGIN_CREDENTIALS' => 'invalid-login-credentials',
    'USER_DISABLED' => 'user-disabled',
    'TOKEN_EXPIRED' => 'user-token-expired',
    'INVALID_ID_TOKEN' => 'invalid-user-token',
    'TOO_MANY_ATTEMPTS_TRY_LATER' => 'too-many-requests',
    _ => 'internal-error',
  };
  return FirebaseAuthException(code: code);
}

final class _EmulatorHttpError implements Exception {
  const _EmulatorHttpError(this.statusCode, this.body);

  final int statusCode;
  final Map<String, Object?> body;
}
