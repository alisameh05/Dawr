import { describe, expect, it } from "vitest";
import { HttpsError } from "firebase-functions/v2/https";
import {
  readAddWalkInInput,
  readTransitionQueueStatusInput,
  resolveQueueTransition,
} from "../../src/commands/queue-sessions/domain";
import type { QueueStatus, QueueTransitionAction } from "../../src/shared";

const VALID_REQUEST_ID = "550e8400-e29b-41d4-a716-446655440004";

function expectDawrError(fn: () => unknown, code: string, field?: string): void {
  try {
    fn();
  } catch (err) {
    expect(err).toBeInstanceOf(HttpsError);
    const httpsErr = err as HttpsError;
    expect(httpsErr.details).toEqual({
      errorCode: code,
      ...(field !== undefined ? { params: { field } } : {}),
    });
    return;
  }
  expect.unreachable(`Expected HttpsError(${code}) to be thrown.`);
}

describe("queue-sessions domain validation", () => {
  it("parses valid addWalkInTicket payload with trimmed optional label up to 40 chars", () => {
    const label40 = "K".repeat(40);
    expect(
      readAddWalkInInput({
        requestId: VALID_REQUEST_ID,
        orgId: "org_1",
        queueId: "que_1",
        walkInLabel: `  ${label40}  `,
      }),
    ).toEqual({
      requestId: VALID_REQUEST_ID,
      orgId: "org_1",
      queueId: "que_1",
      walkInLabel: label40,
    });
  });

  it("normalizes omitted, null, and whitespace-only walkInLabel to null", () => {
    const base = { requestId: VALID_REQUEST_ID, orgId: "org_1", queueId: "que_1" };
    expect(readAddWalkInInput(base).walkInLabel).toBeNull();
    expect(readAddWalkInInput({ ...base, walkInLabel: null }).walkInLabel).toBeNull();
    expect(readAddWalkInInput({ ...base, walkInLabel: "   " }).walkInLabel).toBeNull();
    expect(readAddWalkInInput({ ...base, walkInLabel: "" }).walkInLabel).toBeNull();
  });

  it("rejects walkInLabel over 40 chars, control chars, non-strings, bad requestId, and extra fields", () => {
    const base = { requestId: VALID_REQUEST_ID, orgId: "org_1", queueId: "que_1" };
    expectDawrError(
      () => readAddWalkInInput({ ...base, walkInLabel: "x".repeat(41) }),
      "invalid_input",
      "walkInLabel",
    );
    expectDawrError(
      () => readAddWalkInInput({ ...base, walkInLabel: "Karim\nNote" }),
      "invalid_input",
      "walkInLabel",
    );
    expectDawrError(
      () => readAddWalkInInput({ ...base, walkInLabel: 123 }),
      "invalid_input",
      "walkInLabel",
    );
    expectDawrError(
      () => readAddWalkInInput({ ...base, requestId: VALID_REQUEST_ID.toUpperCase() }),
      "invalid_input",
      "requestId",
    );
    expectDawrError(
      () => readAddWalkInInput({ ...base, requestId: "not-a-uuid" }),
      "invalid_input",
      "requestId",
    );
    expectDawrError(
      () => readAddWalkInInput({ ...base, extra: true }),
      "invalid_input",
      "data",
    );
  });

  it("validates transitionQueueStatus input and rejects unknown actions or fields", () => {
    expect(
      readTransitionQueueStatusInput({
        orgId: "org_1",
        queueId: "que_1",
        action: "closeDrain",
      }),
    ).toEqual({
      orgId: "org_1",
      queueId: "que_1",
      action: "closeDrain",
    });

    expectDawrError(
      () => readTransitionQueueStatusInput({ orgId: "org_1", queueId: "que_1", action: "reset" }),
      "invalid_input",
      "action",
    );
    expectDawrError(
      () => readTransitionQueueStatusInput({ orgId: "org_1", queueId: "que_1", action: "open", extra: 1 }),
      "invalid_input",
      "data",
    );
  });
});

describe("queue status transition table (DR-13)", () => {
  const allowed: Array<[QueueStatus, QueueTransitionAction, boolean, QueueStatus]> = [
    ["closed", "open", true, "open"],
    ["open", "pause", false, "paused"],
    ["paused", "resume", false, "open"],
    ["open", "closeDrain", true, "closed"],
    ["open", "closeDrain", false, "draining"],
    ["paused", "closeDrain", true, "closed"],
    ["paused", "closeDrain", false, "draining"],
    ["open", "closeCancel", false, "closed"],
    ["paused", "closeCancel", false, "closed"],
    ["draining", "closeCancel", false, "closed"],
  ];

  it.each(allowed)(
    "allows %s --(%s, empty=%s)--> %s",
    (current, action, isEmpty, expected) => {
      expect(resolveQueueTransition(current, action, isEmpty)).toBe(expected);
    },
  );

  const disallowed: Array<[QueueStatus, QueueTransitionAction]> = [
    ["open", "open"],
    ["paused", "open"],
    ["draining", "open"],
    ["paused", "pause"],
    ["draining", "pause"],
    ["closed", "pause"],
    ["open", "resume"],
    ["draining", "resume"],
    ["closed", "resume"],
    ["draining", "closeDrain"],
    ["closed", "closeDrain"],
    ["closed", "closeCancel"],
  ];

  it.each(disallowed)(
    "rejects illegal transition %s --(%s)--> invalid_queue_transition",
    (current, action) => {
      expectDawrError(
        () => resolveQueueTransition(current, action, true),
        "invalid_queue_transition",
      );
    },
  );
});
