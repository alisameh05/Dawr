import {
  DocumentReference,
  GeoPoint,
  Timestamp,
  type Firestore,
} from "firebase-admin/firestore";
import type { EncodedFirestoreValue } from "./collections";

const SENTINEL_KEY = "$dawrType";

export function isPlainObject(value: unknown): value is Record<string, unknown> {
  if (value === null || typeof value !== "object" || Array.isArray(value)) {
    return false;
  }
  const proto = Object.getPrototypeOf(value) as object | null;
  return proto === Object.prototype || proto === null;
}

function encodePlainObjectEntries(
  entriesSource: Record<string, unknown>,
): Record<string, EncodedFirestoreValue> {
  const encodedEntries: Record<string, EncodedFirestoreValue> = {};
  for (const [key, entryValue] of Object.entries(entriesSource)) {
    if (entryValue === undefined) {
      continue;
    }
    encodedEntries[key] = encodeFirestoreValue(entryValue);
  }
  return encodedEntries;
}

/**
 * Encodes a native Firestore Admin SDK value into a lossless JSON-safe representation.
 */
export function encodeFirestoreValue(value: unknown): EncodedFirestoreValue {
  if (value === null || typeof value === "boolean" || typeof value === "string") {
    return value;
  }

  if (typeof value === "number") {
    if (Object.is(value, -0)) {
      return { [SENTINEL_KEY]: "number", value: "-0" };
    }
    if (!Number.isFinite(value)) {
      return { [SENTINEL_KEY]: "number", value: String(value) };
    }
    return value;
  }

  if (value instanceof Timestamp) {
    return {
      [SENTINEL_KEY]: "timestamp",
      seconds: value.seconds,
      nanoseconds: value.nanoseconds,
    };
  }

  if (value instanceof Date) {
    const ts = Timestamp.fromDate(value);
    return {
      [SENTINEL_KEY]: "timestamp",
      seconds: ts.seconds,
      nanoseconds: ts.nanoseconds,
    };
  }

  if (value instanceof GeoPoint) {
    return {
      [SENTINEL_KEY]: "geopoint",
      latitude: value.latitude,
      longitude: value.longitude,
    };
  }

  if (value instanceof DocumentReference) {
    return {
      [SENTINEL_KEY]: "reference",
      path: value.path,
    };
  }

  if (Buffer.isBuffer(value) || value instanceof Uint8Array) {
    return {
      [SENTINEL_KEY]: "bytes",
      base64: Buffer.from(value).toString("base64"),
    };
  }

  if (Array.isArray(value)) {
    return value.map((item) => encodeFirestoreValue(item));
  }

  if (isPlainObject(value)) {
    const encodedEntries = encodePlainObjectEntries(value);
    if (Object.prototype.hasOwnProperty.call(value, SENTINEL_KEY)) {
      return {
        [SENTINEL_KEY]: "escaped-map",
        data: encodedEntries,
      };
    }
    return encodedEntries;
  }

  throw new Error(
    `Unsupported Firestore value type during serialization: ${typeof value}`,
  );
}

/**
 * Encodes a Firestore document field map into JSON-safe native-preserving entries.
 */
export function encodeDocumentData(
  data: Record<string, unknown>,
): Record<string, EncodedFirestoreValue> {
  return encodePlainObjectEntries(data);
}

function decodeTaggedValue(
  record: Record<string, EncodedFirestoreValue>,
  typeTag: string,
  firestore?: Firestore,
): unknown {
  switch (typeTag) {
    case "timestamp": {
      const seconds = record["seconds"];
      const nanoseconds = record["nanoseconds"];
      if (
        typeof seconds !== "number" ||
        !Number.isSafeInteger(seconds) ||
        typeof nanoseconds !== "number" ||
        !Number.isInteger(nanoseconds) ||
        nanoseconds < 0 ||
        nanoseconds >= 1_000_000_000
      ) {
        throw new Error("Invalid serialized Timestamp entry.");
      }
      try {
        return new Timestamp(seconds, nanoseconds);
      } catch {
        throw new Error("Invalid serialized Timestamp entry.");
      }
    }
    case "geopoint": {
      const latitude = record["latitude"];
      const longitude = record["longitude"];
      if (
        typeof latitude !== "number" ||
        !Number.isFinite(latitude) ||
        latitude < -90 ||
        latitude > 90 ||
        typeof longitude !== "number" ||
        !Number.isFinite(longitude) ||
        longitude < -180 ||
        longitude > 180
      ) {
        throw new Error("Invalid serialized GeoPoint entry.");
      }
      return new GeoPoint(latitude, longitude);
    }
    case "bytes": {
      const base64 = record["base64"];
      if (typeof base64 !== "string") {
        throw new Error("Invalid serialized Bytes entry.");
      }
      const decoded = Buffer.from(base64, "base64");
      if (decoded.toString("base64") !== base64) {
        throw new Error("Invalid serialized Bytes entry.");
      }
      return decoded;
    }
    case "number": {
      const raw = record["value"];
      if (raw === "-0") return -0;
      if (raw === "NaN") return Number.NaN;
      if (raw === "Infinity") return Number.POSITIVE_INFINITY;
      if (raw === "-Infinity") return Number.NEGATIVE_INFINITY;
      throw new Error("Invalid serialized special number entry.");
    }
    case "reference": {
      const docPath = record["path"];
      if (typeof docPath !== "string" || docPath.length === 0) {
        throw new Error("Invalid serialized DocumentReference entry.");
      }
      const segments = docPath.split("/");
      if (
        segments.length < 2 ||
        segments.length % 2 !== 0 ||
        segments.some((s) => s.length === 0 || s === "." || s === "..")
      ) {
        throw new Error("Invalid serialized DocumentReference entry.");
      }
      return firestore ? firestore.doc(docPath) : { path: docPath };
    }
    case "escaped-map": {
      const inner = record["data"];
      if (!isPlainObject(inner)) {
        throw new Error("Invalid serialized escaped-map entry.");
      }
      return decodeDocumentData(
        inner as Record<string, EncodedFirestoreValue>,
        firestore,
      );
    }
    default:
      throw new Error(`Unsupported serialized Firestore value tag "${typeTag}".`);
  }
}

/**
 * Decodes an encoded Firestore value back into native Firebase Admin SDK types.
 */
export function decodeFirestoreValue(
  encoded: EncodedFirestoreValue,
  firestore?: Firestore,
): unknown {
  if (
    encoded === null ||
    typeof encoded === "boolean" ||
    typeof encoded === "number" ||
    typeof encoded === "string"
  ) {
    return encoded;
  }

  if (Array.isArray(encoded)) {
    return encoded.map((item) => decodeFirestoreValue(item, firestore));
  }

  if (!isPlainObject(encoded)) {
    throw new Error("Invalid serialized Firestore value.");
  }

  const record = encoded as Record<string, EncodedFirestoreValue>;
  if (Object.prototype.hasOwnProperty.call(record, SENTINEL_KEY)) {
    const tag = record[SENTINEL_KEY];
    if (typeof tag !== "string") {
      throw new Error("Invalid serialized Firestore value tag.");
    }
    return decodeTaggedValue(record, tag, firestore);
  }

  return decodeDocumentData(record, firestore);
}

/**
 * Decodes a serialized Firestore document map back into native field values.
 */
export function decodeDocumentData(
  encoded: Record<string, EncodedFirestoreValue>,
  firestore?: Firestore,
): Record<string, unknown> {
  if (!isPlainObject(encoded)) {
    throw new Error("Invalid serialized document data: expected a plain object.");
  }
  const decoded: Record<string, unknown> = {};
  for (const [key, value] of Object.entries(encoded)) {
    decoded[key] = decodeFirestoreValue(value, firestore);
  }
  return decoded;
}
