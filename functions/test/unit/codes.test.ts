import { describe, expect, it } from "vitest";
import {
  buildQueueQrUrl,
  generateCallNonce,
  generateInviteCode,
  generateQueueFallbackCode,
  INVITE_CODE_ALPHABET,
  INVITE_CODE_LENGTH,
  QUEUE_CODE_ALPHABET,
  QUEUE_CODE_LENGTH,
} from "../../src/shared/codes";

describe("SC-11 / R-06 CSPRNG code generation", () => {
  it("draws Queue codes from 31 characters excluding 0, O, 1, I and L", () => {
    expect(QUEUE_CODE_ALPHABET).toBe("ABCDEFGHJKMNPQRSTUVWXYZ23456789");
  });

  it("draws Staff invite codes from 32 characters excluding 0, O, 1 and I", () => {
    expect(INVITE_CODE_ALPHABET).toBe("ABCDEFGHJKLMNPQRSTUVWXYZ23456789");
  });

  it("generates 6-character Queue fallback codes from A-HJKMNP-Z2-9", () => {
    expect(QUEUE_CODE_LENGTH).toBe(6);
    const seen = new Set<string>();
    for (let i = 0; i < 100; i++) {
      const code = generateQueueFallbackCode();
      expect(code).toMatch(/^[A-HJKMNP-Z2-9]{6}$/);
      seen.add(code);
    }
    expect(seen.size).toBeGreaterThan(90);
  });

  it("generates 8-character Staff invite codes from A-HJ-NP-Z2-9", () => {
    expect(INVITE_CODE_LENGTH).toBe(8);
    const seen = new Set<string>();
    for (let i = 0; i < 100; i++) {
      const code = generateInviteCode();
      expect(code).toMatch(/^[A-HJ-NP-Z2-9]{8}$/);
      seen.add(code);
    }
    expect(seen.size).toBeGreaterThan(95);
  });

  it("generates lowercase UUID v4 call nonces and canonical QR URLs", () => {
    const nonce = generateCallNonce();
    expect(nonce).toMatch(
      /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/,
    );
    expect(buildQueueQrUrl("dawr-prod.web.app", "K7M4P9")).toBe(
      "https://dawr-prod.web.app/q/K7M4P9",
    );
    expect(buildQueueQrUrl("https://dawr-staging.web.app/", "k7m4p9")).toBe(
      "https://dawr-staging.web.app/q/K7M4P9",
    );
  });
});
