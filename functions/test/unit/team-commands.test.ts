import { describe, expect, it } from "vitest";
import {
  createStaffInvite,
  executeCreateStaffInvite,
  executeManageStaffMember,
  executeRedeemStaffInvite,
  executeRevokeStaffInvite,
  manageStaffMember,
  redeemStaffInvite,
  revokeStaffInvite,
} from "../../src/commands/team";
import { createTransactionalMemoryDb } from "./memory-firestore";

const ADMIN_UID = "usr_admin_001";
const OTHER_ADMIN_UID = "usr_admin_002";
const ORG_ID = "org_11223344556677889900";
const QUEUE_ID = "que_active_01";
const REQ_1 = "550e8400-e29b-41d4-a716-446655440011";
const REQ_2 = "550e8400-e29b-41d4-a716-446655440012";

function seedOrgWithQueue(
  mem: ReturnType<typeof createTransactionalMemoryDb>,
  t0: Date,
  staffCount = 0,
) {
  mem.seedDoc(`organizations/${ORG_ID}`, {
    orgId: ORG_ID,
    nameAr: "عيادة الأمل",
    nameEn: "Al-Amal Clinic",
    category: "clinic",
    adminUid: ADMIN_UID,
    activeQueueCount: 1,
    staffCount,
    activePrefixes: { A: QUEUE_ID },
    deletedAt: null,
    purgeChildrenAt: null,
    createdAt: t0,
    updatedAt: t0,
  });
  mem.seedDoc(`queues/${QUEUE_ID}`, {
    queueId: QUEUE_ID,
    orgId: ORG_ID,
    nameAr: "الاستقبال",
    nameEn: "Reception",
    archived: false,
    assignedStaffUids: [],
    createdAt: t0,
    updatedAt: t0,
  });
}

describe("API-08 revokeStaffInvite (unit)", () => {
  it("revokes pending invite, deletes DB-06 lookup, frees slot idempotently, and rejects invalid states", async () => {
    const t0 = new Date("2026-12-17T08:00:00Z");
    const t1 = new Date("2026-12-17T09:00:00Z");
    const mem = createTransactionalMemoryDb();
    seedOrgWithQueue(mem, t0, 9);

    const created = await executeCreateStaffInvite(
      {
        auth: { uid: ADMIN_UID, role: "service_provider", emailVerified: true },
        data: {
          requestId: REQ_1,
          orgId: ORG_ID,
          assignedQueueIds: [QUEUE_ID],
        },
      },
      {
        db: mem.db,
        now: () => t0,
        generateCode: () => "RVK23456",
      },
    );

    // 10th slot is occupied before revocation
    await expect(
      executeCreateStaffInvite(
        {
          auth: { uid: ADMIN_UID, role: "service_provider", emailVerified: true },
          data: {
            requestId: REQ_2,
            orgId: ORG_ID,
            assignedQueueIds: [QUEUE_ID],
          },
        },
        { db: mem.db, now: () => t1 },
      ),
    ).rejects.toMatchObject({
      code: "failed-precondition",
      details: { errorCode: "staff_cap_reached" },
    });

    // Wrong admin rejected
    await expect(
      executeRevokeStaffInvite(
        {
          auth: { uid: OTHER_ADMIN_UID, role: "service_provider", emailVerified: true },
          data: { orgId: ORG_ID, inviteId: created.invite.inviteId },
        },
        { db: mem.db, now: () => t1 },
      ),
    ).rejects.toMatchObject({
      code: "permission-denied",
      details: { errorCode: "forbidden_org_access" },
    });

    // Revoke succeeds, deletes DB-06, sets purgeAt = t1 + 30d
    const revoked = await executeRevokeStaffInvite(
      {
        auth: { uid: ADMIN_UID, role: "service_provider", emailVerified: true },
        data: { orgId: ORG_ID, inviteId: created.invite.inviteId },
      },
      { db: mem.db, now: () => t1 },
    );
    expect(revoked).toEqual({
      inviteId: created.invite.inviteId,
      status: "revoked",
    });
    expect(mem.getDoc(`inviteCodes/${created.invite.inviteCode}`)).toBeUndefined();
    const inviteDoc = mem.getDoc(`staffInvites/${created.invite.inviteId}`);
    expect(inviteDoc?.["status"]).toBe("revoked");
    expect((inviteDoc?.["purgeAt"] as Date).getTime()).toBe(
      t1.getTime() + 30 * 24 * 60 * 60 * 1000,
    );

    // Repeated revocation is idempotent and does not alter staffCount or free another slot
    const repeated = await executeRevokeStaffInvite(
      {
        auth: { uid: ADMIN_UID, role: "service_provider", emailVerified: true },
        data: { orgId: ORG_ID, inviteId: created.invite.inviteId },
      },
      { db: mem.db, now: () => new Date(t1.getTime() + 5000) },
    );
    expect(repeated).toEqual({
      inviteId: created.invite.inviteId,
      status: "revoked",
    });
    expect(mem.getDoc(`organizations/${ORG_ID}`)?.["staffCount"]).toBe(9);

    // 24h replay of API-07 after API-08 revoke still returns original invite snapshot
    const replayAfterRevoke = await executeCreateStaffInvite(
      {
        auth: { uid: ADMIN_UID, role: "service_provider", emailVerified: true },
        data: {
          requestId: REQ_1,
          orgId: ORG_ID,
          assignedQueueIds: [QUEUE_ID],
        },
      },
      { db: mem.db, now: () => new Date(t1.getTime() + 5500) },
    );
    expect(replayAfterRevoke).toEqual(created);

    // Freed 10th slot can now be used once
    const replacement = await executeCreateStaffInvite(
      {
        auth: { uid: ADMIN_UID, role: "service_provider", emailVerified: true },
        data: {
          requestId: REQ_2,
          orgId: ORG_ID,
          assignedQueueIds: [QUEUE_ID],
        },
      },
      { db: mem.db, now: () => new Date(t1.getTime() + 6000), generateCode: () => "NEW99223" },
    );
    expect(replacement.invite.inviteCode).toBe("NEW99223");

    // Cannot revoke a redeemed or missing invite
    mem.seedDoc("staffInvites/inv_redeemed", {
      inviteId: "inv_redeemed",
      orgId: ORG_ID,
      inviteCode: "USED2345",
      status: "redeemed",
      expiresAt: new Date(t1.getTime() + 86400_000),
    });
    await expect(
      executeRevokeStaffInvite(
        {
          auth: { uid: ADMIN_UID, role: "service_provider", emailVerified: true },
          data: { orgId: ORG_ID, inviteId: "inv_redeemed" },
        },
        { db: mem.db, now: () => t1 },
      ),
    ).rejects.toMatchObject({
      code: "not-found",
      details: { errorCode: "invite_invalid_or_expired" },
    });
  });
});

describe("API-09 redeemStaffInvite (unit)", () => {
  const STAFF_UID = "usr_staff_001";
  const STAFF_2_UID = "usr_staff_002";
  const CUSTOMER_UID = "usr_cust_001";

  function seedProviderUser(
    mem: ReturnType<typeof createTransactionalMemoryDb>,
    uid: string,
    t0: Date,
    overrides: Record<string, unknown> = {},
  ) {
    mem.seedDoc(`users/${uid}`, {
      uid,
      role: "service_provider",
      displayName: "Tarek Mansour",
      language: "en",
      orgId: null,
      memberRole: null,
      assignedQueueIds: [],
      hasFcmToken: false,
      lastJoinAt: null,
      createdAt: t0,
      updatedAt: t0,
      ...overrides,
    });
  }

  it("trims and uppercases codes, redeems reserved 10th slot regardless of invite email, and updates DB-01/03/04/05/06/07 atomically", async () => {
    const t0 = new Date("2026-12-17T08:00:00Z");
    const tRedeem = new Date("2026-12-24T07:59:59Z"); // 1s before 7d expiry
    const mem = createTransactionalMemoryDb();
    seedOrgWithQueue(mem, t0, 9);
    seedProviderUser(mem, STAFF_UID, t0);

    const created = await executeCreateStaffInvite(
      {
        auth: { uid: ADMIN_UID, role: "service_provider", emailVerified: true },
        data: {
          requestId: REQ_1,
          orgId: ORG_ID,
          assignedQueueIds: [QUEUE_ID],
          email: "other-address@example.com",
        },
      },
      { db: mem.db, now: () => t0, generateCode: () => "W4K9R2NP" },
    );

    const redeemed = await executeRedeemStaffInvite(
      {
        auth: { uid: STAFF_UID, role: "service_provider", emailVerified: true },
        data: { inviteCode: "  w4k9r2np  " },
      },
      { db: mem.db, now: () => tRedeem },
    );

    expect(redeemed).toEqual({
      organization: {
        orgId: ORG_ID,
        nameAr: "عيادة الأمل",
        nameEn: "Al-Amal Clinic",
        category: "clinic",
        adminUid: ADMIN_UID,
        activeQueueCount: 1,
        staffCount: 10,
        createdAt: "2026-12-17T08:00:00Z",
        updatedAt: "2026-12-24T07:59:59Z",
      },
      assignedQueueIds: [QUEUE_ID],
    });

    expect(mem.getDoc(`inviteCodes/W4K9R2NP`)).toBeUndefined();
    expect(mem.getDoc(`staffInvites/${created.invite.inviteId}`)).toMatchObject({
      status: "redeemed",
      redeemedByUid: STAFF_UID,
    });
    expect(mem.getDoc(`staffMembers/${ORG_ID}_${STAFF_UID}`)).toMatchObject({
      orgId: ORG_ID,
      uid: STAFF_UID,
      displayName: "Tarek Mansour",
      memberRole: "staff",
      assignedQueueIds: [QUEUE_ID],
    });
    expect(mem.getDoc(`users/${STAFF_UID}`)).toMatchObject({
      orgId: ORG_ID,
      memberRole: "staff",
      assignedQueueIds: [QUEUE_ID],
    });
    expect(mem.getDoc(`queues/${QUEUE_ID}`)?.["assignedStaffUids"]).toEqual([STAFF_UID]);
  });

  it("rejects customers, unverified providers, affiliated providers, exact 7-day expiry, invalid assignments, and counts failed attempts toward 5/60s rate limit", async () => {
    const t0 = new Date("2026-12-17T08:00:00Z");
    const exactExpiry = new Date("2026-12-24T08:00:00Z");
    const mem = createTransactionalMemoryDb();
    seedOrgWithQueue(mem, t0, 0);
    seedProviderUser(mem, STAFF_UID, t0);
    seedProviderUser(mem, STAFF_2_UID, t0, { orgId: "org_other", memberRole: "staff" });

    await expect(
      executeRedeemStaffInvite(
        {
          auth: { uid: CUSTOMER_UID, role: "customer", emailVerified: true },
          data: { inviteCode: "W4K9R2NP" },
        },
        { db: mem.db, now: () => t0 },
      ),
    ).rejects.toMatchObject({
      code: "permission-denied",
      details: { errorCode: "customer_cannot_redeem_invite" },
    });

    await expect(
      executeRedeemStaffInvite(
        {
          auth: { uid: STAFF_UID, role: "service_provider", emailVerified: false },
          data: { inviteCode: "W4K9R2NP" },
        },
        { db: mem.db, now: () => t0 },
      ),
    ).rejects.toMatchObject({
      code: "failed-precondition",
      details: { errorCode: "email_not_verified" },
    });

    await executeCreateStaffInvite(
      {
        auth: { uid: ADMIN_UID, role: "service_provider", emailVerified: true },
        data: {
          requestId: REQ_1,
          orgId: ORG_ID,
          assignedQueueIds: [QUEUE_ID],
        },
      },
      { db: mem.db, now: () => t0, generateCode: () => "EXP23456" },
    );

    // Already affiliated provider rejected
    await expect(
      executeRedeemStaffInvite(
        {
          auth: { uid: STAFF_2_UID, role: "service_provider", emailVerified: true },
          data: { inviteCode: "EXP23456" },
        },
        { db: mem.db, now: () => t0 },
      ),
    ).rejects.toMatchObject({
      code: "failed-precondition",
      details: { errorCode: "already_in_organization" },
    });

    // Exact 7-day expiry rejected
    await expect(
      executeRedeemStaffInvite(
        {
          auth: { uid: STAFF_UID, role: "service_provider", emailVerified: true },
          data: { inviteCode: "EXP23456" },
        },
        { db: mem.db, now: () => exactExpiry },
      ),
    ).rejects.toMatchObject({
      code: "not-found",
      details: { errorCode: "invite_invalid_or_expired" },
    });

    // Invalid assignment (archived queue after invite creation) rejected
    const createdArchived = await executeCreateStaffInvite(
      {
        auth: { uid: ADMIN_UID, role: "service_provider", emailVerified: true },
        data: {
          requestId: REQ_2,
          orgId: ORG_ID,
          assignedQueueIds: [QUEUE_ID],
        },
      },
      {
        db: mem.db,
        now: () => new Date(t0.getTime() + 1000),
        generateCode: () => "ARC23456",
      },
    );
    mem.seedDoc(`queues/${QUEUE_ID}`, {
      ...mem.getDoc(`queues/${QUEUE_ID}`),
      archived: true,
    });
    await expect(
      executeRedeemStaffInvite(
        {
          auth: { uid: STAFF_UID, role: "service_provider", emailVerified: true },
          data: { inviteCode: createdArchived.invite.inviteCode },
        },
        { db: mem.db, now: () => new Date(t0.getTime() + 2000) },
      ),
    ).rejects.toMatchObject({
      code: "invalid-argument",
      details: { errorCode: "invalid_input", params: { field: "assignedQueueIds" } },
    });

    // STAFF_UID already made 2 failed attempts above (EXP23456 + ARC23456); 3 more failed attempts hit 5/60s cap
    for (let i = 0; i < 3; i++) {
      await expect(
        executeRedeemStaffInvite(
          {
            auth: { uid: STAFF_UID, role: "service_provider", emailVerified: true },
            data: { inviteCode: "MXYZ2345" },
          },
          { db: mem.db, now: () => new Date(exactExpiry.getTime() + 10_000) },
        ),
      ).rejects.toMatchObject({
        code: "not-found",
        details: { errorCode: "invite_invalid_or_expired" },
      });
    }

    // 6th attempt in the same 60s window (started at exactExpiry) throws rate_limited with retryAfterSeconds
    await expect(
      executeRedeemStaffInvite(
        {
          auth: { uid: STAFF_UID, role: "service_provider", emailVerified: true },
          data: { inviteCode: "MXYZ2345" },
        },
        { db: mem.db, now: () => new Date(exactExpiry.getTime() + 25_000) },
      ),
    ).rejects.toMatchObject({
      code: "resource-exhausted",
      details: { errorCode: "rate_limited", params: { retryAfterSeconds: 35 } },
    });
  });
});

describe("API-10 manageStaffMember (unit)", () => {
  const STAFF_UID = "usr_staff_manage_1";
  const QUEUE_2_ID = "que_active_02";
  const QUEUE_ARCHIVED_ID = "que_archived_03";

  it("reassigns 0 or more eligible queues, updates mirrors, blocks self-targeting and non-admin, and removes membership atomically", async () => {
    const t0 = new Date("2026-12-17T08:00:00Z");
    const t1 = new Date("2026-12-17T09:00:00Z");
    const t2 = new Date("2026-12-17T10:00:00Z");
    const t3 = new Date("2026-12-17T11:00:00Z");
    const mem = createTransactionalMemoryDb();
    seedOrgWithQueue(mem, t0, 1);
    mem.seedDoc(`queues/${QUEUE_2_ID}`, {
      queueId: QUEUE_2_ID,
      orgId: ORG_ID,
      nameAr: "المدفوعات",
      nameEn: "Payments",
      archived: false,
      assignedStaffUids: [],
      createdAt: t0,
      updatedAt: t0,
    });
    mem.seedDoc(`queues/${QUEUE_ARCHIVED_ID}`, {
      queueId: QUEUE_ARCHIVED_ID,
      orgId: ORG_ID,
      nameAr: "مؤرشف",
      nameEn: "Archived",
      archived: true,
      assignedStaffUids: [],
      createdAt: t0,
      updatedAt: t0,
    });
    mem.seedDoc(`users/${STAFF_UID}`, {
      uid: STAFF_UID,
      role: "service_provider",
      displayName: "Mona Ali",
      language: "ar",
      orgId: ORG_ID,
      memberRole: "staff",
      assignedQueueIds: [QUEUE_ID],
      hasFcmToken: false,
      createdAt: t0,
      updatedAt: t0,
    });
    mem.seedDoc(`staffMembers/${ORG_ID}_${STAFF_UID}`, {
      orgId: ORG_ID,
      uid: STAFF_UID,
      displayName: "Mona Ali",
      memberRole: "staff",
      assignedQueueIds: [QUEUE_ID],
      joinedAt: t0,
      updatedAt: t0,
    });
    mem.seedDoc(`queues/${QUEUE_ID}`, {
      ...mem.getDoc(`queues/${QUEUE_ID}`),
      assignedStaffUids: [STAFF_UID],
    });

    // Reject self-targeting
    await expect(
      executeManageStaffMember(
        {
          auth: { uid: ADMIN_UID, role: "service_provider", emailVerified: true },
          data: {
            orgId: ORG_ID,
            staffUid: ADMIN_UID,
            action: "remove",
          },
        },
        { db: mem.db, now: () => t1 },
      ),
    ).rejects.toMatchObject({
      code: "invalid-argument",
      details: { errorCode: "invalid_input", params: { field: "staffUid" } },
    });

    // Reject non-admin Staff caller
    await expect(
      executeManageStaffMember(
        {
          auth: { uid: STAFF_UID, role: "service_provider", emailVerified: true },
          data: {
            orgId: ORG_ID,
            staffUid: "usr_other_staff",
            action: "remove",
          },
        },
        { db: mem.db, now: () => t1 },
      ),
    ).rejects.toMatchObject({
      code: "permission-denied",
      details: { errorCode: "forbidden_org_access" },
    });

    // Reject archived Queue assignment
    await expect(
      executeManageStaffMember(
        {
          auth: { uid: ADMIN_UID, role: "service_provider", emailVerified: true },
          data: {
            orgId: ORG_ID,
            staffUid: STAFF_UID,
            action: "assignQueues",
            assignedQueueIds: [QUEUE_ARCHIVED_ID],
          },
        },
        { db: mem.db, now: () => t1 },
      ),
    ).rejects.toMatchObject({
      code: "invalid-argument",
      details: { errorCode: "invalid_input", params: { field: "assignedQueueIds" } },
    });

    // Reassign from QUEUE_ID to QUEUE_2_ID
    const reassigned = await executeManageStaffMember(
      {
        auth: { uid: ADMIN_UID, role: "service_provider", emailVerified: true },
        data: {
          orgId: ORG_ID,
          staffUid: STAFF_UID,
          action: "assignQueues",
          assignedQueueIds: [QUEUE_2_ID],
        },
      },
      { db: mem.db, now: () => t1 },
    );
    expect(reassigned).toEqual({
      staffMember: {
        uid: STAFF_UID,
        displayName: "Mona Ali",
        memberRole: "staff",
        assignedQueueIds: [QUEUE_2_ID],
        joinedAt: "2026-12-17T08:00:00Z",
      },
    });
    expect(mem.getDoc(`queues/${QUEUE_ID}`)?.["assignedStaffUids"]).toEqual([]);
    expect(mem.getDoc(`queues/${QUEUE_2_ID}`)?.["assignedStaffUids"]).toEqual([STAFF_UID]);
    expect(mem.getDoc(`users/${STAFF_UID}`)?.["assignedQueueIds"]).toEqual([QUEUE_2_ID]);

    // Reassign to zero queues ([])
    const clearedQueues = await executeManageStaffMember(
      {
        auth: { uid: ADMIN_UID, role: "service_provider", emailVerified: true },
        data: {
          orgId: ORG_ID,
          staffUid: STAFF_UID,
          action: "assignQueues",
          assignedQueueIds: [],
        },
      },
      { db: mem.db, now: () => t2 },
    );
    expect(clearedQueues).toEqual({
      staffMember: {
        uid: STAFF_UID,
        displayName: "Mona Ali",
        memberRole: "staff",
        assignedQueueIds: [],
        joinedAt: "2026-12-17T08:00:00Z",
      },
    });
    expect(mem.getDoc(`queues/${QUEUE_2_ID}`)?.["assignedStaffUids"]).toEqual([]);
    expect(mem.getDoc(`users/${STAFF_UID}`)?.["assignedQueueIds"]).toEqual([]);

    // Re-assign QUEUE_ID then remove membership completely
    await executeManageStaffMember(
      {
        auth: { uid: ADMIN_UID, role: "service_provider", emailVerified: true },
        data: {
          orgId: ORG_ID,
          staffUid: STAFF_UID,
          action: "assignQueues",
          assignedQueueIds: [QUEUE_ID],
        },
      },
      { db: mem.db, now: () => t2 },
    );
    const removed = await executeManageStaffMember(
      {
        auth: { uid: ADMIN_UID, role: "service_provider", emailVerified: true },
        data: {
          orgId: ORG_ID,
          staffUid: STAFF_UID,
          action: "remove",
        },
      },
      { db: mem.db, now: () => t3 },
    );
    expect(removed).toEqual({ staffUid: STAFF_UID, removed: true });
    expect(mem.getDoc(`staffMembers/${ORG_ID}_${STAFF_UID}`)).toBeUndefined();
    expect(mem.getDoc(`organizations/${ORG_ID}`)?.["staffCount"]).toBe(0);
    expect(mem.getDoc(`users/${STAFF_UID}`)).toMatchObject({
      orgId: null,
      memberRole: null,
      assignedQueueIds: [],
    });
    expect(mem.getDoc(`queues/${QUEUE_ID}`)?.["assignedStaffUids"]).toEqual([]);
  });
});

describe("Cloud Functions v2 deployment options (SC-07, SC-08, SC-12)", () => {
  it("pins europe-west3, maxInstances 10, dawr-cmd-sa, and binds gmail-smtp-config only on API-07", () => {
    const callables = [
      { name: "createStaffInvite", fn: createStaffInvite, expectsSecret: true },
      { name: "revokeStaffInvite", fn: revokeStaffInvite, expectsSecret: false },
      { name: "redeemStaffInvite", fn: redeemStaffInvite, expectsSecret: false },
      { name: "manageStaffMember", fn: manageStaffMember, expectsSecret: false },
    ] as const;

    for (const item of callables) {
      const endpoint = (item.fn as unknown as {
        __endpoint: {
          region?: string[];
          maxInstances?: number;
          serviceAccountEmail?: string;
          secretEnvironmentVariables?: Array<{ key?: string }>;
        };
      }).__endpoint;

      expect(endpoint.region, item.name).toEqual(["europe-west3"]);
      expect(endpoint.maxInstances, item.name).toBe(10);
      expect(endpoint.serviceAccountEmail, item.name).toBe("dawr-cmd-sa@");
      const secretKeys = Array.isArray(endpoint.secretEnvironmentVariables)
        ? endpoint.secretEnvironmentVariables.map((s) => s.key)
        : [];
      if (item.expectsSecret) {
        expect(secretKeys, item.name).toEqual(["gmail-smtp-config"]);
      } else {
        expect(secretKeys, item.name).toEqual([]);
      }
    }
  });
});
