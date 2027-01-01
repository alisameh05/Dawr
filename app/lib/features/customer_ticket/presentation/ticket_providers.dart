import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/customer_ticket/data/firebase_customer_ticket_repository.dart';
import 'package:dawr/features/customer_ticket/domain/customer_ticket_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Customer queueing commands and reads for the signed-in Customer.
///
/// Defaults to the live [FirebaseCustomerTicketRepository]; tests and explicit
/// debug fake mode override this with `FakeCustomerTicketRepository`.
final customerTicketRepositoryProvider = Provider<CustomerTicketRepository?>((
  ref,
) {
  final uid = ref.watch(
    sessionStateProvider.select(
      (session) => session is SessionCustomer ? session.user.uid : null,
    ),
  );
  if (uid == null) return null;
  return FirebaseCustomerTicketRepository(
    functions: FirebaseFunctions.instanceFor(region: DawrEmulatorConfig.region),
    firestore: FirebaseFirestore.instance,
    currentUid: () => ref.read(authRepositoryProvider).currentUser?.uid,
    isOffline: () => ref.read(offlineGuardProvider).isOffline,
  );
});

// Failed reads stay visible until the Customer explicitly retries.
Duration? _manualRetry(int count, Object error) => null;

final activeTicketsProvider = StreamProvider.autoDispose
    .family<LiveSnapshot<List<Ticket>>, CustomerTicketRepository>(
      (ref, repo) => ref
          .read(offlineGuardProvider.notifier)
          .watch(repo.watchCustomerActiveTickets),
      retry: _manualRetry,
    );

typedef ProjectionKey = ({CustomerTicketRepository repository, String queueId});
final projectionProvider = StreamProvider.autoDispose
    .family<LiveSnapshot<PublicQueueProjection>, ProjectionKey>(
      (ref, key) => ref
          .read(offlineGuardProvider.notifier)
          .watch(() => key.repository.watchPublicQueueProjection(key.queueId)),
      retry: _manualRetry,
    );

final ticketClockProvider = StreamProvider.autoDispose<DateTime>((ref) {
  final clock = ref.watch(clockProvider);
  return Stream.periodic(const Duration(seconds: 1), (_) => clock.now());
});

/// How long an answer from the server, not from the cache, is waited for.
const serverReadWait = Duration(seconds: 3);

/// The active Tickets as the server has them now, whatever a live read shows.
/// Cached lists and silence are waited out only so long, so that a leave
/// settles, and not at all once [abandoned] completes, so that no listener is
/// left behind.
Future<List<Ticket>> readActiveTickets(
  CustomerTicketRepository repository, {
  required Future<void> abandoned,
}) async {
  const noAnswer = ApiFailure(errorCode: 'service_unavailable');
  final answer = Completer<List<Ticket>>();
  final subscription = repository.watchCustomerActiveTickets().listen(
    (snapshot) {
      if (!snapshot.isFromCache && !answer.isCompleted) {
        answer.complete(snapshot.data);
      }
    },
    onError: (Object error, StackTrace stack) {
      if (!answer.isCompleted) answer.completeError(error, stack);
    },
    onDone: () {
      if (!answer.isCompleted) answer.completeError(noAnswer);
    },
  );
  unawaited(
    abandoned.then((_) {
      if (!answer.isCompleted) answer.completeError(noAnswer);
    }),
  );
  try {
    return await answer.future.timeout(
      serverReadWait,
      onTimeout: () => throw noAnswer,
    );
  } finally {
    // Not waited for, as `first` would: closing a listener can take its time.
    unawaited(subscription.cancel());
  }
}

/// Looks for a finalized Ticket, newest page first. [readOn] is asked before
/// each older page.
Future<TicketFinalization?> findFinalizedTicket(
  CustomerTicketRepository repository,
  String ticketId, {
  required bool Function() readOn,
}) async {
  TicketHistoryCursor? cursor;
  do {
    final history = await repository.listCustomerTicketHistory(
      startAfterCursor: cursor,
    );
    for (final ticket in history.items) {
      if (ticket.ticketId == ticketId) {
        return (
          ticket: ticket,
          canceledByClosure: history.closedTicketIds.contains(ticketId),
        );
      }
    }
    cursor = history.hasMore ? history.nextCursor : null;
  } while (cursor != null && readOn());
  return null;
}
