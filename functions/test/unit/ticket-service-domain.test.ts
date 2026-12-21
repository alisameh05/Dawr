import { randomUUID } from "node:crypto";
import { describe, expect, it } from "vitest";
import { HttpsError } from "firebase-functions/v2/https";
import {
  AUTO_SKIP_TASK_FUNCTION_PATH,
  readAdvanceTicketInput,
} from "../../src/commands/ticket-service/domain";

function expectInvalidInput(fn: () => unknown, field?: string) {
  let caught: unknown;
  try {
    fn();
  } catch (err) {
    caught = err;
  }
  expect(caught).toBeInstanceOf(HttpsError);
  const httpsErr = caught as HttpsError;
  expect(httpsErr.code).toBe("invalid-argument");
  expect(httpsErr.details).toEqual({
    errorCode: "invalid_input",
    ...(field !== undefined ? { params: { field } } : {}),
  });
}

describe("ticket-service domain validation (API-21 P0)", () => {
  it("pins the Cloud Tasks target path to europe-west3", () => {
    expect(AUTO_SKIP_TASK_FUNCTION_PATH).toBe(
      "locations/europe-west3/functions/autoSkipGraceTimer",
    );
  });

  it("parses valid callNext requests with required lowercase UUID v4 requestId", () => {
    const requestId = randomUUID().toLowerCase();
    expect(
      readAdvanceTicketInput({
        orgId: "org_123",
        queueId: "que_456",
        action: "callNext",
        requestId,
      }),
    ).toEqual({
      orgId: "org_123",
      queueId: "que_456",
      action: "callNext",
      requestId,
    });
  });

  it("rejects callNext without requestId, with uppercase UUID, or with ticketId", () => {
    const requestId = randomUUID().toLowerCase();
    expectInvalidInput(
      () =>
        readAdvanceTicketInput({
          orgId: "org_123",
          queueId: "que_456",
          action: "callNext",
        }),
      "requestId",
    );
    expectInvalidInput(
      () =>
        readAdvanceTicketInput({
          orgId: "org_123",
          queueId: "que_456",
          action: "callNext",
          requestId: requestId.toUpperCase(),
        }),
      "requestId",
    );
    expectInvalidInput(
      () =>
        readAdvanceTicketInput({
          orgId: "org_123",
          queueId: "que_456",
          action: "callNext",
          requestId,
          ticketId: "tkt_789",
        }),
      "ticketId",
    );
  });

  it.each(["startServing", "complete", "skip", "recall"] as const)(
    "parses valid %s requests with required ticketId and rejects missing ticketId or requestId",
    (action) => {
      expect(
        readAdvanceTicketInput({
          orgId: "org_123",
          queueId: "que_456",
          action,
          ticketId: "tkt_789",
        }),
      ).toEqual({
        orgId: "org_123",
        queueId: "que_456",
        action,
        ticketId: "tkt_789",
      });

      expectInvalidInput(
        () =>
          readAdvanceTicketInput({
            orgId: "org_123",
            queueId: "que_456",
            action,
          }),
        "ticketId",
      );

      expectInvalidInput(
        () =>
          readAdvanceTicketInput({
            orgId: "org_123",
            queueId: "que_456",
            action,
            ticketId: "tkt_789",
            requestId: randomUUID().toLowerCase(),
          }),
        "requestId",
      );
    },
  );

  it("rejects unknown actions and unknown fields", () => {
    expectInvalidInput(
      () =>
        readAdvanceTicketInput({
          orgId: "org_123",
          queueId: "que_456",
          action: "reopen",
          ticketId: "tkt_789",
        }),
      "action",
    );

    expectInvalidInput(
      () =>
        readAdvanceTicketInput({
          orgId: "org_123",
          queueId: "que_456",
          action: "callNext",
          requestId: randomUUID().toLowerCase(),
          extraField: true,
        }),
      "data",
    );
  });
});
