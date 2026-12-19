import { randomUUID } from "node:crypto";
import type { Firestore } from "firebase-admin/firestore";
import { expect, it } from "vitest";
import { QueueJoinService } from "../../src/commands/queue-join/service";
import { createTransactionalMemoryDb } from "./memory-firestore";

it("charges malformed code guesses to the authenticated Customer's window", async () => {
  const memory = createTransactionalMemoryDb();
  const uid = `qj-unit-window-${randomUUID()}`;
  memory.seedDoc(`users/${uid}`, { role: "customer" });
  const service = new QueueJoinService({
    db: memory.db as unknown as Firestore,
    now: () => new Date("2026-12-19T10:00:00Z"),
    hostingOrigin: "https://demo-dawr.web.app",
  });

  const guess = { codeOrUrl: "not-a-code" };
  for (let attempt = 0; attempt < 10; attempt++) {
    await expect(service.lookup(uid, guess)).rejects.toMatchObject({
      details: { errorCode: "queue_code_invalid" },
    });
  }
  await expect(service.lookup(uid, guess)).rejects.toMatchObject({
    details: { errorCode: "rate_limited", params: { retryAfterSeconds: 60 } },
  });
});

it("rejects invalid payload shapes before accessing Firestore", async () => {
  const uid = `qj-unit-shape-${randomUUID()}`;
  const service = new QueueJoinService({
    db: {} as Firestore,
    hostingOrigin: "https://demo-dawr.web.app",
  });
  const cases = [
    { raw: null, field: "data" },
    { raw: [], field: "data" },
    { raw: {}, field: "codeOrUrl" },
    { raw: { codeOrUrl: 47 }, field: "codeOrUrl" },
    { raw: { codeOrUrl: ` ${"A".repeat(257)} ` }, field: "codeOrUrl" },
  ];
  for (const { raw, field } of cases) {
    for (const action of ["lookup", "join"] as const) {
      await expect(service[action](uid, raw)).rejects.toMatchObject({
        code: "invalid-argument",
        details: { errorCode: "invalid_input", params: { field } },
      });
    }
  }
});

it("fails closed for code and URL entry before accessing Firestore without a Hosting origin", async () => {
  const uid = `qj-unit-origin-${randomUUID()}`;
  const service = new QueueJoinService({
    db: {} as Firestore,
    hostingOrigin: null,
  });

  const code = { codeOrUrl: "K7M4P9" };
  const url = { codeOrUrl: "https://demo-dawr.web.app/q/K7M4P9" };
  await expect(service.lookup(uid, null)).rejects.toMatchObject({
    details: { errorCode: "invalid_input", params: { field: "data" } },
  });
  for (const data of [code, url]) {
    await expect(service.lookup(uid, data)).rejects.toMatchObject({ details: { errorCode: "internal_error" } });
    await expect(service.join(uid, data)).rejects.toMatchObject({ details: { errorCode: "internal_error" } });
  }
});
