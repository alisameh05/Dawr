import { deleteApp, initializeApp, type App } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { getFirestore, Timestamp, type DocumentReference } from "firebase-admin/firestore";
import { afterAll, afterEach, beforeAll, expect, it } from "vitest";
import type { Ev03ApproachingTurnCandidate } from "../../src/commands/account/types";
import { executeCancelTicket } from "../../src/commands/ticket-cancellation/service";
import { createStructuredLogger, type StructuredLogEntry } from "../../src/shared";
import { assertIsolatedEmulatorEnv, type IsolatedEmulatorEnv } from "./guard";
import { TcFixtures, tcId, tcStatsDay } from "./tc-fixtures";

let env: IsolatedEmulatorEnv;
let app: App;
let fixtures: TcFixtures;

beforeAll(() => {
  env = assertIsolatedEmulatorEnv();
  app = initializeApp({ projectId: env.projectId }, tcId());
  fixtures = new TcFixtures(getFirestore(app), getAuth(app), env);
});

afterEach(async () => fixtures?.cleanup());
afterAll(async () => {
  if (app) {
    await deleteApp(app);
  }
});

async function cancel(data: unknown, idToken?: string) {
  const response = await fetch(
    `http://${env.functions.raw}/${env.projectId}/europe-west3/cancelTicket`,
    {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        ...(idToken ? { Authorization: `Bearer ${idToken}` } : {}),
      },
      body: JSON.stringify({ data }),
    },
  );
  if (response.headers.get("content-type")?.includes("application/json") !== true) {
    throw new Error(`cancelTicket Callable unavailable (HTTP ${response.status})`);
  }
  const body = (await response.json()) as {
    result?: { ticket: Record<string, unknown>; cooldownUntil: string };
    error?: { status: string; details?: { errorCode: string; params?: unknown } };
  };
  return { httpStatus: response.status, ...body };
}

it("cancels an owned Waiting Ticket and releases capacity without reordering or exposing identity", async () => {
  const owner = await fixtures.customer();
  const { queue, projection, tickets, stats, cooldown } = await fixtures.queue(
    [{ uid: tcId() }, { uid: owner.uid }, { uid: tcId() }],
    { count: 10 },
  );
  const [first, target, last] = tickets;
  const result = await cancel({ ticketId: ` ${target!.ref.id} ` }, owner.idToken);
  expect(result.httpStatus).toBe(200);
  const finalization = result.result?.ticket["finalizedAt"];
  expect(finalization).toMatch(/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/);
  const { callNonce, approachingAlertSent, statsDateCairo, purgeAt, ...wireFields } = target!.data;
  expect(result.result?.ticket).toEqual({
    ...wireFields,
    status: "canceled",
    joinedAt: "2026-12-17T21:59:00Z",
    finalizedAt: finalization,
  });
  const persisted = (await target!.ref.get()).data()!;
  expect(persisted).toMatchObject({
    status: "canceled", callNonce, approachingAlertSent, statsDateCairo,
    joinedAt: target!.data.joinedAt, sequenceNumber: 2, ticketNumber: "A-002",
  });
  expect(persisted["purgeAt"]).not.toEqual(purgeAt);
  expect(persisted["purgeAt"].toMillis() - persisted["finalizedAt"].toMillis())
    .toBe(365 * 86_400_000);
  expect((await queue.get()).data()).toMatchObject({
    countedSessionTickets: 9, lastSequenceNumber: 10, status: "open",
  });
  const publicData = (await projection.get()).data()!;
  expect(publicData).toMatchObject({
    countedSessionTickets: 9, waitingTicketIds: [first!.ref.id, last!.ref.id],
  });
  expect(JSON.stringify(publicData)).not.toContain(owner.uid);
  expect(publicData).not.toHaveProperty("customerUid");
  expect(publicData).not.toHaveProperty("displayLabel");
  const cooldownData = (await cooldown(owner.uid).get()).data()!;
  expect(cooldownData["createdAt"]).toEqual(persisted["finalizedAt"]);
  expect(cooldownData["expiresAt"].toMillis() - cooldownData["createdAt"].toMillis()).toBe(300_000);
  expect(Date.parse(result.result!.cooldownUntil) - Date.parse(String(finalization))).toBe(300_000);
  expect((await stats.get()).get("canceledCount")).toBe(1);
});

async function snapshot(refs: readonly DocumentReference[]) {
  return Promise.all(refs.map(async (ref) => (await ref.get()).data()));
}

function expectDenial(
  result: Awaited<ReturnType<typeof cancel>>,
  httpStatus: number,
  status: string,
  errorCode: string,
  params?: Record<string, unknown>,
) {
  expect(result.httpStatus).toBe(httpStatus);
  expect(result.error?.status).toBe(status);
  expect(result.error?.details).toEqual({
    errorCode,
    ...(params === undefined ? {} : { params }),
  });
}

it("rejects unauthenticated, wrong-role, revoked, and stale live authorizations without writes", async () => {
  const owner = await fixtures.customer();
  const provider = await fixtures.customer("service_provider");
  const preRole = await fixtures.customer(null);
  const { tickets, queue, projection, stats, cooldown } = await fixtures.queue([{ uid: owner.uid }]);
  const ref = tickets[0]!.ref;
  const refs = [ref, queue, projection, stats, cooldown(owner.uid)];
  const before = await snapshot(refs);
  const data = { ticketId: ref.id };
  expectDenial(await cancel(data), 401, "UNAUTHENTICATED", "unauthenticated");
  expectDenial(await cancel(data, provider.idToken), 403, "PERMISSION_DENIED", "forbidden_role");
  expectDenial(await cancel(data, preRole.idToken), 403, "PERMISSION_DENIED", "forbidden_role");
  const profile = fixtures.doc(`users/${owner.uid}`);
  await profile.update({ role: "service_provider" });
  expectDenial(await cancel(data, owner.idToken), 403, "PERMISSION_DENIED", "forbidden_role");
  await profile.delete();
  expectDenial(await cancel(data, owner.idToken), 404, "NOT_FOUND", "not_found");
  // Auth revocation is recorded at second precision. Earlier denials may finish in the same second.
  await new Promise<void>((resolve) => setTimeout(resolve, 1_100));
  await getAuth(app).revokeRefreshTokens(owner.uid);
  expectDenial(await cancel(data, owner.idToken), 401, "UNAUTHENTICATED", "unauthenticated");
  expect(await snapshot(refs)).toEqual(before);
});

it("validates ticketId and makes missing, foreign, and Walk-in Tickets indistinguishable", async () => {
  const owner = await fixtures.customer();
  const foreignUid = tcId();
  const { tickets, queue, projection, stats, cooldown } = await fixtures.queue([
    { uid: foreignUid }, { uid: null, isWalkIn: true },
  ]);
  const refs = [queue, projection, stats, cooldown(owner.uid), cooldown(foreignUid), ...tickets.map(({ ref }) => ref)];
  const before = await snapshot(refs);
  for (const data of [{}, { ticketId: null }, { ticketId: "tc/invalid" }]) {
    expectDenial(await cancel(data, owner.idToken), 400, "INVALID_ARGUMENT", "invalid_input", { field: "ticketId" });
  }
  expectDenial(await cancel([], owner.idToken), 400, "INVALID_ARGUMENT", "invalid_input", { field: "data" });
  for (const ticketId of [tcId(), ...tickets.map(({ ref }) => ref.id)]) {
    expectDenial(
      await cancel({ ticketId, uid: foreignUid, customerUid: foreignUid, role: "customer" }, owner.idToken),
      404, "NOT_FOUND", "not_found",
    );
  }
  expect(await snapshot(refs)).toEqual(before);
});

it("distinguishes Serving from every terminal state and leaves denied state intact", async () => {
  const owner = await fixtures.customer();
  const { tickets, queue, projection, stats, cooldown } = await fixtures.queue(
    (["serving", "completed", "completed_auto_closed", "missed", "canceled"] as const)
      .map((status) => ({ uid: owner.uid, status })),
  );
  const refs = [queue, projection, stats, cooldown(owner.uid), ...tickets.map(({ ref }) => ref)];
  const before = await snapshot(refs);
  for (const { ref, data } of tickets) {
    expectDenial(
      await cancel({ ticketId: ref.id }, owner.idToken),
      400, "FAILED_PRECONDITION", data.status === "serving" ? "ticket_already_serving" : "invalid_ticket_state",
    );
  }
  expect(await snapshot(refs)).toEqual(before);
});

it("returns internal_error without a partial cancellation if the queue projection is missing", async () => {
  const owner = await fixtures.customer();
  const { tickets, queue, projection, stats, cooldown } = await fixtures.queue([{ uid: owner.uid }]);
  const ticket = tickets[0]!.ref;
  await projection.delete();
  const refs = [ticket, queue, projection, stats, cooldown(owner.uid)];
  const before = await snapshot(refs);
  expectDenial(await cancel({ ticketId: ticket.id }, owner.idToken), 500, "INTERNAL", "internal_error");
  expect(await snapshot(refs)).toEqual(before);
});

it("returns internal_error without writes when the Queue status is corrupt", async () => {
  const owner = await fixtures.customer();
  const q = await fixtures.queue([{ uid: owner.uid }]);
  const ticket = q.tickets[0]!.ref;
  await q.queue.update({ status: "tc-invalid-status" });
  const refs = [ticket, q.queue, q.projection, q.stats, q.cooldown(owner.uid)];
  const before = await snapshot(refs);
  expectDenial(await cancel({ ticketId: ticket.id }, owner.idToken), 500, "INTERNAL", "internal_error");
  expect(await snapshot(refs)).toEqual(before);
});

it.each([
  ["waiting", "final", "closed"],
  ["waiting", "non-final", "draining"],
  ["called", "final", "closed"],
  ["called", "non-final", "draining"],
] as const)("handles a %s %s Draining departure and leaves the Queue %s", async (status, departure, nextStatus) => {
  const owner = await fixtures.customer();
  const { queue, projection, tickets } = await fixtures.queue(
    [
      { uid: owner.uid, status },
      ...(departure === "non-final"
        ? [{ uid: tcId(), status: status === "waiting" ? "serving" as const : "waiting" as const }]
        : []),
    ],
    { status: "draining" },
  );
  const [target, remaining] = tickets;
  const response = await cancel({ ticketId: target!.ref.id }, owner.idToken);
  expect(response.httpStatus).toBe(200);
  expect(response.result?.ticket).toMatchObject({
    status: "canceled",
    calledAt: status === "called" ? "2026-12-17T21:59:30Z" : null,
    graceExpiresAt: null,
  });
  const finalized = (await target!.ref.get()).data()!;
  expect(finalized).toMatchObject({ status: "canceled", callNonce: null, graceExpiresAt: null });
  if (status === "called") {
    expect(target!.data.callNonce).toBeTypeOf("string");
    expect(finalized["callNonce"]).not.toBe(target!.data.callNonce);
    expect(finalized["calledAt"]).toEqual(target!.data.calledAt);
  }
  const stillServing = remaining?.data.status === "serving";
  const updatedAt = finalized["finalizedAt"] as Timestamp;
  const count = departure === "final" ? 0 : 1;
  expect((await queue.get()).data()).toMatchObject({
    status: nextStatus, updatedAt, countedSessionTickets: count,
    activeTicketId: stillServing ? remaining.ref.id : null,
    activeTicketNumber: stillServing ? "A-002" : null,
    activeTicketStatus: stillServing ? "serving" : null,
  });
  expect((await projection.get()).data()).toMatchObject({
    status: nextStatus, updatedAt, countedSessionTickets: count,
    nowServingNumber: stillServing ? "A-002" : null,
    activeTicketStatus: stillServing ? "serving" : null,
    waitingTicketIds: remaining?.data.status === "waiting" ? [remaining.ref.id] : [],
  });
});

const tcAfterMidnight = new Date("2026-12-17T22:01:00Z");

function recordingService(at = tcAfterMidnight, fail = false) {
  const handoffs: (readonly Ev03ApproachingTurnCandidate[])[] = [];
  const observed: unknown[] = [];
  const logs: StructuredLogEntry[] = [];
  return {
    handoffs,
    observed,
    logs,
    run(uid: string, ticketId: string) {
      return executeCancelTicket({
        db: fixtures.db,
        now: () => at,
        logger: createStructuredLogger({ sink: (entry) => logs.push(entry) }),
        async onApproachingTurnEligible(candidates) {
          handoffs.push(candidates);
          for (const { ticketId } of candidates) {
            observed.push((await fixtures.db.doc(`tickets/${ticketId}`).get()).get("approachingAlertSent"));
          }
          if (fail) {
            throw new Error("tc synthetic dispatcher failure");
          }
        },
      }, { uid, role: "customer" }, { ticketId });
    },
  };
}

it("writes the complete join-day stats bucket across Cairo midnight and scopes the cooldown to one Queue", async () => {
  const owner = await fixtures.customer();
  const q = await fixtures.queue([{ uid: owner.uid }]);
  const other = await fixtures.queue([]);
  const old = { uid: owner.uid, queueId: other.queueId, createdAt: Timestamp.fromMillis(0), expiresAt: Timestamp.fromMillis(300_000) };
  await other.cooldown(owner.uid).set(old);
  await q.cooldown(owner.uid).set({ ...old, queueId: q.queueId });
  const { run } = recordingService();
  const result = await run(owner.uid, q.tickets[0]!.ref.id);
  expect(result.cooldownUntil).toBe("2026-12-17T22:06:00Z");
  expect(result.ticket.finalizedAt).toBe("2026-12-17T22:01:00Z");
  expect((await q.cooldown(owner.uid).get()).data()).toEqual({
    uid: owner.uid,
    queueId: q.queueId,
    createdAt: Timestamp.fromDate(tcAfterMidnight),
    expiresAt: Timestamp.fromDate(new Date("2026-12-17T22:06:00Z")),
  });
  expect((await other.cooldown(owner.uid).get()).data()).toEqual(old);
  expect((await q.stats.get()).data()).toEqual({
    orgId: q.orgId, queueId: q.queueId, dateCairo: tcStatsDay,
    canceledCount: 1, completedCount: 0, autoClosedCount: 0, missedCount: 0,
    totalWaitSeconds: 0, waitSampleCount: 0, totalValidServiceSeconds: 0, validServiceSampleCount: 0,
    hourlyCounts: {},
    staffReadableUntil: Timestamp.fromDate(new Date("2026-12-17T22:00:00Z")),
    purgeAt: Timestamp.fromDate(new Date("2027-12-17T22:00:00Z")),
    updatedAt: Timestamp.fromDate(tcAfterMidnight),
  });
  expect((await fixtures.doc(`dailyQueueStats/${q.queueId}_2026-12-18`).get()).exists).toBe(false);
});

it("increments only the new Cairo stats bucket for a Ticket joined exactly at midnight", async () => {
  const owner = await fixtures.customer();
  const q = await fixtures.queue([{ uid: owner.uid }]);
  const ticket = q.tickets[0]!.ref;
  const midnight = "2026-12-17T22:00:00Z";
  const newDay = "2026-12-18";
  await ticket.update({ joinedAt: Timestamp.fromDate(new Date(midnight)), statsDateCairo: newDay });
  const newStats = fixtures.doc(`dailyQueueStats/${q.queueId}_${newDay}`);

  const result = await recordingService().run(owner.uid, ticket.id);
  expect(result.ticket.joinedAt).toBe(midnight);
  expect((await newStats.get()).data()).toMatchObject({ dateCairo: newDay, canceledCount: 1 });
  expect((await q.stats.get()).exists).toBe(false);
});

it("keeps the current session capacity and sequence when canceling a Ticket from a prior session", async () => {
  const owner = await fixtures.customer();
  const { tickets, queue, projection } = await fixtures.queue(
    [{ uid: owner.uid, priorSession: true }],
    { count: 5 },
  );
  expect((await cancel({ ticketId: tickets[0]!.ref.id }, owner.idToken)).httpStatus).toBe(200);
  expect((await queue.get()).data()).toMatchObject({ countedSessionTickets: 5, lastSequenceNumber: 5 });
  expect((await projection.get()).data()).toMatchObject({ countedSessionTickets: 5, waitingTicketIds: [] });
});

it("commits a single repeated Callable cancellation, one cooldown, one stats increment, and one strict crossing", async () => {
  const owner = await fixtures.customer();
  const q = await fixtures.queue([
    { uid: owner.uid }, { uid: tcId() }, { uid: tcId() }, { uid: tcId() },
  ], { count: 10, threshold: 1 });
  const [target, near, crossing, far] = q.tickets;
  const seededStats = {
    queueId: q.queueId, orgId: q.orgId, dateCairo: tcStatsDay,
    completedCount: 2, autoClosedCount: 0, missedCount: 1, canceledCount: 3,
    totalWaitSeconds: 120, waitSampleCount: 2, totalValidServiceSeconds: 240, validServiceSampleCount: 2,
    hourlyCounts: { "23": 2 },
    staffReadableUntil: Timestamp.fromDate(new Date("2026-12-17T22:00:00Z")),
    purgeAt: Timestamp.fromDate(new Date("2027-12-17T22:00:00Z")),
  };
  await q.stats.set({ ...seededStats, updatedAt: target!.data.joinedAt });
  const attempts = await Promise.allSettled(
    Array.from({ length: 3 }, () => cancel({ ticketId: target!.ref.id }, owner.idToken)),
  );
  const responses = attempts.map((attempt) => {
    if (attempt.status === "rejected") {
      throw attempt.reason;
    }
    return attempt.value;
  });
  expect(responses.filter(({ httpStatus }) => httpStatus === 200)).toHaveLength(1);
  for (const loss of responses.filter(({ httpStatus }) => httpStatus !== 200)) {
    expectDenial(loss, 400, "FAILED_PRECONDITION", "invalid_ticket_state");
  }
  const finalizedAt = (await target!.ref.get()).get("finalizedAt") as Timestamp;
  const cooldown = q.cooldown(owner.uid);
  const matchingCooldowns = await fixtures.db.collection("rejoinCooldowns")
    .where("uid", "==", owner.uid).get();
  expect(matchingCooldowns.docs.map(({ id }) => id)).toEqual([cooldown.id]);
  expect((await cooldown.get()).get("createdAt")).toEqual(finalizedAt);
  expect((await q.stats.get()).data()).toEqual({ ...seededStats, canceledCount: 4, updatedAt: finalizedAt });
  expect((await q.queue.get()).data()).toMatchObject({ countedSessionTickets: 9, lastSequenceNumber: 10 });
  expect((await q.projection.get()).data()).toMatchObject({
    countedSessionTickets: 9, waitingTicketIds: [near!.ref.id, crossing!.ref.id, far!.ref.id],
  });
  expect(await Promise.all([near, crossing, far].map(async (candidate) =>
    (await candidate!.ref.get()).get("approachingAlertSent"),
  ))).toEqual([false, true, false]);
});

it.each(["prior alert", "no crossing", "Walk-in crossing"] as const)("skips an EV-03 handoff for %s", async (reason) => {
  const owner = await fixtures.customer();
  const crossingIsWalkIn = reason === "Walk-in crossing";
  const alreadySent = reason === "prior alert";
  const q = await fixtures.queue([
    { uid: tcId() },
    { uid: reason === "no crossing" ? tcId() : owner.uid },
    {
      uid: reason === "no crossing" ? owner.uid : crossingIsWalkIn ? null : tcId(),
      isWalkIn: crossingIsWalkIn,
      alerted: alreadySent,
    },
  ], { threshold: 1 });
  const { run, handoffs } = recordingService();
  const selected = q.tickets.find(({ data }) => data.customerUid === owner.uid)!;
  await run(owner.uid, selected.ref.id);
  expect(handoffs).toEqual([]);
  expect((await q.tickets[0]!.ref.get()).get("approachingAlertSent")).toBe(false);
  expect((await q.tickets[2]!.ref.get()).get("approachingAlertSent")).toBe(alreadySent);
});

it("hands off a Called departure's crossing after commit and keeps cancellation after a dispatcher failure", async () => {
  const owner = await fixtures.customer();
  const q = await fixtures.queue([
    { uid: owner.uid, status: "called" }, { uid: tcId() }, { uid: tcId() },
  ], { threshold: 1 });
  const [target, alreadyNear, crossing] = q.tickets;
  const { run, handoffs, observed, logs } = recordingService(tcAfterMidnight, true);
  const result = await run(owner.uid, target!.ref.id);
  expect(result.ticket.status).toBe("canceled");
  expect(handoffs).toEqual([[
    {
      ticketId: crossing!.ref.id,
      orgId: q.orgId,
      queueId: q.queueId,
      customerUid: crossing!.data.customerUid,
      ticketNumber: "A-003",
      peopleAhead: 1,
    },
  ]]);
  expect(observed).toEqual([true]);
  expect(logs).toEqual([expect.objectContaining({
    event: "ev03_handoff_hook_failed",
    severity: "WARNING",
    context: { operation: "cancelTicket", queueId: q.queueId, count: 1 },
  })]);
  expect(logs[0]?.context).toEqual({ operation: "cancelTicket", queueId: q.queueId, count: 1 });
  expect(logs[0]).not.toHaveProperty("message");
  expect((await alreadyNear!.ref.get()).get("approachingAlertSent")).toBe(false);
  expect((await target!.ref.get()).get("status")).toBe("canceled");
  expect((await q.stats.get()).get("canceledCount")).toBe(1);
  expect((await q.cooldown(owner.uid).get()).exists).toBe(true);
  await expect(run(owner.uid, target!.ref.id)).rejects.toMatchObject({ details: { errorCode: "invalid_ticket_state" } });
  expect(handoffs).toHaveLength(1);
});

it("hands off only once when concurrent requests cancel the same Ticket", async () => {
  const owner = await fixtures.customer();
  const q = await fixtures.queue([
    { uid: owner.uid }, { uid: tcId() }, { uid: tcId() },
  ], { threshold: 1 });
  const [target, , crossing] = q.tickets;
  const { run, handoffs, observed } = recordingService();
  const outcomes = await Promise.allSettled([
    run(owner.uid, target!.ref.id), run(owner.uid, target!.ref.id),
  ]);
  expect(outcomes.filter(({ status }) => status === "fulfilled")).toHaveLength(1);
  expect(outcomes.find(({ status }) => status === "rejected")).toMatchObject({
    reason: { details: { errorCode: "invalid_ticket_state" } },
  });
  expect(handoffs.map((batch) => batch.map(({ ticketId }) => ticketId))).toEqual([[crossing!.ref.id]]);
  expect(observed).toEqual([true]);
});

it("serializes different Customers' cancellations and hands off each committed threshold crossing once", async () => {
  const [firstOwner, secondOwner] = await Promise.all([fixtures.customer(), fixtures.customer()]);
  const q = await fixtures.queue([
    { uid: firstOwner.uid }, { uid: secondOwner.uid }, { uid: tcId() }, { uid: tcId() }, { uid: tcId() },
  ], { threshold: 1 });
  const [first, second, next, firstCrossing, secondCrossing] = q.tickets;
  // Regardless of which cancels first, both departures are before the same two crossings.
  const { run, handoffs, observed } = recordingService();
  const outcomes = await Promise.allSettled([
    run(firstOwner.uid, first!.ref.id), run(secondOwner.uid, second!.ref.id),
  ]);
  expect(outcomes.map(({ status }) => status)).toEqual(["fulfilled", "fulfilled"]);
  expect((await q.queue.get()).data()).toMatchObject({ countedSessionTickets: 3, lastSequenceNumber: 5 });
  expect((await q.projection.get()).data()).toMatchObject({
    countedSessionTickets: 3, waitingTicketIds: [next!.ref.id, firstCrossing!.ref.id, secondCrossing!.ref.id],
  });
  expect((await q.stats.get()).get("canceledCount")).toBe(2);
  expect((await q.cooldown(firstOwner.uid).get()).exists).toBe(true);
  expect((await q.cooldown(secondOwner.uid).get()).exists).toBe(true);
  expect((await next!.ref.get()).get("approachingAlertSent")).toBe(true);
  expect((await firstCrossing!.ref.get()).get("approachingAlertSent")).toBe(true);
  expect((await secondCrossing!.ref.get()).get("approachingAlertSent")).toBe(false);
  expect(handoffs.map((batch) => batch.map(({ ticketId, peopleAhead }) => ({ ticketId, peopleAhead }))))
    .toEqual(expect.arrayContaining([
      [{ ticketId: next!.ref.id, peopleAhead: 1 }],
      [{ ticketId: firstCrossing!.ref.id, peopleAhead: 1 }],
    ]));
  expect(handoffs).toHaveLength(2);
  expect(observed).toEqual([true, true]);
});

function startServing(q: Awaited<ReturnType<TcFixtures["queue"]>>) {
  const ticket = q.tickets[0]!.ref;
  return fixtures.db.runTransaction(async (tx) => {
    const current = await tx.get(ticket);
    const queue = await tx.get(q.queue);
    if (current.get("status") !== "called" || queue.get("activeTicketId") !== ticket.id) {
      return false;
    }
    const now = Timestamp.now();
    tx.update(ticket, {
      status: "serving", servingStartedAt: now, graceExpiresAt: null, callNonce: null,
      waitDurationSeconds: Math.floor((now.toMillis() - q.tickets[0]!.data.joinedAt.toMillis()) / 1000),
    });
    tx.update(q.queue, { activeTicketStatus: "serving", updatedAt: now });
    tx.update(q.projection, { activeTicketStatus: "serving", updatedAt: now });
    return true;
  });
}

it("leaves the Ticket canceled when startServing runs after cancellation commits", async () => {
  const owner = await fixtures.customer();
  const q = await fixtures.queue([{ uid: owner.uid, status: "called" }], { status: "draining" });
  const ticket = q.tickets[0]!.ref;
  expect((await cancel({ ticketId: ticket.id }, owner.idToken)).httpStatus).toBe(200);
  const refs = [ticket, q.queue, q.projection, q.stats, q.cooldown(owner.uid)];
  const afterCancel = await snapshot(refs);
  expect(afterCancel[0]?.["status"]).toBe("canceled");
  expect(await startServing(q)).toBe(false);
  expect(await snapshot(refs)).toEqual(afterCancel);
});

it("returns ticket_already_serving without writes when startServing commits first", async () => {
  const owner = await fixtures.customer();
  const q = await fixtures.queue([{ uid: owner.uid, status: "called" }], { status: "draining" });
  const ticket = q.tickets[0]!.ref;
  expect(await startServing(q)).toBe(true);
  const refs = [ticket, q.queue, q.projection, q.stats, q.cooldown(owner.uid)];
  const afterStart = await snapshot(refs);
  expect(afterStart[0]?.["status"]).toBe("serving");
  expectDenial(await cancel({ ticketId: ticket.id }, owner.idToken), 400, "FAILED_PRECONDITION", "ticket_already_serving");
  expect(await snapshot(refs)).toEqual(afterStart);
});

it("allows exactly one legal outcome when a Called cancellation races startServing", async () => {
  const owner = await fixtures.customer();
  const q = await fixtures.queue([{ uid: owner.uid, status: "called" }], { status: "draining" });
  const ticket = q.tickets[0]!.ref;
  const [outcome, started] = await Promise.all([
    cancel({ ticketId: ticket.id }, owner.idToken),
    startServing(q),
  ]);
  if (started) {
    expectDenial(outcome, 400, "FAILED_PRECONDITION", "ticket_already_serving");
  } else {
    expect(outcome.httpStatus).toBe(200);
  }
  const ticketStatus = started ? "serving" : "canceled";
  const queueStatus = started ? "draining" : "closed";
  const activeTicketStatus = started ? "serving" : null;
  const countedSessionTickets = started ? 1 : 0;
  expect((await ticket.get()).data()).toMatchObject({ status: ticketStatus, callNonce: null, graceExpiresAt: null });
  expect((await q.queue.get()).data()).toMatchObject({
    status: queueStatus, activeTicketId: started ? ticket.id : null, activeTicketStatus, countedSessionTickets,
  });
  expect((await q.projection.get()).data()).toMatchObject({
    status: queueStatus, nowServingNumber: started ? "A-001" : null, activeTicketStatus, countedSessionTickets,
  });
  expect((await q.cooldown(owner.uid).get()).exists).toBe(!started);
  expect((await q.stats.get()).get("canceledCount")).toBe(started ? undefined : 1);
});

it("serializes with a seeded rejoin contender and releases capacity at the exact cooldown expiry", async () => {
  const owner = await fixtures.customer();
  const q = await fixtures.queue([{ uid: owner.uid }], { count: 10 });
  const original = q.tickets[0]!;
  const cooldown = q.cooldown(owner.uid);
  const replacement = fixtures.doc(`tickets/${tcId()}`);
  const profile = fixtures.doc(`users/${owner.uid}`);

  // Exercise the shared records and transaction boundary while API-16 lives on its own branch.
  const tryRejoin = (at: Date) => fixtures.db.runTransaction(async (tx) => {
    await tx.get(profile);
    const queue = await tx.get(q.queue);
    const waiting = await tx.get(q.projection);
    const ticket = await tx.get(original.ref);
    const lock = await tx.get(cooldown);
    if (ticket.get("status") === "waiting") {
      return "already_in_queue";
    }
    if (lock.exists && (lock.get("expiresAt") as Timestamp).toMillis() > at.getTime()) {
      return "rejoin_cooldown_active";
    }
    const count = queue.get("countedSessionTickets") as number;
    if (count >= (queue.get("capacityCap") as number)) {
      return "queue_capacity_reached";
    }
    const lastSequenceNumber = queue.get("lastSequenceNumber") as number;
    const now = Timestamp.fromDate(at);
    tx.create(replacement, {
      ...original.data,
      ticketId: replacement.id,
      sequenceNumber: lastSequenceNumber + 1,
      ticketNumber: "A-011",
      joinedAt: now,
      statsDateCairo: "2026-12-18",
    });
    tx.update(profile, { lastJoinAt: now });
    tx.update(q.queue, { countedSessionTickets: count + 1, lastSequenceNumber: lastSequenceNumber + 1, updatedAt: now });
    tx.update(q.projection, {
      countedSessionTickets: count + 1,
      waitingTicketIds: [...waiting.get("waitingTicketIds") as string[], replacement.id],
      updatedAt: now,
    });
    return "joined";
  });
  const { run, handoffs } = recordingService();
  const [canceled, joinAttempt] = await Promise.all([
    run(owner.uid, original.ref.id),
    tryRejoin(tcAfterMidnight),
  ]);
  expect(canceled.ticket.status).toBe("canceled");
  expect(["already_in_queue", "rejoin_cooldown_active"]).toContain(joinAttempt);
  expect((await replacement.get()).exists).toBe(false);
  expect((await q.queue.get()).get("countedSessionTickets")).toBe(9);
  expect(await tryRejoin(new Date("2026-12-17T22:05:59.999Z"))).toBe("rejoin_cooldown_active");
  expect(await tryRejoin(new Date("2026-12-17T22:06:00.000Z"))).toBe("joined");
  expect((await replacement.get()).data()).toMatchObject({ status: "waiting", sequenceNumber: 11 });
  expect((await q.queue.get()).data()).toMatchObject({ countedSessionTickets: 10, lastSequenceNumber: 11 });
  expect((await q.projection.get()).data()).toMatchObject({ countedSessionTickets: 10, waitingTicketIds: [replacement.id] });
  expect((await q.stats.get()).get("canceledCount")).toBe(1);
  expect(handoffs).toEqual([]);
});
