import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:dawr/core/data/callable_client.dart';
import 'package:dawr/core/data/firestore_snapshot.dart';
import 'package:dawr/core/data/ticket_wire.dart';
import 'package:dawr/core/data/wire_json.dart';
import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/core/domain/live_snapshot.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/customer_ticket/domain/customer_ticket_repository.dart';

/// Sorted active Ticket statuses matching `QR-21` (`API-23`).
const List<String> activeCustomerTicketStatuses = [
  'called',
  'serving',
  'waiting',
];

/// Sorted finalized Ticket statuses matching `QR-22` (`API-28`).
const List<String> finalizedCustomerTicketStatuses = [
  'canceled',
  'completed',
  'completed_auto_closed',
  'missed',
];

/// Decoded History row paired with its opaque pagination cursor token
/// (a Firestore `DocumentSnapshot` in production).
typedef TicketHistoryReadDoc = ({Ticket ticket, Object cursor});

/// One-shot History query result paired with cache metadata so callers never
/// mistake an offline empty or partial cache for an authoritative server page.
typedef TicketHistoryReadResult = ({
  List<TicketHistoryReadDoc> docs,
  bool isFromCache,
});

/// Narrow seam over read-only Cloud Firestore snapshots and queries for
/// `API-23`, `API-24`, and `API-28` so [FirebaseCustomerTicketRepository] can
/// be verified against both the Android Firestore SDK and the local Firebase
/// Emulator Suite.
abstract interface class CustomerTicketReadGateway {
  /// `QR-21`: Live query on `tickets` where `customerUid == uid` and
  /// `status in ['waiting', 'called', 'serving']`, ordered by `joinedAt ASC`.
  Stream<LiveSnapshot<List<Ticket>>> watchCustomerActiveTickets(
    String customerUid,
  );

  /// `QR-19`: Single-document live snapshot on
  /// `publicQueueProjections/{queueId}`.
  Stream<LiveSnapshot<PublicQueueProjection?>> watchPublicQueueProjection(
    String queueId,
  );

  /// `QR-22`: One-shot cursor-paginated query on `tickets` where
  /// `customerUid == uid` and
  /// `status in ['completed', 'completed_auto_closed', 'missed', 'canceled']`,
  /// ordered by `finalizedAt DESC`, using `limit(pageSize + 1)` and
  /// `startAfterDocument`.
  Future<TicketHistoryReadResult> listCustomerTicketHistory({
    required String customerUid,
    required int pageSize,
    Object? startAfterCursor,
  });
}

/// Production [CustomerTicketReadGateway] backed by read-only Cloud Firestore
/// snapshots with `includeMetadataChanges: true` (`AD-01`, `AD-04`, `AD-12`).
final class FirestoreCustomerTicketReadGateway
    implements CustomerTicketReadGateway {
  FirestoreCustomerTicketReadGateway(
    this._firestore, {
    this.initialServerCheckTimeout = firestoreInitialServerCheckTimeout,
  });

  final FirebaseFirestore _firestore;
  final Duration initialServerCheckTimeout;

  @override
  Stream<LiveSnapshot<List<Ticket>>> watchCustomerActiveTickets(
    String customerUid,
  ) {
    // QR-21: (customerUid ASC, status ASC, joinedAt ASC)
    final raw = _firestore
        .collection('tickets')
        .where('customerUid', isEqualTo: customerUid)
        .where('status', whereIn: activeCustomerTicketStatuses)
        .orderBy('joinedAt')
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
          Error.throwWithStackTrace(mapFirestoreStreamError(error), stackTrace);
        });
    return applyInitialServerAttemptTimeout(
      raw,
      timeout: initialServerCheckTimeout,
    );
  }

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
          Error.throwWithStackTrace(mapFirestoreStreamError(error), stackTrace);
        });
    return applyInitialServerAttemptTimeout(
      raw,
      timeout: initialServerCheckTimeout,
    );
  }

  @override
  Future<TicketHistoryReadResult> listCustomerTicketHistory({
    required String customerUid,
    required int pageSize,
    Object? startAfterCursor,
  }) async {
    // QR-22: (customerUid ASC, status ASC, finalizedAt DESC)
    var query = _firestore
        .collection('tickets')
        .where('customerUid', isEqualTo: customerUid)
        .where('status', whereIn: finalizedCustomerTicketStatuses)
        .orderBy('finalizedAt', descending: true)
        .limit(pageSize + 1);
    if (startAfterCursor != null) {
      if (startAfterCursor is! DocumentSnapshot<Map<String, dynamic>>) {
        throw const ApiFailure(
          errorCode: 'invalid_input',
          params: {'field': 'startAfterCursor'},
        );
      }
      query = query.startAfterDocument(startAfterCursor);
    }
    try {
      // Force a server read so offline outages surface as `service_unavailable`
      // instead of returning an empty or partial local cache as authoritative.
      final snapshot = await query.get(const GetOptions(source: Source.server));
      return (
        docs: List<TicketHistoryReadDoc>.unmodifiable(
          snapshot.docs.map(
            (doc) => (
              ticket: parseTicket(
                normalizeWireMap(doc.data()),
                fallbackTicketId: doc.id,
              ),
              cursor: doc,
            ),
          ),
        ),
        isFromCache: snapshot.metadata.isFromCache,
      );
    } catch (error) {
      throw mapFirestoreStreamError(error);
    }
  }
}

/// Live Firebase implementation of [CustomerTicketRepository] (`API-15`,
/// `API-16`, `API-17`, `API-23`, `API-24`, `API-28`, `AD-01`, `AD-04`,
/// `AD-12`, `SC-05`, `SC-06`, `SC-11`).
///
/// Routes all commands exclusively through the shared `europe-west3`
/// [DawrCallableClient] with zero direct Cloud Firestore writes.
final class FirebaseCustomerTicketRepository
    implements CustomerTicketRepository {
  FirebaseCustomerTicketRepository({
    required FirebaseFunctions functions,
    required FirebaseFirestore firestore,
    String? Function()? currentUid,
    bool Function()? isOffline,
    Duration initialServerCheckTimeout = firestoreInitialServerCheckTimeout,
  }) : this.fromGateways(
         reads: FirestoreCustomerTicketReadGateway(
           firestore,
           initialServerCheckTimeout: initialServerCheckTimeout,
         ),
         callableClient: DawrCallableClient(
           functions: functions,
           isOffline: isOffline,
         ),
         currentUid: currentUid,
       );

  FirebaseCustomerTicketRepository.fromGateways({
    required this._reads,
    required DawrCallableClient callableClient,
    String? Function()? currentUid,
  }) : _callable = callableClient,
       _currentUid = currentUid ?? (() => null);

  final CustomerTicketReadGateway _reads;
  final DawrCallableClient _callable;
  final String? Function() _currentUid;
  final Map<String, _ActiveProjectionState> _activeProjections = {};

  @override
  Future<QueuePreview> lookupQueue(String codeOrUrl) async {
    final response = await _callable.call(
      'lookupQueue',
      data: {'codeOrUrl': codeOrUrl},
    );
    return parseQueuePreview(requireWireMap(response, 'preview'));
  }

  @override
  Future<Ticket> joinQueue(String codeOrUrl) async {
    final response = await _callable.call(
      'joinQueue',
      data: {'codeOrUrl': codeOrUrl},
    );
    return parseTicket(requireWireMap(response, 'ticket'));
  }

  @override
  Future<CancelTicketResult> cancelTicket(String ticketId) async {
    if (ticketId.isEmpty) {
      throw const ApiFailure(
        errorCode: 'invalid_input',
        params: {'field': 'ticketId'},
      );
    }
    final response = await _callable.call(
      'cancelTicket',
      data: {'ticketId': ticketId},
    );
    return CancelTicketResult(
      ticket: parseTicket(requireWireMap(response, 'ticket')),
      cooldownUntil: requireUtcDateTime(response, 'cooldownUntil'),
    );
  }

  @override
  Stream<LiveSnapshot<List<Ticket>>> watchCustomerActiveTickets() {
    final callerUid = _currentUid();
    if (callerUid == null || callerUid.isEmpty) {
      return Stream<LiveSnapshot<List<Ticket>>>.error(
        const ApiFailure(errorCode: 'unauthenticated'),
      );
    }
    return _reads.watchCustomerActiveTickets(callerUid).handleError((
      Object error,
      StackTrace stackTrace,
    ) {
      Error.throwWithStackTrace(mapFirestoreStreamError(error), stackTrace);
    });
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
      final state = _activeProjections.putIfAbsent(
        queueId,
        _ActiveProjectionState.new,
      );
      state.refCount++;
      var released = false;
      var closed = false;
      StreamSubscription<LiveSnapshot<PublicQueueProjection?>>? sub;

      void release({
        Object? error,
        StackTrace? stackTrace,
        bool cancelled = false,
      }) {
        if (released) return;
        released = true;
        state.refCount--;
        if (state.refCount <= 0) {
          _activeProjections.remove(queueId);
          final pending = state.pendingThreshold;
          if (pending != null && !pending.isCompleted) {
            if (cancelled && error == null) {
              // The caller cancelled the shared listener before any snapshot
              // arrived; fall back to an independent read instead of failing
              // the waiting readAlertThreshold call spuriously.
              unawaited(
                watchPublicQueueProjection(queueId).first.then(
                  (snapshot) {
                    if (!pending.isCompleted) {
                      pending.complete(snapshot.data.alertThreshold);
                    }
                  },
                  onError: (Object err, StackTrace st) {
                    if (!pending.isCompleted) {
                      pending.completeError(err, st);
                    }
                  },
                ),
              );
            } else {
              pending.completeError(
                error ?? const ApiFailure(errorCode: 'service_unavailable'),
                stackTrace,
              );
            }
          }
        }
      }

      void fail(Object error, StackTrace stackTrace) {
        if (closed) return;
        closed = true;
        final mapped = mapFirestoreStreamError(error);
        release(error: mapped, stackTrace: stackTrace);
        controller.addError(mapped, stackTrace);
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
              state.recordThreshold(projection.alertThreshold);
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
                release();
                unawaited(controller.close());
              }
            },
          );

      controller.onCancel = () {
        closed = true;
        release(cancelled: true);
        return sub?.cancel();
      };
    });
  }

  @override
  Future<int> readAlertThreshold(String queueId) async {
    if (queueId.isEmpty) {
      throw const ApiFailure(
        errorCode: 'invalid_input',
        params: {'field': 'queueId'},
      );
    }
    final active = _activeProjections[queueId];
    if (active != null && active.refCount > 0) {
      final cached = active.alertThreshold;
      if (cached != null) return cached;
      return active.awaitThreshold();
    }
    return (await watchPublicQueueProjection(
      queueId,
    ).first).data.alertThreshold;
  }

  @override
  Future<TicketHistoryPage> listCustomerTicketHistory({
    int pageSize = 20,
    TicketHistoryCursor? startAfterCursor,
  }) async {
    final callerUid = _currentUid();
    if (callerUid == null || callerUid.isEmpty) {
      throw const ApiFailure(errorCode: 'unauthenticated');
    }
    if (pageSize < 1 || pageSize > 20) {
      throw const ApiFailure(
        errorCode: 'invalid_input',
        params: {'field': 'pageSize'},
      );
    }
    final cursor = startAfterCursor;
    if (cursor != null &&
        (cursor is! _FirebaseHistoryCursor ||
            !identical(cursor.owner, this) ||
            cursor.customerUid != callerUid)) {
      throw const ApiFailure(
        errorCode: 'invalid_input',
        params: {'field': 'startAfterCursor'},
      );
    }
    final result = await _reads.listCustomerTicketHistory(
      customerUid: callerUid,
      pageSize: pageSize,
      startAfterCursor: cursor is _FirebaseHistoryCursor ? cursor.token : null,
    );
    if (result.isFromCache) {
      throw const ApiFailure(errorCode: 'service_unavailable');
    }
    final docs = result.docs;
    final hasMore = docs.length > pageSize;
    final pageDocs = hasMore ? docs.sublist(0, pageSize) : docs;
    return TicketHistoryPage(
      items: pageDocs.map((doc) => doc.ticket).toList(growable: false),
      hasMore: hasMore,
      nextCursor: hasMore
          ? _FirebaseHistoryCursor(this, callerUid, pageDocs.last.cursor)
          : null,
    );
  }
}

final class _ActiveProjectionState {
  int refCount = 0;
  int? alertThreshold;
  Completer<int>? pendingThreshold;

  void recordThreshold(int threshold) {
    alertThreshold = threshold;
    final pending = pendingThreshold;
    if (pending != null && !pending.isCompleted) {
      pending.complete(threshold);
    }
  }

  Future<int> awaitThreshold() {
    final pending = pendingThreshold ??= Completer<int>();
    return pending.future;
  }
}

final class _FirebaseHistoryCursor implements TicketHistoryCursor {
  _FirebaseHistoryCursor(this.owner, this.customerUid, this.token);

  final FirebaseCustomerTicketRepository owner;
  final String customerUid;
  final Object token;
}
