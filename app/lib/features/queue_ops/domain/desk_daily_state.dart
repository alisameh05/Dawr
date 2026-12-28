import 'package:dawr/core/domain/cairo_time.dart';
import 'package:dawr/core/domain/ticket_models.dart';

/// Threshold after `servingStartedAt` when EV-02 auto-closes a Serving visit.
const autoCloseThreshold = Duration(hours: 4);

/// Coalesces bursts of live Ticket updates and reconnects into one API-29 read.
const dailyCountsDebounce = Duration(milliseconds: 200);

/// Why the active Ticket left the desk without an action on this device (#116).
enum TicketLeftDeskReason {
  graceExpiredMissed,
  markedMissedElsewhere,
  calledGone,
  autoClosedFourHourLimit,
  dailyReset,
  servingFinishedElsewhere,
}

/// One plain explanation for why a Ticket left the desk (or why the Queue reset).
final class TicketLeftDeskEvent {
  const TicketLeftDeskEvent({
    required this.eventKey,
    required this.reason,
    this.ticketNumber,
  });

  /// Stable key used to announce this event once.
  final String eventKey;
  final TicketLeftDeskReason reason;

  /// Affected Ticket identifier, or `null` for a Queue-level daily reset.
  final String? ticketNumber;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TicketLeftDeskEvent &&
          other.eventKey == eventKey &&
          other.reason == reason &&
          other.ticketNumber == ticketNumber;

  @override
  int get hashCode => Object.hash(eventKey, reason, ticketNumber);
}

/// Minimal state from the previous desk snapshot used to detect transitions.
final class DeskTicketSnapshot {
  const DeskTicketSnapshot({
    required this.queueStatus,
    required this.active,
    required this.waitingCount,
    required this.cairoDate,
    this.sessionId,
  });

  final QueueStatus queueStatus;
  final Ticket? active;
  final int waitingCount;

  /// Cairo date when this Queue was last observed open, paused or draining
  /// (or the current date once closed). Preserving the pre-midnight date while
  /// the same session awaits the EV-02 sweep ensures Row 4 (`dailyReset`) still
  /// fires when the close snapshot arrives after midnight.
  final String cairoDate;

  /// Active session ID when the snapshot was captured, or `null` when closed.
  final String? sessionId;
}

/// Returns the single Called or Serving Ticket in [tickets], if any.
Ticket? findActiveTicket(Iterable<Ticket> tickets) => tickets
    .where(
      (t) =>
          t.status == TicketStatus.called || t.status == TicketStatus.serving,
    )
    .firstOrNull;

/// Returns the later of [todayCairo] and the server's `queue.updatedAt` Cairo
/// date so a slightly slow phone clock still recognises the EV-02 midnight
/// reset (Row 4) and does not regress the stored date if a new session opens
/// on the next day before the phone catches up.
String effectiveQueueCairoDate({
  required QueueConfig queue,
  required String todayCairo,
}) {
  final updatedCairo = CairoTime.dateString(queue.updatedAt);
  return updatedCairo.compareTo(todayCairo) > 0 ? updatedCairo : todayCairo;
}

/// Classifies a transition from [previous] to the current snapshot using the
/// "left the desk" table in SPEC-3.3 (#116).
///
/// Returns `null` when nothing left the desk, when the same Ticket remains
/// active (e.g. Called -> Serving), or when this device initiated the change.
TicketLeftDeskEvent? detectTicketLeftDesk({
  required DeskTicketSnapshot previous,
  required QueueConfig queue,
  required List<Ticket> currentTickets,
  required String todayCairo,
  required DateTime now,
  required Set<String> locallyActedTicketIds,
}) {
  final effectiveCairo = effectiveQueueCairoDate(
    queue: queue,
    todayCairo: todayCairo,
  );
  final cairoDateChanged = effectiveCairo.compareTo(previous.cairoDate) > 0;
  final prevActive = previous.active;

  // Row 4: Queue is Closed and the Cairo date changed (daily reset, EV-02).
  // Checked before the 4-hour auto-close rule because midnight reset also
  // auto-closes any Serving Ticket.
  if (queue.status == QueueStatus.closed &&
      cairoDateChanged &&
      (previous.queueStatus != QueueStatus.closed ||
          prevActive != null ||
          previous.waitingCount > 0)) {
    return TicketLeftDeskEvent(
      eventKey: 'daily_reset:${queue.queueId}:$effectiveCairo',
      reason: TicketLeftDeskReason.dailyReset,
    );
  }

  if (prevActive == null) return null;

  final currentActive = findActiveTicket(currentTickets);
  if (currentActive?.ticketId == prevActive.ticketId) return null;
  if (locallyActedTicketIds.contains(prevActive.ticketId)) return null;

  final callStamp = prevActive.calledAt?.microsecondsSinceEpoch ?? 0;
  final serveStamp = prevActive.servingStartedAt?.microsecondsSinceEpoch ?? 0;

  return switch (prevActive.status) {
    // Row 1 & Row 2: Called Ticket moved to Missed (Grace expiry vs early Skip
    // on another device), or vanished from the line.
    TicketStatus.called => switch (currentTickets
        .where(
          (t) =>
              t.ticketId == prevActive.ticketId &&
              t.status == TicketStatus.missed,
        )
        .firstOrNull) {
      final missed? =>
        prevActive.graceExpiresAt == null ||
                !(missed.finalizedAt ?? now).isBefore(
                  prevActive.graceExpiresAt!,
                )
            ? TicketLeftDeskEvent(
                eventKey: 'missed:${prevActive.ticketId}:$callStamp',
                reason: TicketLeftDeskReason.graceExpiredMissed,
                ticketNumber: prevActive.ticketNumber,
              )
            : TicketLeftDeskEvent(
                eventKey: 'missed_early:${prevActive.ticketId}:$callStamp',
                reason: TicketLeftDeskReason.markedMissedElsewhere,
                ticketNumber: prevActive.ticketNumber,
              ),
      null => TicketLeftDeskEvent(
        eventKey: 'called_gone:${prevActive.ticketId}:$callStamp',
        reason: TicketLeftDeskReason.calledGone,
        ticketNumber: prevActive.ticketNumber,
      ),
    },
    // Row 3 & Row 5: Serving Ticket gone at/after 4 hours, or finished elsewhere.
    TicketStatus.serving =>
      prevActive.servingStartedAt != null &&
              !now.isBefore(
                prevActive.servingStartedAt!.add(autoCloseThreshold),
              )
          ? TicketLeftDeskEvent(
              eventKey: 'auto_closed:${prevActive.ticketId}:$serveStamp',
              reason: TicketLeftDeskReason.autoClosedFourHourLimit,
              ticketNumber: prevActive.ticketNumber,
            )
          : TicketLeftDeskEvent(
              eventKey: 'finished_elsewhere:${prevActive.ticketId}:$serveStamp',
              reason: TicketLeftDeskReason.servingFinishedElsewhere,
              ticketNumber: prevActive.ticketNumber,
            ),
    _ => null,
  };
}
