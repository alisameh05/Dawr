import 'package:dawr/core/domain/live_snapshot.dart';
import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:dawr/core/domain/ticket_models.dart';

/// Live desk operations for Staff and Admins (API-19, API-20, API-21, API-24,
/// API-27).
///
/// SPEC-3.1 runs against `FakeQueueOpsRepository`; SPEC-4.1 plugs in the
/// Callable Functions and Firestore snapshots behind this interface. Failures
/// surface as `ApiFailure` carrying the API.md `errorCode`.
abstract interface class QueueOpsRepository {
  /// API-19 `addWalkInTicket`: numbered from the same counter as app Tickets.
  ///
  /// [requestId] must be a lowercase UUID v4; a retry returns the original
  /// Walk-in Ticket.
  Future<Ticket> addWalkInTicket({
    required String requestId,
    required String orgId,
    required String queueId,
    String? walkInLabel,
  });

  /// API-20 `transitionQueueStatus`.
  Future<QueueTransitionResult> transitionQueueStatus({
    required String orgId,
    required String queueId,
    required QueueTransitionAction action,
  });

  /// API-21 `advanceTicket`.
  ///
  /// `callNext` requires a lowercase UUID v4 [requestId] and takes no
  /// [ticketId]; a retry returns the originally called Ticket. Every other
  /// action requires [ticketId].
  Future<AdvanceTicketResult> advanceTicket({
    required String orgId,
    required String queueId,
    required AdvanceAction action,
    String? requestId,
    String? ticketId,
  });

  /// API-24 `watchPublicQueueProjection`.
  Stream<LiveSnapshot<PublicQueueProjection>> watchPublicQueueProjection(
    String queueId,
  );

  /// API-27 `watchActiveSessionTickets`: ordered by `sequenceNumber`.
  ///
  /// [statuses] is a non-empty subset of waiting, called, serving and missed.
  Stream<LiveSnapshot<List<Ticket>>> watchActiveSessionTickets({
    required String orgId,
    required String queueId,
    required String sessionId,
    required Set<TicketStatus> statuses,
  });
}
