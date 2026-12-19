import { describe, expect, it } from "vitest";
import {
  createStructuredLogger,
  sanitizeLogContext,
  type StructuredLogEntry,
} from "../../src/shared/logger";

describe("SC-10 PII-free and secret-free structured logging", () => {
  it("retains only opaque IDs, errorCode, status, latency, and counts while omitting PII, secrets, tokens, and codes", () => {
    const sanitized = sanitizeLogContext({
      uid: "usr_01",
      orgId: "org_01",
      queueId: "que_01",
      ticketId: "tkt_01",
      sessionId: "ses_20261217_01",
      requestId: "550e8400-e29b-41d4-a716-446655440001",
      errorCode: "rate_limited",
      grpcCode: "resource-exhausted",
      httpStatus: 429,
      latencyMs: 42,
      count: 10,
      retryAfterSeconds: 58,
      // Forbidden PII, secrets, tokens, and codes:
      email: "nour@example.com",
      fcmToken: "fcm_secret_token_xyz",
      displayName: "Nour Hassan",
      displayLabel: "Ahmed - ID renewal",
      walkInLabel: "Ahmed",
      comment: "Great service!",
      fallbackCode: "K7M4P9",
      inviteCode: "W4K9R2NP",
      qrUrl: "https://dawr-prod.web.app/q/K7M4P9",
      authorization: "Bearer eyJhbGciOiJSUzI1NiJ9.payload.sig",
      "x-firebase-appcheck": "appcheck_tok_123",
      smtpPassword: "app-password-16ch",
      secret: "top-secret",
      nested: {
        email: "nested@example.com",
        token: "secret",
      },
    });

    expect(sanitized).toEqual({
      uid: "usr_01",
      orgId: "org_01",
      queueId: "que_01",
      ticketId: "tkt_01",
      sessionId: "ses_20261217_01",
      requestId: "550e8400-e29b-41d4-a716-446655440001",
      errorCode: "rate_limited",
      grpcCode: "resource-exhausted",
      httpStatus: 429,
      latencyMs: 42,
      count: 10,
      retryAfterSeconds: 58,
    });
  });

  it("scrubs emails, Bearer tokens, JWTs, and QR codes from log messages", () => {
    const entries: StructuredLogEntry[] = [];
    const logger = createStructuredLogger({
      component: "CommandAPI",
      sink: (entry) => entries.push(entry),
    });

    logger.error(
      "smtp_send_failed",
      {
        orgId: "org_1",
        email: "clerk@example.com",
        inviteCode: "W4K9R2NP",
        authorization: "Bearer my-secret-jwt",
      },
      "Failed for clerk@example.com with Bearer eyJhbGciOiJIUzI1NiJ9.aaa.bbb at https://dawr-prod.web.app/q/K7M4P9",
    );

    expect(entries).toHaveLength(1);
    const serialized = JSON.stringify(entries[0]);
    expect(serialized).not.toContain("clerk@example.com");
    expect(serialized).not.toContain("W4K9R2NP");
    expect(serialized).not.toContain("K7M4P9");
    expect(serialized).not.toContain("my-secret-jwt");
    expect(serialized).not.toContain("eyJhbGciOiJIUzI1NiJ9");
    expect(entries[0]?.context).toEqual({ orgId: "org_1" });
    expect(entries[0]?.severity).toBe("ERROR");
    expect(entries[0]?.component).toBe("CommandAPI");
  });
});
