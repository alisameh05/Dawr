import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/provider_fixture.dart';

/// Behavior specific to the in-memory backend: simulated email outcomes,
/// idempotency expiry and adoption of memberships from the Auth fake.
void main() {
  late FixedClock clock;
  late FakeBackend backend;

  CallerIdentity provider(String uid) => CallerIdentity(
    uid: uid,
    role: CallerRole.serviceProvider,
    displayName: uid,
    lastAuthAt: clock.now(),
  );

  CallerIdentity adopt(String uid, {bool admin = true}) {
    backend.registerMembership(
      uid: uid,
      displayName: uid,
      orgId: 'org_university',
      isAdmin: admin,
      assignedQueueIds: const [FakeBackend.primaryQueueId],
    );
    return provider(uid);
  }

  setUp(() {
    clock = FixedClock(DateTime.utc(2026, 12, 20, 12));
    backend = FakeBackend(clock: clock);
    addTearDown(backend.close);
  });

  group('invite email outcomes (API-07, EXT-03)', () {
    Future<(bool, bool)> inviteTwice(InviteEmailOutcome outcome) async {
      final admin = adopt('adm');
      backend.inviteEmail.outcome = outcome;
      final first = backend.createStaffInvite(
        admin,
        requestId: requestId(1),
        orgId: 'org_university',
        assignedQueueIds: const [FakeBackend.primaryQueueId],
        email: 'new.staff@example.com',
      );
      final replay = backend.createStaffInvite(
        admin,
        requestId: requestId(1),
        orgId: 'org_university',
        assignedQueueIds: const [FakeBackend.primaryQueueId],
        email: 'new.staff@example.com',
      );
      expect(replay.invite.inviteId, first.invite.inviteId);
      return (first.emailSent, replay.emailSent);
    }

    test('a confirmed send stays true on replay and sends once', () async {
      expect(await inviteTwice(InviteEmailOutcome.sent), (true, true));
      expect(backend.inviteEmail.attempts, hasLength(1));
      expect(
        backend.inviteEmail.attempts.single.recipient,
        'new.staff@example.com',
      );
    });

    test('SMTP failure and timeout report false without resending', () async {
      expect(await inviteTwice(InviteEmailOutcome.failed), (false, false));
      expect(backend.inviteEmail.attempts, hasLength(1));
    });

    test('an unrecorded send says true once, then false on replay', () async {
      expect(await inviteTwice(InviteEmailOutcome.sentButUnrecorded), (
        true,
        false,
      ));
      expect(backend.inviteEmail.attempts, hasLength(1));
    });
  });

  group('idempotency records (DB-15)', () {
    test('expire after 24 hours so the same id is evaluated afresh', () async {
      final caller = provider('founder');
      final created = backend.createOrganization(
        caller,
        requestId: requestId(1),
        nameEn: 'Founders',
        category: OrganizationCategory.clinic,
      );
      clock.time = clock.time.add(const Duration(hours: 23));
      expect(
        backend
            .createOrganization(
              caller,
              requestId: requestId(1),
              nameEn: 'Founders',
              category: OrganizationCategory.clinic,
            )
            .orgId,
        created.orgId,
      );
      clock.time = clock.time.add(const Duration(hours: 2));
      expect(
        () => backend.createOrganization(
          caller,
          requestId: requestId(1),
          nameEn: 'Founders',
          category: OrganizationCategory.clinic,
        ),
        throwsA(
          isA<ApiFailure>().having(
            (failure) => failure.errorCode,
            'errorCode',
            'already_in_organization',
          ),
        ),
      );
    });

    test('are scoped to the caller', () async {
      final first = backend.createOrganization(
        provider('one'),
        requestId: requestId(1),
        nameEn: 'One',
        category: OrganizationCategory.clinic,
      );
      final second = backend.createOrganization(
        provider('two'),
        requestId: requestId(1),
        nameEn: 'Two',
        category: OrganizationCategory.clinic,
      );
      expect(second.orgId, isNot(first.orgId));
    });
  });

  group('adopting memberships from the Auth fake', () {
    test('an adopted Staff member may operate their assigned Queue', () async {
      final staff = adopt('staff_one', admin: false);
      final transition = backend.transitionQueueStatus(
        staff,
        orgId: 'org_university',
        queueId: FakeBackend.primaryQueueId,
        action: QueueTransitionAction.pause,
      );
      expect(transition.status, QueueStatus.paused);
    });

    test('an adopted Admin replaces the seeded placeholder Admin', () async {
      final admin = adopt('real_admin');
      final organization = await backend
          .watchOrganizationAndQueues(admin, 'org_university')
          .first;
      expect(organization.organization.adminUid, 'real_admin');
      expect(organization.queues.map((queue) => queue.queueId), [
        FakeBackend.primaryQueueId,
        FakeBackend.secondaryQueueId,
      ]);
    });

    test('the live registry wins and unknown Organizations are ignored', () {
      adopt('staff_two', admin: false);
      backend
        ..registerMembership(
          uid: 'staff_two',
          displayName: 'staff_two',
          orgId: 'org_clinic',
          isAdmin: true,
        )
        ..registerMembership(
          uid: 'ghost',
          displayName: 'ghost',
          orgId: 'org_missing',
          isAdmin: false,
        );
      expect(
        () => backend.watchOrganizationAndQueues(
          provider('ghost'),
          'org_missing',
        ),
        returnsNormally,
      );
      expect(
        backend
            .watchOrganizationAndQueues(provider('staff_two'), 'org_clinic')
            .first,
        throwsA(isA<ApiFailure>()),
      );
    });

    test('membership changes are announced for the Auth profile', () async {
      final admin = adopt('adm');
      adopt('staff_three', admin: false);
      final changes = <MembershipChange>[];
      final subscription = backend.watchMembershipChanges().listen(changes.add);
      addTearDown(subscription.cancel);

      backend.assignStaffQueues(
        admin,
        orgId: 'org_university',
        staffUid: 'staff_three',
        assignedQueueIds: const [],
      );
      backend.removeStaffMember(
        admin,
        orgId: 'org_university',
        staffUid: 'staff_three',
      );
      await Future<void>.delayed(Duration.zero);

      expect(changes.map((change) => change.uid), [
        'staff_three',
        'staff_three',
      ]);
      expect(changes.first.assignedQueueIds, isEmpty);
      expect(changes.first.orgId, 'org_university');
      expect(changes.last.orgId, isNull);
    });
  });

  group('code alphabets (R-06, API.md)', () {
    test(
      'Queue codes exclude L while invite codes still generate and accept L',
      () {
        final admin = adopt('adm_codes');
        final queueAlphabet = RegExp(r'^[A-HJ-KM-NP-Z2-9]{6}$');
        final inviteAlphabet = RegExp(r'^[A-HJ-NP-Z2-9]{8}$');

        for (var i = 0; i < 200; i++) {
          final rotated = backend.regenerateQueueCode(
            admin,
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
          );
          expect(rotated.fallbackCode, matches(queueAlphabet));
        }

        var sawLInInvite = false;
        for (var i = 0; i < 200; i++) {
          final invite = backend.createStaffInvite(
            admin,
            requestId: requestId(500 + i),
            orgId: FakeBackend.primaryOrgId,
            assignedQueueIds: const [FakeBackend.primaryQueueId],
          );
          expect(invite.invite.inviteCode, matches(inviteAlphabet));
          if (invite.invite.inviteCode.contains('L')) sawLInInvite = true;
          backend.revokeStaffInvite(
            admin,
            orgId: FakeBackend.primaryOrgId,
            inviteId: invite.invite.inviteId,
          );
        }
        expect(sawLInInvite, isTrue);
      },
    );
  });

  group('seeded demo Organization (SPEC-3.3.2)', () {
    test('has two active Queues, one archived Queue with history, one Staff member on both Queues, one pending invite and Reviews across Queues and ratings', () async {
      final admin = provider(FakeBackend.primaryAdminUid);
      final active = await backend
          .watchOrganizationAndQueues(admin, FakeBackend.primaryOrgId)
          .first;
      expect(active.organization.activeQueueCount, 2);
      expect(active.organization.staffCount, 1);
      expect(active.queues.map((q) => q.queueId), [
        FakeBackend.primaryQueueId,
        FakeBackend.secondaryQueueId,
      ]);

      final withArchived = await backend
          .watchOrganizationAndQueues(
            admin,
            FakeBackend.primaryOrgId,
            includeArchived: true,
          )
          .first;
      final archived = withArchived.queues.singleWhere((q) => q.archived);
      expect(archived.queueId, FakeBackend.archivedQueueId);
      expect(archived.status, QueueStatus.closed);

      final team = await backend
          .watchOrganizationTeam(admin, FakeBackend.primaryOrgId)
          .first;
      expect(team.staffMembers.single.uid, FakeBackend.demoStaffUid);
      expect(team.staffMembers.single.assignedQueueIds, [
        FakeBackend.primaryQueueId,
        FakeBackend.secondaryQueueId,
      ]);
      expect(team.pendingInvites.single.inviteId, FakeBackend.demoInviteId);
      expect(team.pendingInvites.single.inviteCode, FakeBackend.demoInviteCode);
      expect(team.pendingInvites.single.status, StaffInviteStatus.pending);

      final archivedStats = backend.queryDailyQueueStats(
        FakeBackend.primaryAdminUid,
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.archivedQueueId,
        startDateCairo: '2026-12-01',
        endDateCairo: '2026-12-20',
      );
      expect(archivedStats, isNotEmpty);

      final reviews = backend
          .listOrganizationReviews(
            FakeBackend.primaryAdminUid,
            orgId: FakeBackend.primaryOrgId,
            pageSize: 50,
          )
          .items;
      expect(reviews.map((r) => r.queueId).toSet(), {
        FakeBackend.primaryQueueId,
        FakeBackend.secondaryQueueId,
        FakeBackend.archivedQueueId,
      });
      expect(reviews.map((r) => r.rating).toSet(), {1, 2, 3, 4, 5});
    });

    test('every seeded Queue code excludes 0, O, 1, I and L', () {
      final queueAlphabet = RegExp(r'^[A-HJ-KM-NP-Z2-9]{6}$');
      for (final code in [
        FakeBackend.primaryCode,
        FakeBackend.secondaryCode,
        FakeBackend.archivedCode,
        FakeBackend.longNameCode,
        FakeBackend.arabicOnlyCode,
        FakeBackend.englishOnlyCode,
      ]) {
        expect(code, matches(queueAlphabet));
      }
      expect(
        FakeBackend.demoInviteCode,
        matches(RegExp(r'^[A-HJ-NP-Z2-9]{8}$')),
      );
      expect(FakeBackend.demoInviteCode, contains('L'));
    });

    test('opening a Queue after midnight without an earlier tick protects that session', () async {
      final admin = provider(FakeBackend.primaryAdminUid);
      final fresh = backend.createQueue(
        admin,
        requestId: requestId(900),
        orgId: FakeBackend.primaryOrgId,
        nameEn: 'Night Desk',
        prefix: 'N',
      );
      // Jump past Cairo midnight without running tick(), then open the Queue.
      clock.time = DateTime.utc(2026, 12, 20, 22, 5); // 00:05 Cairo Dec 21
      backend.setQueueStatus(fresh.queueId, QueueStatus.open);
      backend.tick();
      final projections = await backend
          .watchPublicQueueProjection(fresh.queueId)
          .first;
      expect(projections.status, QueueStatus.open);
      // Meanwhile the primary Queue from Dec 20 was reset and closed.
      final primary = await backend
          .watchPublicQueueProjection(FakeBackend.primaryQueueId)
          .first;
      expect(primary.status, QueueStatus.closed);
    });

    test('createQueue and updateQueueConfig mirror alertThreshold onto projections', () async {
      final admin = provider(FakeBackend.primaryAdminUid);
      final created = backend.createQueue(
        admin,
        requestId: requestId(901),
        orgId: FakeBackend.primaryOrgId,
        nameEn: 'Alert Desk',
        prefix: 'W',
        alertThreshold: 4,
      );
      expect(
        (await backend.watchPublicQueueProjection(created.queueId).first)
            .alertThreshold,
        4,
      );

      backend.updateQueueConfig(
        admin,
        orgId: FakeBackend.primaryOrgId,
        queueId: created.queueId,
        alertThreshold: 7,
      );
      expect(
        (await backend.watchPublicQueueProjection(created.queueId).first)
            .alertThreshold,
        7,
      );

      // Omitting alertThreshold keeps the existing mirrored value.
      backend.updateQueueConfig(
        admin,
        orgId: FakeBackend.primaryOrgId,
        queueId: created.queueId,
        defaultServiceMinutes: 8,
      );
      expect(
        (await backend.watchPublicQueueProjection(created.queueId).first)
            .alertThreshold,
        7,
      );
    });
  });
}
