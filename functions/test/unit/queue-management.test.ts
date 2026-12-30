import { randomUUID } from "node:crypto";
import { Timestamp, type Firestore, type Transaction } from "firebase-admin/firestore";
import { describe, expect, it } from "vitest";
import { QueueManagementService } from "../../src/commands/queues/service";
import type { TeamDocRefLike, TeamQueryLike } from "../../src/commands/team";
import { createStructuredLogger, IDEMPOTENCY_TTL_MS } from "../../src/shared";
import { createTransactionalMemoryDb } from "./memory-firestore";

async function seedDriftedPrefix(oldPrefixOwner: "another Queue" | "missing") {
  const suffix = randomUUID();
  const caller = { uid: `qm-admin-${suffix}`, role: "service_provider" };
  const orgId = `qm-org-${suffix}`;
  const orgPath = `organizations/${orgId}`;
  const memory = createTransactionalMemoryDb();
  memory.seedDoc(orgPath, {
    orgId, adminUid: caller.uid, deletedAt: null, nameAr: null, nameEn: `qm Org ${suffix}`,
    activeQueueCount: 0, activePrefixes: {},
  });
  const createdAt = Timestamp.fromDate(new Date("2026-12-19T09:15:00Z"));
  const db = {
    ...memory.db,
    runTransaction<T>(execute: (transaction: Transaction) => Promise<T>): Promise<T> {
      return memory.db.runTransaction((tx) => execute({
        ...tx,
        async get(target: TeamDocRefLike | TeamQueryLike) {
          if (!("path" in target)) {
            return tx.get(target);
          }
          const snapshot = await tx.get(target);
          const data = snapshot.data();
          // The memory store copies Timestamp fields as plain objects.
          if (data && target.path.startsWith("queues/")) {
            data["createdAt"] = createdAt;
          }
          return { ...snapshot, data: () => data, get: (field: string) => data?.[field] };
        },
      } as unknown as Transaction));
    },
  };
  const codes = ["ABC234", "XYZ678"];
  const commands = new QueueManagementService({
    db: db as unknown as Firestore,
    now: () => createdAt.toDate(),
    generateCode: () => codes.shift()!,
    hostingOrigin: () => "https://qm.example.test",
  });
  const { queue } = await commands.createQueue(caller, {
    orgId, requestId: randomUUID(), nameEn: `qm Queue ${suffix}`, prefix: "A",
  });
  const { queue: other } = await commands.createQueue(caller, {
    orgId, requestId: randomUUID(), nameEn: `qm Other Queue ${suffix}`, prefix: "B",
  });
  const preservedPrefixes = oldPrefixOwner === "another Queue"
    ? { A: other.queueId, B: other.queueId }
    : { B: other.queueId };
  memory.seedDoc(orgPath, { ...memory.getDoc(orgPath), activePrefixes: preservedPrefixes });
  return { caller, orgPath, memory, commands, target: { orgId, queueId: queue.queueId }, preservedPrefixes };
}

describe("Queue management service", () => {
  it.each(["another Queue", "missing"] as const)(
    "preserves other prefix reservations on an update when the old owner is %s",
    async (owner) => {
      const { caller, orgPath, memory, commands, target, preservedPrefixes } = await seedDriftedPrefix(owner);
      const result = await commands.updateQueueConfig(caller, { ...target, prefix: "C" });

      expect(result.queue).toMatchObject({ prefix: "C" });
      expect(memory.getDoc(orgPath)?.["activePrefixes"]).toEqual({
        ...preservedPrefixes, C: target.queueId,
      });
    },
  );

  it.each(["another Queue", "missing"] as const)(
    "preserves other prefix reservations on archive when the old owner is %s",
    async (owner) => {
      const { caller, orgPath, memory, commands, target, preservedPrefixes } = await seedDriftedPrefix(owner);
      const result = await commands.archiveQueue(caller, target);

      expect(result).toMatchObject({ queueId: target.queueId, archived: true });
      expect(memory.getDoc(orgPath)).toMatchObject({ activeQueueCount: 1 });
      expect(memory.getDoc(orgPath)?.["activePrefixes"]).toEqual(preservedPrefixes);
    },
  );

  it.each([
    { firestoreCode: 10, status: "aborted", errorCode: "conflict_retry" },
    { firestoreCode: "aborted", status: "aborted", errorCode: "conflict_retry" },
    { firestoreCode: 14, status: "unavailable", errorCode: "service_unavailable" },
    { firestoreCode: "unavailable", status: "unavailable", errorCode: "service_unavailable" },
    { firestoreCode: undefined, status: "internal", errorCode: "internal_error" },
  ])("maps a Firestore transaction rejection to $errorCode (code $firestoreCode)", async ({
    firestoreCode, status, errorCode,
  }) => {
    const suffix = randomUUID();
    const entries: unknown[] = [];
    const db: Pick<Firestore, "runTransaction"> = {
      async runTransaction() {
        throw Object.assign(new Error(`qm-private-${suffix}@example.test`), { code: firestoreCode });
      },
    };
    const commands = new QueueManagementService({
      db: db as Firestore,
      logger: createStructuredLogger({ sink: (entry) => entries.push(entry) }),
    });

    await expect(commands.updateQueueConfig(
      { uid: `qm-admin-${suffix}`, role: "service_provider" },
      { orgId: `qm-org-${suffix}`, queueId: `qm-queue-${suffix}`, prefix: "B" },
    )).rejects.toMatchObject({ code: status, details: { errorCode } });
    expect(entries).toEqual(firestoreCode === undefined ? [{
      severity: "ERROR", event: "queue_command_failed", timestamp: expect.any(String),
      context: { operation: "updateQueueConfig", errorCode: "internal_error" },
    }] : []);
  });

  it("creates one Closed Queue and retries a code reserved by another Queue", async () => {
    const suffix = randomUUID();
    const uid = `qm-admin-${suffix}`;
    const orgId = `qm-org-${suffix}`;
    const nameEn = `qm Queue ${suffix}`;
    const memory = createTransactionalMemoryDb();
    memory.seedDoc(`organizations/${orgId}`, {
      orgId, adminUid: uid, deletedAt: null, nameAr: null, nameEn: `qm Org ${suffix}`,
      activeQueueCount: 0, activePrefixes: {},
    });
    const existing = { fallbackCode: "ABC234", orgId, queueId: `qm-existing-${suffix}` };
    memory.seedDoc("queueCodes/ABC234", existing);
    const codes = ["ABC234", "ABL234", "XYZ678"];
    const commands = new QueueManagementService({
      db: memory.db as unknown as Firestore,
      now: () => new Date("2026-12-19T09:15:00.456Z"),
      generateCode: () => codes.shift()!,
      hostingOrigin: () => "https://qm.example.test",
    });
    const response = await commands.createQueue(
      { uid, role: "service_provider" },
      { orgId, requestId: randomUUID(), nameEn: ` ${nameEn} ` },
    );

    expect(response.queue).toEqual({
      queueId: expect.any(String),
      orgId, nameAr: null, nameEn, prefix: "A", status: "closed", archived: false,
      fallbackCode: "XYZ678", qrUrl: "https://qm.example.test/q/XYZ678",
      defaultServiceMinutes: 5, alertThreshold: 2, graceTimerMinutes: 3, capacityCap: null,
      effectiveAvgServiceMinutes: 5, currentSessionId: null,
      createdAt: "2026-12-19T09:15:00Z", updatedAt: "2026-12-19T09:15:00Z",
    });
    expect(memory.getDoc("queueCodes/ABC234")).toEqual(existing);
    expect(memory.getDoc("queueCodes/ABL234")).toBeUndefined();
    expect(memory.getDoc("queueCodes/XYZ678")).toMatchObject({
      orgId, queueId: response.queue.queueId, fallbackCode: "XYZ678",
    });
    expect(memory.getDoc(`organizations/${orgId}`)).toMatchObject({
      activeQueueCount: 1, activePrefixes: { A: response.queue.queueId },
    });
    expect(memory.getDoc(`publicQueueProjections/${response.queue.queueId}`)).toMatchObject({
      alertThreshold: 2,
    });
  });

  it("mirrors explicit and updated alertThreshold onto publicQueueProjections", async () => {
    const suffix = randomUUID();
    const uid = `qm-admin-${suffix}`;
    const orgId = `qm-org-${suffix}`;
    const memory = createTransactionalMemoryDb();
    memory.seedDoc(`organizations/${orgId}`, {
      orgId, adminUid: uid, deletedAt: null, nameAr: null, nameEn: `qm Org ${suffix}`,
      activeQueueCount: 0, activePrefixes: {},
    });
    const createdAt = Timestamp.fromDate(new Date("2026-12-19T09:15:00Z"));
    // The memory store copies Timestamp fields as plain objects.
    const db = {
      ...memory.db,
      runTransaction<T>(execute: (transaction: Transaction) => Promise<T>): Promise<T> {
        return memory.db.runTransaction((tx) => execute({
          ...tx,
          async get(target: TeamDocRefLike | TeamQueryLike) {
            if (!("path" in target)) {
              return tx.get(target);
            }
            const snapshot = await tx.get(target);
            const data = snapshot.data();
            if (data && target.path.startsWith("queues/")) {
              data["createdAt"] = createdAt;
            }
            return { ...snapshot, data: () => data, get: (field: string) => data?.[field] };
          },
        } as unknown as Transaction));
      },
    };
    const commands = new QueueManagementService({
      db: db as unknown as Firestore,
      now: () => createdAt.toDate(),
      generateCode: () => "K7M4P9",
      hostingOrigin: () => "https://qm.example.test",
    });
    const caller = { uid, role: "service_provider" };
    const explicit = await commands.createQueue(caller, {
      orgId, requestId: randomUUID(), nameEn: "Alert Desk", prefix: "C",
      alertThreshold: 4,
    });
    expect(memory.getDoc(`publicQueueProjections/${explicit.queue.queueId}`)).toMatchObject({
      alertThreshold: 4,
    });

    await commands.updateQueueConfig(caller, {
      orgId, queueId: explicit.queue.queueId, alertThreshold: 7,
    });
    expect(memory.getDoc(`publicQueueProjections/${explicit.queue.queueId}`)).toMatchObject({
      alertThreshold: 7,
    });

    await commands.updateQueueConfig(caller, {
      orgId, queueId: explicit.queue.queueId, capacityCap: 25,
    });
    expect(memory.getDoc(`publicQueueProjections/${explicit.queue.queueId}`)).toMatchObject({
      alertThreshold: 7, capacityCap: 25,
    });
  });
  it("replays the original creation before expiry and permits a fresh request at 24 hours", async () => {
    const suffix = randomUUID();
    const uid = `qm-admin-${suffix}`;
    const orgId = `qm-org-${suffix}`;
    const nameEn = `qm Queue ${suffix}`;
    const memory = createTransactionalMemoryDb();
    memory.seedDoc(`organizations/${orgId}`, {
      orgId, adminUid: uid, deletedAt: null, nameAr: null, nameEn: `qm Org ${suffix}`,
      activeQueueCount: 0, activePrefixes: {},
    });
    const start = Date.parse("2026-12-19T09:15:00Z");
    let clock = start;
    const codes = ["ABC234", "XYZ678"];
    const commands = new QueueManagementService({
      db: memory.db as unknown as Firestore,
      now: () => new Date(clock),
      generateCode: () => codes.shift()!,
      hostingOrigin: () => "https://qm.example.test",
    });
    const caller = { uid, role: "service_provider" };
    const input = { orgId, requestId: randomUUID(), nameEn };
    const original = await commands.createQueue(caller, input);
    clock = start + IDEMPOTENCY_TTL_MS - 1;
    await expect(commands.createQueue(caller, { ...input, prefix: "B" })).resolves.toEqual(original);
    clock++;
    const fresh = await commands.createQueue(caller, { ...input, prefix: "B" });
    expect(fresh.queue).toMatchObject({ prefix: "B", fallbackCode: "XYZ678" });
    expect(fresh.queue.queueId).not.toBe(original.queue.queueId);
    expect(memory.getDoc(`organizations/${orgId}`)).toMatchObject({ activeQueueCount: 2 });
  });

  it.each([
    { origin: null, candidate: "XYZ678", errorCode: "internal_error" },
    { origin: "https://qm.example.test", candidate: "ABC234", errorCode: "conflict_retry" },
  ])("leaves reservations untouched on $errorCode", async ({ origin, candidate, errorCode }) => {
    const suffix = randomUUID();
    const uid = `qm-admin-${suffix}`;
    const orgId = `qm-org-${suffix}`;
    const memory = createTransactionalMemoryDb();
    memory.seedDoc(`organizations/${orgId}`, {
      orgId, adminUid: uid, deletedAt: null, nameAr: null, nameEn: `qm Org ${suffix}`,
      activeQueueCount: 0, activePrefixes: {},
    });
    memory.seedDoc("queueCodes/ABC234", { orgId, queueId: `qm-reserved-${suffix}` });
    const entries: unknown[] = [];
    const commands = new QueueManagementService({
      db: memory.db as unknown as Firestore,
      generateCode: () => candidate,
      hostingOrigin: () => origin,
      logger: createStructuredLogger({ sink: (entry) => entries.push(entry) }),
    });
    await expect(commands.createQueue(
      { uid, role: "service_provider" },
      { orgId, requestId: randomUUID(), nameEn: `qm Queue ${suffix}` },
    )).rejects.toMatchObject({ details: { errorCode } });
    expect([...memory.store.keys()].sort()).toEqual([`organizations/${orgId}`, "queueCodes/ABC234"]);
    expect(memory.getDoc(`organizations/${orgId}`)).toMatchObject({
      activeQueueCount: 0, activePrefixes: {},
    });
    if (origin === null) {
      expect(entries).toEqual([{
        severity: "ERROR", event: "queue_command_failed", timestamp: expect.any(String),
        context: { operation: "createQueue", errorCode: "internal_error" },
      }]);
    }
  });
});
