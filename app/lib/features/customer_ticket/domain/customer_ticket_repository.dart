import 'package:dawr/core/domain/live_snapshot.dart';
import 'package:dawr/core/domain/ticket_models.dart';

final class CancelTicketResult {
  CancelTicketResult({required this.ticket, required DateTime cooldownUntil})
    : cooldownUntil = cooldownUntil.toUtc();

  final Ticket ticket;
  final DateTime cooldownUntil;
}

/// Opaque page boundary supplied by the repository that returned the page.
abstract interface class TicketHistoryCursor {}

final class TicketHistoryPage {
  TicketHistoryPage({
    required List<Ticket> items,
    required this.hasMore,
    required this.nextCursor,
    Set<String> closedTicketIds = const {},
  }) : items = List.unmodifiable(items),
       closedTicketIds = Set.unmodifiable(closedTicketIds);

  final List<Ticket> items;
  final bool hasMore;
  final TicketHistoryCursor? nextCursor;

  /// App-only terminal metadata. API-28 does not currently identify whether a
  /// cancellation came from a Queue closure or a Customer leaving the Queue.
  final Set<String> closedTicketIds;
}

/// The authenticated Customer's ticket and public Queue access.
abstract interface class CustomerTicketRepository {
  /// API-15: match a Fallback Queue Code or QR URL.
  Future<QueuePreview> lookupQueue(String codeOrUrl);

  /// API-16: issue a Waiting Ticket.
  Future<Ticket> joinQueue(String codeOrUrl);

  /// API-17: cancel a Waiting or Called Ticket owned by this Customer.
  Future<CancelTicketResult> cancelTicket(String ticketId);

  /// API-23: emit the current active Tickets and subsequent changes.
  Stream<LiveSnapshot<List<Ticket>>> watchCustomerActiveTickets();

  /// API-24: emit the current public Queue projection and subsequent changes.
  Stream<LiveSnapshot<PublicQueueProjection>> watchPublicQueueProjection(
    String queueId,
  );

  /// Client alert input. The current public projection does not carry this setting.
  Future<int> readAlertThreshold(String queueId);

  /// API-28: return the Customer's finalized Tickets, most recent first.
  Future<TicketHistoryPage> listCustomerTicketHistory({
    int pageSize = 20,
    TicketHistoryCursor? startAfterCursor,
  });
}
