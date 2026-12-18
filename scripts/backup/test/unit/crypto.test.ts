import { describe, expect, it } from "vitest";
import {
  ENVELOPE_ALGORITHM,
  ENVELOPE_VERSION,
  MIN_PASSPHRASE_LENGTH,
  decryptSnapshotJson,
  encryptSnapshotBytes,
  encryptSnapshotJson,
} from "../../src/crypto";
import type { SnapshotPayload } from "../../src/collections";

const VALID_PASSPHRASE = "correct-horse-battery-staple-24plus-chars!";

function buildSampleSnapshot(): SnapshotPayload {
  return {
    schemaVersion: 1,
    environment: "emulator",
    projectId: "demo-dawr-backup",
    exportedAt: "2026-12-18T10:00:00.000Z",
    collections: {
      users: [
        {
          id: "usr_01",
          data: {
            uid: "usr_01",
            displayName: "Nour Hassan",
            createdAt: {
              $dawrType: "timestamp",
              seconds: 1766052000,
              nanoseconds: 123456789,
            },
          },
        },
      ],
      userPrivate: [],
      organizations: [],
      staffMembers: [],
      staffInvites: [],
      inviteCodes: [],
      queues: [],
      queueCodes: [],
      publicQueueProjections: [],
      tickets: [],
      rejoinCooldowns: [],
      dailyQueueStats: [],
      reviews: [],
      rateLimits: [],
      idempotencyKeys: [],
    },
  };
}

describe("Encrypted snapshot envelope (scrypt + AES-256-GCM)", () => {
  it("encrypts with version 1, algorithm identifier, 32-byte salt, 12-byte IV, 16-byte tag, and decrypts losslessly", () => {
    const snapshot = buildSampleSnapshot();
    const envelope = encryptSnapshotJson(snapshot, VALID_PASSPHRASE);

    expect(envelope.version).toBe(1);
    expect(ENVELOPE_VERSION).toBe(1);
    expect(envelope.alg).toBe("scrypt-aes-256-gcm");
    expect(ENVELOPE_ALGORITHM).toBe("scrypt-aes-256-gcm");

    expect(Buffer.from(envelope.salt, "base64").length).toBe(32);
    expect(Buffer.from(envelope.iv, "base64").length).toBe(12);
    expect(Buffer.from(envelope.tag, "base64").length).toBe(16);
    expect(Buffer.from(envelope.ciphertext, "base64").length).toBeGreaterThan(0);

    const serializedEnvelope = JSON.stringify(envelope);
    expect(serializedEnvelope).not.toContain("Nour Hassan");
    expect(serializedEnvelope).not.toContain(VALID_PASSPHRASE);

    const decrypted = decryptSnapshotJson(envelope, VALID_PASSPHRASE);
    expect(decrypted).toEqual(snapshot);
  });

  it("produces distinct salt, IV, and ciphertext when encrypting identical snapshots twice", () => {
    const snapshot = buildSampleSnapshot();
    const first = encryptSnapshotJson(snapshot, VALID_PASSPHRASE);
    const second = encryptSnapshotJson(snapshot, VALID_PASSPHRASE);

    expect(first.salt).not.toBe(second.salt);
    expect(first.iv).not.toBe(second.iv);
    expect(first.ciphertext).not.toBe(second.ciphertext);

    expect(decryptSnapshotJson(first, VALID_PASSPHRASE)).toEqual(snapshot);
    expect(decryptSnapshotJson(second, VALID_PASSPHRASE)).toEqual(snapshot);
  });

  it("rejects passphrases shorter than 24 characters without echoing the secret", () => {
    const shortSecret = "too-short-secret-123";
    expect(MIN_PASSPHRASE_LENGTH).toBe(24);
    expect(() => encryptSnapshotJson(buildSampleSnapshot(), shortSecret)).toThrow(/24/);
    try {
      encryptSnapshotJson(buildSampleSnapshot(), shortSecret);
    } catch (err) {
      expect((err as Error).message).not.toContain(shortSecret);
    }
  });

  it("rejects wrong passphrase, tampered ciphertext/tag/iv/salt, and unsupported envelope metadata", () => {
    const envelope = encryptSnapshotJson(buildSampleSnapshot(), VALID_PASSPHRASE);
    const wrongSecret = "wrong-passphrase-that-is-over-24-characters!";

    expect(() => decryptSnapshotJson(envelope, wrongSecret)).toThrow();
    try {
      decryptSnapshotJson(envelope, wrongSecret);
    } catch (err) {
      expect((err as Error).message).not.toContain(wrongSecret);
    }

    const tamperedCipherBytes = Buffer.from(envelope.ciphertext, "base64");
    tamperedCipherBytes[0] = (tamperedCipherBytes[0] ?? 0) ^ 0xff;
    expect(() =>
      decryptSnapshotJson(
        { ...envelope, ciphertext: tamperedCipherBytes.toString("base64") },
        VALID_PASSPHRASE,
      ),
    ).toThrow();

    const tamperedTagBytes = Buffer.from(envelope.tag, "base64");
    tamperedTagBytes[0] = (tamperedTagBytes[0] ?? 0) ^ 0xff;
    expect(() =>
      decryptSnapshotJson(
        { ...envelope, tag: tamperedTagBytes.toString("base64") },
        VALID_PASSPHRASE,
      ),
    ).toThrow();

    const tamperedIvBytes = Buffer.from(envelope.iv, "base64");
    tamperedIvBytes[0] = (tamperedIvBytes[0] ?? 0) ^ 0xff;
    expect(() =>
      decryptSnapshotJson(
        { ...envelope, iv: tamperedIvBytes.toString("base64") },
        VALID_PASSPHRASE,
      ),
    ).toThrow();

    const tamperedSaltBytes = Buffer.from(envelope.salt, "base64");
    tamperedSaltBytes[0] = (tamperedSaltBytes[0] ?? 0) ^ 0xff;
    expect(() =>
      decryptSnapshotJson(
        { ...envelope, salt: tamperedSaltBytes.toString("base64") },
        VALID_PASSPHRASE,
      ),
    ).toThrow();

    expect(() =>
      decryptSnapshotJson({ ...envelope, version: 2 }, VALID_PASSPHRASE),
    ).toThrow(/version/i);
    expect(() =>
      decryptSnapshotJson({ ...envelope, alg: "aes-256-cbc" }, VALID_PASSPHRASE),
    ).toThrow(/algorithm/i);
  });

  it("rejects decrypted payloads missing required snapshot metadata or collections", () => {
    const incomplete = Buffer.from(
      JSON.stringify({
        schemaVersion: 1,
        environment: "emulator",
        projectId: "demo-dawr-backup",
        exportedAt: "2026-12-18T10:00:00.000Z",
        collections: { users: [] },
      }),
      "utf8",
    );
    const envelope = encryptSnapshotBytes(incomplete, VALID_PASSPHRASE);
    expect(() => decryptSnapshotJson(envelope, VALID_PASSPHRASE)).toThrow(/missing collection/i);
  });
});
