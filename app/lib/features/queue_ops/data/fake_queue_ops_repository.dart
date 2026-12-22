import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/core/domain/live_snapshot.dart';
import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/queue_ops/domain/queue_ops_repository.dart';

/// In-memory [QueueOpsRepository] bound to one signed-in [CallerIdentity].
final class FakeQueueOpsRepository implements QueueOpsRepository {
  FakeQueueOpsRepository({required this._backend, required this._caller});

  final FakeBackend _backend;
  final CallerIdentity _caller;

  @override
  Future<Ticket> addWalkInTicket({
    required String requestId,
    required String orgId,
    required String queueId,
    String? walkInLabel,
  }) async => _backend.addWalkInTicket(
    _caller,
    requestId: requestId,
    orgId: orgId,
    queueId: queueId,
    walkInLabel: walkInLabel,
  );

  @override
  Future<QueueTransitionResult> transitionQueueStatus({
    required String orgId,
    required String queueId,
    required QueueTransitionAction action,
  }) async => _backend.transitionQueueStatus(
    _caller,
    orgId: orgId,
    queueId: queueId,
    action: action,
  );

  @override
  Future<AdvanceTicketResult> advanceTicket({
    required String orgId,
    required String queueId,
    required AdvanceAction action,
    String? requestId,
    String? ticketId,
  }) async => _backend.advanceTicket(
    _caller,
    orgId: orgId,
    queueId: queueId,
    action: action,
    requestId: requestId,
    ticketId: ticketId,
  );

  @override
  Stream<LiveSnapshot<PublicQueueProjection>> watchPublicQueueProjection(
    String queueId,
  ) => _backend.watchPublicQueueProjection(queueId).map(LiveSnapshot.server);

  @override
  Stream<LiveSnapshot<List<Ticket>>> watchActiveSessionTickets({
    required String orgId,
    required String queueId,
    required String sessionId,
    required Set<TicketStatus> statuses,
  }) => _backend
      .watchActiveSessionTickets(
        _caller,
        orgId: orgId,
        queueId: queueId,
        sessionId: sessionId,
        statuses: statuses,
      )
      .map(LiveSnapshot.server);
}
