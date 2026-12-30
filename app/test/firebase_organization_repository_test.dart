import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dawr/core/data/callable_client.dart';
import 'package:dawr/core/data/firestore_snapshot.dart';
import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/core/domain/field_patch.dart';
import 'package:dawr/core/domain/live_snapshot.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/organization/data/firebase_organization_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/provider_fixture.dart';

void main() {
  final t0 = DateTime.utc(2026, 12, 20, 10, 0, 0);
  final t1 = DateTime.utc(2026, 12, 20, 11, 0, 0);
  final expiresFuture = DateTime.utc(2026, 12, 27, 10, 0, 0);

  Map<String, Object?> orgDto({
    String orgId = 'org_1',
    String adminUid = 'admin_1',
    String? nameAr = 'شؤون الطلاب',
    String? nameEn = 'Student Affairs',
    String category = 'university_office',
    int activeQueueCount = 1,
    int staffCount = 0,
  }) => {
    'orgId': orgId,
    'nameAr': nameAr,
    'nameEn': nameEn,
    'category': category,
    'adminUid': adminUid,
    'activeQueueCount': activeQueueCount,
    'staffCount': staffCount,
    'createdAt': t0.toIso8601String(),
    'updatedAt': t1.toIso8601String(),
    'unknownFutureField': {'ignored': true},
  };

  Map<String, Object?> queueDto({
    String queueId = 'que_1',
    String orgId = 'org_1',
    String? nameAr = 'شباك الشهادات',
    String? nameEn = 'Certificates',
    String prefix = 'A',
    String status = 'closed',
    bool archived = false,
    int? capacityCap = 100,
    num effectiveAvgServiceMinutes = 5,
  }) => {
    'queueId': queueId,
    'orgId': orgId,
    'nameAr': nameAr,
    'nameEn': nameEn,
    'prefix': prefix,
    'fallbackCode': 'K7M4P9',
    'qrUrl': 'https://dawr-prod.web.app/q/K7M4P9',
    'status': status,
    'archived': archived,
    'defaultServiceMinutes': 5,
    'alertThreshold': 2,
    'graceTimerMinutes': 3,
    'capacityCap': capacityCap,
    'effectiveAvgServiceMinutes': effectiveAvgServiceMinutes,
    'currentSessionId': null,
    'createdAt': t0.toIso8601String(),
    'updatedAt': t1.toIso8601String(),
    'extraServerKey': 123,
  };

  Map<String, Object?> staffDto({
    String uid = 'staff_1',
    String displayName = 'Tarek Mansour',
    List<String> assignedQueueIds = const ['que_1'],
  }) => {
    'uid': uid,
    'displayName': displayName,
    'memberRole': 'staff',
    'assignedQueueIds': assignedQueueIds,
    'joinedAt': t0.toIso8601String(),
    'futureField': 'ignored',
  };

  Map<String, Object?> inviteDto({
    String inviteId = 'inv_1',
    String orgId = 'org_1',
    String inviteCode = 'W4K9R2NP',
    String? email = 'clerk@example.com',
    List<String> assignedQueueIds = const ['que_1'],
    String status = 'pending',
    DateTime? expiresAt,
    DateTime? createdAt,
  }) => {
    'inviteId': inviteId,
    'orgId': orgId,
    'inviteCode': inviteCode,
    'email': email,
    'assignedQueueIds': assignedQueueIds,
    'status': status,
    'expiresAt': (expiresAt ?? expiresFuture).toIso8601String(),
    'createdAt': (createdAt ?? t0).toIso8601String(),
    'extraField': true,
  };

  ({
    FirebaseOrganizationRepository repo,
    _StubOrgReadGateway reads,
    List<({String name, Map<String, Object?> data, Duration timeout})> calls,
  })
  buildHarness({
    Future<Object?> Function(
      String name,
      Map<String, Object?> data,
      Duration timeout,
    )?
    handler,
    String? Function()? currentUid,
    bool Function()? isCustomer,
    bool Function()? isOffline,
    DateTime Function()? now,
  }) {
    final calls =
        <({String name, Map<String, Object?> data, Duration timeout})>[];
    final reads = _StubOrgReadGateway();
    final repo = FirebaseOrganizationRepository.fromGateways(
      reads: reads,
      currentUid: currentUid ?? () => 'admin_1',
      isCustomer: isCustomer,
      now: now ?? () => t1,
      callableClient: DawrCallableClient.fromInvoker((name, data, timeout) {
        calls.add((name: name, data: data, timeout: timeout));
        return handler?.call(name, data, timeout) ?? Future.value({});
      }, isOffline: isOffline),
    );
    addTearDown(reads.dispose);
    return (repo: repo, reads: reads, calls: calls);
  }

  group('combineLiveSnapshots', () {
    test('waits for both streams and combines isFromCache (OR) and serverAttempted (AND)', () async {
      final a = StreamController<LiveSnapshot<String>>.broadcast();
      final b = StreamController<LiveSnapshot<int>>.broadcast();
      addTearDown(() async {
        await a.close();
        await b.close();
      });

      final events = <LiveSnapshot<(String, int)>>[];
      final sub = combineLiveSnapshots(
        a.stream,
        b.stream,
        (first, second) => (first, second),
      ).listen(events.add);
      addTearDown(sub.cancel);

      // First arrives alone -> nothing emitted yet.
      a.add(
        const LiveSnapshot('org', isFromCache: true, serverAttempted: false),
      );
      await pumpEventQueue();
      expect(events, isEmpty);

      // Second arrives from server -> still cached & NOT serverAttempted overall.
      b.add(const LiveSnapshot(1, isFromCache: false, serverAttempted: true));
      await pumpEventQueue();
      expect(events, hasLength(1));
      expect(events.last.data, ('org', 1));
      expect(events.last.isFromCache, isTrue);
      expect(events.last.serverAttempted, isFalse);

      // First attempts server sync (still cached, e.g. timeout) -> serverAttempted flips true, still cached.
      a.add(
        const LiveSnapshot('org', isFromCache: true, serverAttempted: true),
      );
      await pumpEventQueue();
      expect(events.last.isFromCache, isTrue);
      expect(events.last.serverAttempted, isTrue);

      // First confirms fresh server data -> both fresh & attempted.
      a.add(
        const LiveSnapshot('org2', isFromCache: false, serverAttempted: true),
      );
      await pumpEventQueue();
      expect(events.last.data, ('org2', 1));
      expect(events.last.isFromCache, isFalse);
      expect(events.last.serverAttempted, isTrue);

      // Second briefly drops back to cache -> combined reflects cache again.
      b.add(const LiveSnapshot(2, isFromCache: true, serverAttempted: true));
      await pumpEventQueue();
      expect(events.last.isFromCache, isTrue);
      expect(events.last.serverAttempted, isTrue);
    });

    test(
      'propagates error immediately and cancels sibling subscription',
      () async {
        final a = StreamController<LiveSnapshot<String>>();
        final b = StreamController<LiveSnapshot<int>>();
        var bCanceled = false;
        b.onCancel = () {
          bCanceled = true;
        };

        final errors = <Object>[];
        var done = false;
        combineLiveSnapshots(
          a.stream,
          b.stream,
          (x, y) => '$x:$y',
        ).listen((_) {}, onError: errors.add, onDone: () => done = true);

        a.addError(const ApiFailure(errorCode: 'forbidden_org_access'));
        await pumpEventQueue();

        expect(bCanceled, isTrue);
        expect(done, isTrue);
        expect(
          errors.single,
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'errorCode',
            'forbidden_org_access',
          ),
        );
        await a.close();
        await b.close();
      },
    );
  });

  group('Wire decoders', () {
    test('parse Organization, QueueConfig, StaffMember, StaffInvite ignoring unknown fields', () {
      final org = parseOrganization(orgDto());
      expect(org.orgId, 'org_1');
      expect(org.category, OrganizationCategory.universityOffice);
      expect(org.createdAt.isUtc, isTrue);

      final queue = parseQueueConfig(
        queueDto(effectiveAvgServiceMinutes: 7, status: 'draining'),
      );
      expect(queue.status, QueueStatus.draining);
      expect(queue.effectiveAvgServiceMinutes, 7.0);
      expect(queue.createdAt.isUtc, isTrue);

      final tsQueue = parseQueueConfig({
        ...queueDto(),
        'createdAt': Timestamp.fromDate(t0),
        'updatedAt': Timestamp.fromDate(t1),
      });
      expect(tsQueue.createdAt, t0);
      expect(tsQueue.updatedAt, t1);

      final member = parseStaffMember(staffDto(displayName: ''));
      expect(member.uid, 'staff_1');
      expect(member.displayName, '');
      expect(member.assignedQueueIds, ['que_1']);

      final invite = parseStaffInvite(inviteDto(email: 'clerk@example.com'));
      expect(invite.inviteId, 'inv_1');
      expect(invite.email, 'clerk@example.com');
      expect(parseStaffInvite(inviteDto(email: '')).email, isNull);
      expect(invite.status, StaffInviteStatus.pending);
    });

    test('rejects malformed payloads with internal_error', () {
      expect(
        () => parseOrganization({...orgDto(), 'category': 'unknown'}),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'code',
            'internal_error',
          ),
        ),
      );
      expect(
        () => parseQueueConfig({...queueDto(), 'archived': 'false'}),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'code',
            'internal_error',
          ),
        ),
      );
      expect(
        () => parseStaffInvite({...inviteDto(), 'status': 'bogus'}),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'code',
            'internal_error',
          ),
        ),
      );
    });
  });

  group('FirebaseOrganizationRepository Callable routing (API-04..API-14)', () {
    test('routes API-04, API-05 (FieldPatch), API-06 with exact payloads and 15s timeout', () async {
      final h = buildHarness(
        handler: (name, data, timeout) async => switch (name) {
          'createOrganization' ||
          'updateOrganization' => {'organization': orgDto()},
          'deleteOrganization' => {
            'deleted': true,
            'removedStaffCount': 2,
            'archivedQueueCount': 1,
          },
          _ => {},
        },
      );

      final reqId = requestId(4);
      await h.repo.createOrganization(
        requestId: reqId,
        nameEn: 'Student Affairs',
        category: OrganizationCategory.universityOffice,
      );
      expect(h.calls.last.name, 'createOrganization');
      expect(h.calls.last.timeout, DawrCallableClient.defaultTimeout);
      expect(h.calls.last.data, {
        'requestId': reqId,
        'nameEn': 'Student Affairs',
        'category': 'university_office',
      });
      expect(h.calls.last.data.containsKey('nameAr'), isFalse);

      // FieldPatch: omit nameEn, clear nameAr explicitly with null.
      await h.repo.updateOrganization(
        orgId: 'org_1',
        nameAr: const FieldPatch.set(null),
        category: OrganizationCategory.clinic,
      );
      expect(h.calls.last.name, 'updateOrganization');
      expect(h.calls.last.data.containsKey('nameAr'), isTrue);
      expect(h.calls.last.data['nameAr'], isNull);
      expect(h.calls.last.data.containsKey('nameEn'), isFalse);
      expect(h.calls.last.data['category'], 'clinic');

      final deleted = await h.repo.deleteOrganization(
        orgId: 'org_1',
        confirmPhrase: 'DELETE',
      );
      expect(h.calls.last.name, 'deleteOrganization');
      expect(deleted.removedStaffCount, 2);
      expect(deleted.archivedQueueCount, 1);
    });

    test('API-07 uses 30s timeout, forwards requestId, and treats non-true emailSent as false', () async {
      Object? serverEmailSent = false;
      final h = buildHarness(
        handler: (name, data, timeout) async => {
          'invite': inviteDto(),
          'emailSent': ?serverEmailSent,
        },
      );

      final reqId = requestId(7);
      final failed = await h.repo.createStaffInvite(
        requestId: reqId,
        orgId: 'org_1',
        assignedQueueIds: const ['que_1'],
        email: 'clerk@example.com',
      );
      expect(h.calls.last.name, 'createStaffInvite');
      expect(h.calls.last.timeout, const Duration(seconds: 30));
      expect(h.calls.last.data['requestId'], reqId);
      expect(failed.emailSent, isFalse);

      serverEmailSent = null;
      final missing = await h.repo.createStaffInvite(
        requestId: reqId,
        orgId: 'org_1',
        assignedQueueIds: const ['que_1'],
      );
      expect(missing.emailSent, isFalse);

      serverEmailSent = true;
      final sent = await h.repo.createStaffInvite(
        requestId: reqId,
        orgId: 'org_1',
        assignedQueueIds: const ['que_1'],
        email: 'clerk@example.com',
      );
      expect(sent.emailSent, isTrue);
    });

    test(
      'routes API-08..API-10 and API-11..API-14 with FieldPatch and requestId',
      () async {
        final h = buildHarness(
          handler: (name, data, timeout) async => switch (name) {
            'redeemStaffInvite' => {
              'organization': orgDto(staffCount: 1),
              'assignedQueueIds': ['que_1'],
            },
            'manageStaffMember' => {'staffMember': staffDto()},
            'createQueue' || 'updateQueueConfig' => {'queue': queueDto()},
            'regenerateQueueCode' => {
              'queueId': 'que_1',
              'fallbackCode': 'N8T3Q6',
              'qrUrl': 'https://dawr-prod.web.app/q/N8T3Q6',
              'updatedAt': t1.toIso8601String(),
            },
            'archiveQueue' => {
              'queueId': 'que_1',
              'archived': true,
              'updatedAt': t1.toIso8601String(),
            },
            _ => {},
          },
        );

        await h.repo.revokeStaffInvite(orgId: 'org_1', inviteId: 'inv_1');
        expect(h.calls.last.name, 'revokeStaffInvite');
        expect(h.calls.last.data, {'orgId': 'org_1', 'inviteId': 'inv_1'});

        final redeemed = await h.repo.redeemStaffInvite('w4k9r2np');
        expect(h.calls.last.name, 'redeemStaffInvite');
        expect(redeemed.assignedQueueIds, ['que_1']);

        await h.repo.assignStaffQueues(
          orgId: 'org_1',
          staffUid: 'staff_1',
          assignedQueueIds: const ['que_1'],
        );
        expect(h.calls.last.data, {
          'orgId': 'org_1',
          'staffUid': 'staff_1',
          'action': 'assignQueues',
          'assignedQueueIds': ['que_1'],
        });

        await h.repo.removeStaffMember(orgId: 'org_1', staffUid: 'staff_1');
        expect(h.calls.last.data, {
          'orgId': 'org_1',
          'staffUid': 'staff_1',
          'action': 'remove',
        });

        final qReqId = requestId(11);
        await h.repo.createQueue(
          requestId: qReqId,
          orgId: 'org_1',
          nameEn: 'Certificates',
          alertThreshold: 3,
        );
        expect(h.calls.last.name, 'createQueue');
        expect(h.calls.last.timeout, DawrCallableClient.defaultTimeout);
        expect(h.calls.last.data, {
          'requestId': qReqId,
          'orgId': 'org_1',
          'nameEn': 'Certificates',
          'alertThreshold': 3,
        });

        await h.repo.updateQueueConfig(
          orgId: 'org_1',
          queueId: 'que_1',
          nameAr: const FieldPatch.set(null),
          capacityCap: const FieldPatch.set(null),
          graceTimerMinutes: 4,
        );
        expect(h.calls.last.name, 'updateQueueConfig');
        expect(h.calls.last.data.containsKey('nameAr'), isTrue);
        expect(h.calls.last.data['nameAr'], isNull);
        expect(h.calls.last.data.containsKey('nameEn'), isFalse);
        expect(h.calls.last.data.containsKey('capacityCap'), isTrue);
        expect(h.calls.last.data['capacityCap'], isNull);
        expect(h.calls.last.data['graceTimerMinutes'], 4);

        final rotated = await h.repo.regenerateQueueCode(
          orgId: 'org_1',
          queueId: 'que_1',
        );
        expect(rotated.fallbackCode, 'N8T3Q6');

        final archived = await h.repo.archiveQueue(
          orgId: 'org_1',
          queueId: 'que_1',
        );
        expect(archived.queueId, 'que_1');
      },
    );

    test('rejects offline mutations with service_unavailable and zero queued calls', () async {
      final h = buildHarness(isOffline: () => true);
      await expectApiFailure(
        () => h.repo.createQueue(
          requestId: requestId(11),
          orgId: 'org_1',
          nameEn: 'Offline',
        ),
        'service_unavailable',
      );
      expect(h.calls, isEmpty);
    });
  });

  group('FirebaseOrganizationRepository composed streams (API-25, API-26)', () {
    test(
      'API-25 picks exact QR-13 / QR-14 / QR-15 query and combines freshness',
      () async {
        var uid = 'admin_1';
        final h = buildHarness(currentUid: () => uid);

        final adminEvents = <LiveSnapshot<OrganizationAndQueues>>[];
        final subAdmin = h.repo
            .watchOrganizationAndQueues('org_1')
            .listen(adminEvents.add);
        addTearDown(subAdmin.cancel);

        h.reads.org.add(
          LiveSnapshot(
            parseOrganization(orgDto(adminUid: 'admin_1')),
            isFromCache: true,
            serverAttempted: false,
          ),
        );
        await pumpEventQueue();
        expect(h.reads.lastQueueQuery, const AdminActiveQueuesQuery('org_1'));
        expect(adminEvents, isEmpty);

        h.reads.queues.add(
          LiveSnapshot(
            [parseQueueConfig(queueDto())],
            isFromCache: false,
            serverAttempted: true,
          ),
        );
        await pumpEventQueue();
        expect(adminEvents.last.isFromCache, isTrue);
        expect(adminEvents.last.serverAttempted, isFalse);

        h.reads.org.add(
          LiveSnapshot(
            parseOrganization(orgDto(adminUid: 'admin_1')),
            isFromCache: false,
            serverAttempted: true,
          ),
        );
        await pumpEventQueue();
        expect(adminEvents.last.isFromCache, isFalse);
        expect(adminEvents.last.serverAttempted, isTrue);
        await subAdmin.cancel();

        // Admin with includeArchived: true -> QR-14.
        final subAll = h.repo
            .watchOrganizationAndQueues('org_1', includeArchived: true)
            .listen((_) {});
        addTearDown(subAll.cancel);
        h.reads.org.add(
          LiveSnapshot.server(parseOrganization(orgDto(adminUid: 'admin_1'))),
        );
        await pumpEventQueue();
        expect(h.reads.lastQueueQuery, const AdminAllQueuesQuery('org_1'));
        await subAll.cancel();

        // Staff ALWAYS gets QR-15 even if includeArchived: true.
        uid = 'staff_1';
        final subStaff = h.repo
            .watchOrganizationAndQueues('org_1', includeArchived: true)
            .listen((_) {});
        addTearDown(subStaff.cancel);
        h.reads.org.add(
          LiveSnapshot.server(parseOrganization(orgDto(adminUid: 'admin_1'))),
        );
        await pumpEventQueue();
        expect(
          h.reads.lastQueueQuery,
          const StaffAssignedQueuesQuery('org_1', staffUid: 'staff_1'),
        );
      },
    );

    test('API-25 maps permission-denied to forbidden_org_access or forbidden_role for Customer', () async {
      final stranger = buildHarness(
        currentUid: () => 'stranger_1',
        isCustomer: () => false,
      );
      final strangerErrors = expectStreamFailure(
        stranger.repo.watchOrganizationAndQueues('org_1'),
        'forbidden_org_access',
      );
      stranger.reads.org.addError(
        FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'),
      );
      await strangerErrors;

      final customer = buildHarness(
        currentUid: () => 'cust_1',
        isCustomer: () => true,
      );
      final customerErrors = expectStreamFailure(
        customer.repo.watchOrganizationAndQueues('org_1'),
        'forbidden_role',
      );
      customer.reads.org.addError(
        FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'),
      );
      await customerErrors;
    });

    test('API-25 fails service_unavailable when cached org is null after server timeout', () async {
      final h = buildHarness();
      final errors = <Object>[];
      final sub = h.repo
          .watchOrganizationAndQueues('org_1')
          .listen((_) {}, onError: errors.add);
      addTearDown(sub.cancel);

      h.reads.org.add(
        const LiveSnapshot(null, isFromCache: true, serverAttempted: false),
      );
      await pumpEventQueue();
      expect(errors, isEmpty);

      h.reads.org.add(
        const LiveSnapshot(null, isFromCache: true, serverAttempted: true),
      );
      await pumpEventQueue();
      expect(
        errors.single,
        isA<ApiFailure>().having(
          (e) => e.errorCode,
          'code',
          'service_unavailable',
        ),
      );
    });

    test(
      'API-25 waits for server when cached org is null, then fails not_found',
      () async {
        final h = buildHarness();
        final errors = <Object>[];
        final sub = h.repo
            .watchOrganizationAndQueues('org_1')
            .listen((_) {}, onError: errors.add);
        addTearDown(sub.cancel);

        h.reads.org.add(
          const LiveSnapshot(null, isFromCache: true, serverAttempted: false),
        );
        await pumpEventQueue();
        expect(errors, isEmpty);

        h.reads.org.add(
          const LiveSnapshot(null, isFromCache: false, serverAttempted: true),
        );
        await pumpEventQueue();
        expect(
          errors.single,
          isA<ApiFailure>().having((e) => e.errorCode, 'code', 'not_found'),
        );
      },
    );

    test(
      'API-26 filters expired pending invites and combines cache freshness',
      () async {
        final h = buildHarness(now: () => t1);
        final events = <LiveSnapshot<OrganizationTeam>>[];
        final sub = h.repo.watchOrganizationTeam('org_1').listen(events.add);
        addTearDown(sub.cancel);

        h.reads.members.add(
          LiveSnapshot(
            [parseStaffMember(staffDto())],
            isFromCache: true,
            serverAttempted: false,
          ),
        );
        h.reads.invites.add(
          LiveSnapshot(
            [
              parseStaffInvite(
                inviteDto(inviteId: 'inv_active', expiresAt: expiresFuture),
              ),
              parseStaffInvite(
                inviteDto(inviteId: 'inv_expired', expiresAt: t1),
              ),
            ],
            isFromCache: false,
            serverAttempted: true,
          ),
        );
        await pumpEventQueue();

        expect(events, hasLength(1));
        expect(events.last.isFromCache, isTrue);
        expect(events.last.serverAttempted, isFalse);
        expect(events.last.data.pendingInvites.map((i) => i.inviteId), [
          'inv_active',
        ]);

        h.reads.members.add(
          LiveSnapshot(
            [parseStaffMember(staffDto())],
            isFromCache: false,
            serverAttempted: true,
          ),
        );
        await pumpEventQueue();
        expect(events.last.isFromCache, isFalse);
        expect(events.last.serverAttempted, isTrue);
      },
    );

    test(
      'API-25 and API-26 fail with unauthenticated when signed out',
      () async {
        final h = buildHarness(currentUid: () => null);
        await expectStreamFailure(
          h.repo.watchOrganizationAndQueues('org_1'),
          'unauthenticated',
        );
        await expectStreamFailure(
          h.repo.watchOrganizationTeam('org_1'),
          'unauthenticated',
        );
      },
    );
  });
}

final class _StubOrgReadGateway implements OrganizationReadGateway {
  final org = StreamController<LiveSnapshot<Organization?>>.broadcast();
  final queues = StreamController<LiveSnapshot<List<QueueConfig>>>.broadcast();
  final members = StreamController<LiveSnapshot<List<StaffMember>>>.broadcast();
  final invites = StreamController<LiveSnapshot<List<StaffInvite>>>.broadcast();
  OrganizationQueueQuery? lastQueueQuery;

  @override
  Stream<LiveSnapshot<Organization?>> watchOrganization(String orgId) =>
      org.stream;

  @override
  Stream<LiveSnapshot<List<QueueConfig>>> watchQueues(
    OrganizationQueueQuery query,
  ) {
    lastQueueQuery = query;
    return queues.stream;
  }

  @override
  Stream<LiveSnapshot<List<StaffMember>>> watchStaffMembers(String orgId) =>
      members.stream;

  @override
  Stream<LiveSnapshot<List<StaffInvite>>> watchPendingStaffInvites(
    String orgId,
  ) => invites.stream;

  Future<void> dispose() async {
    await org.close();
    await queues.close();
    await members.close();
    await invites.close();
  }
}
