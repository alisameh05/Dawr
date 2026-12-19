import type { Firestore } from "firebase-admin/firestore";
import { expect, it, vi } from "vitest";
import { executeCancelTicket } from "../../src/commands/ticket-cancellation/service";
import { createStructuredLogger } from "../../src/shared";

it.each([
  [null, "data"],
  [[], "data"],
  [{ ticketId: "   " }, "ticketId"],
  [{ ticketId: "tc/invalid" }, "ticketId"],
])("rejects malformed data %j before opening a transaction", async (data, field) => {
  const runTransaction = vi.fn();
  await expect(executeCancelTicket({
    db: { runTransaction } as unknown as Firestore,
    logger: createStructuredLogger(),
    onApproachingTurnEligible: vi.fn(),
  }, { uid: "tcUnusedCustomer", role: "customer" }, data)).rejects.toMatchObject({
    code: "invalid-argument",
    details: { errorCode: "invalid_input", params: { field } },
  });
  expect(runTransaction).not.toHaveBeenCalled();
});
