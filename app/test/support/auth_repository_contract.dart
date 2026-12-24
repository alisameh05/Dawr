import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:flutter_test/flutter_test.dart';

/// Controllable [AuthRepository] fixture so SPEC-3.1 in-memory fakes and
/// SPEC-4.1 Firebase Auth / Cloud Functions adapters share one contract suite.
typedef AuthRepositoryContractTarget = ({
  AuthRepository repository,
  Future<void> Function(Duration duration) advanceClock,
  Future<void> Function(String uid, UserAccount profile) seedProfile,
  Future<void> Function(
    String uid, {
    String? orgId,
    MemberRole? memberRole,
    List<String> assignedQueueIds,
  })
  updateMembership,
  List<String> Function() passwordResetRecipients,

  /// Arranges what the person does at the next Google sign-in, and whether the
  /// account they pick then shares a name.
  void Function(GoogleSignInOutcome outcome, {bool sharesName}) arrangeGoogle,
  Future<void> Function() dispose,
});

typedef AuthRepositoryFactory = AuthRepositoryContractTarget Function();

/// Runs the shared auth lifecycle contract (auth state, email/Google sign-in,
/// password reset, re-auth, API-01, API-02, API-03, API-22).
void defineAuthRepositoryContract({
  required String name,
  required AuthRepositoryFactory createRepository,
}) {
  group('$name AuthRepository contract', () {
    late AuthRepositoryContractTarget target;
    late AuthRepository repo;

    setUp(() {
      target = createRepository();
      repo = target.repository;
    });

    tearDown(() async {
      await target.dispose();
    });

    test('emits null when signed out and updates auth state on sign-up, sign-out, and sign-in', () async {
      final states = <AuthUser?>[];
      final sub = repo.watchAuthState().listen(states.add);
      addTearDown(sub.cancel);

      expect(repo.currentUser, isNull);
      await pumpEventQueue();
      expect(states.last, isNull);

      final created = await repo.signUpWithEmail(
        email: 'nour@example.com',
        password: 'password123',
      );
      expect(created.email, 'nour@example.com');
      expect(repo.currentUser?.uid, created.uid);

      await repo.signOut();
      expect(repo.currentUser, isNull);

      final signedIn = await repo.signInWithEmail(
        email: 'nour@example.com',
        password: 'password123',
      );
      expect(signedIn.uid, created.uid);
      await pumpEventQueue();
      expect(states.where((user) => user?.uid == created.uid), hasLength(2));
    });

    test(
      'rejects weak passwords, duplicate email sign-up, and wrong credentials',
      () async {
        await expectLater(
          () => repo.signUpWithEmail(email: 'a@example.com', password: 'short'),
          throwsA(
            isA<ApiFailure>().having(
              (e) => e.errorCode,
              'code',
              'invalid_input',
            ),
          ),
        );

        await repo.signUpWithEmail(
          email: 'dup@example.com',
          password: 'password123',
        );
        await repo.signOut();

        await expectLater(
          () => repo.signUpWithEmail(
            email: 'dup@example.com',
            password: 'password123',
          ),
          throwsA(
            isA<ApiFailure>().having(
              (e) => e.errorCode,
              'code',
              'invalid_input',
            ),
          ),
        );

        await expectLater(
          () => repo.signInWithEmail(
            email: 'dup@example.com',
            password: 'wrong-password',
          ),
          throwsA(
            isA<ApiFailure>().having(
              (e) => e.errorCode,
              'code',
              'unauthenticated',
            ),
          ),
        );
      },
    );

    test(
      'signs in with Google and supports password reset email requests',
      () async {
        await repo.sendPasswordResetEmail('  USER@Example.com ');
        expect(target.passwordResetRecipients(), ['user@example.com']);

        expect(await repo.signInWithGoogle(), GoogleSignInOutcome.signedIn);
        final googleUser = repo.currentUser!;
        expect(googleUser.uid, isNotEmpty);
        expect(googleUser.emailVerified, isTrue);
        expect(googleUser.displayName, isNotEmpty);
      },
    );

    for (final outcome in [
      GoogleSignInOutcome.canceled,
      GoogleSignInOutcome.declined,
      GoogleSignInOutcome.failed,
    ]) {
      test('a ${outcome.name} Google sign-in reports it and leaves no session, '
          'and the next one works', () async {
        final states = <AuthUser?>[];
        final sub = repo.watchAuthState().listen(states.add);
        addTearDown(sub.cancel);

        target.arrangeGoogle(outcome);
        expect(await repo.signInWithGoogle(), outcome);
        await pumpEventQueue();
        expect(repo.currentUser, isNull);
        expect(states.nonNulls, isEmpty);

        expect(await repo.signInWithGoogle(), GoogleSignInOutcome.signedIn);
        expect(repo.currentUser, isNotNull);
      });
    }

    test('a Google account without a name signs in and registers under the '
        'name it is given', () async {
      target.arrangeGoogle(GoogleSignInOutcome.signedIn, sharesName: false);
      expect(await repo.signInWithGoogle(), GoogleSignInOutcome.signedIn);
      final user = repo.currentUser!;
      expect(user.displayName, isNull);

      final registered = await repo.registerUser(
        role: AccountRole.customer,
        displayName: 'Nour Hassan',
        language: 'en',
      );
      expect(registered.user.uid, user.uid);
      expect(registered.user.displayName, 'Nour Hassan');

      // It stays a different account from the one that shares a name.
      await repo.signOut();
      target.arrangeGoogle(GoogleSignInOutcome.signedIn);
      await repo.signInWithGoogle();
      expect(repo.currentUser!.uid, isNot(user.uid));
    });

    test('API-01 registerUser sets immutable role, is idempotent for same role, and rejects role change', () async {
      await repo.signInWithGoogle();
      final user = repo.currentUser!;

      final first = await repo.registerUser(
        role: AccountRole.customer,
        displayName: '  Nour Hassan  ',
        language: 'ar',
        fcmToken: 'tok_123',
      );
      expect(first.requiresTokenRefresh, isTrue);
      expect(first.user.uid, user.uid);
      expect(first.user.role, AccountRole.customer);
      expect(first.user.displayName, 'Nour Hassan');
      expect(first.user.language, 'ar');
      expect(first.user.hasFcmToken, isTrue);
      expect(first.user.orgId, isNull);
      expect(first.user.memberRole, isNull);
      expect(first.user.assignedQueueIds, isEmpty);

      final repeat = await repo.registerUser(
        role: AccountRole.customer,
        displayName: 'Ignored Name',
        language: 'en',
      );
      expect(repeat.requiresTokenRefresh, isFalse);
      expect(repeat.user.displayName, 'Nour Hassan');

      await expectLater(
        () => repo.registerUser(
          role: AccountRole.serviceProvider,
          displayName: 'Nour Hassan',
          language: 'ar',
        ),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'code',
            'role_immutable',
          ),
        ),
      );
    });

    test('API-02 updateUserProfile applies partial updates and clears fcmToken with explicit null', () async {
      await repo.signInWithGoogle();
      await repo.registerUser(
        role: AccountRole.customer,
        displayName: 'Nour Hassan',
        language: 'ar',
        fcmToken: 'tok_abc',
      );

      await expectLater(
        () => repo.updateUserProfile(),
        throwsA(
          isA<ApiFailure>().having((e) => e.errorCode, 'code', 'invalid_input'),
        ),
      );

      final langOnly = await repo.updateUserProfile(language: 'en');
      expect(langOnly.displayName, 'Nour Hassan');
      expect(langOnly.language, 'en');
      expect(langOnly.hasFcmToken, isTrue);

      final cleared = await repo.updateUserProfile(
        displayName: 'Nour Ali',
        fcmToken: const ProfileFieldSet(null),
      );
      expect(cleared.displayName, 'Nour Ali');
      expect(cleared.language, 'en');
      expect(cleared.hasFcmToken, isFalse);
    });

    test('API-02 name and language changes reach the API-22 stream, each '
        'leaving the other fields alone', () async {
      await repo.signInWithGoogle();
      final user = repo.currentUser!;
      await repo.registerUser(
        role: AccountRole.customer,
        displayName: 'Nour Hassan',
        language: 'ar',
        fcmToken: 'tok_abc',
      );
      final events = <UserAccount?>[];
      final sub = repo
          .watchUserProfile(user.uid)
          .listen((snapshot) => events.add(snapshot.data));
      addTearDown(sub.cancel);
      await pumpEventQueue();

      await repo.updateUserProfile(displayName: '  Nour Ali ');
      await pumpEventQueue();
      expect(events.last!.displayName, 'Nour Ali');
      expect(events.last!.language, 'ar');
      expect(events.last!.role, AccountRole.customer);
      expect(events.last!.hasFcmToken, isTrue);

      await repo.updateUserProfile(language: 'en');
      await pumpEventQueue();
      expect(events.last!.displayName, 'Nour Ali');
      expect(events.last!.language, 'en');
      expect(events.last!.role, AccountRole.customer);
      expect(events.last!.hasFcmToken, isTrue);
    });

    test(
      'API-02 refuses an unsupported language and changes nothing',
      () async {
        await repo.signInWithGoogle();
        final user = repo.currentUser!;
        await repo.registerUser(
          role: AccountRole.customer,
          displayName: 'Nour Hassan',
          language: 'ar',
        );

        await expectLater(
          () => repo.updateUserProfile(displayName: 'Nour Ali', language: 'fr'),
          throwsA(
            isA<ApiFailure>()
                .having((e) => e.errorCode, 'code', 'invalid_input')
                .having((e) => e.params['field'], 'field', 'language'),
          ),
        );
        final kept = await repo.watchUserProfile(user.uid).first;
        expect(kept.data!.language, 'ar');
        expect(kept.data!.displayName, 'Nour Hassan');
      },
    );

    for (final (description, name, saved) in [
      ('1 character', 'N', null),
      ('1 character padded to 3', ' N ', null),
      ('only spaces', '   ', null),
      ('2 characters', 'No', 'No'),
      ('2 characters inside spaces', '  No  ', 'No'),
      ('50 characters', _name50, _name50),
      ('50 characters inside spaces', ' $_name50 ', _name50),
      ('51 characters', '${_name50}x', null),
      ('a control character', 'Nour\u0007Ali', null),
    ]) {
      test('API-01 and API-02 ${saved == null ? 'reject' : 'accept'} a name '
          'of $description', () async {
        final rejected = throwsA(
          isA<ApiFailure>()
              .having((e) => e.errorCode, 'code', 'invalid_input')
              .having((e) => e.params['field'], 'field', 'displayName'),
        );
        final user = await repo.signUpWithEmail(
          email: 'name@example.com',
          password: 'password123',
        );
        Future<RegisterUserResult> register(String displayName) =>
            repo.registerUser(
              role: AccountRole.customer,
              displayName: displayName,
              language: 'ar',
            );

        if (saved == null) {
          await expectLater(() => register(name), rejected);
          expect((await repo.watchUserProfile(user.uid).first).data, isNull);
          await register('Nour Hassan');
          await expectLater(
            () => repo.updateUserProfile(displayName: name),
            rejected,
          );
          final kept = await repo.watchUserProfile(user.uid).first;
          expect(kept.data!.displayName, 'Nour Hassan');
        } else {
          expect((await register(name)).user.displayName, saved);
          await repo.updateUserProfile(displayName: 'Nour Hassan');
          final updated = await repo.updateUserProfile(displayName: name);
          expect(updated.displayName, saved);
        }
      });
    }

    test('API-22 watchUserProfile streams live updates and denies reading another user', () async {
      await repo.signInWithGoogle();
      final user = repo.currentUser!;
      final events = <UserAccount?>[];
      final sub = repo
          .watchUserProfile(user.uid)
          .listen((snapshot) => events.add(snapshot.data));
      addTearDown(sub.cancel);

      await pumpEventQueue();
      expect(events.last, isNull);

      await repo.registerUser(
        role: AccountRole.serviceProvider,
        displayName: 'Mona Ali',
        language: 'en',
      );
      await pumpEventQueue();
      expect(events.last?.role, AccountRole.serviceProvider);
      expect(events.last?.orgId, isNull);

      await target.updateMembership(
        user.uid,
        orgId: 'org_1',
        memberRole: MemberRole.staff,
        assignedQueueIds: const ['q_reception'],
      );
      await pumpEventQueue();
      expect(events.last?.orgId, 'org_1');
      expect(events.last?.memberRole, MemberRole.staff);
      expect(events.last?.assignedQueueIds, ['q_reception']);

      await expectLater(
        repo.watchUserProfile('other_uid').first,
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'code',
            'forbidden_role',
          ),
        ),
      );
    });

    test('API-03 deleteAccount enforces DELETE phrase, 300s reauth window, org guard, and erases account', () async {
      final user = await repo.signUpWithEmail(
        email: 'admin@example.com',
        password: 'password123',
      );
      await repo.registerUser(
        role: AccountRole.serviceProvider,
        displayName: 'Admin User',
        language: 'en',
      );

      await expectLater(
        () => repo.deleteAccount(confirmPhrase: 'delete'),
        throwsA(
          isA<ApiFailure>().having((e) => e.errorCode, 'code', 'invalid_input'),
        ),
      );

      await target.updateMembership(
        user.uid,
        orgId: 'org_1',
        memberRole: MemberRole.admin,
      );
      await expectLater(
        () => repo.deleteAccount(confirmPhrase: 'DELETE'),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'code',
            'org_must_be_deleted',
          ),
        ),
      );

      await target.updateMembership(user.uid, orgId: null, memberRole: null);
      await target.advanceClock(
        const Duration(seconds: 300, milliseconds: 500),
      );

      await expectLater(
        () => repo.deleteAccount(confirmPhrase: 'DELETE'),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'code',
            'reauth_required',
          ),
        ),
      );

      await expectLater(
        () => repo.reauthenticateWithGoogle(),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'code',
            'unauthenticated',
          ),
        ),
      );

      await repo.reauthenticateWithPassword(password: 'password123');
      final deleted = await repo.deleteAccount(confirmPhrase: 'DELETE');
      expect(deleted.deleted, isTrue);
      expect(repo.currentUser, isNull);
    });

    test(
      'reauthenticateWithGoogle refreshes auth window after expiry',
      () async {
        await repo.signInWithGoogle();
        await repo.registerUser(
          role: AccountRole.customer,
          displayName: 'Customer User',
          language: 'en',
        );
        await target.advanceClock(const Duration(minutes: 10));

        await expectLater(
          () => repo.deleteAccount(confirmPhrase: 'DELETE'),
          throwsA(
            isA<ApiFailure>().having(
              (e) => e.errorCode,
              'code',
              'reauth_required',
            ),
          ),
        );

        await repo.reauthenticateWithGoogle();
        final deleted = await repo.deleteAccount(confirmPhrase: 'DELETE');
        expect(deleted.deleted, isTrue);
      },
    );

    test('watchAuthState preserves an auth change triggered during the initial event', () async {
      final events = <AuthUser?>[];
      var triggered = false;
      final sub = repo.watchAuthState().listen((user) {
        events.add(user);
        if (!triggered) {
          triggered = true;
          repo.signInWithGoogle();
        }
      });
      addTearDown(sub.cancel);

      await pumpEventQueue();
      expect(events.first, isNull);
      expect(events.last?.uid, isNotNull);
      expect(events.length, greaterThanOrEqualTo(2));
    });

    test('unauthenticated mutations throw unauthenticated', () async {
      await expectLater(
        () => repo.registerUser(
          role: AccountRole.customer,
          displayName: 'Guest',
          language: 'en',
        ),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'code',
            'unauthenticated',
          ),
        ),
      );
      await expectLater(
        () => repo.updateUserProfile(displayName: 'Guest'),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'code',
            'unauthenticated',
          ),
        ),
      );
      await expectLater(
        () => repo.deleteAccount(confirmPhrase: 'DELETE'),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'code',
            'unauthenticated',
          ),
        ),
      );
    });
  });
}

/// Exactly 50 characters.
const _name50 = 'Nour Hassan Nour Hassan Nour Hassan Nour Hassan No';
