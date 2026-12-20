import { deleteApp, initializeApp, type App } from "firebase-admin/app";
import { getFirestore, Timestamp, type Firestore } from "firebase-admin/firestore";
import { afterAll, afterEach, beforeAll, describe, expect, it } from "vitest";
import { randomUUID } from "node:crypto";
import {
  createStructuredLogger,
  getStaffReadableUntilForCairoDate,
  toIsoUtcString,
  type StructuredLogEntry,
} from "../../src/shared";
import {
  executeAutoSkipGraceTimer,
  type TicketMissedAlertEvent,
} from "../../src/timers";
import { assertIsolatedEmulatorEnv, type IsolatedEmulatorEnv } from "./guard";

const RETENTION_365_DAYS_MS = 365 * 24 * 60 * 60 * 1000;

let env: IsolatedEmulatorEnv;
let app: App;
let db: Firestore;
const createdPaths: string[] = [];

function track<T extends { path: string }>(ref: T): T {
  createdPaths.push(ref.path);
  return ref;
}

function uid(prefix: string): string {
  return `${prefix}_${randomUUID().replace(/-/g, "").slice(0, 12)}`;
}

async function seedCalledQueue(options?: {
  readonly queueStatus?: "open" | "paused" | "draining" | "closed";
  readonly waitingTicketIds?: readonly string[];
  readonly isWalkIn?: boolean;
  readonly customerUid?: string | null;
  readonly statsDateCairo?: string;
  readonly joinedAt?: Date;
  readonly calledAt?: Date;
  readonly graceMinutes?: number;
  readonly withExistingStats?: boolean;
  readonly existingMissedCount?: number;
}) {
  const orgId = uid("org");
  const queueId = uid("que");
  const ticketId = uid("tkt");
  const sessionId = `ses_${uid("s")}`;
  const callNonce = randomUUID();
  const isWalkIn = options?.isWalkIn ?? false;
  const customerUid = isWalkIn ? null : (options?.customerUid ?? uid("cust"));
  const joinedAt = options?.joinedAt ?? new Date("2026-12-17T21:55:00Z"); // 23:55 Cairo
  const calledAt = options?.calledAt ?? new Date("2026-12-17T21:58:00Z"); // 23:58 Cairo
  const graceMinutes = options?.graceMinutes ?? 3;
  const graceExpiresAt = new Date(calledAt.getTime() + graceMinutes * 60_000); // 00:01 Cairo next day
  const statsDateCairo = options?.statsDateCairo ?? "2026-12-17";
  const waitingTicketIds = [...(options?.waitingTicketIds ?? [])];

  const queueRef = track(db.doc(`queues/${queueId}`));
  const projRef = track(db.doc(`publicQueueProjections/${queueId}`));
  const ticketRef = track(db.doc(`tickets/${ticketId}`));
  const statsRef = track(db.doc(`dailyQueueStats/${queueId}_${statsDateCairo}`));

  await queueRef.set({
    queueId,
    orgId,
    nameAr: "شباك",
    nameEn: "Counter",
    prefix: "A",
    fallbackCode: "K7M4P9",
    qrUrl: "https://dawr-staging.web.app/q/K7M4P9",
    status: options?.queueStatus ?? "open",
    archived: false,
    defaultServiceMinutes: 5,
    alertThreshold: 2,
    graceTimerMinutes: graceMinutes,
    capacityCap: 50,
    effectiveAvgServiceMinutes: 5,
    currentSessionId: sessionId,
    assignedStaffUids: [],
    rollingValidServiceSeconds: [],
    lastSequenceNumber: 2,
    countedSessionTickets: 1 + waitingTicketIds.length,
    activeTicketId: ticketId,
    activeTicketNumber: "A-001",
    activeTicketStatus: "called",
    createdAt: Timestamp.fromDate(joinedAt),
    updatedAt: Timestamp.fromDate(calledAt),
  });

  await projRef.set({
    queueId,
    orgId,
    orgNameAr: "مكتب",
    orgNameEn: "Office",
    queueNameAr: "شباك",
    queueNameEn: "Counter",
    status: options?.queueStatus ?? "open",
    sessionId,
    effectiveAvgServiceMinutes: 5,
    capacityCap: 50,
    countedSessionTickets: 1 + waitingTicketIds.length,
    waitingTicketIds,
    nowServingNumber: "A-001",
    activeTicketStatus: "called",
    updatedAt: Timestamp.fromDate(calledAt),
  });

  await ticketRef.set({
    ticketId,
    queueId,
    orgId,
    sessionId,
    orgNameAr: "مكتب",
    orgNameEn: "Office",
    queueNameAr: "شباك",
    queueNameEn: "Counter",
    ticketNumber: "A-001",
    sequenceNumber: 1,
    isWalkIn,
    customerUid,
    displayLabel: isWalkIn ? "Walk-in guest" : "Synthetic User",
    status: "called",
    joinedAt: Timestamp.fromDate(joinedAt),
    calledAt: Timestamp.fromDate(calledAt),
    graceExpiresAt: Timestamp.fromDate(graceExpiresAt),
    servingStartedAt: null,
    completedAt: null,
    finalizedAt: null,
    waitDurationSeconds: null,
    serviceDurationSeconds: null,
    reviewed: false,
    callNonce,
    approachingAlertSent: false,
    statsDateCairo,
    purgeAt: null,
  });

  if (options?.withExistingStats) {
    const dayEnd = getStaffReadableUntilForCairoDate(statsDateCairo);
    await statsRef.set({
      orgId,
      queueId,
      dateCairo: statsDateCairo,
      completedCount: 4,
      autoClosedCount: 0,
      missedCount: options.existingMissedCount ?? 2,
      canceledCount: 1,
      totalWaitSeconds: 600,
      waitSampleCount: 4,
      totalValidServiceSeconds: 1200,
      validServiceSampleCount: 4,
      hourlyCounts: { "23": 4 },
      staffReadableUntil: Timestamp.fromDate(dayEnd),
      purgeAt: Timestamp.fromMillis(dayEnd.getTime() + RETENTION_365_DAYS_MS),
      updatedAt: Timestamp.fromDate(calledAt),
    });
  }

  return {
    orgId,
    queueId,
    ticketId,
    sessionId,
    customerUid,
    callNonce,
    graceExpiresAt,
    statsDateCairo,
    queueRef,
    projRef,
    ticketRef,
    statsRef,
    payload: {
      orgId,
      queueId,
      ticketId,
      callNonce,
      graceExpiresAt: toIsoUtcString(graceExpiresAt),
    },
  };
}

beforeAll(() => {
  env = assertIsolatedEmulatorEnv();
  app = initializeApp({ projectId: env.projectId }, uid("ev01"));
  db = getFirestore(app);
});

afterEach(async () => {
  while (createdPaths.length > 0) {
    const path = createdPaths.pop()!;
    await db.doc(path).delete().catch(() => {});
  }
});

afterAll(async () => {
  if (app) {
    await deleteApp(app);
  }
});

describe("EV-01 autoSkipGraceTimer emulator integration (AD-02, DR-11, DR-12, TR-04, NFR-05)", () => {
  it("finalizes Missed atomically, pins original Cairo daily stats across midnight, never auto-calls next, and emits EV-05", async () => {
    const waitingId = uid("tkt_wait");
    const seeded = await seedCalledQueue({
      waitingTicketIds: [waitingId],
      joinedAt: new Date("2026-12-17T21:55:00Z"), // 23:55 Cairo Dec 17
      calledAt: new Date("2026-12-17T21:58:00Z"), // 23:58 Cairo Dec 17
      graceMinutes: 3, // expires 2026-12-17T22:01:00Z = 00:01 Cairo Dec 18
      statsDateCairo: "2026-12-17",
    });

    const dispatched: TicketMissedAlertEvent[] = [];
    const nowAt = new Date(seeded.graceExpiresAt.getTime() + 12_000); // +12s within NFR-05 +-15s
    const deltaMs = Math.abs(nowAt.getTime() - seeded.graceExpiresAt.getTime());
    expect(deltaMs).toBeLessThanOrEqual(15_000);

    const res = await executeAutoSkipGraceTimer(
      {
        db,
        now: () => nowAt,
        sendMissedAlert: async (event) => {
          // Verify transaction already committed before alert sender executes.
          const committed = (await seeded.ticketRef.get()).data();
          expect(committed?.["status"]).toBe("missed");
          dispatched.push(event);
        },
      },
      seeded.payload,
    );

    expect(res).toMatchObject({
      outcome: "missed",
      ticketId: seeded.ticketId,
      queueId: seeded.queueId,
      orgId: seeded.orgId,
      queueClosed: false,
      alertEligible: true,
    });

    const ticket = (await seeded.ticketRef.get()).data()!;
    expect(ticket["status"]).toBe("missed");
    expect(ticket["callNonce"]).toBeNull();
    expect(ticket["graceExpiresAt"]).toBeNull();
    expect(ticket["finalizedAt"].toMillis()).toBe(nowAt.getTime());
    expect(ticket["purgeAt"].toMillis()).toBe(nowAt.getTime() + RETENTION_365_DAYS_MS);

    const queue = (await seeded.queueRef.get()).data()!;
    expect(queue["activeTicketId"]).toBeNull();
    expect(queue["activeTicketNumber"]).toBeNull();
    expect(queue["activeTicketStatus"]).toBeNull();
    expect(queue["status"]).toBe("open");

    const proj = (await seeded.projRef.get()).data()!;
    expect(proj["nowServingNumber"]).toBeNull();
    expect(proj["activeTicketStatus"]).toBeNull();
    // Never auto-call next waiting Ticket.
    expect(proj["waitingTicketIds"]).toEqual([waitingId]);

    // Pinned to original statsDateCairo (2026-12-17), not Dec 18.
    const stats = (await seeded.statsRef.get()).data()!;
    expect(stats["dateCairo"]).toBe("2026-12-17");
    expect(stats["missedCount"]).toBe(1);
    const expectedDayEnd = getStaffReadableUntilForCairoDate("2026-12-17");
    expect(stats["staffReadableUntil"].toMillis()).toBe(expectedDayEnd.getTime());
    expect(stats["purgeAt"].toMillis()).toBe(expectedDayEnd.getTime() + RETENTION_365_DAYS_MS);

    expect(dispatched).toEqual([
      {
        eventType: "ticket_missed",
        ticketId: seeded.ticketId,
        queueId: seeded.queueId,
        orgId: seeded.orgId,
        customerUid: seeded.customerUid,
        ticketNumber: "A-001",
      },
    ]);
  });

  it("closes an empty draining Queue and increments existing daily stats without disturbing other counts", async () => {
    const seeded = await seedCalledQueue({
      queueStatus: "draining",
      waitingTicketIds: [],
      withExistingStats: true,
      existingMissedCount: 2,
    });

    const res = await executeAutoSkipGraceTimer(
      {
        db,
        now: () => seeded.graceExpiresAt,
      },
      seeded.payload,
    );

    expect(res).toMatchObject({ outcome: "missed", queueClosed: true });
    expect((await seeded.queueRef.get()).get("status")).toBe("closed");
    expect((await seeded.projRef.get()).get("status")).toBe("closed");
    const stats = (await seeded.statsRef.get()).data()!;
    expect(stats["missedCount"]).toBe(3);
    expect(stats["completedCount"]).toBe(4);
    expect(stats["canceledCount"]).toBe(1);
  });

  it("never emits EV-05 for Walk-in Tickets", async () => {
    const seeded = await seedCalledQueue({ isWalkIn: true });
    const dispatched: TicketMissedAlertEvent[] = [];

    const res = await executeAutoSkipGraceTimer(
      {
        db,
        now: () => seeded.graceExpiresAt,
        sendMissedAlert: (event) => {
          dispatched.push(event);
        },
      },
      seeded.payload,
    );

    expect(res).toMatchObject({ outcome: "missed", alertEligible: false });
    expect((await seeded.ticketRef.get()).get("status")).toBe("missed");
    expect(dispatched).toHaveLength(0);
  });

  it("returns no-op on duplicate, stale nonce, mismatched org/queue/expiry, and non-Called states", async () => {
    const seeded = await seedCalledQueue({ waitingTicketIds: [] });
    const dispatched: TicketMissedAlertEvent[] = [];
    const sendMissedAlert = (event: TicketMissedAlertEvent) => {
      dispatched.push(event);
    };

    // Stale nonce
    expect(
      await executeAutoSkipGraceTimer(
        { db, sendMissedAlert },
        { ...seeded.payload, callNonce: randomUUID() },
      ),
    ).toMatchObject({ outcome: "noop", reason: "nonce_mismatch" });

    // Org mismatch
    expect(
      await executeAutoSkipGraceTimer(
        { db, sendMissedAlert },
        { ...seeded.payload, orgId: uid("other_org") },
      ),
    ).toMatchObject({ outcome: "noop", reason: "org_mismatch" });

    // Queue mismatch
    expect(
      await executeAutoSkipGraceTimer(
        { db, sendMissedAlert },
        { ...seeded.payload, queueId: uid("other_que") },
      ),
    ).toMatchObject({ outcome: "noop", reason: "queue_mismatch" });

    // Grace expiry mismatch (+1s)
    expect(
      await executeAutoSkipGraceTimer(
        { db, sendMissedAlert },
        {
          ...seeded.payload,
          graceExpiresAt: toIsoUtcString(new Date(seeded.graceExpiresAt.getTime() + 1000)),
        },
      ),
    ).toMatchObject({ outcome: "noop", reason: "grace_expiry_mismatch" });

    // Ticket not found
    expect(
      await executeAutoSkipGraceTimer(
        { db, sendMissedAlert },
        { ...seeded.payload, ticketId: uid("missing_tkt") },
      ),
    ).toMatchObject({ outcome: "noop", reason: "ticket_not_found" });

    expect(dispatched).toHaveLength(0);
    expect((await seeded.ticketRef.get()).get("status")).toBe("called");

    // Valid first delivery
    expect(
      await executeAutoSkipGraceTimer(
        { db, now: () => seeded.graceExpiresAt, sendMissedAlert },
        seeded.payload,
      ),
    ).toMatchObject({ outcome: "missed" });
    expect(dispatched).toHaveLength(1);

    // Duplicate delivery -> no-op, missedCount stays 1, no second EV-05
    expect(
      await executeAutoSkipGraceTimer(
        { db, now: () => new Date(seeded.graceExpiresAt.getTime() + 5000), sendMissedAlert },
        seeded.payload,
      ),
    ).toMatchObject({ outcome: "noop", reason: "not_called" });
    expect((await seeded.statsRef.get()).get("missedCount")).toBe(1);
    expect(dispatched).toHaveLength(1);
  });

  it.each(["waiting", "serving", "completed", "completed_auto_closed", "canceled", "missed"] as const)(
    "returns no-op without effects when Ticket status is %s",
    async (status) => {
      const seeded = await seedCalledQueue();
      await seeded.ticketRef.update({ status });
      const dispatched: TicketMissedAlertEvent[] = [];

      const res = await executeAutoSkipGraceTimer(
        {
          db,
          now: () => seeded.graceExpiresAt,
          sendMissedAlert: (event) => {
            dispatched.push(event);
          },
        },
        seeded.payload,
      );

      expect(res).toMatchObject({ outcome: "noop", reason: "not_called" });
      expect((await seeded.ticketRef.get()).get("status")).toBe(status);
      expect((await seeded.statsRef.get()).exists).toBe(false);
      expect(dispatched).toHaveLength(0);
    },
  );

  it("serializes conflicting startServing vs EV-01 race so only one winner commits", async () => {
    const seeded = await seedCalledQueue();
    const dispatched: TicketMissedAlertEvent[] = [];

    const startServingTx = db.runTransaction(async (tx) => {
      const snap = await tx.get(seeded.ticketRef);
      if (snap.get("status") !== "called" || snap.get("callNonce") !== seeded.callNonce) {
        return "lost" as const;
      }
      const now = Timestamp.fromDate(seeded.graceExpiresAt);
      tx.update(seeded.ticketRef, {
        status: "serving",
        callNonce: null,
        graceExpiresAt: null,
        servingStartedAt: now,
      });
      tx.update(seeded.queueRef, { activeTicketStatus: "serving", updatedAt: now });
      tx.update(seeded.projRef, { activeTicketStatus: "serving", updatedAt: now });
      return "won" as const;
    });

    const autoSkipPromise = executeAutoSkipGraceTimer(
      {
        db,
        now: () => seeded.graceExpiresAt,
        sendMissedAlert: (event) => {
          dispatched.push(event);
        },
      },
      seeded.payload,
    );

    const [startOutcome, skipOutcome] = await Promise.all([startServingTx, autoSkipPromise]);
    const finalStatus = (await seeded.ticketRef.get()).get("status");

    if (startOutcome === "won") {
      expect(skipOutcome).toMatchObject({ outcome: "noop", reason: "not_called" });
      expect(finalStatus).toBe("serving");
      expect(dispatched).toHaveLength(0);
    } else {
      expect(skipOutcome).toMatchObject({ outcome: "missed" });
      expect(finalStatus).toBe("missed");
      expect(dispatched).toHaveLength(1);
    }
  });

  it("keeps Missed committed and logs sanitized diagnostics when EV-05 sender throws", async () => {
    const seeded = await seedCalledQueue();
    const entries: StructuredLogEntry[] = [];
    const logger = createStructuredLogger({
      component: "timer-worker-test",
      sink: (entry) => entries.push(entry),
    });

    const res = await executeAutoSkipGraceTimer(
      {
        db,
        logger,
        now: () => seeded.graceExpiresAt,
        sendMissedAlert: async () => {
          throw new Error("FCM failed for nour.secret@example.com with Bearer eyJhbGciOiJIUzI1NiJ9.aaa.bbb");
        },
      },
      seeded.payload,
    );

    expect(res).toMatchObject({ outcome: "missed" });
    expect((await seeded.ticketRef.get()).get("status")).toBe("missed");
    expect((await seeded.statsRef.get()).get("missedCount")).toBe(1);

    expect(entries).toHaveLength(1);
    const serialized = JSON.stringify(entries[0]);
    expect(serialized).not.toContain("nour.secret@example.com");
    expect(serialized).not.toContain("eyJhbGciOiJIUzI1NiJ9");
    expect(serialized).not.toContain(seeded.callNonce);
    expect(entries[0]?.event).toBe("ev05_alert_dispatch_failed");
  });

  it("handles real autoSkipGraceTimer Gen 2 endpoint HTTP requests on the emulator", async () => {
    const seeded = await seedCalledQueue();
    const url = `http://${env.functions.raw}/${env.projectId}/europe-west3/autoSkipGraceTimer`;

    // Malformed payload -> 400
    const badRes = await fetch(url, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ data: { orgId: seeded.orgId, callNonce: "bad" } }),
    });
    expect(badRes.status).toBe(400);

    // Valid payload -> 204 and transitions to missed
    const okRes = await fetch(url, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ data: seeded.payload }),
    });
    expect(okRes.status).toBe(204);
    expect((await seeded.ticketRef.get()).get("status")).toBe("missed");

    // Duplicate delivery -> 204 no-op
    const dupRes = await fetch(url, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ data: seeded.payload }),
    });
    expect(dupRes.status).toBe(204);
    expect((await seeded.statsRef.get()).get("missedCount")).toBe(1);
  });

  it("rejects premature delivery retryably without skipping, then succeeds at exact grace expiry and +15s boundary (NFR-05)", async () => {
    const earlySeed = await seedCalledQueue();
    const dispatched: TicketMissedAlertEvent[] = [];
    let caught: unknown;
    try {
      await executeAutoSkipGraceTimer(
        {
          db,
          now: () => new Date(earlySeed.graceExpiresAt.getTime() - 10_000),
          sendMissedAlert: (event) => {
            dispatched.push(event);
          },
        },
        earlySeed.payload,
      );
    } catch (err) {
      caught = err;
    }
    expect(caught).toMatchObject({
      code: "aborted",
      details: { errorCode: "conflict_retry" },
    });
    expect((await earlySeed.ticketRef.get()).get("status")).toBe("called");
    expect(dispatched).toHaveLength(0);

    // Exact expiry (delta = 0ms) succeeds
    const exactRes = await executeAutoSkipGraceTimer(
      {
        db,
        now: () => earlySeed.graceExpiresAt,
        sendMissedAlert: (event) => {
          dispatched.push(event);
        },
      },
      earlySeed.payload,
    );
    expect(exactRes).toMatchObject({ outcome: "missed" });
    expect(dispatched).toHaveLength(1);

    // Exact +15s boundary (delta = 15000ms) succeeds
    const plus15Seed = await seedCalledQueue();
    const plus15At = new Date(plus15Seed.graceExpiresAt.getTime() + 15_000);
    const plus15Res = await executeAutoSkipGraceTimer(
      { db, now: () => plus15At },
      plus15Seed.payload,
    );
    expect(plus15Res).toMatchObject({ outcome: "missed" });
    expect(
      Math.abs(plus15At.getTime() - plus15Seed.graceExpiresAt.getTime()),
    ).toBe(15_000);
  });

  it("keeps a draining Queue open if its public projection is missing", async () => {
    const seeded = await seedCalledQueue({ queueStatus: "draining", waitingTicketIds: [] });
    await seeded.projRef.delete();

    const res = await executeAutoSkipGraceTimer(
      { db, now: () => seeded.graceExpiresAt },
      seeded.payload,
    );
    expect(res).toMatchObject({ outcome: "missed", queueClosed: false });
    expect((await seeded.queueRef.get()).get("status")).toBe("draining");
  });
});
