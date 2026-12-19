import { expect, it } from "vitest";
import { mapQueueCallableError } from "../../src/commands/queue-join/errors";
import { createDawrError, createStructuredLogger, type StructuredLogEntry } from "../../src/shared";

function captureLogs() {
  const entries: StructuredLogEntry[] = [];
  const logger = createStructuredLogger({
    sink: (entry) => entries.push(entry),
    now: () => new Date("2026-12-19T10:00:00Z"),
  });
  return { logger, entries };
}

it.each([
  [10, "aborted", "conflict_retry"],
  [14, "unavailable", "service_unavailable"],
] as const)("maps gRPC status %d to %s with Dawr error %s", (code, status, errorCode) => {
  const { logger, entries } = captureLogs();
  const error = Object.assign(new Error("qj synthetic Firestore failure"), { code });
  expect(mapQueueCallableError(error, "joinQueue", logger)).toMatchObject({
    code: status,
    details: { errorCode },
  });
  expect(entries).toEqual([]);
});

it("preserves an existing Callable error with its details", () => {
  const { logger, entries } = captureLogs();
  const error = createDawrError("rate_limited", { params: { retryAfterSeconds: 15 } });
  expect(mapQueueCallableError(error, "lookupQueue", logger)).toBe(error);
  expect(entries).toEqual([]);
});

it("maps an unexpected failure to internal_error and emits exactly one PII-free log", () => {
  const { logger, entries } = captureLogs();
  const error = new Error("qj Synthetic Customer at qj-synthetic@example.test tried /q/K7M4P9");
  const mapped = mapQueueCallableError(error, "lookupQueue", logger);
  expect(mapped).toMatchObject({ code: "internal", details: { errorCode: "internal_error" } });
  expect(mapped.message).not.toContain("qj Synthetic Customer");
  expect(entries).toEqual([{
    severity: "ERROR",
    event: "callable_unexpected_failure",
    context: { operation: "lookupQueue", errorCode: "internal_error" },
    timestamp: "2026-12-19T10:00:00.000Z",
  }]);
});
