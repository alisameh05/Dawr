import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/features/organization/organization.dart';
import 'package:dawr/features/queue_ops/data/fake_queue_ops_repository.dart';
import 'package:dawr/features/queue_ops/domain/queue_ops_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Queue Ops commands and reads for the signed-in Service Provider.
final queueOpsRepositoryProvider = Provider<QueueOpsRepository?>((ref) {
  final caller = ref.watch(providerCallerProvider);
  if (caller == null) return null;
  return FakeQueueOpsRepository(
    backend: ref.watch(fakeBackendProvider),
    caller: caller,
  );
});

/// Whether Queue desk controls may send commands right now.
///
/// This is the single offline seam for the Staff desk: every mutating control
/// (dock buttons, sheet confirmations) reads it and nothing else. SPEC-3.1.6
/// (#70) replaces the default with the offline guard's `canMutate` so
/// commands are never sent, queued or replayed while offline (NFR, AD-12).
final queueOpsCanMutateProvider = Provider<bool>((ref) => true);

/// Statuses the desk lists; Completed and Canceled Tickets leave the session.
const deskTicketStatuses = {
  TicketStatus.waiting,
  TicketStatus.called,
  TicketStatus.serving,
};

typedef DeskTicketsKey = ({String orgId, String queueId, String sessionId});

Duration? _manualRetry(int count, Object error) => null;

/// API-27 live Tickets of one Queue session for the desk.
final deskTicketsProvider = StreamProvider.autoDispose
    .family<List<Ticket>, DeskTicketsKey>((ref, key) {
      final repository = ref.watch(queueOpsRepositoryProvider);
      if (repository == null) return const Stream.empty();
      return repository.watchActiveSessionTickets(
        orgId: key.orgId,
        queueId: key.queueId,
        sessionId: key.sessionId,
        statuses: deskTicketStatuses,
      );
    }, retry: _manualRetry);
