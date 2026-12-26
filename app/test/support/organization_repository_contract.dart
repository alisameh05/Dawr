import 'package:dawr/core/domain/field_patch.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'provider_fixture.dart';

/// Behavior every `OrganizationRepository` must provide (API-04 to API-14,
/// API-25, API-26). SPEC-4.1 runs this suite against the Firebase adapter.
void defineOrganizationRepositoryContract({
  required String name,
  required Future<ProviderFixture> Function() createFixture,
}) {
  group('$name OrganizationRepository contract', () {
    late ProviderFixture fixture;

    setUp(() async {
      fixture = await createFixture();
      addTearDown(fixture.dispose);
    });

    Future<({ProviderSession admin, String orgId})> adminWithOrg({
      int request = 1,
    }) async {
      final admin = await fixture.createProvider();
      final org = await admin.organization.createOrganization(
        requestId: requestId(request),
        nameAr: 'شؤون الطلاب',
        nameEn: 'Student Affairs',
        category: OrganizationCategory.universityOffice,
      );
      return (admin: admin, orgId: org.orgId);
    }

    Future<({ProviderSession admin, String orgId, String queueId})>
    adminWithQueue() async {
      final (:admin, :orgId) = await adminWithOrg();
      final queue = await admin.organization.createQueue(
        requestId: requestId(10),
        orgId: orgId,
        nameEn: 'Certificates',
      );
      return (admin: admin, orgId: orgId, queueId: queue.queueId);
    }

    group('API-04 createOrganization', () {
      test(
        'makes the caller Admin and returns the original on retry',
        () async {
          final admin = await fixture.createProvider();
          final first = await admin.organization.createOrganization(
            requestId: requestId(1),
            nameAr: 'شؤون الطلاب',
            nameEn: 'Student Affairs',
            category: OrganizationCategory.universityOffice,
          );
          expect(first.adminUid, admin.uid);
          expect(first.activeQueueCount, 0);
          expect(first.staffCount, 0);
          expect(first.category, OrganizationCategory.universityOffice);

          final retry = await admin.organization.createOrganization(
            requestId: requestId(1),
            nameAr: 'شؤون الطلاب',
            nameEn: 'Student Affairs',
            category: OrganizationCategory.universityOffice,
          );
          expect(retry.orgId, first.orgId);

          await expectApiFailure(
            () => admin.organization.createOrganization(
              requestId: requestId(2),
              nameEn: 'Second',
              category: OrganizationCategory.other,
            ),
            'already_in_organization',
          );
        },
      );

      test('requires a lowercase UUID v4 requestId', () async {
        final admin = await fixture.createProvider();
        for (final bad in [
          '',
          'not-a-uuid',
          '00000000-0000-1000-8000-000000000001',
          '00000000-0000-4000-c000-000000000001',
          '00000000-0000-4000-8000-00000000000A',
        ]) {
          await expectApiFailure(
            () => admin.organization.createOrganization(
              requestId: bad,
              nameEn: 'Clinic',
              category: OrganizationCategory.clinic,
            ),
            'invalid_input',
            params: {'field': 'requestId'},
          );
        }
      });

      test('checks role, email verification and names', () async {
        final unverified = await fixture.createProvider(emailVerified: false);
        await expectApiFailure(
          () => unverified.organization.createOrganization(
            requestId: requestId(1),
            nameEn: 'Clinic',
            category: OrganizationCategory.clinic,
          ),
          'email_not_verified',
        );
        final customer = await fixture.createCustomerCaller();
        await expectApiFailure(
          () => customer.organization.createOrganization(
            requestId: requestId(2),
            nameEn: 'Clinic',
            category: OrganizationCategory.clinic,
          ),
          'forbidden_role',
        );
        final admin = await fixture.createProvider();
        for (final (ar, en) in <(String?, String?)>[
          (null, null),
          ('ا', null),
          (null, 'x' * 81),
          ('   ', 'Valid'),
        ]) {
          await expectApiFailure(
            () => admin.organization.createOrganization(
              requestId: requestId(3),
              nameAr: ar,
              nameEn: en,
              category: OrganizationCategory.clinic,
            ),
            'invalid_input',
          );
        }
      });
    });

    group('API-05 updateOrganization and API-06 deleteOrganization', () {
      test(
        'keeps omitted fields, clears explicit nulls, keeps one name',
        () async {
          final (:admin, :orgId) = await adminWithOrg();
          final renamed = await admin.organization.updateOrganization(
            orgId: orgId,
            nameEn: const FieldPatch.set('Engineering Affairs'),
          );
          expect(renamed.nameEn, 'Engineering Affairs');
          expect(renamed.nameAr, 'شؤون الطلاب');
          expect(renamed.category, OrganizationCategory.universityOffice);

          final englishOnly = await admin.organization.updateOrganization(
            orgId: orgId,
            nameAr: const FieldPatch.set(null),
            category: OrganizationCategory.serviceCenter,
          );
          expect(englishOnly.nameAr, isNull);
          expect(englishOnly.category, OrganizationCategory.serviceCenter);

          await expectApiFailure(
            () => admin.organization.updateOrganization(
              orgId: orgId,
              nameEn: const FieldPatch.set(null),
            ),
            'invalid_input',
          );
        },
      );

      test('only the Organization Admin may update it', () async {
        final (:admin, :orgId) = await adminWithOrg();
        final stranger = await fixture.createProvider();
        await expectApiFailure(
          () => stranger.organization.updateOrganization(
            orgId: orgId,
            nameEn: const FieldPatch.set('Hijack'),
          ),
          'forbidden_org_access',
        );
        await expectApiFailure(
          () => admin.organization.updateOrganization(
            orgId: 'org_missing',
            nameEn: const FieldPatch.set('Missing'),
          ),
          'not_found',
        );
      });

      test(
        'deletion needs the phrase, a fresh sign-in and closed Queues',
        () async {
          final stale = await fixture.createProvider(
            reauthAge: const Duration(minutes: 10),
          );
          final staleOrg = await stale.organization.createOrganization(
            requestId: requestId(1),
            nameEn: 'Clinic',
            category: OrganizationCategory.clinic,
          );
          await expectApiFailure(
            () => stale.organization.deleteOrganization(
              orgId: staleOrg.orgId,
              confirmPhrase: 'delete',
            ),
            'invalid_input',
            params: {'field': 'confirmPhrase'},
          );
          await expectApiFailure(
            () => stale.organization.deleteOrganization(
              orgId: staleOrg.orgId,
              confirmPhrase: 'DELETE',
            ),
            'reauth_required',
          );

          final fresh = await fixture.createProvider();
          final freshOrg = await fresh.organization.createOrganization(
            requestId: requestId(2),
            nameEn: 'Barber',
            category: OrganizationCategory.barbershop,
          );
          final queue = await fresh.organization.createQueue(
            requestId: requestId(3),
            orgId: freshOrg.orgId,
            nameEn: 'Chair',
          );
          await fresh.queueOps.transitionQueueStatus(
            orgId: freshOrg.orgId,
            queueId: queue.queueId,
            action: QueueTransitionAction.open,
          );
          await expectApiFailure(
            () => fresh.organization.deleteOrganization(
              orgId: freshOrg.orgId,
              confirmPhrase: 'DELETE',
            ),
            'queues_not_closed',
          );
          await fresh.queueOps.transitionQueueStatus(
            orgId: freshOrg.orgId,
            queueId: queue.queueId,
            action: QueueTransitionAction.closeDrain,
          );
          final deleted = await fresh.organization.deleteOrganization(
            orgId: freshOrg.orgId,
            confirmPhrase: 'DELETE',
          );
          expect(deleted.archivedQueueCount, 1);
          expect(deleted.removedStaffCount, 0);
          await expectApiFailure(
            () => fresh.organization.updateOrganization(
              orgId: freshOrg.orgId,
              nameEn: const FieldPatch.set('Gone'),
            ),
            'not_found',
          );
          // The former Admin is free to start another Organization.
          final next = await fresh.organization.createOrganization(
            requestId: requestId(4),
            nameEn: 'Barber 2',
            category: OrganizationCategory.barbershop,
          );
          expect(next.orgId, isNot(freshOrg.orgId));
        },
      );
    });

    group('API-11 to API-14 Queue management', () {
      test(
        'creates a closed Queue with defaults and replays by requestId',
        () async {
          final (:admin, :orgId) = await adminWithOrg();
          final queue = await admin.organization.createQueue(
            requestId: requestId(10),
            orgId: orgId,
            nameEn: 'Certificates',
          );
          expect(queue.status, QueueStatus.closed);
          expect(queue.currentSessionId, isNull);
          expect(queue.prefix, 'A');
          expect(queue.defaultServiceMinutes, 5);
          expect(queue.alertThreshold, 2);
          expect(queue.graceTimerMinutes, 3);
          expect(queue.capacityCap, isNull);
          expect(
            queue.fallbackCode,
            matches(RegExp(r'^[A-HJ-KM-NP-Z2-9]{6}$')),
          );
          expect(queue.qrUrl, endsWith('/q/${queue.fallbackCode}'));

          final retry = await admin.organization.createQueue(
            requestId: requestId(10),
            orgId: orgId,
            nameEn: 'Certificates',
          );
          expect(retry.queueId, queue.queueId);
          final snapshot = await admin.organization
              .watchOrganizationAndQueues(orgId)
              .map((snapshot) => snapshot.data)
              .first;
          expect(snapshot.queues, hasLength(1));
          expect(snapshot.organization.activeQueueCount, 1);
        },
      );

      test('validates input, unique prefixes and the five Queue cap', () async {
        final (:admin, :orgId) = await adminWithOrg();
        await expectApiFailure(
          () => admin.organization.createQueue(
            requestId: 'bad',
            orgId: orgId,
            nameEn: 'Desk',
          ),
          'invalid_input',
          params: {'field': 'requestId'},
        );
        final invalidCalls = <Future<Object?> Function()>[
          () => admin.organization.createQueue(
            requestId: requestId(11),
            orgId: orgId,
          ),
          () => admin.organization.createQueue(
            requestId: requestId(11),
            orgId: orgId,
            nameEn: 'Desk',
            prefix: 'abcd',
          ),
          () => admin.organization.createQueue(
            requestId: requestId(11),
            orgId: orgId,
            nameEn: 'Desk',
            capacityCap: 9,
          ),
          () => admin.organization.createQueue(
            requestId: requestId(11),
            orgId: orgId,
            nameEn: 'Desk',
            graceTimerMinutes: 11,
          ),
        ];
        for (final call in invalidCalls) {
          await expectApiFailure(call, 'invalid_input');
        }
        await admin.organization.createQueue(
          requestId: requestId(12),
          orgId: orgId,
          nameEn: 'First',
        );
        await expectApiFailure(
          () => admin.organization.createQueue(
            requestId: requestId(13),
            orgId: orgId,
            nameEn: 'Duplicate prefix',
          ),
          'prefix_already_used',
        );
        for (var i = 0; i < 4; i++) {
          await admin.organization.createQueue(
            requestId: requestId(20 + i),
            orgId: orgId,
            nameEn: 'Queue $i',
            prefix: 'BCDE'[i],
          );
        }
        await expectApiFailure(
          () => admin.organization.createQueue(
            requestId: requestId(30),
            orgId: orgId,
            nameEn: 'Sixth',
            prefix: 'F',
          ),
          'queue_cap_reached',
        );
        // A retry of an accepted request is still answered at the cap.
        final replay = await admin.organization.createQueue(
          requestId: requestId(20),
          orgId: orgId,
          nameEn: 'Queue 0',
          prefix: 'B',
        );
        expect(replay.prefix, 'B');
      });

      test('rejects reusing a requestId for another operation', () async {
        final (:admin, :orgId, :queueId) = await adminWithQueue();
        await expectApiFailure(
          () => admin.organization.createStaffInvite(
            requestId: requestId(10),
            orgId: orgId,
            assignedQueueIds: [queueId],
          ),
          'invalid_input',
          params: {'field': 'requestId'},
        );
      });

      test('updates settings and locks the prefix while open', () async {
        final (:admin, :orgId) = await adminWithOrg();
        final queue = await admin.organization.createQueue(
          requestId: requestId(10),
          orgId: orgId,
          nameEn: 'Certificates',
          capacityCap: 50,
        );
        final updated = await admin.organization.updateQueueConfig(
          orgId: orgId,
          queueId: queue.queueId,
          prefix: 'Z',
          graceTimerMinutes: 4,
          capacityCap: const FieldPatch.set(null),
          nameAr: const FieldPatch.set('شباك الشهادات'),
        );
        expect(updated.prefix, 'Z');
        expect(updated.graceTimerMinutes, 4);
        expect(updated.capacityCap, isNull);
        expect(updated.nameAr, 'شباك الشهادات');
        expect(updated.nameEn, 'Certificates');

        await admin.queueOps.transitionQueueStatus(
          orgId: orgId,
          queueId: queue.queueId,
          action: QueueTransitionAction.open,
        );
        await expectApiFailure(
          () => admin.organization.updateQueueConfig(
            orgId: orgId,
            queueId: queue.queueId,
            prefix: 'Y',
          ),
          'prefix_locked_while_open',
        );
        final unchangedPrefix = await admin.organization.updateQueueConfig(
          orgId: orgId,
          queueId: queue.queueId,
          alertThreshold: 5,
        );
        expect(unchangedPrefix.alertThreshold, 5);
        expect(unchangedPrefix.status, QueueStatus.open);
      });

      test(
        'regenerating the code replaces it and archive needs a closed Queue',
        () async {
          final (:admin, :orgId, :queueId) = await adminWithQueue();
          final original =
              (await admin.organization
                      .watchOrganizationAndQueues(orgId)
                      .map((snapshot) => snapshot.data)
                      .first)
                  .queues
                  .single;
          final regenerated = await admin.organization.regenerateQueueCode(
            orgId: orgId,
            queueId: queueId,
          );
          expect(regenerated.fallbackCode, isNot(original.fallbackCode));
          expect(
            regenerated.fallbackCode,
            matches(RegExp(r'^[A-HJ-KM-NP-Z2-9]{6}$')),
          );
          expect(regenerated.qrUrl, endsWith('/q/${regenerated.fallbackCode}'));

          await admin.queueOps.transitionQueueStatus(
            orgId: orgId,
            queueId: queueId,
            action: QueueTransitionAction.open,
          );
          await expectApiFailure(
            () =>
                admin.organization.archiveQueue(orgId: orgId, queueId: queueId),
            'queues_not_closed',
          );
          await admin.queueOps.transitionQueueStatus(
            orgId: orgId,
            queueId: queueId,
            action: QueueTransitionAction.closeDrain,
          );
          final archived = await admin.organization.archiveQueue(
            orgId: orgId,
            queueId: queueId,
          );
          expect(archived.queueId, queueId);
          // Archiving again succeeds without effect.
          await admin.organization.archiveQueue(orgId: orgId, queueId: queueId);
          final adminView = await admin.organization
              .watchOrganizationAndQueues(orgId, includeArchived: true)
              .map((snapshot) => snapshot.data)
              .first;
          expect(adminView.queues.single.archived, isTrue);
          expect(adminView.organization.activeQueueCount, 0);
          final hidden = await admin.organization
              .watchOrganizationAndQueues(orgId)
              .map((snapshot) => snapshot.data)
              .first;
          expect(hidden.queues, isEmpty);
          await expectApiFailure(
            () => admin.organization.updateQueueConfig(
              orgId: orgId,
              queueId: queueId,
              alertThreshold: 3,
            ),
            'not_found',
          );
        },
      );

      test(
        'Queue codes exclude 0, O, 1, I and L while invites allow L',
        () async {
          final (:admin, :orgId, :queueId) = await adminWithQueue();
          final queueCodeFormat = RegExp(r'^[A-HJ-KM-NP-Z2-9]{6}$');
          final inviteCodeFormat = RegExp(r'^[A-HJ-NP-Z2-9]{8}$');
          for (var i = 0; i < 40; i++) {
            final rotated = await admin.organization.regenerateQueueCode(
              orgId: orgId,
              queueId: queueId,
            );
            expect(
              rotated.fallbackCode,
              matches(queueCodeFormat),
              reason:
                  'Queue code ${rotated.fallbackCode} must exclude 0/O/1/I/L',
            );
          }
          final invite = await admin.organization.createStaffInvite(
            requestId: requestId(41),
            orgId: orgId,
            assignedQueueIds: [queueId],
          );
          expect(invite.invite.inviteCode, matches(inviteCodeFormat));
          // Confirm an 8-character invite code containing L is accepted as valid syntax.
          final candidate = await fixture.createProvider();
          await expectApiFailure(
            () => candidate.organization.redeemStaffInvite('LLLLLLLL'),
            'invite_invalid_or_expired',
          );
        },
      );

      test('Queue management is limited to the Admin', () async {
        final (:admin, :orgId) = await adminWithOrg();
        final stranger = await fixture.createProvider();
        await expectApiFailure(
          () => stranger.organization.createQueue(
            requestId: requestId(10),
            orgId: orgId,
            nameEn: 'Desk',
          ),
          'forbidden_org_access',
        );
        final customer = await fixture.createCustomerCaller();
        await expectApiFailure(
          () => customer.organization.createQueue(
            requestId: requestId(11),
            orgId: orgId,
            nameEn: 'Desk',
          ),
          'forbidden_role',
        );
        expect(admin.uid, isNot(stranger.uid));
      });
    });

    group('API-07 to API-10 Team', () {
      test('replay returns the original invite without a second slot or email', () async {
        final (:admin, :orgId, :queueId) = await adminWithQueue();
        final first = await admin.organization.createStaffInvite(
          requestId: requestId(50),
          orgId: orgId,
          assignedQueueIds: [queueId],
          email: 'clerk@example.com',
        );
        expect(first.emailSent, isTrue);
        expect(first.invite.status, StaffInviteStatus.pending);
        expect(
          first.invite.inviteCode,
          matches(RegExp(r'^[A-HJ-NP-Z2-9]{8}$')),
        );
        expect(first.invite.email, 'clerk@example.com');
        expect(first.invite.assignedQueueIds, [queueId]);
        expect(
          first.invite.expiresAt.difference(first.invite.createdAt),
          const Duration(days: 7),
        );

        // The gateway now fails; the replay must not re-send or flip the flag.
        await fixture.setInviteEmailDelivery(false);
        final replay = await admin.organization.createStaffInvite(
          requestId: requestId(50),
          orgId: orgId,
          assignedQueueIds: [queueId],
          email: 'clerk@example.com',
        );
        expect(replay.invite.inviteId, first.invite.inviteId);
        expect(replay.invite.inviteCode, first.invite.inviteCode);
        expect(replay.emailSent, isTrue);
        final team = await admin.organization
            .watchOrganizationTeam(orgId)
            .map((snapshot) => snapshot.data)
            .first;
        expect(team.pendingInvites, hasLength(1));
      });

      test(
        'reports emailSent false without a recipient or when delivery fails',
        () async {
          final (:admin, :orgId, :queueId) = await adminWithQueue();
          final noEmail = await admin.organization.createStaffInvite(
            requestId: requestId(50),
            orgId: orgId,
            assignedQueueIds: [queueId],
          );
          expect(noEmail.emailSent, isFalse);
          expect(noEmail.invite.email, isNull);

          await fixture.setInviteEmailDelivery(false);
          final failed = await admin.organization.createStaffInvite(
            requestId: requestId(51),
            orgId: orgId,
            assignedQueueIds: [queueId],
            email: 'clerk@example.com',
          );
          expect(failed.emailSent, isFalse);
          await fixture.setInviteEmailDelivery(true);
          final replay = await admin.organization.createStaffInvite(
            requestId: requestId(51),
            orgId: orgId,
            assignedQueueIds: [queueId],
            email: 'clerk@example.com',
          );
          expect(replay.emailSent, isFalse);
          expect(replay.invite.inviteId, failed.invite.inviteId);
        },
      );

      test(
        'charges the daily email quota once per invite and never on replay',
        () async {
          final (:admin, :orgId, :queueId) = await adminWithQueue();
          final invites = <CreateStaffInviteResult>[];
          for (var i = 0; i < 9; i++) {
            invites.add(
              await admin.organization.createStaffInvite(
                requestId: requestId(60 + i),
                orgId: orgId,
                assignedQueueIds: [queueId],
                email: 'clerk$i@example.com',
              ),
            );
          }
          // Replays are free: the tenth charge below must still be delivered.
          for (var i = 0; i < 5; i++) {
            final replay = await admin.organization.createStaffInvite(
              requestId: requestId(60),
              orgId: orgId,
              assignedQueueIds: [queueId],
              email: 'clerk0@example.com',
            );
            expect(replay.invite.inviteId, invites.first.invite.inviteId);
          }
          final tenth = await admin.organization.createStaffInvite(
            requestId: requestId(70),
            orgId: orgId,
            assignedQueueIds: [queueId],
            email: 'clerk9@example.com',
          );
          expect(tenth.emailSent, isTrue);

          // The Staff cap (10 pending) blocks new invites but not replays.
          await expectApiFailure(
            () => admin.organization.createStaffInvite(
              requestId: requestId(71),
              orgId: orgId,
              assignedQueueIds: [queueId],
            ),
            'staff_cap_reached',
          );
          final atCap = await admin.organization.createStaffInvite(
            requestId: requestId(62),
            orgId: orgId,
            assignedQueueIds: [queueId],
            email: 'clerk2@example.com',
          );
          expect(atCap.invite.inviteId, invites[2].invite.inviteId);

          // Quota is exhausted, yet the invite is still created and usable.
          await admin.organization.revokeStaffInvite(
            orgId: orgId,
            inviteId: invites[0].invite.inviteId,
          );
          final exhausted = await admin.organization.createStaffInvite(
            requestId: requestId(72),
            orgId: orgId,
            assignedQueueIds: [queueId],
            email: 'late@example.com',
          );
          expect(exhausted.emailSent, isFalse);
          expect(exhausted.invite.status, StaffInviteStatus.pending);

          // The 24 hour window rolls over and delivery resumes.
          await fixture.advanceClock(const Duration(hours: 25));
          await admin.organization.revokeStaffInvite(
            orgId: orgId,
            inviteId: invites[1].invite.inviteId,
          );
          final rolled = await admin.organization.createStaffInvite(
            requestId: requestId(73),
            orgId: orgId,
            assignedQueueIds: [queueId],
            email: 'later@example.com',
          );
          expect(rolled.emailSent, isTrue);
        },
      );

      test('counts Staff who have joined towards the ten member cap', () async {
        final (:admin, :orgId, :queueId) = await adminWithQueue();
        for (var i = 0; i < 10; i++) {
          final invite = await admin.organization.createStaffInvite(
            requestId: requestId(300 + i),
            orgId: orgId,
            assignedQueueIds: [queueId],
          );
          final staff = await fixture.createProvider();
          await staff.organization.redeemStaffInvite(invite.invite.inviteCode);
        }
        final team = await admin.organization
            .watchOrganizationTeam(orgId)
            .map((snapshot) => snapshot.data)
            .first;
        expect(team.staffMembers, hasLength(10));
        expect(team.pendingInvites, isEmpty);

        await expectApiFailure(
          () => admin.organization.createStaffInvite(
            requestId: requestId(310),
            orgId: orgId,
            assignedQueueIds: [queueId],
          ),
          'staff_cap_reached',
        );
        final members = await admin.organization
            .watchOrganizationAndQueues(orgId)
            .map((snapshot) => snapshot.data)
            .first;
        expect(members.organization.staffCount, 10);

        await admin.organization.removeStaffMember(
          orgId: orgId,
          staffUid: team.staffMembers.first.uid,
        );
        final invite = await admin.organization.createStaffInvite(
          requestId: requestId(311),
          orgId: orgId,
          assignedQueueIds: [queueId],
        );
        expect(invite.invite.status, StaffInviteStatus.pending);
      });

      test('validates invites and isolates callers', () async {
        final (:admin, :orgId, :queueId) = await adminWithQueue();
        await expectApiFailure(
          () => admin.organization.createStaffInvite(
            requestId: 'nope',
            orgId: orgId,
            assignedQueueIds: [queueId],
          ),
          'invalid_input',
          params: {'field': 'requestId'},
        );
        for (final queues in [
          <String>[],
          [queueId, queueId],
          ['a', 'b', 'c', 'd', 'e', 'f'],
        ]) {
          await expectApiFailure(
            () => admin.organization.createStaffInvite(
              requestId: requestId(50),
              orgId: orgId,
              assignedQueueIds: queues,
            ),
            'invalid_input',
            params: {'field': 'assignedQueueIds'},
          );
        }
        await expectApiFailure(
          () => admin.organization.createStaffInvite(
            requestId: requestId(50),
            orgId: orgId,
            assignedQueueIds: [queueId],
            email: 'not an email',
          ),
          'invalid_input',
          params: {'field': 'email'},
        );
        final stranger = await fixture.createProvider();
        await expectApiFailure(
          () => stranger.organization.createStaffInvite(
            requestId: requestId(50),
            orgId: orgId,
            assignedQueueIds: [queueId],
          ),
          'forbidden_org_access',
        );
        // The same UUID from another Admin creates that Admin's own invite.
        final other = await fixture.createProvider();
        final otherOrg = await other.organization.createOrganization(
          requestId: requestId(80),
          nameEn: 'Other',
          category: OrganizationCategory.other,
        );
        final otherQueue = await other.organization.createQueue(
          requestId: requestId(81),
          orgId: otherOrg.orgId,
          nameEn: 'Other desk',
        );
        final theirs = await other.organization.createStaffInvite(
          requestId: requestId(50),
          orgId: otherOrg.orgId,
          assignedQueueIds: [otherQueue.queueId],
        );
        final mine = await admin.organization.createStaffInvite(
          requestId: requestId(50),
          orgId: orgId,
          assignedQueueIds: [queueId],
        );
        expect(theirs.invite.inviteId, isNot(mine.invite.inviteId));
        await expectApiFailure(
          () => admin.organization.createStaffInvite(
            requestId: requestId(51),
            orgId: orgId,
            assignedQueueIds: [otherQueue.queueId],
          ),
          'forbidden_org_access',
        );
      });

      test('Staff redeem a code once, then appear in the Team', () async {
        final (:admin, :orgId, :queueId) = await adminWithQueue();
        final invite = await admin.organization.createStaffInvite(
          requestId: requestId(50),
          orgId: orgId,
          assignedQueueIds: [queueId],
        );
        final staff = await fixture.createProvider();
        final redeemed = await staff.organization.redeemStaffInvite(
          ' ${invite.invite.inviteCode.toLowerCase()} ',
        );
        expect(redeemed.organization.orgId, orgId);
        expect(redeemed.organization.staffCount, 1);
        expect(redeemed.assignedQueueIds, [queueId]);

        final team = await admin.organization
            .watchOrganizationTeam(orgId)
            .map((snapshot) => snapshot.data)
            .first;
        expect(team.pendingInvites, isEmpty);
        expect(team.staffMembers.single.uid, staff.uid);
        expect(team.staffMembers.single.assignedQueueIds, [queueId]);

        final another = await fixture.createProvider();
        await expectApiFailure(
          () =>
              another.organization.redeemStaffInvite(invite.invite.inviteCode),
          'invite_invalid_or_expired',
        );
        await expectApiFailure(
          () => staff.organization.redeemStaffInvite(invite.invite.inviteCode),
          'already_in_organization',
        );
        await expectApiFailure(
          () => another.organization.redeemStaffInvite('SHORT'),
          'invalid_input',
          params: {'field': 'inviteCode'},
        );
      });

      test(
        'redeeming needs a verified Service Provider within the rate limit',
        () async {
          final (:admin, :orgId, :queueId) = await adminWithQueue();
          final invite = await admin.organization.createStaffInvite(
            requestId: requestId(50),
            orgId: orgId,
            assignedQueueIds: [queueId],
          );
          final customer = await fixture.createCustomerCaller();
          await expectApiFailure(
            () => customer.organization.redeemStaffInvite(
              invite.invite.inviteCode,
            ),
            'customer_cannot_redeem_invite',
          );
          final unverified = await fixture.createProvider(emailVerified: false);
          await expectApiFailure(
            () => unverified.organization.redeemStaffInvite(
              invite.invite.inviteCode,
            ),
            'email_not_verified',
          );
          final guesser = await fixture.createProvider();
          for (var i = 0; i < 5; i++) {
            await expectApiFailure(
              () => guesser.organization.redeemStaffInvite('AAAAAAAA'),
              'invite_invalid_or_expired',
            );
          }
          final limited = await captureApiFailure(
            () => guesser.organization.redeemStaffInvite(
              invite.invite.inviteCode,
            ),
          );
          expect(limited.errorCode, 'rate_limited');
          expect(limited.params['retryAfterSeconds'], isA<int>());
          expect(limited.params['retryAfterSeconds'] as int, greaterThan(0));
          await fixture.advanceClock(const Duration(seconds: 61));
          final redeemed = await guesser.organization.redeemStaffInvite(
            invite.invite.inviteCode,
          );
          expect(redeemed.assignedQueueIds, [queueId]);
        },
      );

      test('revoked and expired invites cannot be redeemed', () async {
        final (:admin, :orgId, :queueId) = await adminWithQueue();
        final revoked = await admin.organization.createStaffInvite(
          requestId: requestId(50),
          orgId: orgId,
          assignedQueueIds: [queueId],
        );
        await admin.organization.revokeStaffInvite(
          orgId: orgId,
          inviteId: revoked.invite.inviteId,
        );
        await admin.organization.revokeStaffInvite(
          orgId: orgId,
          inviteId: revoked.invite.inviteId,
        );
        await expectApiFailure(
          () => admin.organization.revokeStaffInvite(
            orgId: orgId,
            inviteId: 'inv_missing',
          ),
          'invite_invalid_or_expired',
        );
        final expiring = await admin.organization.createStaffInvite(
          requestId: requestId(51),
          orgId: orgId,
          assignedQueueIds: [queueId],
        );
        final staff = await fixture.createProvider();
        await expectApiFailure(
          () => staff.organization.redeemStaffInvite(revoked.invite.inviteCode),
          'invite_invalid_or_expired',
        );
        await fixture.advanceClock(const Duration(days: 7, minutes: 1));
        await expectApiFailure(
          () =>
              staff.organization.redeemStaffInvite(expiring.invite.inviteCode),
          'invite_invalid_or_expired',
        );
        final team = await admin.organization
            .watchOrganizationTeam(orgId)
            .map((snapshot) => snapshot.data)
            .first;
        expect(team.pendingInvites, isEmpty);
      });

      test(
        'the Admin reassigns and removes Staff with immediate effect',
        () async {
          final (:admin, :orgId, :queueId) = await adminWithQueue();
          final second = await admin.organization.createQueue(
            requestId: requestId(11),
            orgId: orgId,
            nameEn: 'Second',
            prefix: 'B',
          );
          final invite = await admin.organization.createStaffInvite(
            requestId: requestId(50),
            orgId: orgId,
            assignedQueueIds: [queueId],
          );
          final staff = await fixture.createProvider();
          await staff.organization.redeemStaffInvite(invite.invite.inviteCode);
          await admin.queueOps.transitionQueueStatus(
            orgId: orgId,
            queueId: queueId,
            action: QueueTransitionAction.open,
          );
          await staff.queueOps.transitionQueueStatus(
            orgId: orgId,
            queueId: queueId,
            action: QueueTransitionAction.pause,
          );

          final reassigned = await admin.organization.assignStaffQueues(
            orgId: orgId,
            staffUid: staff.uid,
            assignedQueueIds: [second.queueId],
          );
          expect(reassigned.assignedQueueIds, [second.queueId]);
          await expectApiFailure(
            () => staff.queueOps.transitionQueueStatus(
              orgId: orgId,
              queueId: queueId,
              action: QueueTransitionAction.resume,
            ),
            'forbidden_org_access',
          );
          await expectApiFailure(
            () => admin.organization.assignStaffQueues(
              orgId: orgId,
              staffUid: admin.uid,
              assignedQueueIds: [queueId],
            ),
            'invalid_input',
            params: {'field': 'staffUid'},
          );
          await expectApiFailure(
            () => staff.organization.assignStaffQueues(
              orgId: orgId,
              staffUid: admin.uid,
              assignedQueueIds: [queueId],
            ),
            'forbidden_org_access',
          );
          await expectApiFailure(
            () => admin.organization.assignStaffQueues(
              orgId: orgId,
              staffUid: 'nobody',
              assignedQueueIds: const [],
            ),
            'not_found',
          );

          await admin.organization.removeStaffMember(
            orgId: orgId,
            staffUid: staff.uid,
          );
          await expectApiFailure(
            () => staff.queueOps.transitionQueueStatus(
              orgId: orgId,
              queueId: second.queueId,
              action: QueueTransitionAction.open,
            ),
            'forbidden_org_access',
          );
          final team = await admin.organization
              .watchOrganizationTeam(orgId)
              .map((snapshot) => snapshot.data)
              .first;
          expect(team.staffMembers, isEmpty);
          final org = await admin.organization
              .watchOrganizationAndQueues(orgId)
              .map((snapshot) => snapshot.data)
              .first;
          expect(org.organization.staffCount, 0);
          // A removed Staff member may start another Organization.
          final fresh = await staff.organization.createOrganization(
            requestId: requestId(90),
            nameEn: 'Mine now',
            category: OrganizationCategory.other,
          );
          expect(fresh.adminUid, staff.uid);
        },
      );
    });

    group('API-25 and API-26 streams', () {
      test(
        'Admin sees every Queue and Staff only assigned active ones',
        () async {
          final (:admin, :orgId) = await adminWithOrg();
          final first = await admin.organization.createQueue(
            requestId: requestId(10),
            orgId: orgId,
            nameEn: 'First',
          );
          await admin.organization.createQueue(
            requestId: requestId(11),
            orgId: orgId,
            nameEn: 'Second',
            prefix: 'B',
          );
          final invite = await admin.organization.createStaffInvite(
            requestId: requestId(50),
            orgId: orgId,
            assignedQueueIds: [first.queueId],
          );
          final staff = await fixture.createProvider();
          await staff.organization.redeemStaffInvite(invite.invite.inviteCode);

          final adminView = await admin.organization
              .watchOrganizationAndQueues(orgId)
              .map((snapshot) => snapshot.data)
              .first;
          expect(adminView.queues.map((q) => q.nameEn), ['First', 'Second']);
          final staffView = await staff.organization
              .watchOrganizationAndQueues(orgId)
              .map((snapshot) => snapshot.data)
              .first;
          expect(staffView.queues.map((q) => q.queueId), [first.queueId]);
          expect(staffView.queues.single.fallbackCode, first.fallbackCode);
        },
      );

      test('emits live changes to Queue status', () async {
        final (:admin, :orgId, :queueId) = await adminWithQueue();
        final statuses = expectLater(
          admin.organization
              .watchOrganizationAndQueues(orgId)
              .map((s) => s.data.queues.single.status)
              .distinct(),
          emitsInOrder([
            QueueStatus.closed,
            QueueStatus.open,
            QueueStatus.paused,
          ]),
        );
        await admin.queueOps.transitionQueueStatus(
          orgId: orgId,
          queueId: queueId,
          action: QueueTransitionAction.open,
        );
        await admin.queueOps.transitionQueueStatus(
          orgId: orgId,
          queueId: queueId,
          action: QueueTransitionAction.pause,
        );
        await statuses;
      });

      test('rejects readers outside the Organization and non-Admin '
          'Team readers', () async {
        final (:admin, :orgId) = await adminWithOrg();
        final stranger = await fixture.createProvider();
        await expectStreamFailure(
          stranger.organization.watchOrganizationAndQueues(orgId),
          'forbidden_org_access',
        );
        await expectStreamFailure(
          stranger.organization.watchOrganizationTeam(orgId),
          'forbidden_org_access',
        );
        final customer = await fixture.createCustomerCaller();
        await expectStreamFailure(
          customer.organization.watchOrganizationAndQueues(orgId),
          'forbidden_role',
        );
        expect(
          (await admin.organization
                  .watchOrganizationTeam(orgId)
                  .map((snapshot) => snapshot.data)
                  .first)
              .staffMembers,
          isEmpty,
        );
      });

      test('Team stream follows invites newest first', () async {
        final (:admin, :orgId, :queueId) = await adminWithQueue();
        final older = await admin.organization.createStaffInvite(
          requestId: requestId(50),
          orgId: orgId,
          assignedQueueIds: [queueId],
        );
        await fixture.advanceClock(const Duration(minutes: 1));
        final newer = await admin.organization.createStaffInvite(
          requestId: requestId(51),
          orgId: orgId,
          assignedQueueIds: [queueId],
        );
        final team = await admin.organization
            .watchOrganizationTeam(orgId)
            .map((snapshot) => snapshot.data)
            .first;
        expect(team.pendingInvites.map((i) => i.inviteId), [
          newer.invite.inviteId,
          older.invite.inviteId,
        ]);
        final updates = expectLater(
          admin.organization
              .watchOrganizationTeam(orgId)
              .map((t) => t.data.pendingInvites.length)
              .distinct(),
          emitsInOrder([2, 1, 0]),
        );
        await admin.organization.revokeStaffInvite(
          orgId: orgId,
          inviteId: older.invite.inviteId,
        );
        await admin.organization.revokeStaffInvite(
          orgId: orgId,
          inviteId: newer.invite.inviteId,
        );
        await updates;
      });
    });
  });
}
