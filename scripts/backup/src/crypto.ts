import crypto from "node:crypto";
import type { SnapshotPayload } from "./collections";

export const ENVELOPE_VERSION = 1 as const;
export const ENVELOPE_ALGORITHM = "scrypt-aes-256-gcm" as const;
export const MIN_PASSPHRASE_LENGTH = 24;

export const SCRYPT_N = 16384;
export const SCRYPT_R = 8;
export const SCRYPT_P = 1;
export const SCRYPT_KEY_LENGTH = 32;
export const SALT_LENGTH = 32;
export const AES_GCM_IV_LENGTH = 12;
export const AES_GCM_TAG_LENGTH = 16;

const SCRYPT_MAXMEM = 32 * 1024 * 1024;
const ENVELOPE_AAD = Buffer.from(
  `dawr-backup:v${ENVELOPE_VERSION}:${ENVELOPE_ALGORITHM}`,
  "utf8",
);

export interface EncryptedSnapshotEnvelope {
  readonly version: typeof ENVELOPE_VERSION;
  readonly alg: typeof ENVELOPE_ALGORITHM;
  readonly salt: string;
  readonly iv: string;
  readonly tag: string;
  readonly ciphertext: string;
}

/**
 * Validates that a passphrase meets the SC-09 minimum length requirement without echoing it.
 */
export function validatePassphrase(passphrase: string): void {
  if (typeof passphrase !== "string" || passphrase.length < MIN_PASSPHRASE_LENGTH) {
    throw new Error(
      `Encryption passphrase must be at least ${MIN_PASSPHRASE_LENGTH} characters long.`,
    );
  }
}

function decodeStrictBase64(value: unknown, field: string, expectedBytes?: number): Buffer {
  if (typeof value !== "string" || value.length === 0) {
    throw new Error(`Invalid archive envelope: missing or empty "${field}".`);
  }
  const normalized = value.trim();
  const decoded = Buffer.from(normalized, "base64");
  if (decoded.toString("base64") !== normalized) {
    throw new Error(`Invalid archive envelope: "${field}" is not valid base64.`);
  }
  if (expectedBytes !== undefined && decoded.length !== expectedBytes) {
    throw new Error(
      `Invalid archive envelope: "${field}" must decode to ${expectedBytes} bytes.`,
    );
  }
  if (decoded.length === 0) {
    throw new Error(`Invalid archive envelope: "${field}" decoded to 0 bytes.`);
  }
  return decoded;
}

function deriveEncryptionKey(passphrase: string, salt: Buffer): Buffer {
  const passphraseBuffer = Buffer.from(passphrase, "utf8");
  try {
    return crypto.scryptSync(passphraseBuffer, salt, SCRYPT_KEY_LENGTH, {
      N: SCRYPT_N,
      r: SCRYPT_R,
      p: SCRYPT_P,
      maxmem: SCRYPT_MAXMEM,
    });
  } finally {
    passphraseBuffer.fill(0);
  }
}

/**
 * Parses and validates an untrusted envelope structure before attempting decryption.
 */
export function parseEncryptedEnvelope(raw: unknown): EncryptedSnapshotEnvelope {
  if (raw === null || typeof raw !== "object" || Array.isArray(raw)) {
    throw new Error("Invalid archive envelope: expected a JSON object.");
  }

  const record = raw as Record<string, unknown>;
  if (record["version"] !== ENVELOPE_VERSION) {
    throw new Error(
      `Unsupported archive envelope version: expected ${ENVELOPE_VERSION}.`,
    );
  }
  if (record["alg"] !== ENVELOPE_ALGORITHM) {
    throw new Error(
      `Unsupported archive encryption algorithm: expected "${ENVELOPE_ALGORITHM}".`,
    );
  }

  decodeStrictBase64(record["salt"], "salt", SALT_LENGTH);
  decodeStrictBase64(record["iv"], "iv", AES_GCM_IV_LENGTH);
  decodeStrictBase64(record["tag"], "tag", AES_GCM_TAG_LENGTH);
  decodeStrictBase64(record["ciphertext"], "ciphertext");

  return {
    version: ENVELOPE_VERSION,
    alg: ENVELOPE_ALGORITHM,
    salt: (record["salt"] as string).trim(),
    iv: (record["iv"] as string).trim(),
    tag: (record["tag"] as string).trim(),
    ciphertext: (record["ciphertext"] as string).trim(),
  };
}

/**
 * Encrypts plaintext bytes in memory using scrypt + AES-256-GCM with fresh salt and IV.
 */
export function encryptSnapshotBytes(
  plaintext: Buffer,
  passphrase: string,
): EncryptedSnapshotEnvelope {
  validatePassphrase(passphrase);

  const salt = crypto.randomBytes(SALT_LENGTH);
  const iv = crypto.randomBytes(AES_GCM_IV_LENGTH);
  const key = deriveEncryptionKey(passphrase, salt);

  try {
    const cipher = crypto.createCipheriv("aes-256-gcm", key, iv, {
      authTagLength: AES_GCM_TAG_LENGTH,
    });
    cipher.setAAD(ENVELOPE_AAD);

    const encrypted = Buffer.concat([cipher.update(plaintext), cipher.final()]);
    const tag = cipher.getAuthTag();

    return {
      version: ENVELOPE_VERSION,
      alg: ENVELOPE_ALGORITHM,
      salt: salt.toString("base64"),
      iv: iv.toString("base64"),
      tag: tag.toString("base64"),
      ciphertext: encrypted.toString("base64"),
    };
  } finally {
    key.fill(0);
  }
}

/**
 * Authenticates and decrypts an encrypted archive envelope in memory.
 */
export function decryptSnapshotBytes(
  rawEnvelope: unknown,
  passphrase: string,
): Buffer {
  const envelope = parseEncryptedEnvelope(rawEnvelope);
  if (typeof passphrase !== "string" || passphrase.length === 0) {
    throw new Error("Decryption passphrase must not be empty.");
  }

  const salt = decodeStrictBase64(envelope.salt, "salt", SALT_LENGTH);
  const iv = decodeStrictBase64(envelope.iv, "iv", AES_GCM_IV_LENGTH);
  const tag = decodeStrictBase64(envelope.tag, "tag", AES_GCM_TAG_LENGTH);
  const ciphertext = decodeStrictBase64(envelope.ciphertext, "ciphertext");
  const key = deriveEncryptionKey(passphrase, salt);

  try {
    const decipher = crypto.createDecipheriv("aes-256-gcm", key, iv, {
      authTagLength: AES_GCM_TAG_LENGTH,
    });
    decipher.setAAD(ENVELOPE_AAD);
    decipher.setAuthTag(tag);
    return Buffer.concat([decipher.update(ciphertext), decipher.final()]);
  } catch {
    throw new Error(
      "Failed to decrypt archive: wrong passphrase or tampered/corrupted snapshot.",
    );
  } finally {
    key.fill(0);
  }
}

/**
 * Serializes a snapshot payload to UTF-8 JSON and encrypts it in memory.
 */
export function encryptSnapshotJson(
  snapshot: SnapshotPayload,
  passphrase: string,
): EncryptedSnapshotEnvelope {
  const plaintext = Buffer.from(JSON.stringify(snapshot), "utf8");
  try {
    return encryptSnapshotBytes(plaintext, passphrase);
  } finally {
    plaintext.fill(0);
  }
}

/**
 * Decrypts and parses an encrypted snapshot envelope back into a SnapshotPayload in memory.
 */
export function decryptSnapshotJson(
  rawEnvelope: unknown,
  passphrase: string,
): SnapshotPayload {
  const plaintext = decryptSnapshotBytes(rawEnvelope, passphrase);
  try {
    const parsed: unknown = JSON.parse(plaintext.toString("utf8"));
    if (
      parsed === null ||
      typeof parsed !== "object" ||
      Array.isArray(parsed) ||
      (parsed as Record<string, unknown>)["schemaVersion"] !== 1
    ) {
      throw new Error("Invalid decrypted snapshot payload.");
    }
    return parsed as SnapshotPayload;
  } finally {
    plaintext.fill(0);
  }
}

/**
 * Computes a lowercase hex SHA-256 digest for archive verification receipts (GW-09).
 */
export function sha256Hex(content: Buffer | string): string {
  return crypto.createHash("sha256").update(content).digest("hex");
}
