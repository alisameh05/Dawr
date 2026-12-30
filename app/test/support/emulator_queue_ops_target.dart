import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dawr/core/data/callable_client.dart';
import 'package:dawr/core/data/wire_json.dart';
import 'package:dawr/core/domain/cairo_time.dart';
import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/core/domain/live_snapshot.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/auth/data/firebase_auth_repository.dart';
import 'package:dawr/features/auth/domain/auth_models.dart';
import 'package:dawr/features/customer_ticket/domain/customer_ticket_repository.dart';
import 'package:dawr/features/organization/data/firebase_organization_repository.dart';
import 'package:dawr/features/queue_ops/data/firebase_queue_ops_repository.dart';

import 'emulator_auth_target.dart';
import 'emulator_organization_target.dart';
import 'provider_fixture.dart';

const _ownerBearer = 'owner';
const _authPort = int.fromEnvironment(
  'DAWR_AUTH_EMULATOR_PORT',
  defaultValue: 9099,
);
const _firestorePort = int.fromEnvironment(
  'DAWR_FIRESTORE_EMULATOR_PORT',
  defaultValue: 8080,
);

/// Recorded `QR-23` query parameters for asserting exact index/rule parity.
typedef ObservedSessionTicketQuery = ({
  String orgId,
  String queueId,
  String sessionId,
  List<String> statuses,
});

/// Host Dart VM test substitute for [FirestoreQueueOpsReadGateway] that
/// executes `QR-19` single-document reads and `QR-23` structured queries
/// (including `IN` and `orderBy sequenceNumber ASC`) against the local
/// Firestore Emulator REST API with live Access Rules and composite indexes.
final class EmulatorQueueOpsReadGateway implements QueueOpsReadGateway {
  EmulatorQueueOpsReadGateway(
    this._client, {
    this.pollInterval = const Duration(milliseconds: 100),
    this.isCustomer,
    this._refreshSignals,
  });

  final EmulatorSessionClient _client;
  final Duration pollInterval;
  final bool Function()? isCustomer;
  final Stream<void>? _refreshSignals;

  final List<ObservedSessionTicketQuery> observedTicketQueries = [];

  @override
  Stream<LiveSnapshot<PublicQueueProjection?>> watchPublicQueueProjection(
    String queueId,
  ) => _pollStream(() async {
    final doc = await _client.getFirestoreDoc(
      'publicQueueProjections/$queueId',
    );
    return doc == null
        ? null
        : parsePublicQueueProjection(doc, fallbackQueueId: queueId);
  }, isCustomer: isCustomer);

  @override
  Stream<LiveSnapshot<List<Ticket>>> watchActiveSessionTickets({
    required String orgId,
    required String queueId,
    required String sessionId,
    required Set<TicketStatus> statuses,
  }) {
    final wireStatuses = statuses.map((s) => s.wireValue).toList()..sort();
    observedTicketQueries.add((
      orgId: orgId,
      queueId: queueId,
      sessionId: sessionId,
      statuses: wireStatuses,
    ));
    return _pollStream(() async {
      // QR-23: (orgId ASC, queueId ASC, sessionId ASC, status ASC, sequenceNumber ASC)
      final docs = await runStructuredQuery(
        _client,
        collectionId: 'tickets',
        filters: [
          (field: 'orgId', op: 'EQUAL', value: orgId),
          (field: 'queueId', op: 'EQUAL', value: queueId),
          (field: 'sessionId', op: 'EQUAL', value: sessionId),
          (field: 'status', op: 'IN', value: wireStatuses),
        ],
        orderByField: 'sequenceNumber',
        descending: false,
      );
      return List<Ticket>.unmodifiable(docs.map(parseTicket));
    }, isCustomer: isCustomer);
  }

  Stream<LiveSnapshot<T>> _pollStream<T>(
    Future<T> Function() loader, {
    bool Function()? isCustomer,
  }) => Stream<LiveSnapshot<T>>.multi((controller) {
    var cancelled = false;
    String? lastSerialized;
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
          final signature = _signature(data);
          if (signature == lastSerialized) continue;
          lastSerialized = signature;
          controller.add(LiveSnapshot.server(data));
        } while (pendingTick && !cancelled);
      } catch (error, stackTrace) {
        if (cancelled) return;
        cancelled = true;
        timer?.cancel();
        unawaited(refreshSub?.cancel());
        if (error is ApiFailure &&
            error.errorCode == 'forbidden_org_access' &&
            (isCustomer?.call() ?? false)) {
          controller.addError(
            const ApiFailure(errorCode: 'forbidden_role'),
            stackTrace,
          );
        } else {
          controller.addError(error, stackTrace);
        }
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
              '${t.displayLabel}|${t.calledAt?.toIso8601String()}|'
              '${t.finalizedAt?.toIso8601String()}',
        )
        .join(';');
  }
  return value.toString();
}

/// Minimal [CustomerTicketRepository] shim backed by the real `joinQueue` /
/// `cancelTicket` Callables and `QR-21` / `QR-22` Firestore REST queries so
/// `defineQueueOpsRepositoryContract` can run end-to-end against the emulator.
final class EmulatorCustomerTicketShim implements CustomerTicketRepository {
  EmulatorCustomerTicketShim({
    required this._client,
    required this._callable,
    required this._uid,
    required this._refreshSignals,
    this.pollInterval = const Duration(milliseconds: 100),
  });

  final EmulatorSessionClient _client;
  final DawrCallableClient _callable;
  final String _uid;
  final Stream<void> _refreshSignals;
  final Duration pollInterval;

  @override
  Future<Ticket> joinQueue(String codeOrUrl) async {
    final res = await _callable.call(
      'joinQueue',
      data: {'codeOrUrl': codeOrUrl},
    );
    return parseTicket(requireWireMap(res, 'ticket'));
  }

  @override
  Future<CancelTicketResult> cancelTicket(String ticketId) async {
    final res = await _callable.call(
      'cancelTicket',
      data: {'ticketId': ticketId},
    );
    return CancelTicketResult(
      ticket: parseTicket(requireWireMap(res, 'ticket')),
      cooldownUntil: requireUtcDateTime(res, 'cooldownUntil'),
    );
  }

  @override
  Stream<LiveSnapshot<List<Ticket>>> watchCustomerActiveTickets() =>
      Stream<LiveSnapshot<List<Ticket>>>.multi((controller) {
        var cancelled = false;
        String? lastSig;
        Timer? timer;
        StreamSubscription<void>? refreshSub;
        var inFlight = false;
        var pending = false;

        Future<void> tick() async {
          if (cancelled) return;
          if (inFlight) {
            pending = true;
            return;
          }
          inFlight = true;
          try {
            do {
              pending = false;
              // QR-21: (customerUid ASC, status ASC, joinedAt ASC)
              final docs = await runStructuredQuery(
                _client,
                collectionId: 'tickets',
                filters: [
                  (field: 'customerUid', op: 'EQUAL', value: _uid),
                  (
                    field: 'status',
                    op: 'IN',
                    value: ['waiting', 'called', 'serving'],
                  ),
                ],
                orderByField: 'joinedAt',
                descending: false,
              );
              if (cancelled) return;
              final tickets = List<Ticket>.unmodifiable(docs.map(parseTicket));
              final sig = _signature(tickets);
              if (sig == lastSig) continue;
              lastSig = sig;
              controller.add(LiveSnapshot.server(tickets));
            } while (pending && !cancelled);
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
        refreshSub = _refreshSignals.listen((_) => unawaited(tick()));
        timer = Timer.periodic(pollInterval, (_) => unawaited(tick()));
        controller.onCancel = () {
          cancelled = true;
          timer?.cancel();
          return refreshSub?.cancel();
        };
      });

  @override
  Future<TicketHistoryPage> listCustomerTicketHistory({
    int pageSize = 20,
    TicketHistoryCursor? startAfterCursor,
  }) async {
    // QR-22: (customerUid ASC, status ASC, finalizedAt DESC)
    final docs = await runStructuredQuery(
      _client,
      collectionId: 'tickets',
      filters: [
        (field: 'customerUid', op: 'EQUAL', value: _uid),
        (
          field: 'status',
          op: 'IN',
          value: ['completed', 'completed_auto_closed', 'missed', 'canceled'],
        ),
      ],
      orderByField: 'finalizedAt',
      descending: true,
    );
    final items = docs.take(pageSize).map(parseTicket).toList(growable: false);
    return TicketHistoryPage(
      items: items,
      hasMore: docs.length > pageSize,
      nextCursor: null,
    );
  }

  @override
  Future<QueuePreview> lookupQueue(String codeOrUrl) =>
      throw UnimplementedError();

  @override
  Stream<LiveSnapshot<PublicQueueProjection>> watchPublicQueueProjection(
    String queueId,
  ) => throw UnimplementedError();

  @override
  Future<int> readAlertThreshold(String queueId) => throw UnimplementedError();
}

/// Admin helper for shifting Firestore timestamps and invoking compiled backend
/// workers (`autoSkipGraceTimer`, `hourlyMaintenanceSweep`) against the live
/// Firestore Emulator inside `advanceClock`.
final class EmulatorQueueOpsAdminHelper {
  EmulatorQueueOpsAdminHelper() : _http = HttpClient();

  final HttpClient _http;
  final EmulatorOrgAdminHelper orgAdmin = EmulatorOrgAdminHelper();

  Future<void> resetAll() => orgAdmin.resetAll();

  Future<List<Map<String, Object?>>> listDocuments(String collectionId) async {
    final url =
        '$emulatorFirestoreOrigin/v1/projects/$emulatorProjectId/databases/(default)/documents/$collectionId?pageSize=300';
    final request = await _http.getUrl(Uri.parse(url));
    request.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer $_ownerBearer',
    );
    final response = await request.close();
    final raw = await utf8.decoder.bind(response).join();
    if (response.statusCode == 404 || raw.isEmpty) return const [];
    final decoded = jsonDecode(raw) as Map<String, Object?>;
    final list = decoded['documents'] as List<Object?>? ?? const [];
    return list
        .whereType<Map<Object?, Object?>>()
        .map((m) => m.cast<String, Object?>())
        .toList(growable: false);
  }

  /// Shifts timestamp fields on every document in [collectionId] back by
  /// [delta] so real wall-clock Callables observe elapsed wait/service times.
  Future<void> shiftDocumentTimestampsBack(
    String collectionId,
    List<String> fields,
    Duration delta,
  ) async {
    final docs = await listDocuments(collectionId);
    for (final doc in docs) {
      final name = doc['name'] as String?;
      final docFields = (doc['fields'] as Map?)?.cast<String, Object?>();
      if (name == null || docFields == null) continue;
      final patchFields = <String, Object?>{};
      final mask = <String>[];
      for (final field in fields) {
        final tsMap = docFields[field] as Map?;
        final tsString = tsMap?['timestampValue'] as String?;
        if (tsString == null) continue;
        final shifted = DateTime.parse(tsString).toUtc().subtract(delta);
        patchFields[field] = {'timestampValue': shifted.toIso8601String()};
        mask.add('updateMask.fieldPaths=$field');
      }
      if (patchFields.isEmpty) continue;
      final patchReq = await _http.patchUrl(
        Uri.parse('$emulatorFirestoreOrigin/v1/$name?${mask.join('&')}'),
      );
      patchReq.headers.contentType = ContentType.json;
      patchReq.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer $_ownerBearer',
      );
      patchReq.write(jsonEncode({'fields': patchFields}));
      final patchRes = await patchReq.close();
      await patchRes.drain<void>();
    }
  }

  /// Runs the real compiled `executeAutoSkipGraceTimer` worker for every
  /// `called` ticket whose `graceExpiresAt <= now`.
  Future<void> runDueAutoSkips(DateTime now) async {
    final docs = await listDocuments('tickets');
    final payloads = <Map<String, Object?>>[];
    for (final doc in docs) {
      final fields = (doc['fields'] as Map?)?.cast<String, Object?>();
      if (fields == null) continue;
      final status = (fields['status'] as Map?)?['stringValue'] as String?;
      final graceRaw =
          (fields['graceExpiresAt'] as Map?)?['timestampValue'] as String?;
      final callNonce =
          (fields['callNonce'] as Map?)?['stringValue'] as String?;
      final ticketId = (fields['ticketId'] as Map?)?['stringValue'] as String?;
      final queueId = (fields['queueId'] as Map?)?['stringValue'] as String?;
      final orgId = (fields['orgId'] as Map?)?['stringValue'] as String?;
      if (status != 'called' ||
          graceRaw == null ||
          callNonce == null ||
          ticketId == null ||
          queueId == null ||
          orgId == null) {
        continue;
      }
      final grace = DateTime.parse(graceRaw).toUtc();
      if (!grace.isAfter(now)) {
        payloads.add({
          'orgId': orgId,
          'queueId': queueId,
          'ticketId': ticketId,
          'callNonce': callNonce,
          'graceExpiresAt': grace.toIso8601String(),
        });
      }
    }
    if (payloads.isEmpty) return;
    final script = r'''
const { getApps, initializeApp } = require('firebase-admin/app');
const { getFirestore } = require('firebase-admin/firestore');
const { executeAutoSkipGraceTimer } = require('./lib/timers/auto-skip');
if (getApps().length === 0) initializeApp();
const db = getFirestore();
const input = JSON.parse(process.argv[1]);
const nowDate = new Date(input.now);
Promise.all(
  input.payloads.map((p) =>
    executeAutoSkipGraceTimer({ db, now: () => nowDate }, p)
  )
).then(
  () => process.exit(0),
  (err) => { console.error(err); process.exit(1); }
);
''';
    await _runNodeWorker(script, {
      'now': now.toUtc().toIso8601String(),
      'payloads': payloads,
    });
  }

  /// Runs the real compiled `executeHourlyMaintenanceSweep` worker against
  /// the live Firestore Emulator at [now].
  Future<void> runMaintenanceSweep(DateTime now) async {
    final script = r'''
const { getApps, initializeApp } = require('firebase-admin/app');
const { getFirestore } = require('firebase-admin/firestore');
const { executeHourlyMaintenanceSweep } = require('./lib/scheduled/maintenance');
if (getApps().length === 0) initializeApp();
const db = getFirestore();
const nowDate = new Date(process.argv[1]);
executeHourlyMaintenanceSweep({ db, now: () => nowDate }).then(
  () => process.exit(0),
  (err) => { console.error(err); process.exit(1); }
);
''';
    await _runNodeWorker(script, now.toUtc().toIso8601String());
  }

  /// Returns `true` if any currently `serving` ticket has reached the 4-hour
  /// stuck-serving threshold relative to [now].
  Future<bool> hasDueStuckServing(DateTime now) async {
    final threshold = now.toUtc().subtract(const Duration(hours: 4));
    final docs = await listDocuments('tickets');
    for (final doc in docs) {
      final fields = (doc['fields'] as Map?)?.cast<String, Object?>();
      if (fields == null) continue;
      final status = (fields['status'] as Map?)?['stringValue'] as String?;
      final startedRaw =
          (fields['servingStartedAt'] as Map?)?['timestampValue'] as String?;
      if (status != 'serving' || startedRaw == null) continue;
      if (!DateTime.parse(startedRaw).toUtc().isAfter(threshold)) {
        return true;
      }
    }
    return false;
  }

  /// Shifts timestamp fields on every document in [collectionId] forward by
  /// [delta]. Used only before invoking midnight sweep at a synthetic future
  /// Cairo timestamp so recently created `serving` tickets keep their true
  /// simulated serving duration and are handled atomically by midnight reset.
  Future<void> shiftDocumentTimestampsForward(
    String collectionId,
    List<String> fields,
    Duration delta,
  ) => shiftDocumentTimestampsBack(collectionId, fields, -delta);

  Future<void> _runNodeWorker(String script, Object arg) async {
    final proc = await Process.run(
      'node',
      ['-e', script, arg is String ? arg : jsonEncode(arg)],
      workingDirectory:
          '${Directory.current.parent.path}${Platform.pathSeparator}functions',
      environment: {
        'GCLOUD_PROJECT': emulatorProjectId,
        'GOOGLE_CLOUD_PROJECT': emulatorProjectId,
        'FIRESTORE_EMULATOR_HOST': '127.0.0.1:$_firestorePort',
        'FIREBASE_AUTH_EMULATOR_HOST': '127.0.0.1:$_authPort',
      },
    );
    if (proc.exitCode != 0) {
      throw StateError(
        'Emulator worker exited ${proc.exitCode}: ${proc.stderr}',
      );
    }
  }

  void dispose() {
    orgAdmin.dispose();
    _http.close(force: true);
  }
}

/// Action chosen for the maintenance worker after shifting the emulator clock.
enum EmulatorMaintenanceAction {
  /// Run no maintenance sweep.
  none,

  /// Run the real 4-hour stuck-serving sweep on the real wall clock.
  stuckServingOnRealClock,

  /// Align active `servingStartedAt` to the synthetic midnight clock and run
  /// the Cairo midnight sweep.
  midnightOnVirtualClock,

  /// Re-run the Cairo midnight sweep at the synthetic clock to verify that a
  /// reopened post-midnight session stays open.
  midnightIdempotencyOnVirtualClock,
}

/// Pure decision helper keeping the emulator 4-hour auto-close test
/// independent of the real time of day (`AIR-173-001`).
EmulatorMaintenanceAction decideEmulatorMaintenanceAction({
  required bool midnightSweepEnabled,
  required String currentCairoDate,
  required String lastVirtualCairoDate,
  required DateTime realNow,
  required bool hasDueStuckServing,
}) {
  if (midnightSweepEnabled && currentCairoDate != lastVirtualCairoDate) {
    return EmulatorMaintenanceAction.midnightOnVirtualClock;
  }
  if (hasDueStuckServing) {
    return EmulatorMaintenanceAction.stuckServingOnRealClock;
  }
  if (midnightSweepEnabled &&
      CairoTime.dateString(realNow) != currentCairoDate) {
    return EmulatorMaintenanceAction.midnightIdempotencyOnVirtualClock;
  }
  return EmulatorMaintenanceAction.none;
}

/// Builds a [ProviderFixture] running the real [FirebaseQueueOpsRepository]
/// and [FirebaseOrganizationRepository] against the local Firebase Emulator
/// Suite (`Auth`, `Firestore` with live Access Rules & 16 composite indexes,
/// and `europe-west3` `Functions`).
Future<ProviderFixture> createEmulatorQueueOpsFixture({
  required EmulatorMockSmtpServer smtp,
  DateTime Function()? now,
  bool Function()? midnightSweepEnabled,
}) async {
  final admin = EmulatorQueueOpsAdminHelper();
  await admin.resetAll();
  smtp.delivers = true;
  smtp.messageCount = 0;

  final clock = now ?? () => DateTime.now().toUtc();
  final allowMidnightSweep = midnightSweepEnabled ?? () => false;
  final clients = <EmulatorSessionClient>[];
  final authRepos = <FirebaseAuthRepository>[];
  final refreshBus = StreamController<void>.broadcast();
  var userSeq = 0;
  var virtualOffset = Duration.zero;
  var lastVirtualCairoDate = CairoTime.dateString(clock());

  void notifyRefresh() {
    if (!refreshBus.isClosed) refreshBus.add(null);
  }

  Future<
    ({
      String uid,
      EmulatorSessionClient client,
      DawrCallableClient callable,
      FirebaseOrganizationRepository org,
      FirebaseQueueOpsRepository queueOps,
      EmulatorQueueOpsReadGateway queueOpsReads,
    })
  >
  createAccount({required AccountRole role, bool emailVerified = true}) async {
    userSeq++;
    final email =
        'qops-emu-${DateTime.now().microsecondsSinceEpoch}-$userSeq@dawr.test';
    final client = EmulatorSessionClient();
    final google = EmulatorGoogleSignInAdapter();
    final authRepo = FirebaseAuthRepository.fromGateways(
      auth: client,
      profiles: client.createProfileGateway(),
      callableClient: client.createCallableClient(),
      googleSignIn: google,
    );
    clients.add(client);
    authRepos.add(authRepo);

    await authRepo.signUpWithEmail(email: email, password: 'Password123!');
    if (emailVerified) {
      await authRepo.sendEmailVerification();
      await admin.orgAdmin.base.verifyEmail(email);
      await authRepo.refreshCurrentUser();
    }
    await authRepo.registerUser(
      role: role,
      displayName: 'User $userSeq',
      language: 'en',
    );
    final isCust = role == AccountRole.customer;
    final callable = DawrCallableClient.fromInvoker((
      name,
      data,
      timeout,
    ) async {
      final result = await client.invokeCallable(name, data, timeout);
      notifyRefresh();
      await Future<void>.delayed(const Duration(milliseconds: 15));
      return result;
    });
    final orgReads = EmulatorOrganizationReadGateway(
      client,
      isCustomer: () => isCust,
      refreshSignals: refreshBus.stream,
    );
    final orgRepo = FirebaseOrganizationRepository.fromGateways(
      reads: orgReads,
      callableClient: callable,
      currentUid: () => authRepo.currentUser?.uid,
      isCustomer: () => isCust,
    );
    final queueOpsReads = EmulatorQueueOpsReadGateway(
      client,
      isCustomer: () => isCust,
      refreshSignals: refreshBus.stream,
    );
    final queueOpsRepo = FirebaseQueueOpsRepository.fromGateways(
      reads: queueOpsReads,
      callableClient: callable,
      currentUid: () => authRepo.currentUser?.uid,
      isCustomer: () => isCust,
    );
    return (
      uid: authRepo.currentUser!.uid,
      client: client,
      callable: callable,
      org: orgRepo,
      queueOps: queueOpsRepo,
      queueOpsReads: queueOpsReads,
    );
  }

  return (
    createProvider:
        ({
          bool emailVerified = true,
          Duration reauthAge = Duration.zero,
        }) async {
          final a = await createAccount(
            role: AccountRole.serviceProvider,
            emailVerified: emailVerified,
          );
          return (uid: a.uid, organization: a.org, queueOps: a.queueOps);
        },
    createCustomerCaller: () async {
      final a = await createAccount(role: AccountRole.customer);
      return (uid: a.uid, organization: a.org, queueOps: a.queueOps);
    },
    createCustomer: () async {
      final a = await createAccount(role: AccountRole.customer);
      return EmulatorCustomerTicketShim(
        client: a.client,
        callable: a.callable,
        uid: a.uid,
        refreshSignals: refreshBus.stream,
      );
    },
    setInviteEmailDelivery: (bool delivers) async {
      smtp.delivers = delivers;
    },
    advanceClock: (Duration delta) async {
      // Allow real wall-clock Callables (which truncate timestamps to whole
      // seconds via toIsoUtcString) to observe strictly advancing seconds.
      if (delta > Duration.zero && delta <= const Duration(seconds: 5)) {
        await Future<void>.delayed(delta + const Duration(milliseconds: 100));
      }
      virtualOffset += delta;
      final realNow = clock();
      final virtualNow = realNow.add(virtualOffset);
      final currentCairoDate = CairoTime.dateString(virtualNow);

      await admin.shiftDocumentTimestampsBack('tickets', [
        'joinedAt',
        'calledAt',
        'graceExpiresAt',
        'servingStartedAt',
        'completedAt',
        'finalizedAt',
      ], delta);
      await admin.shiftDocumentTimestampsBack('rateLimits', [
        'windowStart',
      ], delta);

      await admin.runDueAutoSkips(realNow);

      final isMidnight = allowMidnightSweep();
      final hasDueStuck =
          !(isMidnight && currentCairoDate != lastVirtualCairoDate) &&
          await admin.hasDueStuckServing(realNow);
      final action = decideEmulatorMaintenanceAction(
        midnightSweepEnabled: isMidnight,
        currentCairoDate: currentCairoDate,
        lastVirtualCairoDate: lastVirtualCairoDate,
        realNow: realNow,
        hasDueStuckServing: hasDueStuck,
      );
      switch (action) {
        case EmulatorMaintenanceAction.midnightOnVirtualClock:
          lastVirtualCairoDate = currentCairoDate;
          // Align active serving timestamps to the synthetic midnight clock so
          // the real midnightReset transaction closes serving + waiting/called
          // atomically rather than triggering the 4h stuck-serving pre-pass.
          if (virtualOffset > Duration.zero) {
            await admin.shiftDocumentTimestampsForward('tickets', [
              'servingStartedAt',
            ], virtualOffset);
          }
          await admin.runMaintenanceSweep(virtualNow);
        case EmulatorMaintenanceAction.stuckServingOnRealClock:
          await admin.runMaintenanceSweep(realNow);
        case EmulatorMaintenanceAction.midnightIdempotencyOnVirtualClock:
          // Still inside Cairo hour 00 after midnight reset — verify idempotency.
          await admin.runMaintenanceSweep(virtualNow);
        case EmulatorMaintenanceAction.none:
          break;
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
}
