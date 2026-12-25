import {
  INVITE_CODE_ALPHABET,
  INVITE_CODE_LENGTH,
  QUEUE_CODE_ALPHABET,
  QUEUE_CODE_LENGTH,
} from "./codes";
import { createDawrError } from "./errors";

export const UUID_V4_LOWERCASE_PATTERN =
  /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
export const QUEUE_CODE_PATTERN = new RegExp(
  `^[${QUEUE_CODE_ALPHABET}]{${QUEUE_CODE_LENGTH}}$`,
);
export const INVITE_CODE_PATTERN = new RegExp(
  `^[${INVITE_CODE_ALPHABET}]{${INVITE_CODE_LENGTH}}$`,
);
export const QUEUE_PREFIX_PATTERN = /^[A-Z]{1,3}$/;
export const RESOURCE_ID_PATTERN = /^[^\s/]{1,128}$/;
export const EMAIL_PATTERN = /^[^\s@\r\n]+@[^\s@\r\n]+\.[^\s@\r\n]+$/;

export const LOOPBACK_HOSTS = new Set(["127.0.0.1", "localhost", "[::1]"]);

export type OptionalNullableField<T> =
  | { readonly present: false }
  | { readonly present: true; readonly value: T | null };

export interface StringLengthBounds {
  readonly minLength: number;
  readonly maxLength: number;
  readonly rejectControlCharacters?: boolean;
}

export interface IntRangeBounds {
  readonly min: number;
  readonly max: number;
}

function throwInvalidInput(field: string, message?: string): never {
  throw createDawrError("invalid_input", {
    message: message ?? `Invalid field "${field}".`,
    params: { field },
  });
}

function hasOwn(obj: Record<string, unknown>, field: string): boolean {
  return Object.prototype.hasOwnProperty.call(obj, field) && obj[field] !== undefined;
}

export function hasControlCharacter(value: string): boolean {
  for (let i = 0; i < value.length; i++) {
    const code = value.charCodeAt(i);
    if (code < 0x20 || code === 0x7f) {
      return true;
    }
  }
  return false;
}

/**
 * Checks whether a string is a valid non-empty email address (<= 254 chars, no control chars).
 */
export function isValidEmailAddress(value: string): boolean {
  if (hasControlCharacter(value)) {
    return false;
  }
  const trimmed = value.trim();
  return trimmed.length > 0 && trimmed.length <= 254 && EMAIL_PATTERN.test(trimmed);
}

function readTrimmedString(
  obj: Record<string, unknown>,
  field: string,
  rejectControlCharacters = false,
): string {
  const raw = obj[field];
  if (typeof raw !== "string") {
    throwInvalidInput(field);
  }
  if (rejectControlCharacters && hasControlCharacter(raw)) {
    throwInvalidInput(field);
  }
  return raw.trim();
}

function readOptionalNullable<T>(
  obj: Record<string, unknown>,
  field: string,
  parseNonNull: (obj: Record<string, unknown>, field: string) => T,
): OptionalNullableField<T> {
  if (!hasOwn(obj, field)) {
    return { present: false };
  }
  if (obj[field] === null) {
    return { present: true, value: null };
  }
  return {
    present: true,
    value: parseNonNull(obj, field),
  };
}

/**
 * Ensures the request payload is a non-null plain object (not an array or primitive).
 */
export function assertPlainObject(
  value: unknown,
  field = "data",
): Record<string, unknown> {
  if (typeof value !== "object" || value === null || Array.isArray(value)) {
    throwInvalidInput(field, `Expected an object for "${field}".`);
  }
  return value as Record<string, unknown>;
}

export function isLowercaseUuidV4(value: string): boolean {
  return UUID_V4_LOWERCASE_PATTERN.test(value);
}

export function isValidResourceId(value: string): boolean {
  return (
    value !== "." &&
    value !== ".." &&
    !hasControlCharacter(value) &&
    RESOURCE_ID_PATTERN.test(value)
  );
}

/**
 * Reads and trims a required non-empty resource ID (preventing whitespace and path separators).
 */
export function readRequiredResourceId(
  obj: Record<string, unknown>,
  field: string,
): string {
  const trimmed = readTrimmedString(obj, field);
  if (!isValidResourceId(trimmed)) {
    throwInvalidInput(field);
  }
  return trimmed;
}

/**
 * Reads, trims, and enforces a strictly lowercase UUID v4 string (API.md, DB-15).
 */
export function readRequiredUuidV4(
  obj: Record<string, unknown>,
  field: string,
): string {
  const trimmed = readTrimmedString(obj, field);
  if (!isLowercaseUuidV4(trimmed)) {
    throwInvalidInput(field);
  }
  return trimmed;
}

/**
 * Reads, trims, and validates a required value against a closed enum allowlist.
 */
export function readRequiredEnum<T extends readonly string[]>(
  obj: Record<string, unknown>,
  field: string,
  allowed: T,
): T[number] {
  const trimmed = readTrimmedString(obj, field);
  if (!allowed.includes(trimmed)) {
    throwInvalidInput(field);
  }
  return trimmed as T[number];
}

/**
 * Reads an optional non-nullable enum; omitted returns undefined, explicit null rejects.
 */
export function readOptionalEnum<T extends readonly string[]>(
  obj: Record<string, unknown>,
  field: string,
  allowed: T,
): T[number] | undefined {
  if (!hasOwn(obj, field)) {
    return undefined;
  }
  return readRequiredEnum(obj, field, allowed);
}

/**
 * Reads, trims, and bounds-checks a required string field.
 */
export function readRequiredTrimmedString(
  obj: Record<string, unknown>,
  field: string,
  bounds: StringLengthBounds,
): string {
  const trimmed = readTrimmedString(
    obj,
    field,
    bounds.rejectControlCharacters === true,
  );
  if (trimmed.length < bounds.minLength || trimmed.length > bounds.maxLength) {
    throwInvalidInput(field);
  }
  return trimmed;
}

/**
 * Reads an optional non-nullable trimmed string; omitted returns undefined, explicit null rejects.
 */
export function readOptionalTrimmedString(
  obj: Record<string, unknown>,
  field: string,
  bounds: StringLengthBounds,
): string | undefined {
  if (!hasOwn(obj, field)) {
    return undefined;
  }
  return readRequiredTrimmedString(obj, field, bounds);
}

/**
 * Reads a nullable optional string field preserving omitted vs explicit null semantics (API.md).
 */
export function readOptionalNullableTrimmedString(
  obj: Record<string, unknown>,
  field: string,
  bounds: StringLengthBounds,
): OptionalNullableField<string> {
  return readOptionalNullable(obj, field, (source, key) =>
    readRequiredTrimmedString(source, key, bounds),
  );
}

/**
 * Reads and bounds-checks a required finite integer.
 */
export function readRequiredInt(
  obj: Record<string, unknown>,
  field: string,
  bounds: IntRangeBounds,
): number {
  const raw = obj[field];
  if (typeof raw !== "number" || !Number.isInteger(raw)) {
    throwInvalidInput(field);
  }
  if (raw < bounds.min || raw > bounds.max) {
    throwInvalidInput(field);
  }
  return raw;
}

/**
 * Reads an optional non-nullable integer; omitted returns undefined, explicit null rejects.
 */
export function readOptionalInt(
  obj: Record<string, unknown>,
  field: string,
  bounds: IntRangeBounds,
): number | undefined {
  if (!hasOwn(obj, field)) {
    return undefined;
  }
  return readRequiredInt(obj, field, bounds);
}

/**
 * Reads a nullable optional integer preserving omitted vs explicit null semantics (API.md).
 */
export function readOptionalNullableInt(
  obj: Record<string, unknown>,
  field: string,
  bounds: IntRangeBounds,
): OptionalNullableField<number> {
  return readOptionalNullable(obj, field, (source, key) =>
    readRequiredInt(source, key, bounds),
  );
}

function readUppercasePatternCode(
  obj: Record<string, unknown>,
  field: string,
  pattern: RegExp,
): string {
  const normalized = readTrimmedString(obj, field).toUpperCase();
  if (!pattern.test(normalized)) {
    throwInvalidInput(field);
  }
  return normalized;
}

/**
 * Reads, trims, uppercases, and validates a 6-character Queue fallback code.
 */
export function readRequiredQueueCode(
  obj: Record<string, unknown>,
  field: string,
): string {
  return readUppercasePatternCode(obj, field, QUEUE_CODE_PATTERN);
}

/**
 * Reads, trims, uppercases, and validates an 8-character Staff invite code.
 */
export function readRequiredInviteCode(
  obj: Record<string, unknown>,
  field: string,
): string {
  return readUppercasePatternCode(obj, field, INVITE_CODE_PATTERN);
}

/**
 * Reads an optional Queue Ticket prefix (`^[A-Z]{1,3}$`), trimming and uppercasing.
 */
export function readOptionalPrefix(
  obj: Record<string, unknown>,
  field: string,
): string | undefined {
  if (!hasOwn(obj, field)) {
    return undefined;
  }
  return readUppercasePatternCode(obj, field, QUEUE_PREFIX_PATTERN);
}

/**
 * Extracts and normalizes a 6-character Fallback Queue Code from a raw code or `/q/<CODE>` QR URL.
 * Requires HTTPS for non-loopback hosts while permitting HTTP for local emulator loopback hosts.
 */
export function parseQueueCodeOrUrl(raw: string): string | null {
  const trimmed = raw.trim();
  if (trimmed.length === 0 || trimmed.length > 256) {
    return null;
  }
  const direct = trimmed.toUpperCase();
  if (QUEUE_CODE_PATTERN.test(direct)) {
    return direct;
  }
  try {
    const parsed = new URL(trimmed);
    const isHttps = parsed.protocol === "https:";
    const isLoopbackHttp =
      parsed.protocol === "http:" && LOOPBACK_HOSTS.has(parsed.hostname);
    if (!isHttps && !isLoopbackHttp) {
      return null;
    }
    const match = /^\/q\/([A-Za-z0-9]+)\/?$/.exec(parsed.pathname);
    if (!match?.[1]) {
      return null;
    }
    const code = match[1].toUpperCase();
    return QUEUE_CODE_PATTERN.test(code) ? code : null;
  } catch {
    return null;
  }
}

/**
 * Reads and validates bilingual `nameAr` / `nameEn` fields (R-03, R-05, API.md).
 */
export function readBilingualNames(
  obj: Record<string, unknown>,
  options: { readonly maxLength: number; readonly requireAtLeastOne: boolean },
): {
  readonly nameAr: OptionalNullableField<string>;
  readonly nameEn: OptionalNullableField<string>;
} {
  const bounds: StringLengthBounds = { minLength: 2, maxLength: options.maxLength };
  const nameAr = readOptionalNullableTrimmedString(obj, "nameAr", bounds);
  const nameEn = readOptionalNullableTrimmedString(obj, "nameEn", bounds);

  if (options.requireAtLeastOne) {
    const arFilled = nameAr.present && nameAr.value !== null;
    const enFilled = nameEn.present && nameEn.value !== null;
    if (!arFilled && !enFilled) {
      throwInvalidInput("nameAr", "At least one of nameAr or nameEn is required.");
    }
  }

  return { nameAr, nameEn };
}

/**
 * Reads an optional nullable email string (max 254 chars, no control characters).
 */
export function readOptionalNullableEmail(
  obj: Record<string, unknown>,
  field: string,
): OptionalNullableField<string> {
  return readOptionalNullable(obj, field, (source, key) => {
    const raw = source[key];
    if (typeof raw !== "string" || !isValidEmailAddress(raw)) {
      throwInvalidInput(key);
    }
    return raw.trim();
  });
}

/**
 * Reads a required array of resource IDs with size bounds and optional uniqueness check.
 */
export function readRequiredIdArray(
  obj: Record<string, unknown>,
  field: string,
  options: {
    readonly minItems: number;
    readonly maxItems: number;
    readonly unique?: boolean;
  },
): string[] {
  const raw = obj[field];
  if (!Array.isArray(raw)) {
    throwInvalidInput(field);
  }
  if (raw.length < options.minItems || raw.length > options.maxItems) {
    throwInvalidInput(field);
  }
  const normalized: string[] = [];
  const seen = new Set<string>();
  for (const item of raw) {
    if (typeof item !== "string") {
      throwInvalidInput(field);
    }
    const trimmed = item.trim();
    if (!isValidResourceId(trimmed)) {
      throwInvalidInput(field);
    }
    if (options.unique && seen.has(trimmed)) {
      throwInvalidInput(field);
    }
    seen.add(trimmed);
    normalized.push(trimmed);
  }
  return normalized;
}
