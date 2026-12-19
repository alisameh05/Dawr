import { randomUUID } from "node:crypto";
import { deleteApp, initializeApp, type App } from "firebase-admin/app";
import { getAuth, type Auth } from "firebase-admin/auth";
import { getFirestore, Timestamp, type Firestore } from "firebase-admin/firestore";
import { afterAll, afterEach, beforeAll, describe, expect, it } from "vitest";
import { QueueJoinService } from "../../src/commands/queue-join/service";
import { generateQueueFallbackCode, getCairoDateString } from "../../src/shared";
import { assertIsolatedEmulatorEnv } from "./guard";

const run = randomUUID().slice(0, 12);
const password = "qjSyntheticPassword123!";
const origin = "http://127.0.0.1:5000";

type Action = "lookupQueue" | "joinQueue";
type Reply = {
  result?: { preview?: Record<string, unknown>; ticket?: { ticketId: string; sequenceNumber: number; ticketNumber: string } };
  error?: { status: string; details: { errorCode: string; params?: Record<string, unknown> } };
};

describe("API-15 and API-16 Customer Queue Callables", () => {
  let env: ReturnType<typeof assertIsolatedEmulatorEnv>;
  let app: App;
  let db: Firestore;
  let auth: Auth;
  let nextUser = 0;
  const users: string[] = [];
  const queues: string[] = [];
  const paths: string[] = [];

  async function customer(
    claim: "customer" | "service_provider" | null = "customer",
    liveRole: "customer" | "service_provider" | null = claim,
  ) {
    const uid = `qj-${run}-${nextUser++}`;
    const email = `${uid}@example.test`;
    const displayName = `qj Customer ${uid}`;
    const now = Timestamp.now();
    await auth.createUser({ uid, email, password, displayName });
    users.push(uid);
    paths.push(`users/${uid}`, `rateLimits/${uid}_lookupQueue`, `rateLimits/${uid}_joinQueue`);
    if (claim !== null) {
      await auth.setCustomUserClaims(uid, { role: claim });
    }
    if (liveRole !== null) {
      await db.doc(`users/${uid}`).set({
        uid, role: liveRole, displayName, language: "en", orgId: null,
        memberRole: null, assignedQueueIds: [], hasFcmToken: false,
        lastJoinAt: null, createdAt: now, updatedAt: now,
      });
    }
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

  type Seed = {
    sequenceNumber: number;
    status: "waiting" | "called" | "serving" | "completed" | "canceled";
    customerUid?: string;
  };

  async function queue(options: {
    status?: "open" | "paused" | "draining" | "closed";
    cap?: number;
    seeds?: readonly Seed[];
  } = {}) {
    const now = Timestamp.now();
    const orgRef = db.collection("organizations").doc();
    const orgId = orgRef.id;
    const queueRef = db.collection("queues").doc();
    const queueId = queueRef.id;
    const projectionRef = db.doc(`publicQueueProjections/${queueId}`);
    const code = generateQueueFallbackCode();
    const codeRef = db.doc(`queueCodes/${code}`);
    const qrUrl = `${origin}/q/${code}`;
    const names = {
      orgNameAr: `qj مركز ${run}`,
      orgNameEn: `qj Venue ${run}`,
      queueNameAr: `qj شباك ${run}`,
      queueNameEn: `qj Service ${run}`,
    };
    const status = options.status ?? "open";
    const sessionId = status === "closed" ? null : db.collection("queues").doc().id;
    const batch = db.batch();
    const seeded = (options.seeds ?? []).map((seed) => {
      const ref = db.collection("tickets").doc();
      const customerUid = seed.customerUid ?? null;
      const called = seed.status === "called";
      const served = seed.status === "serving" || seed.status === "completed";
      const completed = seed.status === "completed";
      const finalized = completed || seed.status === "canceled";
      const ticket = {
        ticketId: ref.id, queueId, orgId, sessionId, ...names,
        ticketNumber: `A-${String(seed.sequenceNumber).padStart(3, "0")}`,
        sequenceNumber: seed.sequenceNumber, status: seed.status,
        isWalkIn: customerUid === null, customerUid, displayLabel: null,
        joinedAt: now, calledAt: called || served ? now : null,
        graceExpiresAt: called ? Timestamp.fromMillis(now.toMillis() + 180_000) : null,
        servingStartedAt: served ? now : null, completedAt: completed ? now : null,
        finalizedAt: finalized ? now : null,
        waitDurationSeconds: served ? 0 : null, serviceDurationSeconds: completed ? 0 : null,
        reviewed: false, callNonce: called ? randomUUID() : null, approachingAlertSent: false,
        statsDateCairo: getCairoDateString(now.toDate()),
        purgeAt: finalized ? Timestamp.fromMillis(now.toMillis() + 365 * 86_400_000) : null,
      };
      batch.create(ref, ticket);
      return ticket;
    });
    const active = seeded.find((ticket) => ticket.status === "called" || ticket.status === "serving");
    const capacityCap = options.cap ?? null;
    const countedSessionTickets = seeded.filter((ticket) => ticket.status !== "canceled").length;
    batch.create(orgRef, {
      orgId, nameAr: names.orgNameAr, nameEn: names.orgNameEn, category: "other",
      adminUid: `qj-admin-${run}`, activeQueueCount: 1, staffCount: 0,
      activePrefixes: { A: queueId }, deletedAt: null, purgeChildrenAt: null,
      createdAt: now, updatedAt: now,
    });
    batch.create(queueRef, {
      queueId, orgId, nameAr: names.queueNameAr, nameEn: names.queueNameEn,
      prefix: "A", fallbackCode: code, qrUrl, status, archived: false, defaultServiceMinutes: 6,
      alertThreshold: 2, graceTimerMinutes: 3, capacityCap,
      effectiveAvgServiceMinutes: 6, currentSessionId: sessionId,
      assignedStaffUids: [], rollingValidServiceSeconds: [],
      lastSequenceNumber: Math.max(0, ...seeded.map((ticket) => ticket.sequenceNumber)),
      countedSessionTickets, activeTicketId: active?.ticketId ?? null,
      activeTicketNumber: active?.ticketNumber ?? null, activeTicketStatus: active?.status ?? null,
      createdAt: now, updatedAt: now,
    });
    batch.create(codeRef, { fallbackCode: code, orgId, queueId, createdAt: now });
    batch.create(projectionRef, {
      queueId, orgId, ...names, status, sessionId, effectiveAvgServiceMinutes: 6,
      capacityCap, countedSessionTickets,
      waitingTicketIds: seeded.filter((ticket) => ticket.status === "waiting").map((ticket) => ticket.ticketId),
      nowServingNumber: active?.ticketNumber ?? null, activeTicketStatus: active?.status ?? null, updatedAt: now,
    });
    await batch.commit();
    queues.push(queueId);
    paths.push(orgRef.path, queueRef.path, codeRef.path, projectionRef.path);
    return { queueId, orgId, code, qrUrl, sessionId, names, seeded, queueRef, projectionRef, codeRef, orgRef };
  }

  async function call(action: Action, data: unknown, idToken?: string): Promise<Reply> {
    const response = await fetch(
      `http://${env.functions.raw}/${env.projectId}/europe-west3/${action}`,
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          ...(idToken === undefined ? {} : { Authorization: `Bearer ${idToken}` }),
        },
        body: JSON.stringify({ data }),
      },
    );
    expect(response.headers.get("content-type")).toContain("application/json");
    const reply = (await response.json()) as Reply;
    expect(response.ok).toBe("result" in reply);
    return reply;
  }

  function expectError(reply: Reply, status: string, errorCode: string, params?: Record<string, unknown>) {
    expect(reply).not.toHaveProperty("result");
    expect(reply.error).toMatchObject({ status });
    expect(reply.error?.details).toEqual({ errorCode, ...(params ? { params } : {}) });
  }

  function issuedTicket(reply: Reply) {
    expect(reply.error).toBeUndefined();
    const ticket = reply.result?.ticket;
    if (!ticket) {
      throw new Error("Expected an issued Ticket from joinQueue.");
    }
    return ticket;
  }

  beforeAll(() => {
    env = assertIsolatedEmulatorEnv();
    expect(env.projectId).toBe("demo-dawr");
    app = initializeApp({ projectId: env.projectId }, `qj-${run}`);
    db = getFirestore(app);
    auth = getAuth(app);
  });

  afterEach(async () => {
    const batch = db.batch();
    for (const queueId of queues.splice(0)) {
      const tickets = await db.collection("tickets").where("queueId", "==", queueId).get();
      tickets.docs.forEach((doc) => batch.delete(doc.ref));
    }
    paths.splice(0).forEach((path) => batch.delete(db.doc(path)));
    await batch.commit();
    await Promise.all(users.splice(0).map((uid) => auth.deleteUser(uid)));
  });

  afterAll(async () => {
    if (app) {
      await deleteApp(app);
    }
  });

  it("previews exactly the public Queue fields and only the caller's active Ticket", async () => {
    const [owner, visitor] = await Promise.all([customer(), customer()]);
    const target = await queue({ cap: 10, seeds: [
      { sequenceNumber: 1, status: "called", customerUid: owner.uid },
      { sequenceNumber: 2, status: "waiting" },
    ] });
    const before = await db.getAll(target.orgRef, target.queueRef, target.projectionRef, target.codeRef);
    const ownerPreview = await call("lookupQueue", { codeOrUrl: `  ${target.code.toLowerCase()}  ` }, owner.idToken);
    expect(ownerPreview.result).toEqual({ preview: {
      queueId: target.queueId, orgId: target.orgId, ...target.names,
      status: "open", waitingCount: 1, hasActiveTicket: true, effectiveAvgServiceMinutes: 6,
      capacityCap: 10, countedSessionTickets: 2, existingTicketId: target.seeded[0]?.ticketId,
    } });
    const visitorPreview = await call("lookupQueue", { codeOrUrl: target.qrUrl }, visitor.idToken);
    expect(visitorPreview.result).toEqual({ preview: { ...ownerPreview.result?.preview, existingTicketId: null } });
    const after = await db.getAll(target.orgRef, target.queueRef, target.projectionRef, target.codeRef);
    expect(after.map((doc) => doc.data())).toEqual(before.map((doc) => doc.data()));
    expect((await db.doc(`users/${owner.uid}`).get()).get("lastJoinAt")).toBeNull();
    expect((await db.doc(`rateLimits/${owner.uid}_lookupQueue`).get()).get("count")).toBe(1);
  });

  it("issues a complete Waiting Ticket, advances past 999 and keeps the public projection free of Customer identity", async () => {
    const [first, second] = await Promise.all([customer(), customer()]);
    const target = await queue({ seeds: [
      { sequenceNumber: 997, status: "waiting" },
      { sequenceNumber: 998, status: "canceled" },
    ] });
    const one = issuedTicket(await call("joinQueue", { codeOrUrl: target.qrUrl }, first.idToken));
    const two = issuedTicket(await call("joinQueue", { codeOrUrl: target.code }, second.idToken));
    expect(one.ticketId).toMatch(/^[A-Za-z0-9]{20}$/);
    expect(one).toEqual({
      ticketId: one.ticketId, queueId: target.queueId, orgId: target.orgId, sessionId: target.sessionId,
      ...target.names, ticketNumber: "A-999", sequenceNumber: 999, isWalkIn: false,
      customerUid: first.uid, displayLabel: first.displayName, status: "waiting",
      joinedAt: expect.stringMatching(/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$/),
      calledAt: null, graceExpiresAt: null, servingStartedAt: null, completedAt: null,
      finalizedAt: null, waitDurationSeconds: null, serviceDurationSeconds: null, reviewed: false,
    });
    expect(two).toMatchObject({ ticketNumber: "A-1000", sequenceNumber: 1000 });
    const stored = (await db.doc(`tickets/${one.ticketId}`).get()).data();
    const joinedAt = stored?.["joinedAt"] as Timestamp;
    expect(stored).toEqual({
      ...one, joinedAt, callNonce: null, approachingAlertSent: false,
      statsDateCairo: new Intl.DateTimeFormat("en-CA", { timeZone: "Africa/Cairo" }).format(joinedAt.toDate()),
      purgeAt: null,
    });
    expect((await db.doc(`users/${first.uid}`).get()).get("lastJoinAt")).toEqual(joinedAt);
    expect((await target.queueRef.get()).data()).toMatchObject({ lastSequenceNumber: 1000, countedSessionTickets: 3 });
    const projection = (await target.projectionRef.get()).data();
    expect(projection).toEqual({
      queueId: target.queueId, orgId: target.orgId, ...target.names, status: "open",
      sessionId: target.sessionId, effectiveAvgServiceMinutes: 6, capacityCap: null,
      countedSessionTickets: 3, waitingTicketIds: [target.seeded[0]?.ticketId, one.ticketId, two.ticketId],
      nowServingNumber: null, activeTicketStatus: null, updatedAt: expect.any(Timestamp),
    });
    const publicData = JSON.stringify(projection);
    for (const { uid, displayName } of [first, second]) {
      expect(publicData).not.toContain(uid);
      expect(publicData).not.toContain(displayName);
      expect(publicData).not.toContain(`${uid}@example.test`);
    }
  });

  it("denies unauthenticated, Provider, pre-role, missing-profile, wrong-live-role and revoked callers", async () => {
    const target = await queue();
    const [provider, preRole, missingProfile, changedRole, revoked] = await Promise.all([
      customer("service_provider"),
      customer(null),
      customer("customer", null),
      customer("customer", "service_provider"),
      customer(),
    ]);
    const data = { codeOrUrl: target.code, uid: changedRole.uid, role: "customer" };
    // Auth revocation has one-second granularity, so cross a second boundary.
    await new Promise((resolve) => setTimeout(resolve, 1100));
    await auth.revokeRefreshTokens(revoked.uid);
    for (const action of ["lookupQueue", "joinQueue"] as const) {
      expectError(await call(action, data), "UNAUTHENTICATED", "unauthenticated");
      expectError(await call(action, data, revoked.idToken), "UNAUTHENTICATED", "unauthenticated");
      for (const denied of [provider, preRole, missingProfile, changedRole]) {
        expectError(await call(action, data, denied.idToken), "PERMISSION_DENIED", "forbidden_role");
        expect((await db.doc(`rateLimits/${denied.uid}_${action}`).get()).exists).toBe(false);
      }
    }
    expect((await target.queueRef.get()).get("lastSequenceNumber")).toBe(0);
  });

  it("validates trimmed input before charging and counts malformed, foreign and unknown guesses", async () => {
    const [reader, joiner] = await Promise.all([customer(), customer()]);
    const target = await queue();
    for (const [action, caller] of [["lookupQueue", reader], ["joinQueue", joiner]] as const) {
      expectError(await call(action, [], caller.idToken),
        "INVALID_ARGUMENT", "invalid_input", { field: "data" });
      for (const codeOrUrl of [undefined, 17, ` ${"A".repeat(257)} `]) {
        expectError(await call(action, { codeOrUrl }, caller.idToken),
          "INVALID_ARGUMENT", "invalid_input", { field: "codeOrUrl" });
      }
      expect((await db.doc(`rateLimits/${caller.uid}_${action}`).get()).exists).toBe(false);
    }
    const unknownCode = generateQueueFallbackCode();
    for (const codeOrUrl of [
      "not-a-code", `https://qj.example.test/q/${target.code}`, `${target.qrUrl}?qj=1`,
      `${target.qrUrl}#qj`, target.qrUrl.replace("://", "://qj:synthetic@"), unknownCode,
    ]) {
      expectError(await call("lookupQueue", { codeOrUrl }, reader.idToken), "NOT_FOUND", "queue_code_invalid");
    }
    expect((await db.doc(`rateLimits/${reader.uid}_lookupQueue`).get()).get("count")).toBe(6);
    expect((await call("lookupQueue", { codeOrUrl: target.qrUrl.padEnd(257) }, reader.idToken)).result)
      .toMatchObject({ preview: { queueId: target.queueId } });
    expectError(await call("joinQueue", { codeOrUrl: `https://qj.example.test/q/${target.code}` }, joiner.idToken),
      "NOT_FOUND", "queue_code_invalid");
    expect((await db.doc(`rateLimits/${joiner.uid}_joinQueue`).get()).get("count")).toBe(1);
    expect(issuedTicket(await call("joinQueue", { codeOrUrl: target.code.padEnd(257) }, joiner.idToken)))
      .toMatchObject({ ticketNumber: "A-001" });
  });

  it.each([
    { action: "lookupQueue", otherAction: "joinQueue", limit: 10 },
    { action: "joinQueue", otherAction: "lookupQueue", limit: 5 },
  ] as const)(
    "charges failed $action attempts atomically and isolates Customer and action windows",
    async ({ action, otherAction, limit }) => {
      const [limited, other] = await Promise.all([customer(), customer()]);
      const target = await queue();
      const rateRef = db.doc(`rateLimits/${limited.uid}_${action}`);

      expectError(await call(action, { codeOrUrl: "invalid" }, limited.idToken),
        "NOT_FOUND", "queue_code_invalid");
      expect((await rateRef.get()).get("count")).toBe(1);

      // Put both Callable requests on the boundary of the same live window.
      // The fixed-clock Firestore tests exercise each attempt in the window.
      const windowStart = Timestamp.now();
      await rateRef.update({ count: limit - 1, windowStart, updatedAt: windowStart });
      const replies = await Promise.all([
        call(action, { codeOrUrl: "invalid" }, limited.idToken),
        call(action, { codeOrUrl: "invalid" }, limited.idToken),
      ]);
      const failed = replies.find((reply) => reply.error?.details.errorCode === "queue_code_invalid");
      const blocked = replies.find((reply) => reply.error?.details.errorCode === "rate_limited");
      expect(failed).toBeDefined();
      expect(blocked?.error?.status).toBe("RESOURCE_EXHAUSTED");
      const retryAfterSeconds = Number(blocked?.error?.details.params?.["retryAfterSeconds"]);
      expect(Number.isInteger(retryAfterSeconds)).toBe(true);
      expect(retryAfterSeconds).toBeGreaterThan(0);
      expect(retryAfterSeconds).toBeLessThanOrEqual(60);
      expect((await rateRef.get()).get("count")).toBe(limit);

      const data = { codeOrUrl: target.code };
      expect((await call(otherAction, data, limited.idToken)).result).toBeDefined();
      expect((await call(action, data, other.idToken)).result).toBeDefined();
      expect((await db.doc(`rateLimits/${limited.uid}_${otherAction}`).get()).get("count")).toBe(1);
      expect((await db.doc(`rateLimits/${other.uid}_${action}`).get()).get("count")).toBe(1);
    },
  );

  it.each([{ action: "lookupQueue", limit: 10 }, { action: "joinQueue", limit: 5 }] as const)(
    "resets the $action window at exactly 60 seconds in Firestore",
    async ({ action, limit }) => {
      const caller = await customer();
      const serviceMethod = action === "lookupQueue" ? "lookup" : "join";
      const start = Date.parse("2026-12-19T10:00:00Z");
      let now = start;
      const service = new QueueJoinService({ db, hostingOrigin: origin, now: () => new Date(now) });
      const guess = { codeOrUrl: "invalid" };
      for (let attempt = 0; attempt < limit; attempt++) {
        await expect(service[serviceMethod](caller.uid, guess)).rejects.toMatchObject({
          details: { errorCode: "queue_code_invalid" },
        });
      }
      await expect(service[serviceMethod](caller.uid, {})).rejects.toMatchObject({
        code: "invalid-argument",
        details: { errorCode: "invalid_input", params: { field: "codeOrUrl" } },
      });
      await expect(service[serviceMethod](caller.uid, guess)).rejects.toMatchObject({
        code: "resource-exhausted",
        details: { errorCode: "rate_limited", params: { retryAfterSeconds: 60 } },
      });
      now = start + 59_999;
      await expect(service[serviceMethod](caller.uid, guess)).rejects.toMatchObject({
        code: "resource-exhausted",
        details: { errorCode: "rate_limited", params: { retryAfterSeconds: 1 } },
      });
      now++;
      await expect(service[serviceMethod](caller.uid, guess)).rejects.toMatchObject({
        details: { errorCode: "queue_code_invalid" },
      });
      expect((await db.doc(`rateLimits/${caller.uid}_${action}`).get()).data()).toEqual({
        scopeId: caller.uid, action, count: 1,
        windowStart: Timestamp.fromMillis(now), updatedAt: Timestamp.fromMillis(now),
      });
    },
  );

  it("rejects stale fallback codes and QR URLs after rotation and archive before duplicate recovery", async () => {
    const [caller, holder] = await Promise.all([customer(), customer()]);
    const target = await queue();
    for (const codeOrUrl of [target.code, target.qrUrl]) {
      expect((await call("lookupQueue", { codeOrUrl }, caller.idToken)).result?.preview)
        .toMatchObject({ queueId: target.queueId });
    }
    const originalTicket = issuedTicket(await call("joinQueue", { codeOrUrl: target.code }, holder.idToken));
    const newCode = generateQueueFallbackCode();
    const newQrUrl = `${origin}/q/${newCode}`;
    const newRef = db.doc(`queueCodes/${newCode}`);
    await db.runTransaction(async (tx) => {
      await tx.get(target.codeRef);
      tx.delete(target.codeRef);
      tx.create(newRef, {
        fallbackCode: newCode, orgId: target.orgId, queueId: target.queueId, createdAt: Timestamp.now(),
      });
      tx.update(target.queueRef, { fallbackCode: newCode, qrUrl: newQrUrl, updatedAt: Timestamp.now() });
    });
    paths.push(newRef.path);
    for (const codeOrUrl of [target.code, target.qrUrl]) {
      for (const action of ["lookupQueue", "joinQueue"] as const) {
        expectError(await call(action, { codeOrUrl }, caller.idToken), "NOT_FOUND", "queue_code_invalid");
      }
    }
    for (const codeOrUrl of [newCode, newQrUrl]) {
      expect((await call("lookupQueue", { codeOrUrl }, caller.idToken)).result?.preview)
        .toMatchObject({ queueId: target.queueId });
    }
    expectError(await call("joinQueue", { codeOrUrl: target.code }, holder.idToken), "NOT_FOUND", "queue_code_invalid");
    expectError(await call("joinQueue", { codeOrUrl: newCode }, holder.idToken),
      "ALREADY_EXISTS", "already_in_queue", { existingTicketId: originalTicket.ticketId });
    const joinable = await customer();
    expect(issuedTicket(await call("joinQueue", { codeOrUrl: newCode }, joinable.idToken)))
      .toMatchObject({ ticketNumber: "A-002" });

    const archived = await queue({ status: "closed" });
    expect((await call("lookupQueue", { codeOrUrl: archived.qrUrl }, caller.idToken)).result?.preview)
      .toMatchObject({ status: "closed" });
    await db.batch().delete(archived.codeRef)
      .update(archived.queueRef, { archived: true, updatedAt: Timestamp.now() })
      .update(archived.orgRef, { activeQueueCount: 0, activePrefixes: {}, updatedAt: Timestamp.now() })
      .commit();
    for (const codeOrUrl of [archived.code, archived.qrUrl]) {
      for (const action of ["lookupQueue", "joinQueue"] as const) {
        expectError(await call(action, { codeOrUrl }, caller.idToken), "NOT_FOUND", "queue_code_invalid");
      }
    }
    expect((await archived.queueRef.get()).get("lastSequenceNumber")).toBe(0);
  });

  it("denies mappings to missing or archived Queues and soft-deleted Organizations", async () => {
    const caller = await customer();
    const [missing, archived, deleted] = await Promise.all([queue(), queue({ status: "closed" }), queue()]);
    await db.batch().delete(missing.queueRef)
      .update(archived.queueRef, { archived: true })
      .update(deleted.orgRef, { deletedAt: Timestamp.now() })
      .commit();
    for (const target of [missing, archived, deleted]) {
      for (const action of ["lookupQueue", "joinQueue"] as const) {
        expectError(await call(action, { codeOrUrl: target.code }, caller.idToken), "NOT_FOUND", "queue_code_invalid");
      }
    }
  });

  it.each([
    ["paused", "queue_paused"],
    ["draining", "queue_closed"],
    ["closed", "queue_closed"],
  ] as const)("revalidates %s status after an Open preview", async (status, errorCode) => {
    const target = await queue();
    const caller = await customer();
    expect((await call("lookupQueue", { codeOrUrl: target.code }, caller.idToken)).result?.preview)
      .toMatchObject({ status: "open" });
    await db.batch().update(target.queueRef, { status }).update(target.projectionRef, { status }).commit();
    expectError(await call("joinQueue", { codeOrUrl: target.code }, caller.idToken), "FAILED_PRECONDITION", errorCode);
    expect((await target.queueRef.get()).get("lastSequenceNumber")).toBe(0);
    expect((await target.projectionRef.get()).get("waitingTicketIds")).toEqual([]);
  });

  it("enforces a reduced cap even if no Tickets are waiting", async () => {
    const caller = await customer();
    const target = await queue({ cap: 15, seeds: Array.from({ length: 11 }, (_, index) => ({
      sequenceNumber: index + 1, status: "completed",
    })) });
    expect((await call("lookupQueue", { codeOrUrl: target.code }, caller.idToken)).result?.preview)
      .toMatchObject({ countedSessionTickets: 11, capacityCap: 15, waitingCount: 0 });
    await db.batch().update(target.queueRef, { capacityCap: 10 })
      .update(target.projectionRef, { capacityCap: 10 }).commit();
    expectError(await call("joinQueue", { codeOrUrl: target.qrUrl }, caller.idToken),
      "FAILED_PRECONDITION", "queue_capacity_reached");
    expect((await target.queueRef.get()).get("countedSessionTickets")).toBe(11);
  });

  it("returns the cooldown countdown and permits rejoin at the exact expiry", async () => {
    const caller = await customer();
    const target = await queue({ seeds: [{ sequenceNumber: 1, status: "canceled", customerUid: caller.uid }] });
    const cooldownRef = db.doc(`rejoinCooldowns/${caller.uid}_${target.queueId}`);
    paths.push(cooldownRef.path);
    const createdAt = Timestamp.now();
    const expiresAt = Timestamp.fromMillis(createdAt.toMillis() + 300_000);
    await cooldownRef.set({ uid: caller.uid, queueId: target.queueId, createdAt, expiresAt });
    const response = await call("joinQueue", { codeOrUrl: target.code }, caller.idToken);
    expectError(response, "FAILED_PRECONDITION", "rejoin_cooldown_active", { retryAfterSeconds: expect.any(Number) });
    expect(Number(response.error?.details.params?.["retryAfterSeconds"])).toBeGreaterThan(0);
    expect(Number(response.error?.details.params?.["retryAfterSeconds"])).toBeLessThanOrEqual(300);
    let now = expiresAt.toMillis() - 1;
    const service = new QueueJoinService({ db, hostingOrigin: origin, now: () => new Date(now) });
    const data = { codeOrUrl: target.code };
    await expect(service.join(caller.uid, data)).rejects.toMatchObject({
      details: { errorCode: "rejoin_cooldown_active", params: { retryAfterSeconds: 1 } },
    });
    now++;
    await expect(service.join(caller.uid, data)).resolves.toMatchObject({
      ticket: { ticketNumber: "A-002", sequenceNumber: 2 },
    });
    expect((await target.queueRef.get()).get("countedSessionTickets")).toBe(1);
    expect((await cooldownRef.get()).get("expiresAt")).toEqual(expiresAt);
  });

  it("fails closed on an Open Queue with no session", async () => {
    const caller = await customer();
    const target = await queue();
    await db.batch().update(target.queueRef, { currentSessionId: null })
      .update(target.projectionRef, { sessionId: null }).commit();
    expectError(await call("joinQueue", { codeOrUrl: target.code }, caller.idToken), "INTERNAL", "internal_error");
    expect((await target.queueRef.get()).get("lastSequenceNumber")).toBe(0);
  });

  it("serializes duplicates and recovers the lost response when full, paused and closed", async () => {
    const caller = await customer();
    const target = await queue({ cap: 10, seeds: Array.from({ length: 9 }, (_, index) => ({
      sequenceNumber: index + 1, status: "completed",
    })) });
    const request = { codeOrUrl: target.code };
    const replies = await Promise.all([0, 1, 2].map(() => call("joinQueue", request, caller.idToken)));
    const winners = replies.filter((reply) => reply.result);
    expect(winners).toHaveLength(1);
    const ticket = issuedTicket(winners[0]!);
    for (const reply of replies.filter((reply) => !reply.result)) {
      expectError(reply, "ALREADY_EXISTS", "already_in_queue", { existingTicketId: ticket.ticketId });
    }
    for (const status of ["paused", "closed"]) {
      await db.batch().update(target.queueRef, { status }).update(target.projectionRef, { status }).commit();
      expectError(await call("joinQueue", request, caller.idToken), "ALREADY_EXISTS", "already_in_queue",
        { existingTicketId: ticket.ticketId });
    }
    expect((await target.queueRef.get()).data()).toMatchObject({ lastSequenceNumber: 10, countedSessionTickets: 10 });
    expect((await target.projectionRef.get()).data()).toMatchObject({
      waitingTicketIds: [ticket.ticketId], countedSessionTickets: 10,
    });
    expect((await db.collection("tickets").where("queueId", "==", target.queueId).get()).size).toBe(10);
  });

  it("gives exactly one of several Customers the last place and leaves no orphan Tickets", async () => {
    const callers = await Promise.all([customer(), customer(), customer()]);
    const target = await queue({ cap: 10, seeds: Array.from({ length: 9 }, (_, index) => ({
      sequenceNumber: index + 1, status: "completed",
    })) });
    const replies = await Promise.all(callers.map((caller) =>
      call("joinQueue", { codeOrUrl: target.code }, caller.idToken),
    ));
    const winners = replies.filter((reply) => reply.result);
    expect(winners).toHaveLength(1);
    const ticket = issuedTicket(winners[0]!);
    expect(ticket).toMatchObject({ ticketNumber: "A-010", sequenceNumber: 10 });
    for (const reply of replies.filter((reply) => !reply.result)) {
      expectError(reply, "FAILED_PRECONDITION", "queue_capacity_reached");
    }
    const [state, projection] = await db.getAll(target.queueRef, target.projectionRef);
    expect(state?.data()).toMatchObject({ countedSessionTickets: 10, lastSequenceNumber: 10 });
    expect(projection?.data()).toMatchObject({ countedSessionTickets: 10, waitingTicketIds: [ticket.ticketId] });
    expect((await db.collection("tickets").where("queueId", "==", target.queueId).get()).size).toBe(10);
    const profiles = await db.getAll(...callers.map(({ uid }) => db.doc(`users/${uid}`)));
    expect(profiles.filter((profile) => profile.get("lastJoinAt") !== null)).toHaveLength(1);
  });

  it("serializes cross-Queue joins at three active Tickets, counting Called and Serving", async () => {
    const caller = await customer();
    const [called, serving, first, second] = await Promise.all([
      queue({ seeds: [{ sequenceNumber: 1, status: "called", customerUid: caller.uid }] }),
      queue({ seeds: [{ sequenceNumber: 1, status: "serving", customerUid: caller.uid }] }),
      queue(),
      queue(),
    ]);
    for (const existing of [called, serving]) {
      expectError(await call("joinQueue", { codeOrUrl: existing.code }, caller.idToken),
        "ALREADY_EXISTS", "already_in_queue", { existingTicketId: existing.seeded[0]?.ticketId });
    }
    const replies = await Promise.all([first, second].map((target) =>
      call("joinQueue", { codeOrUrl: target.code }, caller.idToken),
    ));
    const winners = replies.filter((reply) => reply.result);
    expect(winners).toHaveLength(1);
    expectError(replies.find((reply) => !reply.result)!, "FAILED_PRECONDITION", "active_ticket_limit_reached");
    const active = await db.collection("tickets").where("customerUid", "==", caller.uid)
      .where("status", "in", ["waiting", "called", "serving"]).orderBy("joinedAt").get();
    expect(active.docs.map((doc) => doc.id)).toEqual(expect.arrayContaining([
      called.seeded[0]?.ticketId, serving.seeded[0]?.ticketId, issuedTicket(winners[0]!).ticketId,
    ]));
    expect(active.size).toBe(3);
    const loser = replies[0]?.result ? second : first;
    expect((await loser.queueRef.get()).get("countedSessionTickets")).toBe(0);
    expect((await loser.projectionRef.get()).get("waitingTicketIds")).toEqual([]);
  });

  it("assigns unique consecutive sequences and projects opaque IDs in commit order", async () => {
    const callers = await Promise.all([customer(), customer(), customer(), customer()]);
    const target = await queue();
    const replies = await Promise.all(callers.map((caller) =>
      call("joinQueue", { codeOrUrl: target.code }, caller.idToken),
    ));
    const ordered = replies.map(issuedTicket).sort((left, right) => left.sequenceNumber - right.sequenceNumber);
    expect(ordered.map(({ ticketNumber }) => ticketNumber)).toEqual(["A-001", "A-002", "A-003", "A-004"]);
    const ids = ordered.map(({ ticketId }) => ticketId);
    expect(new Set(ids).size).toBe(4);
    expect(ids.every((id) => /^[A-Za-z0-9]{20}$/.test(id))).toBe(true);
    const tickets = await db.collection("tickets").where("queueId", "==", target.queueId).get();
    expect(tickets.docs.map((doc) => doc.id).sort()).toEqual([...ids].sort());
    expect(tickets.docs.map((doc) => doc.get("approachingAlertSent"))).toEqual([false, false, false, false]);
    expect((await target.queueRef.get()).data()).toMatchObject({ lastSequenceNumber: 4, countedSessionTickets: 4 });
    expect((await target.projectionRef.get()).data()).toMatchObject({ waitingTicketIds: ids, countedSessionTickets: 4 });
  });

  it("commits no joins using a concurrently invalidated mapping after rotation", async () => {
    const [first, second] = await Promise.all([customer(), customer()]);
    const target = await queue();
    expect((await call("lookupQueue", { codeOrUrl: target.qrUrl }, first.idToken)).result?.preview)
      .toMatchObject({ queueId: target.queueId });
    const newCode = generateQueueFallbackCode();
    const newRef = db.doc(`queueCodes/${newCode}`);
    const newQrUrl = `${origin}/q/${newCode}`;
    paths.push(newRef.path);
    const [responseOne, responseTwo] = await Promise.all([
      call("joinQueue", { codeOrUrl: target.code }, first.idToken),
      call("joinQueue", { codeOrUrl: target.qrUrl }, second.idToken),
      db.runTransaction(async (tx) => {
        await tx.get(target.codeRef);
        tx.delete(target.codeRef);
        tx.create(newRef, { fallbackCode: newCode, queueId: target.queueId, orgId: target.orgId, createdAt: Timestamp.now() });
        tx.update(target.queueRef, { fallbackCode: newCode, qrUrl: newQrUrl, updatedAt: Timestamp.now() });
      }),
    ]);
    const rotation = (await newRef.get()).createTime!;
    const tickets = await db.collection("tickets").where("queueId", "==", target.queueId).get();
    let issued = 0;
    for (const response of [responseOne, responseTwo]) {
      if (response.result) {
        const ticket = tickets.docs.find((doc) => doc.id === issuedTicket(response).ticketId);
        expect(ticket).toBeDefined();
        expect(ticket!.createTime.valueOf() < rotation.valueOf()).toBe(true);
        issued++;
      } else {
        expectError(response, "NOT_FOUND", "queue_code_invalid");
      }
    }
    expect(tickets.size).toBe(issued);
    expect((await target.projectionRef.get()).get("countedSessionTickets")).toBe(issued);
    for (const codeOrUrl of [target.code, target.qrUrl]) {
      expectError(await call("joinQueue", { codeOrUrl }, first.idToken), "NOT_FOUND", "queue_code_invalid");
    }
    const newCaller = await customer();
    expect(issuedTicket(await call("joinQueue", { codeOrUrl: newQrUrl }, newCaller.idToken)).sequenceNumber)
      .toBe(issued + 1);
  });
});
