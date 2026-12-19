import { describe, expect, it } from "vitest";
import { findNewApproachingTurns, isApproachingAlertEligible } from "../../src/commands/ticket-cancellation/alerts";

describe("cancellation EV-03 eligibility", () => {
  it("selects only strict threshold crossings after a Waiting departure", () => {
    expect(findNewApproachingTurns(
      { waitingTicketIds: ["tcFirst", "tcLeaving", "tcAlreadyNear", "tcCrossing", "tcStillFar"], hasActiveTicket: false },
      { waitingTicketIds: ["tcFirst", "tcAlreadyNear", "tcCrossing", "tcStillFar"], hasActiveTicket: false },
      2,
    )).toEqual([{ ticketId: "tcCrossing", peopleAhead: 2 }]);
  });

  it("counts a Called slot before its departure", () => {
    const waitingTicketIds = ["tcFirst", "tcSecond", "tcThird", "tcFourth"];
    expect(findNewApproachingTurns(
      { waitingTicketIds, hasActiveTicket: true },
      { waitingTicketIds, hasActiveTicket: false },
      2,
    )).toEqual([{ ticketId: "tcThird", peopleAhead: 2 }]);
  });

  it("selects nothing when the departure leaves all remaining positions unchanged", () => {
    expect(findNewApproachingTurns(
      { waitingTicketIds: ["tcFirst", "tcSecond", "tcLeaving"], hasActiveTicket: true },
      { waitingTicketIds: ["tcFirst", "tcSecond"], hasActiveTicket: true },
      2,
    )).toEqual([]);
  });

  it("requires an unsent, owned, non-Walk-in Waiting Ticket", () => {
    const eligible = { status: "waiting", customerUid: "tcCustomer", isWalkIn: false, approachingAlertSent: false };
    expect(isApproachingAlertEligible(eligible)).toBe(true);
    expect(isApproachingAlertEligible({ ...eligible, approachingAlertSent: true })).toBe(false);
    expect(isApproachingAlertEligible({ ...eligible, customerUid: null })).toBe(false);
    expect(isApproachingAlertEligible({ ...eligible, status: "called" })).toBe(false);
    expect(isApproachingAlertEligible({ ...eligible, isWalkIn: true })).toBe(false);
  });
});
