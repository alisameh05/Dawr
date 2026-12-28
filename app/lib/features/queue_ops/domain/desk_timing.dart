import 'package:dawr/core/domain/command_outcome.dart';
import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/core/domain/ticket_models.dart';

/// Threshold after `servingStartedAt` when the R-13 reminder banner appears.
const stuckServingReminderThreshold = Duration(minutes: 30);

/// Error codes indicating the command was rejected because live Queue or
/// Ticket state changed before it ran; nothing was applied.
const deskStateConflictCodes = {
  'invalid_ticket_state',
  'active_slot_occupied',
  'invalid_queue_transition',
  'queue_empty',
  'recall_session_closed',
};

/// Which primary action the desk dock offers for the current state table row.
enum DeskPrimaryActionKind { startSession, callNext, startServing, complete }

/// Why issuing a walk-in is currently blocked, or `null` when allowed.
enum WalkInBlockReason { paused, draining, closed, full }

/// Resolves why issuing a walk-in is blocked for the live Queue state.
WalkInBlockReason? resolveWalkInBlockReason({
  required QueueStatus status,
  required int countedSessionTickets,
  required int? capacityCap,
}) => switch (status) {
  QueueStatus.paused => WalkInBlockReason.paused,
  QueueStatus.draining => WalkInBlockReason.draining,
  QueueStatus.closed => WalkInBlockReason.closed,
  QueueStatus.open =>
    capacityCap != null && countedSessionTickets >= capacityCap
        ? WalkInBlockReason.full
        : null,
};

/// Remaining Grace Time for a Called [ticket] at [now], clamped at zero.
///
/// Returns `null` when the Ticket is not Called or has no `graceExpiresAt`.
Duration? graceRemaining(Ticket ticket, DateTime now) {
  final expiresAt = ticket.graceExpiresAt;
  if (ticket.status != TicketStatus.called || expiresAt == null) return null;
  final remaining = expiresAt.difference(now);
  return remaining.isNegative ? Duration.zero : remaining;
}

/// Whether a Called [ticket]'s Grace Time has reached zero at [now].
///
/// Zero alone never marks the Ticket Missed on device; only a snapshot does.
bool isGraceExpired(Ticket ticket, DateTime now) {
  final remaining = graceRemaining(ticket, now);
  return remaining != null && remaining == Duration.zero;
}

/// Clamped fraction `[0.0, 1.0]` of the [window] remaining for a Called ticket.
double graceFraction(Ticket ticket, DateTime now, Duration window) {
  final remaining = graceRemaining(ticket, now);
  if (remaining == null || window.inMicroseconds <= 0) return 0;
  return (remaining.inMicroseconds / window.inMicroseconds).clamp(0.0, 1.0);
}

/// Elapsed service duration for a Serving [ticket] at [now], clamped at zero.
///
/// Returns `null` when the Ticket is not Serving or lacks `servingStartedAt`.
Duration? servingElapsed(Ticket ticket, DateTime now) {
  final startedAt = ticket.servingStartedAt;
  if (ticket.status != TicketStatus.serving || startedAt == null) return null;
  final elapsed = now.difference(startedAt);
  return elapsed.isNegative ? Duration.zero : elapsed;
}

/// Whether the R-13 non-blocking reminder banner should appear at [now].
///
/// Triggers at exactly 30 minutes after `servingStartedAt`.
bool isServingReminderDue(Ticket ticket, DateTime now) {
  final elapsed = servingElapsed(ticket, now);
  return elapsed != null && elapsed >= stuckServingReminderThreshold;
}

/// Whether [failure] rejected the command because Queue or Ticket state changed.
bool isDeskStateConflict(Object failure) =>
    failure is ApiFailure && deskStateConflictCodes.contains(failure.errorCode);

/// Whether a failed idempotent command (`callNext` or `addWalkInTicket`)
/// should preserve its `requestId` for retry.
///
/// Covers unconfirmed outcomes (API-19/API-21 idempotent replay) and
/// `conflict_retry` (Firestore transaction contention where retrying with the
/// same ID is safe).
bool shouldReuseRequestId(Object failure) =>
    isUnconfirmed(failure) ||
    (failure is ApiFailure && failure.errorCode == 'conflict_retry');

/// Resolves the dock's single primary action from the desk state table in #116.
({DeskPrimaryActionKind kind, bool enabled}) resolveDeskPrimaryAction(
  QueueStatus status,
  Ticket? active,
  bool hasWaiting,
) {
  if (status == QueueStatus.closed) {
    return (kind: DeskPrimaryActionKind.startSession, enabled: true);
  }
  if (active?.status == TicketStatus.serving) {
    return (kind: DeskPrimaryActionKind.complete, enabled: true);
  }
  if (active?.status == TicketStatus.called) {
    return (kind: DeskPrimaryActionKind.startServing, enabled: true);
  }
  return (kind: DeskPrimaryActionKind.callNext, enabled: hasWaiting);
}
