import { randomUUID } from "node:crypto";
import { deleteApp, initializeApp, type App } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { getFirestore, Timestamp, type Firestore } from "firebase-admin/firestore";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { getIdempotencyDocPath, getStaffReadableUntilForCairoDate } from "../../src/shared";
import { assertIsolatedEmulatorEnv, type IsolatedEmulatorEnv } from "./guard";

type Command = "createQueue" | "updateQueueConfig" | "regenerateQueueCode" | "archiveQueue";

interface QueueConfig {
  queueId: string;
  orgId: string;
  fallbackCode: string;
  qrUrl: string;
  updatedAt: string;
}

interface CallableResponse {
  result?: Record<string, unknown> & { queue?: QueueConfig };
  error?: { status: string; details: { errorCode: string; params?: Record<string, unknown> } };
}

describe("Queue management Callables (API-11–14)", () => {
  const run = `qm-${randomUUID()}`;
  const now = Timestamp.fromDate(new Date("2026-12-19T09:15:00Z"));
  const orgIds: string[] = [];
  const uids: string[] = [];
  const paths = new Set<string>();
  let env: IsolatedEmulatorEnv;
  let app: App;
  let db: Firestore;
  let admin: Awaited<ReturnType<typeof signIn>>;

  beforeAll(async () => {
    env = assertIsolatedEmulatorEnv();
    expect(env.projectId).toBe("demo-dawr");
    app = initializeApp({ projectId: env.projectId }, run);
    db = getFirestore(app);
    admin = await signIn("admin");
  });

  afterAll(async () => {
    if (db && app) {
      for (const orgId of orgIds) {
        for (const collection of ["queues", "queueCodes", "publicQueueProjections"]) {
          const docs = await db.collection(collection).where("orgId", "==", orgId).get();
          docs.forEach((snap) => paths.add(snap.ref.path));
        }
      }
      await Promise.all([...paths].map((path) => db.doc(path).delete()));
      if (uids.length > 0) {
        await getAuth(app).deleteUsers(uids);
      }
      await deleteApp(app);
    }
  });

  async function signIn(label: string, role = "service_provider") {
    const uid = `${run}-${label}`;
    const email = `${uid}@example.test`;
    const password = "qm synthetic password";
    await getAuth(app).createUser({ uid, email, password, emailVerified: true });
    uids.push(uid);
    await getAuth(app).setCustomUserClaims(uid, { role });
    const response = await fetch(
      `http://${env.auth.raw}/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=fake-emulator-key`,
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ email, password, returnSecureToken: true }),
      },
    );
    expect(response.status).toBe(200);
    const { idToken } = await response.json() as { idToken: string };
    return { uid, idToken };
  }

  async function call(name: Command, data: Record<string, unknown>, user: typeof admin | null = admin) {
    const headers: Record<string, string> = { "Content-Type": "application/json" };
    if (user !== null) {
      headers["Authorization"] = `Bearer ${user.idToken}`;
      if (name === "createQueue" && typeof data["requestId"] === "string" &&
          /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/.test(data["requestId"])) {
        paths.add(getIdempotencyDocPath(user.uid, data["requestId"]));
      }
    }
    const response = await fetch(
      `http://${env.functions.raw}/${env.projectId}/europe-west3/${name}`,
      { method: "POST", headers, body: JSON.stringify({ data }) },
    );
    const body = await response.json() as CallableResponse;
    return { ...body, httpStatus: response.status };
  }

  async function seed(path: string, record: Record<string, unknown>) {
    paths.add(path);
    await db.doc(path).set(record);
  }

  async function read(path: string) {
    return (await db.doc(path).get()).data();
  }

  async function seedOrg(label: string, owner = admin.uid) {
    const orgId = `${run}-${label}`;
    await seed(`organizations/${orgId}`, {
      orgId, adminUid: owner, nameAr: `qm ${label} ${run} عربي`, nameEn: `qm ${label} ${run}`,
      category: "other", activeQueueCount: 0,
      activePrefixes: {}, staffCount: 0, deletedAt: null, purgeChildrenAt: null,
      createdAt: now, updatedAt: now,
    });
    orgIds.push(orgId);
    return orgId;
  }

  function createInput(orgId: string, prefix = "A") {
    return { orgId, prefix, requestId: randomUUID(), nameEn: `qm Queue ${run}` };
  }

  async function create(orgId: string, prefix = "A") {
    const response = await call("createQueue", createInput(orgId, prefix));
    expect(response.httpStatus, JSON.stringify(response.error)).toBe(200);
    return response.result!.queue!;
  }

  function expectError(
    response: Awaited<ReturnType<typeof call>>,
    httpStatus: number,
    status: string,
    errorCode: string,
    field?: string,
  ) {
    expect(response.httpStatus).toBe(httpStatus);
    expect(response.error).toMatchObject({
      status,
      details: { errorCode, ...(field ? { params: { field } } : {}) },
    });
  }

  it("updates configuration, rotates both entry forms and releases reservations on archive", async () => {
    const orgId = await seedOrg("lifecycle");
    const original = await create(orgId);
    const { queueId } = original;
    const target = { orgId, queueId };
    const updated = await call("updateQueueConfig", {
      ...target, prefix: " b ", defaultServiceMinutes: 9, capacityCap: 10,
    });
    expect(updated.result?.queue).toMatchObject({
      ...target, prefix: "B", defaultServiceMinutes: 9, effectiveAvgServiceMinutes: 9,
      capacityCap: 10, nameEn: `qm Queue ${run}`,
    });
    expect(await read(`organizations/${orgId}`)).toMatchObject({
      activeQueueCount: 1, activePrefixes: { B: queueId },
    });
    expect((await read(`organizations/${orgId}`))?.["activePrefixes"]).not.toHaveProperty("A");
    expect(await read(`publicQueueProjections/${queueId}`)).toMatchObject({
      alertThreshold: 2, capacityCap: 10, effectiveAvgServiceMinutes: 9,
    });

    const rotated = await call("regenerateQueueCode", target);
    expect(rotated.httpStatus).toBe(200);
    const newCode = rotated.result?.["fallbackCode"];
    expect(newCode).not.toBe(original.fallbackCode);
    expect(rotated.result).toEqual({
      queueId, fallbackCode: newCode, qrUrl: `http://127.0.0.1:5000/q/${newCode}`,
      updatedAt: expect.stringMatching(/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/),
    });
    expect(await read(`queueCodes/${original.fallbackCode}`)).toBeUndefined();
    expect(await read(`queueCodes/${newCode}`)).toMatchObject({ ...target, fallbackCode: newCode });

    const archived = await call("archiveQueue", target);
    expect(archived.result).toEqual({ queueId, archived: true, updatedAt: expect.any(String) });
    expect((await call("archiveQueue", target)).result).toEqual(archived.result);
    expect(await read(`queueCodes/${newCode}`)).toBeUndefined();
    expect(await read(`queues/${queueId}`)).toMatchObject({
      archived: true, fallbackCode: newCode, qrUrl: rotated.result?.["qrUrl"],
    });
    expect(await read(`organizations/${orgId}`)).toMatchObject({
      activeQueueCount: 0, activePrefixes: {},
    });
    expectError(await call("updateQueueConfig", target), 404, "NOT_FOUND", "not_found");
    expectError(await call("regenerateQueueCode", target), 404, "NOT_FOUND", "not_found");
  }, 150_000);

  it("commits the exact Closed Queue, identity-free projection, mapping and replay snapshot", async () => {
    const orgId = await seedOrg("create");
    const input = { orgId, requestId: randomUUID(), nameEn: ` qm Queue ${run} ` };
    const created = await call("createQueue", input);
    expect(created.httpStatus).toBe(200);
    const queue = created.result!.queue!;
    const { queueId, fallbackCode, updatedAt } = queue;
    expect(fallbackCode).toMatch(/^[A-HJKMNP-Z2-9]{6}$/);
    const qrUrl = `http://127.0.0.1:5000/q/${fallbackCode}`;
    expect(queue).toEqual({
      queueId, orgId, nameAr: null, nameEn: input.nameEn.trim(), prefix: "A",
      fallbackCode, qrUrl, status: "closed", archived: false, defaultServiceMinutes: 5,
      alertThreshold: 2, graceTimerMinutes: 3, capacityCap: null, effectiveAvgServiceMinutes: 5,
      currentSessionId: null, createdAt: updatedAt, updatedAt,
    });
    const timestamp = expect.any(Timestamp);
    expect(await read(`queues/${queueId}`)).toEqual({
      ...queue, createdAt: timestamp, updatedAt: timestamp, assignedStaffUids: [],
      rollingValidServiceSeconds: [], lastSequenceNumber: 0, countedSessionTickets: 0,
      activeTicketId: null, activeTicketNumber: null, activeTicketStatus: null,
    });
    expect(await read(`publicQueueProjections/${queueId}`)).toEqual({
      queueId, orgId, orgNameAr: `qm create ${run} عربي`, orgNameEn: `qm create ${run}`,
      queueNameAr: null, queueNameEn: input.nameEn.trim(), status: "closed", sessionId: null,
      effectiveAvgServiceMinutes: 5, alertThreshold: 2, capacityCap: null, countedSessionTickets: 0,
      waitingTicketIds: [], nowServingNumber: null, activeTicketStatus: null, updatedAt: timestamp,
    });
    expect(await read(`queueCodes/${fallbackCode}`)).toEqual({
      queueId, orgId, fallbackCode, createdAt: timestamp,
    });
    const stored = await read(getIdempotencyDocPath(admin.uid, input.requestId));
    expect(stored).toMatchObject({
      uid: admin.uid, requestId: input.requestId, operation: "createQueue",
      responseSnapshot: { queue }, emailDeliveryStatus: null,
    });
    expect(stored!["expiresAt"].toMillis() - stored!["createdAt"].toMillis()).toBe(86_400_000);
    expect((await call("updateQueueConfig", { orgId, queueId, prefix: "Z" })).httpStatus).toBe(200);
    expect((await call("createQueue", input)).result).toEqual({ queue });
    const otherOrg = await seedOrg("replay-other-org");
    expectError(await call("createQueue", { ...input, orgId: otherOrg }),
      400, "INVALID_ARGUMENT", "invalid_input", "orgId");
    const otherAdmin = await signIn("replay-other-admin");
    const otherAdminOrg = await seedOrg("replay-other-owner", otherAdmin.uid);
    const otherCreation = await call("createQueue", { ...input, orgId: otherAdminOrg }, otherAdmin);
    expect(otherCreation.httpStatus).toBe(200);
    expect(otherCreation.result?.queue?.queueId).not.toBe(queueId);
  });

  it("authorizes all four commands and replays against live tenant state", async () => {
    const orgId = await seedOrg("authorize");
    const foreignAdmin = await signIn("foreign-admin");
    const foreignOrg = await seedOrg("foreign", foreignAdmin.uid);
    const staff = await signIn("staff");
    const customer = await signIn("customer", "customer");
    const input = createInput(orgId);
    const response = await call("createQueue", input);
    expect(response.httpStatus).toBe(200);
    const { queueId } = response.result!.queue!;
    await seed(`staffMembers/${orgId}_${staff.uid}`, {
      orgId, uid: staff.uid, displayName: `qm Staff ${run}`, memberRole: "staff",
      assignedQueueIds: [queueId], joinedAt: now, updatedAt: now,
    });
    const ownerQueue = await read(`queues/${queueId}`);
    const commands = [
      ["createQueue", input],
      ["updateQueueConfig", { orgId, queueId, alertThreshold: 5 }],
      ["regenerateQueueCode", { orgId, queueId }],
      ["archiveQueue", { orgId, queueId }],
    ] as const;

    for (const [name, payload] of commands) {
      expectError(await call(name, payload, null), 401, "UNAUTHENTICATED", "unauthenticated");
      expectError(await call(name, payload, customer), 403, "PERMISSION_DENIED", "forbidden_role");
      expectError(await call(name, payload, staff), 403, "PERMISSION_DENIED", "forbidden_org_access");
      expectError(await call(name, payload, foreignAdmin), 403, "PERMISSION_DENIED", "forbidden_org_access");
      expectError(await call(name, { ...payload, uid: admin.uid }),
        400, "INVALID_ARGUMENT", "invalid_input", "data");
      expectError(await call(name, { ...payload, orgId: `${run}-missing` }),
        404, "NOT_FOUND", "not_found");
    }
    for (const [name, payload] of commands.slice(1)) {
      expectError(await call(name, { ...payload, orgId: foreignOrg }, foreignAdmin),
        403, "PERMISSION_DENIED", "forbidden_org_access");
      expectError(await call(name, { ...payload, queueId: `${run}-missing` }),
        404, "NOT_FOUND", "not_found");
    }
    await db.doc(`organizations/${orgId}`).update({ deletedAt: now });
    for (const [name, payload] of commands) {
      expectError(await call(name, payload), 403, "PERMISSION_DENIED", "forbidden_org_access");
    }
    expect(await read(`queues/${queueId}`)).toEqual(ownerQueue);
  });

  it("validates field types and bounds, trims values, and merges nullable fields", async () => {
    const orgId = await seedOrg("validation");
    const input = createInput(orgId);
    const invalid = [
      ["nameAr", "ع"], ["nameEn", "q".repeat(61)], ["nameEn", "  "],
      ["prefix", "123"], ["prefix", "ABCD"], ["prefix", null],
      ["defaultServiceMinutes", 0], ["defaultServiceMinutes", 121],
      ["defaultServiceMinutes", 3.5], ["alertThreshold", 0], ["alertThreshold", 11],
      ["graceTimerMinutes", 0], ["graceTimerMinutes", 11],
      ["capacityCap", 9], ["capacityCap", 501], ["capacityCap", "10"],
    ] as const;
    expectError(await call("createQueue", { ...input, requestId: "invalid" }),
      400, "INVALID_ARGUMENT", "invalid_input", "requestId");
    expectError(await call("createQueue", { ...input, nameAr: null, nameEn: null }),
      400, "INVALID_ARGUMENT", "invalid_input", "nameAr");
    for (const [field, value] of invalid) {
      expectError(await call("createQueue", { ...input, [field]: value }),
        400, "INVALID_ARGUMENT", "invalid_input", field);
    }
    expect(await read(getIdempotencyDocPath(admin.uid, input.requestId))).toBeUndefined();
    expect(await read(`organizations/${orgId}`)).toMatchObject({ activeQueueCount: 0, activePrefixes: {} });

    const shortName = "qm";
    const longName = `qm ${run}`.padEnd(60, "ع");
    const created = await call("createQueue", {
      ...input, nameEn: ` ${shortName} `, nameAr: ` ${longName} `, prefix: " abc ",
      defaultServiceMinutes: 1, alertThreshold: 1, graceTimerMinutes: 1, capacityCap: 500,
    });
    expect(created.result?.queue).toMatchObject({
      nameAr: longName, nameEn: shortName, prefix: "ABC", defaultServiceMinutes: 1,
      alertThreshold: 1, graceTimerMinutes: 1, capacityCap: 500,
    });
    const queueId = created.result!.queue!.queueId;
    expect(await read(`publicQueueProjections/${queueId}`)).toMatchObject({
      alertThreshold: 1,
    });
    const target = { orgId, queueId };
    const patched = await call("updateQueueConfig", {
      ...target, nameEn: null, capacityCap: null, defaultServiceMinutes: 120,
      alertThreshold: 10, graceTimerMinutes: 10,
    });
    expect(patched.result?.queue).toMatchObject({
      nameAr: longName, nameEn: null, capacityCap: null, prefix: "ABC",
      defaultServiceMinutes: 120, alertThreshold: 10, graceTimerMinutes: 10,
    });
    expectError(await call("updateQueueConfig", { ...target, nameAr: null }),
      400, "INVALID_ARGUMENT", "invalid_input", "nameAr");
    expectError(await call("updateQueueConfig", { ...target, defaultServiceMinutes: null }),
      400, "INVALID_ARGUMENT", "invalid_input", "defaultServiceMinutes");
    const occupied = await create(orgId, "B");
    expectError(await call("updateQueueConfig", { ...target, prefix: "B" }),
      409, "ALREADY_EXISTS", "prefix_already_used");
    expect((await call("updateQueueConfig", { ...target, prefix: "ABC" })).result).toEqual(patched.result);
    expect((await read(`organizations/${orgId}`))?.["activePrefixes"])
      .toEqual({ ABC: queueId, B: occupied.queueId });
    expect(await read(`publicQueueProjections/${queueId}`)).toMatchObject({
      queueNameAr: longName, queueNameEn: null, alertThreshold: 10, capacityCap: null, effectiveAvgServiceMinutes: 120,
    });
  });

  async function assertCreations(
    orgId: string,
    adds: readonly QueueConfig[],
    accepted: readonly string[],
    rejected: readonly string[],
  ) {
    const ids = adds.map(({ queueId }) => queueId).sort();
    const org = await read(`organizations/${orgId}`);
    expect(org?.["activeQueueCount"]).toBe(ids.length);
    expect(Object.values(org?.["activePrefixes"] as Record<string, string>).sort()).toEqual(ids);

    for (const collection of ["queues", "queueCodes", "publicQueueProjections"]) {
      const docs = await db.collection(collection).where("orgId", "==", orgId).get();
      expect(docs.docs.map((doc) => doc.get("queueId") as string).sort()).toEqual(ids);
    }
    for (const requestId of accepted) {
      const snapshot = (await read(getIdempotencyDocPath(admin.uid, requestId)))?.["responseSnapshot"];
      expect(snapshot).toMatchObject({ queue: { orgId, queueId: expect.any(String) } });
    }
    for (const requestId of rejected) {
      expect(await read(getIdempotencyDocPath(admin.uid, requestId))).toBeUndefined();
    }
  }

  it("commits one creation for concurrent retries of the same requestId", async () => {
    const orgId = await seedOrg("race-replay");
    const input = createInput(orgId);
    const responses = await Promise.all(Array.from({ length: 4 }, () => call("createQueue", input)));
    for (const response of responses) {
      expect(response.httpStatus).toBe(200);
      expect(response.result).toEqual(responses[0]?.result);
    }
    await assertCreations(orgId, [responses[0]!.result!.queue!], [input.requestId], []);
  });

  it("replays the fifth creation at the Queue cap without creating documents", async () => {
    const orgId = await seedOrg("replay-at-cap");
    const inputs = ["A", "B", "C", "D", "E"].map((prefix) => createInput(orgId, prefix));
    const creations = [];
    for (const input of inputs) {
      const response = await call("createQueue", input);
      expect(response.httpStatus).toBe(200);
      creations.push(response);
    }
    expect((await read(`organizations/${orgId}`))?.["activeQueueCount"]).toBe(5);
    const callerKeys = db.collection("idempotencyKeys").where("uid", "==", admin.uid);
    const before = await callerKeys.get();

    const replay = await call("createQueue", inputs[4]!);

    expect(replay.httpStatus).toBe(200);
    expect(replay.result).toEqual(creations[4]!.result);
    await assertCreations(orgId, creations.map(({ result }) => result!.queue!),
      inputs.map(({ requestId }) => requestId), []);
    const after = await callerKeys.get();
    expect(after.docs.map(({ id }) => id).sort()).toEqual(before.docs.map(({ id }) => id).sort());
  });

  it.each([
    { label: "fifth slot", prefixList: ["E", "F"], httpStatus: 400,
      status: "FAILED_PRECONDITION", errorCode: "queue_cap_reached", prefill: ["A", "B", "C", "D"], finalCount: 5 },
    { label: "duplicate prefix", prefixList: ["A", "A"], httpStatus: 409,
      status: "ALREADY_EXISTS", errorCode: "prefix_already_used", prefill: [], finalCount: 1 },
  ])("commits exactly one contender for the $label without partial writes", async (scenario) => {
    const orgId = await seedOrg(scenario.errorCode);
    const previous: QueueConfig[] = [];
    for (const prefix of scenario.prefill) {
      previous.push(await create(orgId, prefix));
    }
    expect((await read(`organizations/${orgId}`))?.["activeQueueCount"]).toBe(scenario.prefill.length);
    const inputs = scenario.prefixList.map((prefix) => createInput(orgId, prefix));
    const attempts = await Promise.all(inputs.map(async (input) => ({
      requestId: input.requestId,
      response: await call("createQueue", input),
    })));
    const won = attempts.filter(({ response }) => response.httpStatus === 200);
    const lost = attempts.filter(({ response }) => response.httpStatus !== 200);
    expect(won).toHaveLength(1);
    expect(lost).toHaveLength(1);
    expectError(lost[0]!.response, scenario.httpStatus, scenario.status, scenario.errorCode);
    expect((await read(`organizations/${orgId}`))?.["activeQueueCount"]).toBe(scenario.finalCount);
    await assertCreations(orgId, [...previous, won[0]!.response.result!.queue!],
      won.map(({ requestId }) => requestId), lost.map(({ requestId }) => requestId));
  });


  function ticketRecord(queue: QueueConfig, sessionId: string, status: "waiting" | "completed") {
    const completed = status === "completed";
    return {
      ticketId: `${run}-${status}-${queue.queueId}`,
      orgId: queue.orgId, queueId: queue.queueId, sessionId,
      orgNameAr: null, orgNameEn: `qm Org ${run}`,
      queueNameAr: null, queueNameEn: `qm Queue ${run}`,
      sequenceNumber: 1, ticketNumber: "A-001", isWalkIn: false,
      customerUid: `${run}-ticket-customer`, displayLabel: `qm Customer ${run}`,
      status, joinedAt: now,
      calledAt: completed ? Timestamp.fromMillis(now.toMillis() + 15_000) : null,
      servingStartedAt: completed ? Timestamp.fromMillis(now.toMillis() + 30_000) : null,
      graceExpiresAt: null, completedAt: completed ? Timestamp.fromMillis(now.toMillis() + 330_000) : null,
      finalizedAt: completed ? Timestamp.fromMillis(now.toMillis() + 330_000) : null,
      waitDurationSeconds: completed ? 30 : null, serviceDurationSeconds: completed ? 300 : null,
      reviewed: false, callNonce: null, approachingAlertSent: false, statsDateCairo: "2026-12-19",
      purgeAt: completed ? Timestamp.fromMillis(now.toMillis() + 330_000 + 365 * 86_400_000) : null,
    };
  }

  it("protects live prefixes and Tickets while lowering capacity or rotating entry forms", async () => {
    const orgId = await seedOrg("active");
    const queue = await create(orgId);
    const { queueId } = queue;
    const target = { orgId, queueId };
    const sessionId = `${run}-active-session`;
    const ticket = ticketRecord(queue, sessionId, "waiting");
    const ticketPath = `tickets/${ticket.ticketId}`;
    const queuePath = `queues/${queueId}`;
    const projectionPath = `publicQueueProjections/${queueId}`;
    await seed(ticketPath, ticket);
    await db.doc(queuePath).update({
      status: "open", currentSessionId: sessionId, countedSessionTickets: 12,
      lastSequenceNumber: 12, capacityCap: 20, rollingValidServiceSeconds: [300, 360, 330],
      effectiveAvgServiceMinutes: 5.5,
    });
    await db.doc(projectionPath).update({
      status: "open", sessionId, countedSessionTickets: 12, capacityCap: 20,
      waitingTicketIds: [ticket.ticketId], effectiveAvgServiceMinutes: 5.5,
    });
    expectError(await call("updateQueueConfig", { ...target, prefix: "B" }),
      400, "FAILED_PRECONDITION", "prefix_locked_while_open");
    expectError(await call("archiveQueue", target), 400, "FAILED_PRECONDITION", "queues_not_closed");
    expect(await read(`queueCodes/${queue.fallbackCode}`)).toMatchObject(target);

    const lower = await call("updateQueueConfig", {
      ...target, prefix: "A", capacityCap: 10, defaultServiceMinutes: 11,
    });
    expect(lower.result?.queue).toMatchObject({
      ...target, prefix: "A", capacityCap: 10, defaultServiceMinutes: 11,
      effectiveAvgServiceMinutes: 5.5,
    });
    const rotation = await call("regenerateQueueCode", target);
    expect(rotation.httpStatus).toBe(200);
    const newCode = rotation.result?.["fallbackCode"];
    expect(newCode).not.toBe(queue.fallbackCode);
    expect(await read(`queueCodes/${queue.fallbackCode}`)).toBeUndefined();
    expect(await read(`queueCodes/${newCode}`)).toMatchObject(target);
    expect(await read(ticketPath)).toEqual(ticket);
    expect(await read(queuePath)).toMatchObject({
      status: "open", capacityCap: 10, effectiveAvgServiceMinutes: 5.5,
      countedSessionTickets: 12, lastSequenceNumber: 12, rollingValidServiceSeconds: [300, 360, 330],
    });
    expect(await read(projectionPath)).toMatchObject({
      status: "open", capacityCap: 10, effectiveAvgServiceMinutes: 5.5, countedSessionTickets: 12,
      waitingTicketIds: [ticket.ticketId],
    });
  });

  it("blocks archive for a Closed Queue with an active slot, a waiting projection or an active Ticket row", async () => {
    const orgId = await seedOrg("archive-guards");
    const queue = await create(orgId);
    const { queueId } = queue;
    const target = { orgId, queueId };
    const queuePath = `queues/${queueId}`;
    const projectionPath = `publicQueueProjections/${queueId}`;
    const sessionId = `${run}-closing-session`;
    const ticket = ticketRecord(queue, sessionId, "waiting");
    await db.doc(queuePath).update({
      currentSessionId: sessionId, activeTicketId: ticket.ticketId,
      activeTicketNumber: ticket.ticketNumber, activeTicketStatus: "called",
    });
    await db.doc(projectionPath).update({ sessionId });
    expectError(await call("archiveQueue", target), 400, "FAILED_PRECONDITION", "queues_not_closed");

    await db.doc(queuePath).update({
      activeTicketId: null, activeTicketNumber: null, activeTicketStatus: null,
    });
    await db.doc(projectionPath).update({ waitingTicketIds: [ticket.ticketId] });
    expectError(await call("archiveQueue", target), 400, "FAILED_PRECONDITION", "queues_not_closed");

    await db.doc(projectionPath).update({ waitingTicketIds: [] });
    await seed(`tickets/${ticket.ticketId}`, ticket);
    expectError(await call("archiveQueue", target), 400, "FAILED_PRECONDITION", "queues_not_closed");
    expect(await read(queuePath)).toMatchObject({ archived: false });
    expect(await read(`queueCodes/${queue.fallbackCode}`)).toMatchObject(target);
    expect(await read(`organizations/${orgId}`)).toMatchObject({
      activeQueueCount: 1, activePrefixes: { A: queueId },
    });
  });

  it("archives once, cleans Staff assignments and preserves Tickets, projection and Analytics", async () => {
    const orgId = await seedOrg("archive-history");
    const queue = await create(orgId);
    const other = await create(orgId, "B");
    const { queueId } = queue;
    const target = { orgId, queueId };
    const sessionId = `${run}-closed-session`;
    const staffUid = `${run}-assigned-staff`;
    const staffName = `qm Assigned ${run}`;
    const projectionPath = `publicQueueProjections/${queueId}`;
    const queuePath = `queues/${queueId}`;
    const staffPath = `staffMembers/${orgId}_${staffUid}`;
    const userPath = `users/${staffUid}`;
    const ticket = ticketRecord(queue, sessionId, "completed");
    const ticketPath = `tickets/${ticket.ticketId}`;
    const statsPath = `dailyQueueStats/${queueId}_${ticket.statsDateCairo}`;
    const staffReadableUntil = getStaffReadableUntilForCairoDate(ticket.statsDateCairo);
    const stats = {
      ...target, dateCairo: ticket.statsDateCairo, completedCount: 1, autoClosedCount: 0,
      missedCount: 0, canceledCount: 0, totalWaitSeconds: 30, waitSampleCount: 1,
      totalValidServiceSeconds: 300, validServiceSampleCount: 1, hourlyCounts: { "11": 1 },
      staffReadableUntil: Timestamp.fromDate(staffReadableUntil),
      purgeAt: Timestamp.fromMillis(staffReadableUntil.getTime() + 365 * 86_400_000),
      updatedAt: now,
    };
    await seed(ticketPath, ticket);
    await seed(statsPath, stats);
    await seed(staffPath, {
      orgId, uid: staffUid, memberRole: "staff", displayName: staffName,
      assignedQueueIds: [queueId, other.queueId], joinedAt: now, updatedAt: now,
    });
    await seed(userPath, {
      uid: staffUid, role: "service_provider", displayName: staffName, language: "en", orgId,
      memberRole: "staff", assignedQueueIds: [queueId, other.queueId], hasFcmToken: false,
      lastJoinAt: null, createdAt: now, updatedAt: now,
    });
    await db.doc(`organizations/${orgId}`).update({ staffCount: 1 });
    await db.doc(queuePath).update({
      currentSessionId: sessionId, assignedStaffUids: [staffUid],
      countedSessionTickets: 1, lastSequenceNumber: 1, rollingValidServiceSeconds: [300],
    });
    await db.doc(`queues/${other.queueId}`).update({ assignedStaffUids: [staffUid] });
    await db.doc(projectionPath).update({ sessionId, countedSessionTickets: 1 });
    const projection = await read(projectionPath);

    const [first, second] = await Promise.all([call("archiveQueue", target), call("archiveQueue", target)]);
    expect(first.result).toEqual({ queueId, archived: true, updatedAt: expect.any(String) });
    expect(second.result).toEqual(first.result);
    expect(await read(queuePath)).toMatchObject({ archived: true, assignedStaffUids: [] });
    expect(await read(staffPath)).toMatchObject({ assignedQueueIds: [other.queueId] });
    expect(await read(userPath)).toMatchObject({ assignedQueueIds: [other.queueId] });
    expect(await read(ticketPath)).toEqual(ticket);
    expect(await read(statsPath)).toEqual(stats);
    expect(await read(projectionPath)).toEqual(projection);
    expect(await read(`queueCodes/${queue.fallbackCode}`)).toBeUndefined();

    const replacement = await create(orgId, "A");
    const staffAssignment = await read(staffPath);
    const userAssignment = await read(userPath);
    expect((await call("archiveQueue", target)).result).toEqual(first.result);
    expect(await read(staffPath)).toEqual(staffAssignment);
    expect(await read(userPath)).toEqual(userAssignment);
    expect(await read(`organizations/${orgId}`)).toMatchObject({
      activeQueueCount: 2, activePrefixes: { A: replacement.queueId, B: other.queueId },
    });
  });

});
