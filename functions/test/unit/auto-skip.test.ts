import { describe, expect, it } from "vitest";
import {
  AUTO_SKIP_DISPATCH_DEADLINE_SECONDS,
  AUTO_SKIP_QUEUE_NAME,
  AUTO_SKIP_WORKER_OPTIONS,
  autoSkipGraceTimer,
  parseAutoSkipPayload,
} from "../../src/timers";

const VALID_PAYLOAD = {
  orgId: "org_11223344556677889900",
  queueId: "que_aa11bb22cc33dd44ee55",
  ticketId: "tkt_9012a3b4c5d6e7f8g9h0",
  callNonce: "7f3c9b10-4e2a-4c8d-9b1f-2a3b4c5d6e7f",
  graceExpiresAt: "2026-12-17T09:45:00Z",
};

describe("EV-01 autoSkipGraceTimer configuration (SC-07, AD-02, TR-04)", () => {
  it("configures Gen 2 worker in europe-west3 as dawr-worker-sa with restricted ingress and 5 total attempts", () => {
    expect(AUTO_SKIP_QUEUE_NAME).toBe("autoSkipGraceTimer");
    expect(AUTO_SKIP_DISPATCH_DEADLINE_SECONDS).toBe(60);

    expect(AUTO_SKIP_WORKER_OPTIONS).toMatchObject({
      region: "europe-west3",
      serviceAccount: "dawr-worker-sa@",
      maxInstances: 2,
      timeoutSeconds: 60,
      invoker: "private",
      retryConfig: {
        maxAttempts: 5,
        minBackoffSeconds: 5,
        maxBackoffSeconds: 30,
        maxDoublings: 2,
      },
    });

    const endpoint = (autoSkipGraceTimer as unknown as {
      __endpoint: {
        platform?: string;
        region?: string[];
        serviceAccountEmail?: string;
        maxInstances?: number;
        timeoutSeconds?: number;
        taskQueueTrigger?: {
          invoker?: string[];
          retryConfig?: {
            maxAttempts?: number;
            minBackoffSeconds?: number;
            maxBackoffSeconds?: number;
            maxDoublings?: number;
          };
        };
      };
    }).__endpoint;

    expect(endpoint.platform).toBe("gcfv2");
    expect(endpoint.region).toEqual(["europe-west3"]);
    expect(endpoint.serviceAccountEmail).toBe("dawr-worker-sa@");
    expect(endpoint.maxInstances).toBe(2);
    expect(endpoint.timeoutSeconds).toBe(60);
    expect(endpoint.taskQueueTrigger?.invoker).toEqual(["private"]);
    expect(endpoint.taskQueueTrigger?.invoker).not.toContain("public");
    expect(endpoint.taskQueueTrigger?.invoker).not.toContain("allUsers");
    expect(endpoint.taskQueueTrigger?.retryConfig).toMatchObject({
      maxAttempts: 5,
      minBackoffSeconds: 5,
      maxBackoffSeconds: 30,
      maxDoublings: 2,
    });
  });
});

describe("parseAutoSkipPayload", () => {
  it("accepts a valid EV-01 payload and parses graceExpiresAtDate", () => {
    const parsed = parseAutoSkipPayload(VALID_PAYLOAD);
    expect(parsed).toEqual({
      orgId: VALID_PAYLOAD.orgId,
      queueId: VALID_PAYLOAD.queueId,
      ticketId: VALID_PAYLOAD.ticketId,
      callNonce: VALID_PAYLOAD.callNonce,
      graceExpiresAt: VALID_PAYLOAD.graceExpiresAt,
      graceExpiresAtDate: new Date("2026-12-17T09:45:00Z"),
    });
  });

  it("rejects non-object payloads", () => {
    for (const bad of [null, [], "bad"]) {
      let caught: unknown;
      try {
        parseAutoSkipPayload(bad);
      } catch (err) {
        caught = err;
      }
      expect(caught).toMatchObject({
        code: "invalid-argument",
        details: { errorCode: "invalid_input" },
      });
    }
  });

  it("rejects missing or malformed orgId, queueId, ticketId", () => {
    expect(() => parseAutoSkipPayload({ ...VALID_PAYLOAD, orgId: "" })).toThrow();
    expect(() => parseAutoSkipPayload({ ...VALID_PAYLOAD, queueId: "a/b" })).toThrow();
    expect(() => parseAutoSkipPayload({ ...VALID_PAYLOAD, ticketId: 123 })).toThrow();
  });

  it("rejects non-UUIDv4 or uppercase callNonce", () => {
    expect(() =>
      parseAutoSkipPayload({ ...VALID_PAYLOAD, callNonce: "not-a-uuid" }),
    ).toThrow();
    expect(() =>
      parseAutoSkipPayload({
        ...VALID_PAYLOAD,
        callNonce: VALID_PAYLOAD.callNonce.toUpperCase(),
      }),
    ).toThrow();
    expect(() =>
      parseAutoSkipPayload({
        ...VALID_PAYLOAD,
        callNonce: "7f3c9b10-4e2a-1c8d-9b1f-2a3b4c5d6e7f",
      }),
    ).toThrow();
  });

  it("rejects non-UTC, offset, or impossible graceExpiresAt timestamps", () => {
    expect(() =>
      parseAutoSkipPayload({ ...VALID_PAYLOAD, graceExpiresAt: "2026-12-17T09:45:00+02:00" }),
    ).toThrow();
    expect(() =>
      parseAutoSkipPayload({ ...VALID_PAYLOAD, graceExpiresAt: "2026-12-17 09:45:00" }),
    ).toThrow();
    expect(() =>
      parseAutoSkipPayload({ ...VALID_PAYLOAD, graceExpiresAt: "2026-02-30T09:45:00Z" }),
    ).toThrow();
    expect(() =>
      parseAutoSkipPayload({ ...VALID_PAYLOAD, graceExpiresAt: "" }),
    ).toThrow();
  });
});
