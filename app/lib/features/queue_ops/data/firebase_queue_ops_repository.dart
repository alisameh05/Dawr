import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:dawr/core/data/callable_client.dart';
import 'package:dawr/core/data/firestore_snapshot.dart';
import 'package:dawr/core/data/ticket_wire.dart';
import 'package:dawr/core/data/wire_json.dart';
import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/core/domain/live_snapshot.dart';
import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:dawr/core/domain/request_id.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/queue_ops/domain/queue_ops_repository.dart';

export 'package:dawr/core/data/ticket_wire.dart'
    show parsePublicQueueProjection, parseTicket;

/// Allowed `statuses` values for `API-27` (`QR-23`), matching the desk's
/// active and recallable Ticket views (`R-12`, `R-15`).
const Set<TicketStatus> allowedDeskTicketStatuses = {
  TicketStatus.waiting,
  TicketStatus.called,
  TicketStatus.serving,
  TicketStatus.missed,
};

/// Narrow seam over read-only Cloud Firestore snapshots for `API-24` and
/// `API-27` so [FirebaseQueueOpsRepository] can be verified verbatim against
/// both the Android Firestore SDK and the local Firebase Emulator Suite.
abstract interface class QueueOpsReadGateway {
  /// `QR-19`: Single-document live snapshot on `publicQueueProjections/{queueId}`.
  Stream<LiveSnapshot<PublicQueueProjection?>> watchPublicQueueProjection(
    String queueId,
  );

  /// `QR-23`: Live query on `tickets` filtered by `orgId`, `queueId`,
  /// `sessionId`, and `status in statuses`, ordered by `sequenceNumber ASC`.
  Stream<LiveSnapshot<List<Ticket>>> watchActiveSessionTickets({
    required String orgId,
    required String queueId,
    required String sessionId,
    required Set<TicketStatus> statuses,
  });
}

/// Production [QueueOpsReadGateway] backed by read-only Cloud Firestore
/// snapshots with `includeMetadataChanges: true` (`AD-01`, `AD-04`, `AD-12`).
final class FirestoreQueueOpsReadGateway implements QueueOpsReadGateway {
  FirestoreQueueOpsReadGateway(
    this._firestore, {
    this.isCustomer,
    this.initialServerCheckTimeout = firestoreInitialServerCheckTimeout,
  });

  final FirebaseFirestore _firestore;
  final bool Function()? isCustomer;
  final Duration initialServerCheckTimeout;

  @override
  Stream<LiveSnapshot<PublicQueueProjection?>> watchPublicQueueProjection(
    String queueId,
  ) {
    // QR-19: publicQueueProjections/{queueId}
    final raw = _firestore
        .collection('publicQueueProjections')
        .doc(queueId)
        .snapshots(includeMetadataChanges: true)
        .map((snapshot) {
          final data = snapshot.data();
          final projection = snapshot.exists && data != null
              ? parsePublicQueueProjection(
                  normalizeWireMap(data),
                  fallbackQueueId: snapshot.id,
                )
              : null;
          return (data: projection, isFromCache: snapshot.metadata.isFromCache);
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
  Stream<LiveSnapshot<List<Ticket>>> watchActiveSessionTickets({
    required String orgId,
    required String queueId,
    required String sessionId,
    required Set<TicketStatus> statuses,
  }) {
    final wireStatuses = statuses.map((s) => s.wireValue).toList()..sort();
    // QR-23: (orgId ASC, queueId ASC, sessionId ASC, status ASC, sequenceNumber ASC)
    final raw = _firestore
        .collection('tickets')
        .where('orgId', isEqualTo: orgId)
        .where('queueId', isEqualTo: queueId)
        .where('sessionId', isEqualTo: sessionId)
        .where('status', whereIn: wireStatuses)
        .orderBy('sequenceNumber')
        .snapshots(includeMetadataChanges: true)
        .map(
          (snapshot) => (
            data: List<Ticket>.unmodifiable(
              snapshot.docs.map(
                (doc) => parseTicket(
                  normalizeWireMap(doc.data()),
                  fallbackTicketId: doc.id,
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

/// Live Firebase implementation of [QueueOpsRepository] (`API-19`, `API-20`,
/// `API-21`, `API-24`, `API-27`, `AD-01`, `AD-04`, `AD-05`, `AD-12`, `SC-04`,
/// `SC-05`).
///
/// Routes all mutations exclusively through the shared `europe-west3`
/// [DawrCallableClient] with zero direct Cloud Firestore writes.
final class FirebaseQueueOpsRepository implements QueueOpsRepository {
  FirebaseQueueOpsRepository({
    required FirebaseFunctions functions,
    required FirebaseFirestore firestore,
    String? Function()? currentUid,
    bool Function()? isCustomer,
    bool Function()? isOffline,
    Duration initialServerCheckTimeout = firestoreInitialServerCheckTimeout,
  }) : this.fromGateways(
         reads: FirestoreQueueOpsReadGateway(
           firestore,
           isCustomer: isCustomer,
           initialServerCheckTimeout: initialServerCheckTimeout,
         ),
         callableClient: DawrCallableClient(
           functions: functions,
           isOffline: isOffline,
         ),
         currentUid: currentUid,
         isCustomer: isCustomer,
       );

  FirebaseQueueOpsRepository.fromGateways({
    required this._reads,
    required DawrCallableClient callableClient,
    String? Function()? currentUid,
    this._isCustomer,
  }) : _callable = callableClient,
       _currentUid = currentUid ?? (() => null);

  final QueueOpsReadGateway _reads;
  final DawrCallableClient _callable;
  final String? Function() _currentUid;
  final bool Function()? _isCustomer;

  @override
  Future<Ticket> addWalkInTicket({
    required String requestId,
    required String orgId,
    required String queueId,
    String? walkInLabel,
  }) async {
    final payload = <String, Object?>{
      'orgId': orgId,
      'queueId': queueId,
      'walkInLabel': ?walkInLabel,
    };
    final response = await _callable.call(
      'addWalkInTicket',
      data: payload,
      requestId: requestId,
    );
    return parseTicket(requireWireMap(response, 'ticket'));
  }

  @override
  Future<QueueTransitionResult> transitionQueueStatus({
    required String orgId,
    required String queueId,
    required QueueTransitionAction action,
  }) async {
    final response = await _callable.call(
      'transitionQueueStatus',
      data: {'orgId': orgId, 'queueId': queueId, 'action': action.wireValue},
    );
    return parseQueueTransitionResult(response, fallbackQueueId: queueId);
  }

  @override
  Future<AdvanceTicketResult> advanceTicket({
    required String orgId,
    required String queueId,
    required AdvanceAction action,
    String? requestId,
    String? ticketId,
  }) async {
    final payload = <String, Object?>{
      'orgId': orgId,
      'queueId': queueId,
      'action': action.wireValue,
    };
    String? validatedRequestId;
    if (action == AdvanceAction.callNext) {
      if (ticketId != null) {
        throw const ApiFailure(
          errorCode: 'invalid_input',
          params: {'field': 'ticketId'},
        );
      }
      if (requestId == null || !isUuidV4(requestId)) {
        throw const ApiFailure(
          errorCode: 'invalid_input',
          params: {'field': 'requestId'},
        );
      }
      validatedRequestId = requestId;
    } else {
      if (requestId != null) {
        throw const ApiFailure(
          errorCode: 'invalid_input',
          params: {'field': 'requestId'},
        );
      }
      if (ticketId == null || ticketId.isEmpty) {
        throw const ApiFailure(
          errorCode: 'invalid_input',
          params: {'field': 'ticketId'},
        );
      }
      payload['ticketId'] = ticketId;
    }
    final response = await _callable.call(
      'advanceTicket',
      data: payload,
      requestId: validatedRequestId,
    );
    return parseAdvanceTicketResult(response);
  }

  @override
  Stream<LiveSnapshot<PublicQueueProjection>> watchPublicQueueProjection(
    String queueId,
  ) {
    if (queueId.isEmpty) {
      return Stream<LiveSnapshot<PublicQueueProjection>>.error(
        const ApiFailure(
          errorCode: 'invalid_input',
          params: {'field': 'queueId'},
        ),
      );
    }
    return Stream<LiveSnapshot<PublicQueueProjection>>.multi((controller) {
      var closed = false;
      StreamSubscription<LiveSnapshot<PublicQueueProjection?>>? sub;

      void fail(Object error, StackTrace stackTrace) {
        if (closed) return;
        closed = true;
        controller.addError(
          mapFirestoreStreamError(error, isCustomer: _isCustomer),
          stackTrace,
        );
        unawaited(sub?.cancel());
        unawaited(controller.close());
      }

      sub = _reads
          .watchPublicQueueProjection(queueId)
          .listen(
            (snapshot) {
              if (closed) return;
              final projection = snapshot.data;
              if (projection == null) {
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
              controller.add(
                LiveSnapshot<PublicQueueProjection>(
                  projection,
                  isFromCache: snapshot.isFromCache,
                  serverAttempted: snapshot.serverAttempted,
                ),
              );
            },
            onError: fail,
            onDone: () {
              if (!closed) {
                closed = true;
                unawaited(controller.close());
              }
            },
          );

      controller.onCancel = () {
        closed = true;
        return sub?.cancel();
      };
    });
  }

  @override
  Stream<LiveSnapshot<List<Ticket>>> watchActiveSessionTickets({
    required String orgId,
    required String queueId,
    required String sessionId,
    required Set<TicketStatus> statuses,
  }) {
    final callerUid = _currentUid();
    if (callerUid == null || callerUid.isEmpty) {
      return Stream<LiveSnapshot<List<Ticket>>>.error(
        const ApiFailure(errorCode: 'unauthenticated'),
      );
    }
    if (orgId.isEmpty) {
      return Stream<LiveSnapshot<List<Ticket>>>.error(
        const ApiFailure(
          errorCode: 'invalid_input',
          params: {'field': 'orgId'},
        ),
      );
    }
    if (queueId.isEmpty) {
      return Stream<LiveSnapshot<List<Ticket>>>.error(
        const ApiFailure(
          errorCode: 'invalid_input',
          params: {'field': 'queueId'},
        ),
      );
    }
    if (sessionId.isEmpty) {
      return Stream<LiveSnapshot<List<Ticket>>>.error(
        const ApiFailure(
          errorCode: 'invalid_input',
          params: {'field': 'sessionId'},
        ),
      );
    }
    if (statuses.isEmpty || !allowedDeskTicketStatuses.containsAll(statuses)) {
      return Stream<LiveSnapshot<List<Ticket>>>.error(
        const ApiFailure(
          errorCode: 'invalid_input',
          params: {'field': 'statuses'},
        ),
      );
    }
    return _reads
        .watchActiveSessionTickets(
          orgId: orgId,
          queueId: queueId,
          sessionId: sessionId,
          statuses: Set<TicketStatus>.unmodifiable(statuses),
        )
        .handleError((Object error, StackTrace stackTrace) {
          Error.throwWithStackTrace(
            mapFirestoreStreamError(error, isCustomer: _isCustomer),
            stackTrace,
          );
        });
  }
}

/// Decodes a [QueueTransitionResult] from `API-20` Callable JSON, ignoring
/// unknown keys for forward compatibility.
QueueTransitionResult parseQueueTransitionResult(
  Map<String, Object?> map, {
  String? fallbackQueueId,
}) {
  final queueId = readOptionalNonEmptyString(map, 'queueId') ?? fallbackQueueId;
  if (queueId == null || queueId.isEmpty) {
    throw const ApiFailure(errorCode: 'internal_error');
  }
  final status = parseQueueStatusWire(
    readOptionalNonEmptyString(map, 'status'),
  );
  if (status == null) {
    throw const ApiFailure(errorCode: 'internal_error');
  }
  return QueueTransitionResult(
    queueId: queueId,
    status: status,
    sessionId: readOptionalNonEmptyString(map, 'sessionId'),
    canceledTicketCount: _readIntOrZero(map, 'canceledTicketCount'),
    updatedAt: requireUtcDateTime(map, 'updatedAt'),
  );
}

/// Decodes an [AdvanceTicketResult] from `API-21` Callable JSON, ignoring
/// unknown keys for forward compatibility.
AdvanceTicketResult parseAdvanceTicketResult(Map<String, Object?> map) {
  final status = parseQueueStatusWire(
    readOptionalNonEmptyString(map, 'queueStatus'),
  );
  if (status == null) {
    throw const ApiFailure(errorCode: 'internal_error');
  }
  return AdvanceTicketResult(
    ticket: parseTicket(requireWireMap(map, 'ticket')),
    queueStatus: status,
    effectiveAvgServiceMinutes: _requireDouble(
      map,
      'effectiveAvgServiceMinutes',
    ),
  );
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

double _requireDouble(Map<String, Object?> map, String key) {
  final value = map[key];
  if (value is num && value.isFinite) return value.toDouble();
  throw const ApiFailure(errorCode: 'internal_error');
}
