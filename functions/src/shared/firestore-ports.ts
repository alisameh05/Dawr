export interface FirestoreDocumentSnapshotLike {
  readonly exists: boolean;
  data(): Record<string, unknown> | undefined;
}

export interface FirestoreDbLike<TDocRef> {
  doc(documentPath: string): TDocRef;
}

export interface FirestoreTransactionLike<TDocRef> {
  get(documentRef: TDocRef): Promise<FirestoreDocumentSnapshotLike>;
  set(documentRef: TDocRef, data: Record<string, unknown>): unknown;
}

interface TimestampWithToDate {
  toDate(): Date;
}

interface TimestampWithToMillis {
  toMillis(): number;
}

/**
 * Converts a Firestore Timestamp, Date, epoch ms, or ISO string to a valid Date, or null.
 */
export function toDateFromTimestampLike(value: unknown): Date | null {
  if (value instanceof Date) {
    return Number.isNaN(value.getTime()) ? null : value;
  }
  if (typeof value === "object" && value !== null) {
    if (typeof (value as Partial<TimestampWithToDate>).toDate === "function") {
      const converted = (value as TimestampWithToDate).toDate();
      return converted instanceof Date && !Number.isNaN(converted.getTime())
        ? converted
        : null;
    }
    if (typeof (value as Partial<TimestampWithToMillis>).toMillis === "function") {
      const millis = (value as TimestampWithToMillis).toMillis();
      return Number.isFinite(millis) ? new Date(millis) : null;
    }
  }
  if (typeof value === "number" && Number.isFinite(value)) {
    return new Date(value);
  }
  if (typeof value === "string") {
    const parsed = new Date(value);
    return Number.isNaN(parsed.getTime()) ? null : parsed;
  }
  return null;
}

/**
 * Validates an optional timestamp argument, defaulting to the current instant.
 */
export function resolveValidDateOrNow(value: Date | undefined): Date | null {
  const resolved = value ?? new Date();
  if (!(resolved instanceof Date) || Number.isNaN(resolved.getTime())) {
    return null;
  }
  return resolved;
}
