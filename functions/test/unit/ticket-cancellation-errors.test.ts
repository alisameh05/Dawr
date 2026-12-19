import type { Firestore } from "firebase-admin/firestore";
import { expect, it, vi } from "vitest";
import { mapCancelTicketError } from "../../src/commands/ticket-cancellation/errors";
import { executeCancelTicket } from "../../src/commands/ticket-cancellation/service";
import { createDawrError, createStructuredLogger, type StructuredLogEntry } from "../../src/shared";

function recordingLogger() {
  const entries: StructuredLogEntry[] = [];
  return { entries, logger: createStructuredLogger({ sink: (entry) => entries.push(entry) }) };
}

it.each([
  [10, "aborted", "conflict_retry"],
  ["aborted", "aborted", "conflict_retry"],
  [14, "unavailable", "service_unavailable"],
  ["unavailable", "unavailable", "service_unavailable"],
])("maps Firestore code %s to %s with its Dawr error code and no log", (code, grpcCode, errorCode) => {
  const { entries, logger } = recordingLogger();
  expect(() => mapCancelTicketError({ code }, logger)).toThrow(expect.objectContaining({
    code: grpcCode,
    details: { errorCode },
  }));
  expect(entries).toEqual([]);
});

it("preserves a domain error and its parameters without logging it", () => {
  const { entries, logger } = recordingLogger();
  const inputError = createDawrError("invalid_input", { params: { field: "ticketId" } });
  expect(() => mapCancelTicketError(inputError, logger)).toThrow(inputError);
  expect(entries).toEqual([]);
});

it("maps an unexpected Firestore error to internal_error and logs only operation and errorCode once", () => {
  const { entries, logger } = recordingLogger();
  const error = Object.assign(new Error("tc synthetic exception contains private fields"), { code: 13 });
  expect(() => mapCancelTicketError(error, logger)).toThrow(expect.objectContaining({
    code: "internal",
    details: { errorCode: "internal_error" },
  }));
  expect(entries).toHaveLength(1);
  expect(entries[0]).toMatchObject({
    event: "callable_unexpected_failure",
    severity: "ERROR",
    context: { operation: "cancelTicket", errorCode: "internal_error" },
  });
  expect(entries[0]?.context).toEqual({ operation: "cancelTicket", errorCode: "internal_error" });
  expect(entries[0]).not.toHaveProperty("message");
});

it.each([
  [null, "data"],
  [[], "data"],
  [new Date(), "data"],
  [Object.create({ ticketId: "tcInheritedTicket" }) as unknown, "data"],
  [{ ticketId: "   " }, "ticketId"],
  [{ ticketId: "tc/invalid" }, "ticketId"],
])("rejects malformed data %j before opening a transaction", async (data, field) => {
  const runTransaction = vi.fn();
  const { logger } = recordingLogger();
  await expect(executeCancelTicket({
    db: { runTransaction } as unknown as Firestore,
    logger,
    onApproachingTurnEligible: vi.fn(),
  }, { uid: "tcUnusedCustomer", role: "customer" }, data)).rejects.toMatchObject({
    code: "invalid-argument",
    details: { errorCode: "invalid_input", params: { field } },
  });
  expect(runTransaction).not.toHaveBeenCalled();
});
