import { HttpsError } from "firebase-functions/v2/https";
import { describe, expect, it } from "vitest";
import {
  createOrganization,
  deleteOrganization,
  updateOrganization,
} from "../../src/commands/organizations";
import { resolveProviderAuthContext } from "../../src/commands/organizations/auth";
import {
  executeCreateOrganization,
  executeDeleteOrganization,
  executeUpdateOrganization,
  type OrganizationStore,
  type OrganizationStoreTransaction,
  type ProviderAuthContext,
} from "../../src/commands/organizations/service";
import type { MemoryDocRef } from "./memory-firestore";

function createInMemoryOrgStore(initialDocs?: Record<string, Record<string, unknown>>): {
  store: Map<string, Record<string, unknown>>;
  orgStore: OrganizationStore<MemoryDocRef>;
} {
  const store = new Map<string, Record<string, unknown>>();
  if (initialDocs) {
    for (const [docPath, data] of Object.entries(initialDocs)) {
      store.set(docPath, structuredClone(data));
    }
  }

  let seq = 0;

  const orgStore: OrganizationStore<MemoryDocRef> = {
    doc(documentPath: string) {
      return { path: documentPath };
    },
    generateOrgId() {
      seq += 1;
      return `org_generated_${String(seq).padStart(6, "0")}`;
    },
    async runTransaction<T>(
      fn: (tx: OrganizationStoreTransaction<MemoryDocRef>) => Promise<T>,
    ): Promise<T> {
      const tx: OrganizationStoreTransaction<MemoryDocRef> = {
        async get(ref: MemoryDocRef) {
          const data = store.get(ref.path);
          return {
            exists: data !== undefined,
            data: () => (data ? structuredClone(data) : undefined),
          };
        },
        set(ref: MemoryDocRef, data: Record<string, unknown>) {
          store.set(ref.path, structuredClone(data));
        },
        update(ref: MemoryDocRef, fields: Record<string, unknown>) {
          const existing = store.get(ref.path);
          if (!existing) {
            throw new Error(`Cannot update missing doc ${ref.path}`);
          }
          store.set(ref.path, { ...existing, ...structuredClone(fields) });
        },
        delete(ref: MemoryDocRef) {
          store.delete(ref.path);
        },
        async listOrgQueues(orgId, options) {
          const results: { queueId: string; data: Record<string, unknown> }[] = [];
          for (const [docPath, value] of store.entries()) {
            if (!docPath.startsWith("queues/")) {
              continue;
            }
            if (value["orgId"] !== orgId) {
              continue;
            }
            if (options?.archivedOnly === false && value["archived"] !== false) {
              continue;
            }
            results.push({
              queueId: docPath.slice("queues/".length),
              data: structuredClone(value),
            });
          }
          return results;
        },
        async listOrgStaffMembers(orgId) {
          const results: { docId: string; uid: string }[] = [];
          for (const [docPath, value] of store.entries()) {
            if (!docPath.startsWith("staffMembers/") || value["orgId"] !== orgId) {
              continue;
            }
            results.push({
              docId: docPath.slice("staffMembers/".length),
              uid: String(value["uid"]),
            });
          }
          return results;
        },
        async listPendingOrgInvites(orgId) {
          const results: { inviteId: string; inviteCode: string | null }[] = [];
          for (const [docPath, value] of store.entries()) {
            if (
              !docPath.startsWith("staffInvites/") ||
              value["orgId"] !== orgId ||
              value["status"] !== "pending"
            ) {
              continue;
            }
            results.push({
              inviteId: docPath.slice("staffInvites/".length),
              inviteCode:
                typeof value["inviteCode"] === "string" ? value["inviteCode"] : null,
            });
          }
          return results;
        },
        async hasActiveTicketsInSession(orgId, queueId, sessionId) {
          const activeStatuses = new Set(["waiting", "called", "serving"]);
          for (const [docPath, value] of store.entries()) {
            if (!docPath.startsWith("tickets/")) {
              continue;
            }
            if (
              value["orgId"] === orgId &&
              value["queueId"] === queueId &&
              value["sessionId"] === sessionId &&
              activeStatuses.has(String(value["status"]))
            ) {
              return true;
            }
          }
          return false;
        },
      };
      return fn(tx);
    },
  };

  return { store, orgStore };
}

function makeProviderAuth(overrides?: Partial<ProviderAuthContext>): ProviderAuthContext {
  return {
    uid: "usr_provider_001",
    role: "service_provider",
    emailVerified: true,
    authTimeSeconds: 1_765_958_400,
    ...overrides,
  };
}

function expectDawrError(
  err: unknown,
  expectedGrpcCode: string,
  expectedErrorCode: string,
  expectedField?: string,
): void {
  expect(err).toBeInstanceOf(HttpsError);
  const httpsErr = err as HttpsError;
  expect(httpsErr.code).toBe(expectedGrpcCode);
  const details = httpsErr.details as { errorCode?: string; params?: { field?: string } };
  expect(details.errorCode).toBe(expectedErrorCode);
  if (expectedField !== undefined) {
    expect(details.params?.field).toBe(expectedField);
  }
}

describe("API-04 createOrganization (unit)", () => {
  const now = new Date("2026-12-17T08:10:00Z");
  const requestId = "550e8400-e29b-41d4-a716-446655440001";

  it("atomically creates DB-03 Organization, updates DB-01 caller mirrors, writes DB-15 idempotency key, and omits DB-04", async () => {
    const { store, orgStore } = createInMemoryOrgStore({
      "users/usr_provider_001": {
        uid: "usr_provider_001",
        role: "service_provider",
        displayName: "Dr. Mona",
        language: "ar",
        orgId: null,
        memberRole: null,
        assignedQueueIds: [],
        hasFcmToken: false,
        lastJoinAt: null,
        createdAt: new Date("2026-12-17T08:00:00Z"),
        updatedAt: new Date("2026-12-17T08:00:00Z"),
      },
    });

    const result = await executeCreateOrganization(
      { store: orgStore, now: () => now },
      makeProviderAuth(),
      {
        requestId: `  ${requestId}  `,
        nameAr: "  شؤون الطلاب - كلية الهندسة  ",
        nameEn: "  Student Affairs - Faculty of Engineering  ",
        category: "university_office",
      },
    );

    expect(result).toEqual({
      organization: {
        orgId: "org_generated_000001",
        nameAr: "شؤون الطلاب - كلية الهندسة",
        nameEn: "Student Affairs - Faculty of Engineering",
        category: "university_office",
        adminUid: "usr_provider_001",
        activeQueueCount: 0,
        staffCount: 0,
        createdAt: "2026-12-17T08:10:00Z",
        updatedAt: "2026-12-17T08:10:00Z",
      },
    });

    const orgDoc = store.get("organizations/org_generated_000001");
    expect(orgDoc).toEqual({
      orgId: "org_generated_000001",
      nameAr: "شؤون الطلاب - كلية الهندسة",
      nameEn: "Student Affairs - Faculty of Engineering",
      category: "university_office",
      adminUid: "usr_provider_001",
      activeQueueCount: 0,
      staffCount: 0,
      activePrefixes: {},
      deletedAt: null,
      purgeChildrenAt: null,
      createdAt: now,
      updatedAt: now,
    });

    const userDoc = store.get("users/usr_provider_001");
    expect(userDoc?.["orgId"]).toBe("org_generated_000001");
    expect(userDoc?.["memberRole"]).toBe("admin");
    expect(userDoc?.["assignedQueueIds"]).toEqual([]);
    expect(userDoc?.["role"]).toBe("service_provider");

    // Admin membership lives on DB-03.adminUid, never in DB-04 staffMembers.
    expect(store.has("staffMembers/org_generated_000001_usr_provider_001")).toBe(false);
    expect(store.has(`idempotencyKeys/usr_provider_001_${requestId}`)).toBe(true);
  });

  it("supports single-language Arabic-only or English-only names with explicit null for the omitted language", async () => {
    const { store, orgStore } = createInMemoryOrgStore({
      "users/usr_ar": {
        uid: "usr_ar",
        role: "service_provider",
        orgId: null,
        memberRole: null,
        assignedQueueIds: [],
      },
      "users/usr_en": {
        uid: "usr_en",
        role: "service_provider",
        orgId: null,
        memberRole: null,
        assignedQueueIds: [],
      },
    });

    const arResult = await executeCreateOrganization(
      { store: orgStore, now: () => now },
      makeProviderAuth({ uid: "usr_ar" }),
      {
        requestId,
        nameAr: "عيادة النيل",
        category: "clinic",
      },
    );
    expect(arResult.organization.nameAr).toBe("عيادة النيل");
    expect(arResult.organization.nameEn).toBeNull();
    expect(store.get(`organizations/${arResult.organization.orgId}`)?.["nameEn"]).toBeNull();

    const enResult = await executeCreateOrganization(
      { store: orgStore, now: () => now },
      makeProviderAuth({ uid: "usr_en" }),
      {
        requestId,
        nameAr: null,
        nameEn: "Cairo Barber",
        category: "barbershop",
      },
    );
    expect(enResult.organization.nameAr).toBeNull();
    expect(enResult.organization.nameEn).toBe("Cairo Barber");
  });

  it("replays the original Organization within 24 hours for the same requestId even though DB-01.orgId is now populated", async () => {
    const { store, orgStore } = createInMemoryOrgStore({
      "users/usr_provider_001": {
        uid: "usr_provider_001",
        role: "service_provider",
        orgId: null,
        memberRole: null,
        assignedQueueIds: [],
      },
    });

    const first = await executeCreateOrganization(
      { store: orgStore, now: () => now },
      makeProviderAuth(),
      {
        requestId,
        nameEn: "Service Hub",
        category: "service_center",
      },
    );

    const within24h = new Date(now.getTime() + 24 * 60 * 60 * 1000 - 1000);
    const replay = await executeCreateOrganization(
      { store: orgStore, now: () => within24h },
      makeProviderAuth(),
      {
        requestId,
        nameEn: "Different Name Ignored On Replay",
        category: "other",
      },
    );

    expect(replay).toEqual(first);
    expect([...store.keys()].filter((k) => k.startsWith("organizations/"))).toHaveLength(1);
  });

  it("rejects Customers, pre-role users, unverified providers, missing profiles, existing members, and invalid inputs", async () => {
    const { orgStore } = createInMemoryOrgStore({
      "users/usr_existing": {
        uid: "usr_existing",
        role: "service_provider",
        orgId: "org_existing_01",
        memberRole: "staff",
        assignedQueueIds: ["que_1"],
      },
      "users/usr_ready": {
        uid: "usr_ready",
        role: "service_provider",
        orgId: null,
        memberRole: null,
        assignedQueueIds: [],
      },
    });

    try {
      await executeCreateOrganization(
        { store: orgStore, now: () => now },
        makeProviderAuth({ role: "customer" }),
        { requestId, nameEn: "Valid Org", category: "clinic" },
      );
      expect.unreachable();
    } catch (err) {
      expectDawrError(err, "permission-denied", "forbidden_role");
    }

    try {
      await executeCreateOrganization(
        { store: orgStore, now: () => now },
        makeProviderAuth({ role: null }),
        { requestId, nameEn: "Valid Org", category: "clinic" },
      );
      expect.unreachable();
    } catch (err) {
      expectDawrError(err, "permission-denied", "forbidden_role");
    }

    try {
      await executeCreateOrganization(
        { store: orgStore, now: () => now },
        makeProviderAuth({ uid: "usr_ready", emailVerified: false }),
        { requestId, nameEn: "Valid Org", category: "clinic" },
      );
      expect.unreachable();
    } catch (err) {
      expectDawrError(err, "failed-precondition", "email_not_verified");
    }

    try {
      await executeCreateOrganization(
        { store: orgStore, now: () => now },
        makeProviderAuth({ uid: "usr_missing" }),
        { requestId, nameEn: "Valid Org", category: "clinic" },
      );
      expect.unreachable();
    } catch (err) {
      expectDawrError(err, "not-found", "not_found");
    }

    try {
      await executeCreateOrganization(
        { store: orgStore, now: () => now },
        makeProviderAuth({ uid: "usr_existing" }),
        { requestId, nameEn: "Valid Org", category: "clinic" },
      );
      expect.unreachable();
    } catch (err) {
      expectDawrError(err, "failed-precondition", "already_in_organization");
    }

    try {
      await executeCreateOrganization(
        { store: orgStore, now: () => now },
        makeProviderAuth({ uid: "usr_ready" }),
        { requestId, nameAr: "   أ   ", nameEn: null, category: "clinic" },
      );
      expect.unreachable();
    } catch (err) {
      expectDawrError(err, "invalid-argument", "invalid_input", "nameAr");
    }

    try {
      await executeCreateOrganization(
        { store: orgStore, now: () => now },
        makeProviderAuth({ uid: "usr_ready" }),
        { requestId, nameEn: "A".repeat(81), category: "clinic" },
      );
      expect.unreachable();
    } catch (err) {
      expectDawrError(err, "invalid-argument", "invalid_input", "nameEn");
    }

    try {
      await executeCreateOrganization(
        { store: orgStore, now: () => now },
        makeProviderAuth({ uid: "usr_ready" }),
        { requestId, nameEn: "Valid Name", category: "hospital" },
      );
      expect.unreachable();
    } catch (err) {
      expectDawrError(err, "invalid-argument", "invalid_input", "category");
    }
  });
});

describe("API-05 updateOrganization (unit)", () => {
  const t0 = new Date("2026-12-17T08:10:00Z");
  const t1 = new Date("2026-12-17T09:00:00Z");

  function seedOrgForUpdate() {
    return createInMemoryOrgStore({
      "users/usr_admin": {
        uid: "usr_admin",
        role: "service_provider",
        orgId: "org_001",
        memberRole: "admin",
        assignedQueueIds: [],
      },
      "users/usr_staff": {
        uid: "usr_staff",
        role: "service_provider",
        orgId: "org_001",
        memberRole: "staff",
        assignedQueueIds: ["que_active"],
      },
      "users/usr_other_admin": {
        uid: "usr_other_admin",
        role: "service_provider",
        orgId: "org_002",
        memberRole: "admin",
        assignedQueueIds: [],
      },
      "organizations/org_001": {
        orgId: "org_001",
        nameAr: "شؤون الطلاب",
        nameEn: "Student Affairs",
        category: "university_office",
        adminUid: "usr_admin",
        activeQueueCount: 1,
        staffCount: 1,
        activePrefixes: { A: "que_active" },
        deletedAt: null,
        purgeChildrenAt: null,
        createdAt: t0,
        updatedAt: t0,
      },
      "organizations/org_deleted": {
        orgId: "org_deleted",
        nameAr: "مغلق",
        nameEn: "Deleted Org",
        category: "other",
        adminUid: "usr_admin",
        activeQueueCount: 0,
        staffCount: 0,
        activePrefixes: {},
        deletedAt: t0,
        purgeChildrenAt: new Date("2027-01-16T08:10:00Z"),
        createdAt: t0,
        updatedAt: t0,
      },
      "queues/que_active": {
        queueId: "que_active",
        orgId: "org_001",
        archived: false,
        status: "open",
        createdAt: t0,
      },
      "queues/que_archived": {
        queueId: "que_archived",
        orgId: "org_001",
        archived: true,
        status: "closed",
        createdAt: t0,
      },
      "publicQueueProjections/que_active": {
        queueId: "que_active",
        orgId: "org_001",
        orgNameAr: "شؤون الطلاب",
        orgNameEn: "Student Affairs",
        queueNameAr: "الشهادات",
        queueNameEn: "Certificates",
        updatedAt: t0,
      },
      "publicQueueProjections/que_archived": {
        queueId: "que_archived",
        orgId: "org_001",
        orgNameAr: "شؤون الطلاب",
        orgNameEn: "Student Affairs",
        queueNameAr: "أرشيف",
        queueNameEn: "Archived",
        updatedAt: t0,
      },
      "tickets/tkt_hist": {
        ticketId: "tkt_hist",
        orgId: "org_001",
        queueId: "que_active",
        orgNameAr: "شؤون الطلاب",
        orgNameEn: "Student Affairs",
      },
    });
  }

  it("preserves omitted fields, updates active publicQueueProjections, and retains historical ticket names", async () => {
    const { store, orgStore } = seedOrgForUpdate();

    const updated = await executeUpdateOrganization(
      { store: orgStore, now: () => t1 },
      makeProviderAuth({ uid: "usr_admin" }),
      {
        orgId: "org_001",
        nameEn: "  Engineering Student Affairs Office  ",
      },
    );

    expect(updated).toEqual({
      organization: {
        orgId: "org_001",
        nameAr: "شؤون الطلاب",
        nameEn: "Engineering Student Affairs Office",
        category: "university_office",
        adminUid: "usr_admin",
        activeQueueCount: 1,
        staffCount: 1,
        createdAt: "2026-12-17T08:10:00Z",
        updatedAt: "2026-12-17T09:00:00Z",
      },
    });

    // Active projection updated
    expect(store.get("publicQueueProjections/que_active")).toMatchObject({
      orgNameAr: "شؤون الطلاب",
      orgNameEn: "Engineering Student Affairs Office",
      updatedAt: t1,
    });
    // Archived queue projection and historical ticket retain old names
    expect(store.get("publicQueueProjections/que_archived")).toMatchObject({
      orgNameEn: "Student Affairs",
      updatedAt: t0,
    });
    expect(store.get("tickets/tkt_hist")).toMatchObject({
      orgNameAr: "شؤون الطلاب",
      orgNameEn: "Student Affairs",
    });
  });

  it("allows clearing one bilingual name with explicit null when the other remains filled, and rejects clearing the last remaining name", async () => {
    const { store, orgStore } = seedOrgForUpdate();

    const clearedEn = await executeUpdateOrganization(
      { store: orgStore, now: () => t1 },
      makeProviderAuth({ uid: "usr_admin" }),
      {
        orgId: "org_001",
        nameEn: null,
        category: "service_center",
      },
    );

    expect(clearedEn.organization.nameAr).toBe("شؤون الطلاب");
    expect(clearedEn.organization.nameEn).toBeNull();
    expect(clearedEn.organization.category).toBe("service_center");
    expect(store.get("publicQueueProjections/que_active")?.["orgNameEn"]).toBeNull();

    // Now attempting to clear nameAr when nameEn is already null must fail
    try {
      await executeUpdateOrganization(
        { store: orgStore, now: () => t1 },
        makeProviderAuth({ uid: "usr_admin" }),
        {
          orgId: "org_001",
          nameAr: null,
        },
      );
      expect.unreachable();
    } catch (err) {
      expectDawrError(err, "invalid-argument", "invalid_input", "nameAr");
    }
  });

  it("rejects non-admin Staff, other Org admins, Customers, deleted Orgs, and missing Orgs", async () => {
    const { orgStore } = seedOrgForUpdate();

    try {
      await executeUpdateOrganization(
        { store: orgStore, now: () => t1 },
        makeProviderAuth({ uid: "usr_staff" }),
        { orgId: "org_001", nameEn: "Hijacked" },
      );
      expect.unreachable();
    } catch (err) {
      expectDawrError(err, "permission-denied", "forbidden_org_access");
    }

    try {
      await executeUpdateOrganization(
        { store: orgStore, now: () => t1 },
        makeProviderAuth({ uid: "usr_other_admin" }),
        { orgId: "org_001", nameEn: "Hijacked" },
      );
      expect.unreachable();
    } catch (err) {
      expectDawrError(err, "permission-denied", "forbidden_org_access");
    }

    try {
      await executeUpdateOrganization(
        { store: orgStore, now: () => t1 },
        makeProviderAuth({ uid: "usr_admin", role: "customer" }),
        { orgId: "org_001", nameEn: "Hijacked" },
      );
      expect.unreachable();
    } catch (err) {
      expectDawrError(err, "permission-denied", "forbidden_role");
    }

    try {
      await executeUpdateOrganization(
        { store: orgStore, now: () => t1 },
        makeProviderAuth({ uid: "usr_admin" }),
        { orgId: "org_missing", nameEn: "Missing" },
      );
      expect.unreachable();
    } catch (err) {
      expectDawrError(err, "not-found", "not_found");
    }

    try {
      await executeUpdateOrganization(
        { store: orgStore, now: () => t1 },
        makeProviderAuth({ uid: "usr_admin" }),
        { orgId: "org_deleted", nameEn: "Revive" },
      );
      expect.unreachable();
    } catch (err) {
      expectDawrError(err, "not-found", "not_found");
    }
  });
});

describe("API-06 deleteOrganization (unit)", () => {
  const t0 = new Date("2026-12-17T08:00:00Z");
  const deleteTime = new Date("2026-12-17T10:00:00Z");
  const deleteTimeSeconds = Math.floor(deleteTime.getTime() / 1000);
  const thirtyDaysMs = 30 * 24 * 60 * 60 * 1000;

  function seedOrgForDelete(overrides?: {
    readonly queueStatus?: "open" | "paused" | "draining" | "closed";
    readonly activeTicketId?: string | null;
    readonly waitingTicketIds?: readonly string[];
    readonly seedActiveTicketDoc?: boolean;
  }) {
    const queueStatus = overrides?.queueStatus ?? "closed";
    const activeTicketId = overrides?.activeTicketId ?? null;
    const waitingTicketIds = overrides?.waitingTicketIds ?? [];
    const docs: Record<string, Record<string, unknown>> = {
      "users/usr_admin": {
        uid: "usr_admin",
        role: "service_provider",
        displayName: "Admin User",
        language: "en",
        orgId: "org_del",
        memberRole: "admin",
        assignedQueueIds: [],
        hasFcmToken: true,
        lastJoinAt: null,
        createdAt: t0,
        updatedAt: t0,
      },
      "users/usr_staff_1": {
        uid: "usr_staff_1",
        role: "service_provider",
        displayName: "Staff One",
        language: "ar",
        orgId: "org_del",
        memberRole: "staff",
        assignedQueueIds: ["que_1"],
        hasFcmToken: false,
        lastJoinAt: null,
        createdAt: t0,
        updatedAt: t0,
      },
      "users/usr_staff_2": {
        uid: "usr_staff_2",
        role: "service_provider",
        displayName: "Staff Two",
        language: "en",
        orgId: "org_del",
        memberRole: "staff",
        assignedQueueIds: ["que_1"],
        hasFcmToken: false,
        lastJoinAt: null,
        createdAt: t0,
        updatedAt: t0,
      },
      "organizations/org_del": {
        orgId: "org_del",
        nameAr: "عيادة النور",
        nameEn: "Noor Clinic",
        category: "clinic",
        adminUid: "usr_admin",
        activeQueueCount: 1,
        staffCount: 2,
        activePrefixes: { A: "que_1" },
        deletedAt: null,
        purgeChildrenAt: null,
        createdAt: t0,
        updatedAt: t0,
      },
      "staffMembers/org_del_usr_staff_1": {
        orgId: "org_del",
        uid: "usr_staff_1",
        displayName: "Staff One",
        memberRole: "staff",
        assignedQueueIds: ["que_1"],
        joinedAt: t0,
        updatedAt: t0,
      },
      "staffMembers/org_del_usr_staff_2": {
        orgId: "org_del",
        uid: "usr_staff_2",
        displayName: "Staff Two",
        memberRole: "staff",
        assignedQueueIds: ["que_1"],
        joinedAt: t0,
        updatedAt: t0,
      },
      "staffInvites/inv_pending": {
        inviteId: "inv_pending",
        orgId: "org_del",
        inviteCode: "W4K9R2NP",
        email: null,
        assignedQueueIds: ["que_1"],
        status: "pending",
        expiresAt: new Date(t0.getTime() + 7 * 24 * 60 * 60 * 1000),
        redeemedByUid: null,
        purgeAt: new Date(t0.getTime() + 37 * 24 * 60 * 60 * 1000),
        createdAt: t0,
        updatedAt: t0,
      },
      "inviteCodes/W4K9R2NP": {
        inviteCode: "W4K9R2NP",
        inviteId: "inv_pending",
        orgId: "org_del",
        createdAt: t0,
      },
      "staffInvites/inv_redeemed": {
        inviteId: "inv_redeemed",
        orgId: "org_del",
        inviteCode: "M7P2X8LQ",
        email: null,
        assignedQueueIds: ["que_1"],
        status: "redeemed",
        expiresAt: new Date(t0.getTime() + 7 * 24 * 60 * 60 * 1000),
        redeemedByUid: "usr_staff_1",
        purgeAt: new Date(t0.getTime() + 30 * 24 * 60 * 60 * 1000),
        createdAt: t0,
        updatedAt: t0,
      },
      "queues/que_1": {
        queueId: "que_1",
        orgId: "org_del",
        fallbackCode: "K7M4P9",
        status: queueStatus,
        archived: false,
        currentSessionId: "ses_1",
        assignedStaffUids: ["usr_staff_1", "usr_staff_2"],
        activeTicketId,
        activeTicketStatus: activeTicketId ? "serving" : null,
        createdAt: t0,
        updatedAt: t0,
      },
      "queueCodes/K7M4P9": {
        fallbackCode: "K7M4P9",
        queueId: "que_1",
        orgId: "org_del",
        createdAt: t0,
      },
      "publicQueueProjections/que_1": {
        queueId: "que_1",
        orgId: "org_del",
        status: queueStatus,
        waitingTicketIds: [...waitingTicketIds],
        activeTicketStatus: activeTicketId ? "serving" : null,
        updatedAt: t0,
      },
      "queues/que_prev_archived": {
        queueId: "que_prev_archived",
        orgId: "org_del",
        fallbackCode: "N8T3Q6",
        status: "closed",
        archived: true,
        currentSessionId: null,
        assignedStaffUids: [],
        activeTicketId: null,
        activeTicketStatus: null,
        createdAt: t0,
        updatedAt: t0,
      },
      "publicQueueProjections/que_prev_archived": {
        queueId: "que_prev_archived",
        orgId: "org_del",
        status: "closed",
        waitingTicketIds: [],
        activeTicketStatus: null,
        updatedAt: t0,
      },
      "tickets/tkt_completed": {
        ticketId: "tkt_completed",
        orgId: "org_del",
        queueId: "que_1",
        sessionId: "ses_1",
        orgNameAr: "عيادة النور",
        orgNameEn: "Noor Clinic",
        status: "completed",
      },
      "dailyQueueStats/que_1_2026-12-17": {
        orgId: "org_del",
        queueId: "que_1",
        dateCairo: "2026-12-17",
        completedCount: 1,
      },
      "reviews/rev_1": {
        reviewId: "rev_1",
        orgId: "org_del",
        queueId: "que_1",
        rating: 5,
      },
    };

    if (overrides?.seedActiveTicketDoc) {
      docs["tickets/tkt_active"] = {
        ticketId: "tkt_active",
        orgId: "org_del",
        queueId: "que_1",
        sessionId: "ses_1",
        status: "waiting",
      };
    }

    return createInMemoryOrgStore(docs);
  }

  it("enforces exact 300s vs 301s auth_time boundary and DELETE confirmPhrase", async () => {
    const { store, orgStore } = seedOrgForDelete();

    // 301 seconds old -> rejected with reauth_required, zero partial mutations
    try {
      await executeDeleteOrganization(
        { store: orgStore, now: () => deleteTime },
        makeProviderAuth({
          uid: "usr_admin",
          authTimeSeconds: deleteTimeSeconds - 301,
        }),
        { orgId: "org_del", confirmPhrase: "DELETE" },
      );
      expect.unreachable();
    } catch (err) {
      expectDawrError(err, "failed-precondition", "reauth_required");
    }
    expect(store.get("organizations/org_del")?.["deletedAt"]).toBeNull();

    // Wrong confirmPhrase -> invalid_input
    try {
      await executeDeleteOrganization(
        { store: orgStore, now: () => deleteTime },
        makeProviderAuth({
          uid: "usr_admin",
          authTimeSeconds: deleteTimeSeconds - 300,
        }),
        { orgId: "org_del", confirmPhrase: "delete" },
      );
      expect.unreachable();
    } catch (err) {
      expectDawrError(err, "invalid-argument", "invalid_input", "confirmPhrase");
    }

    // Exact 300 seconds old -> permitted and executes full cleanup
    const res = await executeDeleteOrganization(
      { store: orgStore, now: () => deleteTime },
      makeProviderAuth({
        uid: "usr_admin",
        authTimeSeconds: deleteTimeSeconds - 300,
      }),
      { orgId: "org_del", confirmPhrase: "DELETE" },
    );
    expect(res).toEqual({
      deleted: true,
      removedStaffCount: 2,
      archivedQueueCount: 1,
    });
  });

  it("rejects with queues_not_closed when any Queue is not Closed or has active Tickets, leaving all records untouched", async () => {
    for (const scenario of [
      { queueStatus: "open" as const },
      { queueStatus: "paused" as const },
      { queueStatus: "draining" as const },
      { queueStatus: "closed" as const, activeTicketId: "tkt_srv" },
      { queueStatus: "closed" as const, waitingTicketIds: ["tkt_wait"] },
      { queueStatus: "closed" as const, seedActiveTicketDoc: true },
    ]) {
      const { store, orgStore } = seedOrgForDelete(scenario);
      try {
        await executeDeleteOrganization(
          { store: orgStore, now: () => deleteTime },
          makeProviderAuth({ uid: "usr_admin", authTimeSeconds: deleteTimeSeconds }),
          { orgId: "org_del", confirmPhrase: "DELETE" },
        );
        expect.unreachable();
      } catch (err) {
        expectDawrError(err, "failed-precondition", "queues_not_closed");
      }

      // No partial cleanup occurred
      expect(store.get("organizations/org_del")?.["deletedAt"]).toBeNull();
      expect(store.has("staffMembers/org_del_usr_staff_1")).toBe(true);
      expect(store.has("inviteCodes/W4K9R2NP")).toBe(true);
      expect(store.has("queueCodes/K7M4P9")).toBe(true);
      expect(store.has("publicQueueProjections/que_1")).toBe(true);
      expect(store.get("users/usr_admin")?.["orgId"]).toBe("org_del");
    }
  });

  it("atomically removes memberships, clears org mirrors while keeping immutable role, revokes invites/codes, archives queues, removes DB-08/DB-09, and stamps deletedAt + purgeChildrenAt", async () => {
    const { store, orgStore } = seedOrgForDelete();

    const res = await executeDeleteOrganization(
      { store: orgStore, now: () => deleteTime },
      makeProviderAuth({ uid: "usr_admin", authTimeSeconds: deleteTimeSeconds }),
      { orgId: "org_del", confirmPhrase: "DELETE" },
    );

    expect(res).toEqual({
      deleted: true,
      removedStaffCount: 2,
      archivedQueueCount: 1,
    });

    // DB-04 memberships deleted
    expect(store.has("staffMembers/org_del_usr_staff_1")).toBe(false);
    expect(store.has("staffMembers/org_del_usr_staff_2")).toBe(false);

    // DB-01 cleared for Admin and Staff while preserving immutable account role
    for (const uid of ["usr_admin", "usr_staff_1", "usr_staff_2"]) {
      expect(store.get(`users/${uid}`)).toMatchObject({
        role: "service_provider",
        orgId: null,
        memberRole: null,
        assignedQueueIds: [],
        updatedAt: deleteTime,
      });
    }

    // Pending DB-05 revoked + DB-06 deleted; redeemed invite unchanged
    const expectedPurge = new Date(deleteTime.getTime() + thirtyDaysMs);
    expect(store.get("staffInvites/inv_pending")).toMatchObject({
      status: "revoked",
      purgeAt: expectedPurge,
      updatedAt: deleteTime,
    });
    expect(store.has("inviteCodes/W4K9R2NP")).toBe(false);
    expect(store.get("staffInvites/inv_redeemed")?.["status"]).toBe("redeemed");

    // DB-07 archived + assignedStaffUids cleared; DB-08 & DB-09 deleted for both active and previously archived
    expect(store.get("queues/que_1")).toMatchObject({
      archived: true,
      assignedStaffUids: [],
      updatedAt: deleteTime,
    });
    expect(store.has("queueCodes/K7M4P9")).toBe(false);
    expect(store.has("publicQueueProjections/que_1")).toBe(false);
    expect(store.has("publicQueueProjections/que_prev_archived")).toBe(false);

    // DB-03 soft-deleted + purgeChildrenAt +30 days
    expect(store.get("organizations/org_del")).toMatchObject({
      activeQueueCount: 0,
      staffCount: 0,
      activePrefixes: {},
      deletedAt: deleteTime,
      purgeChildrenAt: expectedPurge,
      updatedAt: deleteTime,
    });

    // Historical records preserved
    expect(store.has("tickets/tkt_completed")).toBe(true);
    expect(store.has("dailyQueueStats/que_1_2026-12-17")).toBe(true);
    expect(store.has("reviews/rev_1")).toBe(true);
  });
});

describe("Callable runtime configuration and revoked-token guard", () => {
  it("configures all Organization Callables in europe-west3 with maxInstances 10, dawr-cmd-sa, and zero secrets", () => {
    for (const fn of [createOrganization, updateOrganization, deleteOrganization]) {
      const endpoint = fn.__endpoint as Record<string, unknown>;
      expect(endpoint["region"]).toEqual(["europe-west3"]);
      expect(endpoint["maxInstances"]).toBe(10);
      expect(endpoint["serviceAccountEmail"]).toBe("dawr-cmd-sa@");
      expect(Array.isArray(endpoint["secretEnvironmentVariables"])).toBe(false);
    }
  });

  it("rejects missing auth and revoked ID tokens with unauthenticated", async () => {
    try {
      await resolveProviderAuthContext({});
      expect.unreachable();
    } catch (err) {
      expectDawrError(err, "unauthenticated", "unauthenticated");
    }

    try {
      await resolveProviderAuthContext(
        {
          auth: {
            uid: "usr_revoked",
            rawToken: "revoked-token",
            token: {
              uid: "usr_revoked",
              role: "service_provider",
              email_verified: true,
              auth_time: 1000,
            } as never,
          },
        },
        async (_token, checkRevoked) => {
          expect(checkRevoked).toBe(true);
          throw new Error("auth/id-token-revoked");
        },
      );
      expect.unreachable();
    } catch (err) {
      expectDawrError(err, "unauthenticated", "unauthenticated");
    }
  });
});
