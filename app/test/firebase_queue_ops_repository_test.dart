import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:dawr/core/data/callable_client.dart';
import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/core/domain/live_snapshot.dart';
import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/queue_ops/data/firebase_queue_ops_repository.dart';
import 'package:flutter_test/flutter_test.dart';

const _uuid1 = '00000000-0000-4000-8000-000000000001';
const _uuid2 = '00000000-0000-4000-8000-000000000002';

final _baseTime = DateTime.utc(2026, 12, 17, 9, 30);

Map<String, Object?> _ticketJson({
  String ticketId = 'tkt_001',
  String status = 'waiting',
  bool isWalkIn = true,
  String? customerUid,
  String? displayLabel = 'Karim',
  Object? joinedAt,
  Object? calledAt,
  Object? graceExpiresAt,
  Object? servingStartedAt,
  Object? completedAt,
  Object? finalizedAt,
  int? waitDurationSeconds,
  int? serviceDurationSeconds,
  bool reviewed = false,
  Map<String, Object?> extra = const {},
}) => {
  'ticketId': ticketId,
  'queueId': 'que_001',
  'orgId': 'org_001',
  'sessionId': 'ses_001',
  'orgNameAr': 'شؤون الطلاب',
  'orgNameEn': 'Student Affairs',
  'queueNameAr': 'الشهادات',
  'queueNameEn': 'Certificates',
  'ticketNumber': 'A-001',
  'sequenceNumber': 1,
  'isWalkIn': isWalkIn,
  'customerUid': customerUid,
  'displayLabel': displayLabel,
  'status': status,
  'joinedAt': joinedAt ?? _baseTime.toIso8601String(),
  'calledAt': calledAt,
  'graceExpiresAt': graceExpiresAt,
  'servingStartedAt': servingStartedAt,
  'completedAt': completedAt,
  'finalizedAt': finalizedAt,
  'waitDurationSeconds': waitDurationSeconds,
  'serviceDurationSeconds': serviceDurationSeconds,
  'reviewed': reviewed,
  ...extra,
};

Map<String, Object?> _projectionJson({
  String queueId = 'que_001',
  String status = 'open',
  Object? alertThreshold = 3,
  String? activeTicketStatus = 'serving',
  Object? updatedAt,
  Map<String, Object?> extra = const {},
}) => {
  'queueId': queueId,
  'orgId': 'org_001',
  'orgNameAr': 'شؤون الطلاب',
  'orgNameEn': 'Student Affairs',
  'queueNameAr': 'الشهادات',
  'queueNameEn': 'Certificates',
  'status': status,
  'sessionId': 'ses_001',
  'effectiveAvgServiceMinutes': 5.5,
  'alertThreshold': alertThreshold,
  'capacityCap': 100,
  'countedSessionTickets': 12,
  'waitingTicketIds': ['tkt_002', 'tkt_003'],
  'nowServingNumber': 'A-001',
  'activeTicketStatus': activeTicketStatus,
  'updatedAt': updatedAt ?? _baseTime.toIso8601String(),
  ...extra,
};

final class _FakeQueueOpsReadGateway implements QueueOpsReadGateway {
  final projectionController =
      StreamController<LiveSnapshot<PublicQueueProjection?>>.broadcast();
  final ticketsController =
      StreamController<LiveSnapshot<List<Ticket>>>.broadcast();

  String? lastProjectionQueueId;
  ({
    String orgId,
    String queueId,
    String sessionId,
    Set<TicketStatus> statuses,
  })?
  lastTicketsQuery;

  @override
  Stream<LiveSnapshot<PublicQueueProjection?>> watchPublicQueueProjection(
    String queueId,
  ) {
    lastProjectionQueueId = queueId;
    return projectionController.stream;
  }

  @override
  Stream<LiveSnapshot<List<Ticket>>> watchActiveSessionTickets({
    required String orgId,
    required String queueId,
    required String sessionId,
    required Set<TicketStatus> statuses,
  }) {
    lastTicketsQuery = (
      orgId: orgId,
      queueId: queueId,
      sessionId: sessionId,
      statuses: statuses,
    );
    return ticketsController.stream;
  }

  Future<void> dispose() async {
    await projectionController.close();
    await ticketsController.close();
  }
}

void main() {
  group('QueueOps wire parsers', () {
    test('parseTicket handles Firestore Timestamps, completed_auto_closed, and ignores server-only fields', () {
      final localJoined = DateTime(2026, 12, 17, 11, 30);
      final ticket = parseTicket(
        _ticketJson(
          ticketId: '',
          status: 'completed_auto_closed',
          isWalkIn: false,
          customerUid: 'usr_cust_1',
          joinedAt: Timestamp.fromDate(localJoined),
          calledAt: Timestamp.fromDate(
            _baseTime.add(const Duration(minutes: 2)),
          ),
          graceExpiresAt: Timestamp.fromDate(
            _baseTime.add(const Duration(minutes: 5)),
          ),
          servingStartedAt: Timestamp.fromDate(
            _baseTime.add(const Duration(minutes: 3)),
          ),
          completedAt: _baseTime.add(const Duration(hours: 4, minutes: 3)),
          finalizedAt: Timestamp.fromDate(
            _baseTime.add(const Duration(hours: 4, minutes: 3)),
          ),
          waitDurationSeconds: 180,
          serviceDurationSeconds: null,
          reviewed: false,
          extra: {
            'callNonce': 'nonce-should-be-ignored',
            'approachingAlertSent': true,
            'statsDateCairo': '2026-12-17',
            'purgeAt': Timestamp.fromDate(
              _baseTime.add(const Duration(days: 365)),
            ),
            'futureField': {'nested': true},
          },
        ),
        fallbackTicketId: 'tkt_fallback',
      );

      expect(ticket.ticketId, 'tkt_fallback');
      expect(ticket.status, TicketStatus.completedAutoClosed);
      expect(ticket.isWalkIn, isFalse);
      expect(ticket.customerUid, 'usr_cust_1');
      expect(ticket.joinedAt.isUtc, isTrue);
      expect(ticket.joinedAt, localJoined.toUtc());
      expect(ticket.calledAt!.isUtc, isTrue);
      expect(ticket.graceExpiresAt!.isUtc, isTrue);
      expect(ticket.servingStartedAt!.isUtc, isTrue);
      expect(ticket.completedAt!.isUtc, isTrue);
      expect(ticket.finalizedAt!.isUtc, isTrue);
      expect(ticket.waitDurationSeconds, 180);
      expect(ticket.serviceDurationSeconds, isNull);
    });

    test('parseTicket rejects invalid status or malformed timestamp', () {
      expect(
        () => parseTicket(_ticketJson(status: 'unknown_status')),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'code',
            'internal_error',
          ),
        ),
      );
      expect(
        () => parseTicket(_ticketJson(calledAt: 'not-a-timestamp')),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'code',
            'internal_error',
          ),
        ),
      );
      expect(
        () => parseTicket(_ticketJson(extra: {'isWalkIn': 'yes'})),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'code',
            'internal_error',
          ),
        ),
      );
    });

    test('parsePublicQueueProjection parses Timestamp, defaults missing/out-of-range alertThreshold, and ignores unknown fields', () {
      final ts = Timestamp.fromDate(_baseTime);
      final projection = parsePublicQueueProjection(
        _projectionJson(
          queueId: '',
          alertThreshold: 99,
          updatedAt: ts,
          extra: {'unknownFutureKey': 'ignored'},
        ),
        fallbackQueueId: 'que_fallback',
      );
      expect(projection.queueId, 'que_fallback');
      expect(projection.status, QueueStatus.open);
      expect(projection.activeTicketStatus, ActiveTicketStatus.serving);
      expect(projection.alertThreshold, defaultAlertThreshold);
      expect(projection.effectiveAvgServiceMinutes, 5.5);
      expect(projection.waitingTicketIds, ['tkt_002', 'tkt_003']);
      expect(projection.updatedAt.isUtc, isTrue);
      expect(projection.updatedAt, _baseTime);

      final missingThreshold = parsePublicQueueProjection(
        _projectionJson(alertThreshold: null, activeTicketStatus: null),
      );
      expect(missingThreshold.alertThreshold, defaultAlertThreshold);
      expect(missingThreshold.activeTicketStatus, isNull);

      final doubleThreshold = parsePublicQueueProjection(
        _projectionJson(alertThreshold: 4.0),
      );
      expect(doubleThreshold.alertThreshold, 4);
    });
  });

  group('FirebaseQueueOpsRepository commands', () {
    late _FakeQueueOpsReadGateway reads;
    late List<({String name, Map<String, Object?> data, Duration timeout})>
    calls;
    late Object? Function(String name, Map<String, Object?> data) handler;
    late FirebaseQueueOpsRepository repo;

    setUp(() {
      reads = _FakeQueueOpsReadGateway();
      calls = [];
      handler = (_, _) => <String, Object?>{};
      repo = FirebaseQueueOpsRepository.fromGateways(
        reads: reads,
        callableClient: DawrCallableClient.fromInvoker((
          name,
          data,
          timeout,
        ) async {
          calls.add((name: name, data: data, timeout: timeout));
          return handler(name, data);
        }),
        currentUid: () => 'usr_staff_1',
      );
    });

    tearDown(() => reads.dispose());

    test(
      'addWalkInTicket forwards UUID v4 requestId and omits null walkInLabel',
      () async {
        handler = (_, _) => {'ticket': _ticketJson(displayLabel: null)};

        final ticket = await repo.addWalkInTicket(
          requestId: _uuid1,
          orgId: 'org_001',
          queueId: 'que_001',
        );

        expect(ticket.ticketId, 'tkt_001');
        expect(calls.single.name, 'addWalkInTicket');
        expect(calls.single.data, {
          'requestId': _uuid1,
          'orgId': 'org_001',
          'queueId': 'que_001',
        });
        expect(calls.single.data.containsKey('walkInLabel'), isFalse);
        expect(calls.single.timeout, DawrCallableClient.defaultTimeout);
      },
    );

    test(
      'addWalkInTicket forwards walkInLabel and rejects non-UUID requestId',
      () async {
        handler = (_, _) => {'ticket': _ticketJson(displayLabel: 'Mona')};

        final ticket = await repo.addWalkInTicket(
          requestId: _uuid2,
          orgId: 'org_001',
          queueId: 'que_001',
          walkInLabel: 'Mona',
        );
        expect(ticket.displayLabel, 'Mona');
        expect(calls.single.data['walkInLabel'], 'Mona');

        await expectLater(
          () => repo.addWalkInTicket(
            requestId: 'not-a-uuid',
            orgId: 'org_001',
            queueId: 'que_001',
          ),
          throwsA(
            isA<ApiFailure>()
                .having((e) => e.errorCode, 'code', 'invalid_input')
                .having((e) => e.params, 'params', {'field': 'requestId'}),
          ),
        );
      },
    );

    test(
      'transitionQueueStatus sends wire action and decodes response',
      () async {
        handler = (_, _) => {
          'queueId': 'que_001',
          'status': 'closed',
          'sessionId': null,
          'canceledTicketCount': 3,
          'updatedAt': _baseTime.toIso8601String(),
          'extraFutureField': 42,
        };

        final result = await repo.transitionQueueStatus(
          orgId: 'org_001',
          queueId: 'que_001',
          action: QueueTransitionAction.closeCancel,
        );

        expect(calls.single.name, 'transitionQueueStatus');
        expect(calls.single.data, {
          'orgId': 'org_001',
          'queueId': 'que_001',
          'action': 'closeCancel',
        });
        expect(result.status, QueueStatus.closed);
        expect(result.sessionId, isNull);
        expect(result.canceledTicketCount, 3);
        expect(result.updatedAt, _baseTime);
      },
    );

    test(
      'advanceTicket validates callNext vs targeted actions including recall',
      () async {
        handler = (_, data) => {
          'ticket': _ticketJson(
            status: 'called',
            calledAt: _baseTime.toIso8601String(),
          ),
          'queueStatus': 'open',
          'effectiveAvgServiceMinutes': 4.5,
          'ignored': true,
        };

        final called = await repo.advanceTicket(
          orgId: 'org_001',
          queueId: 'que_001',
          action: AdvanceAction.callNext,
          requestId: _uuid1,
        );
        expect(called.ticket.status, TicketStatus.called);
        expect(called.effectiveAvgServiceMinutes, 4.5);
        expect(calls.last.data, {
          'orgId': 'org_001',
          'queueId': 'que_001',
          'action': 'callNext',
          'requestId': _uuid1,
        });
        expect(calls.last.data.containsKey('ticketId'), isFalse);

        // Recall sends ticketId and omits requestId.
        final recalled = await repo.advanceTicket(
          orgId: 'org_001',
          queueId: 'que_001',
          action: AdvanceAction.recall,
          ticketId: 'tkt_009',
        );
        expect(recalled.queueStatus, QueueStatus.open);
        expect(calls.last.data, {
          'orgId': 'org_001',
          'queueId': 'que_001',
          'action': 'recall',
          'ticketId': 'tkt_009',
        });
        expect(calls.last.data.containsKey('requestId'), isFalse);

        // Rejects ticketId on callNext and missing/bad requestId on callNext.
        await expectLater(
          () => repo.advanceTicket(
            orgId: 'org_001',
            queueId: 'que_001',
            action: AdvanceAction.callNext,
            requestId: _uuid1,
            ticketId: 'tkt_001',
          ),
          throwsA(
            isA<ApiFailure>()
                .having((e) => e.errorCode, 'code', 'invalid_input')
                .having((e) => e.params, 'params', {'field': 'ticketId'}),
          ),
        );
        await expectLater(
          () => repo.advanceTicket(
            orgId: 'org_001',
            queueId: 'que_001',
            action: AdvanceAction.callNext,
            requestId: 'bad',
          ),
          throwsA(
            isA<ApiFailure>()
                .having((e) => e.errorCode, 'code', 'invalid_input')
                .having((e) => e.params, 'params', {'field': 'requestId'}),
          ),
        );

        // Rejects requestId or missing ticketId on targeted actions.
        await expectLater(
          () => repo.advanceTicket(
            orgId: 'org_001',
            queueId: 'que_001',
            action: AdvanceAction.recall,
            ticketId: 'tkt_001',
            requestId: _uuid2,
          ),
          throwsA(
            isA<ApiFailure>()
                .having((e) => e.errorCode, 'code', 'invalid_input')
                .having((e) => e.params, 'params', {'field': 'requestId'}),
          ),
        );
        await expectLater(
          () => repo.advanceTicket(
            orgId: 'org_001',
            queueId: 'que_001',
            action: AdvanceAction.startServing,
          ),
          throwsA(
            isA<ApiFailure>()
                .having((e) => e.errorCode, 'code', 'invalid_input')
                .having((e) => e.params, 'params', {'field': 'ticketId'}),
          ),
        );
      },
    );

    test('surfaces server race rejections as canonical ApiFailures', () async {
      for (final code in [
        'invalid_ticket_state',
        'active_slot_occupied',
        'recall_session_closed',
        'serving_ticket_active',
        'queue_empty',
      ]) {
        handler = (_, _) => throw FirebaseFunctionsException(
          message: 'sensitive raw detail',
          code: 'failed-precondition',
          details: {'errorCode': code},
        );
        await expectLater(
          () => repo.advanceTicket(
            orgId: 'org_001',
            queueId: 'que_001',
            action: AdvanceAction.recall,
            ticketId: 'tkt_001',
          ),
          throwsA(
            isA<ApiFailure>().having((e) => e.errorCode, 'errorCode', code),
          ),
        );
      }
    });
  });

  group('FirebaseQueueOpsRepository streams', () {
    late _FakeQueueOpsReadGateway reads;
    late bool isCustomer;
    late String? uid;
    late FirebaseQueueOpsRepository repo;

    setUp(() {
      reads = _FakeQueueOpsReadGateway();
      isCustomer = false;
      uid = 'usr_staff_1';
      repo = FirebaseQueueOpsRepository.fromGateways(
        reads: reads,
        callableClient: DawrCallableClient.fromInvoker(
          (_, _, _) async => <String, Object?>{},
        ),
        currentUid: () => uid,
        isCustomer: () => isCustomer,
      );
    });

    tearDown(() => reads.dispose());

    test('watchPublicQueueProjection waits on cached-null until timeout then reports service_unavailable', () async {
      final emitted = <LiveSnapshot<PublicQueueProjection>>[];
      final errors = <Object>[];
      final sub = repo
          .watchPublicQueueProjection('que_001')
          .listen(emitted.add, onError: errors.add);
      addTearDown(sub.cancel);

      reads.projectionController.add(
        const LiveSnapshot(null, isFromCache: true, serverAttempted: false),
      );
      await Future<void>.delayed(Duration.zero);
      expect(emitted, isEmpty);
      expect(errors, isEmpty);

      reads.projectionController.add(
        const LiveSnapshot(null, isFromCache: true, serverAttempted: true),
      );
      await Future<void>.delayed(Duration.zero);
      expect(
        errors.single,
        isA<ApiFailure>().having(
          (e) => e.errorCode,
          'code',
          'service_unavailable',
        ),
      );
    });

    test('watchPublicQueueProjection reports not_found on server-null and preserves cache metadata', () async {
      final emitted = <LiveSnapshot<PublicQueueProjection>>[];
      final errors = <Object>[];
      final sub = repo
          .watchPublicQueueProjection('que_001')
          .listen(emitted.add, onError: errors.add);
      addTearDown(sub.cancel);

      final projection = parsePublicQueueProjection(_projectionJson());
      reads.projectionController.add(
        LiveSnapshot(projection, isFromCache: true, serverAttempted: false),
      );
      reads.projectionController.add(LiveSnapshot.server(projection));
      reads.projectionController.add(const LiveSnapshot.server(null));
      await Future<void>.delayed(Duration.zero);

      expect(emitted.length, 2);
      expect(emitted[0].isFromCache, isTrue);
      expect(emitted[0].serverAttempted, isFalse);
      expect(emitted[1].isFromCache, isFalse);
      expect(emitted[1].serverAttempted, isTrue);
      expect(
        errors.single,
        isA<ApiFailure>().having((e) => e.errorCode, 'code', 'not_found'),
      );
    });

    test('watchActiveSessionTickets validates auth/inputs and maps permission-denied', () async {
      uid = null;
      await expectLater(
        repo.watchActiveSessionTickets(
          orgId: 'org_001',
          queueId: 'que_001',
          sessionId: 'ses_001',
          statuses: {TicketStatus.waiting},
        ),
        emitsError(
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'code',
            'unauthenticated',
          ),
        ),
      );

      uid = 'usr_staff_1';
      for (final bad in [
        <TicketStatus>{},
        {TicketStatus.completed},
      ]) {
        await expectLater(
          repo.watchActiveSessionTickets(
            orgId: 'org_001',
            queueId: 'que_001',
            sessionId: 'ses_001',
            statuses: bad,
          ),
          emitsError(
            isA<ApiFailure>().having(
              (e) => e.errorCode,
              'code',
              'invalid_input',
            ),
          ),
        );
      }

      final staffErrors = <Object>[];
      final staffSub = repo
          .watchActiveSessionTickets(
            orgId: 'org_001',
            queueId: 'que_001',
            sessionId: 'ses_001',
            statuses: allowedDeskTicketStatuses,
          )
          .listen((_) {}, onError: staffErrors.add);
      reads.ticketsController.addError(
        FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'),
      );
      await Future<void>.delayed(Duration.zero);
      await staffSub.cancel();
      expect(
        staffErrors.single,
        isA<ApiFailure>().having(
          (e) => e.errorCode,
          'code',
          'forbidden_org_access',
        ),
      );

      isCustomer = true;
      final customerErrors = <Object>[];
      final customerSub = repo
          .watchActiveSessionTickets(
            orgId: 'org_001',
            queueId: 'que_001',
            sessionId: 'ses_001',
            statuses: {TicketStatus.waiting},
          )
          .listen((_) {}, onError: customerErrors.add);
      reads.ticketsController.addError(
        FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'),
      );
      await Future<void>.delayed(Duration.zero);
      await customerSub.cancel();
      expect(
        customerErrors.single,
        isA<ApiFailure>().having((e) => e.errorCode, 'code', 'forbidden_role'),
      );
    });
  });
}
