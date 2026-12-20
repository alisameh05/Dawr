import 'dart:math' as math;

import 'package:dawr/core/domain/ticket_models.dart';

final class TicketEstimate {
  const TicketEstimate(this.ahead, this.minutes, {required this.paused});

  final int ahead;
  final int? minutes;
  final bool paused;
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
  final ahead = index + (hasActiveTicket ? 1 : 0);
  return TicketEstimate(
    ahead,
    paused || ahead == 0
        ? null
        : math.max(1, (ahead * effectiveAvgServiceMinutes).ceil()),
    paused: paused,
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
    return TicketEstimate(0, null, paused: paused);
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
