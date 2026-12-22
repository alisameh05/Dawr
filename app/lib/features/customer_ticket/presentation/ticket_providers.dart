import 'package:dawr/core/core.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/customer_ticket/data/fake_customer_ticket_repository.dart';
import 'package:dawr/features/customer_ticket/domain/customer_ticket_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final customerTicketRepositoryProvider = Provider<CustomerTicketRepository?>((
  ref,
) {
  final uid = ref.watch(
    sessionStateProvider.select(
      (session) => session is SessionCustomer ? session.user.uid : null,
    ),
  );
  if (uid == null) return null;
  return FakeCustomerTicketRepository(
    backend: ref.watch(fakeBackendProvider),
    customerUid: uid,
    displayLabel: () {
      final session = ref.read(sessionStateProvider);
      if (session is SessionCustomer && session.user.uid == uid) {
        return session.profile.displayName;
      }
      throw const ApiFailure(errorCode: 'unauthenticated');
    },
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

final finalTicketProvider = FutureProvider.autoDispose
    .family<Ticket?, ({CustomerTicketRepository repository, String ticketId})>((
      ref,
      key,
    ) async {
      return (await findFinalizedTicket(key.repository, key.ticketId))?.ticket;
    }, retry: _manualRetry);

Future<({Ticket ticket, bool canceledByClosure})?> findFinalizedTicket(
  CustomerTicketRepository repository,
  String ticketId,
) async {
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
  } while (cursor != null);
  return null;
}
