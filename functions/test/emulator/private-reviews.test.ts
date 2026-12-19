import { randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
  type RulesTestEnvironment,
} from "@firebase/rules-unit-testing";
import { deleteApp, initializeApp, type App } from "firebase-admin/app";
import { getAuth, type Auth } from "firebase-admin/auth";
import { getFirestore, Timestamp, type Firestore } from "firebase-admin/firestore";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { executeSubmitReview } from "../../src/commands/reviews/service";
import { createStructuredLogger, getCairoDateString, type TicketStatus } from "../../src/shared";
import { assertIsolatedEmulatorEnv, type IsolatedEmulatorEnv } from "./guard";

const run = `rv${randomUUID().replaceAll("-", "")}`;
const ownerUid = `${run}-owner`;
const otherUid = `${run}-other`;
const staffUid = `${run}-staff`;
const adminUid = `${run}-admin`;
const unrelatedAdminUid = `${run}-unrelated-admin`;
const orgId = `${run}-org`;
const queueId = `${run}-queue`;
const orgName = `${run} venue`;
const queueName = `${run} counter`;
const sessionId = `${run}-session`;
const displayLabel = `${run} Customer`;
const dayMs = 86_400_000;
const password = "rv-synthetic-test-password";
const arabicComment = "م".repeat(300);

interface ReviewResult {
  readonly reviewId: string;
  readonly ticketId: string;
  readonly createdAt: string;
}

interface CallableResponse {
  readonly result?: ReviewResult;
  readonly error?: {
    readonly status: string;
    readonly details: { readonly errorCode: string; readonly params?: { readonly field: string } };
  };
}

describe("API-18 private Reviews", () => {
  let env: IsolatedEmulatorEnv;
  let app: App;
  let auth: Auth;
  let db: Firestore;
  let rules: RulesTestEnvironment;
  let ownerToken: string;
  let otherToken: string;
  let adminToken: string;
  let staffToken: string;
  let sequence = 0;
  const userIds: string[] = [];
  const docPaths = new Set<string>();

  async function createActor(uid: string, role?: "customer" | "service_provider") {
    const email = `${uid}@example.test`;
    await auth.createUser({ uid, email, password, emailVerified: true, displayName: uid });
    userIds.push(uid);
    if (role) await auth.setCustomUserClaims(uid, { role });
    const response = await fetch(
      `http://${env.auth.raw}/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=fake-emulator-key`,
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ email, password, returnSecureToken: true }),
      },
    );
    expect(response.status).toBe(200);
    return ((await response.json()) as { idToken: string }).idToken;
  }

  async function call(data: unknown, token: string | null) {
    const response = await fetch(
      `http://${env.functions.raw}/${env.projectId}/europe-west3/submitReview`,
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          ...(token === null ? {} : { Authorization: `Bearer ${token}` }),
        },
        body: JSON.stringify({ data }),
      },
    );
    return { status: response.status, ...((await response.json()) as CallableResponse) };
  }

  function trackedDoc(path: string) {
    docPaths.add(path);
    return db.doc(path);
  }

  async function seedTicket(options: {
    status?: TicketStatus;
    completedAt?: Date;
    uid?: string | null;
    isWalkIn?: boolean;
  } = {}) {
    const {
      status = "completed",
      completedAt = new Date(Date.now() - 60_000),
      uid = ownerUid,
      isWalkIn = false,
    } = options;
    const sequenceNumber = ++sequence;
    const ticketId = `${run}-ticket-${sequenceNumber}`;
    const ticketNumber = `RV-${String(sequenceNumber).padStart(3, "0")}`;
    const joinedAt = new Date(completedAt.getTime() - 180_000);
    const called = !["waiting", "canceled"].includes(status);
    const served = ["serving", "completed", "completed_auto_closed"].includes(status);
    const completed = status === "completed" || status === "completed_auto_closed";
    const finalized = completed || status === "missed" || status === "canceled";
    const ticket = trackedDoc(`tickets/${ticketId}`);
    await ticket.set({
      ticketId, queueId, orgId, sessionId, ticketNumber, sequenceNumber, isWalkIn, status,
      orgNameAr: orgName, orgNameEn: orgName, queueNameAr: queueName, queueNameEn: queueName,
      customerUid: uid,
      displayLabel: uid === null ? (isWalkIn ? null : "Deleted User") : displayLabel,
      joinedAt,
      calledAt: called ? new Date(completedAt.getTime() - 120_000) : null,
      graceExpiresAt: status === "called" ? completedAt : null,
      servingStartedAt: served ? new Date(completedAt.getTime() - 60_000) : null,
      completedAt: completed ? completedAt : null,
      finalizedAt: finalized ? completedAt : null,
      waitDurationSeconds: served ? 120 : null,
      serviceDurationSeconds: status === "completed" ? 60 : null,
      reviewed: false,
      callNonce: status === "called" ? randomUUID() : null,
      approachingAlertSent: false,
      statsDateCairo: getCairoDateString(joinedAt),
      purgeAt: finalized ? new Date(completedAt.getTime() + 365 * dayMs) : null,
    });
    return { ticket, ticketId, ticketNumber };
  }

  function reviewsFor(ticketId: string) {
    return db.collection("reviews").where("ticketId", "==", ticketId).get();
  }

  async function expectRejected(
    ticketId: string,
    data: unknown,
    token: string | null,
    status: number,
    errorCode: string,
    field?: string,
  ) {
    const ref = db.doc(`tickets/${ticketId}`);
    const before = (await ref.get()).data();
    const result = await call(data, token);
    expect(result.status).toBe(status);
    expect(result.error?.details).toEqual({ errorCode, ...(field ? { params: { field } } : {}) });
    expect(result.result).toBeUndefined();
    expect((await ref.get()).data()).toEqual(before);
    expect((await reviewsFor(ticketId)).empty).toBe(true);
  }

  beforeAll(async () => {
    env = assertIsolatedEmulatorEnv();
    app = initializeApp({ projectId: env.projectId }, run);
    auth = getAuth(app);
    db = getFirestore(app);
    [rules, ownerToken, otherToken, adminToken, staffToken] = await Promise.all([
      initializeTestEnvironment({
        projectId: env.projectId,
        firestore: {
          host: env.firestore.host,
          port: env.firestore.port,
          rules: readFileSync(resolve(process.cwd(), "../firebase/firestore.rules"), "utf8"),
        },
      }),
      createActor(ownerUid, "customer"),
      createActor(otherUid, "customer"),
      createActor(adminUid, "service_provider"),
      createActor(staffUid, "service_provider"),
    ]);

    const unrelatedOrgId = `${run}-unrelated-org`;
    const staffPath = `staffMembers/${orgId}_${staffUid}`;
    const now = new Date();
    await rules.withSecurityRulesDisabled(async (context) => {
      const firestore = context.firestore();
      const batch = firestore.batch();
      for (const [id, uid] of [[orgId, adminUid], [unrelatedOrgId, unrelatedAdminUid]] as const) {
        const path = `organizations/${id}`;
        docPaths.add(path);
        batch.set(firestore.doc(path), {
          orgId: id, adminUid: uid, nameAr: id, nameEn: id, category: "clinic",
          activeQueueCount: 0, staffCount: id === orgId ? 1 : 0, activePrefixes: {},
          deletedAt: null, purgeChildrenAt: null, createdAt: now, updatedAt: now,
        });
      }
      docPaths.add(staffPath);
      batch.set(firestore.doc(staffPath), {
        orgId, uid: staffUid, displayName: staffUid, memberRole: "staff",
        assignedQueueIds: [], joinedAt: now, updatedAt: now,
      });
      await batch.commit();
    });
  }, 90_000);

  afterAll(async () => {
    try {
      if (db) {
        const reviews = await db.collection("reviews").where("orgId", "==", orgId).get();
        const batch = db.batch();
        reviews.docs.forEach(({ ref }) => batch.delete(ref));
        docPaths.forEach((path) => batch.delete(db.doc(path)));
        await batch.commit();
      }
      if (userIds.length > 0) await auth.deleteUsers(userIds);
    } finally {
      await rules?.cleanup();
      if (app) await deleteApp(app);
    }
  });

  it("writes only DB-13 and the reviewed flag using the Ticket's visit references", async () => {
    const { ticket, ticketId, ticketNumber } = await seedTicket();
    const before = (await ticket.get()).data();
    const projection = trackedDoc(`publicQueueProjections/${queueId}`);
    await projection.set({
      queueId, orgId, orgNameAr: orgName, orgNameEn: orgName, queueNameAr: queueName,
      queueNameEn: queueName, status: "open", sessionId, effectiveAvgServiceMinutes: 5,
      capacityCap: null, countedSessionTickets: 1, waitingTicketIds: [],
      nowServingNumber: null, activeTicketStatus: null, updatedAt: Timestamp.now(),
    });
    const projectionBefore = await projection.get();

    const response = await call({
      ticketId, rating: 5, comment: ` \n${arabicComment}\t `,
      orgId: `${run}-spoof-org`, queueId: `${run}-spoof-queue`,
      ticketNumber: "ZZ-999", customerUid: otherUid, createdAt: "2000-01-01T00:00:00Z",
    }, ownerToken);

    expect(response.status).toBe(200);
    const reviews = await reviewsFor(ticketId);
    expect(reviews.size).toBe(1);
    const [review] = reviews.docs;
    const stored = review!.data();
    expect(review!.id).toMatch(/^[A-Za-z0-9]{20}$/);
    expect(stored).toEqual({
      reviewId: review!.id, ticketId, ticketNumber, orgId, queueId, rating: 5,
      comment: arabicComment, createdAt: expect.any(Timestamp),
    });
    expect(response.result).toEqual({
      reviewId: review!.id, ticketId,
      createdAt: expect.stringMatching(/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/),
    });
    expect(Date.parse(response.result!.createdAt) / 1000).toBe((stored.createdAt as Timestamp).seconds);
    expect((await ticket.get()).data()).toEqual({ ...before, reviewed: true });
    expect((await projection.get()).updateTime?.isEqual(projectionBefore.updateTime!)).toBe(true);
    expect((await projection.get()).data()).toEqual(projectionBefore.data());
  });

  it.each([
    { label: "omitted", input: {}, stored: null },
    { label: "null", input: { comment: null }, stored: null },
    { label: "one character after trimming", input: { comment: " \nم\t " }, stored: "م" },
  ])("accepts a rating of one and a comment that is $label", async ({ input, stored }) => {
    const { ticket, ticketId } = await seedTicket();
    const response = await call({ ticketId, rating: 1, ...input }, ownerToken);
    expect(response.status).toBe(200);
    const reviews = await reviewsFor(ticketId);
    expect(reviews.size).toBe(1);
    expect(reviews.docs[0]?.data()).toMatchObject({ rating: 1, comment: stored });
    expect((await ticket.get()).get("reviewed")).toBe(true);
  });

  it("rejects unauthenticated, revoked, pre-role, Staff, Admin and foreign callers", async () => {
    const revokedUid = `${run}-revoked`;
    const revokedToken = await createActor(revokedUid, "customer");
    const noRoleToken = await createActor(`${run}-pre-role`);
    const { ticketId } = await seedTicket();
    const data = { ticketId, rating: 4 };
    await expectRejected(ticketId, data, null, 401, "unauthenticated");
    await expectRejected(ticketId, data, noRoleToken, 403, "forbidden_role");
    await expectRejected(ticketId, data, staffToken, 403, "forbidden_role");
    await expectRejected(ticketId, data, adminToken, 403, "forbidden_role");
    await expectRejected(ticketId, { ...data, customerUid: ownerUid }, otherToken, 404, "not_found");

    // Revocation must advance past the token's whole-second auth_time.
    await new Promise((resolve) => setTimeout(resolve, 1100));
    await auth.revokeRefreshTokens(revokedUid);
    const revoked = await seedTicket({ uid: revokedUid });
    await expectRejected(revoked.ticketId, { ticketId: revoked.ticketId, rating: 4 },
      revokedToken, 401, "unauthenticated");
  });

  it("returns not_found for missing, anonymized and Walk-in Tickets", async () => {
    const missing = `${run}-missing`;
    const anonymized = await seedTicket({ uid: null });
    const walkIn = await seedTicket({ uid: null, isWalkIn: true });
    for (const ticketId of [missing, anonymized.ticketId, walkIn.ticketId]) {
      await expectRejected(ticketId, { ticketId, rating: 4 }, ownerToken, 404, "not_found");
    }
  });

  it.each(["waiting", "called", "serving", "completed_auto_closed", "missed", "canceled"] as const)(
    "rejects a %s Ticket without writes",
    async (status) => {
      const { ticketId } = await seedTicket({ status });
      await expectRejected(ticketId, { ticketId, rating: 4 }, ownerToken, 400, "invalid_ticket_state");
    },
  );

  it("rejects malformed payloads, Ticket IDs, ratings and comments without writes", async () => {
    const { ticketId } = await seedTicket();
    for (const data of [null, [], "rv malformed payload", 4]) {
      await expectRejected(ticketId, data, ownerToken, 400, "invalid_input", "data");
    }
    for (const badId of [undefined, "", "nested/ticket", null]) {
      await expectRejected(ticketId, { ticketId: badId, rating: 4 }, ownerToken, 400, "invalid_input", "ticketId");
    }
    for (const rating of [undefined, 0, 6, 2.5, "3", null]) {
      await expectRejected(ticketId, { ticketId, rating }, ownerToken, 400, "invalid_input", "rating");
    }
    for (const comment of ["", " \n\t ", ` ${arabicComment}م\t `, 5]) {
      await expectRejected(ticketId, { ticketId, rating: 4, comment }, ownerToken, 400, "invalid_input", "comment");
    }
  });

  it("accepts just inside the review window and rejects just outside it through the Callable", async () => {
    const inside = await seedTicket({ completedAt: new Date(Date.now() - dayMs + 60_000) });
    expect((await call({ ticketId: inside.ticketId, rating: 3 }, ownerToken)).status).toBe(200);
    expect((await inside.ticket.get()).get("reviewed")).toBe(true);
    expect((await reviewsFor(inside.ticketId)).size).toBe(1);

    const outside = await seedTicket({ completedAt: new Date(Date.now() - dayMs - 60_000) });
    await expectRejected(outside.ticketId, { ticketId: outside.ticketId, rating: 3 },
      ownerToken, 400, "review_window_expired");
  });

  it("accepts exactly 24 hours and rejects one millisecond and one second beyond", async () => {
    const completedAt = new Date("2026-12-18T12:34:56.789Z");
    const submitAt = (ticketId: string, now: string) => executeSubmitReview({
      db, logger: createStructuredLogger(), now: () => new Date(now),
    }, ownerUid, { ticketId, rating: 3 });
    const exact = await seedTicket({ completedAt });
    const response = await submitAt(exact.ticketId, "2026-12-19T12:34:56.789Z");
    expect((await exact.ticket.get()).get("reviewed")).toBe(true);
    const committed = await reviewsFor(exact.ticketId);
    expect(committed.size).toBe(1);
    expect(response).toEqual({
      reviewId: committed.docs[0]?.id, ticketId: exact.ticketId, createdAt: "2026-12-19T12:34:56Z",
    });
    expect(committed.docs[0]?.get("createdAt")).toEqual(Timestamp.fromDate(new Date("2026-12-19T12:34:56.789Z")));

    await expect(submitAt(exact.ticketId, "2026-12-19T12:34:56.790Z")).rejects.toMatchObject({
      details: { errorCode: "review_already_submitted" },
    });
    expect((await reviewsFor(exact.ticketId)).size).toBe(1);

    for (const time of ["2026-12-19T12:34:56.790Z", "2026-12-19T12:34:57.789Z"]) {
      const outside = await seedTicket({ completedAt });
      await expect(submitAt(outside.ticketId, time)).rejects.toMatchObject({
        details: { errorCode: "review_window_expired" },
      });
      expect((await outside.ticket.get()).get("reviewed")).toBe(false);
      expect((await reviewsFor(outside.ticketId)).empty).toBe(true);
    }
  });

  it("reports corrupt completedAt as internal_error without writes", async () => {
    const { ticket, ticketId } = await seedTicket();
    for (const invalid of [null, "2026-12-19T10:00:00Z"]) {
      await ticket.update({ completedAt: invalid });
      await expectRejected(ticketId, { ticketId, rating: 4 }, ownerToken, 500, "internal_error");
    }
  });

  it("reports non-string orgId as internal_error without writes", async () => {
    const { ticket, ticketId } = await seedTicket();
    await ticket.update({ orgId: 49 });
    await expectRejected(ticketId, { ticketId, rating: 4 }, ownerToken, 500, "internal_error");
  });

  it("serializes concurrent duplicate submissions and preserves the winning Review on replay", async () => {
    const { ticket, ticketId } = await seedTicket();
    const ratings = [1, 1, 4, 5];
    const responses = await Promise.all(ratings.map((rating) => call({ ticketId, rating }, ownerToken)));
    const successes = responses.filter(({ status }) => status === 200);
    expect(successes).toHaveLength(1);
    for (const failure of responses.filter(({ status }) => status !== 200)) {
      expect(failure.status).toBe(409);
      expect(failure.error?.details).toEqual({ errorCode: "review_already_submitted" });
    }

    const reviews = await reviewsFor(ticketId);
    expect(reviews.size).toBe(1);
    const [saved] = reviews.docs;
    const winningRating = ratings[responses.findIndex(({ status }) => status === 200)];
    expect(saved!.id).toBe(successes[0]?.result?.reviewId);
    expect(saved!.get("rating")).toBe(winningRating);
    const beforeReplay = await ticket.get();
    expect(beforeReplay.get("reviewed")).toBe(true);

    for (const data of [{ ticketId, rating: winningRating }, { ticketId, rating: 2, comment: "rv replay comment" }]) {
      const replay = await call(data, ownerToken);
      expect(replay.status).toBe(409);
      expect(replay.error?.details).toEqual({ errorCode: "review_already_submitted" });
    }
    const afterReplay = await reviewsFor(ticketId);
    expect(afterReplay.size).toBe(1);
    expect(afterReplay.docs[0]?.data()).toEqual(saved!.data());
    expect(afterReplay.docs[0]?.updateTime.isEqual(saved!.updateTime)).toBe(true);
    expect((await ticket.get()).updateTime?.isEqual(beforeReplay.updateTime!)).toBe(true);
  }, 120_000);

  it("allows only the owning Organization Admin to get and list the committed Review and denies all client writes", async () => {
    const { ticketId } = await seedTicket();
    const response = await call({ ticketId, rating: 4, comment: "rv private feedback" }, ownerToken);
    expect(response.status).toBe(200);
    const reviewId = response.result!.reviewId;
    const reviewPath = `reviews/${reviewId}`;
    const admin = rules.authenticatedContext(adminUid, { role: "service_provider" }).firestore();
    const disallowed = [
      rules.authenticatedContext(staffUid, { role: "service_provider" }),
      rules.authenticatedContext(ownerUid, { role: "customer" }),
      rules.authenticatedContext(otherUid, { role: "customer" }),
      rules.authenticatedContext(unrelatedAdminUid, { role: "service_provider" }),
      rules.unauthenticatedContext(),
    ].map((actor) => actor.firestore());

    const review = await assertSucceeds(admin.doc(reviewPath).get());
    expect(review.get("comment")).toBe("rv private feedback");
    const listing = await assertSucceeds(
      admin.collection("reviews").where("orgId", "==", orgId).orderBy("createdAt", "desc").limit(20).get(),
    );
    expect(listing.docs.map((doc) => doc.id)).toContain(reviewId);
    for (const actor of disallowed) {
      await assertFails(actor.doc(reviewPath).get());
      await assertFails(actor.collection("reviews").where("orgId", "==", orgId).get());
    }
    for (const actor of [admin, ...disallowed]) {
      const newId = `${run}-client-review`;
      docPaths.add(`reviews/${newId}`);
      await assertFails(actor.doc(`reviews/${newId}`).set({ ...review.data(), reviewId: newId }));
      await assertFails(actor.doc(reviewPath).update({ comment: "rv client edit" }));
      await assertFails(actor.doc(reviewPath).delete());
    }
    expect((await db.doc(reviewPath).get()).get("comment")).toBe("rv private feedback");
    expect((await reviewsFor(ticketId)).size).toBe(1);
  });
});
