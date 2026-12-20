import 'package:dawr/core/core.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/customer_ticket/data/fake_customer_ticket_repository.dart';
import 'package:dawr/features/customer_ticket/domain/customer_ticket_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final customerTicketRepositoryProvider = Provider<CustomerTicketRepository?>((
  ref,
) {
  final session = ref.watch(sessionStateProvider);
  if (session is! SessionCustomer) return null;
  return FakeCustomerTicketRepository(
    backend: ref.watch(fakeBackendProvider),
    customerUid: session.user.uid,
    displayLabel: session.profile.displayName,
  );
});

// Failed reads stay visible until the Customer explicitly retries.
Duration? _manualRetry(int count, Object error) => null;

final activeTicketsProvider = StreamProvider.autoDispose
    .family<List<Ticket>, CustomerTicketRepository>(
      (ref, repo) => repo.watchCustomerActiveTickets(),
      retry: _manualRetry,
    );

typedef ProjectionKey = ({CustomerTicketRepository repository, String queueId});
final projectionProvider = StreamProvider.autoDispose
    .family<PublicQueueProjection, ProjectionKey>(
      (ref, key) => key.repository.watchPublicQueueProjection(key.queueId),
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
      final history = await key.repository.listCustomerTicketHistory();
      return history.items
          .where((ticket) => ticket.ticketId == key.ticketId)
          .firstOrNull;
    }, retry: _manualRetry);
