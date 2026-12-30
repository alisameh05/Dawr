import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dawr/core/data/callable_client.dart';
import 'package:dawr/core/data/ticket_wire.dart';
import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/core/domain/live_snapshot.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/customer_ticket/data/firebase_customer_ticket_repository.dart';
import 'package:flutter_test/flutter_test.dart';

final _baseTime = DateTime.utc(2026, 12, 17, 9, 30);

Map<String, Object?> _ticketJson({
  String ticketId = 'tkt_001',
  String queueId = 'que_001',
  String status = 'waiting',
  bool isWalkIn = false,
  String? customerUid = 'cust_1',
  String? displayLabel = 'Nour',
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
  'queueId': queueId,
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
  Object? alertThreshold = 2,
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
  'effectiveAvgServiceMinutes': 5.0,
  'alertThreshold': alertThreshold,
  'capacityCap': 100,
  'countedSessionTickets': 1,
  'waitingTicketIds': ['tkt_001'],
  'nowServingNumber': null,
  'activeTicketStatus': null,
  'updatedAt': _baseTime.toIso8601String(),
  ...extra,
};

Map<String, Object?> _previewJson({
  String queueId = 'que_001',
  String status = 'open',
  String? existingTicketId,
  Map<String, Object?> extra = const {},
}) => {
  'queueId': queueId,
  'orgId': 'org_001',
  'orgNameAr': 'شؤون الطلاب',
  'orgNameEn': 'Student Affairs',
  'queueNameAr': 'الشهادات',
  'queueNameEn': 'Certificates',
  'status': status,
  'waitingCount': 3,
  'hasActiveTicket': true,
  'effectiveAvgServiceMinutes': 4.5,
  'capacityCap': 50,
  'countedSessionTickets': 12,
  'existingTicketId': existingTicketId,
  ...extra,
};

final class _FakeCustomerTicketReadGateway
    implements CustomerTicketReadGateway {
  final activeController =
      StreamController<LiveSnapshot<List<Ticket>>>.broadcast();
  final Map<String, StreamController<LiveSnapshot<PublicQueueProjection?>>>
  projectionControllers = {};

  int activeWatchCount = 0;
  int projectionWatchCount = 0;
  int historyCallCount = 0;
  int? lastPageSize;
  Object? lastStartAfterCursor;
  List<TicketHistoryReadDoc> nextHistoryDocs = const [];
  bool nextHistoryIsFromCache = false;
  Object? historyError;

  StreamController<LiveSnapshot<PublicQueueProjection?>> controllerFor(
    String queueId,
  ) => projectionControllers.putIfAbsent(
    queueId,
    StreamController<LiveSnapshot<PublicQueueProjection?>>.broadcast,
  );

  @override
  Stream<LiveSnapshot<List<Ticket>>> watchCustomerActiveTickets(
    String customerUid,
  ) {
    activeWatchCount++;
    return activeController.stream;
  }

  @override
  Stream<LiveSnapshot<PublicQueueProjection?>> watchPublicQueueProjection(
    String queueId,
  ) {
    projectionWatchCount++;
    return controllerFor(queueId).stream;
  }

  @override
  Future<TicketHistoryReadResult> listCustomerTicketHistory({
    required String customerUid,
    required int pageSize,
    Object? startAfterCursor,
  }) async {
    historyCallCount++;
    lastPageSize = pageSize;
    lastStartAfterCursor = startAfterCursor;
    if (historyError != null) throw historyError!;
    return (docs: nextHistoryDocs, isFromCache: nextHistoryIsFromCache);
  }

  Future<void> dispose() async {
    await activeController.close();
    for (final c in projectionControllers.values) {
      await c.close();
    }
  }
}

void main() {
  late _FakeCustomerTicketReadGateway reads;
  late List<({String name, Map<String, Object?> data, Duration timeout})> calls;
  late Future<Object?> Function(String, Map<String, Object?>, Duration)
  responder;
  String? currentUid;
  var offline = false;
  late FirebaseCustomerTicketRepository repo;

  setUp(() {
    reads = _FakeCustomerTicketReadGateway();
    calls = [];
    currentUid = 'cust_1';
    offline = false;
    responder = (name, data, timeout) async => const <String, Object?>{};
    repo = FirebaseCustomerTicketRepository.fromGateways(
      reads: reads,
      callableClient: DawrCallableClient.fromInvoker((name, data, timeout) {
        calls.add((name: name, data: data, timeout: timeout));
        return responder(name, data, timeout);
      }, isOffline: () => offline),
      currentUid: () => currentUid,
    );
  });

  tearDown(() => reads.dispose());

  group('wire decoding', () {
    test('parseQueuePreview decodes fields and ignores unknown keys', () {
      final preview = parseQueuePreview(
        _previewJson(
          existingTicketId: 'tkt_existing',
          extra: {'futureField': 'ignored'},
        ),
      );
      expect(preview.queueId, 'que_001');
      expect(preview.orgId, 'org_001');
      expect(preview.status, QueueStatus.open);
      expect(preview.waitingCount, 3);
      expect(preview.hasActiveTicket, isTrue);
      expect(preview.effectiveAvgServiceMinutes, 4.5);
      expect(preview.capacityCap, 50);
      expect(preview.countedSessionTickets, 12);
      expect(preview.existingTicketId, 'tkt_existing');
    });

    test('parseQueuePreview rejects unknown status', () {
      expect(
        () => parseQueuePreview(_previewJson(status: 'unknown')),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'errorCode',
            'internal_error',
          ),
        ),
      );
    });
  });

  group('Callables (API-15, API-16, API-17)', () {
    test('lookupQueue forwards codeOrUrl and decodes QueuePreview', () async {
      responder = (_, _, _) async => {
        'preview': _previewJson(existingTicketId: 'tkt_001'),
      };
      final preview = await repo.lookupQueue('  K7M4P9  ');
      expect(calls.single.name, 'lookupQueue');
      expect(calls.single.data, {'codeOrUrl': '  K7M4P9  '});
      expect(calls.single.timeout, DawrCallableClient.defaultTimeout);
      expect(preview.existingTicketId, 'tkt_001');
    });

    test('joinQueue forwards codeOrUrl and decodes Ticket', () async {
      responder = (_, _, _) async => {'ticket': _ticketJson()};
      final ticket = await repo.joinQueue('K7M4P9');
      expect(calls.single.name, 'joinQueue');
      expect(calls.single.data, {'codeOrUrl': 'K7M4P9'});
      expect(ticket.ticketId, 'tkt_001');
      expect(ticket.status, TicketStatus.waiting);
    });

    test(
      'cancelTicket validates ticketId and decodes CancelTicketResult',
      () async {
        await expectLater(
          repo.cancelTicket(''),
          throwsA(
            isA<ApiFailure>()
                .having((e) => e.errorCode, 'errorCode', 'invalid_input')
                .having((e) => e.params['field'], 'field', 'ticketId'),
          ),
        );
        expect(calls, isEmpty);

        final cooldown = _baseTime.add(const Duration(minutes: 5));
        responder = (_, _, _) async => {
          'ticket': _ticketJson(
            status: 'canceled',
            finalizedAt: _baseTime.toIso8601String(),
          ),
          'cooldownUntil': cooldown.toIso8601String(),
        };
        final result = await repo.cancelTicket('tkt_001');
        expect(calls.single.name, 'cancelTicket');
        expect(calls.single.data, {'ticketId': 'tkt_001'});
        expect(result.ticket.status, TicketStatus.canceled);
        expect(result.cooldownUntil, cooldown);
      },
    );

    test(
      'preserves structured error params and blocks offline mutations',
      () async {
        responder = (_, _, _) async => throw const ApiFailure(
          errorCode: 'already_in_queue',
          params: {'existingTicketId': 'tkt_dup'},
        );
        await expectLater(
          repo.joinQueue('K7M4P9'),
          throwsA(
            isA<ApiFailure>()
                .having((e) => e.errorCode, 'errorCode', 'already_in_queue')
                .having(
                  (e) => e.params['existingTicketId'],
                  'existingTicketId',
                  'tkt_dup',
                ),
          ),
        );

        responder = (_, _, _) async => throw const ApiFailure(
          errorCode: 'rate_limited',
          params: {'retryAfterSeconds': 42},
        );
        await expectLater(
          repo.lookupQueue('K7M4P9'),
          throwsA(
            isA<ApiFailure>()
                .having((e) => e.errorCode, 'errorCode', 'rate_limited')
                .having(
                  (e) => e.params['retryAfterSeconds'],
                  'retryAfterSeconds',
                  42,
                ),
          ),
        );

        offline = true;
        calls.clear();
        await expectLater(
          repo.joinQueue('K7M4P9'),
          throwsA(
            isA<ApiFailure>().having(
              (e) => e.errorCode,
              'errorCode',
              'service_unavailable',
            ),
          ),
        );
        expect(calls, isEmpty);
      },
    );
  });

  group('watchCustomerActiveTickets (API-23, QR-21)', () {
    test('rejects unauthenticated caller without subscribing', () async {
      currentUid = null;
      await expectLater(
        repo.watchCustomerActiveTickets(),
        emitsError(
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'errorCode',
            'unauthenticated',
          ),
        ),
      );
      expect(reads.activeWatchCount, 0);
    });

    test(
      'forwards cache metadata transitions and maps Firestore errors',
      () async {
        final emitted = <LiveSnapshot<List<Ticket>>>[];
        final errors = <Object>[];
        final sub = repo.watchCustomerActiveTickets().listen(
          emitted.add,
          onError: errors.add,
        );
        addTearDown(sub.cancel);

        final ticket = parseTicket(_ticketJson());
        reads.activeController.add(
          LiveSnapshot([ticket], isFromCache: true, serverAttempted: false),
        );
        reads.activeController.add(
          LiveSnapshot([ticket], isFromCache: false, serverAttempted: true),
        );
        await Future<void>.delayed(Duration.zero);

        expect(emitted, hasLength(2));
        expect(emitted[0].isFromCache, isTrue);
        expect(emitted[0].serverAttempted, isFalse);
        expect(emitted[1].isFromCache, isFalse);
        expect(emitted[1].serverAttempted, isTrue);

        reads.activeController.addError(
          FirebaseException(
            plugin: 'cloud_firestore',
            code: 'permission-denied',
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(
          errors.single,
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'errorCode',
            'forbidden_org_access',
          ),
        );
      },
    );
  });

  group('watchPublicQueueProjection & readAlertThreshold (API-24, QR-19)', () {
    test('rejects empty queueId', () async {
      await expectLater(
        repo.watchPublicQueueProjection(''),
        emitsError(
          isA<ApiFailure>()
              .having((e) => e.errorCode, 'errorCode', 'invalid_input')
              .having((e) => e.params['field'], 'field', 'queueId'),
        ),
      );
      await expectLater(
        repo.readAlertThreshold(''),
        throwsA(
          isA<ApiFailure>()
              .having((e) => e.errorCode, 'errorCode', 'invalid_input')
              .having((e) => e.params['field'], 'field', 'queueId'),
        ),
      );
    });

    test(
      'suppresses cached null until server timeout or confirmed missing doc',
      () async {
        final errors = <Object>[];
        final emitted = <PublicQueueProjection>[];
        final sub = repo
            .watchPublicQueueProjection('que_missing')
            .listen((s) => emitted.add(s.data), onError: errors.add);
        addTearDown(sub.cancel);

        final ctrl = reads.controllerFor('que_missing');
        ctrl.add(
          const LiveSnapshot(null, isFromCache: true, serverAttempted: false),
        );
        await Future<void>.delayed(Duration.zero);
        expect(emitted, isEmpty);
        expect(errors, isEmpty);

        ctrl.add(
          const LiveSnapshot(null, isFromCache: true, serverAttempted: true),
        );
        await Future<void>.delayed(Duration.zero);
        expect(
          errors.single,
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'errorCode',
            'service_unavailable',
          ),
        );

        final serverErrors = <Object>[];
        final sub2 = repo
            .watchPublicQueueProjection('que_gone')
            .listen((_) {}, onError: serverErrors.add);
        addTearDown(sub2.cancel);
        reads
            .controllerFor('que_gone')
            .add(
              const LiveSnapshot(
                null,
                isFromCache: false,
                serverAttempted: true,
              ),
            );
        await Future<void>.delayed(Duration.zero);
        expect(
          serverErrors.single,
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'errorCode',
            'not_found',
          ),
        );
      },
    );

    test('readAlertThreshold reuses active projection with zero extra reads and clears on cancel', () async {
      final sub = repo.watchPublicQueueProjection('que_001').listen((_) {});
      final ctrl = reads.controllerFor('que_001');
      ctrl.add(
        LiveSnapshot.server(
          parsePublicQueueProjection(_projectionJson(alertThreshold: 4)),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(reads.projectionWatchCount, 1);
      expect(await repo.readAlertThreshold('que_001'), 4);
      expect(reads.projectionWatchCount, 1);

      // Live update changes cached threshold with zero extra reads.
      ctrl.add(
        LiveSnapshot.server(
          parsePublicQueueProjection(_projectionJson(alertThreshold: 6)),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(await repo.readAlertThreshold('que_001'), 6);
      expect(reads.projectionWatchCount, 1);

      // After last subscriber cancels, next read fetches fresh projection data.
      await sub.cancel();
      final thresholdFuture = repo.readAlertThreshold('que_001');
      await Future<void>.delayed(Duration.zero);
      expect(reads.projectionWatchCount, 2);
      // Missing alertThreshold on older doc defaults gracefully to 2.
      ctrl.add(
        LiveSnapshot.server(
          parsePublicQueueProjection(_projectionJson(alertThreshold: null)),
        ),
      );
      expect(await thresholdFuture, defaultAlertThreshold);
    });

    test('readAlertThreshold piggybacks on in-flight active listener with zero extra reads', () async {
      final sub = repo.watchPublicQueueProjection('que_001').listen((_) {});
      addTearDown(sub.cancel);
      expect(reads.projectionWatchCount, 1);

      final pending = repo.readAlertThreshold('que_001');
      expect(reads.projectionWatchCount, 1);

      reads
          .controllerFor('que_001')
          .add(
            LiveSnapshot.server(
              parsePublicQueueProjection(_projectionJson(alertThreshold: 5)),
            ),
          );
      expect(await pending, 5);
      expect(reads.projectionWatchCount, 1);
    });

    test('readAlertThreshold falls back when shared listener cancels before first event', () async {
      final sub = repo.watchPublicQueueProjection('que_001').listen((_) {});
      expect(reads.projectionWatchCount, 1);

      final pending = repo.readAlertThreshold('que_001');
      await sub.cancel();

      // Fallback opens a fresh projection read after the shared listener cancels.
      await Future<void>.delayed(Duration.zero);
      expect(reads.projectionWatchCount, 2);
      reads
          .controllerFor('que_001')
          .add(
            LiveSnapshot.server(
              parsePublicQueueProjection(_projectionJson(alertThreshold: 5)),
            ),
          );
      expect(await pending, 5);
    });

    test('readAlertThreshold fails without fallback when shared listener errors or ends empty', () async {
      final sub = repo
          .watchPublicQueueProjection('que_err')
          .listen((_) {}, onError: (_) {});
      addTearDown(sub.cancel);
      final pendingErr = repo.readAlertThreshold('que_err');
      reads
          .controllerFor('que_err')
          .add(
            const LiveSnapshot(null, isFromCache: false, serverAttempted: true),
          );
      await expectLater(
        pendingErr,
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'errorCode',
            'not_found',
          ),
        ),
      );
      expect(reads.projectionWatchCount, 1);

      final emptyCtrl =
          StreamController<LiveSnapshot<PublicQueueProjection?>>.broadcast();
      reads.projectionControllers['que_done'] = emptyCtrl;
      final sub2 = repo
          .watchPublicQueueProjection('que_done')
          .listen((_) {}, onError: (_) {});
      addTearDown(sub2.cancel);
      final pendingDone = repo.readAlertThreshold('que_done');
      await emptyCtrl.close();
      await expectLater(
        pendingDone,
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'errorCode',
            'service_unavailable',
          ),
        ),
      );
      expect(reads.projectionWatchCount, 2);
    });
  });

  group('listCustomerTicketHistory (API-28, QR-22)', () {
    test('validates auth, pageSize, and cursor ownership', () async {
      currentUid = null;
      await expectLater(
        repo.listCustomerTicketHistory(),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'errorCode',
            'unauthenticated',
          ),
        ),
      );
      currentUid = 'cust_1';

      for (final invalid in [0, -1, 21]) {
        await expectLater(
          repo.listCustomerTicketHistory(pageSize: invalid),
          throwsA(
            isA<ApiFailure>()
                .having((e) => e.errorCode, 'errorCode', 'invalid_input')
                .having((e) => e.params['field'], 'field', 'pageSize'),
          ),
        );
      }

      // Produce a valid cursor for cust_1.
      reads.nextHistoryDocs = [
        (
          ticket: parseTicket(
            _ticketJson(
              ticketId: 't1',
              status: 'completed',
              finalizedAt: _baseTime.toIso8601String(),
            ),
          ),
          cursor: 'doc_1',
        ),
        (
          ticket: parseTicket(
            _ticketJson(
              ticketId: 't2',
              status: 'canceled',
              finalizedAt: _baseTime
                  .subtract(const Duration(minutes: 1))
                  .toIso8601String(),
            ),
          ),
          cursor: 'doc_2',
        ),
      ];
      final page = await repo.listCustomerTicketHistory(pageSize: 1);
      expect(page.hasMore, isTrue);
      expect(page.items.map((t) => t.ticketId), ['t1']);
      expect(page.closedTicketIds, isEmpty);
      expect(page.nextCursor, isNotNull);

      // Reusing cust_1's cursor under cust_2 is rejected.
      currentUid = 'cust_2';
      await expectLater(
        repo.listCustomerTicketHistory(
          pageSize: 1,
          startAfterCursor: page.nextCursor,
        ),
        throwsA(
          isA<ApiFailure>()
              .having((e) => e.errorCode, 'errorCode', 'invalid_input')
              .having((e) => e.params['field'], 'field', 'startAfterCursor'),
        ),
      );
    });

    test(
      'computes hasMore cleanly and forwards cursor token on subsequent pages',
      () async {
        reads.nextHistoryDocs = [
          (
            ticket: parseTicket(
              _ticketJson(
                ticketId: 't1',
                status: 'completed',
                finalizedAt: _baseTime.toIso8601String(),
              ),
            ),
            cursor: 'doc_1',
          ),
          (
            ticket: parseTicket(
              _ticketJson(
                ticketId: 't2',
                status: 'completed_auto_closed',
                finalizedAt: _baseTime
                    .subtract(const Duration(minutes: 1))
                    .toIso8601String(),
              ),
            ),
            cursor: 'doc_2',
          ),
          (
            ticket: parseTicket(
              _ticketJson(
                ticketId: 't3',
                status: 'missed',
                finalizedAt: _baseTime
                    .subtract(const Duration(minutes: 2))
                    .toIso8601String(),
              ),
            ),
            cursor: 'doc_3',
          ),
        ];

        final page1 = await repo.listCustomerTicketHistory(pageSize: 2);
        expect(reads.lastPageSize, 2);
        expect(reads.lastStartAfterCursor, isNull);
        expect(page1.items.map((t) => t.ticketId), ['t1', 't2']);
        expect(page1.hasMore, isTrue);
        expect(page1.closedTicketIds, isEmpty);

        reads.nextHistoryDocs = [
          (
            ticket: parseTicket(
              _ticketJson(
                ticketId: 't3',
                status: 'missed',
                finalizedAt: _baseTime
                    .subtract(const Duration(minutes: 2))
                    .toIso8601String(),
              ),
            ),
            cursor: 'doc_3',
          ),
        ];
        final page2 = await repo.listCustomerTicketHistory(
          pageSize: 2,
          startAfterCursor: page1.nextCursor,
        );
        expect(reads.lastStartAfterCursor, 'doc_2');
        expect(page2.items.map((t) => t.ticketId), ['t3']);
        expect(page2.hasMore, isFalse);
        expect(page2.nextCursor, isNull);
      },
    );

    test(
      'rejects cached empty and partial History results as service_unavailable',
      () async {
        // Cold offline cache (empty result) must fail rather than reporting no visits.
        reads.nextHistoryDocs = const [];
        reads.nextHistoryIsFromCache = true;
        await expectLater(
          repo.listCustomerTicketHistory(pageSize: 20),
          throwsA(
            isA<ApiFailure>().having(
              (e) => e.errorCode,
              'errorCode',
              'service_unavailable',
            ),
          ),
        );

        // Partial offline cache must also fail rather than truncating older visits.
        reads.nextHistoryDocs = [
          (
            ticket: parseTicket(
              _ticketJson(
                ticketId: 't1',
                status: 'completed',
                finalizedAt: _baseTime.toIso8601String(),
              ),
            ),
            cursor: 'doc_1',
          ),
        ];
        reads.nextHistoryIsFromCache = true;
        await expectLater(
          repo.listCustomerTicketHistory(pageSize: 20),
          throwsA(
            isA<ApiFailure>().having(
              (e) => e.errorCode,
              'errorCode',
              'service_unavailable',
            ),
          ),
        );
      },
    );
  });
}
