import { describe, expect, it } from "vitest";
import {
  getIdempotencyDocId,
  IDEMPOTENCY_TTL_MS,
  prepareIdempotencyKey,
} from "../../src/shared/idempotency";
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

describe("DB-15 idempotencyKeys helper (unit)", () => {
  const reqId = "550e8400-e29b-41d4-a716-446655440001";

  it("rejects uppercase or malformed UUID v4 requestId", async () => {
    const { db, tx } = createMemoryStore();
    await expect(
      prepareIdempotencyKey(db, tx, {
        uid: "usr_1",
        requestId: reqId.toUpperCase(),
        operation: "createOrganization",
      }),
    ).rejects.toMatchObject({
      code: "invalid-argument",
      details: { errorCode: "invalid_input", params: { field: "requestId" } },
    });
  });

  it("scopes keys per caller uid, replays cached snapshot within 24h, and expires at 24h", async () => {
    const { store, db, tx } = createMemoryStore();
    const t0 = new Date("2026-12-17T08:00:00Z");

    const first = await prepareIdempotencyKey<MemoryDocRef, { orgId: string }>(db, tx, {
      uid: "usr_1",
      requestId: reqId,
      operation: "createOrganization",
      now: t0,
    });
    expect(first.replayed).toBe(false);
    if (!first.replayed) {
      first.commit(tx, { orgId: "org_111" });
    }

    // Same uid + requestId within 24h replays exact snapshot
    const replay = await prepareIdempotencyKey<MemoryDocRef, { orgId: string }>(db, tx, {
      uid: "usr_1",
      requestId: reqId,
      operation: "createOrganization",
      now: new Date(t0.getTime() + IDEMPOTENCY_TTL_MS - 1000),
    });
    expect(replay).toEqual({
      replayed: true,
      responseSnapshot: { orgId: "org_111" },
    });

    // Different caller uid with same requestId does NOT replay
    const otherCaller = await prepareIdempotencyKey<MemoryDocRef, { orgId: string }>(db, tx, {
      uid: "usr_2",
      requestId: reqId,
      operation: "createOrganization",
      now: t0,
    });
    expect(otherCaller.replayed).toBe(false);
    if (!otherCaller.replayed) {
      otherCaller.commit(tx, { orgId: "org_222" });
    }
    expect(store.has(`idempotencyKeys/${getIdempotencyDocId("usr_2", reqId)}`)).toBe(true);

    // Same uid + requestId for different operation rejects with invalid_input
    await expect(
      prepareIdempotencyKey(db, tx, {
        uid: "usr_1",
        requestId: reqId,
        operation: "createQueue",
        now: t0,
      }),
    ).rejects.toMatchObject({
      code: "invalid-argument",
      details: { errorCode: "invalid_input", params: { field: "requestId" } },
    });

    // At >= 24h expiry, key is treated as expired and allows fresh execution
    const expired = await prepareIdempotencyKey<MemoryDocRef, { orgId: string }>(db, tx, {
      uid: "usr_1",
      requestId: reqId,
      operation: "createOrganization",
      now: new Date(t0.getTime() + IDEMPOTENCY_TTL_MS),
    });
    expect(expired.replayed).toBe(false);
  });
});
