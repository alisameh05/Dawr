import { RATE_LIMIT_ACTIONS, type RateLimitAction } from "./domain-types";
import { createDawrError } from "./errors";
import {
  resolveValidDateOrNow,
  toDateFromTimestampLike,
  type FirestoreDbLike,
  type FirestoreTransactionLike,
} from "./firestore-ports";
import { isValidResourceId } from "./validation";

export const RATE_LIMITS_COLLECTION = "rateLimits" as const;

export interface RateLimitRule {
  readonly maxAttempts: number;
  readonly windowSeconds: number;
  readonly throwOnLimit: boolean;
}

export const RATE_LIMIT_RULES = {
  lookupQueue: {
    maxAttempts: 10,
    windowSeconds: 60,
    throwOnLimit: true,
  },
  joinQueue: {
    maxAttempts: 5,
    windowSeconds: 60,
    throwOnLimit: true,
  },
  redeemStaffInvite: {
    maxAttempts: 5,
    windowSeconds: 60,
    throwOnLimit: true,
  },
  inviteEmail: {
    maxAttempts: 10,
    windowSeconds: 86400,
    throwOnLimit: false,
  },
} as const satisfies Record<RateLimitAction, RateLimitRule>;

export interface RateLimitRecord extends Record<string, unknown> {
  readonly scopeId: string;
  readonly action: RateLimitAction;
  readonly windowStart: Date;
  readonly count: number;
  readonly updatedAt: Date;
}

export interface RateLimitAllowedResult {
  readonly allowed: true;
  readonly action: RateLimitAction;
  readonly scopeId: string;
  readonly count: number;
  readonly limit: number;
  readonly remaining: number;
  readonly windowStart: Date;
  readonly resetAt: Date;
  readonly record: RateLimitRecord;
}

export interface RateLimitDeniedResult {
  readonly allowed: false;
  readonly action: RateLimitAction;
  readonly scopeId: string;
  readonly count: number;
  readonly limit: number;
  readonly remaining: 0;
  readonly windowStart: Date;
  readonly resetAt: Date;
  readonly retryAfterSeconds: number;
}

export type RateLimitEvaluation = RateLimitAllowedResult | RateLimitDeniedResult;

export type PreparedRateLimitCheck<TDocRef> = RateLimitEvaluation & {
  commit(tx: FirestoreTransactionLike<TDocRef>): void;
};

export interface RateLimitCheckParams {
  readonly scopeId: string;
  readonly action: RateLimitAction;
  readonly now?: Date;
}

function normalizeRateLimitKey(
  scopeId: string,
  action: RateLimitAction,
): { readonly scopeId: string; readonly action: RateLimitAction; readonly docId: string } {
  const trimmedScope = typeof scopeId === "string" ? scopeId.trim() : "";
  if (!isValidResourceId(trimmedScope)) {
    throw createDawrError("invalid_input", {
      message: "Invalid rate-limit scopeId.",
      params: { field: "scopeId" },
    });
  }
  if (!RATE_LIMIT_ACTIONS.includes(action)) {
    throw createDawrError("invalid_input", {
      message: "Invalid rate-limit action.",
      params: { field: "action" },
    });
  }
  return {
    scopeId: trimmedScope,
    action,
    docId: `${trimmedScope}_${action}`,
  };
}

function resolveValidatedParams(params: RateLimitCheckParams): {
  readonly scopeId: string;
  readonly action: RateLimitAction;
  readonly docPath: string;
  readonly now: Date;
} {
  const { scopeId, action, docId } = normalizeRateLimitKey(
    params.scopeId,
    params.action,
  );
  const now = resolveValidDateOrNow(params.now);
  if (now === null) {
    throw createDawrError("invalid_input", {
      message: "Invalid rate-limit timestamp.",
      params: { field: "now" },
    });
  }
  return {
    scopeId,
    action,
    docPath: `${RATE_LIMITS_COLLECTION}/${docId}`,
    now,
  };
}

export function getRateLimitDocId(scopeId: string, action: RateLimitAction): string {
  return normalizeRateLimitKey(scopeId, action).docId;
}

export function getRateLimitDocPath(scopeId: string, action: RateLimitAction): string {
  return `${RATE_LIMITS_COLLECTION}/${getRateLimitDocId(scopeId, action)}`;
}

function evaluateValidatedRateLimitWindow(
  existingData: Record<string, unknown> | undefined,
  scopeId: string,
  action: RateLimitAction,
  now: Date,
): RateLimitEvaluation {
  const rule = RATE_LIMIT_RULES[action];
  const windowMs = rule.windowSeconds * 1000;
  const nowMs = now.getTime();

  const existingWindowStart = existingData
    ? toDateFromTimestampLike(existingData["windowStart"])
    : null;
  const existingCountRaw = existingData?.["count"];
  const existingCount =
    typeof existingCountRaw === "number" && Number.isInteger(existingCountRaw) && existingCountRaw >= 0
      ? existingCountRaw
      : null;

  const isActiveWindow =
    existingWindowStart !== null &&
    existingCount !== null &&
    nowMs - existingWindowStart.getTime() < windowMs;

  if (!isActiveWindow) {
    const resetAt = new Date(nowMs + windowMs);
    const record: RateLimitRecord = {
      scopeId,
      action,
      windowStart: now,
      count: 1,
      updatedAt: now,
    };
    return {
      allowed: true,
      action,
      scopeId,
      count: 1,
      limit: rule.maxAttempts,
      remaining: rule.maxAttempts - 1,
      windowStart: now,
      resetAt,
      record,
    };
  }

  const resetAt = new Date(existingWindowStart.getTime() + windowMs);
  if (existingCount >= rule.maxAttempts) {
    const retryAfterSeconds = Math.max(
      1,
      Math.ceil((resetAt.getTime() - nowMs) / 1000),
    );
    return {
      allowed: false,
      action,
      scopeId,
      count: existingCount,
      limit: rule.maxAttempts,
      remaining: 0,
      windowStart: existingWindowStart,
      resetAt,
      retryAfterSeconds,
    };
  }

  const nextCount = existingCount + 1;
  const record: RateLimitRecord = {
    scopeId,
    action,
    windowStart: existingWindowStart,
    count: nextCount,
    updatedAt: now,
  };
  return {
    allowed: true,
    action,
    scopeId,
    count: nextCount,
    limit: rule.maxAttempts,
    remaining: rule.maxAttempts - nextCount,
    windowStart: existingWindowStart,
    resetAt,
    record,
  };
}

/**
 * Evaluates a DB-14 fixed-window rate limit purely against the current snapshot data.
 */
export function evaluateRateLimitWindow(
  existingData: Record<string, unknown> | undefined,
  params: RateLimitCheckParams,
): RateLimitEvaluation {
  const { scopeId, action, now } = resolveValidatedParams(params);
  return evaluateValidatedRateLimitWindow(existingData, scopeId, action, now);
}

/**
 * Reads DB-14 inside the caller's transaction (read phase) and returns a commit function
 * for the caller's write phase. Throws `rate_limited` (`resource-exhausted`) for user actions
 * when exceeded; returns `{ allowed: false, retryAfterSeconds }` nonfatally for `inviteEmail`.
 */
export async function prepareRateLimitCheck<TDocRef>(
  db: FirestoreDbLike<TDocRef>,
  tx: FirestoreTransactionLike<TDocRef>,
  params: RateLimitCheckParams,
): Promise<PreparedRateLimitCheck<TDocRef>> {
  const { scopeId, action, docPath, now } = resolveValidatedParams(params);
  const docRef = db.doc(docPath);
  const snapshot = await tx.get(docRef);
  const evaluation = evaluateValidatedRateLimitWindow(
    snapshot.exists ? snapshot.data() : undefined,
    scopeId,
    action,
    now,
  );

  const rule = RATE_LIMIT_RULES[action];
  if (!evaluation.allowed && rule.throwOnLimit) {
    throw createDawrError("rate_limited", {
      params: { retryAfterSeconds: evaluation.retryAfterSeconds },
    });
  }

  return {
    ...evaluation,
    commit(writeTx: FirestoreTransactionLike<TDocRef>): void {
      if (evaluation.allowed) {
        writeTx.set(docRef, evaluation.record);
      }
    },
  };
}

/**
 * Convenience wrapper that reads, enforces, and stages the DB-14 counter write in one step.
 * Callers must only invoke this when no subsequent `tx.get()` calls occur in the same transaction.
 */
export async function consumeRateLimit<TDocRef>(
  db: FirestoreDbLike<TDocRef>,
  tx: FirestoreTransactionLike<TDocRef>,
  params: RateLimitCheckParams,
): Promise<RateLimitEvaluation> {
  const prepared = await prepareRateLimitCheck(db, tx, params);
  prepared.commit(tx);
  return prepared;
}
