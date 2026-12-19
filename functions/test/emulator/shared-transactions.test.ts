import { deleteApp, initializeApp, type App } from "firebase-admin/app";
import { getFirestore, Timestamp, type Firestore } from "firebase-admin/firestore";
import { HttpsError } from "firebase-functions/v2/https";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import {
  consumeRateLimit,
  getIdempotencyDocPath,
  getRateLimitDocPath,
  IDEMPOTENCY_TTL_MS,
  prepareIdempotencyKey,
  prepareRateLimitCheck,
} from "../../src/shared";
import { assertIsolatedEmulatorEnv, type IsolatedEmulatorEnv } from "./guard";

const TEST_COUNTER_COLLECTION = "sharedCoreTxProbes";

describe("DB-14 & DB-15 transactional helpers on demo-dawr Firestore Emulator", () => {
  let emulatorEnv: IsolatedEmulatorEnv;
  let adminApp: App;
  let db: Firestore;

  const trackedPaths: string[] = [];

  function trackPath(docPath: string): string {
    trackedPaths.push(docPath);
    return docPath;
  }

  async function cleanupTrackedDocs(): Promise<void> {
    if (!db || trackedPaths.length === 0) {
      return;
    }
    const unique = [...new Set(trackedPaths)];
    trackedPaths.length = 0;
    await Promise.all(
      unique.map((docPath) => db.doc(docPath).delete().catch(() => undefined)),
    );
  }

  beforeAll(() => {
    emulatorEnv = assertIsolatedEmulatorEnv();
    adminApp = initializeApp(
      { projectId: emulatorEnv.projectId },
      `shared-tx-admin-${Date.now()}`,
    );
    db = getFirestore(adminApp);
  });

  beforeEach(async () => {
    await cleanupTrackedDocs();
  });

  afterAll(async () => {
    await cleanupTrackedDocs();
    if (adminApp) {
      await deleteApp(adminApp).catch(() => undefined);
    }
  });

  it("enforces DB-14 joinQueue 5/60s limit under concurrent transactions and persists Timestamp windowStart", async () => {
    const uid = `usr_race_${Date.now()}`;
    const docPath = trackPath(getRateLimitDocPath(uid, "joinQueue"));
    const now = new Date("2026-12-17T10:00:00Z");

    const results = await Promise.allSettled(
      Array.from({ length: 8 }, () =>
        db.runTransaction((tx) =>
          consumeRateLimit(db, tx, {
            scopeId: uid,
            action: "joinQueue",
            now,
          }),
        ),
      ),
    );

    const fulfilled = results.filter((r) => r.status === "fulfilled");
    const rejected = results.filter((r) => r.status === "rejected");

    expect(fulfilled).toHaveLength(5);
    expect(rejected).toHaveLength(3);

    for (const failure of rejected) {
      const err = failure.reason as HttpsError;
      expect(err).toBeInstanceOf(HttpsError);
      expect(err.code).toBe("resource-exhausted");
      expect(err.details).toEqual({
        errorCode: "rate_limited",
        params: { retryAfterSeconds: 60 },
      });
    }

    const snap = await db.doc(docPath).get();
    expect(snap.exists).toBe(true);
    expect(snap.data()?.["count"]).toBe(5);
    expect(snap.data()?.["windowStart"]).toBeInstanceOf(Timestamp);
  });

  it("isolates DB-14 actions (10 lookupQueue, 5 redeemStaffInvite) and resets expired windows", async () => {
    const uid = `usr_iso_${Date.now()}`;
    const lookupPath = trackPath(getRateLimitDocPath(uid, "lookupQueue"));
    const redeemPath = trackPath(getRateLimitDocPath(uid, "redeemStaffInvite"));
    const t0 = new Date("2026-12-17T11:00:00Z");

    for (let i = 1; i <= 10; i++) {
      const res = await db.runTransaction((tx) =>
        consumeRateLimit(db, tx, {
          scopeId: uid,
          action: "lookupQueue",
          now: t0,
        }),
      );
      expect(res.count).toBe(i);
    }

    await expect(
      db.runTransaction((tx) =>
        consumeRateLimit(db, tx, {
          scopeId: uid,
          action: "lookupQueue",
          now: new Date(t0.getTime() + 10_000),
        }),
      ),
    ).rejects.toMatchObject({
      code: "resource-exhausted",
      details: {
        errorCode: "rate_limited",
        params: { retryAfterSeconds: 50 },
      },
    });

    // Separate action redeemStaffInvite for same uid starts at 1..5
    for (let i = 1; i <= 5; i++) {
      const res = await db.runTransaction((tx) =>
        consumeRateLimit(db, tx, {
          scopeId: uid,
          action: "redeemStaffInvite",
          now: t0,
        }),
      );
      expect(res.count).toBe(i);
    }

    await expect(
      db.runTransaction((tx) =>
        consumeRateLimit(db, tx, {
          scopeId: uid,
          action: "redeemStaffInvite",
          now: new Date(t0.getTime() + 59_000),
        }),
      ),
    ).rejects.toMatchObject({
      code: "resource-exhausted",
      details: {
        errorCode: "rate_limited",
        params: { retryAfterSeconds: 1 },
      },
    });

    // After 60 seconds, both windows reset cleanly
    const afterLookupReset = await db.runTransaction((tx) =>
      consumeRateLimit(db, tx, {
        scopeId: uid,
        action: "lookupQueue",
        now: new Date(t0.getTime() + 60_000),
      }),
    );
    expect(afterLookupReset.count).toBe(1);
    expect((await db.doc(lookupPath).get()).data()?.["count"]).toBe(1);
    expect((await db.doc(redeemPath).get()).data()?.["count"]).toBe(5);
  });

  it("enforces DB-14 inviteEmail 10/24h cap nonfatally without rolling back surrounding domain writes", async () => {
    const orgId = `org_email_${Date.now()}`;
    const rateLimitPath = trackPath(getRateLimitDocPath(orgId, "inviteEmail"));
    const probePath = trackPath(`${TEST_COUNTER_COLLECTION}/${orgId}`);
    const t0 = new Date("2026-12-17T08:00:00Z");

    for (let i = 1; i <= 11; i++) {
      const outcome = await db.runTransaction(async (tx) => {
        const probeSnap = await tx.get(db.doc(probePath));
        const rateCheck = await prepareRateLimitCheck(db, tx, {
          scopeId: orgId,
          action: "inviteEmail",
          now: new Date(t0.getTime() + i * 1000),
        });
        const prevInvites =
          typeof probeSnap.data()?.["invitesCreated"] === "number"
            ? (probeSnap.data()?.["invitesCreated"] as number)
            : 0;
        tx.set(db.doc(probePath), { invitesCreated: prevInvites + 1 });
        rateCheck.commit(tx);
        return {
          invitesCreated: prevInvites + 1,
          emailAllowed: rateCheck.allowed,
          retryAfterSeconds: rateCheck.allowed ? null : rateCheck.retryAfterSeconds,
        };
      });

      if (i <= 10) {
        expect(outcome.emailAllowed).toBe(true);
        expect(outcome.retryAfterSeconds).toBeNull();
      } else {
        expect(outcome.invitesCreated).toBe(11);
        expect(outcome.emailAllowed).toBe(false);
        expect(outcome.retryAfterSeconds).toBeGreaterThan(86000);
      }
    }

    expect((await db.doc(rateLimitPath).get()).data()?.["count"]).toBe(10);
    expect((await db.doc(probePath).get()).data()?.["invitesCreated"]).toBe(11);
  });

  it("commits DB-15 snapshots atomically, deduplicates concurrent requests and lost replies, and isolates callers", async () => {
    const uidA = `usr_a_${Date.now()}`;
    const uidB = `usr_b_${Date.now()}`;
    const requestId = "550e8400-e29b-41d4-a716-446655440010";
    const keyPathA = trackPath(getIdempotencyDocPath(uidA, requestId));
    const keyPathB = trackPath(getIdempotencyDocPath(uidB, requestId));
    const domainPathA = trackPath(`${TEST_COUNTER_COLLECTION}/${uidA}`);
    const domainPathB = trackPath(`${TEST_COUNTER_COLLECTION}/${uidB}`);
    const t0 = new Date("2026-12-17T09:00:00Z");

    interface ProbeResponse {
      readonly ticketId: string;
      readonly executionNumber: number;
    }

    const executeForCaller = (uid: string, domainPath: string, at: Date) =>
      db.runTransaction(async (tx) => {
        const idempotency = await prepareIdempotencyKey<
          FirebaseFirestore.DocumentReference,
          ProbeResponse
        >(db, tx, {
          uid,
          requestId,
          operation: "addWalkInTicket",
          now: at,
        });
        if (idempotency.replayed) {
          return idempotency.responseSnapshot;
        }

        const domainSnap = await tx.get(db.doc(domainPath));
        const nextExecution =
          (typeof domainSnap.data()?.["executions"] === "number"
            ? (domainSnap.data()?.["executions"] as number)
            : 0) + 1;

        const response: ProbeResponse = {
          ticketId: `tkt_${uid}_${nextExecution}`,
          executionNumber: nextExecution,
        };
        tx.set(db.doc(domainPath), { executions: nextExecution });
        idempotency.commit(tx, response);
        return response;
      });

    // 1. Concurrent requests with the same (uidA, requestId): only 1 domain execution occurs.
    const concurrentResults = await Promise.all(
      Array.from({ length: 5 }, () => executeForCaller(uidA, domainPathA, t0)),
    );
    for (const res of concurrentResults) {
      expect(res).toEqual({
        ticketId: `tkt_${uidA}_1`,
        executionNumber: 1,
      });
    }
    expect((await db.doc(domainPathA).get()).data()?.["executions"]).toBe(1);

    // 2. Lost reply retry sequentially returns exact original response without incrementing domain executions.
    const lostReplyRetry = await executeForCaller(
      uidA,
      domainPathA,
      new Date(t0.getTime() + 5_000),
    );
    expect(lostReplyRetry).toEqual({
      ticketId: `tkt_${uidA}_1`,
      executionNumber: 1,
    });
    expect((await db.doc(domainPathA).get()).data()?.["executions"]).toBe(1);

    // 3. Different caller uidB with the exact same requestId executes independently.
    const callerBResult = await executeForCaller(uidB, domainPathB, t0);
    expect(callerBResult).toEqual({
      ticketId: `tkt_${uidB}_1`,
      executionNumber: 1,
    });
    expect((await db.doc(keyPathA).get()).exists).toBe(true);
    expect((await db.doc(keyPathB).get()).exists).toBe(true);

    // 4. After 24-hour expiry, same (uidA, requestId) executes fresh and overwrites snapshot.
    const afterExpiry = await executeForCaller(
      uidA,
      domainPathA,
      new Date(t0.getTime() + IDEMPOTENCY_TTL_MS),
    );
    expect(afterExpiry).toEqual({
      ticketId: `tkt_${uidA}_2`,
      executionNumber: 2,
    });
    expect((await db.doc(domainPathA).get()).data()?.["executions"]).toBe(2);
  });

  it("rolls back DB-15 idempotency key when transaction throws, allowing subsequent retry", async () => {
    const uid = `usr_rollback_${Date.now()}`;
    const requestId = "550e8400-e29b-41d4-a716-446655440099";
    const keyPath = trackPath(getIdempotencyDocPath(uid, requestId));
    const domainPath = trackPath(`${TEST_COUNTER_COLLECTION}/${uid}`);
    const t0 = new Date("2026-12-17T09:30:00Z");

    await expect(
      db.runTransaction(async (tx) => {
        const idempotency = await prepareIdempotencyKey<
          FirebaseFirestore.DocumentReference,
          { ok: boolean }
        >(db, tx, {
          uid,
          requestId,
          operation: "createQueue",
          now: t0,
        });
        if (!idempotency.replayed) {
          tx.set(db.doc(domainPath), { created: true });
          idempotency.commit(tx, { ok: true });
          throw new Error("Simulated domain failure after staging writes");
        }
      }),
    ).rejects.toThrow("Simulated domain failure");

    expect((await db.doc(domainPath).get()).exists).toBe(false);
    expect((await db.doc(keyPath).get()).exists).toBe(false);

    // Retry with the same requestId succeeds cleanly after rollback.
    const retryResult = await db.runTransaction(async (tx) => {
      const idempotency = await prepareIdempotencyKey<
        FirebaseFirestore.DocumentReference,
        { ok: boolean }
      >(db, tx, {
        uid,
        requestId,
        operation: "createQueue",
        now: new Date(t0.getTime() + 1000),
      });
      expect(idempotency.replayed).toBe(false);
      if (idempotency.replayed) {
        return idempotency.responseSnapshot;
      }
      const response = { ok: true };
      tx.set(db.doc(domainPath), { created: true });
      idempotency.commit(tx, response);
      return response;
    });

    expect(retryResult).toEqual({ ok: true });
    expect((await db.doc(domainPath).get()).data()?.["created"]).toBe(true);
    expect((await db.doc(keyPath).get()).exists).toBe(true);
  });
});
