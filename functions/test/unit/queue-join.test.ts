import { randomUUID } from "node:crypto";
import type { Firestore } from "firebase-admin/firestore";
import { expect, it } from "vitest";
import { QueueJoinService } from "../../src/commands/queue-join/service";
import { createTransactionalMemoryDb } from "./memory-firestore";

it("charges failed lookup input to the authenticated Customer's window", async () => {
  const memory = createTransactionalMemoryDb();
  const uid = `qj-unit-window-${randomUUID()}`;
  memory.seedDoc(`users/${uid}`, { role: "customer" });
  const service = new QueueJoinService({
    db: memory.db as unknown as Firestore,
    now: () => new Date("2026-12-19T10:00:00Z"),
    hostingOrigin: "https://demo-dawr.web.app",
  });

  for (let attempt = 0; attempt < 10; attempt++) {
    await expect(service.lookup(uid, {})).rejects.toMatchObject({
      details: { errorCode: "invalid_input", params: { field: "codeOrUrl" } },
    });
  }
  await expect(service.lookup(uid, {})).rejects.toMatchObject({
    details: { errorCode: "rate_limited", params: { retryAfterSeconds: 60 } },
  });
});

it("fails closed for both code and URL entry when Hosting has no resolved origin", async () => {
  const memory = createTransactionalMemoryDb();
  const uid = `qj-unit-origin-${randomUUID()}`;
  memory.seedDoc(`users/${uid}`, { role: "customer" });
  const service = new QueueJoinService({
    db: memory.db as unknown as Firestore,
    hostingOrigin: null,
  });

  const code = { codeOrUrl: "K7M4P9" };
  const url = { codeOrUrl: "https://demo-dawr.web.app/q/K7M4P9" };
  for (const data of [code, url]) {
    await expect(service.lookup(uid, data)).rejects.toMatchObject({ details: { errorCode: "internal_error" } });
    await expect(service.join(uid, data)).rejects.toMatchObject({ details: { errorCode: "internal_error" } });
  }
});
