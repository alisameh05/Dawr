import { randomUUID } from "node:crypto";
import { deleteApp, initializeApp, type App } from "firebase-admin/app";
import { getAuth, type Auth } from "firebase-admin/auth";
import { getFirestore, Timestamp, type Firestore } from "firebase-admin/firestore";
import { HttpsError } from "firebase-functions/v2/https";
import { afterAll, afterEach, beforeAll, describe, expect, it } from "vitest";
import { createEv03AlertDispatcher } from "../../src/commands/account/ev03-dispatcher";
import { QueueJoinService } from "../../src/commands/queue-join/service";
import { QueueSessionsService } from "../../src/commands/queue-sessions/service";
import { executeCancelTicket } from "../../src/commands/ticket-cancellation/service";
import {
  TicketService,
  type CapturedAutoSkipTask,
} from "../../src/commands/ticket-service/service";
import type { FcmMessagingLike, QueueAlertMessage } from "../../src/integrations";
import { executeHourlyMaintenanceSweep } from "../../src/scheduled/maintenance";
import {
  createStructuredLogger,
  generateQueueFallbackCode,
  getCairoDateString,
  getCairoHourKey,
  getStaffReadableUntilForCairoDate,
  isLowercaseUuidV4,
  type Language,
  type QueueStatus,
  type StructuredLogEntry,
} from "../../src/shared";
import { executeAutoSkipGraceTimer } from "../../src/timers/auto-skip";
import { createTimerAlertSenders } from "../../src/timers/alerts";
import { createMaintenanceAlertSenders } from "../../src/scheduled/alerts";
import { assertIsolatedEmulatorEnv, type IsolatedEmulatorEnv } from "./guard";

const RETENTION_365_DAYS_MS = 365 * 24 * 60 * 60 * 1000;
const run = randomUUID().slice(0, 10);
const password = "tsSyntheticPassword123!";
const origin = "http://127.0.0.1:5000";

interface FakeFcmRecorder {
  readonly messages: QueueAlertMessage[];
  readonly messaging: FcmMessagingLike;
  clear(): void;
  setFailure(err: Error | null): void;
}

function createFakeFcm(): FakeFcmRecorder {
  const messages: QueueAlertMessage[] = [];
  let failure: Error | null = null;
  return {
    messages,
    messaging: {
      async send(message) {
        if (failure !== null) {
          throw failure;
        }
        messages.push(message);
        return `fake-fcm-${messages.length}`;
      },
    },
    clear() {
      messages.length = 0;
    },
    setFailure(err) {
      failure = err;
    },
  };
}

function expectHttpsDawrError(
  error: unknown,
  grpcCode: string,
  errorCode: string,
  params?: Record<string, unknown>,
) {
  expect(error).toBeInstanceOf(HttpsError);
  const httpsErr = error as HttpsError;
  expect(httpsErr.code).toBe(grpcCode);
  expect(httpsErr.details).toEqual({
    errorCode,
    ...(params !== undefined ? { params } : {}),
  });
}

describe("SPEC-2.3.4 Ticket Service, Adaptive ETA, Daily Stats & EV wiring (API-21 P0)", () => {
  let env: IsolatedEmulatorEnv;
  let app: App;
  let db: Firestore;
  let auth: Auth;
  let nextUser = 0;
  const users: string[] = [];
  const docPaths: string[] = [];

  const quietLogger = createStructuredLogger({
    component: "test-ticket-service",
    sink: () => undefined,
  });

  function trackPath(path: string): string {
    docPaths.push(path);
    return path;
  }

  async function createAccount(options: {
    role: "customer" | "service_provider";
    language?: Language;
    fcmToken?: string | null;
    orgId?: string | null;
    memberRole?: "admin" | "staff" | null;
    assignedQueueIds?: string[];
  }) {
    const uid = `ts-${run}-${nextUser++}`;
    const email = `${uid}@example.test`;
    const displayName = `TS User ${nextUser}`;
    const now = Timestamp.now();
    await auth.createUser({ uid, email, password, displayName, emailVerified: true });
    await auth.setCustomUserClaims(uid, { role: options.role });
    users.push(uid);

    const fcmToken = options.fcmToken === undefined ? `fcm-${uid}` : options.fcmToken;
    const batch = db.batch();
    batch.set(db.doc(trackPath(`users/${uid}`)), {
      uid,
      role: options.role,
      displayName,
      language: options.language ?? "en",
      orgId: options.orgId ?? null,
      memberRole: options.memberRole ?? null,
      assignedQueueIds: options.assignedQueueIds ?? [],
      hasFcmToken: fcmToken !== null,
      lastJoinAt: null,
      createdAt: now,
      updatedAt: now,
    });
    batch.set(db.doc(trackPath(`userPrivate/${uid}`)), {
      uid,
      fcmToken,
      updatedAt: now,
    });
    await batch.commit();
    return { uid, email, displayName, fcmToken };
  }

  async function seedOrgAndQueue(options?: {
    status?: QueueStatus;
    defaultServiceMinutes?: number;
    alertThreshold?: number;
    graceTimerMinutes?: number;
    capacityCap?: number | null;
    archived?: boolean;
    deletedAt?: Timestamp | null;
    rollingValidServiceSeconds?: number[];
    effectiveAvgServiceMinutes?: number;
    now?: Date;
  }) {
    const orgId = db.collection("organizations").doc().id;
    const queueId = db.collection("queues").doc().id;
    const sessionId = `ses_${db.collection("queues").doc().id}`;
    const fallbackCode = generateQueueFallbackCode();
    const now = options?.now ?? new Date("2026-12-20T10:00:00Z");
    const nowTs = Timestamp.fromDate(now);
    const defaultServiceMinutes = options?.defaultServiceMinutes ?? 5;
    const status = options?.status ?? "open";
    const rolling = options?.rollingValidServiceSeconds ?? [];
    const effectiveAvg = options?.effectiveAvgServiceMinutes ?? defaultServiceMinutes;
    const admin = await createAccount({
      role: "service_provider",
      orgId,
      memberRole: "admin",
    });

    const batch = db.batch();
    batch.set(db.doc(trackPath(`organizations/${orgId}`)), {
      orgId,
      nameAr: "مكتب الاختبار",
      nameEn: "Test Office",
      category: "service_center",
      adminUid: admin.uid,
      activeQueueCount: 1,
      staffCount: 0,
      activePrefixes: { A: queueId },
      deletedAt: options?.deletedAt ?? null,
      purgeChildrenAt: null,
      createdAt: nowTs,
      updatedAt: nowTs,
    });
    batch.set(db.doc(trackPath(`queues/${queueId}`)), {
      queueId,
      orgId,
      nameAr: "شباك الشهادات",
      nameEn: "Certificates Window",
      prefix: "A",
      fallbackCode,
      qrUrl: `${origin}/q/${fallbackCode}`,
      status,
      archived: options?.archived ?? false,
      defaultServiceMinutes,
      alertThreshold: options?.alertThreshold ?? 2,
      graceTimerMinutes: options?.graceTimerMinutes ?? 3,
      capacityCap: options?.capacityCap ?? null,
      effectiveAvgServiceMinutes: effectiveAvg,
      currentSessionId: status === "closed" ? null : sessionId,
      assignedStaffUids: [],
      rollingValidServiceSeconds: rolling,
      lastSequenceNumber: 0,
      countedSessionTickets: 0,
      activeTicketId: null,
      activeTicketNumber: null,
      activeTicketStatus: null,
      createdAt: nowTs,
      updatedAt: nowTs,
    });
    batch.set(db.doc(trackPath(`publicQueueProjections/${queueId}`)), {
      queueId,
      orgId,
      orgNameAr: "مكتب الاختبار",
      orgNameEn: "Test Office",
      queueNameAr: "شباك الشهادات",
      queueNameEn: "Certificates Window",
      status,
      sessionId: status === "closed" ? null : sessionId,
      effectiveAvgServiceMinutes: effectiveAvg,
      capacityCap: options?.capacityCap ?? null,
      countedSessionTickets: 0,
      waitingTicketIds: [],
      nowServingNumber: null,
      activeTicketStatus: null,
      updatedAt: nowTs,
    });
    batch.set(db.doc(trackPath(`queueCodes/${fallbackCode}`)), {
      fallbackCode,
      queueId,
      orgId,
      createdAt: nowTs,
    });
    await batch.commit();
    return { orgId, queueId, sessionId, fallbackCode, admin };
  }

  async function assignStaff(orgId: string, assignedQueueIds: string[]) {
    const staff = await createAccount({
      role: "service_provider",
      orgId,
      memberRole: "staff",
      assignedQueueIds,
    });
    const now = Timestamp.now();
    await db.doc(trackPath(`staffMembers/${orgId}_${staff.uid}`)).set({
      orgId,
      uid: staff.uid,
      displayName: staff.displayName,
      memberRole: "staff",
      assignedQueueIds,
      joinedAt: now,
      updatedAt: now,
    });
    for (const qId of assignedQueueIds) {
      const qRef = db.doc(`queues/${qId}`);
      const snap = await qRef.get();
      const existing = (snap.get("assignedStaffUids") as string[] | undefined) ?? [];
      await qRef.update({ assignedStaffUids: [...existing, staff.uid] });
    }
    return staff;
  }

  async function joinCustomer(
    fallbackCode: string,
    language: Language = "en",
    at: Date = new Date("2026-12-20T10:00:00Z"),
  ) {
    const customer = await createAccount({ role: "customer", language });
    const joinService = new QueueJoinService({
      db,
      hostingOrigin: origin,
      now: () => at,
    });
    const joined = await joinService.join(customer.uid, {
      codeOrUrl: fallbackCode,
    });
    trackPath(`tickets/${joined.ticket.ticketId}`);
    trackPath(`rateLimits/${customer.uid}_joinQueue`);
    trackPath(`dailyQueueStats/${joined.ticket.queueId}_${getCairoDateString(at)}`);
    return { customer, ticket: joined.ticket };
  }

  async function addWalkIn(
    orgId: string,
    queueId: string,
    adminUid: string,
    label: string | null = "Walk-in guest",
    at: Date = new Date("2026-12-20T10:00:00Z"),
  ) {
    const requestId = randomUUID().toLowerCase();
    const sessions = new QueueSessionsService({
      db,
      now: () => at,
      logger: quietLogger,
    });
    const res = await sessions.addWalkInTicket(
      { uid: adminUid, role: "service_provider" },
      { requestId, orgId, queueId, walkInLabel: label },
    );
    trackPath(`tickets/${res.ticket.ticketId}`);
    trackPath(`idempotencyKeys/${adminUid}_${requestId}`);
    trackPath(`dailyQueueStats/${queueId}_${getCairoDateString(at)}`);
    return res.ticket;
  }

  function makeTicketService(options: {
    clock: { now: Date };
    fcm?: FakeFcmRecorder;
    capturedTasks?: CapturedAutoSkipTask[];
    enqueueError?: Error;
    logger?: ReturnType<typeof createStructuredLogger>;
  }) {
    return new TicketService({
      db,
      now: () => options.clock.now,
      logger: options.logger ?? quietLogger,
      ...(options.fcm !== undefined ? { messaging: options.fcm.messaging } : {}),
      enqueueAutoSkip: async (payload, taskOptions) => {
        if (options.enqueueError !== undefined) {
          throw options.enqueueError;
        }
        options.capturedTasks?.push({
          payload,
          scheduleTime: taskOptions.scheduleTime,
        });
      },
    });
  }

  beforeAll(() => {
    env = assertIsolatedEmulatorEnv();
    app = initializeApp({ projectId: env.projectId }, `ts-test-${run}`);
    db = getFirestore(app);
    auth = getAuth(app);
  });

  afterEach(async () => {
    while (docPaths.length > 0) {
      const path = docPaths.pop()!;
      await db.doc(path).delete().catch(() => {});
    }
    while (users.length > 0) {
      const uid = users.pop()!;
      await auth.deleteUser(uid).catch(() => {});
    }
  });

  afterAll(async () => {
    if (app) {
      await deleteApp(app);
    }
  });

  it("callNext enforces live auth, claims earliest waiting with fresh UUID v4 nonce & UTC expiry, replays DB-15 safely, schedules EV-01 and dispatches EV-04", async () => {
    const clock = { now: new Date("2026-12-20T10:00:00Z") };
    const fcm = createFakeFcm();
    const tasks: CapturedAutoSkipTask[] = [];
    const seeded = await seedOrgAndQueue({ graceTimerMinutes: 4, now: clock.now });
    const staff = await assignStaff(seeded.orgId, [seeded.queueId]);
    const otherStaff = await assignStaff(seeded.orgId, []);
    const customer1 = await joinCustomer(seeded.fallbackCode, "ar", clock.now);
    const walkIn2 = await addWalkIn(seeded.orgId, seeded.queueId, seeded.admin.uid, "Guest 2", clock.now);
    const service = makeTicketService({ clock, fcm, capturedTasks: tasks });

    // Unauthorized callers rejected
    await expect(
      service.advanceTicket(null, {
        orgId: seeded.orgId,
        queueId: seeded.queueId,
        action: "callNext",
        requestId: randomUUID().toLowerCase(),
      }),
    ).rejects.toSatisfy((e: unknown) => {
      expectHttpsDawrError(e, "unauthenticated", "unauthenticated");
      return true;
    });

    await expect(
      service.advanceTicket(
        { uid: customer1.customer.uid, role: "customer" },
        {
          orgId: seeded.orgId,
          queueId: seeded.queueId,
          action: "callNext",
          requestId: randomUUID().toLowerCase(),
        },
      ),
    ).rejects.toSatisfy((e: unknown) => {
      expectHttpsDawrError(e, "permission-denied", "forbidden_role");
      return true;
    });

    await expect(
      service.advanceTicket(
        { uid: otherStaff.uid, role: "service_provider" },
        {
          orgId: seeded.orgId,
          queueId: seeded.queueId,
          action: "callNext",
          requestId: randomUUID().toLowerCase(),
        },
      ),
    ).rejects.toSatisfy((e: unknown) => {
      expectHttpsDawrError(e, "permission-denied", "forbidden_org_access");
      return true;
    });

    // Valid callNext by assigned Staff
    const requestId = randomUUID().toLowerCase();
    trackPath(`idempotencyKeys/${staff.uid}_${requestId}`);
    const first = await service.advanceTicket(
      { uid: staff.uid, role: "service_provider" },
      {
        orgId: seeded.orgId,
        queueId: seeded.queueId,
        action: "callNext",
        requestId,
      },
    );

    expect(first.queueStatus).toBe("open");
    expect(first.effectiveAvgServiceMinutes).toBe(5);
    expect(first.ticket.ticketId).toBe(customer1.ticket.ticketId);
    expect(first.ticket.status).toBe("called");
    expect(first.ticket.calledAt).toBe("2026-12-20T10:00:00Z");
    expect(first.ticket.graceExpiresAt).toBe("2026-12-20T10:04:00Z");
    // Internal fields never leak on wire
    expect("callNonce" in first.ticket).toBe(false);
    expect("approachingAlertSent" in first.ticket).toBe(false);
    expect("statsDateCairo" in first.ticket).toBe(false);
    expect("purgeAt" in first.ticket).toBe(false);

    // Persisted Ticket, Queue, Projection, DB-15
    const ticketDoc = (await db.doc(`tickets/${customer1.ticket.ticketId}`).get()).data()!;
    const callNonce = ticketDoc["callNonce"] as string;
    expect(isLowercaseUuidV4(callNonce)).toBe(true);
    const queueDoc = (await db.doc(`queues/${seeded.queueId}`).get()).data()!;
    expect(queueDoc["activeTicketId"]).toBe(customer1.ticket.ticketId);
    expect(queueDoc["activeTicketNumber"]).toBe(customer1.ticket.ticketNumber);
    expect(queueDoc["activeTicketStatus"]).toBe("called");
    const projDoc = (await db.doc(`publicQueueProjections/${seeded.queueId}`).get()).data()!;
    expect(projDoc["waitingTicketIds"]).toEqual([walkIn2.ticketId]);
    expect(projDoc["nowServingNumber"]).toBe(customer1.ticket.ticketNumber);
    expect(projDoc["activeTicketStatus"]).toBe("called");

    const idemDoc = (await db.doc(`idempotencyKeys/${staff.uid}_${requestId}`).get()).data()!;
    expect(idemDoc["operation"]).toBe("callNext");
    expect(idemDoc["expiresAt"].toMillis()).toBe(clock.now.getTime() + 24 * 60 * 60 * 1000);
    expect(idemDoc["updatedAt"]).toBeNull();

    // Captured EV-01 task & EV-04 Arabic FCM message
    expect(tasks).toHaveLength(1);
    expect(tasks[0]!.payload).toEqual({
      orgId: seeded.orgId,
      queueId: seeded.queueId,
      ticketId: customer1.ticket.ticketId,
      callNonce,
      graceExpiresAt: "2026-12-20T10:04:00Z",
    });
    expect(tasks[0]!.scheduleTime.toISOString()).toBe("2026-12-20T10:04:00.000Z");

    expect(fcm.messages).toHaveLength(1);
    expect(fcm.messages[0]!.data.eventType).toBe("turn_called");
    expect(fcm.messages[0]!.data.ticketId).toBe(customer1.ticket.ticketId);
    expect(fcm.messages[0]!.data.graceExpiresAt).toBe("2026-12-20T10:04:00Z");
    expect(fcm.messages[0]!.notification.title).toContain(customer1.ticket.ticketNumber);
    expect(fcm.messages[0]!.notification.body).toContain("شباك الشهادات");
    expect(fcm.messages[0]!.notification.body).toContain("4 دقائق");

    // Replay returns exact cached snapshot without extra task or push
    clock.now = new Date("2026-12-20T10:00:30Z");
    const replay = await service.advanceTicket(
      { uid: staff.uid, role: "service_provider" },
      {
        orgId: seeded.orgId,
        queueId: seeded.queueId,
        action: "callNext",
        requestId,
      },
    );
    expect(replay).toEqual(first);
    expect(tasks).toHaveLength(1);
    expect(fcm.messages).toHaveLength(1);

    // Second distinct requestId fails with active_slot_occupied
    await expect(
      service.advanceTicket(
        { uid: seeded.admin.uid, role: "service_provider" },
        {
          orgId: seeded.orgId,
          queueId: seeded.queueId,
          action: "callNext",
          requestId: randomUUID().toLowerCase(),
        },
      ),
    ).rejects.toSatisfy((e: unknown) => {
      expectHttpsDawrError(e, "failed-precondition", "active_slot_occupied");
      return true;
    });

    // Removed Staff cannot replay their prior requestId (AD-05)
    await db.doc(`staffMembers/${seeded.orgId}_${staff.uid}`).delete();
    await expect(
      service.advanceTicket(
        { uid: staff.uid, role: "service_provider" },
        {
          orgId: seeded.orgId,
          queueId: seeded.queueId,
          action: "callNext",
          requestId,
        },
      ),
    ).rejects.toSatisfy((e: unknown) => {
      expectHttpsDawrError(e, "permission-denied", "forbidden_org_access");
      return true;
    });
  });

  it("callNext logs sanitized warning on EV-01 enqueue failure without rolling back, still sends EV-04, skips EV-04 for walk-in, and rejects empty queue", async () => {
    const clock = { now: new Date("2026-12-20T11:00:00Z") };
    const fcm = createFakeFcm();
    const entries: StructuredLogEntry[] = [];
    const logger = createStructuredLogger({
      component: "ts-log-test",
      sink: (entry) => entries.push(entry),
    });
    const seeded = await seedOrgAndQueue({ graceTimerMinutes: 2, now: clock.now });
    const appCust = await joinCustomer(seeded.fallbackCode, "en", clock.now);
    const walkIn = await addWalkIn(seeded.orgId, seeded.queueId, seeded.admin.uid, "Walk-in", clock.now);

    const failingTasksService = makeTicketService({
      clock,
      fcm,
      enqueueError: new Error("Cloud Tasks unavailable for secret@example.com"),
      logger,
    });

    const req1 = randomUUID().toLowerCase();
    trackPath(`idempotencyKeys/${seeded.admin.uid}_${req1}`);
    const called = await failingTasksService.advanceTicket(
      { uid: seeded.admin.uid, role: "service_provider" },
      { orgId: seeded.orgId, queueId: seeded.queueId, action: "callNext", requestId: req1 },
    );
    expect(called.ticket.status).toBe("called");
    // EV-04 still dispatched even when EV-01 enqueue failed
    expect(fcm.messages).toHaveLength(1);
    expect(fcm.messages[0]!.data.eventType).toBe("turn_called");
    expect(entries.some((e) => e.event === "ev01_schedule_failed")).toBe(true);
    expect(JSON.stringify(entries)).not.toContain("secret@example.com");

    // Skip app ticket -> releases slot, no auto-call next, emits EV-05
    fcm.clear();
    const skipped = await failingTasksService.advanceTicket(
      { uid: seeded.admin.uid, role: "service_provider" },
      { orgId: seeded.orgId, queueId: seeded.queueId, action: "skip", ticketId: appCust.ticket.ticketId },
    );
    expect(skipped.ticket.status).toBe("missed");
    expect(fcm.messages).toHaveLength(1);
    expect(fcm.messages[0]!.data.eventType).toBe("ticket_missed");
    expect((await db.doc(`queues/${seeded.queueId}`).get()).get("activeTicketId")).toBeNull();

    // Call walk-in -> no EV-04 push
    fcm.clear();
    const req2 = randomUUID().toLowerCase();
    trackPath(`idempotencyKeys/${seeded.admin.uid}_${req2}`);
    const calledWalkIn = await makeTicketService({ clock, fcm }).advanceTicket(
      { uid: seeded.admin.uid, role: "service_provider" },
      { orgId: seeded.orgId, queueId: seeded.queueId, action: "callNext", requestId: req2 },
    );
    expect(calledWalkIn.ticket.ticketId).toBe(walkIn.ticketId);
    expect(fcm.messages).toHaveLength(0);

    // Skip walk-in -> no EV-05 push
    await makeTicketService({ clock, fcm }).advanceTicket(
      { uid: seeded.admin.uid, role: "service_provider" },
      { orgId: seeded.orgId, queueId: seeded.queueId, action: "skip", ticketId: walkIn.ticketId },
    );
    expect(fcm.messages).toHaveLength(0);

    // Empty queue -> queue_empty
    await expect(
      makeTicketService({ clock, fcm }).advanceTicket(
        { uid: seeded.admin.uid, role: "service_provider" },
        { orgId: seeded.orgId, queueId: seeded.queueId, action: "callNext", requestId: randomUUID().toLowerCase() },
      ),
    ).rejects.toSatisfy((e: unknown) => {
      expectHttpsDawrError(e, "failed-precondition", "queue_empty");
      return true;
    });
  });

  it("races two concurrent callNext requests so only one claims the active slot", async () => {
    const clock = { now: new Date("2026-12-20T12:00:00Z") };
    const fcm = createFakeFcm();
    const tasks: CapturedAutoSkipTask[] = [];
    const seeded = await seedOrgAndQueue({ now: clock.now });
    const c1 = await joinCustomer(seeded.fallbackCode, "en", clock.now);
    await joinCustomer(seeded.fallbackCode, "en", new Date(clock.now.getTime() + 1000));
    const service = makeTicketService({ clock, fcm, capturedTasks: tasks });

    const reqA = randomUUID().toLowerCase();
    const reqB = randomUUID().toLowerCase();
    trackPath(`idempotencyKeys/${seeded.admin.uid}_${reqA}`);
    trackPath(`idempotencyKeys/${seeded.admin.uid}_${reqB}`);

    const results = await Promise.allSettled([
      service.advanceTicket(
        { uid: seeded.admin.uid, role: "service_provider" },
        { orgId: seeded.orgId, queueId: seeded.queueId, action: "callNext", requestId: reqA },
      ),
      service.advanceTicket(
        { uid: seeded.admin.uid, role: "service_provider" },
        { orgId: seeded.orgId, queueId: seeded.queueId, action: "callNext", requestId: reqB },
      ),
    ]);

    const fulfilled = results.filter((r) => r.status === "fulfilled");
    const rejected = results.filter((r) => r.status === "rejected");
    expect(fulfilled).toHaveLength(1);
    expect(rejected).toHaveLength(1);
    expect(fulfilled[0]!.value.ticket.ticketId).toBe(c1.ticket.ticketId);
    expectHttpsDawrError(rejected[0]!.reason, "failed-precondition", "active_slot_occupied");
    expect(tasks).toHaveLength(1);
    expect(fcm.messages).toHaveLength(1);
  });

  it("mirrors DR-15 Adaptive ETA across sessions, pins Cairo stats to joinedAt, counts servingStartedAt hours, and closes empty drain", async () => {
    const joinedAt = new Date("2026-12-20T21:50:00Z"); // 23:50 Cairo Dec 20
    const clock = { now: joinedAt };
    const fcm = createFakeFcm();
    const tasks: CapturedAutoSkipTask[] = [];
    const seeded = await seedOrgAndQueue({
      defaultServiceMinutes: 5,
      graceTimerMinutes: 3,
      now: joinedAt,
    });
    const service = makeTicketService({ clock, fcm, capturedTasks: tasks });
    const statsDate = getCairoDateString(joinedAt);
    expect(statsDate).toBe("2026-12-20");

    async function serveOne(serviceSeconds: number, startAt: Date) {
      clock.now = startAt;
      const req = randomUUID().toLowerCase();
      trackPath(`idempotencyKeys/${seeded.admin.uid}_${req}`);
      const called = await service.advanceTicket(
        { uid: seeded.admin.uid, role: "service_provider" },
        { orgId: seeded.orgId, queueId: seeded.queueId, action: "callNext", requestId: req },
      );
      const started = await service.advanceTicket(
        { uid: seeded.admin.uid, role: "service_provider" },
        { orgId: seeded.orgId, queueId: seeded.queueId, action: "startServing", ticketId: called.ticket.ticketId },
      );
      clock.now = new Date(startAt.getTime() + serviceSeconds * 1000);
      return {
        started,
        completed: await service.advanceTicket(
          { uid: seeded.admin.uid, role: "service_provider" },
          { orgId: seeded.orgId, queueId: seeded.queueId, action: "complete", ticketId: called.ticket.ticketId },
        ),
      };
    }

    // Seed 5 tickets joined on Dec 20 23:50 Cairo
    for (let i = 0; i < 5; i++) {
      await joinCustomer(seeded.fallbackCode, "en", joinedAt);
    }

    // Sample 1: 15s (inclusive lower bound, < 3 samples -> keeps default 5)
    const s1 = await serveOne(15, new Date("2026-12-20T22:05:00Z")); // 00:05 Cairo Dec 21
    expect(s1.started.ticket.waitDurationSeconds).toBe(900);
    expect(s1.completed.ticket.serviceDurationSeconds).toBe(15);
    expect(s1.completed.effectiveAvgServiceMinutes).toBe(5);

    // Sample 2: 14s (rejected below 15s -> still 1 valid sample, default 5)
    const s2 = await serveOne(14, new Date("2026-12-20T22:06:00Z"));
    expect(s2.completed.effectiveAvgServiceMinutes).toBe(5);

    // Sample 3: 7200s (inclusive upper bound, only 2 valid -> still default 5)
    const s3 = await serveOne(7200, new Date("2026-12-20T22:07:00Z"));
    expect(s3.completed.effectiveAvgServiceMinutes).toBe(5);

    // Wait: to test clean mean & 3x outlier, reset queue rolling window and do 3x 180s across a new session!
    await db.doc(`queues/${seeded.queueId}`).update({
      rollingValidServiceSeconds: [180, 180],
      effectiveAvgServiceMinutes: 5,
    });
    // 3rd sample (240s) adapts mean to (180 + 180 + 240) / 3 = 200s = 200/60 min
    const s4 = await serveOne(240, new Date("2026-12-20T22:10:00Z"));
    expect(s4.completed.effectiveAvgServiceMinutes).toBeCloseTo(200 / 60, 6);

    // 4th sample: 601s > 3 * 200s (600s) -> outlier rejected!
    const s5 = await serveOne(601, new Date("2026-12-20T22:20:00Z"));
    expect(s5.completed.effectiveAvgServiceMinutes).toBeCloseTo(200 / 60, 6);

    // Inclusive 3x outlier boundary: exact 600s === 3 * 200s -> ACCEPTED!
    const extra0 = await joinCustomer(seeded.fallbackCode, "en", joinedAt);
    void extra0;
    const s5b = await serveOne(600, new Date("2026-12-20T22:22:00Z"));
    expect(s5b.completed.effectiveAvgServiceMinutes).toBeCloseTo((180 + 180 + 240 + 600) / 4 / 60, 6);

    // Sample 4: 7201s (rejected above 7200s -> excluded from valid service stats & ETA!)
    // Seed a rolling window of 20 samples [200, 300, ..., 300] to verify FIFO eviction + 7201 rejection
    const twentySamples = [200, ...Array<number>(19).fill(300)];
    await db.doc(`queues/${seeded.queueId}`).update({
      rollingValidServiceSeconds: twentySamples,
      effectiveAvgServiceMinutes: (200 + 19 * 300) / 20 / 60,
    });
    const extra1 = await joinCustomer(seeded.fallbackCode, "en", joinedAt);
    const extra2 = await joinCustomer(seeded.fallbackCode, "en", joinedAt);
    void extra1;
    void extra2;
    const s6 = await serveOne(7201, new Date("2026-12-20T22:25:00Z"));
    expect(s6.completed.ticket.serviceDurationSeconds).toBe(7201);
    const windowAfter7201 = (await db.doc(`queues/${seeded.queueId}`).get()).get("rollingValidServiceSeconds") as number[];
    expect(windowAfter7201).toEqual(twentySamples);

    const s7 = await serveOne(300, new Date("2026-12-20T22:30:00Z"));
    expect(s7.completed.effectiveAvgServiceMinutes).toBe(5);
    const windowAfterEviction = (await db.doc(`queues/${seeded.queueId}`).get()).get("rollingValidServiceSeconds") as number[];
    expect(windowAfterEviction).toHaveLength(20);
    expect(windowAfterEviction[0]).toBe(300);

    // Verify daily stats pinned to joinedAt Cairo date (2026-12-20), NOT 2026-12-21
    const stats = (await db.doc(`dailyQueueStats/${seeded.queueId}_${statsDate}`).get()).data()!;
    expect(stats["completedCount"]).toBe(8);
    expect(stats["autoClosedCount"]).toBe(0);
    expect(stats["waitSampleCount"]).toBe(8);
    // Serving started in Cairo hour 00 on Dec 21
    expect(getCairoHourKey(new Date("2026-12-20T22:05:00Z"))).toBe("00");
    expect(stats["hourlyCounts"]).toEqual({ "00": 8 });
    // Valid service samples counted: 15, 7200, 240, 600, 300 (14, 601, and 7201 rejected!)
    expect(stats["validServiceSampleCount"]).toBe(5);
    expect(stats["totalValidServiceSeconds"]).toBe(15 + 7200 + 240 + 600 + 300);
    const expectedDayEnd = getStaffReadableUntilForCairoDate(statsDate);
    expect(stats["staffReadableUntil"].toMillis()).toBe(expectedDayEnd.getTime());
    expect(stats["purgeAt"].toMillis()).toBe(expectedDayEnd.getTime() + RETENTION_365_DAYS_MS);

    // Open a NEW session -> rolling window MUST persist across sessions (DR-15)
    const sessions = new QueueSessionsService({ db, now: () => clock.now, logger: quietLogger });
    await sessions.transitionQueueStatus(
      { uid: seeded.admin.uid, role: "service_provider" },
      { orgId: seeded.orgId, queueId: seeded.queueId, action: "closeCancel" },
    );
    await sessions.transitionQueueStatus(
      { uid: seeded.admin.uid, role: "service_provider" },
      { orgId: seeded.orgId, queueId: seeded.queueId, action: "open" },
    );
    const queueAfterReopen = (await db.doc(`queues/${seeded.queueId}`).get()).data()!;
    expect(queueAfterReopen["rollingValidServiceSeconds"]).toEqual(windowAfterEviction);
    expect(queueAfterReopen["effectiveAvgServiceMinutes"]).toBe(5);

    // Test draining auto-close on final complete
    const finalCust = await joinCustomer(seeded.fallbackCode, "en", clock.now);
    await sessions.transitionQueueStatus(
      { uid: seeded.admin.uid, role: "service_provider" },
      { orgId: seeded.orgId, queueId: seeded.queueId, action: "closeDrain" },
    );
    const drainReq = randomUUID().toLowerCase();
    trackPath(`idempotencyKeys/${seeded.admin.uid}_${drainReq}`);
    await service.advanceTicket(
      { uid: seeded.admin.uid, role: "service_provider" },
      { orgId: seeded.orgId, queueId: seeded.queueId, action: "callNext", requestId: drainReq },
    );
    await service.advanceTicket(
      { uid: seeded.admin.uid, role: "service_provider" },
      { orgId: seeded.orgId, queueId: seeded.queueId, action: "startServing", ticketId: finalCust.ticket.ticketId },
    );
    const drainDone = await service.advanceTicket(
      { uid: seeded.admin.uid, role: "service_provider" },
      { orgId: seeded.orgId, queueId: seeded.queueId, action: "complete", ticketId: finalCust.ticket.ticketId },
    );
    expect(drainDone.queueStatus).toBe("closed");
    expect((await db.doc(`publicQueueProjections/${seeded.queueId}`).get()).get("status")).toBe("closed");
  });

  it("connects EV-03 across API-21 complete/skip, API-17 cancelTicket, and EV-01 autoSkipGraceTimer (counting active slot and deduplicating)", async () => {
    const clock = { now: new Date("2026-12-20T14:00:00Z") };
    const fcm = createFakeFcm();
    const tasks: CapturedAutoSkipTask[] = [];
    const seeded = await seedOrgAndQueue({ alertThreshold: 2, graceTimerMinutes: 3, now: clock.now });
    const service = makeTicketService({ clock, fcm, capturedTasks: tasks });
    const timerAlerts = createTimerAlertSenders({ db, messaging: fcm.messaging, logger: quietLogger });

    // T0, T1, T2, T3, T4 join -> no EV-03 on initial issuance
    const c0 = await joinCustomer(seeded.fallbackCode, "en", clock.now);
    const c1 = await joinCustomer(seeded.fallbackCode, "en", clock.now);
    const c2 = await joinCustomer(seeded.fallbackCode, "en", clock.now);
    const c3 = await joinCustomer(seeded.fallbackCode, "ar", clock.now);
    const c4 = await joinCustomer(seeded.fallbackCode, "en", clock.now);

    // callNext T0: waiting=[T1,T2,T3,T4], active=T0.
    // T1 peopleAhead=1, T2=2, T3=3, T4=4 (no crossings from callNext itself!)
    const call0 = randomUUID().toLowerCase();
    trackPath(`idempotencyKeys/${seeded.admin.uid}_${call0}`);
    await service.advanceTicket(
      { uid: seeded.admin.uid, role: "service_provider" },
      { orgId: seeded.orgId, queueId: seeded.queueId, action: "callNext", requestId: call0 },
    );
    fcm.clear();

    // EV-01 expires T0 -> releases active slot! T3 moves from peopleAhead 3 -> 2 => EV-03 fires ONCE for T3!
    const task0 = tasks[0]!;
    clock.now = new Date(task0.scheduleTime.getTime());
    await executeAutoSkipGraceTimer(
      {
        db,
        now: () => clock.now,
        logger: quietLogger,
        ...timerAlerts,
      },
      task0.payload,
    );
    expect(fcm.messages.map((m) => [m.data.eventType, m.data.ticketId])).toEqual([
      ["ticket_missed", c0.ticket.ticketId],
      ["turn_approaching", c3.ticket.ticketId],
    ]);
    expect((await db.doc(`tickets/${c3.ticket.ticketId}`).get()).get("approachingAlertSent")).toBe(true);
    fcm.clear();

    // API-17 cancels T1 -> T4 moves from peopleAhead 3 -> 2 => EV-03 fires ONCE for T4 via real createEv03AlertDispatcher!
    const dispatchEv03 = createEv03AlertDispatcher({ db, messaging: fcm.messaging, logger: quietLogger, operation: "cancelTicket" });
    await executeCancelTicket(
      {
        db,
        logger: quietLogger,
        now: () => clock.now,
        onApproachingTurnEligible: async (candidates) => {
          await dispatchEv03(candidates);
        },
      },
      { uid: c1.customer.uid, role: "customer" },
      { ticketId: c1.ticket.ticketId },
    );
    expect(fcm.messages).toHaveLength(1);
    expect(fcm.messages[0]!.data.eventType).toBe("turn_approaching");
    expect(fcm.messages[0]!.data.ticketId).toBe(c4.ticket.ticketId);
    fcm.clear();

    // Completing T2 releases active slot again, but T3 & T4 already have approachingAlertSent=true -> NO duplicates!
    const call2 = randomUUID().toLowerCase();
    trackPath(`idempotencyKeys/${seeded.admin.uid}_${call2}`);
    await service.advanceTicket(
      { uid: seeded.admin.uid, role: "service_provider" },
      { orgId: seeded.orgId, queueId: seeded.queueId, action: "callNext", requestId: call2 },
    );
    await service.advanceTicket(
      { uid: seeded.admin.uid, role: "service_provider" },
      { orgId: seeded.orgId, queueId: seeded.queueId, action: "startServing", ticketId: c2.ticket.ticketId },
    );
    fcm.clear();
    await service.advanceTicket(
      { uid: seeded.admin.uid, role: "service_provider" },
      { orgId: seeded.orgId, queueId: seeded.queueId, action: "complete", ticketId: c2.ticket.ticketId },
    );
    expect(fcm.messages).toHaveLength(0);
  });

  it("races startServing vs cancelTicket vs captured EV-01 so exactly one winner commits and stale task is a no-op", async () => {
    const clock = { now: new Date("2026-12-20T15:00:00Z") };
    const fcm = createFakeFcm();
    const tasks: CapturedAutoSkipTask[] = [];
    const seeded = await seedOrgAndQueue({ graceTimerMinutes: 3, now: clock.now });
    const cust = await joinCustomer(seeded.fallbackCode, "en", clock.now);
    const service = makeTicketService({ clock, fcm, capturedTasks: tasks });
    const timerAlerts = createTimerAlertSenders({ db, messaging: fcm.messaging, logger: quietLogger });

    const req = randomUUID().toLowerCase();
    trackPath(`idempotencyKeys/${seeded.admin.uid}_${req}`);
    await service.advanceTicket(
      { uid: seeded.admin.uid, role: "service_provider" },
      { orgId: seeded.orgId, queueId: seeded.queueId, action: "callNext", requestId: req },
    );
    const task = tasks[0]!;
    clock.now = new Date(task.scheduleTime.getTime());
    fcm.clear();

    const [serveRes, cancelRes, autoSkipRes] = await Promise.allSettled([
      service.advanceTicket(
        { uid: seeded.admin.uid, role: "service_provider" },
        { orgId: seeded.orgId, queueId: seeded.queueId, action: "startServing", ticketId: cust.ticket.ticketId },
      ),
      executeCancelTicket(
        { db, logger: quietLogger, now: () => clock.now, onApproachingTurnEligible: () => undefined },
        { uid: cust.customer.uid, role: "customer" },
        { ticketId: cust.ticket.ticketId },
      ),
      executeAutoSkipGraceTimer(
        { db, now: () => clock.now, logger: quietLogger, ...timerAlerts },
        task.payload,
      ),
    ]);

    const finalTicket = (await db.doc(`tickets/${cust.ticket.ticketId}`).get()).data()!;
    const winners = [
      serveRes.status === "fulfilled" ? "serving" : null,
      cancelRes.status === "fulfilled" ? "canceled" : null,
      autoSkipRes.status === "fulfilled" && autoSkipRes.value.outcome === "missed" ? "missed" : null,
    ].filter((w): w is string => w !== null);

    expect(winners).toHaveLength(1);
    expect(finalTicket["status"]).toBe(winners[0]);
    expect(finalTicket["callNonce"]).toBeNull();

    // Delivering the captured task again is always a no-op
    const stale = await executeAutoSkipGraceTimer(
      { db, now: () => clock.now, logger: quietLogger, ...timerAlerts },
      task.payload,
    );
    expect(stale).toMatchObject({ outcome: "noop", reason: "not_called" });
  });

  it.each([400, 401])(
    "handles closeCancel overlapping midnight reset at %i tickets with reopen, exact stats, and EV-07 dispatch",
    async (totalTickets) => {
    const startAt = new Date("2026-12-20T21:55:00Z"); // 23:55 Cairo Dec 20
    const midnightAt = new Date("2026-12-20T22:00:00Z"); // 00:00 Cairo Dec 21
    const fcm = createFakeFcm();
    const seeded = await seedOrgAndQueue({ capacityCap: 500, now: startAt });
    const statsDate = getCairoDateString(startAt);
    const appCust = await createAccount({ role: "customer", language: "ar" });
    const nowTs = Timestamp.fromDate(startAt);

    // Seed waiting tickets (1 app + rest walk-ins) in the session
    const waitingIds: string[] = [];
    for (let batchIdx = 0; batchIdx < 2; batchIdx++) {
      const batch = db.batch();
      const start = batchIdx * 250;
      const end = Math.min(totalTickets, start + 250);
      for (let i = start; i < end; i++) {
        const ticketId = `tkt-m-${run}-${totalTickets}-${String(i).padStart(4, "0")}`;
        waitingIds.push(ticketId);
        trackPath(`tickets/${ticketId}`);
        batch.set(db.doc(`tickets/${ticketId}`), {
          ticketId,
          queueId: seeded.queueId,
          orgId: seeded.orgId,
          sessionId: seeded.sessionId,
          orgNameAr: "مكتب الاختبار",
          orgNameEn: "Test Office",
          queueNameAr: "شباك الشهادات",
          queueNameEn: "Certificates Window",
          ticketNumber: `A-${String(i + 1).padStart(3, "0")}`,
          sequenceNumber: i + 1,
          isWalkIn: i !== 0,
          customerUid: i === 0 ? appCust.uid : null,
          displayLabel: i === 0 ? appCust.displayName : `Guest ${i + 1}`,
          status: "waiting",
          joinedAt: nowTs,
          calledAt: null,
          graceExpiresAt: null,
          servingStartedAt: null,
          completedAt: null,
          finalizedAt: null,
          waitDurationSeconds: null,
          serviceDurationSeconds: null,
          reviewed: false,
          callNonce: null,
          approachingAlertSent: false,
          statsDateCairo: statsDate,
          purgeAt: null,
        });
      }
      await batch.commit();
    }
    await db.doc(`queues/${seeded.queueId}`).update({
      lastSequenceNumber: totalTickets,
      countedSessionTickets: totalTickets,
    });
    await db.doc(`publicQueueProjections/${seeded.queueId}`).update({
      countedSessionTickets: totalTickets,
      waitingTicketIds: waitingIds,
    });
    trackPath(`dailyQueueStats/${seeded.queueId}_${statsDate}`);

    const sessions = new QueueSessionsService({
      db,
      now: () => midnightAt,
      logger: quietLogger,
      messaging: fcm.messaging,
    });
    const maintenanceAlerts = createMaintenanceAlertSenders({
      db,
      messaging: fcm.messaging,
      logger: quietLogger,
    });

    const [closeRes, sweepRes] = await Promise.allSettled([
      sessions.transitionQueueStatus(
        { uid: seeded.admin.uid, role: "service_provider" },
        { orgId: seeded.orgId, queueId: seeded.queueId, action: "closeCancel" },
      ),
      executeHourlyMaintenanceSweep({
        db,
        now: () => midnightAt,
        logger: quietLogger,
        ...maintenanceAlerts,
      }),
    ]);

    expect(sweepRes.status).toBe("fulfilled");
    if (closeRes.status === "rejected") {
      expect(closeRes.reason).toBeInstanceOf(HttpsError);
      const err = closeRes.reason as HttpsError;
      expect(["invalid_queue_transition", "conflict_retry"]).toContain(
        (err.details as { errorCode?: string })?.errorCode,
      );
    }

    // Queue is cleanly closed with empty waiting list before reopening
    expect((await db.doc(`queues/${seeded.queueId}`).get()).get("status")).toBe("closed");
    expect((await db.doc(`publicQueueProjections/${seeded.queueId}`).get()).get("waitingTicketIds")).toEqual([]);

    // Both together cancel exact total!
    const stats = (await db.doc(`dailyQueueStats/${seeded.queueId}_${statsDate}`).get()).data()!;
    expect(stats["canceledCount"]).toBe(totalTickets);

    // Exactly 1 EV-07 delivered to the single app customer (walk-ins get 0!)
    const ev07 = fcm.messages.filter((m) => m.data.eventType === "queue_closed_canceled");
    expect(ev07).toHaveLength(1);
    expect(ev07[0]!.token).toBe(appCust.fcmToken);

    // Reopen a new session and verify it stays intact on repeated midnight tick!
    const reopened = await sessions.transitionQueueStatus(
      { uid: seeded.admin.uid, role: "service_provider" },
      { orgId: seeded.orgId, queueId: seeded.queueId, action: "open" },
    );
    expect(reopened.status).toBe("open");
    const newWalkIn = await addWalkIn(seeded.orgId, seeded.queueId, seeded.admin.uid, "Morning guest", midnightAt);
    expect(newWalkIn.ticketNumber).toBe("A-001");

    await executeHourlyMaintenanceSweep({
      db,
      now: () => new Date(midnightAt.getTime() + 60_000),
      logger: quietLogger,
      ...maintenanceAlerts,
    });
    expect((await db.doc(`tickets/${newWalkIn.ticketId}`).get()).get("status")).toBe("waiting");
    expect((await db.doc(`queues/${seeded.queueId}`).get()).get("status")).toBe("open");
    // Retry did not double-count cancellations or duplicate EV-07 pushes
    expect((await db.doc(`dailyQueueStats/${seeded.queueId}_${statsDate}`).get()).get("canceledCount")).toBe(totalTickets);
    expect(fcm.messages.filter((m) => m.data.eventType === "queue_closed_canceled")).toHaveLength(1);
  }, 30_000);

  it("exposes advanceTicket Gen 2 Callable on the emulator and enforces authentication", async () => {
    const url = `http://${env.functions.raw}/${env.projectId}/europe-west3/advanceTicket`;
    const res = await fetch(url, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        data: {
          orgId: "org_missing",
          queueId: "que_missing",
          action: "callNext",
          requestId: randomUUID().toLowerCase(),
        },
      }),
    });
    expect(res.status).toBe(401);
    const body = (await res.json()) as { error?: { status?: string; details?: { errorCode?: string } } };
    expect(body.error?.status).toBe("UNAUTHENTICATED");
    expect(body.error?.details?.errorCode).toBe("unauthenticated");
  });

  it("emits EV-03 when hourlyMaintenanceSweep auto-closes a stuck Serving Ticket releasing the active slot", async () => {
    const joinedAt = new Date("2026-12-20T08:00:00Z");
    const startedAt = new Date("2026-12-20T08:05:00Z");
    const sweepAt = new Date("2026-12-20T12:10:00Z"); // > 4h later, non-midnight hour
    const fcm = createFakeFcm();
    const seeded = await seedOrgAndQueue({ alertThreshold: 1, now: joinedAt });
    const c0 = await joinCustomer(seeded.fallbackCode, "en", joinedAt);
    const c1 = await joinCustomer(seeded.fallbackCode, "en", joinedAt);
    const c2 = await joinCustomer(seeded.fallbackCode, "ar", joinedAt);

    const clock = { now: startedAt };
    const service = makeTicketService({ clock, fcm });
    const req = randomUUID().toLowerCase();
    trackPath(`idempotencyKeys/${seeded.admin.uid}_${req}`);
    await service.advanceTicket(
      { uid: seeded.admin.uid, role: "service_provider" },
      { orgId: seeded.orgId, queueId: seeded.queueId, action: "callNext", requestId: req },
    );
    await service.advanceTicket(
      { uid: seeded.admin.uid, role: "service_provider" },
      { orgId: seeded.orgId, queueId: seeded.queueId, action: "startServing", ticketId: c0.ticket.ticketId },
    );
    fcm.clear();
    void c1;

    // c2 is at waiting index 1 with active slot occupied -> peopleAhead = 2 > threshold(1)
    // Auto-closing c0 releases slot -> c2 drops to peopleAhead = 1 <= threshold(1) => EV-03!
    const maintenanceAlerts = createMaintenanceAlertSenders({
      db,
      messaging: fcm.messaging,
      logger: quietLogger,
    });
    const summary = await executeHourlyMaintenanceSweep({
      db,
      now: () => sweepAt,
      logger: quietLogger,
      ...maintenanceAlerts,
    });
    expect(summary.autoClosedStuckTickets).toBe(1);
    expect(fcm.messages).toHaveLength(1);
    expect(fcm.messages[0]!.data.eventType).toBe("turn_approaching");
    expect(fcm.messages[0]!.data.ticketId).toBe(c2.ticket.ticketId);
    const ticketAfter = (await db.doc(`tickets/${c0.ticket.ticketId}`).get()).data()!;
    expect(ticketAfter["status"]).toBe("completed_auto_closed");
    expect(ticketAfter["serviceDurationSeconds"]).toBeNull();
    const stats = (await db.doc(`dailyQueueStats/${seeded.queueId}_${getCairoDateString(joinedAt)}`).get()).data()!;
    expect(stats["autoClosedCount"]).toBe(1);
    expect(stats["validServiceSampleCount"]).toBe(0);
  });
});
