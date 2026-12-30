import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dawr/core/data/callable_client.dart';
import 'package:dawr/core/data/firebase_error_mapper.dart';
import 'package:dawr/core/domain/cairo_time.dart';
import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/core/domain/live_snapshot.dart';
import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/auth/data/firebase_auth_repository.dart';
import 'package:dawr/features/auth/domain/auth_models.dart';
import 'package:dawr/features/customer_ticket/data/firebase_customer_ticket_repository.dart';
import 'package:dawr/features/organization/data/firebase_organization_repository.dart';
import 'package:dawr/features/queue_ops/data/firebase_queue_ops_repository.dart';

import 'customer_ticket_repository_contract.dart';
import 'emulator_auth_target.dart';
import 'emulator_organization_target.dart';
import 'emulator_queue_ops_target.dart';
import 'provider_fixture.dart';

/// Recorded `QR-22` History query parameters for asserting exact cursor
/// pagination (`limit(pageSize + 1)` and `startAfterDocument`) parity.
typedef ObservedHistoryQuery = ({
  String customerUid,
  List<String> statuses,
  int limit,
  bool hasStartAfterCursor,
});

/// Opaque cursor token used by [EmulatorCustomerTicketReadGateway] mirroring
/// Firestore `DocumentSnapshot` `(finalizedAt, __name__)` tie-breaking.
final class EmulatorHistoryCursorToken {
  const EmulatorHistoryCursorToken({
    required this.documentName,
    required this.rawFinalizedAt,
  });

  final String documentName;
  final Map<String, Object?> rawFinalizedAt;
}

/// Host Dart VM test substitute for [FirestoreCustomerTicketReadGateway] that
/// executes `QR-21`, `QR-19`, and `QR-22` (including `limit(pageSize + 1)` and
/// `startAfter` cursor pagination) against the local Firestore Emulator REST
/// API with live Access Rules and all 16 composite indexes.
final class EmulatorCustomerTicketReadGateway
    implements CustomerTicketReadGateway {
  EmulatorCustomerTicketReadGateway(
    this._client, {
    this.pollInterval = const Duration(milliseconds: 100),
    this._refreshSignals,
  });

  final EmulatorSessionClient _client;
  final Duration pollInterval;
  final Stream<void>? _refreshSignals;

  int projectionReadCount = 0;
  final List<ObservedHistoryQuery> observedHistoryQueries = [];

  @override
  Stream<LiveSnapshot<List<Ticket>>> watchCustomerActiveTickets(
    String customerUid,
  ) => _pollStream(() async {
    // QR-21: (customerUid ASC, status ASC, joinedAt ASC)
    final docs = await runStructuredQuery(
      _client,
      collectionId: 'tickets',
      filters: [
        (field: 'customerUid', op: 'EQUAL', value: customerUid),
        (field: 'status', op: 'IN', value: activeCustomerTicketStatuses),
      ],
      orderByField: 'joinedAt',
      descending: false,
    );
    return List<Ticket>.unmodifiable(docs.map(parseTicket));
  });

  @override
  Stream<LiveSnapshot<PublicQueueProjection?>> watchPublicQueueProjection(
    String queueId,
  ) => _pollStream(() async {
    projectionReadCount++;
    final doc = await _client.getFirestoreDoc(
      'publicQueueProjections/$queueId',
    );
    return doc == null
        ? null
        : parsePublicQueueProjection(doc, fallbackQueueId: queueId);
  });

  @override
  Future<TicketHistoryReadResult> listCustomerTicketHistory({
    required String customerUid,
    required int pageSize,
    Object? startAfterCursor,
  }) async {
    final cursor = startAfterCursor == null
        ? null
        : startAfterCursor as EmulatorHistoryCursorToken;
    final limit = pageSize + 1;
    observedHistoryQueries.add((
      customerUid: customerUid,
      statuses: finalizedCustomerTicketStatuses,
      limit: limit,
      hasStartAfterCursor: cursor != null,
    ));

    // QR-22: (customerUid ASC, status ASC, finalizedAt DESC) + __name__ DESC
    final http = HttpClient();
    try {
      final token = _client.idToken;
      final structuredQuery = <String, Object?>{
        'from': [
          {'collectionId': 'tickets'},
        ],
        'where': {
          'compositeFilter': {
            'op': 'AND',
            'filters': [
              {
                'fieldFilter': {
                  'field': {'fieldPath': 'customerUid'},
                  'op': 'EQUAL',
                  'value': encodeFirestoreValue(customerUid),
                },
              },
              {
                'fieldFilter': {
                  'field': {'fieldPath': 'status'},
                  'op': 'IN',
                  'value': encodeFirestoreValue(
                    finalizedCustomerTicketStatuses,
                  ),
                },
              },
            ],
          },
        },
        'orderBy': [
          {
            'field': {'fieldPath': 'finalizedAt'},
            'direction': 'DESCENDING',
          },
          {
            'field': {'fieldPath': '__name__'},
            'direction': 'DESCENDING',
          },
        ],
        'limit': limit,
      };
      if (cursor != null) {
        structuredQuery['startAt'] = {
          'before': false,
          'values': [
            cursor.rawFinalizedAt,
            {'referenceValue': cursor.documentName},
          ],
        };
      }
      final request = await http.postUrl(
        Uri.parse(
          '$emulatorFirestoreOrigin/v1/projects/$emulatorProjectId/databases/(default)/documents:runQuery',
        ),
      );
      request.headers.contentType = ContentType.json;
      if (token != null) {
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      }
      request.write(jsonEncode({'structuredQuery': structuredQuery}));
      final response = await request.close();
      final raw = await utf8.decoder.bind(response).join();
      if (response.statusCode == 403) {
        throw mapFirestoreErrorCode('permission-denied');
      }
      if (response.statusCode == 401) {
        throw const ApiFailure(errorCode: 'unauthenticated');
      }
      if (response.statusCode >= 400) {
        throw mapFirestoreErrorCode('unavailable');
      }
      final decoded = jsonDecode(raw) as List<Object?>;
      final out = <TicketHistoryReadDoc>[];
      for (final item in decoded) {
        if (item is Map && item['document'] is Map) {
          final rawDoc = (item['document'] as Map).cast<String, Object?>();
          final docName = rawDoc['name'] as String;
          final fields =
              (rawDoc['fields'] as Map?)?.cast<String, Object?>() ?? const {};
          final rawFinalizedAt =
              (fields['finalizedAt'] as Map?)?.cast<String, Object?>() ??
              const <String, Object?>{'nullValue': null};
          final parsed = decodeFirestoreDocument(rawDoc);
          out.add((
            ticket: parseTicket(
              parsed,
              fallbackTicketId: docName.split('/').last,
            ),
            cursor: EmulatorHistoryCursorToken(
              documentName: docName,
              rawFinalizedAt: rawFinalizedAt,
            ),
          ));
        }
      }
      return (
        docs: List<TicketHistoryReadDoc>.unmodifiable(out),
        isFromCache: false,
      );
    } finally {
      http.close(force: true);
    }
  }

  Stream<LiveSnapshot<T>> _pollStream<T>(Future<T> Function() loader) =>
      Stream<LiveSnapshot<T>>.multi((controller) {
        var cancelled = false;
        String? lastSig;
        Timer? timer;
        StreamSubscription<void>? refreshSub;
        var inFlight = false;
        var pendingTick = false;

        Future<void> tick() async {
          if (cancelled) return;
          if (inFlight) {
            pendingTick = true;
            return;
          }
          inFlight = true;
          try {
            do {
              pendingTick = false;
              final data = await loader();
              if (cancelled) return;
              final sig = _signature(data);
              if (sig == lastSig) continue;
              lastSig = sig;
              controller.add(LiveSnapshot.server(data));
            } while (pendingTick && !cancelled);
          } catch (error, stackTrace) {
            if (cancelled) return;
            cancelled = true;
            timer?.cancel();
            unawaited(refreshSub?.cancel());
            controller.addError(error, stackTrace);
            unawaited(controller.close());
          } finally {
            inFlight = false;
          }
        }

        unawaited(tick());
        refreshSub = _refreshSignals?.listen((_) => unawaited(tick()));
        timer = Timer.periodic(pollInterval, (_) => unawaited(tick()));
        controller.onCancel = () {
          cancelled = true;
          timer?.cancel();
          return refreshSub?.cancel();
        };
      });
}

String _signature(Object? value) {
  if (value == null) return 'null';
  if (value is PublicQueueProjection) {
    return '${value.queueId}|${value.status.name}|${value.sessionId}|'
        '${value.activeTicketStatus?.name}|${value.nowServingNumber}|'
        '${value.countedSessionTickets}|${value.effectiveAvgServiceMinutes}|'
        '${value.alertThreshold}|${value.waitingTicketIds.join(',')}|'
        '${value.updatedAt.toIso8601String()}';
  }
  if (value is List<Ticket>) {
    return value
        .map(
          (t) =>
              '${t.ticketId}|${t.status.wireValue}|${t.sequenceNumber}|'
              '${t.joinedAt.toIso8601String()}|${t.calledAt?.toIso8601String()}|'
              '${t.finalizedAt?.toIso8601String()}',
        )
        .join(';');
  }
  return value.toString();
}

/// Holds a live Emulator Customer environment with server-generated codes and
/// IDs for running [defineCustomerTicketRepositoryContract].
final class EmulatorCustomerTicketEnvironment {
  EmulatorCustomerTicketEnvironment._({
    required this.admin,
    required this.refreshBus,
    required this.orgId,
    required this.primary,
    required this.secondary,
    required this.capped,
    required this.fourth,
    required this.fixture,
    required this.adminOrg,
    required this.adminQueueOps,
    required this.primaryReads,
    required this.primaryClient,
    required this.otherClient,
    required this.createCustomerAccount,
    required this.clients,
    required this.authRepos,
  });

  final EmulatorQueueOpsAdminHelper admin;
  final StreamController<void> refreshBus;
  final String orgId;
  final QueueConfig primary;
  final QueueConfig secondary;
  final QueueConfig capped;
  final QueueConfig fourth;
  final CustomerTicketFixture fixture;
  final FirebaseOrganizationRepository adminOrg;
  final FirebaseQueueOpsRepository adminQueueOps;
  final EmulatorCustomerTicketReadGateway primaryReads;
  final EmulatorSessionClient primaryClient;
  final EmulatorSessionClient otherClient;
  final Future<
    ({
      String uid,
      EmulatorSessionClient client,
      EmulatorCustomerTicketReadGateway reads,
      FirebaseCustomerTicketRepository repo,
    })
  >
  Function(String label)
  createCustomerAccount;
  final List<EmulatorSessionClient> clients;
  final List<FirebaseAuthRepository> authRepos;

  Future<void> dispose() => fixture.dispose();

  static Future<EmulatorCustomerTicketEnvironment> create({
    DateTime Function()? now,
  }) async {
    final admin = EmulatorQueueOpsAdminHelper();
    await admin.resetAll();

    final clock = now ?? () => DateTime.now().toUtc();
    final clients = <EmulatorSessionClient>[];
    final authRepos = <FirebaseAuthRepository>[];
    final refreshBus = StreamController<void>.broadcast();
    var userSeq = 0;
    var virtualOffset = Duration.zero;
    final activeTicketByQueue = <String, String>{};
    final calledGraceByTicket = <String, DateTime>{};
    final calledElapsedByTicket = <String, Duration>{};

    void notifyRefresh() {
      if (!refreshBus.isClosed) refreshBus.add(null);
    }

    DawrCallableClient makeCallable(EmulatorSessionClient client) =>
        DawrCallableClient.fromInvoker((name, data, timeout) async {
          final result = await client.invokeCallable(name, data, timeout);
          notifyRefresh();
          await Future<void>.delayed(const Duration(milliseconds: 15));
          return result;
        });

    Future<
      ({
        String uid,
        EmulatorSessionClient client,
        DawrCallableClient callable,
        FirebaseAuthRepository auth,
      })
    >
    signUp({required AccountRole role, required String label}) async {
      userSeq++;
      final email =
          'ct-emu-${DateTime.now().microsecondsSinceEpoch}-$userSeq@dawr.test';
      final client = EmulatorSessionClient();
      final auth = FirebaseAuthRepository.fromGateways(
        auth: client,
        profiles: client.createProfileGateway(),
        callableClient: client.createCallableClient(),
        googleSignIn: EmulatorGoogleSignInAdapter(),
      );
      clients.add(client);
      authRepos.add(auth);

      await auth.signUpWithEmail(email: email, password: 'Password123!');
      if (role == AccountRole.serviceProvider) {
        await auth.sendEmailVerification();
        await admin.orgAdmin.base.verifyEmail(email);
        await auth.refreshCurrentUser();
      }
      await auth.registerUser(role: role, displayName: label, language: 'en');
      return (
        uid: auth.currentUser!.uid,
        client: client,
        callable: makeCallable(client),
        auth: auth,
      );
    }

    final owner = await signUp(
      role: AccountRole.serviceProvider,
      label: 'Admin',
    );
    final adminOrg = FirebaseOrganizationRepository.fromGateways(
      reads: EmulatorOrganizationReadGateway(
        owner.client,
        refreshSignals: refreshBus.stream,
      ),
      callableClient: owner.callable,
      currentUid: () => owner.uid,
    );
    final adminQueueOps = FirebaseQueueOpsRepository.fromGateways(
      reads: EmulatorQueueOpsReadGateway(
        owner.client,
        refreshSignals: refreshBus.stream,
      ),
      callableClient: owner.callable,
      currentUid: () => owner.uid,
    );

    final org = await adminOrg.createOrganization(
      requestId: requestId(100),
      nameEn: 'Dawr Demo Venue',
      category: OrganizationCategory.universityOffice,
    );
    final primary = await adminOrg.createQueue(
      requestId: requestId(101),
      orgId: org.orgId,
      nameEn: 'Certificates',
      prefix: 'A',
      defaultServiceMinutes: 5,
      alertThreshold: 2,
      graceTimerMinutes: 3,
    );
    final secondary = await adminOrg.createQueue(
      requestId: requestId(102),
      orgId: org.orgId,
      nameEn: 'Registrar',
      prefix: 'B',
      defaultServiceMinutes: 5,
      alertThreshold: 2,
      graceTimerMinutes: 3,
    );
    final capped = await adminOrg.createQueue(
      requestId: requestId(103),
      orgId: org.orgId,
      nameEn: 'Service Desk',
      prefix: 'C',
      defaultServiceMinutes: 5,
      alertThreshold: 2,
      graceTimerMinutes: 3,
      capacityCap: 10,
    );
    final fourth = await adminOrg.createQueue(
      requestId: requestId(104),
      orgId: org.orgId,
      nameEn: 'Clinic',
      prefix: 'D',
      defaultServiceMinutes: 5,
      alertThreshold: 2,
      graceTimerMinutes: 3,
    );
    for (final q in [primary, secondary, capped, fourth]) {
      await adminQueueOps.transitionQueueStatus(
        orgId: org.orgId,
        queueId: q.queueId,
        action: QueueTransitionAction.open,
      );
    }

    Future<
      ({
        String uid,
        EmulatorSessionClient client,
        EmulatorCustomerTicketReadGateway reads,
        FirebaseCustomerTicketRepository repo,
      })
    >
    createCustomerAccount(String label) async {
      final account = await signUp(role: AccountRole.customer, label: label);
      final reads = EmulatorCustomerTicketReadGateway(
        account.client,
        refreshSignals: refreshBus.stream,
      );
      final repo = FirebaseCustomerTicketRepository.fromGateways(
        reads: reads,
        callableClient: account.callable,
        currentUid: () => account.uid,
      );
      return (
        uid: account.uid,
        client: account.client,
        reads: reads,
        repo: repo,
      );
    }

    final primaryCustomer = await createCustomerAccount('Nour');
    final otherCustomer = await createCustomerAccount('Salma');

    Future<String> resolveActiveTicketId(String queueId) async {
      final cached = activeTicketByQueue[queueId];
      if (cached != null) return cached;
      final docs = await admin.listDocuments('tickets');
      for (final doc in docs) {
        final fields = (doc['fields'] as Map?)?.cast<String, Object?>();
        if (fields == null) continue;
        final docQueueId =
            (fields['queueId'] as Map?)?['stringValue'] as String?;
        final status = (fields['status'] as Map?)?['stringValue'] as String?;
        final ticketId =
            (fields['ticketId'] as Map?)?['stringValue'] as String?;
        if (docQueueId == queueId &&
            (status == 'called' || status == 'serving') &&
            ticketId != null) {
          return ticketId;
        }
      }
      throw StateError('No active ticket found in queue $queueId');
    }

    final fixture = (
      primaryQrUrl: primary.qrUrl,
      customer: primaryCustomer.repo,
      otherCustomer: otherCustomer.repo,
      createCustomer: (String uid) async =>
          (await createCustomerAccount('Customer $uid')).repo,
      callNext: (String queueId) async {
        final res = await adminQueueOps.advanceTicket(
          orgId: org.orgId,
          queueId: queueId,
          action: AdvanceAction.callNext,
          requestId: requestId(200 + userSeq++),
        );
        activeTicketByQueue[queueId] = res.ticket.ticketId;
        final grace = res.ticket.graceExpiresAt;
        if (grace != null) {
          calledGraceByTicket[res.ticket.ticketId] = grace;
          calledElapsedByTicket[res.ticket.ticketId] = Duration.zero;
        }
        return res.ticket;
      },
      startServing: (String queueId) async {
        final ticketId = await resolveActiveTicketId(queueId);
        final res = await adminQueueOps.advanceTicket(
          orgId: org.orgId,
          queueId: queueId,
          action: AdvanceAction.startServing,
          ticketId: ticketId,
        );
        calledGraceByTicket.remove(ticketId);
        calledElapsedByTicket.remove(ticketId);
        return res.ticket;
      },
      complete: (String queueId) async {
        final ticketId = await resolveActiveTicketId(queueId);
        final res = await adminQueueOps.advanceTicket(
          orgId: org.orgId,
          queueId: queueId,
          action: AdvanceAction.complete,
          ticketId: ticketId,
        );
        activeTicketByQueue.remove(queueId);
        return res.ticket;
      },
      setQueueStatus: (String queueId, QueueStatus status) async {
        final action = switch (status) {
          QueueStatus.open => QueueTransitionAction.open,
          QueueStatus.paused => QueueTransitionAction.pause,
          QueueStatus.draining => QueueTransitionAction.closeDrain,
          QueueStatus.closed => QueueTransitionAction.closeCancel,
        };
        if (status == QueueStatus.open) {
          final current = await adminOrg
              .watchOrganizationAndQueues(org.orgId)
              .first;
          final target = current.data.queues.firstWhere(
            (q) => q.queueId == queueId,
          );
          if (target.status == QueueStatus.open) return;
          if (target.status == QueueStatus.paused) {
            await adminQueueOps.transitionQueueStatus(
              orgId: org.orgId,
              queueId: queueId,
              action: QueueTransitionAction.resume,
            );
            return;
          }
        }
        await adminQueueOps.transitionQueueStatus(
          orgId: org.orgId,
          queueId: queueId,
          action: action,
        );
        if (status == QueueStatus.closed) {
          activeTicketByQueue.remove(queueId);
          calledGraceByTicket.clear();
          calledElapsedByTicket.clear();
        }
      },
      advanceClock: (Duration delta) async {
        if (delta > Duration.zero && delta <= const Duration(seconds: 5)) {
          await Future<void>.delayed(delta + const Duration(milliseconds: 100));
        }
        virtualOffset += delta;
        final realNow = clock();

        await admin.shiftDocumentTimestampsBack('tickets', [
          'joinedAt',
          'calledAt',
          'servingStartedAt',
          'completedAt',
          'finalizedAt',
          'purgeAt',
        ], delta);
        await admin.shiftDocumentTimestampsBack('rateLimits', [
          'windowStart',
        ], delta);
        await admin.shiftDocumentTimestampsBack('rejoinCooldowns', [
          'createdAt',
          'expiresAt',
        ], delta);

        // Advance per-ticket grace timers against their unshifted
        // graceExpiresAt so finalizedAt >= called.graceExpiresAt holds without
        // letting prior clock jumps prematurely expire later calls.
        DateTime? maxDueGrace;
        final dueIds = <String>[];
        for (final entry in calledElapsedByTicket.entries.toList()) {
          final nextElapsed = entry.value + delta;
          calledElapsedByTicket[entry.key] = nextElapsed;
          final grace = calledGraceByTicket[entry.key];
          if (grace != null && nextElapsed >= const Duration(minutes: 3)) {
            dueIds.add(entry.key);
            if (maxDueGrace == null || grace.isAfter(maxDueGrace)) {
              maxDueGrace = grace;
            }
          }
        }
        if (maxDueGrace != null) {
          // Callable JSON truncates timestamps to whole seconds, while the
          // Firestore document keeps milliseconds; add 1s so grace <= now.
          await admin.runDueAutoSkips(
            maxDueGrace.add(const Duration(seconds: 1)),
          );
          for (final id in dueIds) {
            calledGraceByTicket.remove(id);
            calledElapsedByTicket.remove(id);
          }
        }

        // When jumping a full day or more (e.g. 365-day retention test), run
        // the real compiled maintenance sweep at 00:05 Africa/Cairo on the
        // target date so both midnight reset and EV-02 purge execute.
        if (delta >= const Duration(days: 1)) {
          final virtualNow = realNow.add(virtualOffset);
          final dateParts = CairoTime.dateString(virtualNow).split('-');
          // Africa/Cairo is UTC+2 in winter (Dec); anchor at 00:05 Cairo.
          final midnightUtc = DateTime.utc(
            int.parse(dateParts[0]),
            int.parse(dateParts[1]),
            int.parse(dateParts[2]),
            0,
            5,
          ).subtract(const Duration(hours: 2));
          await admin.runMaintenanceSweep(midnightUtc);
          activeTicketByQueue.clear();
          calledGraceByTicket.clear();
          calledElapsedByTicket.clear();
        }

        notifyRefresh();
        await Future<void>.delayed(const Duration(milliseconds: 25));
      },
      dispose: () async {
        await refreshBus.close();
        for (final repo in authRepos) {
          await repo.dispose();
        }
        for (final client in clients) {
          await client.dispose();
        }
        admin.dispose();
      },
    );

    return EmulatorCustomerTicketEnvironment._(
      admin: admin,
      refreshBus: refreshBus,
      orgId: org.orgId,
      primary: primary,
      secondary: secondary,
      capped: capped,
      fourth: fourth,
      fixture: fixture,
      adminOrg: adminOrg,
      adminQueueOps: adminQueueOps,
      primaryReads: primaryCustomer.reads,
      primaryClient: primaryCustomer.client,
      otherClient: otherCustomer.client,
      createCustomerAccount: createCustomerAccount,
      clients: clients,
      authRepos: authRepos,
    );
  }
}
