import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dawr/core/data/callable_client.dart';
import 'package:dawr/core/data/firebase_error_mapper.dart';
import 'package:dawr/core/data/wire_json.dart';
import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/core/domain/live_snapshot.dart';
import 'package:dawr/features/auth/data/google_sign_in_adapter.dart';
import 'package:dawr/features/auth/domain/auth_models.dart';
import 'package:dawr/features/auth/domain/auth_repository.dart';
import 'package:dawr/features/auth/domain/auth_validation.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// Narrow seam over Firebase Auth SDK operations so [FirebaseAuthRepository]
/// can be exercised verbatim against the local Firebase Auth Emulator in host
/// Dart VM tests as well as on Android.
abstract interface class AuthSessionGateway {
  AuthUser? get currentUser;

  /// Whether the signed-in user currently carries a Google provider link.
  bool get currentUserHasGoogleProvider;

  Stream<AuthUser?> authStateChanges();

  Future<AuthUser> createUserWithEmailAndPassword({
    required String email,
    required String password,
  });

  Future<AuthUser> signInWithEmailAndPassword({
    required String email,
    required String password,
  });

  Future<AuthUser> signInWithGoogleTokens(GoogleSignInTokens tokens);

  Future<void> sendPasswordResetEmail(String email);

  Future<void> sendEmailVerification();

  /// Reloads user fields (`emailVerified`, `displayName`, `email`) from the
  /// Auth backend without forcing a new sign-in timestamp.
  Future<AuthUser> reloadCurrentUser();

  /// Forces an ID token refresh (`getIdToken(true)`) so updated Custom Claims
  /// (`role`, `email_verified`) apply to subsequent calls (`SC-01`, `SC-02`).
  Future<void> forceRefreshIdToken();

  /// Returns `true` if the cached ID token already carries a valid DAWR role
  /// claim (`customer` | `service_provider`).
  Future<bool> hasRoleClaim();

  Future<AuthUser> reauthenticateWithPassword({required String password});

  Future<AuthUser> reauthenticateWithGoogleTokens(GoogleSignInTokens tokens);

  Future<void> signOut();
}

/// Narrow seam over `users/{uid}` live snapshots (`API-22`, `QR-01`).
abstract interface class UserProfileGateway {
  Stream<LiveSnapshot<UserAccount?>> watchUserProfile(String uid);
}

/// Production [AuthSessionGateway] backed by `FirebaseAuth`.
final class FirebaseAuthSessionGateway implements AuthSessionGateway {
  FirebaseAuthSessionGateway(this._auth);

  final FirebaseAuth _auth;
  AuthUser? _cachedUser;

  @override
  AuthUser? get currentUser {
    final user = _auth.currentUser;
    if (user == null) return _cachedUser = null;
    if (_cachedUser?.uid == user.uid) return _cachedUser;
    return _cachedUser = _snapshotUser(user);
  }

  @override
  bool get currentUserHasGoogleProvider {
    final user = _auth.currentUser;
    if (user == null) return false;
    return user.providerData.any((info) => info.providerId == 'google.com');
  }

  @override
  Stream<AuthUser?> authStateChanges() =>
      _auth.authStateChanges().asyncMap((user) async {
        if (user == null) return _cachedUser = null;
        return _cachedUser = await _readUserWithTokenAuthTime(user);
      });

  @override
  Future<AuthUser> createUserWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    final credential = await _auth.createUserWithEmailAndPassword(
      email: email,
      password: password,
    );
    final user = credential.user;
    if (user == null) {
      throw const ApiFailure(errorCode: 'internal_error');
    }
    return _cachedUser = await _readUserWithTokenAuthTime(user);
  }

  @override
  Future<AuthUser> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    final credential = await _auth.signInWithEmailAndPassword(
      email: email,
      password: password,
    );
    final user = credential.user;
    if (user == null) {
      throw const ApiFailure(errorCode: 'unauthenticated');
    }
    return _cachedUser = await _readUserWithTokenAuthTime(user);
  }

  @override
  Future<AuthUser> signInWithGoogleTokens(GoogleSignInTokens tokens) async {
    final credential = await _auth.signInWithCredential(
      GoogleAuthProvider.credential(
        idToken: tokens.idToken,
        accessToken: tokens.accessToken,
      ),
    );
    final user = credential.user;
    if (user == null) {
      throw const ApiFailure(errorCode: 'unauthenticated');
    }
    return _cachedUser = await _readUserWithTokenAuthTime(user);
  }

  @override
  Future<void> sendPasswordResetEmail(String email) =>
      _auth.sendPasswordResetEmail(email: email);

  @override
  Future<void> sendEmailVerification() async {
    final user = _auth.currentUser;
    if (user == null) {
      throw const ApiFailure(errorCode: 'unauthenticated');
    }
    await user.sendEmailVerification();
  }

  @override
  Future<AuthUser> reloadCurrentUser() async {
    final user = _auth.currentUser;
    if (user == null) {
      throw const ApiFailure(errorCode: 'unauthenticated');
    }
    final previousLastAuthAt = _cachedUser?.uid == user.uid
        ? _cachedUser!.lastAuthAt
        : null;
    await user.reload();
    final reloaded = _auth.currentUser;
    if (reloaded == null) {
      _cachedUser = null;
      throw const ApiFailure(errorCode: 'unauthenticated');
    }
    return _cachedUser = await _readUserWithTokenAuthTime(
      reloaded,
      preserveLastAuthAt: previousLastAuthAt,
    );
  }

  @override
  Future<void> forceRefreshIdToken() async {
    final user = _auth.currentUser;
    if (user == null) {
      throw const ApiFailure(errorCode: 'unauthenticated');
    }
    await user.getIdToken(true);
  }

  @override
  Future<bool> hasRoleClaim() async {
    final user = _auth.currentUser;
    if (user == null) return false;
    final token = await user.getIdTokenResult();
    final role = token.claims?['role'];
    return role is String && AccountRole.fromWireValue(role) != null;
  }

  @override
  Future<AuthUser> reauthenticateWithPassword({
    required String password,
  }) async {
    final user = _auth.currentUser;
    final email = user?.email;
    if (user == null || email == null || email.isEmpty) {
      throw const ApiFailure(errorCode: 'unauthenticated');
    }
    await user.reauthenticateWithCredential(
      EmailAuthProvider.credential(email: email, password: password),
    );
    return _cachedUser = await _readUserWithTokenAuthTime(
      _auth.currentUser ?? user,
      forceRefresh: true,
    );
  }

  @override
  Future<AuthUser> reauthenticateWithGoogleTokens(
    GoogleSignInTokens tokens,
  ) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw const ApiFailure(errorCode: 'unauthenticated');
    }
    await user.reauthenticateWithCredential(
      GoogleAuthProvider.credential(
        idToken: tokens.idToken,
        accessToken: tokens.accessToken,
      ),
    );
    return _cachedUser = await _readUserWithTokenAuthTime(
      _auth.currentUser ?? user,
      forceRefresh: true,
    );
  }

  @override
  Future<void> signOut() async {
    _cachedUser = null;
    await _auth.signOut();
  }

  Future<AuthUser> _readUserWithTokenAuthTime(
    User user, {
    bool forceRefresh = false,
    DateTime? preserveLastAuthAt,
  }) async {
    DateTime? lastAuthAt = preserveLastAuthAt;
    if (lastAuthAt == null) {
      try {
        final token = await user.getIdTokenResult(forceRefresh);
        lastAuthAt = token.authTime?.toUtc();
      } catch (_) {
        // Fall back to SDK metadata below only when token metadata is unavailable.
      }
    }
    return _snapshotUser(user, lastAuthAtOverride: lastAuthAt);
  }

  AuthUser _snapshotUser(User user, {DateTime? lastAuthAtOverride}) {
    final displayName = user.displayName;
    final lastAuthAt =
        lastAuthAtOverride ??
        user.metadata.lastSignInTime?.toUtc() ??
        user.metadata.creationTime?.toUtc() ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    return AuthUser(
      uid: user.uid,
      email: user.email,
      emailVerified: user.emailVerified,
      displayName: displayName != null && displayName.isNotEmpty
          ? displayName
          : null,
      lastAuthAt: lastAuthAt,
      hasPasswordProvider: user.providerData.any(
        (info) => info.providerId == 'password',
      ),
    );
  }
}

/// Production [UserProfileGateway] backed by read-only Firestore snapshots
/// (`API-22`, `QR-01`, `AD-12`).
final class FirestoreUserProfileGateway implements UserProfileGateway {
  FirestoreUserProfileGateway(
    this._firestore, {
    this.initialServerCheckTimeout = defaultInitialServerCheckTimeout,
  });

  static const Duration defaultInitialServerCheckTimeout = Duration(
    seconds: 10,
  );

  final FirebaseFirestore _firestore;
  final Duration initialServerCheckTimeout;

  @override
  Stream<LiveSnapshot<UserAccount?>> watchUserProfile(String uid) {
    final raw = _firestore
        .collection('users')
        .doc(uid)
        .snapshots(includeMetadataChanges: true)
        .map((snapshot) {
          final data = snapshot.data();
          final account = snapshot.exists && data != null
              ? parseUserAccount(
                  normalizeWireMap(data),
                  fallbackUid: snapshot.id,
                )
              : null;
          return (data: account, isFromCache: snapshot.metadata.isFromCache);
        })
        .handleError((Object error, StackTrace stackTrace) {
          if (error is ApiFailure) {
            Error.throwWithStackTrace(error, stackTrace);
          }
          if (error is FirebaseException) {
            Error.throwWithStackTrace(
              mapFirestoreException(error, userProfileScope: true),
              stackTrace,
            );
          }
          Error.throwWithStackTrace(
            const ApiFailure(errorCode: 'internal_error'),
            stackTrace,
          );
        });
    return applyInitialServerAttemptTimeout(
      raw,
      timeout: initialServerCheckTimeout,
    );
  }
}

/// Converts raw `(data, isFromCache)` snapshot events into [LiveSnapshot]s
/// while guaranteeing `serverAttempted` flips to `true` after [timeout] if the
/// initial server check neither succeeds nor errors (`AD-12`, `TR-06`).
Stream<LiveSnapshot<T>> applyInitialServerAttemptTimeout<T>(
  Stream<({T data, bool isFromCache})> source, {
  Duration timeout =
      FirestoreUserProfileGateway.defaultInitialServerCheckTimeout,
}) => Stream<LiveSnapshot<T>>.multi((controller) {
  var serverAttempted = false;
  var hasLatest = false;
  T? latestData;
  var closed = false;
  Timer? timer;

  void cancelTimer() {
    timer?.cancel();
    timer = null;
  }

  timer = Timer(timeout, () {
    if (closed || serverAttempted) return;
    serverAttempted = true;
    if (hasLatest) {
      controller.add(
        LiveSnapshot<T>(
          latestData as T,
          isFromCache: true,
          serverAttempted: true,
        ),
      );
    } else {
      controller.addError(const ApiFailure(errorCode: 'service_unavailable'));
    }
  });

  final subscription = source.listen(
    (event) {
      if (!event.isFromCache && !serverAttempted) {
        serverAttempted = true;
        cancelTimer();
      }
      hasLatest = true;
      latestData = event.data;
      controller.add(
        LiveSnapshot<T>(
          event.data,
          isFromCache: event.isFromCache,
          serverAttempted: serverAttempted,
        ),
      );
    },
    onError: (Object error, StackTrace stackTrace) {
      if (!serverAttempted) {
        serverAttempted = true;
        cancelTimer();
      }
      controller.addError(error, stackTrace);
    },
    onDone: () {
      closed = true;
      cancelTimer();
      unawaited(controller.close());
    },
  );

  controller.onCancel = () {
    closed = true;
    cancelTimer();
    return subscription.cancel();
  };
});

/// Live Firebase implementation of [AuthRepository] (`EXT-01`, `API-01`,
/// `API-02`, `API-03`, `API-22`, `SC-01`–`SC-03`).
final class FirebaseAuthRepository implements AuthRepository {
  FirebaseAuthRepository({
    required FirebaseAuth auth,
    required FirebaseFirestore firestore,
    required DawrCallableClient callableClient,
    required GoogleSignInAdapter googleSignIn,
    bool Function()? isOffline,
    Duration signOutFcmClearTimeout = defaultSignOutFcmClearTimeout,
  }) : this.fromGateways(
         auth: FirebaseAuthSessionGateway(auth),
         profiles: FirestoreUserProfileGateway(firestore),
         callableClient: callableClient,
         googleSignIn: googleSignIn,
         isOffline: isOffline,
         signOutFcmClearTimeout: signOutFcmClearTimeout,
       );

  FirebaseAuthRepository.fromGateways({
    required this._auth,
    required this._profiles,
    required this._callableClient,
    required this._googleSignIn,
    this._isOffline,
    this._signOutFcmClearTimeout = defaultSignOutFcmClearTimeout,
  }) {
    _currentUser = _auth.currentUser;
    _authSub = _auth.authStateChanges().listen(_setCurrentUser);
  }

  static const Duration defaultSignOutFcmClearTimeout = Duration(seconds: 3);

  final AuthSessionGateway _auth;
  final UserProfileGateway _profiles;
  final DawrCallableClient _callableClient;
  final GoogleSignInAdapter _googleSignIn;
  final bool Function()? _isOffline;
  final Duration _signOutFcmClearTimeout;

  final _authController = StreamController<AuthUser?>.broadcast();
  late final StreamSubscription<AuthUser?> _authSub;
  AuthUser? _currentUser;
  int _sessionGeneration = 0;
  bool _disposed = false;
  Future<void>? _roleClaimSyncInFlight;

  @override
  AuthUser? get currentUser => _currentUser;

  @override
  Stream<AuthUser?> watchAuthState() => Stream<AuthUser?>.multi((controller) {
    final subscription = _authController.stream.listen(
      controller.add,
      onError: controller.addError,
      onDone: controller.close,
    );
    controller.onCancel = subscription.cancel;
    controller.add(_currentUser);
  });

  @override
  Future<AuthUser> signUpWithEmail({
    required String email,
    required String password,
  }) async {
    final normalizedEmail = _validateEmail(email);
    if (!isValidPassword(password)) {
      throw const ApiFailure(
        errorCode: 'invalid_input',
        params: {'field': 'password'},
      );
    }
    try {
      final user = await _auth.createUserWithEmailAndPassword(
        email: normalizedEmail,
        password: password,
      );
      _setCurrentUser(user);
      return user;
    } on ApiFailure {
      rethrow;
    } catch (error) {
      throw _mapAuthError(error, isSignUp: true);
    }
  }

  @override
  Future<AuthUser> signInWithEmail({
    required String email,
    required String password,
  }) async {
    final normalizedEmail = _validateEmail(email);
    try {
      final user = await _auth.signInWithEmailAndPassword(
        email: normalizedEmail,
        password: password,
      );
      _setCurrentUser(user);
      return user;
    } on ApiFailure {
      rethrow;
    } catch (error) {
      throw _mapAuthError(error);
    }
  }

  @override
  Future<GoogleSignInOutcome> signInWithGoogle() async {
    final GoogleSignInAttempt attempt;
    try {
      attempt = await _googleSignIn.authenticate();
    } catch (_) {
      return GoogleSignInOutcome.failed;
    }
    switch (attempt) {
      case GoogleSignInStopped(:final outcome):
        return outcome;
      case final GoogleSignInTokens tokens:
        try {
          final user = await _auth.signInWithGoogleTokens(tokens);
          _setCurrentUser(user);
          return GoogleSignInOutcome.signedIn;
        } catch (_) {
          return GoogleSignInOutcome.failed;
        }
    }
  }

  @override
  Future<void> sendPasswordResetEmail(String email) async {
    final normalizedEmail = _validateEmail(email);
    try {
      await _auth.sendPasswordResetEmail(normalizedEmail);
    } on FirebaseAuthException catch (error) {
      // Preserve email enumeration protection (SC-01).
      if (error.code == 'user-not-found') return;
      throw _mapAuthError(error);
    } on ApiFailure {
      rethrow;
    } catch (error) {
      throw _mapAuthError(error);
    }
  }

  @override
  Future<void> sendEmailVerification() async {
    final user = _requireSignedIn();
    if (user.email == null || user.email!.isEmpty) {
      throw const ApiFailure(
        errorCode: 'invalid_input',
        params: {'field': 'email'},
      );
    }
    try {
      await _auth.sendEmailVerification();
    } on ApiFailure {
      rethrow;
    } catch (error) {
      throw _mapAuthError(error);
    }
  }

  @override
  Future<AuthUser> refreshCurrentUser() async {
    final previous = _requireSignedIn();
    final generation = _sessionGeneration;
    try {
      final reloaded = await _auth.reloadCurrentUser();
      _requireSameSession(generation, previous.uid);
      await _auth.forceRefreshIdToken();
      _requireSameSession(generation, previous.uid);
      // Refreshing profile/token metadata is never a re-authentication (SC-03).
      final preserved = reloaded.copyWith(lastAuthAt: previous.lastAuthAt);
      _setCurrentUser(preserved);
      return preserved;
    } on ApiFailure catch (failure) {
      if (failure.errorCode == 'unauthenticated') {
        await _clearDeletedSessionIfSame(generation, previous.uid);
      }
      rethrow;
    } on FirebaseAuthException catch (error) {
      final mapped = _mapRefreshAuthError(error);
      if (mapped.errorCode == 'unauthenticated') {
        await _clearDeletedSessionIfSame(generation, previous.uid);
      }
      throw mapped;
    } catch (error) {
      final mapped = _mapAuthError(error);
      if (mapped.errorCode == 'unauthenticated') {
        await _clearDeletedSessionIfSame(generation, previous.uid);
      }
      throw mapped;
    }
  }

  @override
  Future<void> reauthenticateWithPassword({required String password}) async {
    final previous = _requireSignedIn();
    final generation = _sessionGeneration;
    try {
      final refreshed = await _auth.reauthenticateWithPassword(
        password: password,
      );
      _requireSameSession(generation, previous.uid);
      _setCurrentUser(refreshed);
    } on ApiFailure {
      rethrow;
    } catch (error) {
      throw _mapAuthError(error);
    }
  }

  @override
  Future<void> reauthenticateWithGoogle() async {
    final user = _requireSignedIn();
    final generation = _sessionGeneration;
    if (user.hasPasswordProvider && !_auth.currentUserHasGoogleProvider) {
      throw const ApiFailure(errorCode: 'unauthenticated');
    }
    final GoogleSignInAttempt attempt;
    try {
      attempt = await _googleSignIn.authenticate();
    } catch (_) {
      throw const ApiFailure(errorCode: 'unauthenticated');
    }
    _requireSameSession(generation, user.uid);
    switch (attempt) {
      case GoogleSignInStopped():
        throw const ApiFailure(errorCode: 'unauthenticated');
      case final GoogleSignInTokens tokens:
        try {
          final refreshed = await _auth.reauthenticateWithGoogleTokens(tokens);
          _requireSameSession(generation, user.uid);
          _setCurrentUser(refreshed);
        } on ApiFailure {
          rethrow;
        } catch (error) {
          throw _mapAuthError(error);
        }
    }
  }

  @override
  Future<void> signOut() async {
    _sessionGeneration++;
    if (_currentUser != null && !(_isOffline?.call() ?? false)) {
      await _bestEffortClearFcmToken();
    }
    await _googleSignIn.signOut();
    try {
      await _auth.signOut();
    } finally {
      _setCurrentUser(null);
    }
  }

  @override
  Future<RegisterUserResult> registerUser({
    required AccountRole role,
    required String displayName,
    required String language,
    String? fcmToken,
  }) async {
    final previous = _requireSignedIn();
    final generation = _sessionGeneration;
    final trimmedName = _validateDisplayName(displayName);
    final normalizedLanguage = _validateLanguage(language);
    final payload = <String, Object?>{
      'role': role.wireValue,
      'displayName': trimmedName,
      'language': normalizedLanguage,
      'fcmToken': ?fcmToken,
    };
    final response = await _callableClient.call('registerUser', data: payload);
    _requireSameSession(generation, previous.uid);
    final account = parseUserAccount(requireWireMap(response, 'user'));
    final requiresTokenRefresh = response['requiresTokenRefresh'] == true;
    final needsClaimRefresh =
        requiresTokenRefresh || !await _safeHasRoleClaim();
    _requireSameSession(generation, previous.uid);
    if (needsClaimRefresh) {
      try {
        await _auth.forceRefreshIdToken();
      } catch (error) {
        throw _mapAuthError(error);
      }
      _requireSameSession(generation, previous.uid);
      _setCurrentUser(previous);
    }
    return RegisterUserResult(
      user: account,
      requiresTokenRefresh: requiresTokenRefresh,
    );
  }

  @override
  Future<UserAccount> updateUserProfile({
    String? displayName,
    String? language,
    ProfileFieldUpdate<String?> fcmToken = const ProfileFieldUnchanged(),
  }) async {
    _requireSignedIn();
    if (displayName == null &&
        language == null &&
        fcmToken is ProfileFieldUnchanged<String?>) {
      throw const ApiFailure(errorCode: 'invalid_input');
    }
    final payload = <String, Object?>{};
    if (displayName != null) {
      payload['displayName'] = _validateDisplayName(displayName);
    }
    if (language != null) {
      payload['language'] = _validateLanguage(language);
    }
    if (fcmToken is ProfileFieldSet<String?>) {
      payload['fcmToken'] = fcmToken.value;
    }
    final response = await _callableClient.call(
      'updateUserProfile',
      data: payload,
    );
    return parseUserAccount(requireWireMap(response, 'user'));
  }

  @override
  Future<DeleteAccountResult> deleteAccount({
    required String confirmPhrase,
  }) async {
    _requireSignedIn();
    if (confirmPhrase != AuthContractLimits.deleteConfirmPhrase) {
      throw const ApiFailure(
        errorCode: 'invalid_input',
        params: {'field': 'confirmPhrase'},
      );
    }
    final response = await _callableClient.call(
      'deleteAccount',
      data: {'confirmPhrase': confirmPhrase},
    );
    final deleted = response['deleted'] == true;
    final canceledTicketIds = readStringList(response, 'canceledTicketIds');
    await _googleSignIn.signOut();
    try {
      await _auth.signOut();
    } catch (_) {
      // Backend already deleted the user; clear local state unconditionally.
    }
    _setCurrentUser(null);
    return DeleteAccountResult(
      deleted: deleted,
      canceledTicketIds: canceledTicketIds,
    );
  }

  @override
  Stream<LiveSnapshot<UserAccount?>> watchUserProfile(String uid) =>
      Stream<LiveSnapshot<UserAccount?>>.multi((controller) {
        final user = _currentUser;
        if (user == null) {
          controller.addError(const ApiFailure(errorCode: 'unauthenticated'));
          unawaited(controller.close());
          return;
        }
        if (user.uid != uid) {
          controller.addError(const ApiFailure(errorCode: 'forbidden_role'));
          unawaited(controller.close());
          return;
        }
        final subscription = _profiles
            .watchUserProfile(uid)
            .listen(
              (snapshot) {
                if (snapshot.data != null) {
                  unawaited(_ensureRoleClaimSynced());
                }
                controller.add(snapshot);
              },
              onError: controller.addError,
              onDone: controller.close,
            );
        controller.onCancel = subscription.cancel;
      });

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _authSub.cancel();
    await _authController.close();
  }

  Future<void> _bestEffortClearFcmToken() async {
    try {
      await (() async {
        if (!await _auth.hasRoleClaim()) return;
        await _callableClient.call(
          'updateUserProfile',
          data: const {'fcmToken': null},
          timeout: _signOutFcmClearTimeout,
        );
      })().timeout(_signOutFcmClearTimeout);
    } catch (_) {
      // Sign-out must always complete locally even when offline or unreachable.
    }
  }

  Future<void> _clearDeletedSessionIfSame(int generation, String uid) async {
    if (_sessionGeneration != generation || _currentUser?.uid != uid) return;
    _sessionGeneration++;
    await _googleSignIn.signOut();
    if (_sessionGeneration != generation + 1) return;
    try {
      await _auth.signOut();
    } catch (_) {
      // Already invalid on the server.
    }
    if (_sessionGeneration == generation + 1) {
      _setCurrentUser(null);
    }
  }

  void _requireSameSession(int generation, String uid) {
    if (_sessionGeneration != generation || _currentUser?.uid != uid) {
      throw const ApiFailure(errorCode: 'unauthenticated');
    }
  }

  AuthUser _requireSignedIn() {
    final user = _currentUser;
    if (user == null) {
      throw const ApiFailure(errorCode: 'unauthenticated');
    }
    return user;
  }

  Future<bool> _safeHasRoleClaim() async {
    try {
      return await _auth.hasRoleClaim();
    } catch (_) {
      return false;
    }
  }

  Future<void> _ensureRoleClaimSynced() {
    final existing = _roleClaimSyncInFlight;
    if (existing != null) return existing;
    final uid = _currentUser?.uid;
    final generation = _sessionGeneration;
    if (uid == null || (_isOffline?.call() ?? false)) {
      return Future.value();
    }
    late final Future<void> future;
    future = _syncRoleClaim(uid, generation).whenComplete(() {
      if (identical(_roleClaimSyncInFlight, future)) {
        _roleClaimSyncInFlight = null;
      }
    });
    _roleClaimSyncInFlight = future;
    return future;
  }

  Future<void> _syncRoleClaim(String uid, int generation) async {
    try {
      if (await _auth.hasRoleClaim()) return;
      if (_sessionGeneration != generation ||
          _currentUser?.uid != uid ||
          (_isOffline?.call() ?? false)) {
        return;
      }
      await _auth.forceRefreshIdToken();
    } catch (_) {
      // Best-effort recovery for lost API-01 replies; never break profile streaming.
    }
  }

  void _setCurrentUser(AuthUser? user) {
    if (_sameAuthUser(_currentUser, user)) return;
    if (_currentUser?.uid != user?.uid) {
      _sessionGeneration++;
    }
    _currentUser = user;
    if (!_disposed) {
      _authController.add(user);
    }
  }

  String _validateEmail(String email) {
    if (!isValidEmail(email)) {
      throw const ApiFailure(
        errorCode: 'invalid_input',
        params: {'field': 'email'},
      );
    }
    return email.trim().toLowerCase();
  }

  String _validateDisplayName(String displayName) {
    if (!isValidDisplayName(displayName)) {
      throw const ApiFailure(
        errorCode: 'invalid_input',
        params: {'field': 'displayName'},
      );
    }
    return displayName.trim();
  }

  String _validateLanguage(String language) {
    if (language != 'ar' && language != 'en') {
      throw const ApiFailure(
        errorCode: 'invalid_input',
        params: {'field': 'language'},
      );
    }
    return language;
  }
}

/// Decodes a `UserAccount` from either a Callable JSON response (`API-01`,
/// `API-02`) or a Firestore `users/{uid}` snapshot (`API-22`), ignoring unknown
/// fields for forward compatibility.
UserAccount parseUserAccount(Map<String, Object?> map, {String? fallbackUid}) {
  final uid = readOptionalNonEmptyString(map, 'uid') ?? fallbackUid;
  if (uid == null || uid.isEmpty) {
    throw const ApiFailure(errorCode: 'internal_error');
  }
  final role = AccountRole.fromWireValue(
    readOptionalNonEmptyString(map, 'role'),
  );
  if (role == null) {
    throw const ApiFailure(errorCode: 'internal_error');
  }
  final displayName = requireNonEmptyString(map, 'displayName');
  final language = requireNonEmptyString(map, 'language');
  final orgId = readOptionalNonEmptyString(map, 'orgId');
  final memberRole = MemberRole.fromWireValue(
    readOptionalNonEmptyString(map, 'memberRole'),
  );
  final assignedQueueIds = readStringList(map, 'assignedQueueIds');
  final hasFcmToken = map['hasFcmToken'] == true;
  return UserAccount(
    uid: uid,
    role: role,
    displayName: displayName,
    language: language,
    orgId: orgId,
    memberRole: memberRole,
    assignedQueueIds: assignedQueueIds,
    hasFcmToken: hasFcmToken,
    createdAt: requireUtcDateTime(map, 'createdAt'),
    updatedAt: requireUtcDateTime(map, 'updatedAt'),
  );
}

bool _sameAuthUser(AuthUser? a, AuthUser? b) {
  if (identical(a, b)) return true;
  if (a == null || b == null) return false;
  return a.uid == b.uid &&
      a.email == b.email &&
      a.emailVerified == b.emailVerified &&
      a.displayName == b.displayName &&
      a.lastAuthAt == b.lastAuthAt &&
      a.hasPasswordProvider == b.hasPasswordProvider;
}

ApiFailure _mapRefreshAuthError(FirebaseAuthException error) =>
    switch (error.code) {
      'user-not-found' ||
      'user-disabled' => const ApiFailure(errorCode: 'unauthenticated'),
      'user-token-expired' ||
      'invalid-user-token' ||
      'requires-recent-login' ||
      'token-expired' => const ApiFailure(errorCode: 'reauth_required'),
      'network-request-failed' ||
      'unavailable' => const ApiFailure(errorCode: 'service_unavailable'),
      'too-many-requests' => const ApiFailure(errorCode: 'rate_limited'),
      _ => const ApiFailure(errorCode: 'internal_error'),
    };

ApiFailure _mapAuthError(Object error, {bool isSignUp = false}) {
  if (error is ApiFailure) return error;
  if (error is TimeoutException) {
    return const ApiFailure(errorCode: 'service_unavailable');
  }
  if (error is! FirebaseAuthException) {
    return const ApiFailure(errorCode: 'internal_error');
  }
  return switch (error.code) {
    'email-already-in-use' || 'invalid-email' => const ApiFailure(
      errorCode: 'invalid_input',
      params: {'field': 'email'},
    ),
    'weak-password' => const ApiFailure(
      errorCode: 'invalid_input',
      params: {'field': 'password'},
    ),
    'user-not-found' ||
    'wrong-password' ||
    'invalid-credential' ||
    'invalid-login-credentials' ||
    'user-disabled' ||
    'user-mismatch' => const ApiFailure(errorCode: 'unauthenticated'),
    'requires-recent-login' ||
    'user-token-expired' ||
    'invalid-user-token' ||
    'token-expired' => const ApiFailure(errorCode: 'reauth_required'),
    'too-many-requests' => const ApiFailure(errorCode: 'rate_limited'),
    'network-request-failed' ||
    'unavailable' => const ApiFailure(errorCode: 'service_unavailable'),
    _ => ApiFailure(errorCode: isSignUp ? 'invalid_input' : 'internal_error'),
  };
}
