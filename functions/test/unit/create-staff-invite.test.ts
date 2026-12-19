import { describe, expect, it } from "vitest";
import {
  createStructuredLogger,
  getIdempotencyDocPath,
  getRateLimitDocPath,
  IDEMPOTENCY_TTL_MS,
  type StructuredLogEntry,
} from "../../src/shared";
import { executeCreateStaffInvite } from "../../src/commands/team";
import { createTransactionalMemoryDb } from "./memory-firestore";

const ADMIN_UID = "usr_admin_001";
const OTHER_ADMIN_UID = "usr_admin_002";
const ORG_ID = "org_11223344556677889900";
const OTHER_ORG_ID = "org_99887766554433221100";
const QUEUE_ACTIVE_ID = "que_active_01";
const QUEUE_ARCHIVED_ID = "que_archived_02";
const REQ_1 = "550e8400-e29b-41d4-a716-446655440001";
const REQ_2 = "550e8400-e29b-41d4-a716-446655440002";

function seedBaseOrg(db: ReturnType<typeof createTransactionalMemoryDb>, t0: Date) {
  db.seedDoc(`organizations/${ORG_ID}`, {
    orgId: ORG_ID,
    nameAr: "عيادة <الأمل>",
    nameEn: "Al-Amal Clinic",
    category: "clinic",
    adminUid: ADMIN_UID,
    activeQueueCount: 1,
    staffCount: 0,
    activePrefixes: { A: QUEUE_ACTIVE_ID },
    deletedAt: null,
    purgeChildrenAt: null,
    createdAt: t0,
    updatedAt: t0,
  });
  db.seedDoc(`queues/${QUEUE_ACTIVE_ID}`, {
    queueId: QUEUE_ACTIVE_ID,
    orgId: ORG_ID,
    nameAr: "الاستقبال",
    nameEn: "Reception",
    archived: false,
    assignedStaffUids: [],
    createdAt: t0,
    updatedAt: t0,
  });
  db.seedDoc(`queues/${QUEUE_ARCHIVED_ID}`, {
    queueId: QUEUE_ARCHIVED_ID,
    orgId: ORG_ID,
    nameAr: "أرشيف",
    nameEn: "Archived",
    archived: true,
    assignedStaffUids: [],
    createdAt: t0,
    updatedAt: t0,
  });
}

describe("API-07 createStaffInvite (unit)", () => {
  it("creates invite without email, leaves DB-14 untouched, and handles DB-06 code collision", async () => {
    const t0 = new Date("2026-12-17T08:20:00Z");
    const mem = createTransactionalMemoryDb();
    seedBaseOrg(mem, t0);
    mem.seedDoc("inviteCodes/COLLIDE2", {
      inviteCode: "COLLIDE2",
      inviteId: "inv_existing",
      orgId: OTHER_ORG_ID,
      createdAt: t0,
    });

    const codes = ["COLLIDE2", "W4K9R2NP"];
    let emailCalls = 0;

    const result = await executeCreateStaffInvite(
      {
        auth: { uid: ADMIN_UID, role: "service_provider", emailVerified: true },
        data: {
          requestId: REQ_1,
          orgId: ORG_ID,
          assignedQueueIds: [QUEUE_ACTIVE_ID],
        },
      },
      {
        db: mem.db,
        now: () => t0,
        generateCode: () => codes.shift() ?? "Z9X8C7V6",
        sendEmail: async () => {
          emailCalls++;
          return { status: "sent", emailSent: true };
        },
      },
    );

    expect(emailCalls).toBe(0);
    expect(result.emailSent).toBe(false);
    expect(result.invite).toMatchObject({
      orgId: ORG_ID,
      inviteCode: "W4K9R2NP",
      email: null,
      assignedQueueIds: [QUEUE_ACTIVE_ID],
      status: "pending",
      createdAt: "2026-12-17T08:20:00Z",
      expiresAt: "2026-12-24T08:20:00Z",
    });
    expect(mem.getDoc(`inviteCodes/W4K9R2NP`)).toMatchObject({
      inviteCode: "W4K9R2NP",
      inviteId: result.invite.inviteId,
      orgId: ORG_ID,
    });
    expect(mem.getDoc(getRateLimitDocPath(ORG_ID, "inviteEmail"))).toBeUndefined();
    expect(mem.getDoc(getIdempotencyDocPath(ADMIN_UID, REQ_1))).toMatchObject({
      operation: "createStaffInvite",
      emailDeliveryStatus: "not_requested",
      updatedAt: null,
      responseSnapshot: {
        invite: result.invite,
        emailSent: false,
      },
    });
  });

  it("rejects archived queues, non-admin callers, and enforces staffCount + activePendingInvites <= 10", async () => {
    const t0 = new Date("2026-12-17T08:20:00Z");
    const mem = createTransactionalMemoryDb();
    seedBaseOrg(mem, t0);

    await expect(
      executeCreateStaffInvite(
        {
          auth: { uid: ADMIN_UID, role: "service_provider", emailVerified: true },
          data: {
            requestId: REQ_1,
            orgId: ORG_ID,
            assignedQueueIds: [QUEUE_ARCHIVED_ID],
          },
        },
        { db: mem.db, now: () => t0 },
      ),
    ).rejects.toMatchObject({
      code: "invalid-argument",
      details: { errorCode: "invalid_input", params: { field: "assignedQueueIds" } },
    });

    await expect(
      executeCreateStaffInvite(
        {
          auth: { uid: OTHER_ADMIN_UID, role: "service_provider", emailVerified: true },
          data: {
            requestId: REQ_1,
            orgId: ORG_ID,
            assignedQueueIds: [QUEUE_ACTIVE_ID],
          },
        },
        { db: mem.db, now: () => t0 },
      ),
    ).rejects.toMatchObject({
      code: "permission-denied",
      details: { errorCode: "forbidden_org_access" },
    });

    // 8 active staff + 2 active pending + 1 expired pending (not counted) => 10th slot taken!
    mem.seedDoc(`organizations/${ORG_ID}`, {
      ...mem.getDoc(`organizations/${ORG_ID}`),
      staffCount: 8,
    });
    mem.seedDoc("staffInvites/inv_p1", {
      inviteId: "inv_p1",
      orgId: ORG_ID,
      status: "pending",
      expiresAt: new Date(t0.getTime() + 60_000),
    });
    mem.seedDoc("staffInvites/inv_p2", {
      inviteId: "inv_p2",
      orgId: ORG_ID,
      status: "pending",
      expiresAt: new Date(t0.getTime() + 60_000),
    });
    mem.seedDoc("staffInvites/inv_expired_unswept", {
      inviteId: "inv_expired_unswept",
      orgId: ORG_ID,
      status: "pending",
      expiresAt: new Date(t0.getTime() - 1000),
    });

    await expect(
      executeCreateStaffInvite(
        {
          auth: { uid: ADMIN_UID, role: "service_provider", emailVerified: true },
          data: {
            requestId: REQ_1,
            orgId: ORG_ID,
            assignedQueueIds: [QUEUE_ACTIVE_ID],
            email: "tenth@example.com",
          },
        },
        { db: mem.db, now: () => t0 },
      ),
    ).rejects.toMatchObject({
      code: "failed-precondition",
      details: { errorCode: "staff_cap_reached" },
    });
  });

  it("enforces SPEC-2.1.5 replay, contention retry single-send, interruption safety, caller isolation, and live Admin check", async () => {
    const t0 = new Date("2026-12-17T08:20:00Z");
    const mem = createTransactionalMemoryDb({ transactionRetriesBeforeCommit: 2 });
    seedBaseOrg(mem, t0);

    let sendCalls = 0;
    const first = await executeCreateStaffInvite(
      {
        auth: { uid: ADMIN_UID, role: "service_provider", emailVerified: true },
        data: {
          requestId: REQ_1,
          orgId: ORG_ID,
          assignedQueueIds: [QUEUE_ACTIVE_ID],
          email: "staff@example.com",
        },
      },
      {
        db: mem.db,
        now: () => t0,
        generateCode: () => "K9M4P2Q7",
        sendEmail: async () => {
          sendCalls++;
          return { status: "sent", emailSent: true };
        },
      },
    );

    expect(sendCalls).toBe(1);
    expect(first.emailSent).toBe(true);
    const idempDoc = mem.getDoc(getIdempotencyDocPath(ADMIN_UID, REQ_1));
    expect(idempDoc).toMatchObject({
      emailDeliveryStatus: "sent",
      responseSnapshot: { invite: first.invite, emailSent: true },
    });
    expect((idempDoc?.["expiresAt"] as Date).getTime()).toBe(
      t0.getTime() + IDEMPOTENCY_TTL_MS,
    );

    // Replay returns exact response without resending or hitting staff_cap_reached even if staffCount == 10
    mem.seedDoc(`organizations/${ORG_ID}`, {
      ...mem.getDoc(`organizations/${ORG_ID}`),
      staffCount: 10,
    });
    const replay = await executeCreateStaffInvite(
      {
        auth: { uid: ADMIN_UID, role: "service_provider", emailVerified: true },
        data: {
          requestId: REQ_1,
          orgId: ORG_ID,
          assignedQueueIds: [QUEUE_ACTIVE_ID],
          email: "staff@example.com",
        },
      },
      {
        db: mem.db,
        now: () => new Date(t0.getTime() + 60_000),
        sendEmail: async () => {
          sendCalls++;
          return { status: "sent", emailSent: true };
        },
      },
    );
    expect(replay).toEqual(first);
    expect(sendCalls).toBe(1);

    // Replay with mismatched orgId rejects with invalid_input
    mem.seedDoc(`organizations/${OTHER_ORG_ID}`, {
      orgId: OTHER_ORG_ID,
      nameAr: "أخرى",
      nameEn: "Other",
      category: "clinic",
      adminUid: ADMIN_UID,
      activeQueueCount: 0,
      staffCount: 0,
      activePrefixes: {},
      deletedAt: null,
      purgeChildrenAt: null,
      createdAt: t0,
      updatedAt: t0,
    });
    await expect(
      executeCreateStaffInvite(
        {
          auth: { uid: ADMIN_UID, role: "service_provider", emailVerified: true },
          data: {
            requestId: REQ_1,
            orgId: OTHER_ORG_ID,
            assignedQueueIds: [QUEUE_ACTIVE_ID],
          },
        },
        { db: mem.db, now: () => t0 },
      ),
    ).rejects.toMatchObject({
      code: "invalid-argument",
      details: { errorCode: "invalid_input", params: { field: "orgId" } },
    });

    // Different uid with same requestId is isolated
    mem.seedDoc(`organizations/${OTHER_ORG_ID}`, {
      ...mem.getDoc(`organizations/${OTHER_ORG_ID}`),
      adminUid: OTHER_ADMIN_UID,
    });
    mem.seedDoc("queues/que_other_01", {
      queueId: "que_other_01",
      orgId: OTHER_ORG_ID,
      nameAr: "شباك",
      nameEn: "Counter",
      archived: false,
      assignedStaffUids: [],
      createdAt: t0,
      updatedAt: t0,
    });
    const otherCaller = await executeCreateStaffInvite(
      {
        auth: { uid: OTHER_ADMIN_UID, role: "service_provider", emailVerified: true },
        data: {
          requestId: REQ_1,
          orgId: OTHER_ORG_ID,
          assignedQueueIds: ["que_other_01"],
        },
      },
      {
        db: mem.db,
        now: () => t0,
        generateCode: () => "M3N4P5Q6",
      },
    );
    expect(otherCaller.invite.orgId).toBe(OTHER_ORG_ID);
    expect(otherCaller.invite.inviteCode).toBe("M3N4P5Q6");

    // Interruption between EXT-03 send and DB-15 update: replay stays emailSent=false
    mem.seedDoc(`organizations/${ORG_ID}`, {
      ...mem.getDoc(`organizations/${ORG_ID}`),
      staffCount: 0,
    });
    const entries: StructuredLogEntry[] = [];
    const logger = createStructuredLogger({ sink: (e) => entries.push(e) });
    mem.failNextUpdateOn(getIdempotencyDocPath(ADMIN_UID, REQ_2));
    const interrupted = await executeCreateStaffInvite(
      {
        auth: { uid: ADMIN_UID, role: "service_provider", emailVerified: true },
        data: {
          requestId: REQ_2,
          orgId: ORG_ID,
          assignedQueueIds: [QUEUE_ACTIVE_ID],
          email: "lost@example.com",
        },
      },
      {
        db: mem.db,
        now: () => t0,
        logger,
        generateCode: () => "R7T8U9V2",
        sendEmail: async () => {
          sendCalls++;
          return { status: "sent", emailSent: true };
        },
      },
    );
    expect(interrupted.emailSent).toBe(true);
    expect(sendCalls).toBe(2);

    const replayAfterInterruption = await executeCreateStaffInvite(
      {
        auth: { uid: ADMIN_UID, role: "service_provider", emailVerified: true },
        data: {
          requestId: REQ_2,
          orgId: ORG_ID,
          assignedQueueIds: [QUEUE_ACTIVE_ID],
          email: "lost@example.com",
        },
      },
      {
        db: mem.db,
        now: () => new Date(t0.getTime() + 10_000),
        sendEmail: async () => {
          sendCalls++;
          return { status: "sent", emailSent: true };
        },
      },
    );
    expect(replayAfterInterruption.emailSent).toBe(false);
    expect(replayAfterInterruption.invite.inviteId).toBe(interrupted.invite.inviteId);
    expect(sendCalls).toBe(2);

    // Live Admin check enforced on replay
    mem.seedDoc(`organizations/${ORG_ID}`, {
      ...mem.getDoc(`organizations/${ORG_ID}`),
      deletedAt: new Date(t0.getTime() + 20_000),
    });
    await expect(
      executeCreateStaffInvite(
        {
          auth: { uid: ADMIN_UID, role: "service_provider", emailVerified: true },
          data: {
            requestId: REQ_1,
            orgId: ORG_ID,
            assignedQueueIds: [QUEUE_ACTIVE_ID],
          },
        },
        { db: mem.db, now: () => new Date(t0.getTime() + 30_000) },
      ),
    ).rejects.toMatchObject({
      code: "permission-denied",
      details: { errorCode: "forbidden_org_access" },
    });
  });

  it("rejects DB-15 operation mismatch via createStaffInvite and logs invite_email_quota_exhausted without PII", async () => {
    const t0 = new Date("2026-12-17T08:20:00Z");
    const mem = createTransactionalMemoryDb();
    seedBaseOrg(mem, t0);

    // Seed non-createStaffInvite DB-15 key -> createStaffInvite must reject with invalid_input
    const foreignReqId = "550e8400-e29b-41d4-a716-446655440077";
    mem.seedDoc(getIdempotencyDocPath(ADMIN_UID, foreignReqId), {
      uid: ADMIN_UID,
      requestId: foreignReqId,
      operation: "createOrganization",
      responseSnapshot: { organization: { orgId: ORG_ID } },
      createdAt: t0,
      expiresAt: new Date(t0.getTime() + IDEMPOTENCY_TTL_MS),
    });

    await expect(
      executeCreateStaffInvite(
        {
          auth: { uid: ADMIN_UID, role: "service_provider", emailVerified: true },
          data: {
            requestId: foreignReqId,
            orgId: ORG_ID,
            assignedQueueIds: [QUEUE_ACTIVE_ID],
          },
        },
        { db: mem.db, now: () => t0 },
      ),
    ).rejects.toMatchObject({
      code: "invalid-argument",
      details: { errorCode: "invalid_input", params: { field: "requestId" } },
    });

    // Exhaust 10/24h email quota -> 11th invite succeeds with emailSent=false and safe TR-23 log
    mem.seedDoc(getRateLimitDocPath(ORG_ID, "inviteEmail"), {
      scopeId: ORG_ID,
      action: "inviteEmail",
      windowStart: t0,
      count: 10,
      updatedAt: t0,
    });
    const entries: StructuredLogEntry[] = [];
    const logger = createStructuredLogger({
      component: "CommandAPI",
      sink: (e) => entries.push(e),
    });
    let emailCalls = 0;

    const capped = await executeCreateStaffInvite(
      {
        auth: { uid: ADMIN_UID, role: "service_provider", emailVerified: true },
        data: {
          requestId: REQ_1,
          orgId: ORG_ID,
          assignedQueueIds: [QUEUE_ACTIVE_ID],
          email: "capped.staff@example.com",
        },
      },
      {
        db: mem.db,
        now: () => new Date(t0.getTime() + 5_000),
        logger,
        generateCode: () => "CAP23456",
        sendEmail: async () => {
          emailCalls++;
          return { status: "sent", emailSent: true };
        },
      },
    );

    expect(emailCalls).toBe(0);
    expect(capped.emailSent).toBe(false);
    expect(capped.invite.inviteCode).toBe("CAP23456");
    expect(entries).toHaveLength(1);
    expect(entries[0]).toMatchObject({
      severity: "WARNING",
      event: "invite_email_quota_exhausted",
      context: {
        orgId: ORG_ID,
        inviteId: capped.invite.inviteId,
        requestId: REQ_1,
        count: 10,
        emailSent: false,
      },
    });
    const serialized = JSON.stringify(entries[0]);
    expect(serialized).not.toContain("capped.staff@example.com");
    expect(serialized).not.toContain("CAP23456");
  });
});
