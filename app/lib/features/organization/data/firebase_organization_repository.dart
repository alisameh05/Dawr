import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dawr/core/data/callable_client.dart';
import 'package:dawr/core/data/firestore_snapshot.dart';
import 'package:dawr/core/data/wire_json.dart';
import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/core/domain/field_patch.dart';
import 'package:dawr/core/domain/live_snapshot.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/organization/domain/organization_repository.dart';

/// Exact Firestore query variants matching `DATABASE.md` `QR-13`–`QR-15` and
/// the composite indexes in `firebase/firestore.indexes.json`.
sealed class OrganizationQueueQuery {
  const OrganizationQueueQuery(this.orgId);

  final String orgId;
}

/// `QR-13`: Admin view of active (`archived == false`) Queues ordered by
/// `createdAt ASC`.
final class AdminActiveQueuesQuery extends OrganizationQueueQuery {
  const AdminActiveQueuesQuery(super.orgId);

  @override
  bool operator ==(Object other) =>
      other is AdminActiveQueuesQuery && other.orgId == orgId;

  @override
  int get hashCode => Object.hash(AdminActiveQueuesQuery, orgId);
}

/// `QR-14`: Admin view of all Queues including archived ones, ordered by
/// `createdAt ASC`.
final class AdminAllQueuesQuery extends OrganizationQueueQuery {
  const AdminAllQueuesQuery(super.orgId);

  @override
  bool operator ==(Object other) =>
      other is AdminAllQueuesQuery && other.orgId == orgId;

  @override
  int get hashCode => Object.hash(AdminAllQueuesQuery, orgId);
}

/// `QR-15`: Staff zero-lookup query (`assignedStaffUids array-contains uid`,
/// `archived == false`) ordered by `createdAt ASC`.
final class StaffAssignedQueuesQuery extends OrganizationQueueQuery {
  const StaffAssignedQueuesQuery(super.orgId, {required this.staffUid});

  final String staffUid;

  @override
  bool operator ==(Object other) =>
      other is StaffAssignedQueuesQuery &&
      other.orgId == orgId &&
      other.staffUid == staffUid;

  @override
  int get hashCode => Object.hash(StaffAssignedQueuesQuery, orgId, staffUid);
}

/// Narrow seam over read-only Firestore snapshots for `API-25` and `API-26` so
/// [FirebaseOrganizationRepository] can be tested verbatim against both the
/// Android Firestore SDK and the local Firebase Emulator Suite.
abstract interface class OrganizationReadGateway {
  /// `QR-03`: Single-document live snapshot on `organizations/{orgId}`.
  Stream<LiveSnapshot<Organization?>> watchOrganization(String orgId);

  /// `QR-13` / `QR-14` / `QR-15`: Role-matched live query on `queues`.
  Stream<LiveSnapshot<List<QueueConfig>>> watchQueues(
    OrganizationQueueQuery query,
  );

  /// `QR-06`: Live query on `staffMembers` ordered by `joinedAt DESC`.
  Stream<LiveSnapshot<List<StaffMember>>> watchStaffMembers(String orgId);

  /// `QR-08`: Live query on pending `staffInvites` ordered by `createdAt DESC`.
  Stream<LiveSnapshot<List<StaffInvite>>> watchPendingStaffInvites(
    String orgId,
  );
}

/// Production [OrganizationReadGateway] backed by read-only Cloud Firestore
/// snapshots with `includeMetadataChanges: true` (`AD-01`, `AD-04`, `AD-12`).
final class FirestoreOrganizationReadGateway
    implements OrganizationReadGateway {
  FirestoreOrganizationReadGateway(
    this._firestore, {
    this.isCustomer,
    this.initialServerCheckTimeout = firestoreInitialServerCheckTimeout,
  });

  final FirebaseFirestore _firestore;
  final bool Function()? isCustomer;
  final Duration initialServerCheckTimeout;

  @override
  Stream<LiveSnapshot<Organization?>> watchOrganization(String orgId) {
    final raw = _firestore
        .collection('organizations')
        .doc(orgId)
        .snapshots(includeMetadataChanges: true)
        .map((snapshot) {
          final data = snapshot.data();
          final org = snapshot.exists && data != null
              ? parseOrganization(
                  normalizeWireMap(data),
                  fallbackOrgId: snapshot.id,
                )
              : null;
          return (data: org, isFromCache: snapshot.metadata.isFromCache);
        })
        .handleError((Object error, StackTrace stackTrace) {
          Error.throwWithStackTrace(
            mapFirestoreStreamError(error, isCustomer: isCustomer),
            stackTrace,
          );
        });
    return applyInitialServerAttemptTimeout(
      raw,
      timeout: initialServerCheckTimeout,
    );
  }

  @override
  Stream<LiveSnapshot<List<QueueConfig>>> watchQueues(
    OrganizationQueueQuery query,
  ) {
    final firestoreQuery = switch (query) {
      // QR-13: (orgId ASC, archived ASC, createdAt ASC)
      AdminActiveQueuesQuery(:final orgId) =>
        _firestore
            .collection('queues')
            .where('orgId', isEqualTo: orgId)
            .where('archived', isEqualTo: false)
            .orderBy('createdAt'),
      // QR-14: (orgId ASC, createdAt ASC)
      AdminAllQueuesQuery(:final orgId) =>
        _firestore
            .collection('queues')
            .where('orgId', isEqualTo: orgId)
            .orderBy('createdAt'),
      // QR-15: (orgId ASC, archived ASC, assignedStaffUids CONTAINS, createdAt ASC)
      StaffAssignedQueuesQuery(:final orgId, :final staffUid) =>
        _firestore
            .collection('queues')
            .where('orgId', isEqualTo: orgId)
            .where('archived', isEqualTo: false)
            .where('assignedStaffUids', arrayContains: staffUid)
            .orderBy('createdAt'),
    };
    final raw = firestoreQuery
        .snapshots(includeMetadataChanges: true)
        .map(
          (snapshot) => (
            data: List<QueueConfig>.unmodifiable(
              snapshot.docs.map(
                (doc) => parseQueueConfig(
                  normalizeWireMap(doc.data()),
                  fallbackQueueId: doc.id,
                ),
              ),
            ),
            isFromCache: snapshot.metadata.isFromCache,
          ),
        )
        .handleError((Object error, StackTrace stackTrace) {
          Error.throwWithStackTrace(
            mapFirestoreStreamError(error, isCustomer: isCustomer),
            stackTrace,
          );
        });
    return applyInitialServerAttemptTimeout(
      raw,
      timeout: initialServerCheckTimeout,
    );
  }

  @override
  Stream<LiveSnapshot<List<StaffMember>>> watchStaffMembers(String orgId) {
    // QR-06: (orgId ASC, joinedAt DESC)
    final raw = _firestore
        .collection('staffMembers')
        .where('orgId', isEqualTo: orgId)
        .orderBy('joinedAt', descending: true)
        .snapshots(includeMetadataChanges: true)
        .map(
          (snapshot) => (
            data: List<StaffMember>.unmodifiable(
              snapshot.docs.map(
                (doc) => parseStaffMember(normalizeWireMap(doc.data())),
              ),
            ),
            isFromCache: snapshot.metadata.isFromCache,
          ),
        )
        .handleError((Object error, StackTrace stackTrace) {
          Error.throwWithStackTrace(
            mapFirestoreStreamError(error, isCustomer: isCustomer),
            stackTrace,
          );
        });
    return applyInitialServerAttemptTimeout(
      raw,
      timeout: initialServerCheckTimeout,
    );
  }

  @override
  Stream<LiveSnapshot<List<StaffInvite>>> watchPendingStaffInvites(
    String orgId,
  ) {
    // QR-08: (orgId ASC, status ASC, createdAt DESC)
    final raw = _firestore
        .collection('staffInvites')
        .where('orgId', isEqualTo: orgId)
        .where('status', isEqualTo: StaffInviteStatus.pending.wireValue)
        .orderBy('createdAt', descending: true)
        .snapshots(includeMetadataChanges: true)
        .map(
          (snapshot) => (
            data: List<StaffInvite>.unmodifiable(
              snapshot.docs.map(
                (doc) => parseStaffInvite(
                  normalizeWireMap(doc.data()),
                  fallbackInviteId: doc.id,
                ),
              ),
            ),
            isFromCache: snapshot.metadata.isFromCache,
          ),
        )
        .handleError((Object error, StackTrace stackTrace) {
          Error.throwWithStackTrace(
            mapFirestoreStreamError(error, isCustomer: isCustomer),
            stackTrace,
          );
        });
    return applyInitialServerAttemptTimeout(
      raw,
      timeout: initialServerCheckTimeout,
    );
  }
}

/// Live Firebase implementation of [OrganizationRepository] (`API-04`–`API-14`,
/// `API-25`, `API-26`, `AD-01`, `AD-05`, `AD-12`, `SC-03`–`SC-05`).
///
/// Routes all mutations through the shared `europe-west3` [DawrCallableClient]
/// with zero direct Firestore writes, and composes metadata-aware read-only
/// Firestore listeners under `Access Rules`.
final class FirebaseOrganizationRepository implements OrganizationRepository {
  FirebaseOrganizationRepository({
    required FirebaseFirestore firestore,
    required DawrCallableClient callableClient,
    required String? Function() currentUid,
    bool Function()? isCustomer,
    DateTime Function()? now,
    Duration initialServerCheckTimeout = firestoreInitialServerCheckTimeout,
  }) : this.fromGateways(
         reads: FirestoreOrganizationReadGateway(
           firestore,
           isCustomer: isCustomer,
           initialServerCheckTimeout: initialServerCheckTimeout,
         ),
         callableClient: callableClient,
         currentUid: currentUid,
         isCustomer: isCustomer,
         now: now,
       );

  FirebaseOrganizationRepository.fromGateways({
    required this._reads,
    required this._callableClient,
    required this._currentUid,
    this._isCustomer,
    DateTime Function()? now,
  }) : _now = now ?? _defaultNow;

  final OrganizationReadGateway _reads;
  final DawrCallableClient _callableClient;
  final String? Function() _currentUid;
  final bool Function()? _isCustomer;
  final DateTime Function() _now;

  static DateTime _defaultNow() => DateTime.now().toUtc();

  @override
  Future<Organization> createOrganization({
    required String requestId,
    String? nameAr,
    String? nameEn,
    required OrganizationCategory category,
  }) async {
    final response = await _callableClient.call(
      'createOrganization',
      requestId: requestId,
      data: {
        'nameAr': ?nameAr,
        'nameEn': ?nameEn,
        'category': category.wireValue,
      },
    );
    return parseOrganization(requireWireMap(response, 'organization'));
  }

  @override
  Future<Organization> updateOrganization({
    required String orgId,
    FieldPatch<String?> nameAr = const FieldPatch.keep(),
    FieldPatch<String?> nameEn = const FieldPatch.keep(),
    OrganizationCategory? category,
  }) async {
    final payload = <String, Object?>{'orgId': orgId};
    _applyFieldPatch(payload, 'nameAr', nameAr);
    _applyFieldPatch(payload, 'nameEn', nameEn);
    if (category != null) {
      payload['category'] = category.wireValue;
    }
    final response = await _callableClient.call(
      'updateOrganization',
      data: payload,
    );
    return parseOrganization(requireWireMap(response, 'organization'));
  }

  @override
  Future<DeleteOrganizationResult> deleteOrganization({
    required String orgId,
    required String confirmPhrase,
  }) async {
    final response = await _callableClient.call(
      'deleteOrganization',
      data: {'orgId': orgId, 'confirmPhrase': confirmPhrase},
    );
    return DeleteOrganizationResult(
      removedStaffCount: _requireInt(response, 'removedStaffCount'),
      archivedQueueCount: _requireInt(response, 'archivedQueueCount'),
    );
  }

  @override
  Future<CreateStaffInviteResult> createStaffInvite({
    required String requestId,
    required String orgId,
    required List<String> assignedQueueIds,
    String? email,
  }) async {
    final response = await _callableClient.call(
      'createStaffInvite',
      requestId: requestId,
      data: {
        'orgId': orgId,
        'assignedQueueIds': List<String>.unmodifiable(assignedQueueIds),
        'email': ?email,
      },
    );
    return CreateStaffInviteResult(
      invite: parseStaffInvite(requireWireMap(response, 'invite')),
      emailSent: response['emailSent'] == true,
    );
  }

  @override
  Future<void> revokeStaffInvite({
    required String orgId,
    required String inviteId,
  }) async {
    await _callableClient.call(
      'revokeStaffInvite',
      data: {'orgId': orgId, 'inviteId': inviteId},
    );
  }

  @override
  Future<RedeemStaffInviteResult> redeemStaffInvite(String inviteCode) async {
    final response = await _callableClient.call(
      'redeemStaffInvite',
      data: {'inviteCode': inviteCode},
    );
    return RedeemStaffInviteResult(
      organization: parseOrganization(requireWireMap(response, 'organization')),
      assignedQueueIds: readStringList(response, 'assignedQueueIds'),
    );
  }

  @override
  Future<StaffMember> assignStaffQueues({
    required String orgId,
    required String staffUid,
    required List<String> assignedQueueIds,
  }) async {
    final response = await _callableClient.call(
      'manageStaffMember',
      data: {
        'orgId': orgId,
        'staffUid': staffUid,
        'action': 'assignQueues',
        'assignedQueueIds': List<String>.unmodifiable(assignedQueueIds),
      },
    );
    return parseStaffMember(requireWireMap(response, 'staffMember'));
  }

  @override
  Future<void> removeStaffMember({
    required String orgId,
    required String staffUid,
  }) async {
    await _callableClient.call(
      'manageStaffMember',
      data: {'orgId': orgId, 'staffUid': staffUid, 'action': 'remove'},
    );
  }

  @override
  Future<QueueConfig> createQueue({
    required String requestId,
    required String orgId,
    String? nameAr,
    String? nameEn,
    String? prefix,
    int? defaultServiceMinutes,
    int? alertThreshold,
    int? graceTimerMinutes,
    int? capacityCap,
  }) async {
    final response = await _callableClient.call(
      'createQueue',
      requestId: requestId,
      data: {
        'orgId': orgId,
        'nameAr': ?nameAr,
        'nameEn': ?nameEn,
        'prefix': ?prefix,
        'defaultServiceMinutes': ?defaultServiceMinutes,
        'alertThreshold': ?alertThreshold,
        'graceTimerMinutes': ?graceTimerMinutes,
        'capacityCap': ?capacityCap,
      },
    );
    return parseQueueConfig(requireWireMap(response, 'queue'));
  }

  @override
  Future<QueueConfig> updateQueueConfig({
    required String orgId,
    required String queueId,
    FieldPatch<String?> nameAr = const FieldPatch.keep(),
    FieldPatch<String?> nameEn = const FieldPatch.keep(),
    String? prefix,
    int? defaultServiceMinutes,
    int? alertThreshold,
    int? graceTimerMinutes,
    FieldPatch<int?> capacityCap = const FieldPatch.keep(),
  }) async {
    final payload = <String, Object?>{'orgId': orgId, 'queueId': queueId};
    _applyFieldPatch(payload, 'nameAr', nameAr);
    _applyFieldPatch(payload, 'nameEn', nameEn);
    if (prefix != null) payload['prefix'] = prefix;
    if (defaultServiceMinutes != null) {
      payload['defaultServiceMinutes'] = defaultServiceMinutes;
    }
    if (alertThreshold != null) payload['alertThreshold'] = alertThreshold;
    if (graceTimerMinutes != null) {
      payload['graceTimerMinutes'] = graceTimerMinutes;
    }
    _applyFieldPatch(payload, 'capacityCap', capacityCap);
    final response = await _callableClient.call(
      'updateQueueConfig',
      data: payload,
    );
    return parseQueueConfig(requireWireMap(response, 'queue'));
  }

  @override
  Future<RegenerateQueueCodeResult> regenerateQueueCode({
    required String orgId,
    required String queueId,
  }) async {
    final response = await _callableClient.call(
      'regenerateQueueCode',
      data: {'orgId': orgId, 'queueId': queueId},
    );
    return RegenerateQueueCodeResult(
      queueId: requireNonEmptyString(response, 'queueId'),
      fallbackCode: requireNonEmptyString(response, 'fallbackCode'),
      qrUrl: requireNonEmptyString(response, 'qrUrl'),
      updatedAt: requireUtcDateTime(response, 'updatedAt'),
    );
  }

  @override
  Future<ArchiveQueueResult> archiveQueue({
    required String orgId,
    required String queueId,
  }) async {
    final response = await _callableClient.call(
      'archiveQueue',
      data: {'orgId': orgId, 'queueId': queueId},
    );
    return ArchiveQueueResult(
      queueId: requireNonEmptyString(response, 'queueId'),
      updatedAt: requireUtcDateTime(response, 'updatedAt'),
    );
  }

  @override
  Stream<LiveSnapshot<OrganizationAndQueues>> watchOrganizationAndQueues(
    String orgId, {
    bool includeArchived = false,
  }) => Stream<LiveSnapshot<OrganizationAndQueues>>.multi((controller) {
    final callerUid = _currentUid();
    if (callerUid == null || callerUid.isEmpty) {
      controller.addError(const ApiFailure(errorCode: 'unauthenticated'));
      unawaited(controller.close());
      return;
    }

    LiveSnapshot<Organization>? latestOrg;
    LiveSnapshot<List<QueueConfig>>? latestQueues;
    OrganizationQueueQuery? activeQuery;
    StreamSubscription<LiveSnapshot<Organization?>>? orgSub;
    StreamSubscription<LiveSnapshot<List<QueueConfig>>>? queuesSub;
    var closed = false;

    Future<void> cancelAll() => Future.wait<void>([
      if (orgSub != null) orgSub.cancel(),
      if (queuesSub != null) queuesSub!.cancel(),
    ]);

    void fail(Object error, StackTrace stackTrace) {
      if (closed) return;
      closed = true;
      controller.addError(
        mapFirestoreStreamError(error, isCustomer: _isCustomer),
        stackTrace,
      );
      unawaited(cancelAll());
      unawaited(controller.close());
    }

    void emitIfReady() {
      if (closed) return;
      final org = latestOrg;
      final queues = latestQueues;
      if (org == null || queues == null) return;
      controller.add(
        LiveSnapshot<OrganizationAndQueues>(
          OrganizationAndQueues(organization: org.data, queues: queues.data),
          isFromCache: org.isFromCache || queues.isFromCache,
          serverAttempted: org.serverAttempted && queues.serverAttempted,
        ),
      );
    }

    void ensureQueueSubscription(Organization organization) {
      final query = organization.adminUid == callerUid
          ? (includeArchived
                ? AdminAllQueuesQuery(orgId)
                : AdminActiveQueuesQuery(orgId))
          : StaffAssignedQueuesQuery(orgId, staffUid: callerUid);
      if (activeQuery == query) return;
      activeQuery = query;
      latestQueues = null;
      final previous = queuesSub;
      if (previous != null) unawaited(previous.cancel());
      queuesSub = _reads
          .watchQueues(query)
          .listen(
            (snapshot) {
              if (closed || activeQuery != query) return;
              latestQueues = snapshot;
              emitIfReady();
            },
            onError: fail,
            onDone: () {
              if (!closed && activeQuery == query) {
                closed = true;
                unawaited(cancelAll());
                unawaited(controller.close());
              }
            },
          );
    }

    orgSub = _reads
        .watchOrganization(orgId)
        .listen(
          (snapshot) {
            if (closed) return;
            final org = snapshot.data;
            if (org == null) {
              if (snapshot.isFromCache) {
                if (!snapshot.serverAttempted) return;
                fail(
                  const ApiFailure(errorCode: 'service_unavailable'),
                  StackTrace.current,
                );
                return;
              }
              fail(
                const ApiFailure(errorCode: 'not_found'),
                StackTrace.current,
              );
              return;
            }
            latestOrg = LiveSnapshot<Organization>(
              org,
              isFromCache: snapshot.isFromCache,
              serverAttempted: snapshot.serverAttempted,
            );
            ensureQueueSubscription(org);
            emitIfReady();
          },
          onError: fail,
          onDone: () {
            if (!closed) {
              closed = true;
              unawaited(cancelAll());
              unawaited(controller.close());
            }
          },
        );

    controller.onCancel = () {
      closed = true;
      return cancelAll();
    };
  });

  @override
  Stream<LiveSnapshot<OrganizationTeam>> watchOrganizationTeam(String orgId) {
    final callerUid = _currentUid();
    if (callerUid == null || callerUid.isEmpty) {
      return Stream<LiveSnapshot<OrganizationTeam>>.error(
        const ApiFailure(errorCode: 'unauthenticated'),
      );
    }
    return combineLiveSnapshots<
          List<StaffMember>,
          List<StaffInvite>,
          OrganizationTeam
        >(
          _reads.watchStaffMembers(orgId),
          _reads.watchPendingStaffInvites(orgId),
          (members, invites) {
            final now = _now();
            final activePending = invites
                .where(
                  (invite) =>
                      invite.status == StaffInviteStatus.pending &&
                      invite.expiresAt.isAfter(now),
                )
                .toList(growable: false);
            return OrganizationTeam(
              staffMembers: members,
              pendingInvites: activePending,
            );
          },
        )
        .handleError((Object error, StackTrace stackTrace) {
          Error.throwWithStackTrace(
            mapFirestoreStreamError(error, isCustomer: _isCustomer),
            stackTrace,
          );
        });
  }
}

void _applyFieldPatch<T>(
  Map<String, Object?> payload,
  String key,
  FieldPatch<T> patch,
) {
  if (patch is FieldSet<T>) {
    payload[key] = patch.value;
  }
}

/// Decodes an [Organization] from Callable JSON (`API-04`, `API-05`, `API-09`)
/// or a Firestore `organizations/{orgId}` snapshot (`QR-03`), ignoring unknown
/// keys for forward compatibility.
Organization parseOrganization(
  Map<String, Object?> map, {
  String? fallbackOrgId,
}) {
  final orgId = readOptionalNonEmptyString(map, 'orgId') ?? fallbackOrgId;
  if (orgId == null || orgId.isEmpty) {
    throw const ApiFailure(errorCode: 'internal_error');
  }
  final category = _parseOrgCategory(
    readOptionalNonEmptyString(map, 'category'),
  );
  if (category == null) {
    throw const ApiFailure(errorCode: 'internal_error');
  }
  return Organization(
    orgId: orgId,
    nameAr: readOptionalNonEmptyString(map, 'nameAr'),
    nameEn: readOptionalNonEmptyString(map, 'nameEn'),
    category: category,
    adminUid: requireNonEmptyString(map, 'adminUid'),
    activeQueueCount: _readIntOrZero(map, 'activeQueueCount'),
    staffCount: _readIntOrZero(map, 'staffCount'),
    createdAt: requireUtcDateTime(map, 'createdAt'),
    updatedAt: requireUtcDateTime(map, 'updatedAt'),
  );
}

/// Decodes a [QueueConfig] from Callable JSON (`API-11`, `API-12`) or a
/// Firestore `queues/{queueId}` snapshot (`QR-13`–`QR-15`), ignoring unknown
/// keys for forward compatibility.
QueueConfig parseQueueConfig(
  Map<String, Object?> map, {
  String? fallbackQueueId,
}) {
  final queueId = readOptionalNonEmptyString(map, 'queueId') ?? fallbackQueueId;
  if (queueId == null || queueId.isEmpty) {
    throw const ApiFailure(errorCode: 'internal_error');
  }
  final status = _parseQueueStatus(readOptionalNonEmptyString(map, 'status'));
  if (status == null) {
    throw const ApiFailure(errorCode: 'internal_error');
  }
  final archived = map['archived'];
  if (archived is! bool) {
    throw const ApiFailure(errorCode: 'internal_error');
  }
  return QueueConfig(
    queueId: queueId,
    orgId: requireNonEmptyString(map, 'orgId'),
    nameAr: readOptionalNonEmptyString(map, 'nameAr'),
    nameEn: readOptionalNonEmptyString(map, 'nameEn'),
    prefix: requireNonEmptyString(map, 'prefix'),
    fallbackCode: requireNonEmptyString(map, 'fallbackCode'),
    qrUrl: requireNonEmptyString(map, 'qrUrl'),
    status: status,
    archived: archived,
    defaultServiceMinutes: _requireInt(map, 'defaultServiceMinutes'),
    alertThreshold: _requireInt(map, 'alertThreshold'),
    graceTimerMinutes: _requireInt(map, 'graceTimerMinutes'),
    capacityCap: _readOptionalInt(map, 'capacityCap'),
    effectiveAvgServiceMinutes: _requireDouble(
      map,
      'effectiveAvgServiceMinutes',
    ),
    currentSessionId: readOptionalNonEmptyString(map, 'currentSessionId'),
    createdAt: requireUtcDateTime(map, 'createdAt'),
    updatedAt: requireUtcDateTime(map, 'updatedAt'),
  );
}

/// Decodes a [StaffMember] from Callable JSON (`API-10`) or a Firestore
/// `staffMembers/{docId}` snapshot (`QR-06`), ignoring unknown keys.
StaffMember parseStaffMember(Map<String, Object?> map) {
  final rawName = map['displayName'];
  if (rawName is! String) {
    throw const ApiFailure(errorCode: 'internal_error');
  }
  return StaffMember(
    uid: requireNonEmptyString(map, 'uid'),
    displayName: rawName,
    assignedQueueIds: readStringList(map, 'assignedQueueIds'),
    joinedAt: requireUtcDateTime(map, 'joinedAt'),
  );
}

/// Decodes a [StaffInvite] from Callable JSON (`API-07`) or a Firestore
/// `staffInvites/{inviteId}` snapshot (`QR-08`), ignoring unknown keys.
StaffInvite parseStaffInvite(
  Map<String, Object?> map, {
  String? fallbackInviteId,
}) {
  final inviteId =
      readOptionalNonEmptyString(map, 'inviteId') ?? fallbackInviteId;
  if (inviteId == null || inviteId.isEmpty) {
    throw const ApiFailure(errorCode: 'internal_error');
  }
  final status = _parseStaffInviteStatus(
    readOptionalNonEmptyString(map, 'status'),
  );
  if (status == null) {
    throw const ApiFailure(errorCode: 'internal_error');
  }
  return StaffInvite(
    inviteId: inviteId,
    orgId: requireNonEmptyString(map, 'orgId'),
    inviteCode: requireNonEmptyString(map, 'inviteCode'),
    email: readOptionalNonEmptyString(map, 'email'),
    assignedQueueIds: readStringList(map, 'assignedQueueIds'),
    status: status,
    expiresAt: requireUtcDateTime(map, 'expiresAt'),
    createdAt: requireUtcDateTime(map, 'createdAt'),
  );
}

OrganizationCategory? _parseOrgCategory(String? wire) {
  if (wire == null) return null;
  for (final category in OrganizationCategory.values) {
    if (category.wireValue == wire) return category;
  }
  return null;
}

QueueStatus? _parseQueueStatus(String? wire) {
  if (wire == null) return null;
  for (final status in QueueStatus.values) {
    if (status.name == wire) return status;
  }
  return null;
}

StaffInviteStatus? _parseStaffInviteStatus(String? wire) {
  if (wire == null) return null;
  for (final status in StaffInviteStatus.values) {
    if (status.wireValue == wire) return status;
  }
  return null;
}

int _requireInt(Map<String, Object?> map, String key) {
  final value = map[key];
  if (value is int) return value;
  if (value is num && value.isFinite && value == value.truncateToDouble()) {
    return value.toInt();
  }
  throw const ApiFailure(errorCode: 'internal_error');
}

int _readIntOrZero(Map<String, Object?> map, String key) {
  final value = map[key];
  if (value == null) return 0;
  return _requireInt(map, key);
}

int? _readOptionalInt(Map<String, Object?> map, String key) {
  final value = map[key];
  if (value == null) return null;
  return _requireInt(map, key);
}

double _requireDouble(Map<String, Object?> map, String key) {
  final value = map[key];
  if (value is num && value.isFinite) return value.toDouble();
  throw const ApiFailure(errorCode: 'internal_error');
}
