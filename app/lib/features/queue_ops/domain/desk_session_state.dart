import 'dart:convert';

import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:dawr/core/domain/ticket_models.dart';

/// Rows of the closing table in SPEC-3.3 (#116).
enum CloseSheetMode {
  /// Nobody is in line: offer Close now (`closeDrain`, closes immediately).
  empty,

  /// Only Waiting or Called Tickets exist: offer Finish remaining or Cancel remaining.
  waitingOrCalled,

  /// A Ticket is currently Serving: offer Finish remaining; Cancel remaining blocked.
  serving,

  /// Already Draining: offer Cancel remaining only (still blocked while Serving).
  draining,
}

/// Resolves which row of the closing table applies for the live Queue state.
CloseSheetMode resolveCloseSheetMode({
  required QueueStatus queueStatus,
  required Ticket? active,
  required List<Ticket> waiting,
}) {
  if (queueStatus == QueueStatus.draining) {
    return CloseSheetMode.draining;
  }
  if (active?.status == TicketStatus.serving) {
    return CloseSheetMode.serving;
  }
  if (waiting.isNotEmpty || active?.status == TicketStatus.called) {
    return CloseSheetMode.waitingOrCalled;
  }
  return CloseSheetMode.empty;
}

/// Tickets that `closeCancel` will cancel: active Called Ticket first,
/// followed by Waiting Tickets in `sequenceNumber` order.
List<Ticket> affectedTicketsForCancel(Iterable<Ticket> tickets) {
  final called = <Ticket>[];
  final waiting = <Ticket>[];
  for (final ticket in tickets) {
    if (ticket.status == TicketStatus.called) {
      called.add(ticket);
    } else if (ticket.status == TicketStatus.waiting) {
      waiting.add(ticket);
    }
  }
  called.sort((a, b) => a.sequenceNumber.compareTo(b.sequenceNumber));
  waiting.sort((a, b) => a.sequenceNumber.compareTo(b.sequenceNumber));
  return List<Ticket>.unmodifiable([...called, ...waiting]);
}

/// Stable signature of the affected line shown in the Cancel remaining
/// confirmation sheet. Any change (join, leave, call, recall, miss, cancel,
/// walk-in label change) produces a different signature.
String cancelLineSignature(Iterable<Ticket> affected) => jsonEncode([
  for (final ticket in affected)
    [
      ticket.ticketId,
      ticket.ticketNumber,
      ticket.status.wireValue,
      ticket.isWalkIn,
      ticket.displayLabel ?? '',
    ],
]);

/// Total number of people still in line (active Ticket + Waiting Tickets).
int remainingInLineCount(Ticket? active, Iterable<Ticket> waiting) =>
    waiting.length + (active != null ? 1 : 0);

/// Error codes indicating a session transition was rejected because the live
/// Queue state changed before it ran; nothing was applied.
const sessionStateConflictCodes = {
  'invalid_queue_transition',
  'serving_ticket_active',
};

/// Whether [status] allows attempting [action] per API-20.
bool queueStatusAllowsAction(
  QueueStatus status,
  QueueTransitionAction action,
) => switch (action) {
  QueueTransitionAction.open => status == QueueStatus.closed,
  QueueTransitionAction.pause => status == QueueStatus.open,
  QueueTransitionAction.resume => status == QueueStatus.paused,
  QueueTransitionAction.closeDrain =>
    status == QueueStatus.open || status == QueueStatus.paused,
  QueueTransitionAction.closeCancel =>
    status == QueueStatus.open ||
        status == QueueStatus.paused ||
        status == QueueStatus.draining,
};

/// Whether [failure] rejected a session command because the Queue state changed.
bool isSessionStateConflict(Object failure) =>
    failure is ApiFailure &&
    sessionStateConflictCodes.contains(failure.errorCode);
