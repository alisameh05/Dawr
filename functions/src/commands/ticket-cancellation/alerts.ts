interface QueuePositions {
  readonly waitingTicketIds: readonly string[];
  readonly hasActiveTicket: boolean;
}

interface ApproachingTurn {
  readonly ticketId: string;
  readonly peopleAhead: number;
}

export function findNewApproachingTurns(
  before: QueuePositions,
  after: QueuePositions,
  alertThreshold: number,
): ApproachingTurn[] {
  const candidates: ApproachingTurn[] = [];
  const beforeOffset = Number(before.hasActiveTicket);
  const afterOffset = Number(after.hasActiveTicket);

  for (const [index, ticketId] of after.waitingTicketIds.entries()) {
    const peopleAhead = index + afterOffset;
    if (peopleAhead > alertThreshold) {
      break;
    }
    const oldIndex = before.waitingTicketIds.indexOf(ticketId);
    if (oldIndex >= 0 && oldIndex + beforeOffset > alertThreshold) {
      candidates.push({ ticketId, peopleAhead });
    }
  }
  return candidates;
}

export function isApproachingAlertEligible(ticket: {
  readonly status: unknown;
  readonly isWalkIn: unknown;
  readonly customerUid: unknown;
  readonly approachingAlertSent: unknown;
}): ticket is typeof ticket & { readonly customerUid: string } {
  return ticket.status === "waiting"
    && ticket.isWalkIn === false
    && typeof ticket.customerUid === "string"
    && ticket.approachingAlertSent === false;
}
