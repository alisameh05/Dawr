@Timeout(Duration(minutes: 2))
library;

import 'package:dawr/features/auth/data/firebase_auth_repository.dart';
import 'package:dawr/features/auth/domain/auth_models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/emulator_auth_target.dart';
import 'support/provider_fixture.dart';

const _runEmulatorTests = bool.fromEnvironment('DAWR_RUN_EMULATOR_TESTS');

/// Exercises the production [FirebaseAuthRepository], [DawrCallableClient],
/// error mapper, and wire decoder against the local Firebase Emulator Suite
/// (Auth `9099`, Firestore `8080` with live Access Rules, Functions `5001` in
/// `europe-west3`).
///
/// Run via:
/// `firebase emulators:exec --config firebase.json --project demo-dawr --only auth,firestore,functions "flutter test --dart-define=DAWR_RUN_EMULATOR_TESTS=true test/firebase_auth_emulator_test.dart"`
void main() {
  if (!_runEmulatorTests) {
    test(
      'skipped without DAWR_RUN_EMULATOR_TESTS=true',
      () {},
      skip: 'Run inside firebase emulators:exec with DAWR_RUN_EMULATOR_TESTS=true',
    );
    return;
  }

  late EmulatorAdminHelper admin;
  final clients = <EmulatorSessionClient>[];
  final repos = <FirebaseAuthRepository>[];
  var nextRequest = 9000;

  String freshRequest() => requestId(nextRequest++);

  ({
    EmulatorSessionClient client,
    EmulatorGoogleSignInAdapter google,
    FirebaseAuthRepository repo,
  })
  createActor() {
    final client = EmulatorSessionClient();
    final google = EmulatorGoogleSignInAdapter();
    final repo = FirebaseAuthRepository.fromGateways(
      auth: client,
      profiles: client.createProfileGateway(),
      callableClient: client.createCallableClient(),
      googleSignIn: google,
    );
    clients.add(client);
    repos.add(repo);
    return (client: client, google: google, repo: repo);
  }

  setUp(() async {
    admin = EmulatorAdminHelper();
    await admin.resetAll();
  });

  tearDown(() async {
    for (final repo in repos) {
      await repo.dispose();
    }
    repos.clear();
    for (final client in clients) {
      await client.dispose();
    }
    clients.clear();
    admin.dispose();
  });

  group('FirebaseAuthRepository against local Emulator Suite', () {
    test('email sign-up, API-01 getIdToken(true) role claim refresh, API-02, API-22 live rules, sign-out', () async {
      final actor = createActor();
      final user = await actor.repo.signUpWithEmail(
        email: 'nour@example.com',
        password: 'password123',
      );
      expect(user.email, 'nour@example.com');
      expect(user.hasPasswordProvider, isTrue);

      // Registering sets custom claim `role` and must refresh ID token immediately.
      final registered = await actor.repo.registerUser(
        role: AccountRole.customer,
        displayName: '  Nour Hassan  ',
        language: 'ar',
        fcmToken: 'tok_initial_123',
      );
      expect(registered.requiresTokenRefresh, isTrue);
      expect(actor.client.forceRefreshCount, 1);
      expect(decodeJwtPayload(actor.client.idToken!)['role'], 'customer');
      expect(registered.user.displayName, 'Nour Hassan');
      expect(registered.user.hasFcmToken, isTrue);

      // Idempotent repeat returns requiresTokenRefresh: false and skips refresh.
      final repeat = await actor.repo.registerUser(
        role: AccountRole.customer,
        displayName: 'Ignored Name',
        language: 'en',
      );
      expect(repeat.requiresTokenRefresh, isFalse);
      expect(actor.client.forceRefreshCount, 1);
      expect(repeat.user.displayName, 'Nour Hassan');

      // Role immutability enforced server-side.
      await expectApiFailure(
        () => actor.repo.registerUser(
          role: AccountRole.serviceProvider,
          displayName: 'Nour Hassan',
          language: 'ar',
        ),
        'role_immutable',
      );

      // API-02 omitted-vs-null patch semantics propagate to API-22 live snapshot.
      final profile = await actor.repo.watchUserProfile(user.uid).first;
      expect(profile.isFromCache, isFalse);
      expect(profile.serverAttempted, isTrue);
      expect(profile.data?.displayName, 'Nour Hassan');

      final updated = await actor.repo.updateUserProfile(language: 'en');
      expect(updated.language, 'en');
      expect(updated.hasFcmToken, isTrue);

      // Firestore Access Rules deny reading another user's profile directly.
      await expectApiFailure(
        () => actor.client.getFirestoreDoc(
          'users/other_uid',
          userProfileScope: true,
        ),
        'forbidden_role',
      );

      // Sign-out clears fcmToken best-effort via API-02 and ends local session.
      await actor.repo.signOut();
      expect(actor.repo.currentUser, isNull);

      // Re-signing in confirms fcmToken was cleared on sign-out.
      await actor.repo.signInWithEmail(
        email: 'nour@example.com',
        password: 'password123',
      );
      final afterRelogin = await actor.repo.watchUserProfile(user.uid).first;
      expect(afterRelogin.data?.hasFcmToken, isFalse);
    });

    test('password reset preserves enumeration protection and verification refresh keeps lastAuthAt', () async {
      final actor = createActor();
      final created = await actor.repo.signUpWithEmail(
        email: 'provider@example.com',
        password: 'password123',
      );
      await actor.repo.sendEmailVerification();
      expect(actor.repo.currentUser!.emailVerified, isFalse);

      // Wait over 1s so a re-auth would yield a distinct auth_time second.
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      await admin.verifyEmail('provider@example.com');
      final refreshed = await actor.repo.refreshCurrentUser();
      expect(refreshed.emailVerified, isTrue);
      expect(refreshed.lastAuthAt, created.lastAuthAt);
      expect(decodeJwtPayload(actor.client.idToken!)['email_verified'], isTrue);

      await actor.repo.signOut();
      // Enumeration protection: known and unknown emails complete identically.
      await actor.repo.sendPasswordResetEmail('provider@example.com');
      await actor.repo.sendPasswordResetEmail('nobody@example.com');
    });

    test('API-03 deleteAccount cancels Waiting/Called turns, anonymizes Serving/history, and deletes Auth user', () async {
      final venueAdmin = createActor();
      final customer = createActor();

      // Set up verified Admin + Organization + 2 open Queues.
      await venueAdmin.repo.signUpWithEmail(
        email: 'admin@example.com',
        password: 'password123',
      );
      await venueAdmin.repo.sendEmailVerification();
      await admin.verifyEmail('admin@example.com');
      await venueAdmin.repo.refreshCurrentUser();
      await venueAdmin.repo.registerUser(
        role: AccountRole.serviceProvider,
        displayName: 'Admin One',
        language: 'en',
      );
      final orgResp = await venueAdmin.client.createCallableClient().call(
        'createOrganization',
        data: const {'nameEn': 'Nile Clinic', 'category': 'clinic'},
        requestId: freshRequest(),
      );
      final orgId = (orgResp['organization']! as Map)['orgId']! as String;

      // Admin cannot delete account while Organization exists.
      await expectApiFailure(
        () => venueAdmin.repo.deleteAccount(confirmPhrase: 'DELETE'),
        'org_must_be_deleted',
      );

      Future<Map<String, Object?>> openQueue(String name, String prefix) async {
        final qResp = await venueAdmin.client.createCallableClient().call(
          'createQueue',
          data: {'orgId': orgId, 'nameEn': name, 'prefix': prefix},
          requestId: freshRequest(),
        );
        final queue = (qResp['queue']! as Map).cast<String, Object?>();
        await venueAdmin.client.createCallableClient().call(
          'transitionQueueStatus',
          data: {'orgId': orgId, 'queueId': queue['queueId'], 'action': 'open'},
        );
        return queue;
      }

      final waitingQueue = await openQueue('Window A', 'A');
      final servingQueue = await openQueue('Window B', 'B');

      // Customer signs in with Google, registers, joins both Queues.
      customer.google.nextAttempt = EmulatorGoogleSignInAdapter.tokensFor(
        sub: 'sub-cust-1',
        email: 'cust@example.com',
        name: 'Nour Hassan',
      );
      expect(
        await customer.repo.signInWithGoogle(),
        GoogleSignInOutcome.signedIn,
      );
      final oldUid = customer.repo.currentUser!.uid;
      await customer.repo.registerUser(
        role: AccountRole.customer,
        displayName: 'Nour Hassan',
        language: 'en',
      );
      final waitingJoin = await customer.client.createCallableClient().call(
        'joinQueue',
        data: {'codeOrUrl': waitingQueue['fallbackCode']},
      );
      final waitingTicketId =
          (waitingJoin['ticket']! as Map)['ticketId']! as String;

      final servingJoin = await customer.client.createCallableClient().call(
        'joinQueue',
        data: {'codeOrUrl': servingQueue['fallbackCode']},
      );
      final servingTicketId =
          (servingJoin['ticket']! as Map)['ticketId']! as String;

      await venueAdmin.client.createCallableClient().call(
        'advanceTicket',
        data: {
          'orgId': orgId,
          'queueId': servingQueue['queueId'],
          'action': 'callNext',
        },
        requestId: freshRequest(),
      );
      await venueAdmin.client.createCallableClient().call(
        'advanceTicket',
        data: {
          'orgId': orgId,
          'queueId': servingQueue['queueId'],
          'action': 'startServing',
          'ticketId': servingTicketId,
        },
      );

      // Confirmation phrase must be exact "DELETE".
      await expectApiFailure(
        () => customer.repo.deleteAccount(confirmPhrase: 'delete'),
        'invalid_input',
      );

      // Delete Customer account via API-03.
      final deleted = await customer.repo.deleteAccount(
        confirmPhrase: 'DELETE',
      );
      expect(deleted.deleted, isTrue);
      expect(deleted.canceledTicketIds, [waitingTicketId]);
      expect(customer.repo.currentUser, isNull);

      // Serving ticket stays active and anonymized.
      final servedDoc = await venueAdmin.client.getFirestoreDoc(
        'tickets/$servingTicketId',
      );
      expect(servedDoc?['status'], 'serving');
      expect(servedDoc?['displayLabel'], 'Deleted User');
      expect(servedDoc?['customerUid'], isNull);

      // Waiting projection is cleared.
      final waitingProj = await venueAdmin.client.getFirestoreDoc(
        'publicQueueProjections/${waitingQueue['queueId']}',
      );
      expect(waitingProj?['waitingTicketIds'], isEmpty);

      // Re-signing in with the same Google identity produces a fresh UID with no profile.
      expect(
        await customer.repo.signInWithGoogle(),
        GoogleSignInOutcome.signedIn,
      );
      expect(customer.repo.currentUser!.uid, isNot(oldUid));
      final freshProfile = await customer.repo
          .watchUserProfile(customer.repo.currentUser!.uid)
          .first;
      expect(freshProfile.data, isNull);
    });

    test('API-03 deleteAccount detaches Staff member and revokes access immediately', () async {
      final venueAdmin = createActor();
      final staff = createActor();

      await venueAdmin.repo.signUpWithEmail(
        email: 'owner@example.com',
        password: 'password123',
      );
      await venueAdmin.repo.sendEmailVerification();
      await admin.verifyEmail('owner@example.com');
      await venueAdmin.repo.refreshCurrentUser();
      await venueAdmin.repo.registerUser(
        role: AccountRole.serviceProvider,
        displayName: 'Owner',
        language: 'en',
      );
      final orgResp = await venueAdmin.client.createCallableClient().call(
        'createOrganization',
        data: const {'nameEn': 'Nile Clinic', 'category': 'clinic'},
        requestId: freshRequest(),
      );
      final orgId = (orgResp['organization']! as Map)['orgId']! as String;
      final qResp = await venueAdmin.client.createCallableClient().call(
        'createQueue',
        data: {'orgId': orgId, 'nameEn': 'Desk', 'prefix': 'A'},
        requestId: freshRequest(),
      );
      final queueId = (qResp['queue']! as Map)['queueId']! as String;
      final inviteResp = await venueAdmin.client.createCallableClient().call(
        'createStaffInvite',
        data: {
          'orgId': orgId,
          'assignedQueueIds': [queueId],
        },
        requestId: freshRequest(),
      );
      final inviteCode =
          (inviteResp['invite']! as Map)['inviteCode']! as String;

      await staff.repo.signUpWithEmail(
        email: 'staff@example.com',
        password: 'password123',
      );
      await staff.repo.sendEmailVerification();
      await admin.verifyEmail('staff@example.com');
      await staff.repo.refreshCurrentUser();
      await staff.repo.registerUser(
        role: AccountRole.serviceProvider,
        displayName: 'Staff One',
        language: 'en',
      );
      await staff.client.createCallableClient().call(
        'redeemStaffInvite',
        data: {'inviteCode': inviteCode},
      );

      final deleted = await staff.repo.deleteAccount(confirmPhrase: 'DELETE');
      expect(deleted.deleted, isTrue);
      expect(deleted.canceledTicketIds, isEmpty);
      expect(staff.repo.currentUser, isNull);

      final staffDocs = await venueAdmin.client.queryFirestoreCollection(
        'staffMembers',
        filters: [(field: 'orgId', op: 'EQUAL', value: orgId)],
      );
      expect(staffDocs, isEmpty);
    });

    test('auth state stream deduplicates emissions and enforces contract validations', () async {
      final actor = createActor();
      final states = <AuthUser?>[];
      final sub = actor.repo.watchAuthState().listen(states.add);
      addTearDown(sub.cancel);
      await pumpEventQueue();

      await expectApiFailure(
        () => actor.repo.signUpWithEmail(
          email: 'bad@example.com',
          password: 'short',
        ),
        'invalid_input',
      );
      final created = await actor.repo.signUpWithEmail(
        email: 'dup@example.com',
        password: 'password123',
      );
      await actor.repo.signOut();
      await expectApiFailure(
        () => actor.repo.signUpWithEmail(
          email: 'dup@example.com',
          password: 'password123',
        ),
        'invalid_input',
      );
      await expectApiFailure(
        () => actor.repo.signInWithEmail(
          email: 'dup@example.com',
          password: 'wrong-password',
        ),
        'unauthenticated',
      );
      final signedIn = await actor.repo.signInWithEmail(
        email: 'dup@example.com',
        password: 'password123',
      );
      await pumpEventQueue();

      expect(states.where((u) => u?.uid == created.uid), hasLength(2));
      expect(states.last?.uid, signedIn.uid);

      // API-01 displayName & API-02 language validations.
      await expectApiFailure(
        () => actor.repo.registerUser(
          role: AccountRole.customer,
          displayName: ' N ',
          language: 'en',
        ),
        'invalid_input',
      );
      await actor.repo.registerUser(
        role: AccountRole.customer,
        displayName: 'Nour Hassan',
        language: 'ar',
      );
      await expectApiFailure(
        () => actor.repo.updateUserProfile(language: 'fr'),
        'invalid_input',
      );

      await actor.repo.signOut();
      // Invalid reset email is rejected; unauthenticated mutations fail cleanly.
      await expectApiFailure(
        () => actor.repo.sendPasswordResetEmail('not-an-email'),
        'invalid_input',
      );
      await expectApiFailure(
        () => actor.repo.registerUser(
          role: AccountRole.customer,
          displayName: 'Guest',
          language: 'en',
        ),
        'unauthenticated',
      );
      await expectApiFailure(
        () => actor.repo.deleteAccount(confirmPhrase: 'DELETE'),
        'unauthenticated',
      );
    });

    test('unnamed Google account signs in with null displayName and registers cleanly', () async {
      final actor = createActor();
      actor.google.nextAttempt = EmulatorGoogleSignInAdapter.tokensFor(
        sub: 'sub-unnamed',
        email: 'unnamed@example.com',
      );
      expect(await actor.repo.signInWithGoogle(), GoogleSignInOutcome.signedIn);
      expect(actor.repo.currentUser!.displayName, isNull);
      final registered = await actor.repo.registerUser(
        role: AccountRole.customer,
        displayName: 'Nour Hassan',
        language: 'en',
      );
      expect(registered.user.displayName, 'Nour Hassan');
    });
  });
}
