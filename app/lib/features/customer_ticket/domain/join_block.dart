import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/core/domain/ticket_models.dart';

/// Why a Customer cannot join a Queue now, as a preview or a refused join says
/// (PRD R-08). Sealed, so a new reason cannot be left out of the screen.
sealed class JoinBlock {
  const JoinBlock();
}

/// A block that is told beside the Queue it is about. The others have screens
/// of their own.
sealed class QueueBlock extends JoinBlock {
  const QueueBlock();
}

final class AlreadyInQueue extends QueueBlock {
  const AlreadyInQueue(this.ticketId);

  /// Null when the reply did not name the Ticket.
  final String? ticketId;
}

/// Paused, Draining or Closed.
final class QueueNotOpen extends QueueBlock {
  const QueueNotOpen(this.status);

  final QueueStatus status;
}

final class QueueFull extends QueueBlock {
  const QueueFull();
}

/// The three-Ticket limit. Only the server decides it.
final class TicketLimitReached extends QueueBlock {
  const TicketLimitReached();
}

final class RejoinCooldown extends JoinBlock {
  const RejoinCooldown(this.wait);

  final Duration wait;
}

/// The code is unknown or has been revoked.
final class CodeNotRecognized extends JoinBlock {
  const CodeNotRecognized();
}

/// What a preview already shows will stop a join, or null to let the server
/// decide. An existing Ticket comes first: the Queue's state no longer matters
/// to someone who is in it.
JoinBlock? blockFromPreview(QueuePreview preview) {
  if (preview.existingTicketId case final ticketId?) {
    return AlreadyInQueue(ticketId);
  }
  if (preview.status != QueueStatus.open) return QueueNotOpen(preview.status);
  final cap = preview.capacityCap;
  return cap != null && preview.countedSessionTickets >= cap
      ? const QueueFull()
      : null;
}

final _ticketId = RegExp(r'^[^\s/]{1,128}$');

/// The block a refused join names, or null for a failure that only says to try
/// again. `queue_closed` covers Draining too, and reads as Closed here.
JoinBlock? blockFromFailure(ApiFailure failure) =>
    switch ((failure.errorCode, failure.params)) {
      ('already_in_queue', {'existingTicketId': final String ticketId})
          when _ticketId.hasMatch(ticketId) =>
        AlreadyInQueue(ticketId),
      ('already_in_queue', _) => const AlreadyInQueue(null),
      ('queue_paused', _) => const QueueNotOpen(QueueStatus.paused),
      ('queue_closed', _) => const QueueNotOpen(QueueStatus.closed),
      ('queue_capacity_reached', _) => const QueueFull(),
      ('active_ticket_limit_reached', _) => const TicketLimitReached(),
      ('rejoin_cooldown_active', {'retryAfterSeconds': final int seconds})
          when seconds > 0 =>
        RejoinCooldown(Duration(seconds: seconds)),
      ('queue_code_invalid', _) => const CodeNotRecognized(),
      _ => null,
    };
