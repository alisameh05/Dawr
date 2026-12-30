import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dawr/core/data/callable_client.dart';
import 'package:dawr/core/data/firebase_error_mapper.dart';
import 'package:dawr/core/domain/analytics_review_models.dart';
import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/analytics/data/firebase_analytics_repository.dart';
import 'package:dawr/features/auth/data/firebase_auth_repository.dart';
import 'package:dawr/features/auth/domain/auth_models.dart';
import 'package:dawr/features/customer_ticket/data/firebase_customer_ticket_repository.dart';
import 'package:dawr/features/organization/data/firebase_organization_repository.dart';
import 'package:dawr/features/queue_ops/data/firebase_queue_ops_repository.dart';
import 'package:dawr/features/reviews/data/firebase_review_repository.dart';

import 'analytics_repository_contract.dart';
import 'emulator_auth_target.dart';
import 'emulator_customer_ticket_target.dart';
import 'emulator_organization_target.dart';
import 'emulator_queue_ops_target.dart';
import 'provider_fixture.dart';
import 'review_repository_contract.dart';

const _authPort = int.fromEnvironment(
  'DAWR_AUTH_EMULATOR_PORT',
  defaultValue: 9099,
);
const _firestorePort = int.fromEnvironment(
  'DAWR_FIRESTORE_EMULATOR_PORT',
  defaultValue: 8080,
);

/// Recorded `API-30` Review query parameters for asserting `QR-35`–`QR-38`,
/// `limit(pageSize + 1)`, and `startAfterDocument` parity.
typedef ObservedReviewQuery = ({
  OrganizationReviewsQuery query,
  int limit,
  bool hasStartAfterCursor,
});

/// Opaque cursor token mirroring Firestore `DocumentSnapshot`
/// `(createdAt DESC, __name__ DESC)` tie-breaking.
final class EmulatorReviewCursorToken {
  const EmulatorReviewCursorToken({
    required this.documentName,
    required this.rawCreatedAt,
  });

  final String documentName;
  final Map<String, Object?> rawCreatedAt;
}

/// Host Dart VM substitute for [FirestoreAnalyticsReadGateway] executing real
/// `QR-29` direct `get` and `QR-30` / `QR-31` structured queries against the
/// local Firestore Emulator REST API with live Access Rules and all 16
/// composite indexes.
final class EmulatorAnalyticsReadGateway implements AnalyticsReadGateway {
  EmulatorAnalyticsReadGateway(this._client, {this.isCustomer});

  final EmulatorSessionClient _client;
  final bool Function()? isCustomer;
  final List<DailyQueueStatsQuery> observedQueries = [];

  @override
  Future<DailyQueueStatsReadResult> queryDailyQueueStats(
    DailyQueueStatsQuery query,
  ) async {
    observedQueries.add(query);
    try {
      switch (query) {
        case SingleDayQueueStatsQuery():
          // QR-29: direct get on dailyQueueStats/{queueId}_{dateCairo}
          final doc = await _client.getFirestoreDoc(
            'dailyQueueStats/${query.documentId}',
          );
          if (doc == null) {
            return (items: const <DailyQueueStats>[], isFromCache: false);
          }
          return (
            items: List<DailyQueueStats>.unmodifiable([
              parseDailyQueueStats(doc),
            ]),
            isFromCache: false,
          );

        case OrgDateRangeStatsQuery():
          // QR-30: (orgId ASC, dateCairo ASC)
          final docs = await _runStatsQuery(
            _client,
            orgId: query.orgId,
            queueId: null,
            startDateCairo: query.startDateCairo,
            endDateCairo: query.endDateCairo,
          );
          return (
            items: List<DailyQueueStats>.unmodifiable(
              docs.map(parseDailyQueueStats),
            ),
            isFromCache: false,
          );

        case QueueDateRangeStatsQuery():
          // QR-31: (orgId ASC, queueId ASC, dateCairo ASC)
          final docs = await _runStatsQuery(
            _client,
            orgId: query.orgId,
            queueId: query.queueId,
            startDateCairo: query.startDateCairo,
            endDateCairo: query.endDateCairo,
          );
          return (
            items: List<DailyQueueStats>.unmodifiable(
              docs.map(parseDailyQueueStats),
            ),
            isFromCache: false,
          );
      }
    } on ApiFailure catch (error) {
      if (error.errorCode == 'forbidden_org_access' &&
          (isCustomer?.call() ?? false)) {
        throw const ApiFailure(errorCode: 'forbidden_role');
      }
      rethrow;
    }
  }
}

/// Host Dart VM substitute for [FirestoreReviewReadGateway] executing exact
/// `QR-35`–`QR-38` queries (`orderBy createdAt DESC, __name__ DESC`,
/// `limit(pageSize + 1)`, and `startAt` cursor) against the local Firestore
/// Emulator REST API with live Access Rules and all 16 composite indexes.
final class EmulatorReviewReadGateway implements ReviewReadGateway {
  EmulatorReviewReadGateway(this._client, {this.isCustomer});

  final EmulatorSessionClient _client;
  final bool Function()? isCustomer;
  final List<ObservedReviewQuery> observedQueries = [];

  @override
  Future<ReviewReadResult> listOrganizationReviews({
    required OrganizationReviewsQuery query,
    required int pageSize,
    Object? startAfterCursor,
  }) async {
    final cursor = startAfterCursor == null
        ? null
        : startAfterCursor as EmulatorReviewCursorToken;
    final limit = pageSize + 1;
    observedQueries.add((
      query: query,
      limit: limit,
      hasStartAfterCursor: cursor != null,
    ));

    final filters = <Map<String, Object?>>[
      {
        'fieldFilter': {
          'field': {'fieldPath': 'orgId'},
          'op': 'EQUAL',
          'value': encodeFirestoreValue(query.orgId),
        },
      },
      if (query.queueId != null)
        {
          'fieldFilter': {
            'field': {'fieldPath': 'queueId'},
            'op': 'EQUAL',
            'value': encodeFirestoreValue(query.queueId),
          },
        },
      if (query.rating != null)
        {
          'fieldFilter': {
            'field': {'fieldPath': 'rating'},
            'op': 'EQUAL',
            'value': encodeFirestoreValue(query.rating),
          },
        },
    ];

    final structuredQuery = <String, Object?>{
      'from': [
        {'collectionId': 'reviews'},
      ],
      'where': filters.length == 1
          ? filters.single
          : {
              'compositeFilter': {'op': 'AND', 'filters': filters},
            },
      'orderBy': [
        {
          'field': {'fieldPath': 'createdAt'},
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
          cursor.rawCreatedAt,
          {'referenceValue': cursor.documentName},
        ],
      };
    }

    final decoded = await _runRawStructuredQuery(
      _client,
      structuredQuery,
      isCustomer: isCustomer,
    );
    final out = <ReviewReadDoc>[];
    for (final item in decoded) {
      if (item is Map && item['document'] is Map) {
        final rawDoc = (item['document'] as Map).cast<String, Object?>();
        final docName = rawDoc['name'] as String;
        final fields =
            (rawDoc['fields'] as Map?)?.cast<String, Object?>() ?? const {};
        final rawCreatedAt =
            (fields['createdAt'] as Map?)?.cast<String, Object?>() ??
            const <String, Object?>{'nullValue': null};
        final parsed = decodeFirestoreDocument(rawDoc);
        out.add((
          review: parseReview(
            parsed,
            fallbackReviewId: docName.split('/').last,
          ),
          cursor: EmulatorReviewCursorToken(
            documentName: docName,
            rawCreatedAt: rawCreatedAt,
          ),
        ));
      }
    }
    return (docs: List<ReviewReadDoc>.unmodifiable(out), isFromCache: false);
  }
}

Future<List<Map<String, Object?>>> _runStatsQuery(
  EmulatorSessionClient client, {
  required String orgId,
  required String? queueId,
  required String startDateCairo,
  required String endDateCairo,
}) async {
  final filters = <Map<String, Object?>>[
    {
      'fieldFilter': {
        'field': {'fieldPath': 'orgId'},
        'op': 'EQUAL',
        'value': encodeFirestoreValue(orgId),
      },
    },
    if (queueId != null)
      {
        'fieldFilter': {
          'field': {'fieldPath': 'queueId'},
          'op': 'EQUAL',
          'value': encodeFirestoreValue(queueId),
        },
      },
    {
      'fieldFilter': {
        'field': {'fieldPath': 'dateCairo'},
        'op': 'GREATER_THAN_OR_EQUAL',
        'value': encodeFirestoreValue(startDateCairo),
      },
    },
    {
      'fieldFilter': {
        'field': {'fieldPath': 'dateCairo'},
        'op': 'LESS_THAN_OR_EQUAL',
        'value': encodeFirestoreValue(endDateCairo),
      },
    },
  ];
  final structuredQuery = <String, Object?>{
    'from': [
      {'collectionId': 'dailyQueueStats'},
    ],
    'where': {
      'compositeFilter': {'op': 'AND', 'filters': filters},
    },
    'orderBy': [
      {
        'field': {'fieldPath': 'dateCairo'},
        'direction': 'ASCENDING',
      },
    ],
  };
  final decoded = await _runRawStructuredQuery(client, structuredQuery);
  return [
    for (final item in decoded)
      if (item is Map && item['document'] is Map)
        decodeFirestoreDocument(
          (item['document'] as Map).cast<String, Object?>(),
        ),
  ];
}

Future<List<Object?>> _runRawStructuredQuery(
  EmulatorSessionClient client,
  Map<String, Object?> structuredQuery, {
  bool Function()? isCustomer,
}) async {
  final http = HttpClient();
  try {
    final token = client.idToken;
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
      if (isCustomer?.call() ?? false) {
        throw const ApiFailure(errorCode: 'forbidden_role');
      }
      throw mapFirestoreErrorCode('permission-denied');
    }
    if (response.statusCode == 401) {
      throw const ApiFailure(errorCode: 'unauthenticated');
    }
    if (response.statusCode >= 400) {
      throw mapFirestoreErrorCode('unavailable');
    }
    return jsonDecode(raw) as List<Object?>;
  } finally {
    http.close(force: true);
  }
}

/// Admin helper that executes compiled backend services against the live
/// Firestore Emulator at exact synthetic timestamps (`now: () => virtualNow`)
/// so Analytics DST/duration contract tests verify real backend aggregation.
final class _ClockInjectedBackendRunner {
  Future<Map<String, Object?>> run(
    String action,
    Map<String, Object?> payload,
    DateTime now,
  ) async {
    const script = r'''
const { getApps, initializeApp } = require('firebase-admin/app');
const { getFirestore } = require('firebase-admin/firestore');
const { QueueJoinService } = require('./lib/commands/queue-join/service');
const { TicketService } = require('./lib/commands/ticket-service/service');
const { executeCancelTicket } = require('./lib/commands/ticket-cancellation/service');
const { executeHourlyMaintenanceSweep } = require('./lib/scheduled/maintenance');
const { createStructuredLogger } = require('./lib/shared/logger');
if (getApps().length === 0) initializeApp();
const db = getFirestore();
const input = JSON.parse(process.argv[1]);
const nowDate = new Date(input.now);
const logger = createStructuredLogger({ component: 'emu-analytics-test' });
const now = () => nowDate;
async function main() {
  const p = input.payload;
  switch (input.action) {
    case 'join': {
      const svc = new QueueJoinService({ db, hostingOrigin: 'https://demo-dawr.web.app', now });
      const res = await svc.join(p.uid, { codeOrUrl: p.code });
      return res.ticket;
    }
    case 'callNext': {
      const svc = new TicketService({ db, now, logger });
      const res = await svc.advanceTicket(
        { uid: p.callerUid, role: 'service_provider' },
        { orgId: p.orgId, queueId: p.queueId, action: 'callNext', requestId: p.requestId },
      );
      return res.ticket;
    }
    case 'startServing':
    case 'complete':
    case 'skip': {
      const svc = new TicketService({ db, now, logger });
      const res = await svc.advanceTicket(
        { uid: p.callerUid, role: 'service_provider' },
        { orgId: p.orgId, queueId: p.queueId, action: input.action, ticketId: p.ticketId },
      );
      return res.ticket;
    }
    case 'cancel': {
      const res = await executeCancelTicket(
        { db, logger, now },
        { uid: p.uid, role: 'customer' },
        { ticketId: p.ticketId },
      );
      return res.ticket;
    }
    case 'autoClose': {
      await executeHourlyMaintenanceSweep({ db, now });
      const snap = await db.doc(`tickets/${p.ticketId}`).get();
      const data = snap.data() || {};
      const toIso = (v) => (v && typeof v.toDate === 'function' ? v.toDate().toISOString() : v ?? null);
      return {
        ...data,
        ticketId: snap.id,
        joinedAt: toIso(data.joinedAt),
        calledAt: toIso(data.calledAt),
        graceExpiresAt: toIso(data.graceExpiresAt),
        servingStartedAt: toIso(data.servingStartedAt),
        completedAt: toIso(data.completedAt),
        finalizedAt: toIso(data.finalizedAt),
      };
    }
    default:
      throw new Error('Unknown action: ' + input.action);
  }
}
main().then(
  (result) => { process.stdout.write('\n__DAWR_RESULT__:' + JSON.stringify(result) + '\n'); process.exit(0); },
  (err) => { console.error(err); process.exit(1); },
);
''';
    final proc = await Process.run(
      'node',
      [
        '-e',
        script,
        jsonEncode({
          'action': action,
          'payload': payload,
          'now': now.toUtc().toIso8601String(),
        }),
      ],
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
        'Clock-injected backend action "$action" failed (${proc.exitCode}): ${proc.stderr}',
      );
    }
    final stdout = proc.stdout as String;
    const marker = '__DAWR_RESULT__:';
    final line = stdout
        .split('\n')
        .lastWhere(
          (l) => l.startsWith(marker),
          orElse: () => throw StateError(
            'Clock-injected backend action "$action" emitted no result marker. stdout=$stdout stderr=${proc.stderr}',
          ),
        );
    return (jsonDecode(line.substring(marker.length)) as Map)
        .cast<String, Object?>();
  }
}

/// Shared live Emulator environment for [FirebaseAnalyticsRepository] and
/// [FirebaseReviewRepository] tests.
final class EmulatorAnalyticsReviewEnvironment {
  EmulatorAnalyticsReviewEnvironment._({
    required this.adminHelper,
    required this.smtp,
    required this.orgId,
    required this.otherOrgId,
    required this.primary,
    required this.secondary,
    required this.archived,
    required this.ownerUid,
    required this.staffUid,
    required this.ownerOrg,
    required this.ownerQueueOps,
    required this.ownerAnalytics,
    required this.ownerAnalyticsReads,
    required this.otherOrgAdminAnalytics,
    required this.staffAnalytics,
    required this.staffAnalyticsReads,
    required this.customerAnalytics,
    required this.unauthAnalytics,
    required this.ownerReviews,
    required this.ownerReviewReads,
    required this.otherOrgAdminReviews,
    required this.staffReviews,
    required this.customerReviews,
    required this.otherCustomerReviews,
    required this.unauthReviews,
    required this.customerClient,
    required this.otherCustomerClient,
    required this.ownerClient,
    required this.staffClient,
    required this.customerUid,
    required this.otherCustomerUid,
    required this.customerHistory,
    required this.createCustomerUid,
    required this.resolveQueueId,
    required this.clients,
    required this.authRepos,
    required this.refreshBus,
  });

  final EmulatorQueueOpsAdminHelper adminHelper;
  final EmulatorMockSmtpServer smtp;
  final String orgId;
  final String otherOrgId;
  final QueueConfig primary;
  final QueueConfig secondary;
  final QueueConfig archived;
  final String ownerUid;
  final String staffUid;
  final FirebaseOrganizationRepository ownerOrg;
  final FirebaseQueueOpsRepository ownerQueueOps;
  final FirebaseAnalyticsRepository ownerAnalytics;
  final EmulatorAnalyticsReadGateway ownerAnalyticsReads;
  final FirebaseAnalyticsRepository otherOrgAdminAnalytics;
  final FirebaseAnalyticsRepository staffAnalytics;
  final EmulatorAnalyticsReadGateway staffAnalyticsReads;
  final FirebaseAnalyticsRepository customerAnalytics;
  final FirebaseAnalyticsRepository unauthAnalytics;
  final FirebaseReviewRepository ownerReviews;
  final EmulatorReviewReadGateway ownerReviewReads;
  final FirebaseReviewRepository otherOrgAdminReviews;
  final FirebaseReviewRepository staffReviews;
  final FirebaseReviewRepository customerReviews;
  final FirebaseReviewRepository otherCustomerReviews;
  final FirebaseReviewRepository unauthReviews;
  final EmulatorSessionClient customerClient;
  final EmulatorSessionClient otherCustomerClient;
  final EmulatorSessionClient ownerClient;
  final EmulatorSessionClient staffClient;
  final String customerUid;
  final String otherCustomerUid;
  final FirebaseCustomerTicketRepository customerHistory;
  final Future<String> Function(String alias) createCustomerUid;
  final String Function(String aliasOrId) resolveQueueId;
  final List<EmulatorSessionClient> clients;
  final List<FirebaseAuthRepository> authRepos;
  final StreamController<void> refreshBus;

  Future<void> dispose() async {
    await refreshBus.close();
    for (final repo in authRepos) {
      await repo.dispose();
    }
    for (final client in clients) {
      await client.dispose();
    }
    adminHelper.dispose();
  }

  static Future<EmulatorAnalyticsReviewEnvironment> create(
    EmulatorMockSmtpServer smtp,
  ) async {
    final adminHelper = EmulatorQueueOpsAdminHelper();
    await adminHelper.resetAll();
    smtp.delivers = true;
    smtp.messageCount = 0;

    final clients = <EmulatorSessionClient>[];
    final authRepos = <FirebaseAuthRepository>[];
    final refreshBus = StreamController<void>.broadcast();
    var seq = 0;

    DawrCallableClient makeCallable(EmulatorSessionClient client) =>
        DawrCallableClient.fromInvoker((name, data, timeout) async {
          final res = await client.invokeCallable(name, data, timeout);
          if (!refreshBus.isClosed) refreshBus.add(null);
          return res;
        });

    Future<
      ({
        String uid,
        EmulatorSessionClient client,
        DawrCallableClient callable,
        FirebaseAuthRepository auth,
        bool isCustomer,
      })
    >
    signUp({required AccountRole role, required String label}) async {
      seq++;
      final email =
          'ar-emu-${DateTime.now().microsecondsSinceEpoch}-$seq@dawr.test';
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
        await adminHelper.orgAdmin.base.verifyEmail(email);
        await auth.refreshCurrentUser();
      }
      await auth.registerUser(role: role, displayName: label, language: 'en');
      return (
        uid: auth.currentUser!.uid,
        client: client,
        callable: makeCallable(client),
        auth: auth,
        isCustomer: role == AccountRole.customer,
      );
    }

    final owner = await signUp(
      role: AccountRole.serviceProvider,
      label: 'Org Admin',
    );
    final otherOwner = await signUp(
      role: AccountRole.serviceProvider,
      label: 'Other Admin',
    );
    final staff = await signUp(
      role: AccountRole.serviceProvider,
      label: 'Desk Staff',
    );
    final customer = await signUp(
      role: AccountRole.customer,
      label: 'Customer One',
    );
    final otherCustomer = await signUp(
      role: AccountRole.customer,
      label: 'Customer Two',
    );
    final unauthClient = EmulatorSessionClient();
    clients.add(unauthClient);

    FirebaseOrganizationRepository makeOrgRepo(
      ({
        String uid,
        EmulatorSessionClient client,
        DawrCallableClient callable,
        bool isCustomer,
      })
      a,
    ) => FirebaseOrganizationRepository.fromGateways(
      reads: EmulatorOrganizationReadGateway(
        a.client,
        isCustomer: () => a.isCustomer,
        refreshSignals: refreshBus.stream,
      ),
      callableClient: a.callable,
      currentUid: () => a.uid,
      isCustomer: () => a.isCustomer,
    );

    final ownerOrg = makeOrgRepo((
      uid: owner.uid,
      client: owner.client,
      callable: owner.callable,
      isCustomer: false,
    ));
    final otherOwnerOrg = makeOrgRepo((
      uid: otherOwner.uid,
      client: otherOwner.client,
      callable: otherOwner.callable,
      isCustomer: false,
    ));
    final staffOrg = makeOrgRepo((
      uid: staff.uid,
      client: staff.client,
      callable: staff.callable,
      isCustomer: false,
    ));

    final ownerQueueOps = FirebaseQueueOpsRepository.fromGateways(
      reads: EmulatorQueueOpsReadGateway(
        owner.client,
        refreshSignals: refreshBus.stream,
      ),
      callableClient: owner.callable,
      currentUid: () => owner.uid,
    );

    final org = await ownerOrg.createOrganization(
      requestId: requestId(300),
      nameEn: 'Dawr Analytics Org',
      category: OrganizationCategory.serviceCenter,
    );
    final otherOrg = await otherOwnerOrg.createOrganization(
      requestId: requestId(301),
      nameEn: 'Other Venue',
      category: OrganizationCategory.clinic,
    );
    final primary = await ownerOrg.createQueue(
      requestId: requestId(302),
      orgId: org.orgId,
      nameEn: 'Certificates',
      prefix: 'A',
      defaultServiceMinutes: 5,
      alertThreshold: 2,
      graceTimerMinutes: 3,
    );
    final secondary = await ownerOrg.createQueue(
      requestId: requestId(303),
      orgId: org.orgId,
      nameEn: 'Transcripts',
      prefix: 'B',
      defaultServiceMinutes: 5,
      alertThreshold: 2,
      graceTimerMinutes: 3,
    );
    final archived = await ownerOrg.createQueue(
      requestId: requestId(304),
      orgId: org.orgId,
      nameEn: 'Legacy',
      prefix: 'C',
      defaultServiceMinutes: 5,
      alertThreshold: 2,
      graceTimerMinutes: 3,
    );
    for (final q in [primary, secondary, archived]) {
      await ownerQueueOps.transitionQueueStatus(
        orgId: org.orgId,
        queueId: q.queueId,
        action: QueueTransitionAction.open,
      );
    }

    final invite = await ownerOrg.createStaffInvite(
      requestId: requestId(305),
      orgId: org.orgId,
      assignedQueueIds: [primary.queueId],
    );
    await staffOrg.redeemStaffInvite(invite.invite.inviteCode);

    final ownerAnalyticsReads = EmulatorAnalyticsReadGateway(owner.client);
    final staffAnalyticsReads = EmulatorAnalyticsReadGateway(staff.client);
    final ownerReviewReads = EmulatorReviewReadGateway(owner.client);

    FirebaseAnalyticsRepository makeAnalytics(
      EmulatorAnalyticsReadGateway reads,
      String? uid,
    ) => FirebaseAnalyticsRepository.fromGateways(
      reads: reads,
      currentUid: () => uid,
    );

    FirebaseReviewRepository makeReviews(
      EmulatorReviewReadGateway reads,
      DawrCallableClient callable,
      String? uid,
    ) => FirebaseReviewRepository.fromGateways(
      reads: reads,
      callableClient: callable,
      currentUid: () => uid,
    );

    final customerAliases = <String, String>{
      'cust_1': customer.uid,
      'cust_2': otherCustomer.uid,
    };
    Future<String> createCustomerUid(String alias) async {
      final existing = customerAliases[alias];
      if (existing != null) return existing;
      final created = await signUp(
        role: AccountRole.customer,
        label: 'Customer $alias',
      );
      customerAliases[alias] = created.uid;
      return created.uid;
    }

    final customerHistory = FirebaseCustomerTicketRepository.fromGateways(
      reads: EmulatorCustomerTicketReadGateway(
        customer.client,
        refreshSignals: refreshBus.stream,
      ),
      callableClient: customer.callable,
      currentUid: () => customer.uid,
    );

    return EmulatorAnalyticsReviewEnvironment._(
      adminHelper: adminHelper,
      smtp: smtp,
      orgId: org.orgId,
      otherOrgId: otherOrg.orgId,
      primary: primary,
      secondary: secondary,
      archived: archived,
      ownerUid: owner.uid,
      staffUid: staff.uid,
      ownerOrg: ownerOrg,
      ownerQueueOps: ownerQueueOps,
      ownerAnalytics: makeAnalytics(ownerAnalyticsReads, owner.uid),
      ownerAnalyticsReads: ownerAnalyticsReads,
      otherOrgAdminAnalytics: makeAnalytics(
        EmulatorAnalyticsReadGateway(otherOwner.client),
        otherOwner.uid,
      ),
      staffAnalytics: makeAnalytics(staffAnalyticsReads, staff.uid),
      staffAnalyticsReads: staffAnalyticsReads,
      customerAnalytics: makeAnalytics(
        EmulatorAnalyticsReadGateway(customer.client, isCustomer: () => true),
        customer.uid,
      ),
      unauthAnalytics: makeAnalytics(
        EmulatorAnalyticsReadGateway(unauthClient),
        null,
      ),
      ownerReviews: makeReviews(ownerReviewReads, owner.callable, owner.uid),
      ownerReviewReads: ownerReviewReads,
      otherOrgAdminReviews: makeReviews(
        EmulatorReviewReadGateway(otherOwner.client),
        otherOwner.callable,
        otherOwner.uid,
      ),
      staffReviews: makeReviews(
        EmulatorReviewReadGateway(staff.client),
        staff.callable,
        staff.uid,
      ),
      customerReviews: makeReviews(
        EmulatorReviewReadGateway(customer.client, isCustomer: () => true),
        customer.callable,
        customer.uid,
      ),
      otherCustomerReviews: makeReviews(
        EmulatorReviewReadGateway(otherCustomer.client, isCustomer: () => true),
        otherCustomer.callable,
        otherCustomer.uid,
      ),
      unauthReviews: makeReviews(
        EmulatorReviewReadGateway(unauthClient),
        unauthClient.createCallableClient(),
        null,
      ),
      customerClient: customer.client,
      otherCustomerClient: otherCustomer.client,
      ownerClient: owner.client,
      staffClient: staff.client,
      customerUid: customer.uid,
      otherCustomerUid: otherCustomer.uid,
      customerHistory: customerHistory,
      createCustomerUid: createCustomerUid,
      resolveQueueId: (String aliasOrId) => aliasOrId,
      clients: clients,
      authRepos: authRepos,
      refreshBus: refreshBus,
    );
  }
}

/// Builds an [AnalyticsRepositoryFixture] running [FirebaseAnalyticsRepository]
/// against live Firestore Emulator `Access Rules` + composite indexes and real
/// compiled backend writers with exact injected Cairo clock instants.
Future<AnalyticsRepositoryFixture> createEmulatorAnalyticsFixture(
  EmulatorMockSmtpServer smtp,
) async {
  final env = await EmulatorAnalyticsReviewEnvironment.create(smtp);
  final runner = _ClockInjectedBackendRunner();
  var clock = DateTime.utc(2026, 12, 20, 8, 0);
  var reqSeq = 500;
  final activeTicketByQueue = <String, String>{};
  final codeMap = <String, String>{
    'K7M4P9': env.primary.fallbackCode,
    env.secondary.fallbackCode: env.secondary.fallbackCode,
    env.archived.fallbackCode: env.archived.fallbackCode,
  };

  Future<String> requireActive(String queueId) async {
    final id = activeTicketByQueue[queueId];
    if (id != null) return id;
    throw StateError('No active ticket for queue $queueId');
  }

  return (
    orgId: env.orgId,
    otherOrgId: env.otherOrgId,
    primaryQueueId: env.primary.queueId,
    secondaryQueueId: env.secondary.queueId,
    secondaryQueueCode: env.secondary.fallbackCode,
    archivedQueueId: env.archived.queueId,
    archivedQueueCode: env.archived.fallbackCode,
    admin: env.ownerAnalytics,
    otherOrgAdmin: env.otherOrgAdminAnalytics,
    staff: env.staffAnalytics,
    customer: env.customerAnalytics,
    unauthenticated: env.unauthAnalytics,
    setClock: (DateTime utcInstant) async {
      clock = utcInstant.toUtc();
    },
    joinQueue: (String customerUid, String code) async {
      final uid = await env.createCustomerUid(customerUid);
      final mapped = codeMap[code.trim().toUpperCase()] ?? code;
      final wire = await runner.run('join', {
        'uid': uid,
        'code': mapped,
      }, clock);
      return parseTicket(wire);
    },
    callNext: (String queueId) async {
      final wire = await runner.run('callNext', {
        'callerUid': env.ownerUid,
        'orgId': env.orgId,
        'queueId': queueId,
        'requestId': requestId(reqSeq++),
      }, clock);
      final ticket = parseTicket(wire);
      activeTicketByQueue[queueId] = ticket.ticketId;
      return ticket;
    },
    startServing: (String queueId) async {
      final ticketId = await requireActive(queueId);
      final wire = await runner.run('startServing', {
        'callerUid': env.ownerUid,
        'orgId': env.orgId,
        'queueId': queueId,
        'ticketId': ticketId,
      }, clock);
      return parseTicket(wire);
    },
    complete: (String queueId) async {
      final ticketId = await requireActive(queueId);
      final wire = await runner.run('complete', {
        'callerUid': env.ownerUid,
        'orgId': env.orgId,
        'queueId': queueId,
        'ticketId': ticketId,
      }, clock);
      activeTicketByQueue.remove(queueId);
      return parseTicket(wire);
    },
    skip: (String queueId) async {
      final ticketId = await requireActive(queueId);
      final wire = await runner.run('skip', {
        'callerUid': env.ownerUid,
        'orgId': env.orgId,
        'queueId': queueId,
        'ticketId': ticketId,
      }, clock);
      activeTicketByQueue.remove(queueId);
      return parseTicket(wire);
    },
    autoCloseServing: (String queueId) async {
      final ticketId = await requireActive(queueId);
      final wire = await runner.run('autoClose', {'ticketId': ticketId}, clock);
      activeTicketByQueue.remove(queueId);
      return parseTicket(wire);
    },
    cancelTicket: (String customerUid, String ticketId) async {
      final uid = await env.createCustomerUid(customerUid);
      await runner.run('cancel', {'uid': uid, 'ticketId': ticketId}, clock);
    },
    setQueueStatus: (String queueId, QueueStatus status) async {
      final action = switch (status) {
        QueueStatus.open => QueueTransitionAction.open,
        QueueStatus.paused => QueueTransitionAction.pause,
        QueueStatus.draining => QueueTransitionAction.closeDrain,
        QueueStatus.closed => QueueTransitionAction.closeCancel,
      };
      await env.ownerQueueOps.transitionQueueStatus(
        orgId: env.orgId,
        queueId: queueId,
        action: action,
      );
      if (status == QueueStatus.closed) {
        activeTicketByQueue.remove(queueId);
      }
    },
    archiveQueue: (String queueId) =>
        env.ownerOrg.archiveQueue(orgId: env.orgId, queueId: queueId),
    revokeStaff: (String orgId) =>
        env.ownerOrg.removeStaffMember(orgId: orgId, staffUid: env.staffUid),
    dispose: env.dispose,
  );
}

/// Builds a [ReviewRepositoryFixture] running [FirebaseReviewRepository]
/// against real `submitReview` HTTP Callables and live Firestore Emulator
/// `Access Rules` + composite indexes (`QR-35`–`QR-38`).
Future<ReviewRepositoryFixture> createEmulatorReviewFixture(
  EmulatorMockSmtpServer smtp,
) async {
  final env = await EmulatorAnalyticsReviewEnvironment.create(smtp);
  final runner = _ClockInjectedBackendRunner();
  var reqSeq = 700;
  final activeTicketByQueue = <String, String>{};
  final codeMap = <String, String>{
    'K7M4P9': env.primary.fallbackCode,
    env.secondary.fallbackCode: env.secondary.fallbackCode,
  };

  Future<String> requireActive(String queueId) async {
    final id = activeTicketByQueue[queueId];
    if (id != null) return id;
    throw StateError('No active ticket for queue $queueId');
  }

  Future<void> shiftAllBack(Duration delta) async {
    await env.adminHelper.shiftDocumentTimestampsBack('tickets', [
      'joinedAt',
      'calledAt',
      'graceExpiresAt',
      'servingStartedAt',
      'completedAt',
      'finalizedAt',
      'purgeAt',
    ], delta);
    await env.adminHelper.shiftDocumentTimestampsBack('reviews', [
      'createdAt',
    ], delta);
    await env.adminHelper.shiftDocumentTimestampsBack('rateLimits', [
      'windowStart',
    ], delta);
    await env.adminHelper.shiftDocumentTimestampsBack('rejoinCooldowns', [
      'createdAt',
      'expiresAt',
    ], delta);
  }

  return (
    orgId: env.orgId,
    primaryQueueId: env.primary.queueId,
    secondaryQueueId: env.secondary.queueId,
    secondaryQueueCode: env.secondary.fallbackCode,
    customer: env.customerReviews,
    otherCustomer: env.otherCustomerReviews,
    admin: env.ownerReviews,
    otherOrgAdmin: env.otherOrgAdminReviews,
    staff: env.staffReviews,
    unauthenticated: env.unauthReviews,
    joinQueue: (String customerUid, String code) async {
      final uid = await env.createCustomerUid(customerUid);
      final mapped = codeMap[code.trim().toUpperCase()] ?? code;
      final wire = await runner.run('join', {
        'uid': uid,
        'code': mapped,
      }, DateTime.now().toUtc());
      return parseTicket(wire);
    },
    addWalkIn: (String queueId) => env.ownerQueueOps.addWalkInTicket(
      orgId: env.orgId,
      queueId: queueId,
      requestId: requestId(reqSeq++),
      walkInLabel: 'Walk-in Guest',
    ),
    callNext: (String queueId) async {
      final res = await env.ownerQueueOps.advanceTicket(
        orgId: env.orgId,
        queueId: queueId,
        action: AdvanceAction.callNext,
        requestId: requestId(reqSeq++),
      );
      activeTicketByQueue[queueId] = res.ticket.ticketId;
      return res.ticket;
    },
    startServing: (String queueId) async {
      final ticketId = await requireActive(queueId);
      final res = await env.ownerQueueOps.advanceTicket(
        orgId: env.orgId,
        queueId: queueId,
        action: AdvanceAction.startServing,
        ticketId: ticketId,
      );
      return res.ticket;
    },
    complete: (String queueId) async {
      final ticketId = await requireActive(queueId);
      final res = await env.ownerQueueOps.advanceTicket(
        orgId: env.orgId,
        queueId: queueId,
        action: AdvanceAction.complete,
        ticketId: ticketId,
      );
      activeTicketByQueue.remove(queueId);
      return res.ticket;
    },
    skip: (String queueId) async {
      final ticketId = await requireActive(queueId);
      final res = await env.ownerQueueOps.advanceTicket(
        orgId: env.orgId,
        queueId: queueId,
        action: AdvanceAction.skip,
        ticketId: ticketId,
      );
      activeTicketByQueue.remove(queueId);
      return res.ticket;
    },
    autoCloseServing: (String queueId) async {
      final ticketId = await requireActive(queueId);
      // Shift servingStartedAt back 4h5m so the real maintenance sweep
      // auto-closes this Ticket with completed_auto_closed.
      await env.adminHelper.shiftDocumentTimestampsBack('tickets', [
        'joinedAt',
        'calledAt',
        'servingStartedAt',
      ], const Duration(hours: 4, minutes: 5));
      await env.adminHelper.runMaintenanceSweep(DateTime.now().toUtc());
      activeTicketByQueue.remove(queueId);
      final doc = await env.customerClient.getFirestoreDoc('tickets/$ticketId');
      return parseTicket(doc!, fallbackTicketId: ticketId);
    },
    cancelTicket: (String customerUid, String ticketId) async {
      final uid = await env.createCustomerUid(customerUid);
      await runner.run('cancel', {
        'uid': uid,
        'ticketId': ticketId,
      }, DateTime.now().toUtc());
    },
    readTicket: (String customerUid, String ticketId) async {
      final page = await env.customerHistory.listCustomerTicketHistory(
        pageSize: 20,
      );
      return page.items.where((item) => item.ticketId == ticketId).firstOrNull;
    },
    advanceClock: (Duration delta) async {
      if (delta > Duration.zero && delta <= const Duration(seconds: 5)) {
        await Future<void>.delayed(delta + const Duration(milliseconds: 100));
      }
      await shiftAllBack(delta);
    },
    dispose: env.dispose,
  );
}
