import 'dart:math' as math;

import 'package:dawr/core/domain/ticket_models.dart';

final class TicketEstimate {
  const TicketEstimate(
    this.minutes, {
    required this.paused,
    this.waitingAhead = 0,
    this.deskBusy = false,
  });

  final int? minutes;
  final bool paused;

  /// Waiting Tickets before this one.
  final int waitingAhead;

  /// Whether someone is being called or served.
  final bool deskBusy;

  int get ahead => waitingAhead + (deskBusy ? 1 : 0);
  int get position => ahead + 1;
  bool get nextUp => !paused && ahead == 0;
}

/// A missing ID can mean that the two snapshots arrived out of order.
TicketEstimate? waitingEstimate({
  required String ticketId,
  required List<String> waitingTicketIds,
  required bool hasActiveTicket,
  required num effectiveAvgServiceMinutes,
  required bool paused,
}) {
  final index = waitingTicketIds.indexOf(ticketId);
  if (index < 0) return null;
  return _estimate(
    waitingAhead: index,
    deskBusy: hasActiveTicket,
    effectiveAvgServiceMinutes: effectiveAvgServiceMinutes,
    paused: paused,
  );
}

/// The wait for someone joining now, behind everyone already waiting.
TicketEstimate previewEstimate(QueuePreview preview) => _estimate(
  waitingAhead: preview.waitingCount,
  deskBusy: preview.hasActiveTicket,
  effectiveAvgServiceMinutes: preview.effectiveAvgServiceMinutes,
  paused: preview.status == QueueStatus.paused,
);

/// The one rounding of R-16, so a preview and the Ticket cannot disagree.
TicketEstimate _estimate({
  required int waitingAhead,
  required bool deskBusy,
  required num effectiveAvgServiceMinutes,
  required bool paused,
}) {
  final ahead = waitingAhead + (deskBusy ? 1 : 0);
  return TicketEstimate(
    paused || ahead == 0
        ? null
        : math.max(1, (ahead * effectiveAvgServiceMinutes).ceil()),
    paused: paused,
    waitingAhead: waitingAhead,
    deskBusy: deskBusy,
  );
}

TicketEstimate? ticketEstimate(
  Ticket ticket,
  PublicQueueProjection projection,
) {
  if (ticket.queueId != projection.queueId ||
      ticket.sessionId != projection.sessionId) {
    return null;
  }
  final paused = projection.status == QueueStatus.paused;
  if (ticket.status == TicketStatus.called) {
    return TicketEstimate(null, paused: paused);
  }
  if (ticket.status != TicketStatus.waiting) return null;
  return waitingEstimate(
    ticketId: ticket.ticketId,
    waitingTicketIds: projection.waitingTicketIds,
    hasActiveTicket: projection.activeTicketStatus != null,
    effectiveAvgServiceMinutes: projection.effectiveAvgServiceMinutes,
    paused: paused,
  );
}
