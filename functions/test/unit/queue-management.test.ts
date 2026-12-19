import { randomUUID } from "node:crypto";
import type { Firestore } from "firebase-admin/firestore";
import { describe, expect, it } from "vitest";
import { QueueManagementService } from "../../src/commands/queues/service";
import { createStructuredLogger, IDEMPOTENCY_TTL_MS } from "../../src/shared";
import { createTransactionalMemoryDb } from "./memory-firestore";

describe("Queue management service", () => {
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
