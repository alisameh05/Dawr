export interface ApproachingTurnQueuePositions {
  readonly waitingTicketIds: readonly string[];
  readonly hasActiveTicket: boolean;
}

export interface ApproachingTurnCrossing {
  readonly ticketId: string;
  readonly peopleAhead: number;
}

export interface ApproachingTurnCandidate {
  readonly ticketId: string;
  readonly queueId: string;
  readonly orgId: string;
  readonly customerUid: string;
  readonly ticketNumber: string;
  readonly peopleAhead: number;
}

/**
 * Returns Waiting Tickets that strictly crossed from `> alertThreshold` to
 * `<= alertThreshold` peopleAhead due to Queue movement (counting the active slot).
 */
export function findNewApproachingTurns(
  before: ApproachingTurnQueuePositions,
  after: ApproachingTurnQueuePositions,
  alertThreshold: number,
): ApproachingTurnCrossing[] {
  const candidates: ApproachingTurnCrossing[] = [];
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

/**
 * Checks whether a Ticket document is eligible to claim and receive EV-03 once (DR-16).
 */
export function isApproachingAlertEligible(ticket: {
  readonly status: unknown;
  readonly isWalkIn: unknown;
  readonly customerUid: unknown;
  readonly approachingAlertSent: unknown;
}): ticket is typeof ticket & { readonly customerUid: string } {
  return (
    ticket.status === "waiting" &&
    ticket.isWalkIn === false &&
    typeof ticket.customerUid === "string" &&
    ticket.customerUid.trim().length > 0 &&
    ticket.approachingAlertSent === false
  );
}
