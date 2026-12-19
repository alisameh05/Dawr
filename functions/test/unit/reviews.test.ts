import { randomUUID } from "node:crypto";
import type { Firestore } from "firebase-admin/firestore";
import { describe, expect, it } from "vitest";
import { executeSubmitReview } from "../../src/commands/reviews/service";
import { createStructuredLogger, type StructuredLogEntry } from "../../src/shared";

const run = `rv${randomUUID()}`;
const customerUid = `${run}-customer`;
const ticketId = `${run}-ticket`;
const now = () => new Date("2026-12-19T10:00:00Z");

function failingDb(error: Error) {
  const doc = () => ({}) as ReturnType<Firestore["doc"]>;
  return {
    doc,
    collection: () => ({ doc }) as ReturnType<Firestore["collection"]>,
    runTransaction: () => Promise.reject(error),
  };
}

describe("submitReview service", () => {
  it.each([
    null,
    [],
    4,
    "rv malformed payload",
  ])("rejects non-plain data before attempting storage (%j)", async (data) => {
    await expect(executeSubmitReview({
      db: failingDb(new Error("storage unavailable")),
      logger: createStructuredLogger({ sink: () => undefined }),
      now,
    }, customerUid, data)).rejects.toMatchObject({
      code: "invalid-argument",
      details: { errorCode: "invalid_input", params: { field: "data" } },
    });
  });

  it("rejects a non-integer rating before attempting storage", async () => {
    await expect(
      executeSubmitReview({
        db: failingDb(new Error("storage unavailable")),
        logger: createStructuredLogger(),
        now,
      }, customerUid, { ticketId, rating: 4.5 }),
    ).rejects.toMatchObject({
      code: "invalid-argument",
      details: { errorCode: "invalid_input", params: { field: "rating" } },
    });
  });

  it.each([
    { code: 10, grpc: "aborted", errorCode: "conflict_retry" },
    { code: "aborted", grpc: "aborted", errorCode: "conflict_retry" },
    { code: "ABORTED", grpc: "aborted", errorCode: "conflict_retry" },
    { code: 14, grpc: "unavailable", errorCode: "service_unavailable" },
    { code: "unavailable", grpc: "unavailable", errorCode: "service_unavailable" },
    { code: "UNAVAILABLE", grpc: "unavailable", errorCode: "service_unavailable" },
  ])("maps Firestore code $code to $errorCode without logging the error", async ({ code, grpc, errorCode }) => {
    const logs: StructuredLogEntry[] = [];
    const comment = "rv private feedback";
    const logger = createStructuredLogger({ sink: (entry) => logs.push(entry), now });
    await expect(executeSubmitReview({
      db: failingDb(Object.assign(new Error(`${customerUid} ${ticketId} ${comment}`), { code })),
      logger,
      now,
    }, customerUid, { ticketId, rating: 4, comment })).rejects.toMatchObject({
      code: grpc,
      details: { errorCode },
    });
    expect(logs).toEqual([]);
  });

  it("maps unexpected storage failures to internal_error and logs only fixed operation metadata", async () => {
    const logs: StructuredLogEntry[] = [];
    const comment = "rv private feedback";
    const logger = createStructuredLogger({ sink: (entry) => logs.push(entry), now });
    await expect(executeSubmitReview({
      db: failingDb(Object.assign(new Error(`${customerUid} ${ticketId} 4 ${comment}`), { code: 13 })),
      logger,
      now,
    }, customerUid, { ticketId, rating: 4, comment })).rejects.toMatchObject({
      code: "internal",
      details: { errorCode: "internal_error" },
    });
    expect(logs).toEqual([{
      severity: "ERROR",
      event: "callable_unexpected_failure",
      context: { operation: "submitReview", errorCode: "internal_error" },
      timestamp: "2026-12-19T10:00:00.000Z",
    }]);
  });
});
