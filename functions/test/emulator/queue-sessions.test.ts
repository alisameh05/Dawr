import { randomUUID } from "node:crypto";
import { deleteApp, initializeApp, type App } from "firebase-admin/app";
import { getAuth, type Auth } from "firebase-admin/auth";
import { getFirestore, Timestamp, type Firestore } from "firebase-admin/firestore";
import { HttpsError } from "firebase-functions/v2/https";
import { afterAll, afterEach, beforeAll, describe, expect, it } from "vitest";
import { QueueJoinService } from "../../src/commands/queue-join/service";
import { QueueSessionsService } from "../../src/commands/queue-sessions/service";
import { executeCancelTicket } from "../../src/commands/ticket-cancellation/service";
import type { FcmMessagingLike, QueueAlertMessage } from "../../src/integrations";
import {
  createStructuredLogger,
  generateQueueFallbackCode,
  getCairoDateString,
  type Language,
  type QueueStatus,
} from "../../src/shared";
import { assertIsolatedEmulatorEnv } from "./guard";

const run = randomUUID().slice(0, 12);
const password = "qsSyntheticPassword123!";
const origin = "http://127.0.0.1:5000";

type Reply = {
  result?: Record<string, unknown>;
  error?: { status: string; details: { errorCode: string; params?: Record<string, unknown> } };
};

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
        return `fake-msg-${messages.length}`;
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

describe("SPEC-2.3.3 Queue Sessions and Walk-in Tickets (API-19, API-20)", () => {
  let env: ReturnType<typeof assertIsolatedEmulatorEnv>;
  let app: App;
  let db: Firestore;
  let auth: Auth;
  let nextUser = 0;
  const users: string[] = [];
  const orgIds: string[] = [];
  const queueIds: string[] = [];
  const docPaths: string[] = [];

  const quietLogger = createStructuredLogger({
    component: "test-queue-sessions",
    sink: () => undefined,
  });

  async function createAccount(options: {
    role: "customer" | "service_provider";
    language?: Language;
    fcmToken?: string | null;
    orgId?: string | null;
    memberRole?: "admin" | "staff" | null;
    assignedQueueIds?: string[];
  }) {
    const uid = `qs-${run}-${nextUser++}`;
    const email = `${uid}@example.test`;
    const displayName = `QS User ${nextUser}`;
    const now = Timestamp.now();
    await auth.createUser({ uid, email, password, displayName, emailVerified: true });
    await auth.setCustomUserClaims(uid, { role: options.role });
    users.push(uid);

    const fcmToken = options.fcmToken === undefined ? `fcm-${uid}` : options.fcmToken;
    const batch = db.batch();
    batch.set(db.doc(`users/${uid}`), {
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
    batch.set(db.doc(`userPrivate/${uid}`), {
      uid,
      fcmToken,
      updatedAt: now,
    });
    await batch.commit();
    docPaths.push(
      `users/${uid}`,
      `userPrivate/${uid}`,
      `rateLimits/${uid}_joinQueue`,
      `rateLimits/${uid}_lookupQueue`,
    );

    const response = await fetch(
      `http://${env.auth.raw}/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=fake-emulator-key`,
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ email, password, returnSecureToken: true }),
      },
    );
    expect(response.status).toBe(200);
    const { idToken } = (await response.json()) as { idToken: string };
    return { uid, idToken, displayName };
  }

  async function seedOrgAndQueue(options: {
    status?: QueueStatus;
    archived?: boolean;
    orgDeleted?: boolean;
    prefix?: string;
    capacityCap?: number | null;
    lastSequenceNumber?: number;
    countedSessionTickets?: number;
    effectiveAvgServiceMinutes?: number;
    rollingValidServiceSeconds?: number[];
    sessionId?: string | null;
  } = {}) {
    const admin = await createAccount({ role: "service_provider", memberRole: "admin" });
    const now = Timestamp.now();
    const orgId = db.collection("organizations").doc().id;
    const queueId = db.collection("queues").doc().id;
    const fallbackCode = generateQueueFallbackCode();
    const status = options.status ?? "open";
    const sessionId =
      options.sessionId !== undefined
        ? options.sessionId
        : status === "closed"
          ? null
          : `ses_${randomUUID().replace(/-/g, "").slice(0, 16)}`;
    const prefix = options.prefix ?? "A";
    const capacityCap = options.capacityCap ?? null;
    const effectiveAvg = options.effectiveAvgServiceMinutes ?? 5;
    const rolling = options.rollingValidServiceSeconds ?? [];

    const batch = db.batch();
    batch.update(db.doc(`users/${admin.uid}`), { orgId, memberRole: "admin" });
    batch.create(db.doc(`organizations/${orgId}`), {
      orgId,
      nameAr: `مركز ${run}`,
      nameEn: `Center ${run}`,
      category: "service_center",
      adminUid: admin.uid,
      activeQueueCount: options.archived ? 0 : 1,
      staffCount: 0,
      activePrefixes: options.archived ? {} : { [prefix]: queueId },
      deletedAt: options.orgDeleted ? now : null,
      purgeChildrenAt: null,
      createdAt: now,
      updatedAt: now,
    });
    batch.create(db.doc(`queues/${queueId}`), {
      queueId,
      orgId,
      nameAr: `شباك ${run}`,
      nameEn: `Window ${run}`,
      prefix,
      fallbackCode,
      qrUrl: `${origin}/q/${fallbackCode}`,
      status,
      archived: options.archived ?? false,
      defaultServiceMinutes: 5,
      alertThreshold: 2,
      graceTimerMinutes: 3,
      capacityCap,
      effectiveAvgServiceMinutes: effectiveAvg,
      currentSessionId: sessionId,
      assignedStaffUids: [],
      rollingValidServiceSeconds: rolling,
      lastSequenceNumber: options.lastSequenceNumber ?? 0,
      countedSessionTickets: options.countedSessionTickets ?? 0,
      activeTicketId: null,
      activeTicketNumber: null,
      activeTicketStatus: null,
      createdAt: now,
      updatedAt: now,
    });
    batch.create(db.doc(`queueCodes/${fallbackCode}`), {
      fallbackCode,
      orgId,
      queueId,
      createdAt: now,
    });
    batch.create(db.doc(`publicQueueProjections/${queueId}`), {
      queueId,
      orgId,
      orgNameAr: `مركز ${run}`,
      orgNameEn: `Center ${run}`,
      queueNameAr: `شباك ${run}`,
      queueNameEn: `Window ${run}`,
      status,
      sessionId,
      effectiveAvgServiceMinutes: effectiveAvg,
      capacityCap,
      countedSessionTickets: options.countedSessionTickets ?? 0,
      waitingTicketIds: [],
      nowServingNumber: null,
      activeTicketStatus: null,
      updatedAt: now,
    });
    await batch.commit();

    orgIds.push(orgId);
    queueIds.push(queueId);
    docPaths.push(
      `organizations/${orgId}`,
      `queues/${queueId}`,
      `queueCodes/${fallbackCode}`,
      `publicQueueProjections/${queueId}`,
    );

    return { admin, orgId, queueId, fallbackCode, sessionId, prefix };
  }

  async function addQueueToOrg(orgId: string, prefix: string, status: QueueStatus = "open") {
    const now = Timestamp.now();
    const queueId = db.collection("queues").doc().id;
    const fallbackCode = generateQueueFallbackCode();
    const sessionId =
      status === "closed" ? null : `ses_${randomUUID().replace(/-/g, "").slice(0, 16)}`;
    const batch = db.batch();
    batch.update(db.doc(`organizations/${orgId}`), {
      activeQueueCount: 2,
      [`activePrefixes.${prefix}`]: queueId,
      updatedAt: now,
    });
    batch.create(db.doc(`queues/${queueId}`), {
      queueId,
      orgId,
      nameAr: `شباك ${prefix}`,
      nameEn: `Window ${prefix}`,
      prefix,
      fallbackCode,
      qrUrl: `${origin}/q/${fallbackCode}`,
      status,
      archived: false,
      defaultServiceMinutes: 5,
      alertThreshold: 2,
      graceTimerMinutes: 3,
      capacityCap: null,
      effectiveAvgServiceMinutes: 5,
      currentSessionId: sessionId,
      assignedStaffUids: [],
      rollingValidServiceSeconds: [],
      lastSequenceNumber: 0,
      countedSessionTickets: 0,
      activeTicketId: null,
      activeTicketNumber: null,
      activeTicketStatus: null,
      createdAt: now,
      updatedAt: now,
    });
    batch.create(db.doc(`queueCodes/${fallbackCode}`), {
      fallbackCode,
      orgId,
      queueId,
      createdAt: now,
    });
    batch.create(db.doc(`publicQueueProjections/${queueId}`), {
      queueId,
      orgId,
      orgNameAr: `مركز ${run}`,
      orgNameEn: `Center ${run}`,
      queueNameAr: `شباك ${prefix}`,
      queueNameEn: `Window ${prefix}`,
      status,
      sessionId,
      effectiveAvgServiceMinutes: 5,
      capacityCap: null,
      countedSessionTickets: 0,
      waitingTicketIds: [],
      nowServingNumber: null,
      activeTicketStatus: null,
      updatedAt: now,
    });
    await batch.commit();
    queueIds.push(queueId);
    docPaths.push(`queues/${queueId}`, `queueCodes/${fallbackCode}`, `publicQueueProjections/${queueId}`);
    return { orgId, queueId, fallbackCode, sessionId };
  }

  async function assignStaff(orgId: string, assignedQueueIds: string[]) {
    const staff = await createAccount({
      role: "service_provider",
      orgId,
      memberRole: "staff",
      assignedQueueIds,
    });
    const now = Timestamp.now();
    await db.doc(`staffMembers/${orgId}_${staff.uid}`).set({
      orgId,
      uid: staff.uid,
      displayName: staff.displayName,
      memberRole: "staff",
      assignedQueueIds,
      joinedAt: now,
      updatedAt: now,
    });
    docPaths.push(`staffMembers/${orgId}_${staff.uid}`);
    for (const qId of assignedQueueIds) {
      const snap = await db.doc(`queues/${qId}`).get();
      const existing = (snap.get("assignedStaffUids") as string[] | undefined) ?? [];
      await snap.ref.update({ assignedStaffUids: [...existing, staff.uid] });
    }
    return staff;
  }

  async function seedTickets(params: {
    orgId: string;
    queueId: string;
    sessionId: string;
    prefix?: string;
    /** Pass the test's fixed clock so statsDateCairo doesn't follow the real date. */
    now?: Date;
    items: Array<{
      seq: number;
      status: "waiting" | "called" | "serving" | "completed" | "missed" | "canceled";
      isWalkIn?: boolean;
      customerUid?: string | null;
      statsDateCairo?: string;
      joinedAt?: Date;
    }>;
  }) {
    const prefix = params.prefix ?? "A";
    const waitingIds: string[] = [];
    let activeTicket: { id: string; number: string; status: "called" | "serving" } | null = null;
    let counted = 0;
    let maxSeq = 0;
    const seededIds: string[] = [];

    for (let i = 0; i < params.items.length; i += 400) {
      const chunk = params.items.slice(i, i + 400);
      const batch = db.batch();
      for (const item of chunk) {
        const ref = db.collection("tickets").doc();
        const joinedDate = item.joinedAt ?? params.now ?? new Date();
        const joinedAt = Timestamp.fromDate(joinedDate);
        const ticketNumber = `${prefix}-${String(item.seq).padStart(3, "0")}`;
        const isWalkIn = item.isWalkIn ?? (item.customerUid == null);
        const customerUid = isWalkIn ? null : (item.customerUid ?? null);
        const isCalled = item.status === "called";
        const isServing = item.status === "serving";
        const isCompleted = item.status === "completed";
        const isFinalized = isCompleted || item.status === "missed" || item.status === "canceled";

        batch.create(ref, {
          ticketId: ref.id,
          queueId: params.queueId,
          orgId: params.orgId,
          sessionId: params.sessionId,
          orgNameAr: `مركز ${run}`,
          orgNameEn: `Center ${run}`,
          queueNameAr: `شباك ${run}`,
          queueNameEn: `Window ${run}`,
          ticketNumber,
          sequenceNumber: item.seq,
          isWalkIn,
          customerUid,
          displayLabel: isWalkIn ? `Walk-in ${item.seq}` : `Customer ${item.seq}`,
          status: item.status,
          joinedAt,
          calledAt: isCalled || isServing || isCompleted ? joinedAt : null,
          graceExpiresAt: isCalled ? Timestamp.fromMillis(joinedAt.toMillis() + 180_000) : null,
          servingStartedAt: isServing || isCompleted ? joinedAt : null,
          completedAt: isCompleted ? joinedAt : null,
          finalizedAt: isFinalized ? joinedAt : null,
          waitDurationSeconds: isServing || isCompleted ? 60 : null,
          serviceDurationSeconds: isCompleted ? 120 : null,
          reviewed: false,
          callNonce: isCalled ? randomUUID() : null,
          approachingAlertSent: false,
          statsDateCairo: item.statsDateCairo ?? getCairoDateString(joinedDate),
          purgeAt: isFinalized ? Timestamp.fromMillis(joinedAt.toMillis() + 365 * 86_400_000) : null,
        });

        seededIds.push(ref.id);
        if (item.status === "waiting") {
          waitingIds.push(ref.id);
        }
        if (item.status === "called" || item.status === "serving") {
          activeTicket = { id: ref.id, number: ticketNumber, status: item.status };
        }
        if (item.status !== "canceled") {
          counted += 1;
        }
        if (item.seq > maxSeq) {
          maxSeq = item.seq;
        }
      }
      await batch.commit();
    }

    const qRef = db.doc(`queues/${params.queueId}`);
    const pRef = db.doc(`publicQueueProjections/${params.queueId}`);
    await db.runTransaction(async (tx) => {
      tx.update(qRef, {
        lastSequenceNumber: maxSeq,
        countedSessionTickets: counted,
        activeTicketId: activeTicket?.id ?? null,
        activeTicketNumber: activeTicket?.number ?? null,
        activeTicketStatus: activeTicket?.status ?? null,
      });
      tx.update(pRef, {
        countedSessionTickets: counted,
        waitingTicketIds: waitingIds,
        nowServingNumber: activeTicket?.number ?? null,
        activeTicketStatus: activeTicket?.status ?? null,
      });
    });

    return { seededIds, waitingIds, activeTicket };
  }

  async function callCallable(
    name: "addWalkInTicket" | "transitionQueueStatus",
    data: unknown,
    idToken?: string,
  ): Promise<Reply> {
    const response = await fetch(
      `http://${env.functions.raw}/${env.projectId}/europe-west3/${name}`,
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          ...(idToken !== undefined ? { Authorization: `Bearer ${idToken}` } : {}),
        },
        body: JSON.stringify({ data }),
      },
    );
    expect(response.headers.get("content-type")).toContain("application/json");
    return (await response.json()) as Reply;
  }

  beforeAll(() => {
    env = assertIsolatedEmulatorEnv();
    expect(env.projectId).toBe("demo-dawr");
    app = initializeApp({ projectId: env.projectId }, `qs-${run}`);
    db = getFirestore(app);
    auth = getAuth(app);
  });

  afterEach(async () => {
    for (const queueId of queueIds.splice(0)) {
      const ticketsSnap = await db.collection("tickets").where("queueId", "==", queueId).get();
      for (let i = 0; i < ticketsSnap.docs.length; i += 400) {
        const batch = db.batch();
        ticketsSnap.docs.slice(i, i + 400).forEach((d) => batch.delete(d.ref));
        await batch.commit();
      }
      const statsSnap = await db.collection("dailyQueueStats").where("queueId", "==", queueId).get();
      if (!statsSnap.empty) {
        const batch = db.batch();
        statsSnap.docs.forEach((d) => batch.delete(d.ref));
        await batch.commit();
      }
      const cooldownSnap = await db.collection("rejoinCooldowns").where("queueId", "==", queueId).get();
      if (!cooldownSnap.empty) {
        const batch = db.batch();
        cooldownSnap.docs.forEach((d) => batch.delete(d.ref));
        await batch.commit();
      }
    }
    for (const uid of users) {
      const idemSnap = await db.collection("idempotencyKeys").where("uid", "==", uid).get();
      if (!idemSnap.empty) {
        const batch = db.batch();
        idemSnap.docs.forEach((d) => batch.delete(d.ref));
        await batch.commit();
      }
    }
    if (docPaths.length > 0) {
      const batch = db.batch();
      docPaths.splice(0).forEach((p) => batch.delete(db.doc(p)));
      await batch.commit();
    }
    orgIds.splice(0);
    await Promise.all(users.splice(0).map((uid) => auth.deleteUser(uid).catch(() => undefined)));
  });

  afterAll(async () => {
    await deleteApp(app);
  });

  it("enforces auth, role, live membership, cross-org, deleted org, archived queue, and replay revocation over Callables", async () => {
    const { orgId, queueId } = await seedOrgAndQueue({ status: "open" });
    const other = await seedOrgAndQueue({ status: "open" });
    const deleted = await seedOrgAndQueue({ status: "open", orgDeleted: true });
    const archived = await seedOrgAndQueue({ status: "closed", archived: true });
    const staff = await assignStaff(orgId, [queueId]);
    const unassignedStaff = await assignStaff(orgId, []);
    const customer = await createAccount({ role: "customer" });
    const reqId = randomUUID().toLowerCase();

    // Unauthenticated
    const unauth = await callCallable("addWalkInTicket", { requestId: reqId, orgId, queueId });
    expect(unauth.error?.details.errorCode).toBe("unauthenticated");

    // Customer role forbidden
    const custResp = await callCallable(
      "addWalkInTicket",
      { requestId: reqId, orgId, queueId },
      customer.idToken,
    );
    expect(custResp.error?.details.errorCode).toBe("forbidden_role");

    // Unassigned Staff
    const unassignedResp = await callCallable(
      "addWalkInTicket",
      { requestId: reqId, orgId, queueId },
      unassignedStaff.idToken,
    );
    expect(unassignedResp.error?.details.errorCode).toBe("forbidden_org_access");

    // Cross-org Admin on active and archived Queues never leaks Queue existence/archived state
    const crossResp = await callCallable(
      "addWalkInTicket",
      { requestId: reqId, orgId, queueId },
      other.admin.idToken,
    );
    expect(crossResp.error?.details.errorCode).toBe("forbidden_org_access");
    const crossArchivedResp = await callCallable(
      "transitionQueueStatus",
      { orgId: archived.orgId, queueId: archived.queueId, action: "open" },
      other.admin.idToken,
    );
    expect(crossArchivedResp.error?.details.errorCode).toBe("forbidden_org_access");

    // Soft-deleted Org
    const delResp = await callCallable(
      "transitionQueueStatus",
      { orgId: deleted.orgId, queueId: deleted.queueId, action: "pause" },
      deleted.admin.idToken,
    );
    expect(delResp.error?.details.errorCode).toBe("forbidden_org_access");

    // Archived Queue
    const archResp = await callCallable(
      "transitionQueueStatus",
      { orgId: archived.orgId, queueId: archived.queueId, action: "open" },
      archived.admin.idToken,
    );
    expect(archResp.error?.details.errorCode).toBe("not_found");

    // Succeeds for assigned Staff with exact wire shape
    const okResp = await callCallable(
      "addWalkInTicket",
      { requestId: reqId, orgId, queueId, walkInLabel: "  Karim - Transcript  " },
      staff.idToken,
    );
    expect(okResp.error).toBeUndefined();
    const ticket = okResp.result?.["ticket"] as Record<string, unknown>;
    expect(Object.keys(ticket).sort()).toEqual([
      "calledAt",
      "completedAt",
      "customerUid",
      "displayLabel",
      "finalizedAt",
      "graceExpiresAt",
      "isWalkIn",
      "joinedAt",
      "orgId",
      "orgNameAr",
      "orgNameEn",
      "queueId",
      "queueNameAr",
      "queueNameEn",
      "reviewed",
      "sequenceNumber",
      "serviceDurationSeconds",
      "servingStartedAt",
      "sessionId",
      "status",
      "ticketId",
      "ticketNumber",
      "waitDurationSeconds",
    ]);
    expect(ticket).toMatchObject({
      ticketNumber: "A-001",
      sequenceNumber: 1,
      isWalkIn: true,
      customerUid: null,
      displayLabel: "Karim - Transcript",
      status: "waiting",
      reviewed: false,
    });

    // Replay returns exact same Ticket without duplicate issuance
    const replayResp = await callCallable(
      "addWalkInTicket",
      { requestId: reqId, orgId, queueId, walkInLabel: "Different label ignored" },
      staff.idToken,
    );
    expect(replayResp.result?.["ticket"]).toEqual(ticket);
    expect((await db.doc(`queues/${queueId}`).get()).get("lastSequenceNumber")).toBe(1);

    // Assert persisted DB-15 idempotency key fields and 24-hour TTL
    const idemSnap = await db.doc(`idempotencyKeys/${staff.uid}_${reqId}`).get();
    expect(idemSnap.exists).toBe(true);
    expect(idemSnap.get("operation")).toBe("addWalkInTicket");
    expect(idemSnap.get("updatedAt")).toBeNull();
    expect(idemSnap.get("emailDeliveryStatus")).toBeNull();
    const idemCreatedMs = (idemSnap.get("createdAt") as Timestamp).toMillis();
    const idemExpiresMs = (idemSnap.get("expiresAt") as Timestamp).toMillis();
    expect(idemExpiresMs - idemCreatedMs).toBe(24 * 60 * 60 * 1000);

    // Revoke Staff assignment live -> replay MUST fail with forbidden_org_access
    await db.doc(`staffMembers/${orgId}_${staff.uid}`).update({ assignedQueueIds: [] });
    const replayAfterUnassign = await callCallable(
      "addWalkInTicket",
      { requestId: reqId, orgId, queueId },
      staff.idToken,
    );
    expect(replayAfterUnassign.error?.details.errorCode).toBe("forbidden_org_access");

    // Delete membership WITHOUT revoking Auth token -> must still fail closed with forbidden_org_access
    await db.doc(`staffMembers/${orgId}_${staff.uid}`).delete();
    const deletedMemberResp = await callCallable(
      "transitionQueueStatus",
      { orgId, queueId, action: "pause" },
      staff.idToken,
    );
    expect(deletedMemberResp.error?.details.errorCode).toBe("forbidden_org_access");

    // Revoke Auth refresh tokens -> fails closed with unauthenticated
    await auth.revokeRefreshTokens(staff.uid);
    const revokedResp = await callCallable(
      "transitionQueueStatus",
      { orgId, queueId, action: "pause" },
      staff.idToken,
    );
    expect(revokedResp.error?.details.errorCode).toBe("unauthenticated");
  });

  it("enforces caller-scoped idempotency across Staff and Admin using the same requestId", async () => {
    const { admin, orgId, queueId } = await seedOrgAndQueue({ status: "open" });
    const secondQueue = await addQueueToOrg(orgId, "B", "open");
    const staff = await assignStaff(orgId, [queueId]);
    const service = new QueueSessionsService({ db, logger: quietLogger });
    const sharedRequestId = randomUUID().toLowerCase();

    const adminResult = await service.addWalkInTicket(
      { uid: admin.uid, role: "service_provider" },
      { requestId: sharedRequestId, orgId, queueId, walkInLabel: "Admin Visitor" },
    );
    const staffResult = await service.addWalkInTicket(
      { uid: staff.uid, role: "service_provider" },
      { requestId: sharedRequestId, orgId, queueId, walkInLabel: "Staff Visitor" },
    );

    expect(adminResult.ticket.ticketId).not.toBe(staffResult.ticket.ticketId);
    expect([adminResult.ticket.sequenceNumber, staffResult.ticket.sequenceNumber]).toEqual([1, 2]);

    // Same caller reusing requestId on another authorized Queue rejects with invalid_input
    await expect(
      service.addWalkInTicket(
        { uid: admin.uid, role: "service_provider" },
        { requestId: sharedRequestId, orgId: secondQueue.orgId, queueId: secondQueue.queueId },
      ),
    ).rejects.toSatisfy((err) => {
      expectHttpsDawrError(err, "invalid-argument", "invalid_input", { field: "requestId" });
      return true;
    });
  });

  it("races app joins against walk-ins at capacity and across 999 without duplicates or push to walk-ins", async () => {
    const fakeFcm = createFakeFcm();
    const sessions = new QueueSessionsService({ db, messaging: fakeFcm.messaging, logger: quietLogger });
    const joiner = new QueueJoinService({ db, hostingOrigin: origin });

    // Race at capacity (9 / 10)
    const capQueue = await seedOrgAndQueue({ status: "open", capacityCap: 10 });
    await seedTickets({
      orgId: capQueue.orgId,
      queueId: capQueue.queueId,
      sessionId: capQueue.sessionId!,
      items: Array.from({ length: 9 }, (_, i) => ({ seq: i + 1, status: "waiting" as const })),
    });
    const cust1 = await createAccount({ role: "customer" });

    const capResults = await Promise.allSettled([
      joiner.join(cust1.uid, { codeOrUrl: capQueue.fallbackCode }),
      sessions.addWalkInTicket(
        { uid: capQueue.admin.uid, role: "service_provider" },
        { requestId: randomUUID().toLowerCase(), orgId: capQueue.orgId, queueId: capQueue.queueId, walkInLabel: "AtCap" },
      ),
    ]);
    const capOk = capResults.filter((r) => r.status === "fulfilled");
    const capFail = capResults.filter((r) => r.status === "rejected");
    expect(capOk).toHaveLength(1);
    expect(capFail).toHaveLength(1);
    expectHttpsDawrError(capFail[0]!.reason, "failed-precondition", "queue_capacity_reached");

    const capSnap = await db.doc(`queues/${capQueue.queueId}`).get();
    expect(capSnap.get("countedSessionTickets")).toBe(10);
    expect(capSnap.get("lastSequenceNumber")).toBe(10);
    expect(fakeFcm.messages).toHaveLength(0);

    // Race across 999 (998 -> 999, 1000, 1001)
    const rollQueue = await seedOrgAndQueue({ status: "open", capacityCap: null });
    await db.doc(`queues/${rollQueue.queueId}`).update({ lastSequenceNumber: 998, countedSessionTickets: 0 });
    const cust2 = await createAccount({ role: "customer" });
    const [jRes, w1Res, w2Res] = await Promise.all([
      joiner.join(cust2.uid, { codeOrUrl: rollQueue.fallbackCode }),
      sessions.addWalkInTicket(
        { uid: rollQueue.admin.uid, role: "service_provider" },
        { requestId: randomUUID().toLowerCase(), orgId: rollQueue.orgId, queueId: rollQueue.queueId, walkInLabel: "W1" },
      ),
      sessions.addWalkInTicket(
        { uid: rollQueue.admin.uid, role: "service_provider" },
        { requestId: randomUUID().toLowerCase(), orgId: rollQueue.orgId, queueId: rollQueue.queueId, walkInLabel: "W2" },
      ),
    ]);

    const issuedNumbers = [
      jRes.ticket.ticketNumber,
      w1Res.ticket.ticketNumber,
      w2Res.ticket.ticketNumber,
    ].sort();
    expect(issuedNumbers).toEqual(["A-1000", "A-1001", "A-999"]);
    const projIds = (await db.doc(`publicQueueProjections/${rollQueue.queueId}`).get()).get("waitingTicketIds") as string[];
    expect(new Set(projIds).size).toBe(3);
    expect(fakeFcm.messages).toHaveLength(0);
  });

  it("opens fresh sessions preserving ETA, pauses with EV-06 to waiting app Customers only, resumes without renumbering, and drains to closed", async () => {
    const fakeFcm = createFakeFcm();
    const fixedNow = new Date("2026-12-21T10:00:00Z");
    const sessions = new QueueSessionsService({
      db,
      now: () => fixedNow,
      messaging: fakeFcm.messaging,
      logger: quietLogger,
    });
    const joiner = new QueueJoinService({ db, hostingOrigin: origin, now: () => fixedNow });

    const q = await seedOrgAndQueue({
      status: "closed",
      effectiveAvgServiceMinutes: 7.5,
      rollingValidServiceSeconds: [420, 480, 450],
      lastSequenceNumber: 25,
      countedSessionTickets: 12,
    });
    const adminCaller = { uid: q.admin.uid, role: "service_provider" };

    // Walk-in rejected while closed
    await expect(
      sessions.addWalkInTicket(adminCaller, {
        requestId: randomUUID().toLowerCase(),
        orgId: q.orgId,
        queueId: q.queueId,
      }),
    ).rejects.toSatisfy((err) => {
      expectHttpsDawrError(err, "failed-precondition", "queue_closed");
      return true;
    });

    // Open fresh session resets counters and preserves learned ETA
    const opened = await sessions.transitionQueueStatus(adminCaller, {
      orgId: q.orgId,
      queueId: q.queueId,
      action: "open",
    });
    expect(opened).toMatchObject({
      queueId: q.queueId,
      status: "open",
      canceledTicketCount: 0,
      updatedAt: "2026-12-21T10:00:00Z",
    });
    expect(opened.sessionId).toBeTruthy();

    const qAfterOpen = await db.doc(`queues/${q.queueId}`).get();
    expect(qAfterOpen.get("lastSequenceNumber")).toBe(0);
    expect(qAfterOpen.get("countedSessionTickets")).toBe(0);
    expect(qAfterOpen.get("effectiveAvgServiceMinutes")).toBe(7.5);
    expect(qAfterOpen.get("rollingValidServiceSeconds")).toEqual([420, 480, 450]);

    // First ticket in new session is A-001
    const arCust = await createAccount({ role: "customer", language: "ar" });
    const enCust = await createAccount({ role: "customer", language: "en" });
    const firstApp = await joiner.join(arCust.uid, { codeOrUrl: q.fallbackCode });
    expect(firstApp.ticket.ticketNumber).toBe("A-001");
    await joiner.join(enCust.uid, { codeOrUrl: q.fallbackCode });
    await sessions.addWalkInTicket(adminCaller, {
      requestId: randomUUID().toLowerCase(),
      orgId: q.orgId,
      queueId: q.queueId,
      walkInLabel: "No Push",
    });

    // Pause dispatches EV-06 to Waiting app Customers only (ar + en), not Walk-in
    const paused = await sessions.transitionQueueStatus(adminCaller, {
      orgId: q.orgId,
      queueId: q.queueId,
      action: "pause",
    });
    expect(paused.status).toBe("paused");
    expect(fakeFcm.messages).toHaveLength(2);
    expect(fakeFcm.messages.every((m) => m.data.eventType === "queue_paused")).toBe(true);
    expect(fakeFcm.messages.some((m) => m.notification.title.includes("توقف القائمة"))).toBe(true);
    expect(fakeFcm.messages.some((m) => m.notification.title.includes("Queue paused"))).toBe(true);

    // Pause blocks both admission paths
    await expect(joiner.join(arCust.uid, { codeOrUrl: q.fallbackCode })).rejects.toSatisfy((err) => {
      // Existing ticket wins for already-in-queue Customer; test a fresh Customer below
      expectHttpsDawrError(err, "already-exists", "already_in_queue", { existingTicketId: firstApp.ticket.ticketId });
      return true;
    });
    const freshCust = await createAccount({ role: "customer" });
    await expect(joiner.join(freshCust.uid, { codeOrUrl: q.fallbackCode })).rejects.toSatisfy((err) => {
      expectHttpsDawrError(err, "failed-precondition", "queue_paused");
      return true;
    });
    await expect(
      sessions.addWalkInTicket(adminCaller, {
        requestId: randomUUID().toLowerCase(),
        orgId: q.orgId,
        queueId: q.queueId,
      }),
    ).rejects.toSatisfy((err) => {
      expectHttpsDawrError(err, "failed-precondition", "queue_paused");
      return true;
    });

    // Resume without renumbering
    const resumed = await sessions.transitionQueueStatus(adminCaller, {
      orgId: q.orgId,
      queueId: q.queueId,
      action: "resume",
    });
    expect(resumed.status).toBe("open");
    const fourthTicket = await sessions.addWalkInTicket(adminCaller, {
      requestId: randomUUID().toLowerCase(),
      orgId: q.orgId,
      queueId: q.queueId,
    });
    expect(fourthTicket.ticket.ticketNumber).toBe("A-004");

    // Empty queue closeDrain goes straight to closed
    const emptyQ = await seedOrgAndQueue({ status: "open" });
    const drainedEmpty = await sessions.transitionQueueStatus(
      { uid: emptyQ.admin.uid, role: "service_provider" },
      { orgId: emptyQ.orgId, queueId: emptyQ.queueId, action: "closeDrain" },
    );
    expect(drainedEmpty.status).toBe("closed");

    // Non-empty queue paused -> closeDrain goes to draining, rejects both admissions, and closes on final cancellation
    const drainQ = await seedOrgAndQueue({ status: "open" });
    const drainCust = await createAccount({ role: "customer" });
    const freshDrainCust = await createAccount({ role: "customer" });
    const drainTicket = await joiner.join(drainCust.uid, { codeOrUrl: drainQ.fallbackCode });
    const drainCaller = { uid: drainQ.admin.uid, role: "service_provider" };
    await sessions.transitionQueueStatus(drainCaller, {
      orgId: drainQ.orgId,
      queueId: drainQ.queueId,
      action: "pause",
    });
    const drained = await sessions.transitionQueueStatus(drainCaller, {
      orgId: drainQ.orgId,
      queueId: drainQ.queueId,
      action: "closeDrain",
    });
    expect(drained.status).toBe("draining");
    await expect(
      joiner.join(freshDrainCust.uid, { codeOrUrl: drainQ.fallbackCode }),
    ).rejects.toSatisfy((err) => {
      expectHttpsDawrError(err, "failed-precondition", "queue_closed");
      return true;
    });
    await expect(
      sessions.addWalkInTicket(drainCaller, {
        requestId: randomUUID().toLowerCase(),
        orgId: drainQ.orgId,
        queueId: drainQ.queueId,
      }),
    ).rejects.toSatisfy((err) => {
      expectHttpsDawrError(err, "failed-precondition", "queue_closed");
      return true;
    });

    await executeCancelTicket(
      { db, logger: quietLogger, now: () => fixedNow, onApproachingTurnEligible: () => undefined },
      { uid: drainCust.uid, role: "customer" },
      { ticketId: drainTicket.ticket.ticketId },
    );
    expect((await db.doc(`queues/${drainQ.queueId}`).get()).get("status")).toBe("closed");
    expect((await db.doc(`publicQueueProjections/${drainQ.queueId}`).get()).get("status")).toBe("closed");
  });

  it("rejects closeCancel while Serving and handles 400 inline cancellations + Called slot clearing + EV-07 manual_close", async () => {
    const fakeFcm = createFakeFcm();
    const fixedNow = new Date("2026-12-21T11:00:00Z");
    const sessions = new QueueSessionsService({
      db,
      now: () => fixedNow,
      messaging: fakeFcm.messaging,
      logger: quietLogger,
    });

    // Serving refusal
    const servingQ = await seedOrgAndQueue({ status: "open" });
    await seedTickets({
      orgId: servingQ.orgId,
      queueId: servingQ.queueId,
      sessionId: servingQ.sessionId!,
      now: fixedNow,
      items: [
        { seq: 1, status: "serving" },
        { seq: 2, status: "waiting" },
      ],
    });
    await expect(
      sessions.transitionQueueStatus(
        { uid: servingQ.admin.uid, role: "service_provider" },
        { orgId: servingQ.orgId, queueId: servingQ.queueId, action: "closeCancel" },
      ),
    ).rejects.toSatisfy((err) => {
      expectHttpsDawrError(err, "failed-precondition", "serving_ticket_active");
      return true;
    });
    expect((await db.doc(`queues/${servingQ.queueId}`).get()).get("status")).toBe("open");
    expect(fakeFcm.messages).toHaveLength(0);

    // 400 tickets inline (1 called app Customer + 1 waiting app Customer + 398 walk-ins)
    const q400 = await seedOrgAndQueue({ status: "paused" });
    const appCust1 = await createAccount({ role: "customer", language: "en" });
    const appCust2 = await createAccount({ role: "customer", language: "ar" });
    const { activeTicket } = await seedTickets({
      orgId: q400.orgId,
      queueId: q400.queueId,
      sessionId: q400.sessionId!,
      now: fixedNow,
      items: [
        { seq: 1, status: "called", isWalkIn: false, customerUid: appCust1.uid },
        { seq: 2, status: "waiting", isWalkIn: false, customerUid: appCust2.uid },
        ...Array.from({ length: 398 }, (_, i) => ({
          seq: i + 3,
          status: "waiting" as const,
          isWalkIn: true,
        })),
      ],
    });

    const res400 = await sessions.transitionQueueStatus(
      { uid: q400.admin.uid, role: "service_provider" },
      { orgId: q400.orgId, queueId: q400.queueId, action: "closeCancel" },
    );
    expect(res400).toMatchObject({
      queueId: q400.queueId,
      status: "closed",
      sessionId: q400.sessionId,
      canceledTicketCount: 400,
    });

    // Called ticket cleared callNonce & graceExpiresAt; active slot cleared
    const calledSnap = await db.doc(`tickets/${activeTicket!.id}`).get();
    expect(calledSnap.get("status")).toBe("canceled");
    expect(calledSnap.get("callNonce")).toBeNull();
    expect(calledSnap.get("graceExpiresAt")).toBeNull();
    const qSnap = await db.doc(`queues/${q400.queueId}`).get();
    expect(qSnap.get("activeTicketId")).toBeNull();
    expect(qSnap.get("activeTicketStatus")).toBeNull();
    expect(qSnap.get("countedSessionTickets")).toBe(0);
    const pSnap = await db.doc(`publicQueueProjections/${q400.queueId}`).get();
    expect(pSnap.get("waitingTicketIds")).toEqual([]);
    expect(pSnap.get("nowServingNumber")).toBeNull();

    // Stats updated once for 400
    const dateCairo = getCairoDateString(fixedNow);
    const statsSnap = await db.doc(`dailyQueueStats/${q400.queueId}_${dateCairo}`).get();
    expect(statsSnap.get("canceledCount")).toBe(400);

    // EV-07 manual_close sent ONLY to the 2 app Customers
    expect(fakeFcm.messages).toHaveLength(2);
    expect(fakeFcm.messages.every((m) => m.data.eventType === "queue_closed_canceled")).toBe(true);
    expect(fakeFcm.messages.every((m) => m.data.reason === "manual_close")).toBe(true);
  });

  it("handles 401-ticket closeCancel with interruption, idempotent retry, exact stats, EV-07 isolation, and safe reopening", async () => {
    const fakeFcm = createFakeFcm();
    const fixedNow = new Date("2026-12-21T12:00:00Z");
    const dateCairo = getCairoDateString(fixedNow);

    const q = await seedOrgAndQueue({ status: "draining" });
    const appCustFirst = await createAccount({ role: "customer", language: "ar" });
    const appCustLast = await createAccount({ role: "customer", language: "en" });
    await seedTickets({
      orgId: q.orgId,
      queueId: q.queueId,
      sessionId: q.sessionId!,
      now: fixedNow,
      items: [
        { seq: 1, status: "waiting", isWalkIn: false, customerUid: appCustFirst.uid },
        ...Array.from({ length: 399 }, (_, i) => ({
          seq: i + 2,
          status: "waiting" as const,
          isWalkIn: true,
        })),
        { seq: 401, status: "waiting", isWalkIn: false, customerUid: appCustLast.uid },
      ],
    });

    // Simulate interruption right after Phase 1 commits (fail the 2nd runTransaction call)
    let txCalls = 0;
    const interruptingDb = new Proxy(db, {
      get(target, prop, receiver) {
        if (prop === "runTransaction") {
          return (...args: Parameters<Firestore["runTransaction"]>) => {
            txCalls += 1;
            if (txCalls === 2) {
              return Promise.reject(new Error("simulated_crash_before_phase2"));
            }
            return target.runTransaction(...args);
          };
        }
        const value = Reflect.get(target, prop, receiver);
        return typeof value === "function" ? value.bind(target) : value;
      },
    });

    const interruptedService = new QueueSessionsService({
      db: interruptingDb,
      now: () => fixedNow,
      messaging: fakeFcm.messaging,
      logger: quietLogger,
    });
    const adminCaller = { uid: q.admin.uid, role: "service_provider" };

    await expect(
      interruptedService.transitionQueueStatus(adminCaller, {
        orgId: q.orgId,
        queueId: q.queueId,
        action: "closeCancel",
      }),
    ).rejects.toSatisfy((err) => {
      expectHttpsDawrError(err, "internal", "internal_error");
      return true;
    });

    // After interruption: Queue is closed, 400 canceled, 1 waiting, counted = 1, stats = 400, EV-07 sent only for Phase 1 app Customer
    const interruptedQSnap = await db.doc(`queues/${q.queueId}`).get();
    expect(interruptedQSnap.get("status")).toBe("closed");
    expect(interruptedQSnap.get("countedSessionTickets")).toBe(1);
    expect((await db.doc(`publicQueueProjections/${q.queueId}`).get()).get("waitingTicketIds")).toEqual([]);
    expect((await db.doc(`dailyQueueStats/${q.queueId}_${dateCairo}`).get()).get("canceledCount")).toBe(400);
    expect(fakeFcm.messages).toHaveLength(1);
    expect(fakeFcm.messages[0]!.data.eventType).toBe("queue_closed_canceled");
    expect(fakeFcm.messages[0]!.data.reason).toBe("manual_close");
    expect(fakeFcm.messages[0]!.data.ticketNumber).toBe("A-001");
    fakeFcm.clear();

    // Reopening while interrupted Phase 2 still has leftover Tickets must reject so they cannot be orphaned
    const healthyService = new QueueSessionsService({
      db,
      now: () => fixedNow,
      messaging: fakeFcm.messaging,
      logger: quietLogger,
    });
    await expect(
      healthyService.transitionQueueStatus(adminCaller, {
        orgId: q.orgId,
        queueId: q.queueId,
        action: "open",
      }),
    ).rejects.toSatisfy((err) => {
      expectHttpsDawrError(err, "failed-precondition", "queues_not_closed");
      return true;
    });

    // Retry completes the 401st ticket without double counting
    const retryRes = await healthyService.transitionQueueStatus(adminCaller, {
      orgId: q.orgId,
      queueId: q.queueId,
      action: "closeCancel",
    });
    expect(retryRes).toMatchObject({
      queueId: q.queueId,
      status: "closed",
      sessionId: q.sessionId,
      canceledTicketCount: 1,
    });
    expect((await db.doc(`queues/${q.queueId}`).get()).get("countedSessionTickets")).toBe(0);
    expect((await db.doc(`dailyQueueStats/${q.queueId}_${dateCairo}`).get()).get("canceledCount")).toBe(401);
    expect(fakeFcm.messages).toHaveLength(1);
    expect(fakeFcm.messages[0]!.data.eventType).toBe("queue_closed_canceled");
    expect(fakeFcm.messages[0]!.data.reason).toBe("manual_close");
    expect(fakeFcm.messages[0]!.data.ticketNumber).toBe("A-401");

    // Closing again with 0 leftovers now rejects with invalid_queue_transition
    await expect(
      healthyService.transitionQueueStatus(adminCaller, {
        orgId: q.orgId,
        queueId: q.queueId,
        action: "closeCancel",
      }),
    ).rejects.toSatisfy((err) => {
      expectHttpsDawrError(err, "failed-precondition", "invalid_queue_transition");
      return true;
    });

    // Reopen into a new session -> isolated, starts fresh at A-001
    const reopened = await healthyService.transitionQueueStatus(adminCaller, {
      orgId: q.orgId,
      queueId: q.queueId,
      action: "open",
    });
    expect(reopened.sessionId).not.toBe(q.sessionId);
    const nextTicket = await healthyService.addWalkInTicket(adminCaller, {
      requestId: randomUUID().toLowerCase(),
      orgId: q.orgId,
      queueId: q.queueId,
    });
    expect(nextTicket.ticket.ticketNumber).toBe("A-001");
    expect(nextTicket.ticket.sessionId).toBe(reopened.sessionId);
    expect((await db.doc(`dailyQueueStats/${q.queueId}_${dateCairo}`).get()).get("canceledCount")).toBe(401);
  });

  it("keeps state committed when FCM fails during pause and excludes non-waiting tickets from EV-06", async () => {
    const fakeFcm = createFakeFcm();
    const sessions = new QueueSessionsService({
      db,
      messaging: fakeFcm.messaging,
      logger: quietLogger,
    });
    const q = await seedOrgAndQueue({ status: "open" });
    const waitingCust = await createAccount({ role: "customer", language: "en" });
    const calledCust = await createAccount({ role: "customer", language: "en" });
    await seedTickets({
      orgId: q.orgId,
      queueId: q.queueId,
      sessionId: q.sessionId!,
      items: [
        { seq: 1, status: "called", isWalkIn: false, customerUid: calledCust.uid },
        { seq: 2, status: "waiting", isWalkIn: false, customerUid: waitingCust.uid },
      ],
    });

    // Only waiting app Customer receives EV-06, never Called
    const pausedFirst = await sessions.transitionQueueStatus(
      { uid: q.admin.uid, role: "service_provider" },
      { orgId: q.orgId, queueId: q.queueId, action: "pause" },
    );
    expect(pausedFirst.status).toBe("paused");
    expect(fakeFcm.messages).toHaveLength(1);
    expect(fakeFcm.messages[0]!.data.eventType).toBe("queue_paused");
    expect(fakeFcm.messages[0]!.data.ticketNumber).toBe("A-002");

    // Resume then pause again with failing FCM keeps committed state intact
    await sessions.transitionQueueStatus(
      { uid: q.admin.uid, role: "service_provider" },
      { orgId: q.orgId, queueId: q.queueId, action: "resume" },
    );
    fakeFcm.setFailure(Object.assign(new Error("boom"), { code: "messaging/internal-error" }));
    const pausedAgain = await sessions.transitionQueueStatus(
      { uid: q.admin.uid, role: "service_provider" },
      { orgId: q.orgId, queueId: q.queueId, action: "pause" },
    );
    expect(pausedAgain.status).toBe("paused");
    expect((await db.doc(`queues/${q.queueId}`).get()).get("status")).toBe("paused");
  });

  it("updates dailyQueueStats per Cairo day once per chunk during closeCancel across midnight", async () => {
    const fakeFcm = createFakeFcm();
    const fixedNow = new Date("2026-12-21T01:00:00Z");
    const sessions = new QueueSessionsService({
      db,
      now: () => fixedNow,
      messaging: fakeFcm.messaging,
      logger: quietLogger,
    });
    const q = await seedOrgAndQueue({ status: "open" });
    await seedTickets({
      orgId: q.orgId,
      queueId: q.queueId,
      sessionId: q.sessionId!,
      now: fixedNow,
      items: [
        { seq: 1, status: "waiting", isWalkIn: true, statsDateCairo: "2026-12-20" },
        { seq: 2, status: "waiting", isWalkIn: true, statsDateCairo: "2026-12-20" },
        { seq: 3, status: "waiting", isWalkIn: true, statsDateCairo: "2026-12-21" },
      ],
    });

    const res = await sessions.transitionQueueStatus(
      { uid: q.admin.uid, role: "service_provider" },
      { orgId: q.orgId, queueId: q.queueId, action: "closeCancel" },
    );
    expect(res.canceledTicketCount).toBe(3);
    expect((await db.doc(`dailyQueueStats/${q.queueId}_2026-12-20`).get()).get("canceledCount")).toBe(2);
    expect((await db.doc(`dailyQueueStats/${q.queueId}_2026-12-21`).get()).get("canceledCount")).toBe(1);
  });
});
