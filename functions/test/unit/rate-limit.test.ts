import { HttpsError } from "firebase-functions/v2/https";
import { describe, expect, it } from "vitest";
import type { RateLimitAction } from "../../src/shared/domain-types";
import {
  consumeRateLimit,
  getRateLimitDocId,
  prepareRateLimitCheck,
  RATE_LIMIT_RULES,
} from "../../src/shared/rate-limit";
import type {
  FirestoreDbLike,
  FirestoreDocumentSnapshotLike,
  FirestoreTransactionLike,
} from "../../src/shared/firestore-ports";

interface MemoryDocRef {
  readonly path: string;
}

function createMemoryStore() {
  const store = new Map<string, Record<string, unknown>>();
  const db: FirestoreDbLike<MemoryDocRef> = {
    doc(documentPath: string) {
      return { path: documentPath };
    },
  };
  const tx: FirestoreTransactionLike<MemoryDocRef> = {
    async get(ref: MemoryDocRef): Promise<FirestoreDocumentSnapshotLike> {
      const data = store.get(ref.path);
      return {
        exists: data !== undefined,
        data: () => data,
      };
    },
    set(ref: MemoryDocRef, data: Record<string, unknown>) {
      store.set(ref.path, data);
    },
  };
  return { store, db, tx };
}

describe("DB-14 fixed-window rate limits (unit)", () => {
  it("defines settled ceilings for lookupQueue, joinQueue, redeemStaffInvite, and inviteEmail", () => {
    expect(RATE_LIMIT_RULES).toEqual({
      lookupQueue: { maxAttempts: 10, windowSeconds: 60, throwOnLimit: true },
      joinQueue: { maxAttempts: 5, windowSeconds: 60, throwOnLimit: true },
      redeemStaffInvite: { maxAttempts: 5, windowSeconds: 60, throwOnLimit: true },
      inviteEmail: { maxAttempts: 10, windowSeconds: 86400, throwOnLimit: false },
    });
  });

  it("isolates limits across actions and scopes and throws rate_limited with retryAfterSeconds", async () => {
    const { db, tx } = createMemoryStore();
    const start = new Date("2026-12-17T10:00:00Z");

    // Allow 5 joinQueue attempts for uid-1
    for (let i = 1; i <= 5; i++) {
      const res = await consumeRateLimit(db, tx, {
        scopeId: "uid-1",
        action: "joinQueue",
        now: new Date(start.getTime() + i * 1000),
      });
      expect(res.allowed).toBe(true);
      expect(res.count).toBe(i);
    }

    // 6th joinQueue attempt for uid-1 at +15s throws rate_limited with retryAfterSeconds = 46
    // (window started at +1s -> ends at +61s; at +16s remaining is 45s... wait: i=1 was +1s -> ends at +61s, attempt 6 at +15s -> 61-15 = 46s)
    await expect(
      consumeRateLimit(db, tx, {
        scopeId: "uid-1",
        action: "joinQueue",
        now: new Date(start.getTime() + 15_000),
      }),
    ).rejects.toMatchObject({
      code: "resource-exhausted",
      details: {
        errorCode: "rate_limited",
        params: { retryAfterSeconds: 46 },
      },
    });

    // Separate action (lookupQueue) for same uid-1 is unaffected
    const lookupRes = await consumeRateLimit(db, tx, {
      scopeId: "uid-1",
      action: "lookupQueue",
      now: new Date(start.getTime() + 15_000),
    });
    expect(lookupRes.allowed).toBe(true);
    expect(lookupRes.count).toBe(1);

    // Separate uid (uid-2) for joinQueue is unaffected
    const otherUidRes = await consumeRateLimit(db, tx, {
      scopeId: "uid-2",
      action: "joinQueue",
      now: new Date(start.getTime() + 15_000),
    });
    expect(otherUidRes.allowed).toBe(true);
    expect(otherUidRes.count).toBe(1);
  });

  it("resets the fixed window once windowSeconds has elapsed", async () => {
    const { db, tx } = createMemoryStore();
    const t0 = new Date("2026-12-17T10:00:00Z");

    for (let i = 0; i < 5; i++) {
      await consumeRateLimit(db, tx, {
        scopeId: "uid-1",
        action: "redeemStaffInvite",
        now: t0,
      });
    }

    // At +59s still blocked
    try {
      await consumeRateLimit(db, tx, {
        scopeId: "uid-1",
        action: "redeemStaffInvite",
        now: new Date(t0.getTime() + 59_000),
      });
      expect.unreachable("Should have thrown rate_limited");
    } catch (err) {
      expect(err).toBeInstanceOf(HttpsError);
      expect((err as HttpsError).details).toEqual({
        errorCode: "rate_limited",
        params: { retryAfterSeconds: 1 },
      });
    }

    // At +60s window resets cleanly
    const afterReset = await consumeRateLimit(db, tx, {
      scopeId: "uid-1",
      action: "redeemStaffInvite",
      now: new Date(t0.getTime() + 60_000),
    });
    expect(afterReset.allowed).toBe(true);
    expect(afterReset.count).toBe(1);
  });

  it("returns nonfatal denied result for inviteEmail after 10 sends per Org in 24h without throwing", async () => {
    const { store, db, tx } = createMemoryStore();
    const t0 = new Date("2026-12-17T08:00:00Z");

    for (let i = 1; i <= 10; i++) {
      const check = await prepareRateLimitCheck(db, tx, {
        scopeId: "org-1",
        action: "inviteEmail",
        now: t0,
      });
      expect(check.allowed).toBe(true);
      check.commit(tx);
    }

    // 11th email 1 hour later is nonfatal allowed=false
    const capped = await prepareRateLimitCheck(db, tx, {
      scopeId: "org-1",
      action: "inviteEmail",
      now: new Date(t0.getTime() + 3600_000),
    });
    expect(capped.allowed).toBe(false);
    if (!capped.allowed) {
      expect(capped.retryAfterSeconds).toBe(23 * 3600);
    }
    // Committing a denied inviteEmail does not overwrite count=10
    capped.commit(tx);
    expect(store.get(`rateLimits/${getRateLimitDocId("org-1", "inviteEmail")}`)?.["count"]).toBe(
      10,
    );

    // 24 hours after t0, window resets
    const after24h = await consumeRateLimit(db, tx, {
      scopeId: "org-1",
      action: "inviteEmail",
      now: new Date(t0.getTime() + 24 * 3600_000),
    });
    expect(after24h.allowed).toBe(true);
    expect(after24h.count).toBe(1);
  });

  it("validates action and scopeId", async () => {
    const { db, tx } = createMemoryStore();
    await expect(
      consumeRateLimit(db, tx, {
        scopeId: "bad/id",
        action: "lookupQueue",
      }),
    ).rejects.toMatchObject({
      code: "invalid-argument",
    });

    await expect(
      consumeRateLimit(db, tx, {
        scopeId: "uid-1",
        action: "unknown" as RateLimitAction,
      }),
    ).rejects.toMatchObject({
      code: "invalid-argument",
    });
  });
});
