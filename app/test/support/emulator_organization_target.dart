import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dawr/core/data/callable_client.dart';
import 'package:dawr/core/data/firebase_error_mapper.dart';
import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/core/domain/live_snapshot.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/auth/data/firebase_auth_repository.dart';
import 'package:dawr/features/auth/domain/auth_models.dart';
import 'package:dawr/features/organization/data/firebase_organization_repository.dart';
import 'package:dawr/features/queue_ops/domain/queue_ops_repository.dart';

import 'emulator_auth_target.dart';
import 'provider_fixture.dart';

const _ownerBearer = 'owner';

const _smtpPort = int.fromEnvironment(
  'DAWR_EMULATOR_SMTP_PORT',
  defaultValue: 25025,
);
const _authPort = int.fromEnvironment(
  'DAWR_AUTH_EMULATOR_PORT',
  defaultValue: 9099,
);
const _firestorePort = int.fromEnvironment(
  'DAWR_FIRESTORE_EMULATOR_PORT',
  defaultValue: 8080,
);

/// Minimal local loopback SMTP server on `127.0.0.1:25025` (or
/// `DAWR_EMULATOR_SMTP_PORT`) matching the built-in emulator endpoint in
/// `functions/src/integrations/email-dispatcher.ts`.
final class EmulatorMockSmtpServer {
  EmulatorMockSmtpServer._(this._server);

  final ServerSocket _server;
  final Set<Socket> _sockets = {};
  bool delivers = true;
  int messageCount = 0;

  static Future<EmulatorMockSmtpServer> start({int port = _smtpPort}) async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, port);
    final mock = EmulatorMockSmtpServer._(server);
    server.listen(mock._handleConnection);
    return mock;
  }

  void _handleConnection(Socket socket) {
    _sockets.add(socket);
    socket.done.whenComplete(() => _sockets.remove(socket));
    var buffer = '';
    var inData = false;
    socket.write('220 127.0.0.1 ESMTP DawrDartMock\r\n');

    socket.listen((bytes) {
      buffer += utf8.decode(bytes, allowMalformed: true);
      while (true) {
        if (inData) {
          final end = buffer.indexOf('\r\n.\r\n');
          if (end < 0) return;
          buffer = buffer.substring(end + 5);
          inData = false;
          messageCount++;
          socket.write(
            delivers
                ? '250 2.0.0 OK\r\n'
                : '550 5.1.1 Simulated SMTP delivery failure\r\n',
          );
          continue;
        }
        final nl = buffer.indexOf('\r\n');
        if (nl < 0) return;
        final line = buffer.substring(0, nl);
        buffer = buffer.substring(nl + 2);
        final upper = line.toUpperCase();
        if (upper.startsWith('EHLO')) {
          socket.write('250-127.0.0.1\r\n250 SIZE 10485760\r\n');
        } else if (upper.startsWith('HELO') ||
            upper.startsWith('MAIL FROM:') ||
            upper.startsWith('RCPT TO:') ||
            upper.startsWith('RSET') ||
            upper.startsWith('NOOP')) {
          socket.write('250 2.0.0 OK\r\n');
        } else if (upper == 'DATA') {
          inData = true;
          socket.write('354 End data with <CR><LF>.<CR><LF>\r\n');
        } else if (upper == 'QUIT') {
          socket.write('221 2.0.0 Bye\r\n');
          unawaited(socket.close());
        } else {
          socket.write('502 Command not implemented\r\n');
        }
      }
    }, onError: (_) {});
  }

  Future<void> close() async {
    for (final socket in _sockets.toList()) {
      socket.destroy();
    }
    await _server.close();
  }
}

/// Host Dart VM test substitute for [FirestoreOrganizationReadGateway] that
/// executes equivalent `QR-03`, `QR-06`, `QR-08`, `QR-13`–`QR-15` structured
/// queries (including `orderBy`) by polling the local Firestore Emulator REST
/// API. Always emits `LiveSnapshot.server`; live Android Firestore SDK
/// listener/cache behavior is verified in #169 before the default provider swap.
final class EmulatorOrganizationReadGateway implements OrganizationReadGateway {
  EmulatorOrganizationReadGateway(
    this._client, {
    this.pollInterval = const Duration(milliseconds: 120),
    this.isCustomer,
    this._refreshSignals,
  });

  final EmulatorSessionClient _client;
  final Duration pollInterval;
  final bool Function()? isCustomer;
  final Stream<void>? _refreshSignals;

  final List<OrganizationQueueQuery> observedQueries = [];

  @override
  Stream<LiveSnapshot<Organization?>> watchOrganization(String orgId) =>
      _pollStream(() async {
        final doc = await _client.getFirestoreDoc('organizations/$orgId');
        return doc == null
            ? null
            : parseOrganization(doc, fallbackOrgId: orgId);
      }, isCustomer: isCustomer);

  @override
  Stream<LiveSnapshot<List<QueueConfig>>> watchQueues(
    OrganizationQueueQuery query,
  ) {
    observedQueries.add(query);
    final (filters, orderByField, descending) = switch (query) {
      // QR-13: (orgId ASC, archived ASC, createdAt ASC)
      AdminActiveQueuesQuery(:final orgId) => (
        [
          (field: 'orgId', op: 'EQUAL', value: orgId),
          (field: 'archived', op: 'EQUAL', value: false),
        ],
        'createdAt',
        false,
      ),
      // QR-14: (orgId ASC, createdAt ASC)
      AdminAllQueuesQuery(:final orgId) => (
        [(field: 'orgId', op: 'EQUAL', value: orgId)],
        'createdAt',
        false,
      ),
      // QR-15: (orgId ASC, archived ASC, assignedStaffUids CONTAINS, createdAt ASC)
      StaffAssignedQueuesQuery(:final orgId, :final staffUid) => (
        [
          (field: 'orgId', op: 'EQUAL', value: orgId),
          (field: 'archived', op: 'EQUAL', value: false),
          (field: 'assignedStaffUids', op: 'ARRAY_CONTAINS', value: staffUid),
        ],
        'createdAt',
        false,
      ),
    };
    return _pollStream(() async {
      final docs = await runStructuredQuery(
        _client,
        collectionId: 'queues',
        filters: filters,
        orderByField: orderByField,
        descending: descending,
      );
      return List<QueueConfig>.unmodifiable(docs.map(parseQueueConfig));
    }, isCustomer: isCustomer);
  }

  @override
  Stream<LiveSnapshot<List<StaffMember>>> watchStaffMembers(String orgId) =>
      _pollStream(() async {
        // QR-06: (orgId ASC, joinedAt DESC)
        final docs = await runStructuredQuery(
          _client,
          collectionId: 'staffMembers',
          filters: [(field: 'orgId', op: 'EQUAL', value: orgId)],
          orderByField: 'joinedAt',
          descending: true,
        );
        return List<StaffMember>.unmodifiable(docs.map(parseStaffMember));
      }, isCustomer: isCustomer);

  @override
  Stream<LiveSnapshot<List<StaffInvite>>> watchPendingStaffInvites(
    String orgId,
  ) => _pollStream(() async {
    // QR-08: (orgId ASC, status ASC, createdAt DESC)
    final docs = await runStructuredQuery(
      _client,
      collectionId: 'staffInvites',
      filters: [
        (field: 'orgId', op: 'EQUAL', value: orgId),
        (field: 'status', op: 'EQUAL', value: 'pending'),
      ],
      orderByField: 'createdAt',
      descending: true,
    );
    return List<StaffInvite>.unmodifiable(docs.map(parseStaffInvite));
  }, isCustomer: isCustomer);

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
  if (value is Organization) {
    return '${value.orgId}|${value.nameAr}|${value.nameEn}|${value.category}|${value.activeQueueCount}|${value.staffCount}|${value.updatedAt.toIso8601String()}';
  }
  if (value is List<QueueConfig>) {
    return value
        .map(
          (q) =>
              '${q.queueId}|${q.status}|${q.archived}|${q.fallbackCode}|${q.prefix}|${q.alertThreshold}|${q.updatedAt.toIso8601String()}',
        )
        .join(';');
  }
  if (value is List<StaffMember>) {
    return value
        .map(
          (m) =>
              '${m.uid}|${m.displayName}|${m.assignedQueueIds.join(',')}|${m.joinedAt.toIso8601String()}',
        )
        .join(';');
  }
  if (value is List<StaffInvite>) {
    return value
        .map(
          (i) =>
              '${i.inviteId}|${i.status}|${i.inviteCode}|${i.expiresAt.toIso8601String()}',
        )
        .join(';');
  }
  return value.toString();
}

/// Runs a Firestore Emulator REST `runQuery` with exact `where` + `orderBy`
/// clauses matching `firebase/firestore.indexes.json`.
Future<List<Map<String, Object?>>> runStructuredQuery(
  EmulatorSessionClient client, {
  required String collectionId,
  required List<({String field, String op, Object value})> filters,
  required String orderByField,
  required bool descending,
  String? bearerTokenOverride,
}) async {
  final http = HttpClient();
  try {
    final token = bearerTokenOverride ?? client.idToken;
    final structuredFilters = filters
        .map(
          (f) => <String, Object?>{
            'fieldFilter': {
              'field': {'fieldPath': f.field},
              'op': f.op,
              'value': encodeFirestoreValue(f.value),
            },
          },
        )
        .toList();
    final where = structuredFilters.length == 1
        ? structuredFilters.single
        : {
            'compositeFilter': {'op': 'AND', 'filters': structuredFilters},
          };
    final request = await http.postUrl(
      Uri.parse(
        '$emulatorFirestoreOrigin/v1/projects/$emulatorProjectId/databases/(default)/documents:runQuery',
      ),
    );
    request.headers.contentType = ContentType.json;
    if (token != null) {
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    }
    request.write(
      jsonEncode({
        'structuredQuery': {
          'from': [
            {'collectionId': collectionId},
          ],
          'where': where,
          'orderBy': [
            {
              'field': {'fieldPath': orderByField},
              'direction': descending ? 'DESCENDING' : 'ASCENDING',
            },
          ],
        },
      }),
    );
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
    final docs = <Map<String, Object?>>[];
    for (final item in decoded) {
      if (item is Map && item['document'] is Map) {
        docs.add(
          decodeFirestoreDocument(
            (item['document'] as Map).cast<String, Object?>(),
          ),
        );
      }
    }
    return docs;
  } finally {
    http.close(force: true);
  }
}

/// Minimal `QueueOpsRepository` shim invoking `transitionQueueStatus` directly
/// against the Functions emulator so the shared `OrganizationRepository`
/// contract suite can open/pause/close Queues end-to-end.
final class EmulatorQueueOpsShim implements QueueOpsRepository {
  EmulatorQueueOpsShim(this._callable);

  final DawrCallableClient _callable;

  @override
  Future<QueueTransitionResult> transitionQueueStatus({
    required String orgId,
    required String queueId,
    required QueueTransitionAction action,
  }) async {
    final res = await _callable.call(
      'transitionQueueStatus',
      data: {'orgId': orgId, 'queueId': queueId, 'action': action.wireValue},
    );
    final statusName = res['status'] as String;
    final status = QueueStatus.values.firstWhere((s) => s.name == statusName);
    final updatedAtRaw = res['updatedAt'];
    final updatedAt = updatedAtRaw is String
        ? DateTime.parse(updatedAtRaw).toUtc()
        : DateTime.now().toUtc();
    return QueueTransitionResult(
      queueId: (res['queueId'] as String?) ?? queueId,
      status: status,
      sessionId: res['sessionId'] as String?,
      canceledTicketCount: (res['canceledTicketCount'] as num?)?.toInt() ?? 0,
      updatedAt: updatedAt,
    );
  }

  @override
  Future<Ticket> addWalkInTicket({
    required String requestId,
    required String orgId,
    required String queueId,
    String? walkInLabel,
  }) => throw UnimplementedError();

  @override
  Future<AdvanceTicketResult> advanceTicket({
    required String orgId,
    required String queueId,
    required AdvanceAction action,
    String? requestId,
    String? ticketId,
  }) => throw UnimplementedError();

  @override
  Stream<LiveSnapshot<PublicQueueProjection>> watchPublicQueueProjection(
    String queueId,
  ) => throw UnimplementedError();

  @override
  Stream<LiveSnapshot<List<Ticket>>> watchActiveSessionTickets({
    required String orgId,
    required String queueId,
    required String sessionId,
    required Set<TicketStatus> statuses,
  }) => throw UnimplementedError();
}

/// Admin REST helper for shifting time-based emulator documents (`rateLimits`,
/// `staffInvites.expiresAt`) inside `advanceClock` during contract runs.
final class EmulatorOrgAdminHelper {
  EmulatorOrgAdminHelper() : _http = HttpClient();

  final HttpClient _http;
  final EmulatorAdminHelper base = EmulatorAdminHelper();

  Future<void> resetAll() => base.resetAll();

  /// Shifts `rateLimits/*.windowStart` or `staffInvites/*.expiresAt` back by
  /// [delta] so wall-clock Cloud Functions observe expired windows without
  /// sleeping for hours or days.
  Future<void> shiftCollectionTimestampsBack(
    String collectionId,
    String timestampField,
    Duration delta,
  ) async {
    final listUrl =
        '$emulatorFirestoreOrigin/v1/projects/$emulatorProjectId/databases/(default)/documents/$collectionId';
    final request = await _http.getUrl(Uri.parse(listUrl));
    request.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer $_ownerBearer',
    );
    final response = await request.close();
    final raw = await utf8.decoder.bind(response).join();
    if (response.statusCode == 404 || raw.isEmpty) return;
    final decoded = jsonDecode(raw) as Map<String, Object?>;
    final docs = decoded['documents'] as List<Object?>? ?? const [];
    for (final item in docs) {
      if (item is! Map) continue;
      final name = item['name'] as String?;
      final fields = (item['fields'] as Map?)?.cast<String, Object?>();
      final tsMap = fields?[timestampField] as Map?;
      final tsString = tsMap?['timestampValue'] as String?;
      if (name == null || tsString == null) continue;
      final shifted = DateTime.parse(tsString).toUtc().subtract(delta);
      final patchReq = await _http.patchUrl(
        Uri.parse(
          '$emulatorFirestoreOrigin/v1/$name?updateMask.fieldPaths=$timestampField',
        ),
      );
      patchReq.headers.contentType = ContentType.json;
      patchReq.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer $_ownerBearer',
      );
      patchReq.write(
        jsonEncode({
          'fields': {
            timestampField: {'timestampValue': shifted.toIso8601String()},
          },
        }),
      );
      final patchRes = await patchReq.close();
      await patchRes.drain<void>();
    }
  }

  void dispose() {
    base.dispose();
    _http.close(force: true);
  }
}

/// Builds a [ProviderFixture] running the real [FirebaseOrganizationRepository]
/// and [DawrCallableClient] against the local Firebase Emulator Suite.
Future<ProviderFixture> createEmulatorProviderFixture({
  required EmulatorMockSmtpServer smtp,
}) async {
  final admin = EmulatorOrgAdminHelper();
  await admin.resetAll();
  smtp.delivers = true;
  smtp.messageCount = 0;

  final clients = <EmulatorSessionClient>[];
  final authRepos = <FirebaseAuthRepository>[];
  final refreshBus = StreamController<void>.broadcast();
  var userSeq = 0;

  void notifyRefresh() {
    if (!refreshBus.isClosed) refreshBus.add(null);
  }

  Future<ProviderSession> createAccount({
    required AccountRole role,
    bool emailVerified = true,
    Duration reauthAge = Duration.zero,
  }) async {
    userSeq++;
    final email =
        'org-emu-${DateTime.now().microsecondsSinceEpoch}-$userSeq@dawr.test';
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
      await admin.base.verifyEmail(email);
      await authRepo.refreshCurrentUser();
    }
    await authRepo.registerUser(
      role: role,
      displayName: 'User $userSeq',
      language: 'en',
    );
    final isCust = role == AccountRole.customer;
    final baseCallable = DawrCallableClient.fromInvoker((
      name,
      data,
      timeout,
    ) async {
      final Object? result;
      if (reauthAge > Duration.zero && name == 'deleteOrganization') {
        // The Auth Emulator sets `tokensValidAfterTime` to user creation time,
        // so `verifyIdToken(rawToken, true)` rejects forged older `auth_time`
        // JWTs as `unauthenticated`. Invoke the real compiled
        // `deleteOrganization.run` handler against the live Firestore Emulator
        // with `rawToken: ''` and aged `auth_time` — matching
        // `functions/test/emulator/organization-lifecycle.test.ts`.
        final uid = authRepo.currentUser!.uid;
        final nowSec = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
        final agedAuthTime = nowSec - reauthAge.inSeconds;
        final script = r'''
const { deleteOrganization } = require('./functions/lib/commands/organizations');
const input = JSON.parse(process.argv[1]);
deleteOrganization.run({
  data: input.data,
  auth: {
    uid: input.uid,
    rawToken: '',
    token: {
      uid: input.uid,
      role: 'service_provider',
      email_verified: true,
      auth_time: input.authTime,
    },
  },
  rawRequest: {},
  acceptsStreaming: false,
}).then(
  (res) => { process.stdout.write(JSON.stringify({ ok: true, result: res })); },
  (err) => { process.stdout.write(JSON.stringify({ ok: false, code: err.code || 'internal', details: err.details || null })); },
);
''';
        final proc = await Process.run(
          'node',
          [
            '-e',
            script,
            jsonEncode({'uid': uid, 'authTime': agedAuthTime, 'data': data}),
          ],
          workingDirectory: Directory.current.parent.path,
          environment: {
            'GCLOUD_PROJECT': emulatorProjectId,
            'GOOGLE_CLOUD_PROJECT': emulatorProjectId,
            'FIRESTORE_EMULATOR_HOST': '127.0.0.1:$_firestorePort',
            'FIREBASE_AUTH_EMULATOR_HOST': '127.0.0.1:$_authPort',
          },
        );
        if (proc.exitCode != 0) {
          throw StateError(
            'deleteOrganization.run exited ${proc.exitCode}: ${proc.stderr}',
          );
        }
        final decoded =
            jsonDecode(proc.stdout.toString()) as Map<String, Object?>;
        if (decoded['ok'] != true) {
          throw mapFunctionsErrorPayload(
            code: (decoded['code'] as String? ?? 'internal'),
            details: decoded['details'],
          );
        }
        result = decoded['result'];
      } else {
        result = await client.invokeCallable(name, data, timeout);
      }
      notifyRefresh();
      await Future<void>.delayed(const Duration(milliseconds: 15));
      return result;
    });

    final reads = EmulatorOrganizationReadGateway(
      client,
      isCustomer: () => isCust,
      refreshSignals: refreshBus.stream,
    );
    final orgRepo = FirebaseOrganizationRepository.fromGateways(
      reads: reads,
      callableClient: baseCallable,
      currentUid: () => authRepo.currentUser?.uid,
      isCustomer: () => isCust,
    );
    return (
      uid: authRepo.currentUser!.uid,
      organization: orgRepo,
      queueOps: EmulatorQueueOpsShim(baseCallable),
    );
  }

  return (
    createProvider:
        ({bool emailVerified = true, Duration reauthAge = Duration.zero}) =>
            createAccount(
              role: AccountRole.serviceProvider,
              emailVerified: emailVerified,
              reauthAge: reauthAge,
            ),
    createCustomerCaller: () => createAccount(role: AccountRole.customer),
    createCustomer: () async =>
        throw UnimplementedError('CustomerTicketRepository is wired in #165.'),
    setInviteEmailDelivery: (bool delivers) async {
      smtp.delivers = delivers;
    },
    advanceClock: (Duration delta) async {
      if (delta >= const Duration(days: 7)) {
        await admin.shiftCollectionTimestampsBack(
          'staffInvites',
          'expiresAt',
          delta,
        );
      }
      await admin.shiftCollectionTimestampsBack(
        'rateLimits',
        'windowStart',
        delta,
      );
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
