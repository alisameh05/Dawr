import { randomUUID } from "node:crypto";
import { deleteApp, initializeApp, type App } from "firebase-admin/app";
import { getAuth, type Auth } from "firebase-admin/auth";
import { getFirestore, Timestamp, type Firestore } from "firebase-admin/firestore";
import { HttpsError } from "firebase-functions/v2/https";
import { afterAll, afterEach, beforeAll, describe, expect, it } from "vitest";
import { QueueJoinService } from "../../src/commands/queue-join/service";
import { QueueSessionsService } from "../../src/commands/queue-sessions/service";
import {
  TicketService,
  type CapturedAutoSkipTask,
} from "../../src/commands/ticket-service/service";
import type { FcmMessagingLike, QueueAlertMessage } from "../../src/integrations";
import {
  createStructuredLogger,
  generateQueueFallbackCode,
  getCairoDateString,
  isLowercaseUuidV4,
  type Language,
  type QueueStatus,
  type StructuredLogEntry,
} from "../../src/shared";
import { createTimerAlertSenders } from "../../src/timers/alerts";
import { executeAutoSkipGraceTimer } from "../../src/timers/auto-skip";
import { assertIsolatedEmulatorEnv, type IsolatedEmulatorEnv } from "./guard";

const run = randomUUID().slice(0, 10);
const password = "trSyntheticPassword123!";
const origin = "http://127.0.0.1:5000";

interface FakeFcmRecorder {
  readonly messages: QueueAlertMessage[];
  readonly messaging: FcmMessagingLike;
  clear(): void;
}

function createFakeFcm(): FakeFcmRecorder {
  const messages: QueueAlertMessage[] = [];
  return {
    messages,
    messaging: {
      async send(message) {
        messages.push(message);
        return `fake-fcm-${messages.length}`;
      },
    },
    clear() {
      messages.length = 0;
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

describe("SPEC-2.3.5 Recall Missed Tickets (API-21 recall)", () => {
  let env: IsolatedEmulatorEnv;
  let app: App;
  let db: Firestore;
  let auth: Auth;
  let nextUser = 0;
  const users: string[] = [];
  const docPaths: string[] = [];

  const quietLogger = createStructuredLogger({
    component: "test-ticket-recall",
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
    const uid = `tr-${run}-${nextUser++}`;
    const email = `${uid}@example.test`;
    const displayName = `TR User ${nextUser}`;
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
    graceTimerMinutes?: number;
    archived?: boolean;
    deletedAt?: Timestamp | null;
    now?: Date;
  }) {
    const orgId = db.collection("organizations").doc().id;
    const queueId = db.collection("queues").doc().id;
    const sessionId = `ses_${db.collection("queues").doc().id}`;
    const fallbackCode = generateQueueFallbackCode();
    const now = options?.now ?? new Date("2026-12-20T10:00:00Z");
    const nowTs = Timestamp.fromDate(now);
    const status = options?.status ?? "open";
    const admin = await createAccount({
      role: "service_provider",
      orgId,
      memberRole: "admin",
    });

    const batch = db.batch();
    batch.set(db.doc(trackPath(`organizations/${orgId}`)), {
      orgId,
      nameAr: "مكتب الاستدعاء",
      nameEn: "Recall Office",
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
      nameAr: "شباك المراجعة",
      nameEn: "Review Window",
      prefix: "A",
      fallbackCode,
      qrUrl: `${origin}/q/${fallbackCode}`,
      status,
      archived: options?.archived ?? false,
      defaultServiceMinutes: 5,
      alertThreshold: 2,
      graceTimerMinutes: options?.graceTimerMinutes ?? 3,
      capacityCap: null,
      effectiveAvgServiceMinutes: 5,
      currentSessionId: status === "closed" ? null : sessionId,
      assignedStaffUids: [],
      rollingValidServiceSeconds: [],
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
      orgNameAr: "مكتب الاستدعاء",
      orgNameEn: "Recall Office",
      queueNameAr: "شباك المراجعة",
      queueNameEn: "Review Window",
      status,
      sessionId: status === "closed" ? null : sessionId,
      effectiveAvgServiceMinutes: 5,
      capacityCap: null,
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
    app = initializeApp({ projectId: env.projectId }, `tr-test-${run}`);
    db = getFirestore(app);
    auth = getAuth(app);
  });

  afterEach(async () => {
    while (docPaths.length > 0) {
      const path = docPaths.pop()!;
      await db.doc(path).delete().catch(() => undefined);
    }
    while (users.length > 0) {
      const uid = users.pop()!;
      await auth.deleteUser(uid).catch(() => undefined);
    }
  });

  afterAll(async () => {
    await deleteApp(app);
  });

  it("enforces live auth, explicit ticketId, state, session, queue status and slot guards with no effects", async () => {
    const clock = { now: new Date("2026-12-20T10:00:00Z") };
    const fcm = createFakeFcm();
    const tasks: CapturedAutoSkipTask[] = [];
    const { orgId, queueId, fallbackCode, admin } = await seedOrgAndQueue({
      now: clock.now,
      graceTimerMinutes: 3,
    });
    const otherOrg = await seedOrgAndQueue({ now: clock.now });
    const assignedStaff = await assignStaff(orgId, [queueId]);
    const unassignedStaff = await assignStaff(orgId, []);
    const customer = await createAccount({ role: "customer" });

    const joined = await joinCustomer(fallbackCode, "en", clock.now);
    const service = makeTicketService({ clock, fcm, capturedTasks: tasks });

    // Waiting ticket cannot be recalled
    await expect(
      service.advanceTicket(
        { uid: assignedStaff.uid, role: "service_provider" },
        { orgId, queueId, action: "recall", ticketId: joined.ticket.ticketId },
      ),
    ).rejects.toSatisfy((e: unknown) => {
      expectHttpsDawrError(e, "failed-precondition", "invalid_ticket_state");
      return true;
    });

    // Call and skip to create a valid missed ticket
    const callReq = randomUUID().toLowerCase();
    trackPath(`idempotencyKeys/${assignedStaff.uid}_${callReq}`);
    await service.advanceTicket(
      { uid: assignedStaff.uid, role: "service_provider" },
      { orgId, queueId, action: "callNext", requestId: callReq },
    );
    await service.advanceTicket(
      { uid: assignedStaff.uid, role: "service_provider" },
      { orgId, queueId, action: "skip", ticketId: joined.ticket.ticketId },
    );
    fcm.clear();
    tasks.length = 0;

    // Unauthenticated & customer & cross-org & unassigned staff
    await expect(
      service.advanceTicket(null, {
        orgId,
        queueId,
        action: "recall",
        ticketId: joined.ticket.ticketId,
      }),
    ).rejects.toSatisfy((e: unknown) => {
      expectHttpsDawrError(e, "unauthenticated", "unauthenticated");
      return true;
    });
    await expect(
      service.advanceTicket(
        { uid: customer.uid, role: "customer" },
        { orgId, queueId, action: "recall", ticketId: joined.ticket.ticketId },
      ),
    ).rejects.toSatisfy((e: unknown) => {
      expectHttpsDawrError(e, "permission-denied", "forbidden_role");
      return true;
    });
    await expect(
      service.advanceTicket(
        { uid: otherOrg.admin.uid, role: "service_provider" },
        { orgId, queueId, action: "recall", ticketId: joined.ticket.ticketId },
      ),
    ).rejects.toSatisfy((e: unknown) => {
      expectHttpsDawrError(e, "permission-denied", "forbidden_org_access");
      return true;
    });
    await expect(
      service.advanceTicket(
        { uid: unassignedStaff.uid, role: "service_provider" },
        { orgId, queueId, action: "recall", ticketId: joined.ticket.ticketId },
      ),
    ).rejects.toSatisfy((e: unknown) => {
      expectHttpsDawrError(e, "permission-denied", "forbidden_org_access");
      return true;
    });

    // Cross-org / missing ticket -> not_found
    await expect(
      service.advanceTicket(
        { uid: otherOrg.admin.uid, role: "service_provider" },
        {
          orgId: otherOrg.orgId,
          queueId: otherOrg.queueId,
          action: "recall",
          ticketId: joined.ticket.ticketId,
        },
      ),
    ).rejects.toSatisfy((e: unknown) => {
      expectHttpsDawrError(e, "not-found", "not_found");
      return true;
    });
    await expect(
      service.advanceTicket(
        { uid: admin.uid, role: "service_provider" },
        { orgId, queueId, action: "recall", ticketId: "tkt_does_not_exist_01" },
      ),
    ).rejects.toSatisfy((e: unknown) => {
      expectHttpsDawrError(e, "not-found", "not_found");
      return true;
    });

    // Paused queue rejects recall with recall_session_closed
    await db.doc(`queues/${queueId}`).update({ status: "paused" });
    await expect(
      service.advanceTicket(
        { uid: assignedStaff.uid, role: "service_provider" },
        { orgId, queueId, action: "recall", ticketId: joined.ticket.ticketId },
      ),
    ).rejects.toSatisfy((e: unknown) => {
      expectHttpsDawrError(e, "failed-precondition", "recall_session_closed");
      return true;
    });

    // Closed queue rejects recall with recall_session_closed
    await db.doc(`queues/${queueId}`).update({ status: "closed" });
    await expect(
      service.advanceTicket(
        { uid: admin.uid, role: "service_provider" },
        { orgId, queueId, action: "recall", ticketId: joined.ticket.ticketId },
      ),
    ).rejects.toSatisfy((e: unknown) => {
      expectHttpsDawrError(e, "failed-precondition", "recall_session_closed");
      return true;
    });

    // Previous-session missed ticket rejected even when queue is open with a new sessionId
    const oldSessionId = (await db.doc(`queues/${queueId}`).get()).get("currentSessionId") as string;
    await db.doc(`queues/${queueId}`).update({
      status: "open",
      currentSessionId: "ses_new_session_999",
    });
    await expect(
      service.advanceTicket(
        { uid: admin.uid, role: "service_provider" },
        { orgId, queueId, action: "recall", ticketId: joined.ticket.ticketId },
      ),
    ).rejects.toSatisfy((e: unknown) => {
      expectHttpsDawrError(e, "failed-precondition", "recall_session_closed");
      return true;
    });

    // Restore session and occupy slot with another ticket -> active_slot_occupied
    await db.doc(`queues/${queueId}`).update({ currentSessionId: oldSessionId });
    const second = await joinCustomer(fallbackCode, "en", clock.now);
    const callReq2 = randomUUID().toLowerCase();
    trackPath(`idempotencyKeys/${admin.uid}_${callReq2}`);
    await service.advanceTicket(
      { uid: admin.uid, role: "service_provider" },
      { orgId, queueId, action: "callNext", requestId: callReq2 },
    );
    fcm.clear();
    tasks.length = 0;

    await expect(
      service.advanceTicket(
        { uid: assignedStaff.uid, role: "service_provider" },
        { orgId, queueId, action: "recall", ticketId: joined.ticket.ticketId },
      ),
    ).rejects.toSatisfy((e: unknown) => {
      expectHttpsDawrError(e, "failed-precondition", "active_slot_occupied");
      return true;
    });

    // Called ticket cannot be recalled -> invalid_ticket_state
    await expect(
      service.advanceTicket(
        { uid: admin.uid, role: "service_provider" },
        { orgId, queueId, action: "recall", ticketId: second.ticket.ticketId },
      ),
    ).rejects.toSatisfy((e: unknown) => {
      expectHttpsDawrError(e, "failed-precondition", "invalid_ticket_state");
      return true;
    });

    // Serving ticket cannot be recalled -> invalid_ticket_state; recall of missed ticket while slot is serving -> active_slot_occupied
    await service.advanceTicket(
      { uid: admin.uid, role: "service_provider" },
      { orgId, queueId, action: "startServing", ticketId: second.ticket.ticketId },
    );
    await expect(
      service.advanceTicket(
        { uid: admin.uid, role: "service_provider" },
        { orgId, queueId, action: "recall", ticketId: second.ticket.ticketId },
      ),
    ).rejects.toSatisfy((e: unknown) => {
      expectHttpsDawrError(e, "failed-precondition", "invalid_ticket_state");
      return true;
    });
    await expect(
      service.advanceTicket(
        { uid: assignedStaff.uid, role: "service_provider" },
        { orgId, queueId, action: "recall", ticketId: joined.ticket.ticketId },
      ),
    ).rejects.toSatisfy((e: unknown) => {
      expectHttpsDawrError(e, "failed-precondition", "active_slot_occupied");
      return true;
    });

    await service.advanceTicket(
      { uid: admin.uid, role: "service_provider" },
      { orgId, queueId, action: "complete", ticketId: second.ticket.ticketId },
    );
    await expect(
      service.advanceTicket(
        { uid: admin.uid, role: "service_provider" },
        { orgId, queueId, action: "recall", ticketId: second.ticket.ticketId },
      ),
    ).rejects.toSatisfy((e: unknown) => {
      expectHttpsDawrError(e, "failed-precondition", "invalid_ticket_state");
      return true;
    });

    // completed_auto_closed and canceled rejected with invalid_ticket_state
    await db.doc(`tickets/${second.ticket.ticketId}`).update({ status: "completed_auto_closed" });
    await expect(
      service.advanceTicket(
        { uid: admin.uid, role: "service_provider" },
        { orgId, queueId, action: "recall", ticketId: second.ticket.ticketId },
      ),
    ).rejects.toSatisfy((e: unknown) => {
      expectHttpsDawrError(e, "failed-precondition", "invalid_ticket_state");
      return true;
    });
    await db.doc(`tickets/${second.ticket.ticketId}`).update({ status: "canceled" });
    await expect(
      service.advanceTicket(
        { uid: admin.uid, role: "service_provider" },
        { orgId, queueId, action: "recall", ticketId: second.ticket.ticketId },
      ),
    ).rejects.toSatisfy((e: unknown) => {
      expectHttpsDawrError(e, "failed-precondition", "invalid_ticket_state");
      return true;
    });

    // Confirm missed ticket, queue, projection, and stats were untouched by all rejected attempts
    const statsDate = getCairoDateString(clock.now);
    const ticketSnap = await db.doc(`tickets/${joined.ticket.ticketId}`).get();
    expect(ticketSnap.get("status")).toBe("missed");
    expect(ticketSnap.get("finalizedAt")).not.toBeNull();
    expect(ticketSnap.get("purgeAt")).not.toBeNull();
    const queueSnap = await db.doc(`queues/${queueId}`).get();
    expect(queueSnap.get("activeTicketId")).toBeNull();
    expect(queueSnap.get("activeTicketStatus")).toBeNull();
    const projSnap = await db.doc(`publicQueueProjections/${queueId}`).get();
    expect(projSnap.get("nowServingNumber")).toBeNull();
    expect(projSnap.get("activeTicketStatus")).toBeNull();
    const statsSnap = await db.doc(`dailyQueueStats/${queueId}_${statsDate}`).get();
    expect(statsSnap.get("missedCount")).toBe(1);
    expect(fcm.messages).toHaveLength(0);
    expect(tasks).toHaveLength(0);

    // Removed Staff loses recall access immediately
    await db.doc(`staffMembers/${orgId}_${assignedStaff.uid}`).delete();
    await expect(
      service.advanceTicket(
        { uid: assignedStaff.uid, role: "service_provider" },
        { orgId, queueId, action: "recall", ticketId: joined.ticket.ticketId },
      ),
    ).rejects.toSatisfy((e: unknown) => {
      expectHttpsDawrError(e, "permission-denied", "forbidden_org_access");
      return true;
    });
  });

  it("restores Missed app Ticket atomically, reverses original statsDateCairo miss once, emits EV-01 + bilingual EV-04, blocks stale task, and supports fresh expiry & immediate serve/complete", async () => {
    // Ticket joined at 23:55 Cairo time on 2026-12-19 (21:55 UTC)
    const joinTime = new Date("2026-12-19T21:55:00Z");
    const joinDateCairo = getCairoDateString(joinTime);
    expect(joinDateCairo).toBe("2026-12-19");

    const clock = { now: joinTime };
    const fcm = createFakeFcm();
    const tasks: CapturedAutoSkipTask[] = [];
    const { orgId, queueId, fallbackCode, admin } = await seedOrgAndQueue({
      now: joinTime,
      graceTimerMinutes: 3,
    });
    const appAr = await joinCustomer(fallbackCode, "ar", joinTime);
    const service = makeTicketService({ clock, fcm, capturedTasks: tasks });

    // Call at 21:56 UTC (expires 21:59 UTC)
    clock.now = new Date("2026-12-19T21:56:00Z");
    const callReq = randomUUID().toLowerCase();
    trackPath(`idempotencyKeys/${admin.uid}_${callReq}`);
    await service.advanceTicket(
      { uid: admin.uid, role: "service_provider" },
      { orgId, queueId, action: "callNext", requestId: callReq },
    );
    const firstTask = tasks.pop()!;
    const firstNonce = firstTask.payload.callNonce;
    expect(isLowercaseUuidV4(firstNonce)).toBe(true);

    // Expire via EV-01 at 21:59 UTC
    clock.now = new Date("2026-12-19T21:59:00Z");
    const timerAlerts = createTimerAlertSenders({ db, messaging: fcm.messaging, logger: quietLogger });
    const skipOutcome = await executeAutoSkipGraceTimer(
      { db, now: () => clock.now, logger: quietLogger, ...timerAlerts },
      firstTask.payload,
    );
    expect(skipOutcome.outcome).toBe("missed");

    const statsRef = db.doc(`dailyQueueStats/${queueId}_${joinDateCairo}`);
    expect((await statsRef.get()).get("missedCount")).toBe(1);

    // Change graceTimerMinutes to 5 and recall on the next Cairo calendar day (still same session)
    await db.doc(`queues/${queueId}`).update({ graceTimerMinutes: 5 });
    clock.now = new Date("2026-12-19T22:05:00Z"); // 2026-12-20 00:05 Cairo
    expect(getCairoDateString(clock.now)).toBe("2026-12-20");

    fcm.clear();
    const recalled = await service.advanceTicket(
      { uid: admin.uid, role: "service_provider" },
      { orgId, queueId, action: "recall", ticketId: appAr.ticket.ticketId },
    );

    expect(recalled.ticket.ticketId).toBe(appAr.ticket.ticketId);
    expect(recalled.ticket.ticketNumber).toBe(appAr.ticket.ticketNumber);
    expect(recalled.ticket.sequenceNumber).toBe(appAr.ticket.sequenceNumber);
    expect(recalled.ticket.status).toBe("called");
    expect(recalled.ticket.calledAt).toBe("2026-12-19T22:05:00Z");
    expect(recalled.ticket.graceExpiresAt).toBe("2026-12-19T22:10:00Z");
    expect(recalled.ticket.finalizedAt).toBeNull();
    expect(recalled.queueStatus).toBe("open");

    const tktDoc = await db.doc(`tickets/${appAr.ticket.ticketId}`).get();
    expect(tktDoc.get("finalizedAt")).toBeNull();
    expect(tktDoc.get("purgeAt")).toBeNull();
    const recallNonce = tktDoc.get("callNonce") as string;
    expect(isLowercaseUuidV4(recallNonce)).toBe(true);
    expect(recallNonce).not.toBe(firstNonce);

    // No new issuance on Queue or Projection
    const qDoc = await db.doc(`queues/${queueId}`).get();
    expect(qDoc.get("lastSequenceNumber")).toBe(1);
    expect(qDoc.get("countedSessionTickets")).toBe(1);
    expect(qDoc.get("activeTicketId")).toBe(appAr.ticket.ticketId);
    expect(qDoc.get("activeTicketNumber")).toBe(appAr.ticket.ticketNumber);
    expect(qDoc.get("activeTicketStatus")).toBe("called");
    const pDoc = await db.doc(`publicQueueProjections/${queueId}`).get();
    expect(pDoc.get("waitingTicketIds")).toEqual([]);
    expect(pDoc.get("nowServingNumber")).toBe(appAr.ticket.ticketNumber);
    expect(pDoc.get("activeTicketStatus")).toBe("called");
    expect(pDoc.get("countedSessionTickets")).toBe(1);

    // Reversed missedCount in ORIGINAL statsDateCairo bucket (2026-12-19), not 2026-12-20
    expect((await statsRef.get()).get("missedCount")).toBe(0);
    expect((await db.doc(`dailyQueueStats/${queueId}_2026-12-20`).get()).exists).toBe(false);

    // New EV-01 scheduled + Arabic EV-04 dispatched
    expect(tasks).toHaveLength(1);
    const recallTask = tasks[0]!;
    expect(recallTask.payload.callNonce).toBe(recallNonce);
    expect(recallTask.payload.graceExpiresAt).toBe("2026-12-19T22:10:00Z");
    expect(recallTask.scheduleTime.toISOString()).toBe("2026-12-19T22:10:00.000Z");
    expect(fcm.messages).toHaveLength(1);
    expect(fcm.messages[0]!.token).toBe(appAr.customer.fcmToken);
    expect(fcm.messages[0]!.data["eventType"]).toBe("turn_called");
    expect(fcm.messages[0]!.data["graceExpiresAt"]).toBe("2026-12-19T22:10:00Z");
    expect(fcm.messages[0]!.notification.title).toContain(appAr.ticket.ticketNumber);
    expect(fcm.messages[0]!.notification.title).toMatch(/[\u0600-\u06FF]/);
    expect(fcm.messages[0]!.notification.body).toContain("شباك المراجعة");
    expect(fcm.messages[0]!.android.notification.channelId).toBe("dawr_queue_alerts");
    expect(fcm.messages[0]!.android.priority).toBe("high");

    // Stale task from the first call cannot expire the recalled call
    const staleResult = await executeAutoSkipGraceTimer(
      { db, now: () => clock.now, logger: quietLogger, ...timerAlerts },
      firstTask.payload,
    );
    expect(staleResult).toMatchObject({ outcome: "noop", reason: "nonce_mismatch" });
    expect((await db.doc(`tickets/${appAr.ticket.ticketId}`).get()).get("status")).toBe("called");

    // Fresh expiry at 22:10 UTC counts once; duplicate is a no-op
    clock.now = new Date("2026-12-19T22:10:00Z");
    fcm.clear();
    const freshExpiry1 = await executeAutoSkipGraceTimer(
      { db, now: () => clock.now, logger: quietLogger, ...timerAlerts },
      recallTask.payload,
    );
    const freshExpiry2 = await executeAutoSkipGraceTimer(
      { db, now: () => clock.now, logger: quietLogger, ...timerAlerts },
      recallTask.payload,
    );
    expect(freshExpiry1.outcome).toBe("missed");
    expect(freshExpiry2).toMatchObject({ outcome: "noop", reason: "not_called" });
    expect((await statsRef.get()).get("missedCount")).toBe(1);
    expect(fcm.messages).toHaveLength(1);
    expect(fcm.messages[0]!.data["eventType"]).toBe("ticket_missed");

    // Recall again, then immediately startServing and complete (cycle complete)
    clock.now = new Date("2026-12-19T22:11:00Z");
    await service.advanceTicket(
      { uid: admin.uid, role: "service_provider" },
      { orgId, queueId, action: "recall", ticketId: appAr.ticket.ticketId },
    );
    expect((await statsRef.get()).get("missedCount")).toBe(0);

    clock.now = new Date("2026-12-19T22:11:20Z");
    const serving = await service.advanceTicket(
      { uid: admin.uid, role: "service_provider" },
      { orgId, queueId, action: "startServing", ticketId: appAr.ticket.ticketId },
    );
    expect(serving.ticket.status).toBe("serving");

    clock.now = new Date("2026-12-19T22:13:20Z");
    const done = await service.advanceTicket(
      { uid: admin.uid, role: "service_provider" },
      { orgId, queueId, action: "complete", ticketId: appAr.ticket.ticketId },
    );
    expect(done.ticket.status).toBe("completed");
    expect(done.ticket.serviceDurationSeconds).toBe(120);

    const finalStats = await statsRef.get();
    expect(finalStats.get("missedCount")).toBe(0);
    expect(finalStats.get("completedCount")).toBe(1);
  });

  it("handles walk-in recall without push, logs EV-01 enqueue failure safely, and supports draining recall auto-close", async () => {
    const clock = { now: new Date("2026-12-20T10:00:00Z") };
    const fcm = createFakeFcm();
    const tasks: CapturedAutoSkipTask[] = [];
    const logs: StructuredLogEntry[] = [];
    const captureLogger = createStructuredLogger({
      component: "test-ticket-recall",
      sink: (entry) => logs.push(entry),
    });

    const { orgId, queueId, admin } = await seedOrgAndQueue({
      now: clock.now,
      graceTimerMinutes: 2,
    });
    const walkIn = await addWalkIn(orgId, queueId, admin.uid, "Walk-in recall", clock.now);
    const walkInTwo = await addWalkIn(orgId, queueId, admin.uid, "Walk-in drain tail", clock.now);
    const service = makeTicketService({
      clock,
      fcm,
      capturedTasks: tasks,
      logger: captureLogger,
    });

    // Call & manually skip first walk-in
    const callReq = randomUUID().toLowerCase();
    trackPath(`idempotencyKeys/${admin.uid}_${callReq}`);
    await service.advanceTicket(
      { uid: admin.uid, role: "service_provider" },
      { orgId, queueId, action: "callNext", requestId: callReq },
    );
    await service.advanceTicket(
      { uid: admin.uid, role: "service_provider" },
      { orgId, queueId, action: "skip", ticketId: walkIn.ticketId },
    );

    // Transition naturally to draining while walkInTwo is still waiting
    const sessions = new QueueSessionsService({ db, now: () => clock.now, logger: quietLogger });
    const drained = await sessions.transitionQueueStatus(
      { uid: admin.uid, role: "service_provider" },
      { orgId, queueId, action: "closeDrain" },
    );
    expect(drained.status).toBe("draining");

    // Healthy walk-in recall schedules EV-01 without FCM push
    fcm.clear();
    tasks.length = 0;
    const recalledOk = await service.advanceTicket(
      { uid: admin.uid, role: "service_provider" },
      { orgId, queueId, action: "recall", ticketId: walkIn.ticketId },
    );
    expect(recalledOk.ticket.status).toBe("called");
    expect(recalledOk.queueStatus).toBe("draining");
    expect(fcm.messages).toHaveLength(0);
    expect(tasks).toHaveLength(1);
    expect(isLowercaseUuidV4(tasks[0]!.payload.callNonce)).toBe(true);
    expect(tasks[0]!.payload.ticketId).toBe(walkIn.ticketId);
    expect(tasks[0]!.scheduleTime.toISOString()).toBe("2026-12-20T10:02:00.000Z");

    // Skip again and recall with EV-01 enqueue failing: committed outcome preserved & warning logged
    await service.advanceTicket(
      { uid: admin.uid, role: "service_provider" },
      { orgId, queueId, action: "skip", ticketId: walkIn.ticketId },
    );
    const failingService = makeTicketService({
      clock,
      fcm,
      enqueueError: new Error("simulated tasks outage"),
      logger: captureLogger,
    });
    fcm.clear();
    const recalled = await failingService.advanceTicket(
      { uid: admin.uid, role: "service_provider" },
      { orgId, queueId, action: "recall", ticketId: walkIn.ticketId },
    );
    expect(recalled.ticket.status).toBe("called");
    expect(recalled.queueStatus).toBe("draining");
    expect(fcm.messages).toHaveLength(0); // Walk-ins never receive push
    expect(
      logs.some(
        (entry) =>
          entry.event === "ev01_schedule_failed" &&
          entry.context["operation"] === "advanceTicket.recall",
      ),
    ).toBe(true);

    // Serve and complete walkIn (stays draining because walkInTwo waits)
    clock.now = new Date("2026-12-20T10:01:00Z");
    await service.advanceTicket(
      { uid: admin.uid, role: "service_provider" },
      { orgId, queueId, action: "startServing", ticketId: walkIn.ticketId },
    );
    clock.now = new Date("2026-12-20T10:02:00Z");
    const midCompleted = await service.advanceTicket(
      { uid: admin.uid, role: "service_provider" },
      { orgId, queueId, action: "complete", ticketId: walkIn.ticketId },
    );
    expect(midCompleted.queueStatus).toBe("draining");

    // Complete walkInTwo -> draining queue auto-closes to closed
    const callReq2 = randomUUID().toLowerCase();
    trackPath(`idempotencyKeys/${admin.uid}_${callReq2}`);
    await service.advanceTicket(
      { uid: admin.uid, role: "service_provider" },
      { orgId, queueId, action: "callNext", requestId: callReq2 },
    );
    await service.advanceTicket(
      { uid: admin.uid, role: "service_provider" },
      { orgId, queueId, action: "startServing", ticketId: walkInTwo.ticketId },
    );
    clock.now = new Date("2026-12-20T10:03:00Z");
    const completed = await service.advanceTicket(
      { uid: admin.uid, role: "service_provider" },
      { orgId, queueId, action: "complete", ticketId: walkInTwo.ticketId },
    );
    expect(completed.queueStatus).toBe("closed");
    expect((await db.doc(`queues/${queueId}`).get()).get("status")).toBe("closed");
  });

  it("races recall against callNext and another recall with one active slot and one reversal", async () => {
    const clock = { now: new Date("2026-12-20T11:00:00Z") };
    const fcm = createFakeFcm();
    const tasks: CapturedAutoSkipTask[] = [];
    const { orgId, queueId, fallbackCode, admin } = await seedOrgAndQueue({
      now: clock.now,
      graceTimerMinutes: 3,
    });
    const staff = await assignStaff(orgId, [queueId]);
    const c1 = await joinCustomer(fallbackCode, "en", clock.now);
    const c2 = await joinCustomer(fallbackCode, "en", clock.now);
    const c3 = await joinCustomer(fallbackCode, "en", clock.now);
    const service = makeTicketService({ clock, fcm, capturedTasks: tasks });

    // Create two missed tickets (c1, c2) while c3 waits
    for (const _ of [c1, c2]) {
      const reqId = randomUUID().toLowerCase();
      trackPath(`idempotencyKeys/${admin.uid}_${reqId}`);
      const called = await service.advanceTicket(
        { uid: admin.uid, role: "service_provider" },
        { orgId, queueId, action: "callNext", requestId: reqId },
      );
      await service.advanceTicket(
        { uid: admin.uid, role: "service_provider" },
        { orgId, queueId, action: "skip", ticketId: called.ticket.ticketId },
      );
    }

    const statsRef = db.doc(`dailyQueueStats/${queueId}_${getCairoDateString(clock.now)}`);
    expect((await statsRef.get()).get("missedCount")).toBe(2);

    // Race 1: two concurrent recalls on the SAME missed ticket (c1)
    fcm.clear();
    tasks.length = 0;
    const sameResults = await Promise.allSettled([
      service.advanceTicket(
        { uid: admin.uid, role: "service_provider" },
        { orgId, queueId, action: "recall", ticketId: c1.ticket.ticketId },
      ),
      service.advanceTicket(
        { uid: staff.uid, role: "service_provider" },
        { orgId, queueId, action: "recall", ticketId: c1.ticket.ticketId },
      ),
    ]);
    const sameWins = sameResults.filter((r) => r.status === "fulfilled");
    const sameLosses = sameResults.filter((r) => r.status === "rejected");
    expect(sameWins).toHaveLength(1);
    expect(sameLosses).toHaveLength(1);
    expectHttpsDawrError(
      (sameLosses[0] as PromiseRejectedResult).reason,
      "failed-precondition",
      "invalid_ticket_state",
    );
    expect((await statsRef.get()).get("missedCount")).toBe(1);
    expect(tasks).toHaveLength(1);
    expect(fcm.messages).toHaveLength(1);

    // Skip c1 again so slot is empty and missedCount is back to 2
    await service.advanceTicket(
      { uid: admin.uid, role: "service_provider" },
      { orgId, queueId, action: "skip", ticketId: c1.ticket.ticketId },
    );
    expect((await statsRef.get()).get("missedCount")).toBe(2);

    // Race 2: two concurrent recalls on DIFFERENT missed tickets (c1 vs c2)
    fcm.clear();
    tasks.length = 0;
    const diffResults = await Promise.allSettled([
      service.advanceTicket(
        { uid: admin.uid, role: "service_provider" },
        { orgId, queueId, action: "recall", ticketId: c1.ticket.ticketId },
      ),
      service.advanceTicket(
        { uid: staff.uid, role: "service_provider" },
        { orgId, queueId, action: "recall", ticketId: c2.ticket.ticketId },
      ),
    ]);
    const diffWins = diffResults.filter((r) => r.status === "fulfilled");
    const diffLosses = diffResults.filter((r) => r.status === "rejected");
    expect(diffWins).toHaveLength(1);
    expect(diffLosses).toHaveLength(1);
    expectHttpsDawrError(
      (diffLosses[0] as PromiseRejectedResult).reason,
      "failed-precondition",
      "active_slot_occupied",
    );
    expect((await statsRef.get()).get("missedCount")).toBe(1);
    expect(tasks).toHaveLength(1);
    expect(fcm.messages).toHaveLength(1);

    // Skip winner so slot is empty and missedCount is back to 2
    const winnerId = (diffWins[0] as PromiseFulfilledResult<{ ticket: { ticketId: string } }>)
      .value.ticket.ticketId;
    await service.advanceTicket(
      { uid: admin.uid, role: "service_provider" },
      { orgId, queueId, action: "skip", ticketId: winnerId },
    );
    expect((await statsRef.get()).get("missedCount")).toBe(2);

    // Race 3: recall (c1) vs callNext (c3)
    const raceCallReq = randomUUID().toLowerCase();
    trackPath(`idempotencyKeys/${staff.uid}_${raceCallReq}`);
    fcm.clear();
    tasks.length = 0;
    const mixedResults = await Promise.allSettled([
      service.advanceTicket(
        { uid: admin.uid, role: "service_provider" },
        { orgId, queueId, action: "recall", ticketId: c1.ticket.ticketId },
      ),
      service.advanceTicket(
        { uid: staff.uid, role: "service_provider" },
        { orgId, queueId, action: "callNext", requestId: raceCallReq },
      ),
    ]);
    const mixedWins = mixedResults.filter((r) => r.status === "fulfilled");
    const mixedLosses = mixedResults.filter((r) => r.status === "rejected");
    expect(mixedWins).toHaveLength(1);
    expect(mixedLosses).toHaveLength(1);
    expectHttpsDawrError(
      (mixedLosses[0] as PromiseRejectedResult).reason,
      "failed-precondition",
      "active_slot_occupied",
    );

    const mixedWinnerId = (mixedWins[0] as PromiseFulfilledResult<{ ticket: { ticketId: string } }>)
      .value.ticket.ticketId;
    expect([c1.ticket.ticketId, c3.ticket.ticketId]).toContain(mixedWinnerId);
    expect((await db.doc(`queues/${queueId}`).get()).get("activeTicketId")).toBe(mixedWinnerId);
    expect((await statsRef.get()).get("missedCount")).toBe(
      mixedWinnerId === c1.ticket.ticketId ? 1 : 2,
    );
    expect(tasks).toHaveLength(1);
    expect(fcm.messages).toHaveLength(1);
  });

  it("never decrements missedCount below zero when stats bucket is missing or already zero", async () => {
    const clock = { now: new Date("2026-12-20T12:00:00Z") };
    const fcm = createFakeFcm();
    const tasks: CapturedAutoSkipTask[] = [];
    const logs: StructuredLogEntry[] = [];
    const captureLogger = createStructuredLogger({
      component: "test-ticket-recall",
      sink: (entry) => logs.push(entry),
    });

    const { orgId, queueId, fallbackCode, admin } = await seedOrgAndQueue({
      now: clock.now,
      graceTimerMinutes: 3,
    });
    const joined = await joinCustomer(fallbackCode, "en", clock.now);
    const service = makeTicketService({
      clock,
      fcm,
      capturedTasks: tasks,
      logger: captureLogger,
    });

    const callReq = randomUUID().toLowerCase();
    trackPath(`idempotencyKeys/${admin.uid}_${callReq}`);
    await service.advanceTicket(
      { uid: admin.uid, role: "service_provider" },
      { orgId, queueId, action: "callNext", requestId: callReq },
    );
    await service.advanceTicket(
      { uid: admin.uid, role: "service_provider" },
      { orgId, queueId, action: "skip", ticketId: joined.ticket.ticketId },
    );

    const statsRef = db.doc(`dailyQueueStats/${queueId}_${getCairoDateString(clock.now)}`);
    await statsRef.update({ missedCount: 0 });

    await service.advanceTicket(
      { uid: admin.uid, role: "service_provider" },
      { orgId, queueId, action: "recall", ticketId: joined.ticket.ticketId },
    );

    expect((await statsRef.get()).get("missedCount")).toBe(0);
    expect(
      logs.some(
        (entry) =>
          entry.event === "recall_missed_stat_decrement_skipped" &&
          entry.context["reason"] === "missed_count_not_positive",
      ),
    ).toBe(true);

    // Also verify missing stats document branch (!statsSnap.exists)
    await service.advanceTicket(
      { uid: admin.uid, role: "service_provider" },
      { orgId, queueId, action: "skip", ticketId: joined.ticket.ticketId },
    );
    await statsRef.delete();
    logs.length = 0;

    await service.advanceTicket(
      { uid: admin.uid, role: "service_provider" },
      { orgId, queueId, action: "recall", ticketId: joined.ticket.ticketId },
    );
    expect((await statsRef.get()).exists).toBe(false);
    expect(
      logs.some(
        (entry) =>
          entry.event === "recall_missed_stat_decrement_skipped" &&
          entry.context["reason"] === "stats_doc_missing",
      ),
    ).toBe(true);
  });
});
