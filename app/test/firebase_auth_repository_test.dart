import 'dart:async';

import 'package:dawr/core/data/callable_client.dart';
import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/core/domain/live_snapshot.dart';
import 'package:dawr/features/auth/data/firebase_auth_repository.dart';
import 'package:dawr/features/auth/data/google_sign_in_adapter.dart';
import 'package:dawr/features/auth/domain/auth_models.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final initialAuthAt = DateTime.utc(2026, 12, 20, 10, 0, 0);

  ({
    FirebaseAuthRepository repo,
    _StubAuthGateway auth,
    _StubProfileGateway profiles,
    _StubGoogleAdapter google,
    List<({String name, Map<String, Object?> data, Duration timeout})> calls,
  })
  buildHarness({
    required Future<Object?> Function(
      String name,
      Map<String, Object?> data,
      Duration timeout,
    )
    handler,
    Duration signOutFcmClearTimeout =
        FirebaseAuthRepository.defaultSignOutFcmClearTimeout,
    bool Function()? isOffline,
  }) {
    final calls =
        <({String name, Map<String, Object?> data, Duration timeout})>[];
    final auth = _StubAuthGateway(initialAuthAt);
    final profiles = _StubProfileGateway();
    final google = _StubGoogleAdapter();
    final repo = FirebaseAuthRepository.fromGateways(
      auth: auth,
      profiles: profiles,
      googleSignIn: google,
      isOffline: isOffline,
      signOutFcmClearTimeout: signOutFcmClearTimeout,
      callableClient: DawrCallableClient.fromInvoker((name, data, timeout) {
        calls.add((name: name, data: data, timeout: timeout));
        return handler(name, data, timeout);
      }),
    );
    addTearDown(() async {
      await repo.dispose();
      await auth.dispose();
      await profiles.dispose();
    });
    return (
      repo: repo,
      auth: auth,
      profiles: profiles,
      google: google,
      calls: calls,
    );
  }

  Map<String, Object?> userDto({
    String uid = 'usr_1',
    String role = 'customer',
    String displayName = 'Nour Hassan',
    String language = 'en',
    bool hasFcmToken = false,
  }) => {
    'uid': uid,
    'role': role,
    'displayName': displayName,
    'language': language,
    'orgId': null,
    'memberRole': null,
    'assignedQueueIds': <String>[],
    'hasFcmToken': hasFcmToken,
    'createdAt': '2026-12-20T10:00:00Z',
    'updatedAt': '2026-12-20T10:00:00Z',
    'futureServerField': 'ignored',
  };

  group('FirebaseAuthRepository unit behavior', () {
    test('API-01 forces getIdToken(true) when requiresTokenRefresh is true or role claim is missing', () async {
      var refreshFlag = true;
      final h = buildHarness(
        handler: (name, data, timeout) async => {
          'user': userDto(),
          'requiresTokenRefresh': refreshFlag,
        },
      );
      h.auth.roleClaimPresent = false;
      await h.repo.signInWithEmail(
        email: 'nour@example.com',
        password: 'password123',
      );

      // First call: requiresTokenRefresh == true.
      final first = await h.repo.registerUser(
        role: AccountRole.customer,
        displayName: 'Nour Hassan',
        language: 'en',
      );
      expect(first.requiresTokenRefresh, isTrue);
      expect(h.auth.forceRefreshCount, 1);

      // Lost-reply retry: requiresTokenRefresh == false, role claim still missing.
      refreshFlag = false;
      h.auth.roleClaimPresent = false;
      final retry = await h.repo.registerUser(
        role: AccountRole.customer,
        displayName: 'Nour Hassan',
        language: 'en',
      );
      expect(retry.requiresTokenRefresh, isFalse);
      expect(h.auth.forceRefreshCount, 2);

      // Both false and claim already present: no extra refresh.
      h.auth.roleClaimPresent = true;
      final steady = await h.repo.registerUser(
        role: AccountRole.customer,
        displayName: 'Nour Hassan',
        language: 'en',
      );
      expect(steady.requiresTokenRefresh, isFalse);
      expect(h.auth.forceRefreshCount, 2);
    });

    test('API-01 maps token refresh errors to ApiFailure and profile stream recovers missing role claim', () async {
      final h = buildHarness(
        handler: (name, data, timeout) async => {
          'user': userDto(),
          'requiresTokenRefresh': true,
        },
      );
      final user = await h.repo.signInWithEmail(
        email: 'nour@example.com',
        password: 'password123',
      );

      h.auth.forceRefreshError = FirebaseAuthException(
        code: 'network-request-failed',
      );
      await expectLater(
        () => h.repo.registerUser(
          role: AccountRole.customer,
          displayName: 'Nour Hassan',
          language: 'en',
        ),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'code',
            'service_unavailable',
          ),
        ),
      );

      h.auth.forceRefreshError = null;
      h.auth.roleClaimPresent = false;
      final sub = h.repo.watchUserProfile(user.uid).listen((_) {});
      addTearDown(sub.cancel);
      h.profiles.emit(
        LiveSnapshot.server(parseUserAccount(userDto(uid: user.uid))),
      );
      await pumpEventQueue();
      expect(h.auth.forceRefreshCount, 1);
    });

    test(
      'role-claim recovery stays armed after an offline profile snapshot',
      () async {
        var offline = true;
        final h = buildHarness(
          handler: (name, data, timeout) async => {},
          isOffline: () => offline,
        );
        final user = await h.repo.signInWithEmail(
          email: 'nour@example.com',
          password: 'password123',
        );
        h.auth.roleClaimPresent = false;
        final sub = h.repo.watchUserProfile(user.uid).listen((_) {});
        addTearDown(sub.cancel);

        // Offline cached snapshot must skip refresh without disabling recovery.
        h.profiles.emit(
          LiveSnapshot(
            parseUserAccount(userDto(uid: user.uid)),
            isFromCache: true,
            serverAttempted: false,
          ),
        );
        await pumpEventQueue();
        expect(h.auth.forceRefreshCount, 0);

        // Reconnecting and receiving a server snapshot triggers exactly one refresh.
        offline = false;
        h.profiles.emit(
          LiveSnapshot.server(parseUserAccount(userDto(uid: user.uid))),
        );
        await pumpEventQueue();
        expect(h.auth.forceRefreshCount, 1);
      },
    );

    test('watchAuthState deduplicates consecutive identical emissions from sign-up, sign-out, and sign-in', () async {
      final h = buildHarness(handler: (name, data, timeout) async => {});
      final states = <AuthUser?>[];
      final sub = h.repo.watchAuthState().listen(states.add);
      addTearDown(sub.cancel);
      await pumpEventQueue();

      final created = await h.repo.signUpWithEmail(
        email: 'nour@example.com',
        password: 'password123',
      );
      await h.repo.signOut();
      final signedIn = await h.repo.signInWithEmail(
        email: 'nour@example.com',
        password: 'password123',
      );
      await pumpEventQueue();

      expect(states.where((u) => u?.uid == created.uid), hasLength(2));
      expect(states.last?.uid, signedIn.uid);
      expect(states.map((u) => u?.uid), [
        null,
        created.uid,
        null,
        signedIn.uid,
      ]);
    });

    test('applyInitialServerAttemptTimeout marks cached snapshots serverAttempted after timeout', () async {
      final source =
          StreamController<({String? data, bool isFromCache})>.broadcast();
      addTearDown(source.close);
      final events = <LiveSnapshot<String?>>[];
      final sub = applyInitialServerAttemptTimeout(
        source.stream,
        timeout: const Duration(milliseconds: 30),
      ).listen(events.add);
      addTearDown(sub.cancel);

      source.add((data: 'cached_profile', isFromCache: true));
      await pumpEventQueue();
      expect(events.single.isFromCache, isTrue);
      expect(events.single.serverAttempted, isFalse);

      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(events, hasLength(2));
      expect(events.last.data, 'cached_profile');
      expect(events.last.isFromCache, isTrue);
      expect(events.last.serverAttempted, isTrue);
    });

    test('applyInitialServerAttemptTimeout emits service_unavailable when no snapshot arrives', () async {
      final source =
          StreamController<({String? data, bool isFromCache})>.broadcast();
      addTearDown(source.close);
      final errors = <Object>[];
      final sub = applyInitialServerAttemptTimeout(
        source.stream,
        timeout: const Duration(milliseconds: 25),
      ).listen((_) {}, onError: errors.add);
      addTearDown(sub.cancel);

      await Future<void>.delayed(const Duration(milliseconds: 55));
      expect(errors, hasLength(1));
      expect(
        errors.single,
        isA<ApiFailure>().having(
          (e) => e.errorCode,
          'code',
          'service_unavailable',
        ),
      );
    });

    test('applyInitialServerAttemptTimeout cancels timeout once server snapshot arrives', () async {
      final source =
          StreamController<({String? data, bool isFromCache})>.broadcast();
      addTearDown(source.close);
      final events = <LiveSnapshot<String?>>[];
      final errors = <Object>[];
      final sub = applyInitialServerAttemptTimeout(
        source.stream,
        timeout: const Duration(milliseconds: 40),
      ).listen(events.add, onError: errors.add);
      addTearDown(sub.cancel);

      source.add((data: 'server_profile', isFromCache: false));
      await Future<void>.delayed(const Duration(milliseconds: 70));
      expect(errors, isEmpty);
      expect(events, hasLength(1));
      expect(events.single.isFromCache, isFalse);
      expect(events.single.serverAttempted, isTrue);
    });

    test(
      'refreshCurrentUser forces token refresh while preserving lastAuthAt',
      () async {
        final h = buildHarness(handler: (name, data, timeout) async => {});
        final signedIn = await h.repo.signInWithEmail(
          email: 'nour@example.com',
          password: 'password123',
        );
        h.auth.reloadedUser = signedIn.copyWith(
          emailVerified: true,
          lastAuthAt: initialAuthAt.add(const Duration(minutes: 10)),
        );

        final refreshed = await h.repo.refreshCurrentUser();
        expect(refreshed.emailVerified, isTrue);
        expect(refreshed.lastAuthAt, signedIn.lastAuthAt);
        expect(h.auth.forceRefreshCount, 1);
      },
    );

    test(
      'refreshCurrentUser distinguishes deleted accounts from expired sessions',
      () async {
        final h = buildHarness(handler: (name, data, timeout) async => {});
        await h.repo.signInWithEmail(
          email: 'nour@example.com',
          password: 'password123',
        );

        h.auth.reloadError = FirebaseAuthException(code: 'user-token-expired');
        await expectLater(
          h.repo.refreshCurrentUser,
          throwsA(
            isA<ApiFailure>().having(
              (e) => e.errorCode,
              'code',
              'reauth_required',
            ),
          ),
        );
        expect(h.repo.currentUser, isNotNull);

        h.auth.reloadError = FirebaseAuthException(code: 'user-not-found');
        await expectLater(
          h.repo.refreshCurrentUser,
          throwsA(
            isA<ApiFailure>().having(
              (e) => e.errorCode,
              'code',
              'unauthenticated',
            ),
          ),
        );
        expect(h.repo.currentUser, isNull);
      },
    );

    test('signOut clears fcmToken best-effort when registered and always signs out locally', () async {
      var failFcmClear = false;
      final h = buildHarness(
        handler: (name, data, timeout) async {
          if (failFcmClear) {
            throw const ApiFailure(errorCode: 'service_unavailable');
          }
          return {'user': userDto(hasFcmToken: false)};
        },
      );
      h.auth.roleClaimPresent = true;
      await h.repo.signInWithEmail(
        email: 'nour@example.com',
        password: 'password123',
      );

      await h.repo.signOut();
      expect(h.calls.single.name, 'updateUserProfile');
      expect(h.calls.single.data, {'fcmToken': null});
      expect(h.google.signOutCount, 1);
      expect(h.auth.signOutCount, 1);
      expect(h.repo.currentUser, isNull);

      failFcmClear = true;
      await h.repo.signInWithEmail(
        email: 'nour@example.com',
        password: 'password123',
      );
      await h.repo.signOut();
      expect(h.google.signOutCount, 2);
      expect(h.auth.signOutCount, 2);
      expect(h.repo.currentUser, isNull);
    });

    test('signOut skips API-02 when caller has no role claim yet', () async {
      final h = buildHarness(handler: (name, data, timeout) async => {});
      h.auth.roleClaimPresent = false;
      await h.repo.signInWithEmail(
        email: 'nour@example.com',
        password: 'password123',
      );

      await h.repo.signOut();
      expect(h.calls, isEmpty);
      expect(h.google.signOutCount, 1);
      expect(h.repo.currentUser, isNull);
    });

    test(
      'signOut times out a stalled hasRoleClaim lookup and ends local session',
      () async {
        final h = buildHarness(
          handler: (name, data, timeout) async => {},
          signOutFcmClearTimeout: const Duration(milliseconds: 25),
        );
        h.auth.hasRoleClaimCompleter = Completer<bool>();
        await h.repo.signInWithEmail(
          email: 'nour@example.com',
          password: 'password123',
        );

        await h.repo.signOut();
        expect(h.repo.currentUser, isNull);
        expect(h.auth.signOutCount, 1);
        expect(h.google.signOutCount, 1);
        expect(h.calls, isEmpty);
      },
    );

    test('signOut waits for in-flight fcmToken write and rejects new non-null writes until done', () async {
      final inFlight = Completer<Map<String, Object?>>();
      final clearStarted = Completer<void>();
      final h = buildHarness(
        handler: (name, data, timeout) async {
          if (data['fcmToken'] == 'tok_in_flight') {
            return inFlight.future;
          }
          if (data['fcmToken'] == null && !clearStarted.isCompleted) {
            clearStarted.complete();
          }
          return {'user': userDto(hasFcmToken: false)};
        },
      );
      h.auth.roleClaimPresent = true;
      await h.repo.signInWithEmail(
        email: 'nour@example.com',
        password: 'password123',
      );

      final writeFuture = h.repo.updateUserProfile(
        fcmToken: const ProfileFieldSet('tok_in_flight'),
      );
      final signOutFuture = h.repo.signOut();
      await Future<void>.delayed(Duration.zero);

      // Clear has not started while the in-flight token write is pending.
      expect(clearStarted.isCompleted, isFalse);

      // Any new non-null token write during sign-out is rejected immediately.
      await expectLater(
        h.repo.updateUserProfile(
          fcmToken: const ProfileFieldSet('tok_re_register'),
        ),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'errorCode',
            'unauthenticated',
          ),
        ),
      );

      inFlight.complete({'user': userDto(hasFcmToken: true)});
      await writeFuture;
      await signOutFuture;

      expect(h.calls.map((c) => c.data['fcmToken']), ['tok_in_flight', null]);
      expect(h.repo.currentUser, isNull);
    });

    test('late refreshCurrentUser cannot restore a signed-out session or sign out a new user', () async {
      final h = buildHarness(handler: (name, data, timeout) async => {});
      final states = <AuthUser?>[];
      final sub = h.repo.watchAuthState().listen(states.add);
      addTearDown(sub.cancel);

      await h.repo.signInWithEmail(
        email: 'first@example.com',
        password: 'password123',
      );
      final refreshGate = h.auth.forceRefreshCompleter = Completer<void>();
      final pendingRefresh = h.repo.refreshCurrentUser();
      await pumpEventQueue();

      await h.repo.signOut();
      refreshGate.complete();
      await expectLater(
        pendingRefresh,
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'code',
            'unauthenticated',
          ),
        ),
      );
      await pumpEventQueue();
      expect(h.repo.currentUser, isNull);
      expect(states.last, isNull);

      // User A's failing reload must not sign out newly signed-in user B.
      h.auth.forceRefreshCompleter = null;
      await h.repo.signInWithEmail(
        email: 'first@example.com',
        password: 'password123',
      );
      final reloadGate = h.auth.reloadCompleter = Completer<void>();
      final failingRefresh = h.repo.refreshCurrentUser();
      await pumpEventQueue();

      h.auth.nextUserId = 'usr_2';
      final secondUser = await h.repo.signInWithEmail(
        email: 'second@example.com',
        password: 'password123',
      );
      final signOutsBefore = h.auth.signOutCount;
      reloadGate.completeError(FirebaseAuthException(code: 'user-not-found'));
      await expectLater(
        failingRefresh,
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'code',
            'unauthenticated',
          ),
        ),
      );
      await pumpEventQueue();
      expect(h.repo.currentUser?.uid, secondUser.uid);
      expect(h.auth.signOutCount, signOutsBefore);
    });

    test('API-02 preserves omitted-vs-null patch semantics', () async {
      final h = buildHarness(
        handler: (name, data, timeout) async => {'user': userDto()},
      );
      await h.repo.signInWithEmail(
        email: 'nour@example.com',
        password: 'password123',
      );

      await h.repo.updateUserProfile(language: 'ar');
      expect(h.calls.last.data, {'language': 'ar'});
      expect(h.calls.last.data.containsKey('fcmToken'), isFalse);

      await h.repo.updateUserProfile(fcmToken: const ProfileFieldSet(null));
      expect(h.calls.last.data.containsKey('fcmToken'), isTrue);
      expect(h.calls.last.data['fcmToken'], isNull);

      await h.repo.updateUserProfile(
        displayName: 'Nour Ali',
        fcmToken: const ProfileFieldSet('tok_new'),
      );
      expect(h.calls.last.data, {
        'displayName': 'Nour Ali',
        'fcmToken': 'tok_new',
      });
    });

    test('signInWithGoogle surfaces outcomes cleanly and leaves no session on failure', () async {
      final h = buildHarness(handler: (name, data, timeout) async => {});

      for (final outcome in [
        GoogleSignInOutcome.canceled,
        GoogleSignInOutcome.declined,
        GoogleSignInOutcome.failed,
      ]) {
        h.google.nextAttempt = GoogleSignInStopped(outcome);
        expect(await h.repo.signInWithGoogle(), outcome);
        expect(h.repo.currentUser, isNull);
      }

      h.google.nextAttempt = const GoogleSignInTokens(idToken: 'bad');
      h.auth.googleSignInError = FirebaseAuthException(
        code: 'invalid-credential',
      );
      expect(await h.repo.signInWithGoogle(), GoogleSignInOutcome.failed);
      expect(h.repo.currentUser, isNull);

      h.auth.googleSignInError = null;
      expect(await h.repo.signInWithGoogle(), GoogleSignInOutcome.signedIn);
      expect(h.repo.currentUser, isNotNull);
    });

    test('sendPasswordResetEmail swallows user-not-found (SC-01)', () async {
      final h = buildHarness(handler: (name, data, timeout) async => {});
      h.auth.resetError = FirebaseAuthException(code: 'user-not-found');
      await h.repo.sendPasswordResetEmail('nobody@example.com');
      expect(h.repo.currentUser, isNull);
    });

    test(
      'API-22 forwards cache metadata and rejects cross-uid reads',
      () async {
        final h = buildHarness(handler: (name, data, timeout) async => {});
        final user = await h.repo.signInWithEmail(
          email: 'nour@example.com',
          password: 'password123',
        );

        final snapshots = <LiveSnapshot<UserAccount?>>[];
        final sub = h.repo.watchUserProfile(user.uid).listen(snapshots.add);
        addTearDown(sub.cancel);

        h.profiles.emit(
          const LiveSnapshot(null, isFromCache: true, serverAttempted: false),
        );
        await pumpEventQueue();
        expect(snapshots.single.isFromCache, isTrue);
        expect(snapshots.single.serverAttempted, isFalse);

        h.profiles.emit(
          LiveSnapshot(
            parseUserAccount(userDto(uid: user.uid)),
            isFromCache: false,
            serverAttempted: true,
          ),
        );
        await pumpEventQueue();
        expect(snapshots.last.isFromCache, isFalse);
        expect(snapshots.last.serverAttempted, isTrue);
        expect(snapshots.last.data?.uid, user.uid);

        await expectLater(
          h.repo.watchUserProfile('other_uid').first,
          throwsA(
            isA<ApiFailure>().having(
              (e) => e.errorCode,
              'code',
              'forbidden_role',
            ),
          ),
        );
      },
    );
  });
}

final class _StubAuthGateway implements AuthSessionGateway {
  _StubAuthGateway(this._initialAuthAt);

  final DateTime _initialAuthAt;
  final _controller = StreamController<AuthUser?>.broadcast();

  AuthUser? _user;
  AuthUser? reloadedUser;
  Object? reloadError;
  Completer<void>? reloadCompleter;
  Object? forceRefreshError;
  Completer<void>? forceRefreshCompleter;
  Completer<bool>? hasRoleClaimCompleter;
  Object? resetError;
  Object? googleSignInError;
  String nextUserId = 'usr_1';
  bool roleClaimPresent = false;
  int forceRefreshCount = 0;
  int signOutCount = 0;

  @override
  AuthUser? get currentUser => _user;

  @override
  bool get currentUserHasGoogleProvider =>
      _user != null && !_user!.hasPasswordProvider;

  @override
  Stream<AuthUser?> authStateChanges() => _controller.stream;

  @override
  Future<AuthUser> createUserWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    _user = AuthUser(
      uid: nextUserId,
      email: email,
      emailVerified: false,
      lastAuthAt: _initialAuthAt,
      hasPasswordProvider: true,
    );
    _controller.add(_user);
    return _user!;
  }

  @override
  Future<AuthUser> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) => createUserWithEmailAndPassword(email: email, password: password);

  @override
  Future<AuthUser> signInWithGoogleTokens(GoogleSignInTokens tokens) async {
    if (googleSignInError != null) throw googleSignInError!;
    _user = AuthUser(
      uid: 'usr_google',
      email: 'google@example.com',
      emailVerified: true,
      displayName: 'Google User',
      lastAuthAt: _initialAuthAt,
      hasPasswordProvider: false,
    );
    _controller.add(_user);
    return _user!;
  }

  @override
  Future<void> sendPasswordResetEmail(String email) async {
    if (resetError != null) throw resetError!;
  }

  @override
  Future<void> sendEmailVerification() async {}

  @override
  Future<AuthUser> reloadCurrentUser() async {
    if (reloadCompleter != null) await reloadCompleter!.future;
    if (reloadError != null) throw reloadError!;
    return _user = reloadedUser ?? _user!;
  }

  @override
  Future<void> forceRefreshIdToken() async {
    if (forceRefreshCompleter != null) await forceRefreshCompleter!.future;
    if (forceRefreshError != null) throw forceRefreshError!;
    forceRefreshCount++;
  }

  @override
  Future<bool> hasRoleClaim() async {
    if (hasRoleClaimCompleter != null) return hasRoleClaimCompleter!.future;
    return roleClaimPresent;
  }

  @override
  Future<AuthUser> reauthenticateWithPassword({
    required String password,
  }) async => _user = _user!.copyWith(
    lastAuthAt: _initialAuthAt.add(const Duration(minutes: 10)),
  );

  @override
  Future<AuthUser> reauthenticateWithGoogleTokens(
    GoogleSignInTokens tokens,
  ) async => _user = _user!.copyWith(
    lastAuthAt: _initialAuthAt.add(const Duration(minutes: 10)),
  );

  @override
  Future<void> signOut() async {
    signOutCount++;
    _user = null;
    _controller.add(null);
  }

  Future<void> dispose() => _controller.close();
}

final class _StubProfileGateway implements UserProfileGateway {
  final _controller = StreamController<LiveSnapshot<UserAccount?>>.broadcast();

  void emit(LiveSnapshot<UserAccount?> snapshot) => _controller.add(snapshot);

  @override
  Stream<LiveSnapshot<UserAccount?>> watchUserProfile(String uid) =>
      _controller.stream;

  Future<void> dispose() => _controller.close();
}

final class _StubGoogleAdapter implements GoogleSignInAdapter {
  GoogleSignInAttempt nextAttempt = const GoogleSignInTokens(idToken: 'tok');
  int signOutCount = 0;

  @override
  Future<GoogleSignInAttempt> authenticate() async => nextAttempt;

  @override
  Future<void> signOut() async {
    signOutCount++;
  }

  @override
  Future<void> disconnect() async {}
}
