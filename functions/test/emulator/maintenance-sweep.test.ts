import { deleteApp, initializeApp, type App } from "firebase-admin/app";
import { getFirestore, Timestamp, type Firestore } from "firebase-admin/firestore";
import { afterAll, afterEach, beforeAll, describe, expect, it } from "vitest";
import { randomUUID } from "node:crypto";
import {
  executeHourlyMaintenanceSweep,
  RATE_LIMIT_RETENTION_MS,
  RETENTION_30_DAYS_MS,
  RETENTION_365_DAYS_MS,
  STUCK_SERVING_THRESHOLD_MS,
  type QueueClosedCanceledAlertEvent,
} from "../../src/scheduled";
import {
  createStructuredLogger,
  getCairoDateTimeInfo,
  getStaffReadableUntilForCairoDate,
  type StructuredLogEntry,
} from "../../src/shared";
import { assertIsolatedEmulatorEnv, type IsolatedEmulatorEnv } from "./guard";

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

async function seedQueueWithProjection(params: {
  readonly orgId?: string;
  readonly queueId?: string;
  readonly status?: "open" | "paused" | "draining" | "closed";
  readonly archived?: boolean;
  readonly sessionId?: string | null;
  readonly activeTicketId?: string | null;
  readonly activeTicketStatus?: "called" | "serving" | null;
  readonly activeTicketNumber?: string | null;
  readonly waitingTicketIds?: readonly string[];
  readonly lastSequenceNumber?: number;
  readonly countedSessionTickets?: number;
  readonly rollingValidServiceSeconds?: readonly number[];
  readonly effectiveAvgServiceMinutes?: number;
  readonly lastMidnightResetDateCairo?: string | null;
}) {
  const orgId = params.orgId ?? uid("org");
  const queueId = params.queueId ?? uid("que");
  const sessionId = params.sessionId === undefined ? `ses_${uid("s")}` : params.sessionId;
  const now = new Date("2026-12-17T12:00:00Z");

  const queueRef = track(db.doc(`queues/${queueId}`));
  const projRef = track(db.doc(`publicQueueProjections/${queueId}`));

  await queueRef.set({
    queueId,
    orgId,
    nameAr: "شباك",
    nameEn: "Window",
    prefix: "A",
    fallbackCode: "K7M4P9",
    qrUrl: "https://dawr-staging.web.app/q/K7M4P9",
    status: params.status ?? "open",
    archived: params.archived ?? false,
    defaultServiceMinutes: 5,
    alertThreshold: 2,
    graceTimerMinutes: 3,
    capacityCap: 500,
    effectiveAvgServiceMinutes: params.effectiveAvgServiceMinutes ?? 5.5,
    currentSessionId: sessionId,
    assignedStaffUids: [],
    rollingValidServiceSeconds: [...(params.rollingValidServiceSeconds ?? [300, 360, 330])],
    lastSequenceNumber: params.lastSequenceNumber ?? 10,
    countedSessionTickets: params.countedSessionTickets ?? 5,
    activeTicketId: params.activeTicketId ?? null,
    activeTicketNumber: params.activeTicketNumber ?? null,
    activeTicketStatus: params.activeTicketStatus ?? null,
    ...(params.lastMidnightResetDateCairo != null
      ? { lastMidnightResetDateCairo: params.lastMidnightResetDateCairo }
      : {}),
    createdAt: Timestamp.fromDate(now),
    updatedAt: Timestamp.fromDate(now),
  });

  await projRef.set({
    queueId,
    orgId,
    orgNameAr: "مكتب",
    orgNameEn: "Office",
    queueNameAr: "شباك",
    queueNameEn: "Window",
    status: params.status ?? "open",
    sessionId,
    effectiveAvgServiceMinutes: params.effectiveAvgServiceMinutes ?? 5.5,
    capacityCap: 500,
    countedSessionTickets: params.countedSessionTickets ?? 5,
    waitingTicketIds: [...(params.waitingTicketIds ?? [])],
    nowServingNumber: params.activeTicketNumber ?? null,
    activeTicketStatus: params.activeTicketStatus ?? null,
    updatedAt: Timestamp.fromDate(now),
  });

  return { orgId, queueId, sessionId, queueRef, projRef };
}

async function seedTicket(params: {
  readonly ticketId?: string;
  readonly orgId: string;
  readonly queueId: string;
  readonly sessionId: string;
  readonly sequenceNumber: number;
  readonly status: "waiting" | "called" | "serving" | "completed" | "canceled";
  readonly isWalkIn?: boolean;
  readonly customerUid?: string | null;
  readonly joinedAt: Date;
  readonly servingStartedAt?: Date | null;
  readonly waitDurationSeconds?: number | null;
  readonly statsDateCairo?: string;
  readonly purgeAt?: Date | null;
}) {
  const ticketId = params.ticketId ?? uid("tkt");
  const isWalkIn = params.isWalkIn ?? false;
  const statsDateCairo =
    params.statsDateCairo ?? getCairoDateTimeInfo(params.joinedAt).dateCairo;
  const ref = track(db.doc(`tickets/${ticketId}`));
  await ref.set({
    ticketId,
    queueId: params.queueId,
    orgId: params.orgId,
    sessionId: params.sessionId,
    orgNameAr: "مكتب",
    orgNameEn: "Office",
    queueNameAr: "شباك",
    queueNameEn: "Window",
    ticketNumber: `A-${String(params.sequenceNumber).padStart(3, "0")}`,
    sequenceNumber: params.sequenceNumber,
    isWalkIn,
    customerUid: isWalkIn ? null : (params.customerUid ?? uid("cust")),
    displayLabel: isWalkIn ? "Guest" : "Synthetic Customer",
    status: params.status,
    joinedAt: Timestamp.fromDate(params.joinedAt),
    calledAt:
      params.status === "called" || params.status === "serving"
        ? Timestamp.fromDate(params.joinedAt)
        : null,
    graceExpiresAt:
      params.status === "called"
        ? Timestamp.fromMillis(params.joinedAt.getTime() + 180_000)
        : null,
    servingStartedAt: params.servingStartedAt ? Timestamp.fromDate(params.servingStartedAt) : null,
    completedAt: params.status === "completed" ? Timestamp.fromDate(params.joinedAt) : null,
    finalizedAt:
      params.status === "completed" || params.status === "canceled"
        ? Timestamp.fromDate(params.joinedAt)
        : null,
    waitDurationSeconds: params.waitDurationSeconds ?? null,
    serviceDurationSeconds: null,
    reviewed: false,
    callNonce: params.status === "called" ? randomUUID() : null,
    approachingAlertSent: false,
    statsDateCairo,
    purgeAt: params.purgeAt ? Timestamp.fromDate(params.purgeAt) : null,
  });
  return { ticketId, ref, statsDateCairo };
}

async function seedManyTicketsBatch(
  count: number,
  params: {
    readonly orgId: string;
    readonly queueId: string;
    readonly sessionId: string;
    readonly joinedAt: Date;
    readonly statsDateCairo: string;
  },
): Promise<string[]> {
  const ids: string[] = [];
  for (let start = 0; start < count; start += 400) {
    const batch = db.batch();
    const end = Math.min(count, start + 400);
    for (let i = start; i < end; i++) {
      const ticketId = `tkt_bulk_${params.sessionId}_${String(i + 1).padStart(4, "0")}`;
      const ref = track(db.doc(`tickets/${ticketId}`));
      ids.push(ticketId);
      batch.set(ref, {
        ticketId,
        queueId: params.queueId,
        orgId: params.orgId,
        sessionId: params.sessionId,
        orgNameAr: "مكتب",
        orgNameEn: "Office",
        queueNameAr: "شباك",
        queueNameEn: "Window",
        ticketNumber: `A-${String(i + 1).padStart(3, "0")}`,
        sequenceNumber: i + 1,
        isWalkIn: false,
        customerUid: `cust_${i + 1}`,
        displayLabel: `Customer ${i + 1}`,
        status: i === count - 1 ? "called" : "waiting",
        joinedAt: Timestamp.fromDate(params.joinedAt),
        calledAt: i === count - 1 ? Timestamp.fromDate(params.joinedAt) : null,
        graceExpiresAt:
          i === count - 1 ? Timestamp.fromMillis(params.joinedAt.getTime() + 180_000) : null,
        servingStartedAt: null,
        completedAt: null,
        finalizedAt: null,
        waitDurationSeconds: null,
        serviceDurationSeconds: null,
        reviewed: false,
        callNonce: i === count - 1 ? randomUUID() : null,
        approachingAlertSent: false,
        statsDateCairo: params.statsDateCairo,
        purgeAt: null,
      });
    }
    await batch.commit();
  }
  return ids;
}

beforeAll(() => {
  env = assertIsolatedEmulatorEnv();
  app = initializeApp({ projectId: env.projectId }, uid("ev02"));
  db = getFirestore(app);
});

afterEach(async () => {
  while (createdPaths.length > 0) {
    const batch = db.batch();
    const chunk = createdPaths.splice(0, 400);
    for (const path of chunk) {
      batch.delete(db.doc(path));
    }
    await batch.commit().catch(() => {});
  }
});

afterAll(async () => {
  if (app) {
    await deleteApp(app);
  }
});

describe("EV-02 hourly stuck Serving auto-close (AD-03, TR-05, R-13)", () => {
  it("auto-closes Serving Tickets at exact 4h threshold, leaves 4h-1ms untouched, updates wait/hour/autoClosedCount, and excludes ETA/duration/completion", async () => {
    const sweepNow = new Date("2026-12-17T14:00:00Z"); // 16:00 Cairo (non-midnight)
    const exactFourHoursAgo = new Date(sweepNow.getTime() - STUCK_SERVING_THRESHOLD_MS); // 10:00Z = 12:00 Cairo
    const justUnderFourHoursAgo = new Date(exactFourHoursAgo.getTime() + 1); // 3h59m59.999s
    const joinedAt = new Date(exactFourHoursAgo.getTime() - 15 * 60_000); // 15m wait (900s)

    const stuckTicketId = uid("tkt_stuck");
    const freshTicketId = uid("tkt_fresh");

    const stuckQueue = await seedQueueWithProjection({
      status: "draining",
      activeTicketId: stuckTicketId,
      activeTicketNumber: "A-001",
      activeTicketStatus: "serving",
      waitingTicketIds: [],
      rollingValidServiceSeconds: [300, 360, 330],
      effectiveAvgServiceMinutes: 5.5,
    });
    const stuckTicket = await seedTicket({
      ticketId: stuckTicketId,
      orgId: stuckQueue.orgId,
      queueId: stuckQueue.queueId,
      sessionId: stuckQueue.sessionId!,
      sequenceNumber: 1,
      status: "serving",
      joinedAt,
      servingStartedAt: exactFourHoursAgo,
      waitDurationSeconds: 900,
    });
    const statsRef = track(
      db.doc(`dailyQueueStats/${stuckQueue.queueId}_${stuckTicket.statsDateCairo}`),
    );

    const freshQueue = await seedQueueWithProjection({
      status: "open",
      activeTicketId: freshTicketId,
      activeTicketNumber: "A-002",
      activeTicketStatus: "serving",
      waitingTicketIds: [],
    });
    const freshTicket = await seedTicket({
      ticketId: freshTicketId,
      orgId: freshQueue.orgId,
      queueId: freshQueue.queueId,
      sessionId: freshQueue.sessionId!,
      sequenceNumber: 2,
      status: "serving",
      joinedAt: new Date(justUnderFourHoursAgo.getTime() - 60_000),
      servingStartedAt: justUnderFourHoursAgo,
      waitDurationSeconds: 60,
    });

    const summary = await executeHourlyMaintenanceSweep({
      db,
      now: () => sweepNow,
    });

    expect(summary.isMidnightHour).toBe(false);
    expect(summary.autoClosedStuckTickets).toBe(1);
    expect(summary.midnightResetQueues).toBe(0);

    // Stuck ticket auto-closed
    const stuckData = (await stuckTicket.ref.get()).data()!;
    expect(stuckData["status"]).toBe("completed_auto_closed");
    expect(stuckData["serviceDurationSeconds"]).toBeNull();
    expect(stuckData["waitDurationSeconds"]).toBe(900);
    expect(stuckData["completedAt"].toMillis()).toBe(sweepNow.getTime());
    expect(stuckData["finalizedAt"].toMillis()).toBe(sweepNow.getTime());
    expect(stuckData["purgeAt"].toMillis()).toBe(sweepNow.getTime() + RETENTION_365_DAYS_MS);

    // Slot released, empty drain closed, ETA untouched
    const stuckQueueData = (await stuckQueue.queueRef.get()).data()!;
    expect(stuckQueueData["activeTicketId"]).toBeNull();
    expect(stuckQueueData["status"]).toBe("closed");
    expect(stuckQueueData["rollingValidServiceSeconds"]).toEqual([300, 360, 330]);
    expect(stuckQueueData["effectiveAvgServiceMinutes"]).toBe(5.5);

    const stuckProj = (await stuckQueue.projRef.get()).data()!;
    expect(stuckProj["status"]).toBe("closed");
    expect(stuckProj["nowServingNumber"]).toBeNull();
    expect(stuckProj["activeTicketStatus"]).toBeNull();
    expect(stuckProj["effectiveAvgServiceMinutes"]).toBe(5.5);

    // Daily stats: counts wait, service-start Cairo hour ("12"), and autoClosedCount; excludes service duration and completion rate
    const stats = (await statsRef.get()).data()!;
    expect(stats["autoClosedCount"]).toBe(1);
    expect(stats["completedCount"]).toBe(0);
    expect(stats["totalWaitSeconds"]).toBe(900);
    expect(stats["waitSampleCount"]).toBe(1);
    expect(stats["totalValidServiceSeconds"]).toBe(0);
    expect(stats["validServiceSampleCount"]).toBe(0);
    expect(stats["hourlyCounts"]).toEqual({ "12": 1 });

    // 4h-1ms ticket remains Serving
    expect((await freshTicket.ref.get()).get("status")).toBe("serving");
    expect((await freshQueue.queueRef.get()).get("activeTicketId")).toBe(freshTicketId);

    // Replay is idempotent
    const replay = await executeHourlyMaintenanceSweep({ db, now: () => sweepNow });
    expect(replay.autoClosedStuckTickets).toBe(0);
    expect((await statsRef.get()).get("autoClosedCount")).toBe(1);
  });
});

describe("EV-02 Cairo midnight reset, DST, 400/401 batches, and reopened sessions", () => {
  it("runs only in Cairo hour 00, auto-closes even recent Serving, cancels Waiting/Called without cooldowns, and emits EV-07 only for app Customers", async () => {
    const midnightWinter = new Date("2026-12-17T22:00:00Z"); // 2026-12-18 00:00 EET (UTC+2)
    const beforeMidnight = new Date("2026-12-17T21:00:00Z"); // 23:00 EET
    const afterMidnight = new Date("2026-12-17T23:00:00Z"); // 01:00 EET

    const servingId = uid("tkt_srv");
    const waitingAppId = uid("tkt_wait_app");
    const waitingWalkInId = uid("tkt_wait_walk");
    const calledAppId = uid("tkt_called");

    const q = await seedQueueWithProjection({
      status: "paused",
      activeTicketId: servingId,
      activeTicketNumber: "A-001",
      activeTicketStatus: "serving",
      waitingTicketIds: [waitingAppId, waitingWalkInId, calledAppId],
      lastSequenceNumber: 4,
      countedSessionTickets: 4,
    });

    const recentServingStart = new Date(midnightWinter.getTime() - 5 * 60_000); // 23:55 Cairo Dec 17
    const tServing = await seedTicket({
      ticketId: servingId,
      orgId: q.orgId,
      queueId: q.queueId,
      sessionId: q.sessionId!,
      sequenceNumber: 1,
      status: "serving",
      joinedAt: new Date(recentServingStart.getTime() - 120_000),
      servingStartedAt: recentServingStart,
      waitDurationSeconds: 120,
      statsDateCairo: "2026-12-17",
    });
    const tWaitingApp = await seedTicket({
      ticketId: waitingAppId,
      orgId: q.orgId,
      queueId: q.queueId,
      sessionId: q.sessionId!,
      sequenceNumber: 2,
      status: "waiting",
      joinedAt: recentServingStart,
      statsDateCairo: "2026-12-17",
    });
    const tWaitingWalkIn = await seedTicket({
      ticketId: waitingWalkInId,
      orgId: q.orgId,
      queueId: q.queueId,
      sessionId: q.sessionId!,
      sequenceNumber: 3,
      status: "waiting",
      isWalkIn: true,
      joinedAt: recentServingStart,
      statsDateCairo: "2026-12-17",
    });
    const tCalled = await seedTicket({
      ticketId: calledAppId,
      orgId: q.orgId,
      queueId: q.queueId,
      sessionId: q.sessionId!,
      sequenceNumber: 4,
      status: "called",
      joinedAt: recentServingStart,
      statsDateCairo: "2026-12-17",
    });
    const statsRef = track(db.doc(`dailyQueueStats/${q.queueId}_2026-12-17`));

    // Hour 23 and hour 01 do NOT run midnight reset.
    expect((await executeHourlyMaintenanceSweep({ db, now: () => beforeMidnight })).isMidnightHour).toBe(false);
    expect((await executeHourlyMaintenanceSweep({ db, now: () => afterMidnight })).isMidnightHour).toBe(false);
    expect((await q.queueRef.get()).get("status")).toBe("paused");

    // Hour 00 runs midnight reset.
    const alerts: QueueClosedCanceledAlertEvent[] = [];
    const summary = await executeHourlyMaintenanceSweep({
      db,
      now: () => midnightWinter,
      sendCanceledAlert: (event) => {
        alerts.push(event);
      },
    });

    expect(summary.isMidnightHour).toBe(true);
    expect(summary.dateCairo).toBe("2026-12-18");
    expect(summary.midnightResetQueues).toBe(1);
    expect(summary.midnightAutoClosedServingTickets).toBe(1);
    expect(summary.midnightCanceledTickets).toBe(3);

    expect((await tServing.ref.get()).get("status")).toBe("completed_auto_closed");
    expect((await tWaitingApp.ref.get()).get("status")).toBe("canceled");
    expect((await tWaitingWalkIn.ref.get()).get("status")).toBe("canceled");
    const calledAfter = (await tCalled.ref.get()).data()!;
    expect(calledAfter["status"]).toBe("canceled");
    expect(calledAfter["callNonce"]).toBeNull();
    expect(calledAfter["graceExpiresAt"]).toBeNull();

    // Queue closed & counters reset; projection cleared
    expect((await q.queueRef.get()).data()).toMatchObject({
      status: "closed",
      lastSequenceNumber: 0,
      countedSessionTickets: 0,
      activeTicketId: null,
      activeTicketNumber: null,
      activeTicketStatus: null,
      lastMidnightResetDateCairo: "2026-12-18",
    });
    expect((await q.projRef.get()).data()).toMatchObject({
      status: "closed",
      countedSessionTickets: 0,
      waitingTicketIds: [],
      nowServingNumber: null,
      activeTicketStatus: null,
    });

    // Stats pinned to original Cairo date 2026-12-17
    const stats = (await statsRef.get()).data()!;
    expect(stats["autoClosedCount"]).toBe(1);
    expect(stats["canceledCount"]).toBe(3);
    expect(stats["hourlyCounts"]).toEqual({ "23": 1 });

    // No cooldowns written on midnight reset
    const cooldownSnap = await db.collection("rejoinCooldowns").get();
    expect(cooldownSnap.empty).toBe(true);

    // EV-07 emitted only for the 2 canceled app Customers (never walk-in or auto-closed Serving)
    expect(alerts).toHaveLength(2);
    expect(alerts.map((a) => a.ticketId).sort()).toEqual([waitingAppId, calledAppId].sort());
    for (const alert of alerts) {
      expect(alert.eventType).toBe("queue_closed_canceled");
      expect(alert.reason).toBe("midnight_reset");
    }
  });

  it("handles exact 400 and interrupted 401-ticket resets with per-batch stats and protects reopened sessions", async () => {
    const midnight = new Date("2026-12-17T22:00:00Z"); // 2026-12-18 00:00 EET
    const joinedAt = new Date("2026-12-17T20:00:00Z");

    // 400-ticket exact single-batch boundary
    const q400 = await seedQueueWithProjection({ status: "open", sessionId: uid("ses400") });
    await seedManyTicketsBatch(400, {
      orgId: q400.orgId,
      queueId: q400.queueId,
      sessionId: q400.sessionId!,
      joinedAt,
      statsDateCairo: "2026-12-17",
    });
    const stats400Ref = track(db.doc(`dailyQueueStats/${q400.queueId}_2026-12-17`));
    const q400Alerts: QueueClosedCanceledAlertEvent[] = [];

    const summary400 = await executeHourlyMaintenanceSweep({
      db,
      now: () => midnight,
      sendCanceledAlert: (event) => {
        q400Alerts.push(event);
      },
    });
    expect(summary400.midnightCanceledTickets).toBe(400);
    expect((await stats400Ref.get()).get("canceledCount")).toBe(400);
    expect(q400Alerts).toHaveLength(400);

    // 401-ticket interrupted reset + reopen protection (single open Queue so order is deterministic)
    const oldSession = uid("ses401_old");
    const q401 = await seedQueueWithProjection({ status: "open", sessionId: oldSession });
    await seedManyTicketsBatch(401, {
      orgId: q401.orgId,
      queueId: q401.queueId,
      sessionId: oldSession,
      joinedAt,
      statsDateCairo: "2026-12-17",
    });
    const stats401Ref = track(db.doc(`dailyQueueStats/${q401.queueId}_2026-12-17`));

    // Wrap runTransaction to interrupt right after q401 batch 1 commits (tx 1 = gate, tx 2 = batch 1).
    const q401Alerts: QueueClosedCanceledAlertEvent[] = [];
    const realRunTx = db.runTransaction.bind(db);
    const interruptingDb = new Proxy(db, {
      get(target, prop, receiver) {
        if (prop === "runTransaction") {
          return async <T>(fn: (tx: FirebaseFirestore.Transaction) => Promise<T>): Promise<T> => {
            if (q401Alerts.length === 400) {
              throw new Error("Simulated interruption on batch 2 for secret@example.com");
            }
            return realRunTx(fn);
          };
        }
        return Reflect.get(target, prop, receiver);
      },
    }) as Firestore;

    const logs: StructuredLogEntry[] = [];
    const logger = createStructuredLogger({
      component: "maintenance-test",
      sink: (entry) => logs.push(entry),
    });

    await expect(
      executeHourlyMaintenanceSweep({
        db: interruptingDb,
        logger,
        now: () => midnight,
        sendCanceledAlert: (event) => {
          q401Alerts.push(event);
        },
      }),
    ).rejects.toThrow(/Simulated interruption/);

    // Log scrubbed PII
    expect(JSON.stringify(logs)).not.toContain("secret@example.com");
    expect((await stats401Ref.get()).get("canceledCount")).toBe(400);
    expect(q401Alerts).toHaveLength(400);

    // Staff reopens q401 with a brand-new session BEFORE the interrupted sweep replays!
    const reopenedSession = uid("ses401_new");
    const reopenedTime = new Date(midnight.getTime() + 5 * 60_000);
    const reopenedWaitingId = uid("tkt_reopen_wait");
    const reopenedServingId = uid("tkt_reopen_srv");
    await q401.queueRef.update({
      status: "open",
      currentSessionId: reopenedSession,
      activeTicketId: reopenedServingId,
      activeTicketNumber: "A-001",
      activeTicketStatus: "serving",
      lastSequenceNumber: 2,
      countedSessionTickets: 2,
      updatedAt: Timestamp.fromDate(reopenedTime),
    });
    await q401.projRef.update({
      status: "open",
      sessionId: reopenedSession,
      waitingTicketIds: [reopenedWaitingId],
      nowServingNumber: "A-001",
      activeTicketStatus: "serving",
      countedSessionTickets: 2,
      updatedAt: Timestamp.fromDate(reopenedTime),
    });
    const reopenedServing = await seedTicket({
      ticketId: reopenedServingId,
      orgId: q401.orgId,
      queueId: q401.queueId,
      sessionId: reopenedSession,
      sequenceNumber: 1,
      status: "serving",
      joinedAt: reopenedTime,
      servingStartedAt: reopenedTime,
      statsDateCairo: "2026-12-18",
    });
    const reopenedWaiting = await seedTicket({
      ticketId: reopenedWaitingId,
      orgId: q401.orgId,
      queueId: q401.queueId,
      sessionId: reopenedSession,
      sequenceNumber: 2,
      status: "waiting",
      joinedAt: reopenedTime,
      statsDateCairo: "2026-12-18",
    });

    // Replay sweep during Cairo hour 00
    const replay = await executeHourlyMaintenanceSweep({
      db,
      now: () => new Date(midnight.getTime() + 10 * 60_000),
      sendCanceledAlert: (event) => {
        q401Alerts.push(event);
      },
    });

    // Leftover ticket #401 canceled; exact 401 total with zero double-counts
    expect(replay.midnightCanceledTickets).toBe(1);
    expect(replay.midnightResetQueues).toBe(0);
    expect((await stats401Ref.get()).get("canceledCount")).toBe(401);
    expect(q401Alerts).toHaveLength(401);

    // Reopened session completely protected!
    expect((await q401.queueRef.get()).get("status")).toBe("open");
    expect((await q401.queueRef.get()).get("currentSessionId")).toBe(reopenedSession);
    expect((await reopenedServing.ref.get()).get("status")).toBe("serving");
    expect((await reopenedWaiting.ref.get()).get("status")).toBe("waiting");
    expect((await q401.projRef.get()).get("waitingTicketIds")).toEqual([reopenedWaitingId]);
  });

  it("honors Africa/Cairo DST spring-forward and fall-back midnight transitions", async () => {
    // 2026 summer EEST (UTC+3): midnight 2026-06-15 00:00 Cairo = 2026-06-14T21:00:00Z
    const summerMidnight = new Date("2026-06-14T21:00:00Z");
    const summerPrevHour = new Date("2026-06-14T20:00:00Z"); // 23:00 EEST
    expect((await executeHourlyMaintenanceSweep({ db, now: () => summerPrevHour })).isMidnightHour).toBe(false);
    const summerRes = await executeHourlyMaintenanceSweep({ db, now: () => summerMidnight });
    expect(summerRes.isMidnightHour).toBe(true);
    expect(summerRes.dateCairo).toBe("2026-06-15");

    // Fall-back day 2026-10-29 -> 2026-10-30 EET (UTC+2): midnight 2026-10-30 00:00 Cairo = 2026-10-29T22:00:00Z
    const fallBack21Z = new Date("2026-10-29T21:00:00Z"); // 23:00 EET after fallback
    const fallBack22Z = new Date("2026-10-29T22:00:00Z"); // 00:00 EET Oct 30
    expect((await executeHourlyMaintenanceSweep({ db, now: () => fallBack21Z })).isMidnightHour).toBe(false);
    const fallBackRes = await executeHourlyMaintenanceSweep({ db, now: () => fallBack22Z });
    expect(fallBackRes.isMidnightHour).toBe(true);
    expect(fallBackRes.dateCairo).toBe("2026-10-30");

    // Verify staffReadableUntil on DST spring-forward day (2026-04-24) is exact UTC+2->UTC+3 boundary
    const dayEndSpring = getStaffReadableUntilForCairoDate("2026-04-24");
    expect(getCairoDateTimeInfo(new Date(dayEndSpring.getTime() - 1)).dateCairo).toBe("2026-04-24");
    expect(getCairoDateTimeInfo(dayEndSpring).dateCairo).toBe("2026-04-25");
  });
});

describe("EV-02 retention purges (standard deletes, exact boundaries, >400 batches, preserved records)", () => {
  it("keeps records 1ms before expiry, deletes at expiry, preserves audit stubs and independent Ticket retention", async () => {
    const midnight = new Date("2026-12-17T22:00:00Z"); // 2026-12-18 00:00 EET
    const justBefore = Timestamp.fromMillis(midnight.getTime() + 1); // expiry is 1ms in future during sweep
    const exactNow = Timestamp.fromMillis(midnight.getTime());

    // DB-05 & DB-06 invites
    const pendingKeepCode = "KEEP2345";
    const pendingExpCode = "EXPI2345";
    const invKeepRef = track(db.doc(`staffInvites/${uid("inv_keep")}`));
    const invKeepCodeRef = track(db.doc(`inviteCodes/${pendingKeepCode}`));
    const invExpRef = track(db.doc(`staffInvites/${uid("inv_exp")}`));
    const invExpCodeRef = track(db.doc(`inviteCodes/${pendingExpCode}`));
    const invPurgeKeepRef = track(db.doc(`staffInvites/${uid("inv_pkeep")}`));
    const invPurgeDelRef = track(db.doc(`staffInvites/${uid("inv_pdel")}`));
    const staffActiveRef = track(db.doc(`staffMembers/${uid("org")}_${uid("staff")}`));

    await invKeepRef.set({
      inviteId: invKeepRef.id, orgId: "org1", inviteCode: pendingKeepCode,
      email: null, assignedQueueIds: ["q1"], status: "pending",
      expiresAt: justBefore, purgeAt: Timestamp.fromMillis(midnight.getTime() + RETENTION_30_DAYS_MS),
      createdAt: exactNow, updatedAt: exactNow,
    });
    await invKeepCodeRef.set({ inviteCode: pendingKeepCode, inviteId: invKeepRef.id, orgId: "org1", createdAt: exactNow });

    await invExpRef.set({
      inviteId: invExpRef.id, orgId: "org1", inviteCode: pendingExpCode,
      email: null, assignedQueueIds: ["q1"], status: "pending",
      expiresAt: exactNow, purgeAt: Timestamp.fromMillis(midnight.getTime() + RETENTION_30_DAYS_MS),
      createdAt: exactNow, updatedAt: exactNow,
    });
    await invExpCodeRef.set({ inviteCode: pendingExpCode, inviteId: invExpRef.id, orgId: "org1", createdAt: exactNow });

    await invPurgeKeepRef.set({
      inviteId: invPurgeKeepRef.id, orgId: "org1", inviteCode: "OLD12345",
      email: null, assignedQueueIds: ["q1"], status: "revoked",
      expiresAt: exactNow, purgeAt: justBefore, createdAt: exactNow, updatedAt: exactNow,
    });
    await invPurgeDelRef.set({
      inviteId: invPurgeDelRef.id, orgId: "org1", inviteCode: "OLD67890",
      email: null, assignedQueueIds: ["q1"], status: "redeemed",
      expiresAt: exactNow, purgeAt: exactNow, createdAt: exactNow, updatedAt: exactNow,
    });
    await staffActiveRef.set({ orgId: "org1", uid: "staff1", displayName: "Staff", memberRole: "staff", assignedQueueIds: ["q1"], joinedAt: exactNow, updatedAt: exactNow });

    // DB-10 tickets (independent of Org) & DB-13 review on active org
    const tktKeepRef = track(db.doc(`tickets/${uid("tkt_keep")}`));
    const tktDelRef = track(db.doc(`tickets/${uid("tkt_del")}`));
    const activeReviewRef = track(db.doc(`reviews/${uid("rev_active")}`));
    await tktKeepRef.set({ status: "completed", purgeAt: justBefore, orgId: "org_active" });
    await tktDelRef.set({ status: "completed", purgeAt: exactNow, orgId: "org_active" });
    await activeReviewRef.set({ orgId: "org_active", queueId: "q1", ticketId: tktDelRef.id, rating: 5, createdAt: exactNow });

    // DB-12 daily stats
    const statKeepRef = track(db.doc(`dailyQueueStats/${uid("q")}_2025-12-18`));
    const statDelRef = track(db.doc(`dailyQueueStats/${uid("q")}_2025-12-17`));
    await statKeepRef.set({ orgId: "org_active", purgeAt: justBefore });
    await statDelRef.set({ orgId: "org_active", purgeAt: exactNow });

    // DB-03 soft-deleted org (1 kept, 1 due for 30-day child purge)
    const delOrgId = uid("org_del");
    const keepOrgId = uid("org_del_keep");
    const delOrgRef = track(db.doc(`organizations/${delOrgId}`));
    const keepOrgRef = track(db.doc(`organizations/${keepOrgId}`));
    const delOrgArchQueue = track(db.doc(`queues/${uid("q_arch")}`));
    const delOrgStat = track(db.doc(`dailyQueueStats/${uid("s_del")}`));
    const delOrgReview = track(db.doc(`reviews/${uid("r_del")}`));
    const delOrgTicket = track(db.doc(`tickets/${uid("t_delorg")}`));
    const keepOrgReview = track(db.doc(`reviews/${uid("r_keep")}`));

    await delOrgRef.set({ orgId: delOrgId, deletedAt: Timestamp.fromMillis(midnight.getTime() - RETENTION_30_DAYS_MS), purgeChildrenAt: exactNow });
    await keepOrgRef.set({ orgId: keepOrgId, deletedAt: Timestamp.fromMillis(midnight.getTime() - RETENTION_30_DAYS_MS + 1), purgeChildrenAt: justBefore });
    await delOrgArchQueue.set({ orgId: delOrgId, archived: true, status: "closed" });
    await delOrgStat.set({ orgId: delOrgId, purgeAt: Timestamp.fromMillis(midnight.getTime() + RETENTION_365_DAYS_MS) });
    await delOrgReview.set({ orgId: delOrgId, rating: 4 });
    await delOrgTicket.set({ orgId: delOrgId, status: "completed", purgeAt: Timestamp.fromMillis(midnight.getTime() + 300 * 86_400_000) });
    await keepOrgReview.set({ orgId: keepOrgId, rating: 5 });

    // DB-11 cooldowns
    const cdKeepRef = track(db.doc(`rejoinCooldowns/${uid("u")}_q1`));
    const cdDelRef = track(db.doc(`rejoinCooldowns/${uid("u")}_q2`));
    await cdKeepRef.set({ uid: "u", queueId: "q1", expiresAt: justBefore });
    await cdDelRef.set({ uid: "u", queueId: "q2", expiresAt: exactNow });

    // DB-14 rate limits (24h inactivity)
    const rlKeepRef = track(db.doc(`rateLimits/${uid("u")}_lookupQueue`));
    const rlDelRef = track(db.doc(`rateLimits/${uid("u")}_joinQueue`));
    await rlKeepRef.set({ updatedAt: Timestamp.fromMillis(midnight.getTime() - RATE_LIMIT_RETENTION_MS + 1) });
    await rlDelRef.set({ updatedAt: Timestamp.fromMillis(midnight.getTime() - RATE_LIMIT_RETENTION_MS) });

    // DB-15 idempotency keys (updatedAt later than createdAt MUST NOT extend expiresAt)
    const idemKeepRef = track(db.doc(`idempotencyKeys/${uid("u")}_1`));
    const idemDelRef = track(db.doc(`idempotencyKeys/${uid("u")}_2`));
    await idemKeepRef.set({ expiresAt: justBefore, createdAt: exactNow, updatedAt: null });
    await idemDelRef.set({
      expiresAt: exactNow,
      createdAt: Timestamp.fromMillis(midnight.getTime() - 86_400_000),
      updatedAt: Timestamp.fromMillis(midnight.getTime() - 86_400_000 + 5_000),
    });

    const summary = await executeHourlyMaintenanceSweep({ db, now: () => midnight });

    expect(summary.expiredInvitesFlipped).toBe(1);
    expect(summary.deletedInviteCodes).toBe(1);
    expect(summary.purgedInvites).toBe(1);
    expect(summary.purgedTickets).toBe(1);
    expect(summary.purgedDailyStats).toBe(1);
    expect(summary.purgedDeletedOrgQueues).toBe(1);
    expect(summary.purgedDeletedOrgStats).toBe(1);
    expect(summary.purgedDeletedOrgReviews).toBe(1);
    expect(summary.purgedDeletedOrgsCleared).toBe(1);
    expect(summary.purgedCooldowns).toBe(1);
    expect(summary.purgedRateLimits).toBe(1);
    expect(summary.purgedIdempotencyKeys).toBe(1);

    // Invites & lookup codes
    expect((await invKeepRef.get()).get("status")).toBe("pending");
    expect((await invKeepCodeRef.get()).exists).toBe(true);
    expect((await invExpRef.get()).get("status")).toBe("expired");
    expect((await invExpCodeRef.get()).exists).toBe(false);
    expect((await invPurgeKeepRef.get()).exists).toBe(true);
    expect((await invPurgeDelRef.get()).exists).toBe(false);
    expect((await staffActiveRef.get()).exists).toBe(true);

    // Tickets, stats, active review
    expect((await tktKeepRef.get()).exists).toBe(true);
    expect((await tktDelRef.get()).exists).toBe(false);
    expect((await activeReviewRef.get()).exists).toBe(true);
    expect((await statKeepRef.get()).exists).toBe(true);
    expect((await statDelRef.get()).exists).toBe(false);

    // Deleted Org children purged, audit stub preserved, Tickets retained independently
    expect((await delOrgArchQueue.get()).exists).toBe(false);
    expect((await delOrgStat.get()).exists).toBe(false);
    expect((await delOrgReview.get()).exists).toBe(false);
    const stub = (await delOrgRef.get()).data()!;
    expect(stub["deletedAt"]).not.toBeNull();
    expect(stub["purgeChildrenAt"]).toBeNull();
    expect((await delOrgTicket.get()).exists).toBe(true);
    expect((await keepOrgRef.get()).get("purgeChildrenAt")).not.toBeNull();
    expect((await keepOrgReview.get()).exists).toBe(true);

    // Ephemeral controls
    expect((await cdKeepRef.get()).exists).toBe(true);
    expect((await cdDelRef.get()).exists).toBe(false);
    expect((await rlKeepRef.get()).exists).toBe(true);
    expect((await rlDelRef.get()).exists).toBe(false);
    expect((await idemKeepRef.get()).exists).toBe(true);
    expect((await idemDelRef.get()).exists).toBe(false);
  });

  it("purges more than 400 expired documents across bounded batches", async () => {
    const midnight = new Date("2026-12-17T22:00:00Z");
    const expiredTs = Timestamp.fromMillis(midnight.getTime() - 1000);
    const batch1 = db.batch();
    for (let i = 0; i < 400; i++) {
      const ref = track(db.doc(`rejoinCooldowns/bulk_cd_${i}`));
      batch1.set(ref, { uid: `u${i}`, queueId: "q1", expiresAt: expiredTs });
    }
    await batch1.commit();
    const batch2 = db.batch();
    for (let i = 400; i < 405; i++) {
      const ref = track(db.doc(`rejoinCooldowns/bulk_cd_${i}`));
      batch2.set(ref, { uid: `u${i}`, queueId: "q1", expiresAt: expiredTs });
    }
    await batch2.commit();

    const summary = await executeHourlyMaintenanceSweep({ db, now: () => midnight });
    expect(summary.purgedCooldowns).toBe(405);
    expect((await db.collection("rejoinCooldowns").get()).empty).toBe(true);
  });

  it("preserves stats, reviews, and purgeChildrenAt when a soft-deleted Org still has an unarchived Queue", async () => {
    const midnight = new Date("2026-12-17T22:00:00Z");
    const exactNow = Timestamp.fromMillis(midnight.getTime());
    const orgId = uid("org_anom");
    const orgRef = track(db.doc(`organizations/${orgId}`));
    const unarchQueueRef = track(db.doc(`queues/${uid("q_unarch")}`));
    const statRef = track(db.doc(`dailyQueueStats/${uid("s_anom")}`));
    const reviewRef = track(db.doc(`reviews/${uid("r_anom")}`));

    await orgRef.set({
      orgId,
      deletedAt: Timestamp.fromMillis(midnight.getTime() - RETENTION_30_DAYS_MS),
      purgeChildrenAt: exactNow,
    });
    await unarchQueueRef.set({ orgId, archived: false, status: "closed" });
    await statRef.set({ orgId, purgeAt: Timestamp.fromMillis(midnight.getTime() + RETENTION_365_DAYS_MS) });
    await reviewRef.set({ orgId, rating: 5 });

    const logs: StructuredLogEntry[] = [];
    const logger = createStructuredLogger({
      component: "maintenance-test",
      sink: (entry) => logs.push(entry),
    });

    const summary = await executeHourlyMaintenanceSweep({ db, logger, now: () => midnight });
    expect(summary.purgedDeletedOrgQueues).toBe(0);
    expect(summary.purgedDeletedOrgStats).toBe(0);
    expect(summary.purgedDeletedOrgReviews).toBe(0);
    expect(summary.purgedDeletedOrgsCleared).toBe(0);

    expect((await unarchQueueRef.get()).exists).toBe(true);
    expect((await statRef.get()).exists).toBe(true);
    expect((await reviewRef.get()).exists).toBe(true);
    expect((await orgRef.get()).get("purgeChildrenAt")).not.toBeNull();
    expect(logs.some((e) => e.event === "deleted_org_has_unarchived_queues")).toBe(true);
  });
});
