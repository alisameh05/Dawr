import { IDEMPOTENCY_OPERATIONS, type IdempotencyOperation } from "./domain-types";
import { createDawrError } from "./errors";
import {
  toDateFromTimestampLike,
  type FirestoreDbLike,
  type FirestoreTransactionLike,
} from "./firestore-ports";
import { isLowercaseUuidV4, isValidResourceId } from "./validation";

export const IDEMPOTENCY_KEYS_COLLECTION = "idempotencyKeys" as const;
export const IDEMPOTENCY_TTL_HOURS = 24 as const;
export const IDEMPOTENCY_TTL_MS = IDEMPOTENCY_TTL_HOURS * 60 * 60 * 1000;

export interface PrepareIdempotencyParams {
  readonly uid: string;
  readonly requestId: string;
  readonly operation: IdempotencyOperation;
  readonly now?: Date;
}

export type PreparedIdempotencyResult<TDocRef, TResponse extends object> =
  | {
      readonly replayed: true;
      readonly responseSnapshot: TResponse;
    }
  | {
      readonly replayed: false;
      commit(tx: FirestoreTransactionLike<TDocRef>, responseSnapshot: TResponse): void;
    };

function assertValidIdempotencyParams(params: PrepareIdempotencyParams): {
  readonly uid: string;
  readonly requestId: string;
  readonly operation: IdempotencyOperation;
  readonly now: Date;
} {
  const uid = typeof params.uid === "string" ? params.uid.trim() : "";
  if (!isValidResourceId(uid)) {
    throw createDawrError("invalid_input", {
      message: "Invalid caller uid for idempotency key.",
      params: { field: "uid" },
    });
  }
  if (typeof params.requestId !== "string" || !isLowercaseUuidV4(params.requestId)) {
    throw createDawrError("invalid_input", {
      message: "requestId must be a lowercase UUID v4 string.",
      params: { field: "requestId" },
    });
  }
  if (!IDEMPOTENCY_OPERATIONS.includes(params.operation)) {
    throw createDawrError("invalid_input", {
      message: "Invalid idempotency operation.",
      params: { field: "operation" },
    });
  }
  const now = params.now ?? new Date();
  if (!(now instanceof Date) || Number.isNaN(now.getTime())) {
    throw createDawrError("invalid_input", {
      message: "Invalid idempotency timestamp.",
      params: { field: "now" },
    });
  }
  return { uid, requestId: params.requestId, operation: params.operation, now };
}

export function getIdempotencyDocId(uid: string, requestId: string): string {
  const trimmedUid = uid.trim();
  if (!isValidResourceId(trimmedUid)) {
    throw createDawrError("invalid_input", {
      message: "Invalid caller uid for idempotency key.",
      params: { field: "uid" },
    });
  }
  if (!isLowercaseUuidV4(requestId)) {
    throw createDawrError("invalid_input", {
      message: "requestId must be a lowercase UUID v4 string.",
      params: { field: "requestId" },
    });
  }
  return `${trimmedUid}_${requestId}`;
}

export function getIdempotencyDocPath(uid: string, requestId: string): string {
  return `${IDEMPOTENCY_KEYS_COLLECTION}/${getIdempotencyDocId(uid, requestId)}`;
}

/**
 * Reads DB-15 inside the caller's transaction (read phase) and returns either a
 * cached `responseSnapshot` (when an unexpired matching key exists) or a `commit`
 * callback that writes `idempotencyKeys/{uid}_{requestId}` atomically with domain writes.
 */
export async function prepareIdempotencyKey<
  TDocRef,
  TResponse extends object = Record<string, unknown>,
>(
  db: FirestoreDbLike<TDocRef>,
  tx: FirestoreTransactionLike<TDocRef>,
  params: PrepareIdempotencyParams,
): Promise<PreparedIdempotencyResult<TDocRef, TResponse>> {
  const { uid, requestId, operation, now } = assertValidIdempotencyParams(params);
  const docRef = db.doc(getIdempotencyDocPath(uid, requestId));
  const snapshot = await tx.get(docRef);

  if (snapshot.exists) {
    const data = snapshot.data();
    const expiresAt = data ? toDateFromTimestampLike(data["expiresAt"]) : null;
    if (data && expiresAt !== null && expiresAt.getTime() > now.getTime()) {
      if (data["uid"] !== uid || data["operation"] !== operation) {
        throw createDawrError("invalid_input", {
          message: "Idempotency key cannot be reused across different operations.",
          params: { field: "requestId" },
        });
      }
      return {
        replayed: true,
        responseSnapshot: data["responseSnapshot"] as TResponse,
      };
    }
  }

  return {
    replayed: false,
    commit(writeTx: FirestoreTransactionLike<TDocRef>, responseSnapshot: TResponse): void {
      writeTx.set(docRef, {
        uid,
        requestId,
        operation,
        responseSnapshot,
        createdAt: now,
        expiresAt: new Date(now.getTime() + IDEMPOTENCY_TTL_MS),
      });
    },
  };
}
