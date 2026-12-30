@Timeout(Duration(minutes: 4))
library;

import 'dart:async';

import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/auth/data/firebase_auth_repository.dart';
import 'package:dawr/features/auth/domain/auth_models.dart';
import 'package:dawr/features/organization/data/firebase_organization_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/emulator_auth_target.dart';
import 'support/emulator_organization_target.dart';
import 'support/organization_repository_contract.dart';
import 'support/provider_fixture.dart';

const _runEmulatorTests = bool.fromEnvironment('DAWR_RUN_EMULATOR_TESTS');

/// Exercises [FirebaseOrganizationRepository] and equivalent
/// `QR-03`/`QR-06`/`QR-08`/`QR-13`–`QR-15` query shapes via a REST-polling
/// gateway ([EmulatorOrganizationReadGateway]) against the local Firebase
/// Emulator Suite (Auth `9099`, Firestore `8080` with live Access Rules and all
/// 16 composite indexes, Functions `5001` in `europe-west3`).
///
/// The production [FirestoreOrganizationReadGateway] uses the Android
/// `FirebaseFirestore` SDK (`includeMetadataChanges: true`), which cannot run
/// on the host Dart VM; real SDK listener verification belongs to the Android
/// integration test before the production provider swap (#169).
///
/// Run via:
/// `npx firebase-tools emulators:exec --config firebase.json --project demo-dawr --only auth,firestore,functions "flutter test --dart-define=DAWR_RUN_EMULATOR_TESTS=true test/firebase_organization_emulator_test.dart"`
void main() {
  if (!_runEmulatorTests) {
    test(
      'skipped without DAWR_RUN_EMULATOR_TESTS=true',
      () {},
      skip: 'Run inside firebase emulators:exec with DAWR_RUN_EMULATOR_TESTS=true',
    );
    return;
  }

  late EmulatorMockSmtpServer smtp;

  setUpAll(() async {
    smtp = await EmulatorMockSmtpServer.start();
  });

  tearDownAll(() async {
    await smtp.close();
  });

  defineOrganizationRepositoryContract(
    name: 'Firebase Emulator',
    createFixture: () => createEmulatorProviderFixture(smtp: smtp),
  );

  group('Emulator-specific Organization integration checks', () {
    late EmulatorOrgAdminHelper adminHelper;
    final clients = <EmulatorSessionClient>[];
    final authRepos = <FirebaseAuthRepository>[];

    setUp(() async {
      adminHelper = EmulatorOrgAdminHelper();
      await adminHelper.resetAll();
      smtp.delivers = true;
      smtp.messageCount = 0;
    });

    tearDown(() async {
      for (final repo in authRepos) {
        await repo.dispose();
      }
      authRepos.clear();
      for (final client in clients) {
        await client.dispose();
      }
      clients.clear();
      adminHelper.dispose();
    });

    Future<
      ({
        String uid,
        FirebaseOrganizationRepository org,
        EmulatorOrganizationReadGateway reads,
      })
    >
    signUpProvider(String email) async {
      final client = EmulatorSessionClient();
      final authRepo = FirebaseAuthRepository.fromGateways(
        auth: client,
        profiles: client.createProfileGateway(),
        callableClient: client.createCallableClient(),
        googleSignIn: EmulatorGoogleSignInAdapter(),
      );
      clients.add(client);
      authRepos.add(authRepo);
      await authRepo.signUpWithEmail(email: email, password: 'Password123!');
      await authRepo.sendEmailVerification();
      await adminHelper.base.verifyEmail(email);
      await authRepo.refreshCurrentUser();
      await authRepo.registerUser(
        role: AccountRole.serviceProvider,
        displayName: 'Provider',
        language: 'en',
      );
      final reads = EmulatorOrganizationReadGateway(client);
      final org = FirebaseOrganizationRepository.fromGateways(
        reads: reads,
        callableClient: client.createCallableClient(),
        currentUid: () => authRepo.currentUser?.uid,
      );
      return (uid: authRepo.currentUser!.uid, org: org, reads: reads);
    }

    test('live Staff unassignment and removal tear down open API-25 stream immediately', () async {
      final owner = await signUpProvider('rev-owner@dawr.test');
      final staff = await signUpProvider('rev-staff@dawr.test');

      final org = await owner.org.createOrganization(
        requestId: requestId(500),
        nameEn: 'Revocation Clinic',
        category: OrganizationCategory.clinic,
      );
      final q1 = await owner.org.createQueue(
        requestId: requestId(501),
        orgId: org.orgId,
        nameEn: 'Desk A',
        prefix: 'A',
      );
      final q2 = await owner.org.createQueue(
        requestId: requestId(502),
        orgId: org.orgId,
        nameEn: 'Desk B',
        prefix: 'B',
      );
      final invite = await owner.org.createStaffInvite(
        requestId: requestId(503),
        orgId: org.orgId,
        assignedQueueIds: [q1.queueId],
      );
      await staff.org.redeemStaffInvite(invite.invite.inviteCode);

      final seenQueueIds = <List<String>>[];
      final errors = <Object>[];
      final done = Completer<void>();
      final sub = staff.org
          .watchOrganizationAndQueues(org.orgId, includeArchived: true)
          .listen(
            (snapshot) {
              expect(snapshot.isFromCache, isFalse);
              expect(snapshot.serverAttempted, isTrue);
              seenQueueIds.add(
                snapshot.data.queues.map((q) => q.queueId).toList(),
              );
            },
            onError: errors.add,
            onDone: () {
              if (!done.isCompleted) done.complete();
            },
          );
      addTearDown(sub.cancel);

      // Wait for initial Staff emission and verify exact QR-15 query was used.
      await Future<void>.delayed(const Duration(milliseconds: 350));
      expect(seenQueueIds.first, [q1.queueId]);
      expect(
        staff.reads.observedQueries.single,
        StaffAssignedQueuesQuery(org.orgId, staffUid: staff.uid),
      );

      // Reassign Staff to Desk B -> live stream switches immediately.
      await owner.org.assignStaffQueues(
        orgId: org.orgId,
        staffUid: staff.uid,
        assignedQueueIds: [q2.queueId],
      );
      await Future<void>.delayed(const Duration(milliseconds: 350));
      expect(seenQueueIds.last, [q2.queueId]);

      // Remove Staff -> open API-25 stream emits forbidden_org_access and closes.
      await owner.org.removeStaffMember(orgId: org.orgId, staffUid: staff.uid);
      await done.future.timeout(const Duration(seconds: 5));
      expect(
        errors.single,
        isA<ApiFailure>().having(
          (e) => e.errorCode,
          'errorCode',
          'forbidden_org_access',
        ),
      );
    });

    test('API-07 delivers once via SMTP, falls back emailSent: false, and replays safely', () async {
      final owner = await signUpProvider('invite-owner@dawr.test');
      final org = await owner.org.createOrganization(
        requestId: requestId(600),
        nameEn: 'Mail Clinic',
        category: OrganizationCategory.clinic,
      );
      final q = await owner.org.createQueue(
        requestId: requestId(601),
        orgId: org.orgId,
        nameEn: 'Reception',
      );

      final first = await owner.org.createStaffInvite(
        requestId: requestId(602),
        orgId: org.orgId,
        assignedQueueIds: [q.queueId],
        email: 'clerk@dawr.test',
      );
      expect(first.emailSent, isTrue);
      expect(smtp.messageCount, 1);

      // Replay after SMTP goes down still returns emailSent: true with zero extra send.
      smtp.delivers = false;
      final replaySent = await owner.org.createStaffInvite(
        requestId: requestId(602),
        orgId: org.orgId,
        assignedQueueIds: [q.queueId],
        email: 'clerk@dawr.test',
      );
      expect(replaySent.invite.inviteId, first.invite.inviteId);
      expect(replaySent.emailSent, isTrue);
      expect(smtp.messageCount, 1);

      // New invite while SMTP fails returns valid invite with emailSent: false.
      final fallback = await owner.org.createStaffInvite(
        requestId: requestId(603),
        orgId: org.orgId,
        assignedQueueIds: [q.queueId],
        email: 'backup@dawr.test',
      );
      expect(fallback.emailSent, isFalse);
      expect(fallback.invite.status, StaffInviteStatus.pending);
      expect(smtp.messageCount, 2);

      // Replay after SMTP recovers still preserves emailSent: false and sends nothing.
      smtp.delivers = true;
      final replayFallback = await owner.org.createStaffInvite(
        requestId: requestId(603),
        orgId: org.orgId,
        assignedQueueIds: [q.queueId],
        email: 'backup@dawr.test',
      );
      expect(replayFallback.invite.inviteId, fallback.invite.inviteId);
      expect(replayFallback.emailSent, isFalse);
      expect(smtp.messageCount, 2);
    });
  });
}
