import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/callable_client.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/customer_ticket/customer_ticket.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';

void main() {
  final now = DateTime.utc(2027, 1, 1, 12);

  testWidgets(
    'AIR-178-004 holds SessionCustomer until registerUser finishes token refresh so Ticket listeners do not open early',
    (tester) async {
      final auth = _RaceAuthRepository(now: now);
      final tickets = _SpyTicketRepository(isTokenReady: () => auth.tokenReady);
      addTearDown(auth.dispose);

      await pumpDawrApp(
        tester,
        authRepository: auth,
        customerRepositoryFor: (ref) =>
            ref.watch(sessionStateProvider) is SessionCustomer ? tickets : null,
        settle: false,
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(Navigator).first),
      );

      // Start registration; profile snapshot arrives before registerUser answers
      // and before the ID token carries the `customer` role claim.
      final regFuture = container
          .read(accountEntryProvider.notifier)
          .register(
            role: AccountRole.customer,
            displayName: 'Nour',
            email: 'nour-race@example.com',
            password: 'password123',
            language: 'en',
          );
      await tester.pump();
      await tester.pump();

      // Emit the Customer profile while registerUser is still in flight.
      auth.emitCustomerProfile();
      await tester.pump();
      await tester.pump();

      expect(container.read(sessionStateProvider), isA<SessionSignedOut>());
      expect(tickets.watchCalls, 0);

      // Complete registerUser (which refreshes the ID token claim first).
      auth.completeRegistrationWithClaim();
      await regFuture;
      await tester.pumpAndSettle();

      expect(container.read(sessionStateProvider), isA<SessionCustomer>());
      expect(tickets.watchCalls, greaterThan(0));
      expect(tickets.refusedCalls, 0);
      expect(container.read(offlineGuardProvider).canMutate, isTrue);
    },
  );

  test('AIR-178-004 FirebaseAuthRepository.watchUserProfile waits for missing role claim refresh before emitting profile', () async {
    final gateway = _ClaimSyncAuthGateway(now: now);
    final profileController =
        StreamController<LiveSnapshot<UserAccount?>>.broadcast();
    final repo = FirebaseAuthRepository.fromGateways(
      auth: gateway,
      profiles: _StreamProfileGateway(profileController.stream),
      callableClient: DawrCallableClient.fromInvoker(
        (_, _, _) async => <String, Object?>{},
      ),
      googleSignIn: _NoopGoogleAdapter(),
    );
    addTearDown(() async {
      await repo.dispose();
      await profileController.close();
    });

    final events = <String>[];
    gateway.onRefresh = () => events.add('claim_refreshed');

    final sub = repo
        .watchUserProfile('u_race')
        .listen((snapshot) => events.add('profile:${snapshot.data?.uid}'));
    addTearDown(sub.cancel);

    profileController.add(
      LiveSnapshot.server(
        UserAccount(
          uid: 'u_race',
          role: AccountRole.customer,
          displayName: 'Nour',
          language: 'en',
          hasFcmToken: false,
          orgId: null,
          memberRole: null,
          assignedQueueIds: const [],
          createdAt: now,
          updatedAt: now,
        ),
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(events, ['claim_refreshed', 'profile:u_race']);
  });
}

final class _RaceAuthRepository implements AuthRepository {
  _RaceAuthRepository({required this.now});

  final DateTime now;
  final _authController = StreamController<AuthUser?>.broadcast();
  final _profileController =
      StreamController<LiveSnapshot<UserAccount?>>.broadcast();
  final _registerCompleter = Completer<void>();

  AuthUser? _user;
  bool tokenReady = false;

  void emitCustomerProfile() {
    _profileController.add(
      LiveSnapshot.server(
        UserAccount(
          uid: 'u_new',
          role: AccountRole.customer,
          displayName: 'Nour',
          language: 'en',
          hasFcmToken: false,
          orgId: null,
          memberRole: null,
          assignedQueueIds: const [],
          createdAt: now,
          updatedAt: now,
        ),
      ),
    );
  }

  void completeRegistrationWithClaim() {
    tokenReady = true;
    if (!_registerCompleter.isCompleted) {
      _registerCompleter.complete();
    }
  }

  @override
  AuthUser? get currentUser => _user;

  @override
  Stream<AuthUser?> watchAuthState() => Stream.multi((controller) {
    final sub = _authController.stream.listen(controller.add);
    controller.onCancel = sub.cancel;
    controller.add(_user);
  });

  @override
  Stream<LiveSnapshot<UserAccount?>> watchUserProfile(String uid) =>
      Stream.multi((controller) {
        final sub = _profileController.stream.listen(controller.add);
        controller.onCancel = sub.cancel;
        controller.add(const LiveSnapshot.server(null));
      });

  @override
  Future<AuthUser> signUpWithEmail({
    required String email,
    required String password,
  }) async {
    _user = AuthUser(
      uid: 'u_new',
      email: email,
      emailVerified: false,
      hasPasswordProvider: true,
      lastAuthAt: now,
    );
    _authController.add(_user);
    return _user!;
  }

  @override
  Future<RegisterUserResult> registerUser({
    required AccountRole role,
    required String displayName,
    required String language,
    String? fcmToken,
  }) async {
    await _registerCompleter.future;
    return RegisterUserResult(
      user: UserAccount(
        uid: 'u_new',
        role: role,
        displayName: displayName,
        language: language,
        hasFcmToken: false,
        orgId: null,
        memberRole: null,
        assignedQueueIds: const [],
        createdAt: now,
        updatedAt: now,
      ),
      requiresTokenRefresh: true,
    );
  }

  @override
  Future<AuthUser> signInWithEmail({
    required String email,
    required String password,
  }) => throw UnimplementedError();

  @override
  Future<GoogleSignInOutcome> signInWithGoogle() => throw UnimplementedError();

  @override
  Future<void> signOut() async {}

  @override
  Future<void> sendPasswordResetEmail(String email) async {}

  @override
  Future<void> sendEmailVerification() async {}

  @override
  Future<AuthUser> refreshCurrentUser() async => _user!;

  @override
  Future<void> reauthenticateWithPassword({required String password}) async {}

  @override
  Future<void> reauthenticateWithGoogle() async {}

  @override
  Future<UserAccount> updateUserProfile({
    String? displayName,
    String? language,
    ProfileFieldUpdate<String?> fcmToken = const ProfileFieldUnchanged(),
  }) => throw UnimplementedError();

  @override
  Future<DeleteAccountResult> deleteAccount({required String confirmPhrase}) =>
      throw UnimplementedError();

  Future<void> dispose() async {
    await _authController.close();
    await _profileController.close();
  }
}

final class _SpyTicketRepository implements CustomerTicketRepository {
  _SpyTicketRepository({required this.isTokenReady});

  final bool Function() isTokenReady;
  int watchCalls = 0;
  int refusedCalls = 0;

  @override
  Stream<LiveSnapshot<List<Ticket>>> watchCustomerActiveTickets() {
    watchCalls++;
    if (!isTokenReady()) {
      refusedCalls++;
      return Stream.error(const ApiFailure(errorCode: 'forbidden_org_access'));
    }
    return Stream.multi((controller) {
      controller.add(const LiveSnapshot.server(<Ticket>[]));
    });
  }

  @override
  Future<CancelTicketResult> cancelTicket(String ticketId) =>
      throw UnimplementedError();

  @override
  Future<Ticket> joinQueue(String codeOrUrl) => throw UnimplementedError();

  @override
  Future<TicketHistoryPage> listCustomerTicketHistory({
    int pageSize = 20,
    TicketHistoryCursor? startAfterCursor,
  }) async =>
      TicketHistoryPage(items: const [], hasMore: false, nextCursor: null);

  @override
  Future<QueuePreview> lookupQueue(String codeOrUrl) =>
      throw UnimplementedError();

  @override
  Future<int> readAlertThreshold(String queueId) async => 2;

  @override
  Stream<LiveSnapshot<PublicQueueProjection>> watchPublicQueueProjection(
    String queueId,
  ) => const Stream.empty();
}

final class _ClaimSyncAuthGateway implements AuthSessionGateway {
  _ClaimSyncAuthGateway({required this.now})
    : _user = AuthUser(
        uid: 'u_race',
        email: 'race@example.com',
        emailVerified: true,
        hasPasswordProvider: true,
        lastAuthAt: now,
      );

  final DateTime now;
  final AuthUser _user;
  bool _hasClaim = false;
  VoidCallback? onRefresh;

  @override
  AuthUser? get currentUser => _user;

  @override
  bool get currentUserHasGoogleProvider => false;

  @override
  Stream<AuthUser?> authStateChanges() => const Stream.empty();

  @override
  Future<bool> hasRoleClaim() async => _hasClaim;

  @override
  Future<void> forceRefreshIdToken() async {
    _hasClaim = true;
    onRefresh?.call();
  }

  @override
  Future<AuthUser> createUserWithEmailAndPassword({
    required String email,
    required String password,
  }) => throw UnimplementedError();

  @override
  Future<AuthUser> reauthenticateWithGoogleTokens(GoogleSignInTokens tokens) =>
      throw UnimplementedError();

  @override
  Future<AuthUser> reauthenticateWithPassword({required String password}) =>
      throw UnimplementedError();

  @override
  Future<AuthUser> reloadCurrentUser() => throw UnimplementedError();

  @override
  Future<void> sendEmailVerification() => throw UnimplementedError();

  @override
  Future<void> sendPasswordResetEmail(String email) =>
      throw UnimplementedError();

  @override
  Future<AuthUser> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) => throw UnimplementedError();

  @override
  Future<AuthUser> signInWithGoogleTokens(GoogleSignInTokens tokens) =>
      throw UnimplementedError();

  @override
  Future<void> signOut() async {}
}

final class _StreamProfileGateway implements UserProfileGateway {
  const _StreamProfileGateway(this._stream);

  final Stream<LiveSnapshot<UserAccount?>> _stream;

  @override
  Stream<LiveSnapshot<UserAccount?>> watchUserProfile(String uid) => _stream;
}

final class _NoopGoogleAdapter implements GoogleSignInAdapter {
  @override
  Future<GoogleSignInAttempt> authenticate() async =>
      const GoogleSignInStopped(GoogleSignInOutcome.canceled);

  @override
  Future<void> disconnect() async {}

  @override
  Future<void> signOut() async {}
}
