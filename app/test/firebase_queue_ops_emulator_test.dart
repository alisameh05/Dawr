@Timeout(Duration(minutes: 6))
library;

import 'dart:async';

import 'package:dawr/core/domain/cairo_time.dart';
import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/auth/data/firebase_auth_repository.dart';
import 'package:dawr/features/auth/domain/auth_models.dart';
import 'package:dawr/features/organization/data/firebase_organization_repository.dart';
import 'package:dawr/features/queue_ops/data/firebase_queue_ops_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/emulator_auth_target.dart';
import 'support/emulator_organization_target.dart';
import 'support/emulator_queue_ops_target.dart';
import 'support/provider_fixture.dart';
import 'support/queue_ops_repository_contract.dart';

const _runEmulatorTests = bool.fromEnvironment('DAWR_RUN_EMULATOR_TESTS');

/// Exercises [FirebaseQueueOpsRepository] and `QR-19` / `QR-23` query shapes
/// against the local Firebase Emulator Suite (Auth `9099`, Firestore `8080`
/// with live Access Rules and all 16 composite indexes, Functions `5001` in
/// `europe-west3`).
///
/// The production [FirestoreQueueOpsReadGateway] uses the Android
/// `FirebaseFirestore` SDK (`includeMetadataChanges: true`), which cannot run
/// on the host Dart VM; real SDK listener verification belongs to the Android
/// integration test before the production provider swap (#169).
///
/// Run via:
/// `npx firebase-tools emulators:exec --config firebase.json --project demo-dawr --only auth,firestore,functions "flutter test --dart-define=DAWR_RUN_EMULATOR_TESTS=true test/firebase_queue_ops_emulator_test.dart"`
void main() {
  test('emulator clock helper ignores Cairo midnight crossing outside the midnight test', () {
    // 2026-12-30 18:00 UTC == 20:00 Africa/Cairo (UTC+2 in winter).
    final startUtc = DateTime.utc(2026, 12, 30, 18, 0);
    final lastDate = CairoTime.dateString(startUtc);
    // After 7 minutes (3 x 2m + 1m) + 3h59m = 4h06m, virtual time is 00:06 Cairo.
    final after3h59m = startUtc.add(const Duration(hours: 4, minutes: 6));
    final crossedDate = CairoTime.dateString(after3h59m);
    expect(crossedDate, isNot(lastDate));

    // Outside the midnight test, 3h59m must NOT trigger midnight reset.
    expect(
      decideEmulatorMaintenanceAction(
        midnightSweepEnabled: false,
        currentCairoDate: crossedDate,
        lastVirtualCairoDate: lastDate,
        realNow: startUtc,
        hasDueStuckServing: false,
      ),
      EmulatorMaintenanceAction.none,
    );
    // One minute later (4h due on real clock), stuck-serving runs normally.
    expect(
      decideEmulatorMaintenanceAction(
        midnightSweepEnabled: false,
        currentCairoDate: crossedDate,
        lastVirtualCairoDate: lastDate,
        realNow: startUtc,
        hasDueStuckServing: true,
      ),
      EmulatorMaintenanceAction.stuckServingOnRealClock,
    );
    // Inside the midnight test, crossing the Cairo date runs midnight sweep.
    expect(
      decideEmulatorMaintenanceAction(
        midnightSweepEnabled: true,
        currentCairoDate: crossedDate,
        lastVirtualCairoDate: lastDate,
        realNow: startUtc,
        hasDueStuckServing: false,
      ),
      EmulatorMaintenanceAction.midnightOnVirtualClock,
    );
    // Re-advancing inside Cairo hour 00 after reset runs idempotency check.
    expect(
      decideEmulatorMaintenanceAction(
        midnightSweepEnabled: true,
        currentCairoDate: crossedDate,
        lastVirtualCairoDate: crossedDate,
        realNow: startUtc,
        hasDueStuckServing: false,
      ),
      EmulatorMaintenanceAction.midnightIdempotencyOnVirtualClock,
    );
  });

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

  var midnightSweepEnabled = false;
  defineQueueOpsRepositoryContract(
    name: 'Firebase Emulator',
    createFixture: () => createEmulatorQueueOpsFixture(
      smtp: smtp,
      midnightSweepEnabled: () => midnightSweepEnabled,
    ),
    deniesForeignSessionRead: true,
    onMidnightSweepChanged: (enabled) => midnightSweepEnabled = enabled,
  );

  group('Emulator-specific QueueOps integration checks', () {
    late EmulatorQueueOpsAdminHelper adminHelper;
    final clients = <EmulatorSessionClient>[];
    final authRepos = <FirebaseAuthRepository>[];

    setUp(() async {
      adminHelper = EmulatorQueueOpsAdminHelper();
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
        EmulatorSessionClient client,
        FirebaseOrganizationRepository org,
        FirebaseQueueOpsRepository queueOps,
        EmulatorQueueOpsReadGateway reads,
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
      await adminHelper.orgAdmin.base.verifyEmail(email);
      await authRepo.refreshCurrentUser();
      await authRepo.registerUser(
        role: AccountRole.serviceProvider,
        displayName: 'Provider',
        language: 'en',
      );
      final callable = client.createCallableClient();
      final org = FirebaseOrganizationRepository.fromGateways(
        reads: EmulatorOrganizationReadGateway(client),
        callableClient: callable,
        currentUid: () => authRepo.currentUser?.uid,
      );
      final reads = EmulatorQueueOpsReadGateway(client);
      final queueOps = FirebaseQueueOpsRepository.fromGateways(
        reads: reads,
        callableClient: callable,
        currentUid: () => authRepo.currentUser?.uid,
      );
      return (
        uid: authRepo.currentUser!.uid,
        client: client,
        org: org,
        queueOps: queueOps,
        reads: reads,
      );
    }

    test('QR-23 denies Staff reading a foreign session, allows Admin empty result, and tears down revoked Staff stream', () async {
      final owner = await signUpProvider('qops-owner@dawr.test');
      final staff = await signUpProvider('qops-staff@dawr.test');
      final org = await owner.org.createOrganization(
        requestId: requestId(700),
        nameEn: 'Ops Clinic',
        category: OrganizationCategory.clinic,
      );
      final q = await owner.org.createQueue(
        requestId: requestId(701),
        orgId: org.orgId,
        nameEn: 'Desk A',
        prefix: 'A',
      );
      final opened = await owner.queueOps.transitionQueueStatus(
        orgId: org.orgId,
        queueId: q.queueId,
        action: QueueTransitionAction.open,
      );
      final invite = await owner.org.createStaffInvite(
        requestId: requestId(702),
        orgId: org.orgId,
        assignedQueueIds: [q.queueId],
      );
      await staff.org.redeemStaffInvite(invite.invite.inviteCode);
      final ticket = await staff.queueOps.addWalkInTicket(
        requestId: requestId(703),
        orgId: org.orgId,
        queueId: q.queueId,
        walkInLabel: 'Walk-in One',
      );

      // Admin querying another sessionId sees empty result.
      final adminForeign = await owner.queueOps
          .watchActiveSessionTickets(
            orgId: org.orgId,
            queueId: q.queueId,
            sessionId: 'ses_other',
            statuses: allowedDeskTicketStatuses,
          )
          .first;
      expect(adminForeign.data, isEmpty);

      // Staff querying a non-active sessionId is denied by Access Rules.
      await expectStreamFailure(
        staff.queueOps.watchActiveSessionTickets(
          orgId: org.orgId,
          queueId: q.queueId,
          sessionId: 'ses_other',
          statuses: allowedDeskTicketStatuses,
        ),
        'forbidden_org_access',
      );

      // Staff watching the active session uses the exact QR-23 query shape.
      final errors = <Object>[];
      final done = Completer<void>();
      final seen = <List<String>>[];
      final sub = staff.queueOps
          .watchActiveSessionTickets(
            orgId: org.orgId,
            queueId: q.queueId,
            sessionId: opened.sessionId!,
            statuses: allowedDeskTicketStatuses,
          )
          .listen(
            (snapshot) =>
                seen.add(snapshot.data.map((t) => t.ticketId).toList()),
            onError: errors.add,
            onDone: () {
              if (!done.isCompleted) done.complete();
            },
          );
      addTearDown(sub.cancel);

      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(seen.first, [ticket.ticketId]);
      final observed = staff.reads.observedTicketQueries.last;
      expect(observed.orgId, org.orgId);
      expect(observed.queueId, q.queueId);
      expect(observed.sessionId, opened.sessionId!);
      expect(observed.statuses, ['called', 'missed', 'serving', 'waiting']);

      // Revoking Staff immediately tears down the open API-27 stream.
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

    test('concurrent callNext and startServing/skip emit canonical race rejections', () async {
      final owner = await signUpProvider('race-owner@dawr.test');
      final org = await owner.org.createOrganization(
        requestId: requestId(800),
        nameEn: 'Race Clinic',
        category: OrganizationCategory.clinic,
      );
      final q = await owner.org.createQueue(
        requestId: requestId(801),
        orgId: org.orgId,
        nameEn: 'Desk A',
        prefix: 'A',
      );
      await owner.queueOps.transitionQueueStatus(
        orgId: org.orgId,
        queueId: q.queueId,
        action: QueueTransitionAction.open,
      );
      final first = await owner.queueOps.addWalkInTicket(
        requestId: requestId(802),
        orgId: org.orgId,
        queueId: q.queueId,
      );
      await owner.queueOps.addWalkInTicket(
        requestId: requestId(803),
        orgId: org.orgId,
        queueId: q.queueId,
      );

      // Two distinct concurrent callNext requests: exactly one succeeds.
      final callResults = await Future.wait([
        owner.queueOps
            .advanceTicket(
              orgId: org.orgId,
              queueId: q.queueId,
              action: AdvanceAction.callNext,
              requestId: requestId(804),
            )
            .then<Object>((v) => v, onError: (Object e) => e),
        owner.queueOps
            .advanceTicket(
              orgId: org.orgId,
              queueId: q.queueId,
              action: AdvanceAction.callNext,
              requestId: requestId(805),
            )
            .then<Object>((v) => v, onError: (Object e) => e),
      ]);
      expect(callResults.whereType<AdvanceTicketResult>(), hasLength(1));
      final callError = callResults.whereType<ApiFailure>().single;
      expect(
        callError.errorCode,
        anyOf('active_slot_occupied', 'conflict_retry'),
      );

      // Concurrent startServing + skip on the same called ticket: exactly one succeeds.
      final deskRace = await Future.wait([
        owner.queueOps
            .advanceTicket(
              orgId: org.orgId,
              queueId: q.queueId,
              action: AdvanceAction.startServing,
              ticketId: first.ticketId,
            )
            .then<Object>((v) => v, onError: (Object e) => e),
        owner.queueOps
            .advanceTicket(
              orgId: org.orgId,
              queueId: q.queueId,
              action: AdvanceAction.skip,
              ticketId: first.ticketId,
            )
            .then<Object>((v) => v, onError: (Object e) => e),
      ]);
      expect(deskRace.whereType<AdvanceTicketResult>(), hasLength(1));
      final deskError = deskRace.whereType<ApiFailure>().single;
      expect(
        deskError.errorCode,
        anyOf('invalid_ticket_state', 'conflict_retry'),
      );
    });
  });
}
