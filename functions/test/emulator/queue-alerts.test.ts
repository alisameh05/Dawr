import { randomUUID } from "node:crypto";
import { deleteApp, initializeApp, type App } from "firebase-admin/app";
import { getAuth, type Auth } from "firebase-admin/auth";
import { getFirestore, Timestamp, type Firestore } from "firebase-admin/firestore";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import {
  AccountLifecycleService,
  createFirebaseAuthBoundary,
} from "../../src/commands/account/account-service";
import { createEv03AlertDispatcher } from "../../src/commands/account/ev03-dispatcher";
import { QueueJoinService } from "../../src/commands/queue-join/service";
import {
  FCM_MAX_PAYLOAD_BYTES,
  FCM_NOTIFICATION_CHANNEL_ID,
  type FcmMessagingLike,
  type QueueAlertMessage,
} from "../../src/integrations";
import {
  createStructuredLogger,
  isLowercaseUuidV4,
  type StructuredLogEntry,
} from "../../src/shared";
import { assertIsolatedEmulatorEnv, type IsolatedEmulatorEnv } from "./guard";

let env: IsolatedEmulatorEnv;
let app: App;
let db: Firestore;
let auth: Auth;

const NOW = new Date("2026-12-20T10:00:00.000Z");
const NOW_TS = Timestamp.fromDate(NOW);
const AUTH_TIME_SECONDS = Math.floor(NOW.getTime() / 1000) - 30;

function uniqueId(prefix: string): string {
  return `${prefix}_${randomUUID().replace(/-/g, "").slice(0, 12)}`;
}

async function clearFirestoreEmulator(): Promise<void> {
  const response = await fetch(
    `http://${env.firestore.raw}/emulator/v1/projects/${env.projectId}/databases/(default)/documents`,
    { method: "DELETE" },
  );
  if (!response.ok) {
    throw new Error(`Failed to clear Firestore emulator: HTTP ${response.status}`);
  }
}

async function clearAuthEmulator(): Promise<void> {
  const response = await fetch(
    `http://${env.auth.raw}/emulator/v1/projects/${env.projectId}/accounts`,
    { method: "DELETE" },
  );
  if (!response.ok) {
    throw new Error(`Failed to clear Auth emulator: HTTP ${response.status}`);
  }
}

async function seedUser(params: {
  readonly uid: string;
  readonly displayName: string;
  readonly language: "ar" | "en";
  readonly fcmToken: string | null;
  readonly createAuthUser?: boolean;
}): Promise<void> {
  if (params.createAuthUser !== false) {
    await auth.createUser({
      uid: params.uid,
      email: `${params.uid}@example.test`,
      password: "SyntheticPassword!123",
      emailVerified: true,
    });
    await auth.setCustomUserClaims(params.uid, { role: "customer" });
  }
  await db.doc(`users/${params.uid}`).set({
    uid: params.uid,
    role: "customer",
    displayName: params.displayName,
    language: params.language,
    orgId: null,
    memberRole: null,
    assignedQueueIds: [],
    hasFcmToken: params.fcmToken !== null,
    lastJoinAt: null,
    createdAt: NOW_TS,
    updatedAt: NOW_TS,
  });
  await db.doc(`userPrivate/${params.uid}`).set({
    uid: params.uid,
    fcmToken: params.fcmToken,
    updatedAt: NOW_TS,
  });
}

async function seedTicket(params: {
  readonly ticketId: string;
  readonly queueId: string;
  readonly orgId: string;
  readonly sessionId: string;
  readonly ticketNumber: string;
  readonly sequenceNumber: number;
  readonly status: "waiting" | "called";
  readonly customerUid: string | null;
  readonly isWalkIn: boolean;
  readonly displayLabel: string | null;
  readonly approachingAlertSent?: boolean;
}): Promise<void> {
  await db.doc(`tickets/${params.ticketId}`).set({
    ticketId: params.ticketId,
    queueId: params.queueId,
    orgId: params.orgId,
    sessionId: params.sessionId,
    orgNameAr: "مكتب تجريبي",
    orgNameEn: "Demo Office",
    queueNameAr: "شباك الشهادات",
    queueNameEn: "Certificates Desk",
    ticketNumber: params.ticketNumber,
    sequenceNumber: params.sequenceNumber,
    isWalkIn: params.isWalkIn,
    customerUid: params.customerUid,
    displayLabel: params.displayLabel,
    status: params.status,
    joinedAt: NOW_TS,
    calledAt: params.status === "called" ? NOW_TS : null,
    graceExpiresAt: params.status === "called" ? Timestamp.fromMillis(NOW.getTime() + 180_000) : null,
    servingStartedAt: null,
    completedAt: null,
    finalizedAt: null,
    waitDurationSeconds: null,
    serviceDurationSeconds: null,
    reviewed: false,
    callNonce: params.status === "called" ? randomUUID().toLowerCase() : null,
    approachingAlertSent: params.approachingAlertSent ?? false,
    statsDateCairo: "2026-12-20",
    purgeAt: null,
  });
}

async function seedQueue(params: {
  readonly queueId: string;
  readonly orgId: string;
  readonly sessionId: string;
  readonly fallbackCode?: string;
  readonly alertThreshold: number;
  readonly activeTicketId: string | null;
  readonly activeTicketNumber: string | null;
  readonly activeTicketStatus: "called" | "serving" | null;
  readonly waitingTicketIds: readonly string[];
  readonly countedSessionTickets: number;
  readonly lastSequenceNumber: number;
}): Promise<void> {
  await db.doc(`organizations/${params.orgId}`).set({
    orgId: params.orgId,
    nameAr: "مكتب تجريبي",
    nameEn: "Demo Office",
    category: "university_office",
    adminUid: "usr_admin_demo",
    activeQueueCount: 1,
    staffCount: 0,
    deletedAt: null,
    createdAt: NOW_TS,
    updatedAt: NOW_TS,
  });
  await db.doc(`queues/${params.queueId}`).set({
    queueId: params.queueId,
    orgId: params.orgId,
    nameAr: "شباك الشهادات",
    nameEn: "Certificates Desk",
    prefix: "A",
    fallbackCode: params.fallbackCode ?? "K7M4P9",
    status: "open",
    archived: false,
    defaultServiceMinutes: 5,
    alertThreshold: params.alertThreshold,
    graceTimerMinutes: 3,
    capacityCap: null,
    currentSessionId: params.sessionId,
    lastSequenceNumber: params.lastSequenceNumber,
    countedSessionTickets: params.countedSessionTickets,
    activeTicketId: params.activeTicketId,
    activeTicketNumber: params.activeTicketNumber,
    activeTicketStatus: params.activeTicketStatus,
    assignedStaffUids: [],
    rollingValidServiceSeconds: [],
    effectiveAvgServiceMinutes: 5,
    updatedAt: NOW_TS,
  });
  await db.doc(`publicQueueProjections/${params.queueId}`).set({
    queueId: params.queueId,
    orgId: params.orgId,
    orgNameAr: "مكتب تجريبي",
    orgNameEn: "Demo Office",
    queueNameAr: "شباك الشهادات",
    queueNameEn: "Certificates Desk",
    status: "open",
    sessionId: params.sessionId,
    countedSessionTickets: params.countedSessionTickets,
    waitingTicketIds: [...params.waitingTicketIds],
    nowServingNumber: params.activeTicketNumber,
    activeTicketStatus: params.activeTicketStatus,
    effectiveAvgServiceMinutes: 5,
    updatedAt: NOW_TS,
  });
  if (params.fallbackCode !== undefined) {
    await db.doc(`queueCodes/${params.fallbackCode}`).set({
      fallbackCode: params.fallbackCode,
      queueId: params.queueId,
      orgId: params.orgId,
      createdAt: NOW_TS,
    });
  }
}

beforeAll(() => {
  env = assertIsolatedEmulatorEnv();
  app = initializeApp({ projectId: env.projectId }, uniqueId("queue_alerts_app"));
  db = getFirestore(app);
  auth = getAuth(app);
});

beforeEach(async () => {
  await Promise.all([clearFirestoreEmulator(), clearAuthEmulator()]);
});

afterAll(async () => {
  if (app) {
    await deleteApp(app);
  }
});

describe("API-03 + Notification Dispatcher EV-03 emulator integration", () => {
  it("dispatches bilingual Arabic and English EV-03 alerts only for strict threshold crossings and records NFR-04 timing", async () => {
    const orgId = uniqueId("org");
    const queueId = uniqueId("que");
    const sessionId = uniqueId("ses");
    const delUid = uniqueId("del");
    const nearUid = uniqueId("near");
    const crossArUid = uniqueId("car");
    const crossEnUid = uniqueId("cen");
    const farUid = uniqueId("far");

    await Promise.all([
      seedUser({ uid: delUid, displayName: "Leaving User", language: "ar", fcmToken: "tok_del" }),
      seedUser({ uid: nearUid, displayName: "Already Near", language: "ar", fcmToken: "tok_near", createAuthUser: false }),
      seedUser({ uid: crossArUid, displayName: "Arabic Crossing", language: "ar", fcmToken: "tok_cross_ar", createAuthUser: false }),
      seedUser({ uid: crossEnUid, displayName: "English Crossing", language: "en", fcmToken: "tok_cross_en", createAuthUser: false }),
      seedUser({ uid: farUid, displayName: "Still Far", language: "en", fcmToken: "tok_far", createAuthUser: false }),
    ]);

    const tktDelCalled = uniqueId("tkt");
    const tktNear = uniqueId("tkt");
    const tktDelWait = uniqueId("tkt");
    const tktCrossAr = uniqueId("tkt");
    const tktCrossEn = uniqueId("tkt");
    const tktFar = uniqueId("tkt");

    await seedQueue({
      queueId,
      orgId,
      sessionId,
      alertThreshold: 2,
      activeTicketId: tktDelCalled,
      activeTicketNumber: "A-001",
      activeTicketStatus: "called",
      // Before: near=1(<=2), delWait=2, crossAr=3(>2), crossEn=4(>2), far=5(>2)
      // After removing active + delWait: near=0, crossAr=1(<=2!), crossEn=2(<=2!), far=3(>2)
      waitingTicketIds: [tktNear, tktDelWait, tktCrossAr, tktCrossEn, tktFar],
      countedSessionTickets: 6,
      lastSequenceNumber: 6,
    });
    await Promise.all([
      seedTicket({ ticketId: tktDelCalled, queueId, orgId, sessionId, ticketNumber: "A-001", sequenceNumber: 1, status: "called", customerUid: delUid, isWalkIn: false, displayLabel: "Leaving User" }),
      seedTicket({ ticketId: tktNear, queueId, orgId, sessionId, ticketNumber: "A-002", sequenceNumber: 2, status: "waiting", customerUid: nearUid, isWalkIn: false, displayLabel: "Already Near" }),
      seedTicket({ ticketId: tktDelWait, queueId, orgId, sessionId, ticketNumber: "A-003", sequenceNumber: 3, status: "waiting", customerUid: delUid, isWalkIn: false, displayLabel: "Leaving User" }),
      seedTicket({ ticketId: tktCrossAr, queueId, orgId, sessionId, ticketNumber: "A-004", sequenceNumber: 4, status: "waiting", customerUid: crossArUid, isWalkIn: false, displayLabel: "Arabic Crossing" }),
      seedTicket({ ticketId: tktCrossEn, queueId, orgId, sessionId, ticketNumber: "A-005", sequenceNumber: 5, status: "waiting", customerUid: crossEnUid, isWalkIn: false, displayLabel: "English Crossing" }),
      seedTicket({ ticketId: tktFar, queueId, orgId, sessionId, ticketNumber: "A-006", sequenceNumber: 6, status: "waiting", customerUid: farUid, isWalkIn: false, displayLabel: "Still Far" }),
    ]);

    const captured: QueueAlertMessage[] = [];
    const logs: StructuredLogEntry[] = [];
    const logger = createStructuredLogger({ component: "QueueAlertsTest", sink: (e) => logs.push(e) });
    const messaging: FcmMessagingLike = {
      send: async (msg) => {
        captured.push(msg);
        return `projects/${env.projectId}/messages/${captured.length}`;
      },
    };

    const dispatchEv03 = createEv03AlertDispatcher({ db, messaging, logger });
    const svc = new AccountLifecycleService({
      db,
      auth: createFirebaseAuthBoundary(auth),
      logger,
      now: () => NOW,
      onApproachingTurnEligible: async (candidates) => {
        await dispatchEv03(candidates);
      },
    });

    const dispatchStart = Date.now();
    const res = await svc.deleteAccount(
      { uid: delUid, rawIdToken: null },
      "customer",
      AUTH_TIME_SECONDS,
      { confirmPhrase: "DELETE" },
    );
    const totalMs = Date.now() - dispatchStart;

    expect(res.deleted).toBe(true);
    expect(captured).toHaveLength(2);
    expect(totalMs).toBeLessThan(5_000);

    const arMsg = captured.find((m) => m.token === "tok_cross_ar");
    const enMsg = captured.find((m) => m.token === "tok_cross_en");
    expect(arMsg).toBeDefined();
    expect(enMsg).toBeDefined();

    expect(arMsg?.notification.title).toContain("A-004");
    expect(arMsg?.notification.body).toContain("شباك الشهادات");
    expect(arMsg?.android).toEqual({ priority: "high", notification: { channelId: FCM_NOTIFICATION_CHANNEL_ID } });
    expect(arMsg?.data).toMatchObject({
      eventType: "turn_approaching",
      ticketId: tktCrossAr,
      queueId,
      ticketNumber: "A-004",
      graceExpiresAt: "",
    });
    expect(isLowercaseUuidV4(arMsg!.data.eventId)).toBe(true);

    expect(enMsg?.notification.title).toContain("A-005");
    expect(enMsg?.notification.body).toContain("Certificates Desk");
    expect(enMsg?.data).toMatchObject({
      eventType: "turn_approaching",
      ticketId: tktCrossEn,
      queueId,
      ticketNumber: "A-005",
      graceExpiresAt: "",
    });
    expect(isLowercaseUuidV4(enMsg!.data.eventId)).toBe(true);

    for (const msg of captured) {
      for (const value of Object.values(msg.data)) {
        expect(typeof value).toBe("string");
      }
      const { token: _token, ...payload } = msg;
      expect(Buffer.byteLength(JSON.stringify(payload), "utf8")).toBeLessThan(FCM_MAX_PAYLOAD_BYTES);
    }

    // Atomic approachingAlertSent flags match strict threshold crossings
    expect((await db.doc(`tickets/${tktNear}`).get()).data()?.["approachingAlertSent"]).toBe(false);
    expect((await db.doc(`tickets/${tktCrossAr}`).get()).data()?.["approachingAlertSent"]).toBe(true);
    expect((await db.doc(`tickets/${tktCrossEn}`).get()).data()?.["approachingAlertSent"]).toBe(true);
    expect((await db.doc(`tickets/${tktFar}`).get()).data()?.["approachingAlertSent"]).toBe(false);

    // Zero tokens or display names in logs (SC-10)
    const serializedLogs = JSON.stringify(logs);
    expect(serializedLogs).not.toContain("tok_cross_ar");
    expect(serializedLogs).not.toContain("tok_cross_en");
    expect(serializedLogs).not.toContain("Arabic Crossing");
    expect(serializedLogs).not.toContain("English Crossing");
    const dispatchedLatencies = logs
      .filter((e) => e.event === "queue_alert_dispatched")
      .map((e) => Number(e.context["latencyMs"]))
      .sort((a, b) => a - b);
    expect(dispatchedLatencies).toHaveLength(2);
    const p95Index = Math.max(0, Math.ceil(dispatchedLatencies.length * 0.95) - 1);
    const p95LatencyMs = dispatchedLatencies[p95Index]!;
    console.info(
      `[NFR-04 emulator+fake-FCM only, not device delivery] count=${dispatchedLatencies.length} p95LatencyMs=${p95LatencyMs} maxLatencyMs=${dispatchedLatencies[dispatchedLatencies.length - 1]} totalCommandMs=${totalMs}`,
    );
    expect(p95LatencyMs).toBeLessThan(5_000);
  });

  it("excludes Walk-ins, skips missing tokens, and keeps API-03 committed when tokens are stale or FCM fails", async () => {
    const orgId = uniqueId("org");
    const queueId = uniqueId("que");
    const sessionId = uniqueId("ses");
    const delUid = uniqueId("del");
    const missingUid = uniqueId("miss");
    const staleUid = uniqueId("stale");
    const failUid = uniqueId("fail");

    await Promise.all([
      seedUser({ uid: delUid, displayName: "Leaving User", language: "en", fcmToken: "tok_del" }),
      seedUser({ uid: missingUid, displayName: "Missing Token", language: "en", fcmToken: null, createAuthUser: false }),
      seedUser({ uid: staleUid, displayName: "Stale Token", language: "ar", fcmToken: "tok_stale_secret", createAuthUser: false }),
      seedUser({ uid: failUid, displayName: "Fail Token", language: "en", fcmToken: "tok_fail_secret", createAuthUser: false }),
    ]);

    const tktDel1 = uniqueId("tkt");
    const tktDel2 = uniqueId("tkt");
    const tktDel3 = uniqueId("tkt");
    const tktDel4 = uniqueId("tkt");
    const tktWalkIn = uniqueId("tkt");
    const tktMissing = uniqueId("tkt");
    const tktStale = uniqueId("tkt");
    const tktFail = uniqueId("tkt");

    await seedQueue({
      queueId,
      orgId,
      sessionId,
      alertThreshold: 3,
      activeTicketId: null,
      activeTicketNumber: null,
      activeTicketStatus: null,
      // Deleting 4 ahead drops indices 4..7 -> 0..3 (all strictly cross >3 to <=3)
      waitingTicketIds: [tktDel1, tktDel2, tktDel3, tktDel4, tktWalkIn, tktMissing, tktStale, tktFail],
      countedSessionTickets: 8,
      lastSequenceNumber: 8,
    });
    await Promise.all([
      seedTicket({ ticketId: tktDel1, queueId, orgId, sessionId, ticketNumber: "A-001", sequenceNumber: 1, status: "waiting", customerUid: delUid, isWalkIn: false, displayLabel: "Leaving" }),
      seedTicket({ ticketId: tktDel2, queueId, orgId, sessionId, ticketNumber: "A-002", sequenceNumber: 2, status: "waiting", customerUid: delUid, isWalkIn: false, displayLabel: "Leaving" }),
      seedTicket({ ticketId: tktDel3, queueId, orgId, sessionId, ticketNumber: "A-003", sequenceNumber: 3, status: "waiting", customerUid: delUid, isWalkIn: false, displayLabel: "Leaving" }),
      seedTicket({ ticketId: tktDel4, queueId, orgId, sessionId, ticketNumber: "A-004", sequenceNumber: 4, status: "waiting", customerUid: delUid, isWalkIn: false, displayLabel: "Leaving" }),
      seedTicket({ ticketId: tktWalkIn, queueId, orgId, sessionId, ticketNumber: "A-005", sequenceNumber: 5, status: "waiting", customerUid: null, isWalkIn: true, displayLabel: "Walk-in Visitor" }),
      seedTicket({ ticketId: tktMissing, queueId, orgId, sessionId, ticketNumber: "A-006", sequenceNumber: 6, status: "waiting", customerUid: missingUid, isWalkIn: false, displayLabel: "Missing Token" }),
      seedTicket({ ticketId: tktStale, queueId, orgId, sessionId, ticketNumber: "A-007", sequenceNumber: 7, status: "waiting", customerUid: staleUid, isWalkIn: false, displayLabel: "Stale Token" }),
      seedTicket({ ticketId: tktFail, queueId, orgId, sessionId, ticketNumber: "A-008", sequenceNumber: 8, status: "waiting", customerUid: failUid, isWalkIn: false, displayLabel: "Fail Token" }),
    ]);

    const attemptedTokens: string[] = [];
    const logs: StructuredLogEntry[] = [];
    const logger = createStructuredLogger({ component: "QueueAlertsTest", sink: (e) => logs.push(e) });
    const messaging: FcmMessagingLike = {
      send: async (msg) => {
        attemptedTokens.push(msg.token);
        if (msg.token === "tok_stale_secret") {
          const err = new Error("Not registered: tok_stale_secret");
          (err as Error & { code?: string }).code = "messaging/registration-token-not-registered";
          throw err;
        }
        const err = new Error("Unavailable: tok_fail_secret");
        (err as Error & { code?: string }).code = "messaging/server-unavailable";
        throw err;
      },
    };

    const dispatchEv03 = createEv03AlertDispatcher({ db, messaging, logger });
    const svc = new AccountLifecycleService({
      db,
      auth: createFirebaseAuthBoundary(auth),
      logger,
      now: () => NOW,
      onApproachingTurnEligible: async (candidates) => {
        await dispatchEv03(candidates);
      },
    });

    const result = await svc.deleteAccount(
      { uid: delUid, rawIdToken: null },
      "customer",
      AUTH_TIME_SECONDS,
      { confirmPhrase: "DELETE" },
    );

    expect(result.deleted).toBe(true);
    // Each failing token attempted once (no retries); Walk-in and missing token skipped
    expect(attemptedTokens.sort()).toEqual(["tok_fail_secret", "tok_stale_secret"]);
    expect((await db.doc(`users/${delUid}`).get()).exists).toBe(false);
    expect((await db.doc(`userPrivate/${delUid}`).get()).exists).toBe(false);
    expect((await db.doc(`tickets/${tktWalkIn}`).get()).data()?.["approachingAlertSent"]).toBe(false);
    expect((await db.doc(`tickets/${tktMissing}`).get()).data()?.["approachingAlertSent"]).toBe(true);
    expect((await db.doc(`tickets/${tktStale}`).get()).data()?.["approachingAlertSent"]).toBe(true);
    expect((await db.doc(`tickets/${tktFail}`).get()).data()?.["approachingAlertSent"]).toBe(true);

    const serializedLogs = JSON.stringify(logs);
    expect(serializedLogs).not.toContain("tok_stale_secret");
    expect(serializedLogs).not.toContain("tok_fail_secret");
    expect(serializedLogs).not.toContain("Stale Token");
    expect(serializedLogs).not.toContain("Fail Token");
    expect(logs.some((e) => e.event === "queue_alert_stale_token")).toBe(true);
    expect(logs.some((e) => e.event === "queue_alert_dispatch_failed")).toBe(true);
    expect(logs.some((e) => e.event === "queue_alert_skipped")).toBe(true);
  });

  it("never alerts or sets approachingAlertSent on issuance even when joining below threshold", async () => {
    const orgId = uniqueId("org");
    const queueId = uniqueId("que");
    const sessionId = uniqueId("ses");
    const custUid = uniqueId("cust");
    await seedUser({ uid: custUid, displayName: "New Joiner", language: "ar", fcmToken: "tok_join", createAuthUser: false });
    await seedQueue({
      queueId,
      orgId,
      sessionId,
      fallbackCode: "Q9M4K2",
      alertThreshold: 3,
      activeTicketId: null,
      activeTicketNumber: null,
      activeTicketStatus: null,
      waitingTicketIds: [],
      countedSessionTickets: 0,
      lastSequenceNumber: 0,
    });

    const joinSvc = new QueueJoinService({
      db,
      hostingOrigin: "https://dawr-demo.web.app",
      now: () => NOW,
    });
    const joined = await joinSvc.join(custUid, { codeOrUrl: "Q9M4K2" });
    const ticketData = (await db.doc(`tickets/${joined.ticket.ticketId}`).get()).data()!;
    expect(ticketData["approachingAlertSent"]).toBe(false);
  });

  it("deduplicates EV-03 atomically across concurrent API-03 movements and transaction retries", async () => {
    const orgId = uniqueId("org");
    const queueId = uniqueId("que");
    const sessionId = uniqueId("ses");
    const delA = uniqueId("dela");
    const delB = uniqueId("delb");
    const watcher1 = uniqueId("w1");
    const watcher2 = uniqueId("w2");

    await Promise.all([
      seedUser({ uid: delA, displayName: "Leaver A", language: "ar", fcmToken: "tok_a" }),
      seedUser({ uid: delB, displayName: "Leaver B", language: "en", fcmToken: "tok_b" }),
      seedUser({ uid: watcher1, displayName: "Watcher One", language: "ar", fcmToken: "tok_w1", createAuthUser: false }),
      seedUser({ uid: watcher2, displayName: "Watcher Two", language: "en", fcmToken: "tok_w2", createAuthUser: false }),
    ]);

    const tktA = uniqueId("tkt");
    const tktB = uniqueId("tkt");
    const tktW1 = uniqueId("tkt");
    const tktW2 = uniqueId("tkt");

    await seedQueue({
      queueId,
      orgId,
      sessionId,
      alertThreshold: 1,
      activeTicketId: null,
      activeTicketNumber: null,
      activeTicketStatus: null,
      // Before: A=0, B=1, W1=2(>1), W2=3(>1)
      // Removing both A and B shifts W1 -> 0 and W2 -> 1 (each crosses >1 -> <=1 once)
      waitingTicketIds: [tktA, tktB, tktW1, tktW2],
      countedSessionTickets: 4,
      lastSequenceNumber: 4,
    });
    await Promise.all([
      seedTicket({ ticketId: tktA, queueId, orgId, sessionId, ticketNumber: "A-001", sequenceNumber: 1, status: "waiting", customerUid: delA, isWalkIn: false, displayLabel: "Leaver A" }),
      seedTicket({ ticketId: tktB, queueId, orgId, sessionId, ticketNumber: "A-002", sequenceNumber: 2, status: "waiting", customerUid: delB, isWalkIn: false, displayLabel: "Leaver B" }),
      seedTicket({ ticketId: tktW1, queueId, orgId, sessionId, ticketNumber: "A-003", sequenceNumber: 3, status: "waiting", customerUid: watcher1, isWalkIn: false, displayLabel: "Watcher One" }),
      seedTicket({ ticketId: tktW2, queueId, orgId, sessionId, ticketNumber: "A-004", sequenceNumber: 4, status: "waiting", customerUid: watcher2, isWalkIn: false, displayLabel: "Watcher Two" }),
    ]);

    const sentTicketIds: string[] = [];
    const messaging: FcmMessagingLike = {
      send: async (msg) => {
        sentTicketIds.push(msg.data.ticketId);
        return `msg_${sentTicketIds.length}`;
      },
    };
    const dispatchEv03 = createEv03AlertDispatcher({ db, messaging });
    const svc = new AccountLifecycleService({
      db,
      auth: createFirebaseAuthBoundary(auth),
      now: () => NOW,
      onApproachingTurnEligible: async (candidates) => {
        await dispatchEv03(candidates);
      },
    });

    const [resA, resB] = await Promise.all([
      svc.deleteAccount({ uid: delA, rawIdToken: null }, "customer", AUTH_TIME_SECONDS, { confirmPhrase: "DELETE" }),
      svc.deleteAccount({ uid: delB, rawIdToken: null }, "customer", AUTH_TIME_SECONDS, { confirmPhrase: "DELETE" }),
    ]);

    expect(resA.deleted).toBe(true);
    expect(resB.deleted).toBe(true);
    // Each watcher ticket must be claimed and sent exactly once across both concurrent transactions & retries
    expect(sentTicketIds.sort()).toEqual([tktW1, tktW2].sort());
    expect((await db.doc(`tickets/${tktW1}`).get()).data()?.["approachingAlertSent"]).toBe(true);
    expect((await db.doc(`tickets/${tktW2}`).get()).data()?.["approachingAlertSent"]).toBe(true);
  });

  it("dispatches EV-03 only once when Firestore retries the owning transaction after contention", async () => {
    const orgId = uniqueId("org");
    const queueId = uniqueId("que");
    const sessionId = uniqueId("ses");
    const delUid = uniqueId("delr");
    const watcherUid = uniqueId("wr");

    await Promise.all([
      seedUser({ uid: delUid, displayName: "Retrying Leaver", language: "en", fcmToken: "tok_delr" }),
      seedUser({ uid: watcherUid, displayName: "Retry Watcher", language: "en", fcmToken: "tok_wr", createAuthUser: false }),
    ]);

    const tktDel = uniqueId("tkt");
    const tktMid = uniqueId("tkt");
    const tktWatcher = uniqueId("tkt");

    await seedQueue({
      queueId,
      orgId,
      sessionId,
      alertThreshold: 1,
      activeTicketId: null,
      activeTicketNumber: null,
      activeTicketStatus: null,
      // Before: del=0, mid=1, watcher=2(>1); after del leaves: mid=0, watcher=1(<=1!)
      waitingTicketIds: [tktDel, tktMid, tktWatcher],
      countedSessionTickets: 3,
      lastSequenceNumber: 3,
    });
    await Promise.all([
      seedTicket({ ticketId: tktDel, queueId, orgId, sessionId, ticketNumber: "A-001", sequenceNumber: 1, status: "waiting", customerUid: delUid, isWalkIn: false, displayLabel: "Retrying Leaver" }),
      seedTicket({ ticketId: tktMid, queueId, orgId, sessionId, ticketNumber: "A-002", sequenceNumber: 2, status: "waiting", customerUid: null, isWalkIn: true, displayLabel: "Walk-in Middle" }),
      seedTicket({ ticketId: tktWatcher, queueId, orgId, sessionId, ticketNumber: "A-003", sequenceNumber: 3, status: "waiting", customerUid: watcherUid, isWalkIn: false, displayLabel: "Retry Watcher" }),
    ]);

    let phase1Attempts = 0;
    let forcedAbort = false;
    const simulatedAbort = new Error("ABORTED: simulated transaction contention");
    const retryingDb = new Proxy(db, {
      get(target, prop, receiver) {
        if (prop === "runTransaction") {
          return async (
            updateFn: Parameters<Firestore["runTransaction"]>[0],
            options?: Parameters<Firestore["runTransaction"]>[1],
          ) => {
            while (true) {
              try {
                return await target.runTransaction(async (tx) => {
                  phase1Attempts += 1;
                  const out = await updateFn(tx);
                  if (!forcedAbort) {
                    forcedAbort = true;
                    // Roll back the first attempt after all reads and staged writes executed.
                    throw simulatedAbort;
                  }
                  return out;
                }, options);
              } catch (err) {
                if (err === simulatedAbort) {
                  // Confirm the aborted attempt left approachingAlertSent unclaimed before retry.
                  const snap = await target.doc(`tickets/${tktWatcher}`).get();
                  expect(snap.data()?.["approachingAlertSent"]).toBe(false);
                  continue;
                }
                throw err;
              }
            }
          };
        }
        return Reflect.get(target, prop, receiver);
      },
    });

    const sentTicketIds: string[] = [];
    const messaging: FcmMessagingLike = {
      send: async (msg) => {
        sentTicketIds.push(msg.data.ticketId);
        return `msg_retry_${sentTicketIds.length}`;
      },
    };
    const dispatchEv03 = createEv03AlertDispatcher({ db, messaging });
    const svc = new AccountLifecycleService({
      db: retryingDb,
      auth: createFirebaseAuthBoundary(auth),
      now: () => NOW,
      onApproachingTurnEligible: async (candidates) => {
        await dispatchEv03(candidates);
      },
    });

    const res = await svc.deleteAccount(
      { uid: delUid, rawIdToken: null },
      "customer",
      AUTH_TIME_SECONDS,
      { confirmPhrase: "DELETE" },
    );

    expect(res.deleted).toBe(true);
    expect(phase1Attempts).toBeGreaterThanOrEqual(2);
    expect(sentTicketIds).toEqual([tktWatcher]);
    expect((await db.doc(`tickets/${tktWatcher}`).get()).data()?.["approachingAlertSent"]).toBe(true);
  });

  it("keeps API-03 committed when post-commit recipient lookup throws", async () => {
    const orgId = uniqueId("org");
    const queueId = uniqueId("que");
    const sessionId = uniqueId("ses");
    const delUid = uniqueId("dell");
    const watcherUid = uniqueId("wl");
    await Promise.all([
      seedUser({ uid: delUid, displayName: "Leaver", language: "ar", fcmToken: "tok_dell" }),
      seedUser({ uid: watcherUid, displayName: "Watcher", language: "ar", fcmToken: "tok_wl", createAuthUser: false }),
    ]);

    const tktDel = uniqueId("tkt");
    const tktMid = uniqueId("tkt");
    const tktWatcher = uniqueId("tkt");
    await seedQueue({
      queueId,
      orgId,
      sessionId,
      alertThreshold: 1,
      activeTicketId: null,
      activeTicketNumber: null,
      activeTicketStatus: null,
      waitingTicketIds: [tktDel, tktMid, tktWatcher],
      countedSessionTickets: 3,
      lastSequenceNumber: 3,
    });
    await Promise.all([
      seedTicket({ ticketId: tktDel, queueId, orgId, sessionId, ticketNumber: "A-001", sequenceNumber: 1, status: "waiting", customerUid: delUid, isWalkIn: false, displayLabel: "Leaver" }),
      seedTicket({ ticketId: tktMid, queueId, orgId, sessionId, ticketNumber: "A-002", sequenceNumber: 2, status: "waiting", customerUid: null, isWalkIn: true, displayLabel: "Walk-in" }),
      seedTicket({ ticketId: tktWatcher, queueId, orgId, sessionId, ticketNumber: "A-003", sequenceNumber: 3, status: "waiting", customerUid: watcherUid, isWalkIn: false, displayLabel: "Watcher" }),
    ]);

    const logs: StructuredLogEntry[] = [];
    const logger = createStructuredLogger({ component: "QueueAlertsTest", sink: (e) => logs.push(e) });
    const failingLookupDb = new Proxy(db, {
      get(target, prop, receiver) {
        if (prop === "getAll") {
          return async () => {
            throw new Error("Simulated recipient lookup outage");
          };
        }
        return Reflect.get(target, prop, receiver);
      },
    });
    const dispatchEv03 = createEv03AlertDispatcher({ db: failingLookupDb, logger });
    const svc = new AccountLifecycleService({
      db,
      auth: createFirebaseAuthBoundary(auth),
      logger,
      now: () => NOW,
      onApproachingTurnEligible: async (candidates) => {
        await dispatchEv03(candidates);
      },
    });

    const res = await svc.deleteAccount(
      { uid: delUid, rawIdToken: null },
      "customer",
      AUTH_TIME_SECONDS,
      { confirmPhrase: "DELETE" },
    );

    expect(res.deleted).toBe(true);
    expect((await db.doc(`tickets/${tktWatcher}`).get()).data()?.["approachingAlertSent"]).toBe(true);
    expect(logs.some((e) => e.event === "queue_alert_recipient_lookup_failed")).toBe(true);
  });
});
