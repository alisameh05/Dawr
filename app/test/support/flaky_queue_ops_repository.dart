import 'package:dawr/core/domain/live_snapshot.dart';
import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/queue_ops/domain/queue_ops_repository.dart';

/// Wraps a [QueueOpsRepository] and loses the response of chosen commands:
/// the command is applied, then an error is thrown, as when a reply never
/// arrives. It records every `requestId` it was sent.
final class FlakyQueueOpsRepository implements QueueOpsRepository {
  late QueueOpsRepository _inner;

  /// Sets the repository commands are forwarded to.
  void bind(QueueOpsRepository inner) => _inner = inner;

  /// Errors thrown, one per command, after the command was applied.
  final lostResponses = <Object>[];

  /// Errors thrown, one per command, before the command is applied.
  final rejections = <Object>[];
  final walkInRequestIds = <String>[];
  final callNextRequestIds = <String>[];
  int walkInCalls = 0;
  int advanceCalls = 0;
  int transitionCalls = 0;

  @override
  Future<Ticket> addWalkInTicket({
    required String requestId,
    required String orgId,
    required String queueId,
    String? walkInLabel,
  }) async {
    walkInCalls++;
    walkInRequestIds.add(requestId);
    final ticket = await _inner.addWalkInTicket(
      requestId: requestId,
      orgId: orgId,
      queueId: queueId,
      walkInLabel: walkInLabel,
    );
    if (lostResponses.isNotEmpty) throw lostResponses.removeAt(0);
    return ticket;
  }

  @override
  Future<AdvanceTicketResult> advanceTicket({
    required String orgId,
    required String queueId,
    required AdvanceAction action,
    String? requestId,
    String? ticketId,
  }) async {
    advanceCalls++;
    if (requestId != null) callNextRequestIds.add(requestId);
    if (rejections.isNotEmpty) throw rejections.removeAt(0);
    final result = await _inner.advanceTicket(
      orgId: orgId,
      queueId: queueId,
      action: action,
      requestId: requestId,
      ticketId: ticketId,
    );
    if (lostResponses.isNotEmpty) throw lostResponses.removeAt(0);
    return result;
  }

  @override
  Future<QueueTransitionResult> transitionQueueStatus({
    required String orgId,
    required String queueId,
    required QueueTransitionAction action,
  }) async {
    transitionCalls++;
    if (rejections.isNotEmpty) throw rejections.removeAt(0);
    final result = await _inner.transitionQueueStatus(
      orgId: orgId,
      queueId: queueId,
      action: action,
    );
    if (lostResponses.isNotEmpty) throw lostResponses.removeAt(0);
    return result;
  }

  @override
  Stream<LiveSnapshot<PublicQueueProjection>> watchPublicQueueProjection(
    String queueId,
  ) => _inner.watchPublicQueueProjection(queueId);

  @override
  Stream<LiveSnapshot<List<Ticket>>> watchActiveSessionTickets({
    required String orgId,
    required String queueId,
    required String sessionId,
    required Set<TicketStatus> statuses,
  }) => _inner.watchActiveSessionTickets(
    orgId: orgId,
    queueId: queueId,
    sessionId: sessionId,
    statuses: statuses,
  );
}
