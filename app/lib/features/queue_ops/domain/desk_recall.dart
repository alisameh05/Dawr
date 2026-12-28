import 'package:dawr/core/domain/ticket_models.dart';

/// Which ticket list is active below the desk's active Ticket card (#135).
enum DeskListTab { waiting, missed }

/// Why recalling a missed Ticket is currently disabled, in priority order.
sealed class RecallBlockReason {
  const RecallBlockReason();
}

final class RecallOffline extends RecallBlockReason {
  const RecallOffline();

  @override
  bool operator ==(Object other) => other is RecallOffline;

  @override
  int get hashCode => (RecallOffline).hashCode;
}

final class RecallClosed extends RecallBlockReason {
  const RecallClosed();

  @override
  bool operator ==(Object other) => other is RecallClosed;

  @override
  int get hashCode => (RecallClosed).hashCode;
}

final class RecallPaused extends RecallBlockReason {
  const RecallPaused();

  @override
  bool operator ==(Object other) => other is RecallPaused;

  @override
  int get hashCode => (RecallPaused).hashCode;
}

final class RecallBusy extends RecallBlockReason {
  const RecallBusy(this.ticketNumber);

  final String ticketNumber;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RecallBusy && other.ticketNumber == ticketNumber;

  @override
  int get hashCode => Object.hash(RecallBusy, ticketNumber);
}

/// Returns only `missed` Tickets from [tickets], sorted newest first by
/// `finalizedAt` descending (non-null before null), then `sequenceNumber`
/// descending, then `ticketId` descending for deterministic ordering.
List<Ticket> sortMissedTickets(Iterable<Ticket> tickets) {
  final missed = tickets
      .where((ticket) => ticket.status == TicketStatus.missed)
      .toList();
  missed.sort((a, b) {
    final aTime = a.finalizedAt;
    final bTime = b.finalizedAt;
    if (aTime != null && bTime != null) {
      final byTime = bTime.compareTo(aTime);
      if (byTime != 0) return byTime;
    } else if (aTime != null) {
      return -1;
    } else if (bTime != null) {
      return 1;
    }
    final bySeq = b.sequenceNumber.compareTo(a.sequenceNumber);
    if (bySeq != 0) return bySeq;
    return b.ticketId.compareTo(a.ticketId);
  });
  return List<Ticket>.unmodifiable(missed);
}

/// Resolves the single reason Recall is disabled for the current desk state,
/// or `null` when Recall is permitted (online, desk free, Open or Draining).
RecallBlockReason? resolveRecallBlockReason({
  required bool isOffline,
  required QueueStatus status,
  required Ticket? activeTicket,
}) {
  if (isOffline) return const RecallOffline();
  if (status == QueueStatus.closed) return const RecallClosed();
  if (status == QueueStatus.paused) return const RecallPaused();
  if (activeTicket != null) return RecallBusy(activeTicket.ticketNumber);
  return null;
}
