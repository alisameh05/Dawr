import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/customer_ticket/domain/customer_ticket_repository.dart';

/// Where the Customer's request to leave a Queue stands, for one [ticket] as it
/// was last seen.
sealed class LeaveStatus {
  const LeaveStatus(this.ticket);

  final Ticket ticket;
}

/// A leave that is what there is to say, so it takes the Ticket's place.
sealed class LeaveStage extends LeaveStatus {
  const LeaveStage(super.ticket);
}

/// A leave that came to nothing, so it only stands beside the Ticket.
sealed class LeaveSetback extends LeaveStatus {
  const LeaveSetback(super.ticket);
}

/// The cancellation was sent and nothing usable has come back yet.
final class Leaving extends LeaveStage {
  const Leaving(super.ticket);
}

/// The reply does not say whether the Ticket was canceled. Only a check of its
/// current state can tell; the command is never sent again by itself.
final class LeaveUnconfirmed extends LeaveStage {
  const LeaveUnconfirmed(super.ticket, {this.checking = false, this.failure});

  final bool checking;

  /// Why the last check gave no answer.
  final Object? failure;
}

/// Service began before the cancellation could take effect, so no cooldown
/// applies.
final class ServiceStartedFirst extends LeaveStage {
  const ServiceStartedFirst(super.ticket);
}

/// The Customer's own cancellation, confirmed.
final class LeftQueue extends LeaveStage {
  LeftQueue(super.ticket, {required DateTime cooldownUntil})
    : cooldownUntil = cooldownUntil.toUtc();

  /// When the Customer may join the same Queue again (R-10).
  final DateTime cooldownUntil;
}

/// A check found the Ticket still in the Queue.
final class StillInQueue extends LeaveSetback {
  const StillInQueue(super.ticket);
}

/// The server refused by name, so nothing changed.
final class LeaveRefused extends LeaveSetback {
  const LeaveRefused(super.ticket, this.failure);

  final Object failure;
}

/// The receipt for [ending] when no reply carried one, or null unless it is a
/// cancellation the venue did not make. The server counts the cooldown from the
/// instant it finalizes the Ticket.
LeftQueue? ownCancellation(TicketFinalization ending) {
  final (:ticket, :canceledByClosure) = ending;
  final finalizedAt = ticket.finalizedAt;
  return ticket.status == TicketStatus.canceled &&
          !canceledByClosure &&
          finalizedAt != null
      ? LeftQueue(ticket, cooldownUntil: finalizedAt.add(queueRejoinCooldown))
      : null;
}

/// What [status] becomes in light of the latest heard of its Ticket: how it
/// ended, or whether it is being [serving]. [canceledHere] says whether a
/// cancellation can be the one this app sent. Null once the Ticket's own state
/// says it all.
LeaveStatus? settleLeave(
  LeaveStatus status, {
  required TicketFinalization? ending,
  required bool serving,
  required bool canceledHere,
}) {
  final own = ending != null && canceledHere ? ownCancellation(ending) : null;
  return switch (status) {
    LeftQueue() => status,
    // Its reply is still to come, and carries the cooldown.
    Leaving() => serving ? ServiceStartedFirst(status.ticket) : status,
    LeaveUnconfirmed() =>
      ending != null
          ? own
          : serving
          ? ServiceStartedFirst(status.ticket)
          : status,
    ServiceStartedFirst() => ending != null ? null : status,
    LeaveSetback() =>
      ending != null
          ? own
          : serving
          ? null
          : status,
  };
}
