import { randomInt, randomUUID } from "node:crypto";

/** R-06 excludes 0, O, 1, I and L, which are easy to misread on a printed sign. */
export const QUEUE_CODE_ALPHABET = "ABCDEFGHJKMNPQRSTUVWXYZ23456789" as const;
/** Unlike Queue codes, Staff invite codes allow L (DB-05, DB-06). */
export const INVITE_CODE_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789" as const;
export const QUEUE_CODE_LENGTH = 6 as const;
export const INVITE_CODE_LENGTH = 8 as const;

function generateCodeFromAlphabet(alphabet: string, length: number): string {
  let result = "";
  for (let i = 0; i < length; i++) {
    const index = randomInt(0, alphabet.length);
    result += alphabet.charAt(index);
  }
  return result;
}

/**
 * Generates a cryptographically random 6-character Queue fallback code from A-HJKMNP-Z2-9 (R-06, SC-11).
 */
export function generateQueueFallbackCode(): string {
  return generateCodeFromAlphabet(QUEUE_CODE_ALPHABET, QUEUE_CODE_LENGTH);
}

/**
 * Generates a cryptographically random 8-character Staff invite code from A-HJ-NP-Z2-9 (API.md, SC-11).
 */
export function generateInviteCode(): string {
  return generateCodeFromAlphabet(INVITE_CODE_ALPHABET, INVITE_CODE_LENGTH);
}

/**
 * Generates a lowercase UUID v4 call nonce for Auto-Skip Grace Timers (AD-02, SC-11).
 */
export function generateCallNonce(): string {
  return randomUUID().toLowerCase();
}

/**
 * Builds the canonical Hosting QR URL (`https://<host>/q/<fallbackCode>`).
 */
export function buildQueueQrUrl(hostOrOrigin: string, fallbackCode: string): string {
  const trimmedHost = hostOrOrigin.trim().replace(/\/+$/, "");
  const origin =
    trimmedHost.startsWith("http://") || trimmedHost.startsWith("https://")
      ? trimmedHost
      : `https://${trimmedHost}`;
  const normalizedCode = fallbackCode.trim().toUpperCase();
  return `${origin}/q/${normalizedCode}`;
}
