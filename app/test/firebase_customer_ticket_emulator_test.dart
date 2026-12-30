@Timeout(Duration(minutes: 6))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/core/domain/live_snapshot.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/customer_ticket/data/firebase_customer_ticket_repository.dart';
import 'package:dawr/features/customer_ticket/domain/customer_ticket_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/customer_ticket_repository_contract.dart';
import 'support/emulator_auth_target.dart';
import 'support/emulator_customer_ticket_target.dart';

const _runEmulatorTests = bool.fromEnvironment('DAWR_RUN_EMULATOR_TESTS');

/// Exercises [FirebaseCustomerTicketRepository] and `QR-19` / `QR-21` / `QR-22`
/// query shapes (including `limit(pageSize + 1)` and `startAfterDocument`
/// cursor pagination) against the local Firebase Emulator Suite (Auth `9099`,
/// Firestore `8080` with live Access Rules and all 16 composite indexes,
/// Functions `5001` in `europe-west3`).
///
/// The production [FirestoreCustomerTicketReadGateway] uses the Android
/// `FirebaseFirestore` SDK (`includeMetadataChanges: true`), which cannot run
/// on the host Dart VM; real SDK listener verification belongs to the Android
/// integration test before the production provider swap (#169).
///
/// Run via:
/// `npx firebase-tools emulators:exec --config firebase.json --project demo-dawr --only auth,firestore,functions "flutter test --dart-define=DAWR_RUN_EMULATOR_TESTS=true test/firebase_customer_ticket_emulator_test.dart"`
void main() {
  if (!_runEmulatorTests) {
    test(
      'skipped without DAWR_RUN_EMULATOR_TESTS=true',
      () {},
      skip: 'Run inside firebase emulators:exec with DAWR_RUN_EMULATOR_TESTS=true',
    );
    return;
  }

  _defineDynamicEmulatorContract();

  group('Emulator-specific CustomerTicket integration checks', () {
    late EmulatorCustomerTicketEnvironment env;

    setUp(() async {
      env = await EmulatorCustomerTicketEnvironment.create();
    });

    tearDown(() async {
      await env.dispose();
    });

    test('alertThreshold updates live via publicQueueProjections with zero extra reads and defaults to 2 if absent', () async {
      final sub = env.fixture.customer
          .watchPublicQueueProjection(env.primary.queueId)
          .listen((_) {});
      addTearDown(sub.cancel);

      await Future<void>.delayed(const Duration(milliseconds: 250));
      final baselineReads = env.primaryReads.projectionReadCount;
      expect(baselineReads, greaterThan(0));
      expect(
        await env.fixture.customer.readAlertThreshold(env.primary.queueId),
        2,
      );
      expect(env.primaryReads.projectionReadCount, baselineReads);

      await env.adminOrg.updateQueueConfig(
        orgId: env.orgId,
        queueId: env.primary.queueId,
        alertThreshold: 4,
      );
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(
        await env.fixture.customer.readAlertThreshold(env.primary.queueId),
        4,
      );

      // Delete alertThreshold on the projection to simulate a pre-4.1.1 doc.
      final http = HttpClient();
      try {
        final uri = Uri.parse(
          '$emulatorFirestoreOrigin/v1/projects/$emulatorProjectId/databases/(default)/documents/publicQueueProjections/${env.primary.queueId}?updateMask.fieldPaths=alertThreshold',
        );
        final req = await http.patchUrl(uri);
        req.headers.contentType = ContentType.json;
        req.headers.set(HttpHeaders.authorizationHeader, 'Bearer owner');
        req.write(jsonEncode({'fields': <String, Object?>{}}));
        final res = await req.close();
        await res.drain<void>();
      } finally {
        http.close(force: true);
      }

      await sub.cancel();
      expect(
        await env.fixture.customer.readAlertThreshold(env.primary.queueId),
        defaultAlertThreshold,
      );
    });

    test('QR-22 paginates 23 finalized Tickets across 2 pages using limit(pageSize + 1) and startAfterDocument including timestamp ties', () async {
      // Seed 23 finalized Tickets directly for the primary customer via Admin
      // REST (with deliberate identical finalizedAt ties across page boundary)
      // so pagination runs fast without hitting joinQueue's 5/60s rate limit.
      final uid = await _fetchUid(env.primaryClient);
      final otherUid = await _fetchUid(env.otherClient);
      final baseTime = DateTime.utc(2026, 12, 20, 12, 0);
      for (var i = 0; i < 23; i++) {
        final secondsAgo = i >= 18 && i <= 21 ? 20 : i;
        final finalizedAt = baseTime.subtract(Duration(seconds: secondsAgo));
        await _writeTicketDoc(
          ticketId: 'tkt_hist_${i.toString().padLeft(2, '0')}',
          orgId: env.orgId,
          queueId: env.primary.queueId,
          customerUid: uid,
          sequenceNumber: i + 1,
          status: i == 5
              ? 'completed_auto_closed'
              : i.isEven
              ? 'completed'
              : 'canceled',
          finalizedAt: finalizedAt,
        );
      }
      // Foreign customer Ticket must never appear in owner's History.
      await _writeTicketDoc(
        ticketId: 'tkt_foreign',
        orgId: env.orgId,
        queueId: env.primary.queueId,
        customerUid: otherUid,
        sequenceNumber: 99,
        status: 'completed',
        finalizedAt: baseTime.add(const Duration(minutes: 1)),
      );

      final page1 = await env.fixture.customer.listCustomerTicketHistory(
        pageSize: 20,
      );
      expect(page1.items, hasLength(20));
      expect(page1.hasMore, isTrue);
      expect(page1.nextCursor, isNotNull);
      expect(page1.closedTicketIds, isEmpty);
      expect(env.primaryReads.observedHistoryQueries.last, (
        customerUid: uid,
        statuses: finalizedCustomerTicketStatuses,
        limit: 21,
        hasStartAfterCursor: false,
      ));

      final page2 = await env.fixture.customer.listCustomerTicketHistory(
        pageSize: 20,
        startAfterCursor: page1.nextCursor,
      );
      expect(page2.items, hasLength(3));
      expect(page2.hasMore, isFalse);
      expect(page2.nextCursor, isNull);
      expect(page2.closedTicketIds, isEmpty);
      expect(env.primaryReads.observedHistoryQueries.last, (
        customerUid: uid,
        statuses: finalizedCustomerTicketStatuses,
        limit: 21,
        hasStartAfterCursor: true,
      ));

      final allIds = [
        ...page1.items.map((t) => t.ticketId),
        ...page2.items.map((t) => t.ticketId),
      ];
      expect(allIds.toSet(), hasLength(23));
      expect(allIds, isNot(contains('tkt_foreign')));
      expect(
        page1.items.any((t) => t.status == TicketStatus.completedAutoClosed),
        isTrue,
      );

      // Non-owner cannot read another Customer's ticket directly.
      await expectLater(
        () => env.primaryClient.getFirestoreDoc('tickets/tkt_foreign'),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'errorCode',
            'forbidden_org_access',
          ),
        ),
      );
    });
  });
}

void _defineDynamicEmulatorContract() {
  // Adapter translates the contract's default Queue codes and IDs to the real
  // server-generated values returned by createQueue in the emulator.
  defineCustomerTicketRepositoryContract(
    name: 'Firebase Emulator',
    createFixture: () async {
      final env = await EmulatorCustomerTicketEnvironment.create();
      final codeMap = {
        'K7M4P9': env.primary.fallbackCode,
        'N8R5T2': env.secondary.fallbackCode,
        'C4H7W2': env.capped.fallbackCode,
        'B8S5Y3': env.fourth.fallbackCode,
      };
      final idMap = {
        'que_certificates': env.primary.queueId,
        'que_registrar': env.secondary.queueId,
        'que_service': env.capped.queueId,
        'que_clinic': env.fourth.queueId,
      };
      CustomerTicketRepository wrap(CustomerTicketRepository inner) =>
          _ContractCodeAdapter(inner, codeMap: codeMap, idMap: idMap);
      return (
        primaryQrUrl: env.primary.qrUrl,
        customer: wrap(env.fixture.customer),
        otherCustomer: wrap(env.fixture.otherCustomer),
        createCustomer: (String uid) async =>
            wrap(await env.fixture.createCustomer(uid)),
        callNext: (String qid) => env.fixture.callNext(idMap[qid] ?? qid),
        startServing: (String qid) =>
            env.fixture.startServing(idMap[qid] ?? qid),
        complete: (String qid) => env.fixture.complete(idMap[qid] ?? qid),
        setQueueStatus: (String qid, QueueStatus status) =>
            env.fixture.setQueueStatus(idMap[qid] ?? qid, status),
        advanceClock: env.fixture.advanceClock,
        dispose: env.fixture.dispose,
      );
    },
  );
}

final class _ContractCodeAdapter implements CustomerTicketRepository {
  _ContractCodeAdapter(
    this._inner, {
    required this.codeMap,
    required this.idMap,
  });

  final CustomerTicketRepository _inner;
  final Map<String, String> codeMap;
  final Map<String, String> idMap;

  String _mapCodeOrUrl(String input) {
    final trimmed = input.trim();
    final upper = trimmed.toUpperCase();
    final mapped = codeMap[upper];
    if (mapped != null) {
      return input.replaceFirst(
        RegExp(upper, caseSensitive: false),
        trimmed == trimmed.toLowerCase() ? mapped.toLowerCase() : mapped,
      );
    }
    return input;
  }

  @override
  Future<QueuePreview> lookupQueue(String codeOrUrl) =>
      _inner.lookupQueue(_mapCodeOrUrl(codeOrUrl));

  @override
  Future<Ticket> joinQueue(String codeOrUrl) =>
      _inner.joinQueue(_mapCodeOrUrl(codeOrUrl));

  @override
  Future<CancelTicketResult> cancelTicket(String ticketId) =>
      _inner.cancelTicket(ticketId);

  @override
  Stream<LiveSnapshot<List<Ticket>>> watchCustomerActiveTickets() =>
      _inner.watchCustomerActiveTickets();

  @override
  Stream<LiveSnapshot<PublicQueueProjection>> watchPublicQueueProjection(
    String queueId,
  ) => _inner.watchPublicQueueProjection(idMap[queueId] ?? queueId);

  @override
  Future<int> readAlertThreshold(String queueId) =>
      _inner.readAlertThreshold(idMap[queueId] ?? queueId);

  @override
  Future<TicketHistoryPage> listCustomerTicketHistory({
    int pageSize = 20,
    TicketHistoryCursor? startAfterCursor,
  }) => _inner.listCustomerTicketHistory(
    pageSize: pageSize,
    startAfterCursor: startAfterCursor,
  );
}

Future<String> _fetchUid(EmulatorSessionClient client) async =>
    (client.currentUser!.uid);

Future<void> _writeTicketDoc({
  required String ticketId,
  required String orgId,
  required String queueId,
  required String customerUid,
  required int sequenceNumber,
  required String status,
  required DateTime finalizedAt,
}) async {
  final http = HttpClient();
  try {
    final uri = Uri.parse(
      '$emulatorFirestoreOrigin/v1/projects/$emulatorProjectId/databases/(default)/documents/tickets/$ticketId',
    );
    final req = await http.patchUrl(uri);
    req.headers.contentType = ContentType.json;
    req.headers.set(HttpHeaders.authorizationHeader, 'Bearer owner');
    final joinedAt = finalizedAt.subtract(const Duration(minutes: 5));
    req.write(
      jsonEncode({
        'fields': {
          'ticketId': {'stringValue': ticketId},
          'queueId': {'stringValue': queueId},
          'orgId': {'stringValue': orgId},
          'sessionId': {'stringValue': 'ses_hist_test'},
          'orgNameEn': {'stringValue': 'Dawr Demo Venue'},
          'queueNameEn': {'stringValue': 'Certificates'},
          'ticketNumber': {
            'stringValue': 'A-${sequenceNumber.toString().padLeft(3, '0')}',
          },
          'sequenceNumber': {'integerValue': sequenceNumber.toString()},
          'isWalkIn': {'booleanValue': false},
          'customerUid': {'stringValue': customerUid},
          'displayLabel': {'stringValue': 'Nour'},
          'status': {'stringValue': status},
          'joinedAt': {'timestampValue': joinedAt.toUtc().toIso8601String()},
          'finalizedAt': {
            'timestampValue': finalizedAt.toUtc().toIso8601String(),
          },
          'reviewed': {'booleanValue': false},
        },
      }),
    );
    final res = await req.close();
    await res.drain<void>();
  } finally {
    http.close(force: true);
  }
}
