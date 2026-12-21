import fs from "node:fs";
import path from "node:path";
import { randomUUID } from "node:crypto";
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
  type RulesTestEnvironment,
} from "@firebase/rules-unit-testing";
import { deleteApp, initializeApp, type App } from "firebase-admin/app";
import { getAuth, type Auth } from "firebase-admin/auth";
import { getFirestore, Timestamp, type Firestore } from "firebase-admin/firestore";
import { afterAll, afterEach, beforeAll, describe, expect, it } from "vitest";
import {
  AccountLifecycleService,
  createFirebaseAuthBoundary,
} from "../../src/commands/account/account-service";
import { createEv03AlertDispatcher } from "../../src/commands/account/ev03-dispatcher";
import { createFirestoreOrganizationStore } from "../../src/commands/organizations/firestore-store";
import { executeCreateOrganization } from "../../src/commands/organizations/service";
import { QueueJoinService } from "../../src/commands/queue-join/service";
import { QueueSessionsService } from "../../src/commands/queue-sessions/service";
import { QueueManagementService } from "../../src/commands/queues/service";
import { executeCreateStaffInvite, executeRedeemStaffInvite } from "../../src/commands/team";
import { executeCancelTicket } from "../../src/commands/ticket-cancellation/service";
import {
  TicketService,
  type CapturedAutoSkipTask,
} from "../../src/commands/ticket-service/service";
import type { FcmMessagingLike, QueueAlertMessage } from "../../src/integrations";
import {
  createStructuredLogger,
  getCairoDateString,
  getCairoHourKey,
  getStaffReadableUntilForCairoDate,
  type Language,
} from "../../src/shared";
import { createTimerAlertSenders } from "../../src/timers/alerts";
import { executeAutoSkipGraceTimer } from "../../src/timers/auto-skip";
import { assertIsolatedEmulatorEnv, type IsolatedEmulatorEnv } from "./guard";

const RULES_PATH = path.resolve(__dirname, "../../../firebase/firestore.rules");
const run = randomUUID().slice(0, 10);
const password = "bjSyntheticPassword123!";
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

function previousCairoDateString(dateCairo: string): string {
  const [y, m, d] = dateCairo.split("-").map(Number);
  const prev = new Date(Date.UTC(y!, m! - 1, d! - 1));
  return prev.toISOString().slice(0, 10);
}

describe("SPEC-2.1–2.3 full backend journey & Access Rules verification", () => {
  let env: IsolatedEmulatorEnv;
  let app: App;
  let db: Firestore;
  let auth: Auth;
  let rulesEnv: RulesTestEnvironment;
  let nextUser = 0;
  const users: string[] = [];
  const docPaths: string[] = [];

  const quietLogger = createStructuredLogger({
    component: "test-backend-journey",
    sink: () => undefined,
  });

  function trackPath(docPath: string): string {
    docPaths.push(docPath);
    return docPath;
  }

  beforeAll(async () => {
    env = assertIsolatedEmulatorEnv();
    app = initializeApp({ projectId: env.projectId }, `bj-test-${run}`);
    db = getFirestore(app);
    auth = getAuth(app);
    rulesEnv = await initializeTestEnvironment({
      projectId: env.projectId,
      firestore: {
        rules: fs.readFileSync(RULES_PATH, "utf8"),
      },
    });
  });

  afterEach(async () => {
    while (docPaths.length > 0) {
      const docPath = docPaths.pop()!;
      await db.doc(docPath).delete().catch(() => undefined);
    }
    while (users.length > 0) {
      const uid = users.pop()!;
      await auth.deleteUser(uid).catch(() => undefined);
    }
  });

  afterAll(async () => {
    await rulesEnv.cleanup();
    await deleteApp(app);
  });

  async function registerAccount(options: {
    role: "customer" | "service_provider";
    displayName: string;
    language: Language;
    fcmToken: string | null;
    accountService: AccountLifecycleService;
  }) {
    const uid = `bj-${run}-${nextUser++}`;
    const email = `${uid}@example.test`;
    await auth.createUser({
      uid,
      email,
      password,
      displayName: options.displayName,
      emailVerified: true,
    });
    users.push(uid);

    await options.accountService.registerUser(
      { uid, rawIdToken: null },
      undefined,
      {
        role: options.role,
        displayName: options.displayName,
        language: options.language,
        fcmToken: options.fcmToken,
      },
    );
    trackPath(`users/${uid}`);
    trackPath(`userPrivate/${uid}`);
    return { uid, email, displayName: options.displayName, fcmToken: options.fcmToken };
  }

  it("runs Org/Staff setup, mixed admissions, cancel, service, miss, recall, drain, stats/ETA, alerts and Access Rules", async () => {
    // Anchor controlled clock to real today's Cairo date at 09:00 UTC (11:00–12:00 Cairo)
    // so DB-12.staffReadableUntil is strictly in the future of emulator request.time.
    const todayCairo = getCairoDateString(new Date());
    const priorCairo = previousCairoDateString(todayCairo);
    const clock = { now: new Date(`${todayCairo}T09:00:00Z`) };
    expect(getCairoDateString(clock.now)).toBe(todayCairo);

    const fcm = createFakeFcm();
    const tasks: CapturedAutoSkipTask[] = [];
    const ev03Dispatcher = createEv03AlertDispatcher({
      db,
      messaging: fcm.messaging,
      logger: quietLogger,
    });

    const accountService = new AccountLifecycleService({
      db,
      auth: createFirebaseAuthBoundary(auth),
      logger: quietLogger,
      now: () => clock.now,
      onApproachingTurnEligible: async (candidates) => {
        await ev03Dispatcher(candidates);
      },
    });
    const orgStore = createFirestoreOrganizationStore(db);
    const queueMgmt = new QueueManagementService({
      db,
      now: () => clock.now,
      hostingOrigin: () => origin,
      logger: quietLogger,
    });
    const sessions = new QueueSessionsService({
      db,
      now: () => clock.now,
      logger: quietLogger,
      messaging: fcm.messaging,
    });
    const joinService = new QueueJoinService({
      db,
      hostingOrigin: origin,
      now: () => clock.now,
    });
    const ticketService = new TicketService({
      db,
      now: () => clock.now,
      logger: quietLogger,
      messaging: fcm.messaging,
      enqueueAutoSkip: async (payload, taskOptions) => {
        tasks.push({ payload, scheduleTime: taskOptions.scheduleTime });
      },
    });
    const timerAlerts = createTimerAlertSenders({
      db,
      messaging: fcm.messaging,
      logger: quietLogger,
    });

    // 1. Register accounts (API-01) & update profile (API-02)
    const adminA = await registerAccount({
      role: "service_provider",
      displayName: "Admin Alpha",
      language: "en",
      fcmToken: null,
      accountService,
    });
    const staffA = await registerAccount({
      role: "service_provider",
      displayName: "Staff Alpha",
      language: "en",
      fcmToken: null,
      accountService,
    });
    const adminB = await registerAccount({
      role: "service_provider",
      displayName: "Admin Beta",
      language: "en",
      fcmToken: null,
      accountService,
    });
    const c1 = await registerAccount({
      role: "customer",
      displayName: "Nour Arabic",
      language: "ar",
      fcmToken: `fcm-c1-${run}`,
      accountService,
    });
    const c2 = await registerAccount({
      role: "customer",
      displayName: "Karim English",
      language: "en",
      fcmToken: `fcm-c2-${run}`,
      accountService,
    });
    const c3 = await registerAccount({
      role: "customer",
      displayName: "Salma Arabic",
      language: "ar",
      fcmToken: `fcm-c3-${run}`,
      accountService,
    });
    const c4 = await registerAccount({
      role: "customer",
      displayName: "Omar English",
      language: "en",
      fcmToken: `fcm-c4-${run}`,
      accountService,
    });

    await accountService.updateUserProfile(c2.uid, "customer", {
      displayName: "Karim Updated",
      language: undefined,
      fcmToken: { present: false },
    });

    // 2. Create Org A & Org B (API-04)
    const orgAReq = randomUUID().toLowerCase();
    trackPath(`idempotencyKeys/${adminA.uid}_${orgAReq}`);
    const authTimeSeconds = Math.floor(clock.now.getTime() / 1000);
    const orgA = (
      await executeCreateOrganization(
        { store: orgStore, now: () => clock.now },
        {
          uid: adminA.uid,
          role: "service_provider",
          emailVerified: true,
          authTimeSeconds,
        },
        {
          requestId: orgAReq,
          nameAr: "عيادة النيل",
          nameEn: "Nile Clinic",
          category: "clinic",
        },
      )
    ).organization;
    trackPath(`organizations/${orgA.orgId}`);

    const orgBReq = randomUUID().toLowerCase();
    trackPath(`idempotencyKeys/${adminB.uid}_${orgBReq}`);
    const orgB = (
      await executeCreateOrganization(
        { store: orgStore, now: () => clock.now },
        {
          uid: adminB.uid,
          role: "service_provider",
          emailVerified: true,
          authTimeSeconds,
        },
        {
          requestId: orgBReq,
          nameAr: "مكتب آخر",
          nameEn: "Other Office",
          category: "other",
        },
      )
    ).organization;
    trackPath(`organizations/${orgB.orgId}`);

    // 3. Create Queues (API-11): Q1 assigned to Staff, Q2 unassigned
    const q1Req = randomUUID().toLowerCase();
    trackPath(`idempotencyKeys/${adminA.uid}_${q1Req}`);
    const q1 = (
      await queueMgmt.createQueue(
        { uid: adminA.uid, role: "service_provider" },
        {
          requestId: q1Req,
          orgId: orgA.orgId,
          nameAr: "شباك الاستقبال",
          nameEn: "Reception Window",
          prefix: "A",
          defaultServiceMinutes: 5,
          alertThreshold: 1,
          graceTimerMinutes: 3,
          capacityCap: 50,
        },
      )
    ).queue;
    trackPath(`queues/${q1.queueId}`);
    trackPath(`publicQueueProjections/${q1.queueId}`);
    trackPath(`queueCodes/${q1.fallbackCode}`);

    const q2Req = randomUUID().toLowerCase();
    trackPath(`idempotencyKeys/${adminA.uid}_${q2Req}`);
    const q2 = (
      await queueMgmt.createQueue(
        { uid: adminA.uid, role: "service_provider" },
        {
          requestId: q2Req,
          orgId: orgA.orgId,
          nameAr: "شباك الدفع",
          nameEn: "Billing Window",
          prefix: "B",
        },
      )
    ).queue;
    trackPath(`queues/${q2.queueId}`);
    trackPath(`publicQueueProjections/${q2.queueId}`);
    trackPath(`queueCodes/${q2.fallbackCode}`);

    // 4. Invite Staff for Q1 (API-07, shareable code) & redeem (API-09)
    const invReq = randomUUID().toLowerCase();
    trackPath(`idempotencyKeys/${adminA.uid}_${invReq}`);
    const inviteRes = await executeCreateStaffInvite(
      {
        auth: { uid: adminA.uid, role: "service_provider", emailVerified: true },
        data: {
          requestId: invReq,
          orgId: orgA.orgId,
          assignedQueueIds: [q1.queueId],
          email: null,
        },
      },
      { db, now: () => clock.now, logger: quietLogger },
    );
    trackPath(`staffInvites/${inviteRes.invite.inviteId}`);
    expect(inviteRes.emailSent).toBe(false);

    const redeemed = await executeRedeemStaffInvite(
      {
        auth: { uid: staffA.uid, role: "service_provider", emailVerified: true },
        data: { inviteCode: inviteRes.invite.inviteCode },
      },
      { db, now: () => clock.now },
    );
    trackPath(`staffMembers/${orgA.orgId}_${staffA.uid}`);
    trackPath(`rateLimits/${staffA.uid}_redeemStaffInvite`);
    expect(redeemed.assignedQueueIds).toEqual([q1.queueId]);

    // 5. Open Q1 (API-20)
    const opened = await sessions.transitionQueueStatus(
      { uid: staffA.uid, role: "service_provider" },
      { orgId: orgA.orgId, queueId: q1.queueId, action: "open" },
    );
    expect(opened.status).toBe("open");
    const sessionId = opened.sessionId!;
    const statsPath = trackPath(`dailyQueueStats/${q1.queueId}_${todayCairo}`);

    // Seed prior-day stats for Staff prior-day denial check
    const priorStatsPath = trackPath(`dailyQueueStats/${q1.queueId}_${priorCairo}`);
    await db.doc(priorStatsPath).set({
      orgId: orgA.orgId,
      queueId: q1.queueId,
      dateCairo: priorCairo,
      completedCount: 2,
      autoClosedCount: 0,
      missedCount: 0,
      canceledCount: 0,
      totalWaitSeconds: 200,
      waitSampleCount: 2,
      totalValidServiceSeconds: 300,
      validServiceSampleCount: 2,
      hourlyCounts: { "10": 2 },
      staffReadableUntil: Timestamp.fromDate(getStaffReadableUntilForCairoDate(priorCairo)),
      purgeAt: Timestamp.fromMillis(
        getStaffReadableUntilForCairoDate(priorCairo).getTime() + 365 * 24 * 60 * 60 * 1000,
      ),
      updatedAt: Timestamp.fromDate(getStaffReadableUntilForCairoDate(priorCairo)),
    });

    // 6. Mixed admissions: A-001 (app ar), A-002 (walk-in), A-003 (app en), A-004 (app ar), A-005 (app en)
    const t1 = (
      await joinService.join(c1.uid, { codeOrUrl: q1.fallbackCode })
    ).ticket;
    trackPath(`tickets/${t1.ticketId}`);
    trackPath(`rateLimits/${c1.uid}_joinQueue`);

    clock.now = new Date(clock.now.getTime() + 10_000);
    const w1Req = randomUUID().toLowerCase();
    trackPath(`idempotencyKeys/${staffA.uid}_${w1Req}`);
    const t2 = (
      await sessions.addWalkInTicket(
        { uid: staffA.uid, role: "service_provider" },
        { requestId: w1Req, orgId: orgA.orgId, queueId: q1.queueId, walkInLabel: "Desk Visitor" },
      )
    ).ticket;
    trackPath(`tickets/${t2.ticketId}`);

    clock.now = new Date(clock.now.getTime() + 10_000);
    const t3 = (
      await joinService.join(c2.uid, { codeOrUrl: q1.fallbackCode })
    ).ticket;
    trackPath(`tickets/${t3.ticketId}`);
    trackPath(`rateLimits/${c2.uid}_joinQueue`);

    clock.now = new Date(clock.now.getTime() + 10_000);
    const t4 = (
      await joinService.join(c3.uid, { codeOrUrl: q1.fallbackCode })
    ).ticket;
    trackPath(`tickets/${t4.ticketId}`);
    trackPath(`rateLimits/${c3.uid}_joinQueue`);

    clock.now = new Date(clock.now.getTime() + 10_000);
    const t5 = (
      await joinService.join(c4.uid, { codeOrUrl: q1.fallbackCode })
    ).ticket;
    trackPath(`tickets/${t5.ticketId}`);
    trackPath(`rateLimits/${c4.uid}_joinQueue`);

    expect([t1, t2, t3, t4, t5].map((t) => t.ticketNumber)).toEqual([
      "A-001",
      "A-002",
      "A-003",
      "A-004",
      "A-005",
    ]);
    expect(t3.displayLabel).toBe("Karim Updated");
    let proj = await db.doc(`publicQueueProjections/${q1.queueId}`).get();
    expect(proj.get("waitingTicketIds")).toEqual([
      t1.ticketId,
      t2.ticketId,
      t3.ticketId,
      t4.ticketId,
      t5.ticketId,
    ]);
    expect(proj.get("countedSessionTickets")).toBe(5);

    // 7. Customer 4 cancels A-005 (API-17)
    clock.now = new Date(clock.now.getTime() + 10_000);
    await executeCancelTicket(
      {
        db,
        logger: quietLogger,
        now: () => clock.now,
        onApproachingTurnEligible: async (candidates) => {
          await ev03Dispatcher(candidates);
        },
      },
      { uid: c4.uid, role: "customer" },
      { ticketId: t5.ticketId },
    );
    trackPath(`rejoinCooldowns/${c4.uid}_${q1.queueId}`);

    proj = await db.doc(`publicQueueProjections/${q1.queueId}`).get();
    expect(proj.get("waitingTicketIds")).toEqual([
      t1.ticketId,
      t2.ticketId,
      t3.ticketId,
      t4.ticketId,
    ]);
    expect(proj.get("countedSessionTickets")).toBe(4);

    // 8. Serve & complete A-001 (app ar, 180s -> sample #1, still default 5 min)
    const call1Req = randomUUID().toLowerCase();
    trackPath(`idempotencyKeys/${staffA.uid}_${call1Req}`);
    clock.now = new Date(clock.now.getTime() + 60_000);
    await ticketService.advanceTicket(
      { uid: staffA.uid, role: "service_provider" },
      { orgId: orgA.orgId, queueId: q1.queueId, action: "callNext", requestId: call1Req },
    );
    expect(fcm.messages).toHaveLength(1);
    expect(fcm.messages[0]!.token).toBe(c1.fcmToken);
    expect(fcm.messages[0]!.data["eventType"]).toBe("turn_called");
    expect(fcm.messages[0]!.notification.title).toContain("A-001");
    expect(fcm.messages[0]!.notification.title).toMatch(/[\u0600-\u06FF]/);
    fcm.clear();

    clock.now = new Date(clock.now.getTime() + 30_000);
    await ticketService.advanceTicket(
      { uid: staffA.uid, role: "service_provider" },
      { orgId: orgA.orgId, queueId: q1.queueId, action: "startServing", ticketId: t1.ticketId },
    );
    const serve1Start = clock.now;

    clock.now = new Date(clock.now.getTime() + 180_000);
    const done1 = await ticketService.advanceTicket(
      { uid: staffA.uid, role: "service_provider" },
      { orgId: orgA.orgId, queueId: q1.queueId, action: "complete", ticketId: t1.ticketId },
    );
    expect(done1.effectiveAvgServiceMinutes).toBe(5);
    // Completing A-001 leaves A-002 (walk-in, 0 ahead) and A-003 (c2, 1 ahead <= threshold 1)
    expect(
      fcm.messages
        .filter((m) => m.data["eventType"] === "turn_approaching")
        .map((m) => m.token),
    ).toEqual([c2.fcmToken]);
    fcm.clear();

    // 9. Serve & complete A-002 (walk-in, 240s -> sample #2, still default 5 min, NO push)
    const call2Req = randomUUID().toLowerCase();
    trackPath(`idempotencyKeys/${staffA.uid}_${call2Req}`);
    await ticketService.advanceTicket(
      { uid: staffA.uid, role: "service_provider" },
      { orgId: orgA.orgId, queueId: q1.queueId, action: "callNext", requestId: call2Req },
    );
    expect(fcm.messages).toHaveLength(0);

    clock.now = new Date(clock.now.getTime() + 20_000);
    await ticketService.advanceTicket(
      { uid: staffA.uid, role: "service_provider" },
      { orgId: orgA.orgId, queueId: q1.queueId, action: "startServing", ticketId: t2.ticketId },
    );
    const serve2Start = clock.now;

    clock.now = new Date(clock.now.getTime() + 240_000);
    const done2 = await ticketService.advanceTicket(
      { uid: staffA.uid, role: "service_provider" },
      { orgId: orgA.orgId, queueId: q1.queueId, action: "complete", ticketId: t2.ticketId },
    );
    expect(done2.effectiveAvgServiceMinutes).toBe(5);
    // Completing A-002 drops A-004 (c3) from 2 -> 1 ahead; c2 was already alerted once (DR-16)
    const approachingTokensOnDone2 = fcm.messages
      .filter((m) => m.data["eventType"] === "turn_approaching")
      .map((m) => m.token);
    expect(approachingTokensOnDone2).toEqual([c3.fcmToken]);
    fcm.clear();

    // 10. Call A-003 (app en), let EV-01 auto-skip it
    const call3Req = randomUUID().toLowerCase();
    trackPath(`idempotencyKeys/${staffA.uid}_${call3Req}`);
    tasks.length = 0;
    await ticketService.advanceTicket(
      { uid: staffA.uid, role: "service_provider" },
      { orgId: orgA.orgId, queueId: q1.queueId, action: "callNext", requestId: call3Req },
    );
    const t3FirstTask = tasks[0]!;
    expect(fcm.messages.map((m) => [m.token, m.data["eventType"]])).toEqual([
      [c2.fcmToken, "turn_called"],
    ]);
    expect(tasks).toHaveLength(1);
    expect(t3FirstTask.payload.ticketId).toBe(t3.ticketId);
    expect(fcm.messages[0]!.notification.title).not.toMatch(/[\u0600-\u06FF]/);
    fcm.clear();

    clock.now = new Date(t3FirstTask.scheduleTime.getTime());
    const autoSkipRes = await executeAutoSkipGraceTimer(
      { db, now: () => clock.now, logger: quietLogger, ...timerAlerts },
      t3FirstTask.payload,
    );
    expect(autoSkipRes.outcome).toBe("missed");
    expect(fcm.messages.map((m) => [m.token, m.data["eventType"]])).toEqual([
      [c2.fcmToken, "ticket_missed"],
    ]);
    expect((await db.doc(statsPath).get()).get("missedCount")).toBe(1);
    fcm.clear();

    // 11. Recall A-003, stale task ignored, immediately serve & complete (300s -> sample #3 -> ETA 4.0 min!)
    clock.now = new Date(clock.now.getTime() + 60_000);
    tasks.length = 0;
    const recalledT3 = await ticketService.advanceTicket(
      { uid: staffA.uid, role: "service_provider" },
      { orgId: orgA.orgId, queueId: q1.queueId, action: "recall", ticketId: t3.ticketId },
    );
    expect(recalledT3.ticket.status).toBe("called");
    expect(recalledT3.ticket.ticketNumber).toBe("A-003");
    expect(recalledT3.ticket.finalizedAt).toBeNull();
    expect((await db.doc(statsPath).get()).get("missedCount")).toBe(0);
    expect(fcm.messages.map((m) => [m.token, m.data["eventType"]])).toEqual([
      [c2.fcmToken, "turn_called"],
    ]);
    expect(tasks).toHaveLength(1);
    expect(tasks[0]!.payload.ticketId).toBe(t3.ticketId);
    expect(tasks[0]!.payload.callNonce).not.toBe(t3FirstTask.payload.callNonce);
    expect(fcm.messages[0]!.notification.title).not.toMatch(/[\u0600-\u06FF]/);
    fcm.clear();

    const staleRes = await executeAutoSkipGraceTimer(
      { db, now: () => clock.now, logger: quietLogger, ...timerAlerts },
      t3FirstTask.payload,
    );
    expect(staleRes).toMatchObject({ outcome: "noop", reason: "nonce_mismatch" });

    clock.now = new Date(clock.now.getTime() + 15_000);
    await ticketService.advanceTicket(
      { uid: staffA.uid, role: "service_provider" },
      { orgId: orgA.orgId, queueId: q1.queueId, action: "startServing", ticketId: t3.ticketId },
    );
    const serve3Start = clock.now;

    clock.now = new Date(clock.now.getTime() + 300_000);
    const done3 = await ticketService.advanceTicket(
      { uid: staffA.uid, role: "service_provider" },
      { orgId: orgA.orgId, queueId: q1.queueId, action: "complete", ticketId: t3.ticketId },
    );
    // Mean of [180, 240, 300] = 240s = 4.0 min
    expect(done3.effectiveAvgServiceMinutes).toBe(4);
    fcm.clear();

    // 12. Admit walk-in A-006 so draining stays open across A-004's recall/completion
    const w2Req = randomUUID().toLowerCase();
    trackPath(`idempotencyKeys/${adminA.uid}_${w2Req}`);
    const t6 = (
      await sessions.addWalkInTicket(
        { uid: adminA.uid, role: "service_provider" },
        { requestId: w2Req, orgId: orgA.orgId, queueId: q1.queueId, walkInLabel: "Last Walk-in" },
      )
    ).ticket;
    trackPath(`tickets/${t6.ticketId}`);

    const draining = await sessions.transitionQueueStatus(
      { uid: adminA.uid, role: "service_provider" },
      { orgId: orgA.orgId, queueId: q1.queueId, action: "closeDrain" },
    );
    expect(draining.status).toBe("draining");

    // Call & manually skip A-004 (ar EV-05), then recall A-004 while draining, serve & complete
    const call4Req = randomUUID().toLowerCase();
    trackPath(`idempotencyKeys/${staffA.uid}_${call4Req}`);
    await ticketService.advanceTicket(
      { uid: staffA.uid, role: "service_provider" },
      { orgId: orgA.orgId, queueId: q1.queueId, action: "callNext", requestId: call4Req },
    );
    fcm.clear();
    await ticketService.advanceTicket(
      { uid: staffA.uid, role: "service_provider" },
      { orgId: orgA.orgId, queueId: q1.queueId, action: "skip", ticketId: t4.ticketId },
    );
    expect(fcm.messages.map((m) => [m.token, m.data["eventType"]])).toEqual([
      [c3.fcmToken, "ticket_missed"],
    ]);
    fcm.clear();

    tasks.length = 0;
    const recall4 = await ticketService.advanceTicket(
      { uid: staffA.uid, role: "service_provider" },
      { orgId: orgA.orgId, queueId: q1.queueId, action: "recall", ticketId: t4.ticketId },
    );
    expect(recall4.queueStatus).toBe("draining");
    expect(tasks).toHaveLength(1);
    expect(tasks[0]!.payload.ticketId).toBe(t4.ticketId);
    expect(fcm.messages.map((m) => [m.token, m.data["eventType"]])).toEqual([
      [c3.fcmToken, "turn_called"],
    ]);
    expect(fcm.messages[0]!.notification.title).toMatch(/[\u0600-\u06FF]/);
    fcm.clear();

    clock.now = new Date(clock.now.getTime() + 10_000);
    await ticketService.advanceTicket(
      { uid: staffA.uid, role: "service_provider" },
      { orgId: orgA.orgId, queueId: q1.queueId, action: "startServing", ticketId: t4.ticketId },
    );
    const serve4Start = clock.now;

    clock.now = new Date(clock.now.getTime() + 180_000);
    const done4 = await ticketService.advanceTicket(
      { uid: staffA.uid, role: "service_provider" },
      { orgId: orgA.orgId, queueId: q1.queueId, action: "complete", ticketId: t4.ticketId },
    );
    expect(done4.queueStatus).toBe("draining");
    // Mean of [180, 240, 300, 180] = 225s = 3.75 min
    expect(done4.effectiveAvgServiceMinutes).toBe(3.75);

    // Final walk-in A-006 completes and auto-closes draining queue to closed
    const call6Req = randomUUID().toLowerCase();
    trackPath(`idempotencyKeys/${staffA.uid}_${call6Req}`);
    await ticketService.advanceTicket(
      { uid: staffA.uid, role: "service_provider" },
      { orgId: orgA.orgId, queueId: q1.queueId, action: "callNext", requestId: call6Req },
    );
    clock.now = new Date(clock.now.getTime() + 10_000);
    await ticketService.advanceTicket(
      { uid: staffA.uid, role: "service_provider" },
      { orgId: orgA.orgId, queueId: q1.queueId, action: "startServing", ticketId: t6.ticketId },
    );
    const serve6Start = clock.now;

    clock.now = new Date(clock.now.getTime() + 300_000);
    const done6 = await ticketService.advanceTicket(
      { uid: staffA.uid, role: "service_provider" },
      { orgId: orgA.orgId, queueId: q1.queueId, action: "complete", ticketId: t6.ticketId },
    );
    expect(done6.queueStatus).toBe("closed");
    // Mean of [180, 240, 300, 180, 300] = 240s = 4.0 min
    expect(done6.effectiveAvgServiceMinutes).toBe(4);

    // 13. Assert final projection & DailyQueueStats
    proj = await db.doc(`publicQueueProjections/${q1.queueId}`).get();
    expect(proj.get("status")).toBe("closed");
    expect(proj.get("sessionId")).toBe(sessionId);
    expect(proj.get("waitingTicketIds")).toEqual([]);
    expect(proj.get("countedSessionTickets")).toBe(5);
    expect(proj.get("nowServingNumber")).toBeNull();
    expect(proj.get("activeTicketStatus")).toBeNull();
    expect(proj.get("effectiveAvgServiceMinutes")).toBe(4);

    const expectedTotalWait = [t1, t2, t3, t4, t6].reduce((sum, ticket, i) => {
      const serveStart = [serve1Start, serve2Start, serve3Start, serve4Start, serve6Start][i]!;
      return sum + Math.floor((serveStart.getTime() - Date.parse(ticket.joinedAt)) / 1000);
    }, 0);

    const stats = await db.doc(statsPath).get();
    expect(stats.get("completedCount")).toBe(5);
    expect(stats.get("autoClosedCount")).toBe(0);
    expect(stats.get("missedCount")).toBe(0);
    expect(stats.get("canceledCount")).toBe(1);
    expect(stats.get("waitSampleCount")).toBe(5);
    expect(stats.get("totalWaitSeconds")).toBe(expectedTotalWait);
    expect(stats.get("validServiceSampleCount")).toBe(5);
    expect(stats.get("totalValidServiceSeconds")).toBe(180 + 240 + 300 + 180 + 300);

    const expectedHourCounts: Record<string, number> = {};
    for (const start of [serve1Start, serve2Start, serve3Start, serve4Start, serve6Start]) {
      const h = getCairoHourKey(start);
      expectedHourCounts[h] = (expectedHourCounts[h] ?? 0) + 1;
    }
    expect(stats.get("hourlyCounts")).toEqual(expectedHourCounts);

    // Seed Org B queue and prior-session Org A ticket for cross-tenant & prior-session rule denials
    const qbReq = randomUUID().toLowerCase();
    trackPath(`idempotencyKeys/${adminB.uid}_${qbReq}`);
    const qb = (
      await queueMgmt.createQueue(
        { uid: adminB.uid, role: "service_provider" },
        {
          requestId: qbReq,
          orgId: orgB.orgId,
          nameAr: "شباك آخر",
          nameEn: "Other Window",
          prefix: "X",
        },
      )
    ).queue;
    trackPath(`queues/${qb.queueId}`);
    trackPath(`publicQueueProjections/${qb.queueId}`);
    trackPath(`queueCodes/${qb.fallbackCode}`);
    const priorSessionTicketId = `tkt_prior_${run}`;
    trackPath(`tickets/${priorSessionTicketId}`);
    await db.doc(`tickets/${priorSessionTicketId}`).set({
      ticketId: priorSessionTicketId,
      queueId: q1.queueId,
      orgId: orgA.orgId,
      sessionId: "ses_prior_closed_001",
      customerUid: c1.uid,
      status: "completed",
    });

    // 14. Exercise Access Rules for Customer, assigned Staff, Admin and cross-tenant denials
    const c1Db = rulesEnv.authenticatedContext(c1.uid, { role: "customer" }).firestore();
    const staffDb = rulesEnv.authenticatedContext(staffA.uid, { role: "service_provider" }).firestore();
    const adminADb = rulesEnv.authenticatedContext(adminA.uid, { role: "service_provider" }).firestore();
    const adminBDb = rulesEnv.authenticatedContext(adminB.uid, { role: "service_provider" }).firestore();

    // Allowed Customer reads
    await assertSucceeds(c1Db.doc(`users/${c1.uid}`).get());
    await assertSucceeds(c1Db.doc(`tickets/${t1.ticketId}`).get());
    await assertSucceeds(c1Db.doc(`publicQueueProjections/${q1.queueId}`).get());
    // Denied Customer reads & writes
    await assertFails(c1Db.doc(`tickets/${t3.ticketId}`).get());
    await assertFails(c1Db.doc(`queues/${q1.queueId}`).get());
    await assertFails(c1Db.doc(statsPath).get());
    await assertFails(c1Db.doc(`userPrivate/${c1.uid}`).get());
    await assertFails(c1Db.doc(`tickets/${t1.ticketId}`).update({ status: "canceled" }));

    // Allowed assigned Staff reads
    await assertSucceeds(staffDb.doc(`organizations/${orgA.orgId}`).get());
    await assertSucceeds(staffDb.doc(`queues/${q1.queueId}`).get());
    await assertSucceeds(staffDb.doc(`tickets/${t3.ticketId}`).get());
    await assertSucceeds(staffDb.doc(statsPath).get());
    // Denied Staff reads (prior-day stats, list stats, prior-session ticket, unassigned & cross-tenant)
    await assertFails(staffDb.doc(priorStatsPath).get());
    await assertFails(
      staffDb.collection("dailyQueueStats").where("orgId", "==", orgA.orgId).get(),
    );
    await assertFails(staffDb.doc(`tickets/${priorSessionTicketId}`).get());
    await assertFails(staffDb.doc(`queues/${q2.queueId}`).get());
    await assertFails(staffDb.doc(`organizations/${orgB.orgId}`).get());
    await assertFails(staffDb.doc(`queues/${qb.queueId}`).get());
    await assertFails(staffDb.doc(`userPrivate/${c1.uid}`).get());

    // Allowed Admin A reads (including prior-day stats, list stats, and team)
    await assertSucceeds(adminADb.doc(`organizations/${orgA.orgId}`).get());
    await assertSucceeds(adminADb.doc(`queues/${q1.queueId}`).get());
    await assertSucceeds(adminADb.doc(`queues/${q2.queueId}`).get());
    await assertSucceeds(adminADb.doc(`staffMembers/${orgA.orgId}_${staffA.uid}`).get());
    await assertSucceeds(adminADb.doc(`staffInvites/${inviteRes.invite.inviteId}`).get());
    await assertSucceeds(adminADb.doc(`tickets/${t1.ticketId}`).get());
    await assertSucceeds(adminADb.doc(statsPath).get());
    await assertSucceeds(adminADb.doc(priorStatsPath).get());
    await assertSucceeds(
      adminADb
        .collection("dailyQueueStats")
        .where("orgId", "==", orgA.orgId)
        .orderBy("dateCairo", "asc")
        .get(),
    );
    // Denied cross-tenant Admin B reads & direct writes
    await assertFails(adminBDb.doc(`organizations/${orgA.orgId}`).get());
    await assertFails(adminBDb.doc(`queues/${q1.queueId}`).get());
    await assertFails(adminBDb.doc(`tickets/${t1.ticketId}`).get());
    await assertFails(adminBDb.doc(statsPath).get());
    await assertFails(adminADb.doc(`queues/${q1.queueId}`).update({ status: "open" }));
  });
});
