import fs from "node:fs";
import path from "node:path";
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
  type RulesTestEnvironment,
} from "@firebase/rules-unit-testing";
import { deleteApp, initializeApp, type App } from "firebase-admin/app";
import { getAuth, type Auth } from "firebase-admin/auth";
import {
  getFirestore,
  Timestamp,
  type Firestore,
} from "firebase-admin/firestore";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { deleteOrganization } from "../../src/commands/organizations";
import { IDEMPOTENCY_KEYS_COLLECTION } from "../../src/shared";
import { assertIsolatedEmulatorEnv, type IsolatedEmulatorEnv } from "./guard";

const RULES_PATH = path.resolve(__dirname, "../../../firebase/firestore.rules");
const TEST_PASSWORD = "DawrOrgTestPassword123!";
const THIRTY_DAYS_MS = 30 * 24 * 60 * 60 * 1000;

interface CallableErrorPayload {
  readonly error: {
    readonly status: string;
    readonly message: string;
    readonly details?: {
      readonly errorCode?: string;
      readonly params?: Record<string, unknown>;
    };
  };
}

interface CallableSuccessPayload<T> {
  readonly result: T;
}

describe("SPEC-2.1.3 Organization lifecycle Callables on demo-dawr Emulators (API-04..API-06)", () => {
  let emulatorEnv: IsolatedEmulatorEnv;
  let adminApp: App;
  let auth: Auth;
  let db: Firestore;
  let testEnv: RulesTestEnvironment;

  const createdUids: string[] = [];
  const trackedDocPaths: string[] = [];

  function trackDoc(docPath: string): string {
    trackedDocPaths.push(docPath);
    return docPath;
  }

  async function cleanupTestState(): Promise<void> {
    const uniquePaths = [...new Set(trackedDocPaths)];
    trackedDocPaths.length = 0;
    await Promise.all(
      uniquePaths.map((docPath) => db.doc(docPath).delete().catch(() => undefined)),
    );

    const uniqueUids = [...new Set(createdUids)];
    createdUids.length = 0;
    await Promise.all(
      uniqueUids.map((uid) => auth.deleteUser(uid).catch(() => undefined)),
    );
  }

  async function createSyntheticUser(options: {
    readonly uid: string;
    readonly email: string;
    readonly emailVerified: boolean;
    readonly role: "customer" | "service_provider" | null;
    readonly seedUserDoc?: Record<string, unknown> | false;
  }): Promise<{ readonly uid: string; readonly idToken: string }> {
    const userRecord = await auth.createUser({
      uid: options.uid,
      email: options.email,
      password: TEST_PASSWORD,
      emailVerified: options.emailVerified,
      displayName: "Synthetic User",
    });
    createdUids.push(userRecord.uid);

    if (options.role !== null) {
      await auth.setCustomUserClaims(userRecord.uid, { role: options.role });
    }

    if (options.seedUserDoc !== false) {
      const now = Timestamp.now();
      await db.doc(trackDoc(`users/${userRecord.uid}`)).set({
        uid: userRecord.uid,
        role: options.role ?? "service_provider",
        displayName: "Synthetic Provider",
        language: "en",
        orgId: null,
        memberRole: null,
        assignedQueueIds: [],
        hasFcmToken: false,
        lastJoinAt: null,
        createdAt: now,
        updatedAt: now,
        ...(options.seedUserDoc ?? {}),
      });
    }

    const idToken = await signInAndGetIdToken(options.email);
    return { uid: userRecord.uid, idToken };
  }

  async function signInAndGetIdToken(email: string): Promise<string> {
    const response = await fetch(
      `http://${emulatorEnv.auth.raw}/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=fake-emulator-key`,
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email,
          password: TEST_PASSWORD,
          returnSecureToken: true,
        }),
      },
    );
    expect(response.status).toBe(200);
    const body = (await response.json()) as { idToken: string };
    return body.idToken;
  }

  async function revokeAndEnsureNextSecond(uid: string): Promise<void> {
    // Firebase Auth tokensValidAfterTime and auth_time have 1-second resolution;
    // advance across a second boundary so auth_time < tokensValidAfterTime holds.
    await new Promise((resolve) => setTimeout(resolve, 1100));
    await auth.revokeRefreshTokens(uid);
  }

  async function callFunction<T>(
    name: "createOrganization" | "updateOrganization" | "deleteOrganization",
    data: unknown,
    idToken?: string,
  ): Promise<{
    readonly status: number;
    readonly result?: T;
    readonly error?: CallableErrorPayload["error"];
  }> {
    const url = `http://${emulatorEnv.functions.raw}/${emulatorEnv.projectId}/europe-west3/${name}`;
    const headers: Record<string, string> = {
      "Content-Type": "application/json",
    };
    if (idToken !== undefined) {
      headers["Authorization"] = `Bearer ${idToken}`;
    }

    const response = await fetch(url, {
      method: "POST",
      headers,
      body: JSON.stringify({ data }),
    });

    const json = (await response.json()) as
      | CallableSuccessPayload<T>
      | CallableErrorPayload;

    if (response.ok && "result" in json) {
      return { status: response.status, result: json.result };
    }
    return {
      status: response.status,
      error: (json as CallableErrorPayload).error,
    };
  }

  beforeAll(async () => {
    emulatorEnv = assertIsolatedEmulatorEnv();
    adminApp = initializeApp(
      { projectId: emulatorEnv.projectId },
      `org-lifecycle-admin-${Date.now()}`,
    );
    auth = getAuth(adminApp);
    db = getFirestore(adminApp);

    testEnv = await initializeTestEnvironment({
      projectId: emulatorEnv.projectId,
      firestore: {
        host: emulatorEnv.firestore.host,
        port: emulatorEnv.firestore.port,
        rules: fs.readFileSync(RULES_PATH, "utf8"),
      },
    });
  });

  beforeEach(async () => {
    await cleanupTestState();
  });

  afterAll(async () => {
    await cleanupTestState();
    if (adminApp) {
      await deleteApp(adminApp).catch(() => undefined);
    }
    if (testEnv) {
      await testEnv.cleanup();
    }
  });

  describe("API-04 createOrganization", () => {
    it("creates Organization, Admin mirror, and DB-15 snapshot; enables Admin Access Rules read; enforces idempotent retries and single-winner races", async () => {
      const stamp = Date.now();
      const admin = await createSyntheticUser({
        uid: `usr_org4_admin_${stamp}`,
        email: `org4-admin-${stamp}@dawr.test`,
        emailVerified: true,
        role: "service_provider",
      });

      const reqId1 = "550e8400-e29b-41d4-a716-446655440101";
      trackDoc(`${IDEMPOTENCY_KEYS_COLLECTION}/${admin.uid}_${reqId1}`);

      // Simultaneous retries with identical requestId -> all return exact same Organization
      const concurrentSame = await Promise.all(
        Array.from({ length: 4 }, () =>
          callFunction<{ organization: Record<string, unknown> }>(
            "createOrganization",
            {
              requestId: reqId1,
              nameAr: "  عيادة الرحمة  ",
              nameEn: "  Al Rahma Clinic  ",
              category: "clinic",
            },
            admin.idToken,
          ),
        ),
      );

      const createdOrgId = String(
        concurrentSame[0]?.result?.organization["orgId"],
      );
      expect(createdOrgId.length).toBeGreaterThan(0);
      trackDoc(`organizations/${createdOrgId}`);

      for (const res of concurrentSame) {
        expect(res.status).toBe(200);
        expect(res.result?.organization).toEqual(concurrentSame[0]?.result?.organization);
      }

      // Dropped-response sequential retry with the same requestId returns original Organization
      const sequentialReplay = await callFunction<{
        organization: Record<string, unknown>;
      }>(
        "createOrganization",
        {
          requestId: reqId1,
          nameAr: "اسم مختلف يتم تجاهله",
          nameEn: "Ignored Name",
          category: "other",
        },
        admin.idToken,
      );
      expect(sequentialReplay.status).toBe(200);
      expect(sequentialReplay.result?.organization).toEqual(
        concurrentSame[0]?.result?.organization,
      );

      // Verify persisted Firestore documents
      const orgSnap = await db.doc(`organizations/${createdOrgId}`).get();
      expect(orgSnap.exists).toBe(true);
      expect(orgSnap.data()).toMatchObject({
        orgId: createdOrgId,
        nameAr: "عيادة الرحمة",
        nameEn: "Al Rahma Clinic",
        category: "clinic",
        adminUid: admin.uid,
        activeQueueCount: 0,
        staffCount: 0,
        activePrefixes: {},
        deletedAt: null,
        purgeChildrenAt: null,
      });

      const userSnap = await db.doc(`users/${admin.uid}`).get();
      expect(userSnap.data()).toMatchObject({
        orgId: createdOrgId,
        memberRole: "admin",
        assignedQueueIds: [],
      });

      // No DB-04 staffMembers document created for Admin
      const adminStaffSnap = await db
        .doc(`staffMembers/${createdOrgId}_${admin.uid}`)
        .get();
      expect(adminStaffSnap.exists).toBe(false);

      // Admin can read DB-03 via Firestore Access Rules
      const adminFs = testEnv
        .authenticatedContext(admin.uid, { role: "service_provider" })
        .firestore();
      await assertSucceeds(adminFs.doc(`organizations/${createdOrgId}`).get());

      // Distinct requestId after already owning an Org rejects with already_in_organization
      const reqId2 = "550e8400-e29b-41d4-a716-446655440102";
      trackDoc(`${IDEMPOTENCY_KEYS_COLLECTION}/${admin.uid}_${reqId2}`);
      const secondAttempt = await callFunction(
        "createOrganization",
        {
          requestId: reqId2,
          nameEn: "Second Org",
          category: "other",
        },
        admin.idToken,
      );
      expect(secondAttempt.error?.status).toBe("FAILED_PRECONDITION");
      expect(secondAttempt.error?.details?.errorCode).toBe("already_in_organization");
    });

    it("races distinct requestIds for one provider and guarantees strictly one winner", async () => {
      const stamp = Date.now();
      const provider = await createSyntheticUser({
        uid: `usr_org4_race_${stamp}`,
        email: `org4-race-${stamp}@dawr.test`,
        emailVerified: true,
        role: "service_provider",
      });

      const reqIds = [
        "550e8400-e29b-41d4-a716-446655440201",
        "550e8400-e29b-41d4-a716-446655440202",
        "550e8400-e29b-41d4-a716-446655440203",
        "550e8400-e29b-41d4-a716-446655440204",
      ];
      for (const reqId of reqIds) {
        trackDoc(`${IDEMPOTENCY_KEYS_COLLECTION}/${provider.uid}_${reqId}`);
      }

      const raceResults = await Promise.all(
        reqIds.map((reqId, idx) =>
          callFunction<{ organization: { orgId: string } }>(
            "createOrganization",
            {
              requestId: reqId,
              nameEn: `Race Org ${idx}`,
              category: "service_center",
            },
            provider.idToken,
          ),
        ),
      );

      const winners = raceResults.filter((r) => r.status === 200);
      const losers = raceResults.filter((r) => r.status !== 200);

      expect(winners).toHaveLength(1);
      expect(losers).toHaveLength(3);

      const winningOrgId = winners[0]!.result!.organization.orgId;
      trackDoc(`organizations/${winningOrgId}`);

      for (const loser of losers) {
        expect(loser.error?.status).toBe("FAILED_PRECONDITION");
        expect(loser.error?.details?.errorCode).toBe("already_in_organization");
      }

      const userSnap = await db.doc(`users/${provider.uid}`).get();
      expect(userSnap.data()?.["orgId"]).toBe(winningOrgId);
    });

    it("serializes createOrganization against a competing account write (pre-#39 API-09 simulation) preventing dual membership", async () => {
      const stamp = Date.now();
      const provider = await createSyntheticUser({
        uid: `usr_org4_compete_${stamp}`,
        email: `org4-compete-${stamp}@dawr.test`,
        emailVerified: true,
        role: "service_provider",
      });

      const reqId = "550e8400-e29b-41d4-a716-446655440301";
      trackDoc(`${IDEMPOTENCY_KEYS_COLLECTION}/${provider.uid}_${reqId}`);
      const competingOrgId = `org_competing_${stamp}`;
      trackDoc(`staffMembers/${competingOrgId}_${provider.uid}`);

      const competingInviteRedemption = db.runTransaction(async (tx) => {
        const userRef = db.doc(`users/${provider.uid}`);
        const userSnap = await tx.get(userRef);
        const data = userSnap.data() ?? {};
        if (data["orgId"] !== null && data["orgId"] !== undefined) {
          return { outcome: "rejected_already_in_org" as const };
        }
        const now = Timestamp.now();
        tx.set(db.doc(`staffMembers/${competingOrgId}_${provider.uid}`), {
          orgId: competingOrgId,
          uid: provider.uid,
          displayName: "Competing Staff",
          memberRole: "staff",
          assignedQueueIds: ["que_1"],
          joinedAt: now,
          updatedAt: now,
        });
        tx.update(userRef, {
          orgId: competingOrgId,
          memberRole: "staff",
          assignedQueueIds: ["que_1"],
          updatedAt: now,
        });
        return { outcome: "redeemed" as const };
      });

      const createAttempt = callFunction<{ organization: { orgId: string } }>(
        "createOrganization",
        {
          requestId: reqId,
          nameEn: "Competing Org",
          category: "clinic",
        },
        provider.idToken,
      );

      const [redeemRes, createRes] = await Promise.all([
        competingInviteRedemption,
        createAttempt,
      ]);

      if (createRes.status === 200) {
        const createdId = createRes.result!.organization.orgId;
        trackDoc(`organizations/${createdId}`);
        expect(redeemRes.outcome).toBe("rejected_already_in_org");
        const userSnap = await db.doc(`users/${provider.uid}`).get();
        expect(userSnap.data()?.["orgId"]).toBe(createdId);
        expect(userSnap.data()?.["memberRole"]).toBe("admin");
      } else {
        expect(redeemRes.outcome).toBe("redeemed");
        expect(createRes.error?.details?.errorCode).toBe("already_in_organization");
        const userSnap = await db.doc(`users/${provider.uid}`).get();
        expect(userSnap.data()?.["orgId"]).toBe(competingOrgId);
        expect(userSnap.data()?.["memberRole"]).toBe("staff");
      }
    });

    it("rejects unauthenticated, revoked tokens, Customers, pre-role users, unverified providers, and malformed inputs", async () => {
      const stamp = Date.now();
      const customer = await createSyntheticUser({
        uid: `usr_org4_cust_${stamp}`,
        email: `org4-cust-${stamp}@dawr.test`,
        emailVerified: true,
        role: "customer",
      });
      const preRole = await createSyntheticUser({
        uid: `usr_org4_prerole_${stamp}`,
        email: `org4-prerole-${stamp}@dawr.test`,
        emailVerified: true,
        role: null,
        seedUserDoc: false,
      });
      const unverified = await createSyntheticUser({
        uid: `usr_org4_unver_${stamp}`,
        email: `org4-unver-${stamp}@dawr.test`,
        emailVerified: false,
        role: "service_provider",
      });
      const revocable = await createSyntheticUser({
        uid: `usr_org4_rev_${stamp}`,
        email: `org4-rev-${stamp}@dawr.test`,
        emailVerified: true,
        role: "service_provider",
      });

      await revokeAndEnsureNextSecond(revocable.uid);

      const reqId = "550e8400-e29b-41d4-a716-446655440401";
      const validBody = { requestId: reqId, nameEn: "Test Venue", category: "other" };

      const unauthRes = await callFunction("createOrganization", validBody);
      expect(unauthRes.error?.status).toBe("UNAUTHENTICATED");
      expect(unauthRes.error?.details?.errorCode).toBe("unauthenticated");

      const revokedRes = await callFunction(
        "createOrganization",
        validBody,
        revocable.idToken,
      );
      expect(revokedRes.error?.status).toBe("UNAUTHENTICATED");
      expect(revokedRes.error?.details?.errorCode).toBe("unauthenticated");

      const custRes = await callFunction(
        "createOrganization",
        validBody,
        customer.idToken,
      );
      expect(custRes.error?.status).toBe("PERMISSION_DENIED");
      expect(custRes.error?.details?.errorCode).toBe("forbidden_role");

      const preRoleRes = await callFunction(
        "createOrganization",
        validBody,
        preRole.idToken,
      );
      expect(preRoleRes.error?.status).toBe("PERMISSION_DENIED");
      expect(preRoleRes.error?.details?.errorCode).toBe("forbidden_role");

      const unverRes = await callFunction(
        "createOrganization",
        validBody,
        unverified.idToken,
      );
      expect(unverRes.error?.status).toBe("FAILED_PRECONDITION");
      expect(unverRes.error?.details?.errorCode).toBe("email_not_verified");

      // Invalid name (< 2 chars)
      const verified = await createSyntheticUser({
        uid: `usr_org4_val_${stamp}`,
        email: `org4-val-${stamp}@dawr.test`,
        emailVerified: true,
        role: "service_provider",
      });
      const badNameRes = await callFunction(
        "createOrganization",
        { requestId: reqId, nameAr: "   X   ", category: "clinic" },
        verified.idToken,
      );
      expect(badNameRes.error?.status).toBe("INVALID_ARGUMENT");
      expect(badNameRes.error?.details?.errorCode).toBe("invalid_input");
      expect(badNameRes.error?.details?.params?.["field"]).toBe("nameAr");
    });
  });

  describe("API-05 updateOrganization", () => {
    it("updates Org, mirrors bilingual names to active publicQueueProjections while retaining historical Ticket names, and enforces live Admin access", async () => {
      const stamp = Date.now();
      const admin = await createSyntheticUser({
        uid: `usr_org5_admin_${stamp}`,
        email: `org5-admin-${stamp}@dawr.test`,
        emailVerified: true,
        role: "service_provider",
      });
      const staff = await createSyntheticUser({
        uid: `usr_org5_staff_${stamp}`,
        email: `org5-staff-${stamp}@dawr.test`,
        emailVerified: true,
        role: "service_provider",
      });
      const otherAdmin = await createSyntheticUser({
        uid: `usr_org5_other_${stamp}`,
        email: `org5-other-${stamp}@dawr.test`,
        emailVerified: true,
        role: "service_provider",
      });
      const customer = await createSyntheticUser({
        uid: `usr_org5_cust_${stamp}`,
        email: `org5-cust-${stamp}@dawr.test`,
        emailVerified: true,
        role: "customer",
      });

      const reqId = "550e8400-e29b-41d4-a716-446655440501";
      trackDoc(`${IDEMPOTENCY_KEYS_COLLECTION}/${admin.uid}_${reqId}`);
      const createRes = await callFunction<{ organization: { orgId: string } }>(
        "createOrganization",
        {
          requestId: reqId,
          nameAr: "مكتب التسجيل",
          nameEn: "Registration Office",
          category: "university_office",
        },
        admin.idToken,
      );
      expect(createRes.status).toBe(200);
      const orgId = createRes.result!.organization.orgId;
      trackDoc(`organizations/${orgId}`);

      const now = Timestamp.now();
      const activeQueueId = `que_org5_act_${stamp}`;
      const archivedQueueId = `que_org5_arc_${stamp}`;
      const ticketId = `tkt_org5_hist_${stamp}`;

      await db.doc(trackDoc(`staffMembers/${orgId}_${staff.uid}`)).set({
        orgId,
        uid: staff.uid,
        displayName: "Staff Member",
        memberRole: "staff",
        assignedQueueIds: [activeQueueId],
        joinedAt: now,
        updatedAt: now,
      });
      await db.doc(`users/${staff.uid}`).update({
        orgId,
        memberRole: "staff",
        assignedQueueIds: [activeQueueId],
      });

      await db.doc(trackDoc(`queues/${activeQueueId}`)).set({
        queueId: activeQueueId,
        orgId,
        nameAr: "شباك ١",
        nameEn: "Window 1",
        prefix: "A",
        fallbackCode: "K7M4P9",
        qrUrl: "http://127.0.0.1:5000/q/K7M4P9",
        status: "open",
        archived: false,
        assignedStaffUids: [staff.uid],
        createdAt: now,
        updatedAt: now,
      });
      await db.doc(trackDoc(`publicQueueProjections/${activeQueueId}`)).set({
        queueId: activeQueueId,
        orgId,
        orgNameAr: "مكتب التسجيل",
        orgNameEn: "Registration Office",
        queueNameAr: "شباك ١",
        queueNameEn: "Window 1",
        status: "open",
        sessionId: "ses_1",
        effectiveAvgServiceMinutes: 5,
        capacityCap: null,
        countedSessionTickets: 0,
        waitingTicketIds: [],
        nowServingNumber: null,
        activeTicketStatus: null,
        updatedAt: now,
      });

      await db.doc(trackDoc(`queues/${archivedQueueId}`)).set({
        queueId: archivedQueueId,
        orgId,
        nameAr: "شباك قديم",
        nameEn: "Old Window",
        prefix: "B",
        fallbackCode: "N8T3Q6",
        qrUrl: "http://127.0.0.1:5000/q/N8T3Q6",
        status: "closed",
        archived: true,
        assignedStaffUids: [],
        createdAt: now,
        updatedAt: now,
      });
      await db.doc(trackDoc(`publicQueueProjections/${archivedQueueId}`)).set({
        queueId: archivedQueueId,
        orgId,
        orgNameAr: "مكتب التسجيل",
        orgNameEn: "Registration Office",
        queueNameAr: "شباك قديم",
        queueNameEn: "Old Window",
        status: "closed",
        sessionId: null,
        effectiveAvgServiceMinutes: 5,
        capacityCap: null,
        countedSessionTickets: 0,
        waitingTicketIds: [],
        nowServingNumber: null,
        activeTicketStatus: null,
        updatedAt: now,
      });

      await db.doc(trackDoc(`tickets/${ticketId}`)).set({
        ticketId,
        queueId: activeQueueId,
        orgId,
        sessionId: "ses_0",
        orgNameAr: "مكتب التسجيل",
        orgNameEn: "Registration Office",
        queueNameAr: "شباك ١",
        queueNameEn: "Window 1",
        status: "completed",
      });

      // Live Admin partial update: changes nameEn only, preserves nameAr & category
      const update1 = await callFunction<{ organization: Record<string, unknown> }>(
        "updateOrganization",
        { orgId, nameEn: "  Admissions & Registration  " },
        admin.idToken,
      );
      expect(update1.status).toBe(200);
      expect(update1.result?.organization).toMatchObject({
        orgId,
        nameAr: "مكتب التسجيل",
        nameEn: "Admissions & Registration",
        category: "university_office",
      });

      expect((await db.doc(`publicQueueProjections/${activeQueueId}`).get()).data()).toMatchObject({
        orgNameAr: "مكتب التسجيل",
        orgNameEn: "Admissions & Registration",
      });
      // Archived queue projection and historical ticket retain old names
      expect((await db.doc(`publicQueueProjections/${archivedQueueId}`).get()).data()).toMatchObject({
        orgNameEn: "Registration Office",
      });
      expect((await db.doc(`tickets/${ticketId}`).get()).data()).toMatchObject({
        orgNameAr: "مكتب التسجيل",
        orgNameEn: "Registration Office",
      });

      // Clear nameAr with explicit null while nameEn remains
      const update2 = await callFunction<{ organization: Record<string, unknown> }>(
        "updateOrganization",
        { orgId, nameAr: null, category: "service_center" },
        admin.idToken,
      );
      expect(update2.status).toBe(200);
      expect(update2.result?.organization).toMatchObject({
        nameAr: null,
        nameEn: "Admissions & Registration",
        category: "service_center",
      });
      expect(
        (await db.doc(`publicQueueProjections/${activeQueueId}`).get()).data()?.[
          "orgNameAr"
        ],
      ).toBeNull();

      // Clearing nameEn now when nameAr is null must reject with invalid_input
      const clearLastRes = await callFunction(
        "updateOrganization",
        { orgId, nameEn: null },
        admin.idToken,
      );
      expect(clearLastRes.error?.status).toBe("INVALID_ARGUMENT");
      expect(clearLastRes.error?.details?.errorCode).toBe("invalid_input");

      // Denied callers
      expect(
        (
          await callFunction(
            "updateOrganization",
            { orgId, nameEn: "Blocked" },
            staff.idToken,
          )
        ).error?.details?.errorCode,
      ).toBe("forbidden_org_access");

      expect(
        (
          await callFunction(
            "updateOrganization",
            { orgId, nameEn: "Blocked" },
            otherAdmin.idToken,
          )
        ).error?.details?.errorCode,
      ).toBe("forbidden_org_access");

      expect(
        (
          await callFunction(
            "updateOrganization",
            { orgId, nameEn: "Blocked" },
            customer.idToken,
          )
        ).error?.details?.errorCode,
      ).toBe("forbidden_role");

      // Revoked token denied
      await revokeAndEnsureNextSecond(admin.uid);
      expect(
        (
          await callFunction(
            "updateOrganization",
            { orgId, nameEn: "Revoked" },
            admin.idToken,
          )
        ).error?.details?.errorCode,
      ).toBe("unauthenticated");
    });
  });

  describe("API-06 deleteOrganization", () => {
    it("blocks deletion when Queues are not closed or have active Tickets, and races safely against Queue reopen with zero partial cleanup", async () => {
      const stamp = Date.now();
      const admin = await createSyntheticUser({
        uid: `usr_org6_race_admin_${stamp}`,
        email: `org6-race-admin-${stamp}@dawr.test`,
        emailVerified: true,
        role: "service_provider",
      });

      const reqId = "550e8400-e29b-41d4-a716-446655440601";
      trackDoc(`${IDEMPOTENCY_KEYS_COLLECTION}/${admin.uid}_${reqId}`);
      const createRes = await callFunction<{ organization: { orgId: string } }>(
        "createOrganization",
        { requestId: reqId, nameEn: "Race Delete Clinic", category: "clinic" },
        admin.idToken,
      );
      const orgId = createRes.result!.organization.orgId;
      trackDoc(`organizations/${orgId}`);

      const now = Timestamp.now();
      const queueId = `que_org6_race_${stamp}`;
      const code = `Q${String(stamp).slice(-5).replace(/[01OIL]/g, "2")}`;
      const codeNormalized = code.toUpperCase().padEnd(6, "2").slice(0, 6);

      await db.doc(trackDoc(`queues/${queueId}`)).set({
        queueId,
        orgId,
        nameAr: null,
        nameEn: "Main Queue",
        prefix: "A",
        fallbackCode: codeNormalized,
        qrUrl: `http://127.0.0.1:5000/q/${codeNormalized}`,
        status: "open",
        archived: false,
        currentSessionId: `ses_${stamp}`,
        assignedStaffUids: [],
        activeTicketId: null,
        activeTicketStatus: null,
        createdAt: now,
        updatedAt: now,
      });
      await db.doc(trackDoc(`queueCodes/${codeNormalized}`)).set({
        fallbackCode: codeNormalized,
        queueId,
        orgId,
        createdAt: now,
      });
      await db.doc(trackDoc(`publicQueueProjections/${queueId}`)).set({
        queueId,
        orgId,
        orgNameAr: null,
        orgNameEn: "Race Delete Clinic",
        queueNameAr: null,
        queueNameEn: "Main Queue",
        status: "open",
        sessionId: `ses_${stamp}`,
        effectiveAvgServiceMinutes: 5,
        capacityCap: null,
        countedSessionTickets: 0,
        waitingTicketIds: [],
        nowServingNumber: null,
        activeTicketStatus: null,
        updatedAt: now,
      });
      await db.doc(`organizations/${orgId}`).update({
        activeQueueCount: 1,
        activePrefixes: { A: queueId },
      });

      // Open queue blocks deletion
      const openErr = await callFunction(
        "deleteOrganization",
        { orgId, confirmPhrase: "DELETE" },
        admin.idToken,
      );
      expect(openErr.error?.status).toBe("FAILED_PRECONDITION");
      expect(openErr.error?.details?.errorCode).toBe("queues_not_closed");

      // Closed queue with active waiting Ticket in DB-10 (QR-23 index test!) blocks deletion
      await db.doc(`queues/${queueId}`).update({ status: "closed" });
      await db
        .doc(`publicQueueProjections/${queueId}`)
        .update({ status: "closed" });
      const activeTicketId = `tkt_org6_wait_${stamp}`;
      await db.doc(trackDoc(`tickets/${activeTicketId}`)).set({
        ticketId: activeTicketId,
        queueId,
        orgId,
        sessionId: `ses_${stamp}`,
        status: "waiting",
        sequenceNumber: 1,
      });

      const activeTicketErr = await callFunction(
        "deleteOrganization",
        { orgId, confirmPhrase: "DELETE" },
        admin.idToken,
      );
      expect(activeTicketErr.error?.status).toBe("FAILED_PRECONDITION");
      expect(activeTicketErr.error?.details?.errorCode).toBe("queues_not_closed");

      // Finalize ticket, then race Queue reopen against deleteOrganization
      await db.doc(`tickets/${activeTicketId}`).update({ status: "completed" });

      const reopenTx = db.runTransaction(async (tx) => {
        const qRef = db.doc(`queues/${queueId}`);
        const qSnap = await tx.get(qRef);
        const qData = qSnap.data() ?? {};
        if (qData["archived"] === true) {
          return { outcome: "rejected_archived" as const };
        }
        tx.update(qRef, { status: "open", updatedAt: Timestamp.now() });
        tx.update(db.doc(`publicQueueProjections/${queueId}`), {
          status: "open",
          updatedAt: Timestamp.now(),
        });
        return { outcome: "reopened" as const };
      });

      const deleteAttempt = callFunction<{
        deleted: true;
        removedStaffCount: number;
        archivedQueueCount: number;
      }>("deleteOrganization", { orgId, confirmPhrase: "DELETE" }, admin.idToken);

      const [reopenRes, deleteRes] = await Promise.all([reopenTx, deleteAttempt]);

      if (deleteRes.status === 200) {
        expect(reopenRes.outcome).toBe("rejected_archived");
        expect(deleteRes.result).toEqual({
          deleted: true,
          removedStaffCount: 0,
          archivedQueueCount: 1,
        });
        expect((await db.doc(`organizations/${orgId}`).get()).data()?.["deletedAt"]).not.toBeNull();
      } else {
        expect(reopenRes.outcome).toBe("reopened");
        expect(deleteRes.error?.details?.errorCode).toBe("queues_not_closed");
        // Zero partial cleanup!
        expect((await db.doc(`organizations/${orgId}`).get()).data()?.["deletedAt"]).toBeNull();
        expect((await db.doc(`queues/${queueId}`).get()).data()?.["archived"]).toBe(false);
        expect((await db.doc(`queueCodes/${codeNormalized}`).get()).exists).toBe(true);
        expect((await db.doc(`publicQueueProjections/${queueId}`).get()).exists).toBe(true);
        expect((await db.doc(`users/${admin.uid}`).get()).data()?.["orgId"]).toBe(orgId);
      }
    });

    it("atomically deletes Org, clears Admin/Staff mirrors, revokes invites/codes, archives Queues, removes DB-08/DB-09, and blocks Access Rules reads", async () => {
      const stamp = Date.now();
      const admin = await createSyntheticUser({
        uid: `usr_org6_admin_${stamp}`,
        email: `org6-admin-${stamp}@dawr.test`,
        emailVerified: true,
        role: "service_provider",
      });
      const staff1 = await createSyntheticUser({
        uid: `usr_org6_st1_${stamp}`,
        email: `org6-st1-${stamp}@dawr.test`,
        emailVerified: true,
        role: "service_provider",
      });
      const staff2 = await createSyntheticUser({
        uid: `usr_org6_st2_${stamp}`,
        email: `org6-st2-${stamp}@dawr.test`,
        emailVerified: true,
        role: "service_provider",
      });
      const customer = await createSyntheticUser({
        uid: `usr_org6_cust_${stamp}`,
        email: `org6-cust-${stamp}@dawr.test`,
        emailVerified: true,
        role: "customer",
      });

      const reqId = "550e8400-e29b-41d4-a716-446655440701";
      trackDoc(`${IDEMPOTENCY_KEYS_COLLECTION}/${admin.uid}_${reqId}`);
      const createRes = await callFunction<{ organization: { orgId: string } }>(
        "createOrganization",
        {
          requestId: reqId,
          nameAr: "مركز الخدمة",
          nameEn: "Service Center",
          category: "service_center",
        },
        admin.idToken,
      );
      const orgId = createRes.result!.organization.orgId;
      trackDoc(`organizations/${orgId}`);

      const now = Timestamp.now();
      const q1Id = `que_org6_1_${stamp}`;
      const q2Id = `que_org6_2_${stamp}`;
      const qArcId = `que_org6_arc_${stamp}`;
      const code1 = "C7M4P9";
      const code2 = "D8N5R3";
      const inviteId = `inv_org6_${stamp}`;
      const inviteCode = "W4K9R2NP";
      const histTicketId = `tkt_org6_hist_${stamp}`;
      const statsId = `${q1Id}_2026-12-19`;
      const reviewId = `rev_org6_${stamp}`;

      await db.doc(trackDoc(`staffMembers/${orgId}_${staff1.uid}`)).set({
        orgId,
        uid: staff1.uid,
        displayName: "Staff One",
        memberRole: "staff",
        assignedQueueIds: [q1Id],
        joinedAt: now,
        updatedAt: now,
      });
      await db.doc(trackDoc(`staffMembers/${orgId}_${staff2.uid}`)).set({
        orgId,
        uid: staff2.uid,
        displayName: "Staff Two",
        memberRole: "staff",
        assignedQueueIds: [q2Id],
        joinedAt: now,
        updatedAt: now,
      });
      await db.doc(`users/${staff1.uid}`).update({
        orgId,
        memberRole: "staff",
        assignedQueueIds: [q1Id],
      });
      await db.doc(`users/${staff2.uid}`).update({
        orgId,
        memberRole: "staff",
        assignedQueueIds: [q2Id],
      });

      await db.doc(trackDoc(`staffInvites/${inviteId}`)).set({
        inviteId,
        orgId,
        inviteCode,
        email: null,
        assignedQueueIds: [q1Id],
        status: "pending",
        expiresAt: Timestamp.fromMillis(now.toMillis() + 7 * 24 * 60 * 60 * 1000),
        redeemedByUid: null,
        purgeAt: Timestamp.fromMillis(now.toMillis() + 37 * 24 * 60 * 60 * 1000),
        createdAt: now,
        updatedAt: now,
      });
      await db.doc(trackDoc(`inviteCodes/${inviteCode}`)).set({
        inviteCode,
        inviteId,
        orgId,
        createdAt: now,
      });

      for (const q of [
        { id: q1Id, code: code1, staff: [staff1.uid], archived: false },
        { id: q2Id, code: code2, staff: [staff2.uid], archived: false },
        { id: qArcId, code: "F2G3H4", staff: [], archived: true },
      ]) {
        await db.doc(trackDoc(`queues/${q.id}`)).set({
          queueId: q.id,
          orgId,
          nameAr: "شباك",
          nameEn: "Window",
          prefix: "A",
          fallbackCode: q.code,
          qrUrl: `http://127.0.0.1:5000/q/${q.code}`,
          status: "closed",
          archived: q.archived,
          currentSessionId: `ses_${stamp}`,
          assignedStaffUids: q.staff,
          activeTicketId: null,
          activeTicketStatus: null,
          createdAt: now,
          updatedAt: now,
        });
        if (!q.archived) {
          await db.doc(trackDoc(`queueCodes/${q.code}`)).set({
            fallbackCode: q.code,
            queueId: q.id,
            orgId,
            createdAt: now,
          });
        }
        await db.doc(trackDoc(`publicQueueProjections/${q.id}`)).set({
          queueId: q.id,
          orgId,
          orgNameAr: "مركز الخدمة",
          orgNameEn: "Service Center",
          queueNameAr: "شباك",
          queueNameEn: "Window",
          status: "closed",
          sessionId: `ses_${stamp}`,
          effectiveAvgServiceMinutes: 5,
          capacityCap: null,
          countedSessionTickets: 0,
          waitingTicketIds: [],
          nowServingNumber: null,
          activeTicketStatus: null,
          updatedAt: now,
        });
      }

      await db.doc(trackDoc(`tickets/${histTicketId}`)).set({
        ticketId: histTicketId,
        queueId: q1Id,
        orgId,
        sessionId: `ses_${stamp}`,
        orgNameAr: "مركز الخدمة",
        orgNameEn: "Service Center",
        customerUid: customer.uid,
        status: "completed",
      });
      await db.doc(trackDoc(`dailyQueueStats/${statsId}`)).set({
        orgId,
        queueId: q1Id,
        dateCairo: "2026-12-19",
        completedCount: 1,
      });
      await db.doc(trackDoc(`reviews/${reviewId}`)).set({
        reviewId,
        orgId,
        queueId: q1Id,
        ticketId: histTicketId,
        rating: 5,
      });

      // Confirm Staff cannot call deleteOrganization
      const staffAttempt = await callFunction(
        "deleteOrganization",
        { orgId, confirmPhrase: "DELETE" },
        staff1.idToken,
      );
      expect(staffAttempt.error?.details?.errorCode).toBe("forbidden_org_access");

      // Confirm stale authentication (301s) via the Callable rejects with reauth_required without deleting,
      // and exact 300s boundary is accepted against Firestore Emulator.
      const boundaryAdmin = await createSyntheticUser({
        uid: `usr_org6_300s_${stamp}`,
        email: `org6-300s-${stamp}@dawr.test`,
        emailVerified: true,
        role: "service_provider",
      });
      const boundaryReqId = "550e8400-e29b-41d4-a716-446655440702";
      trackDoc(`${IDEMPOTENCY_KEYS_COLLECTION}/${boundaryAdmin.uid}_${boundaryReqId}`);
      const boundaryOrgRes = await callFunction<{ organization: { orgId: string } }>(
        "createOrganization",
        { requestId: boundaryReqId, nameEn: "Boundary Clinic", category: "clinic" },
        boundaryAdmin.idToken,
      );
      const boundaryOrgId = boundaryOrgRes.result!.organization.orgId;
      trackDoc(`organizations/${boundaryOrgId}`);

      const nowSec = Math.floor(Date.now() / 1000);
      await expect(
        deleteOrganization.run({
          data: { orgId, confirmPhrase: "DELETE" },
          auth: {
            uid: admin.uid,
            rawToken: "",
            token: {
              uid: admin.uid,
              role: "service_provider",
              email_verified: true,
              auth_time: nowSec - 301,
            } as never,
          },
          rawRequest: {} as never,
          acceptsStreaming: false,
        }),
      ).rejects.toMatchObject({
        code: "failed-precondition",
        details: { errorCode: "reauth_required" },
      });
      expect((await db.doc(`organizations/${orgId}`).get()).data()?.["deletedAt"]).toBeNull();

      // Use 299s delta so wall-clock jitter across the boundary call cannot drift past 300s;
      // exact integer 300.000s vs 301s is locked by injected-clock unit tests.
      const boundaryResult = await deleteOrganization.run({
        data: { orgId: boundaryOrgId, confirmPhrase: "DELETE" },
        auth: {
          uid: boundaryAdmin.uid,
          rawToken: "",
          token: {
            uid: boundaryAdmin.uid,
            role: "service_provider",
            email_verified: true,
            auth_time: nowSec - 299,
          } as never,
        },
        rawRequest: {} as never,
        acceptsStreaming: false,
      });
      expect(boundaryResult).toEqual({
        deleted: true,
        removedStaffCount: 0,
        archivedQueueCount: 0,
      });
      expect(
        (await db.doc(`organizations/${boundaryOrgId}`).get()).data()?.["deletedAt"],
      ).not.toBeNull();

      // Execute deleteOrganization as Admin via HTTP Callable (fresh auth_time)
      const delRes = await callFunction<{
        deleted: true;
        removedStaffCount: number;
        archivedQueueCount: number;
      }>("deleteOrganization", { orgId, confirmPhrase: "DELETE" }, admin.idToken);

      expect(delRes.status).toBe(200);
      expect(delRes.result).toEqual({
        deleted: true,
        removedStaffCount: 2,
        archivedQueueCount: 2,
      });

      // Assert DB-04 deleted
      expect((await db.doc(`staffMembers/${orgId}_${staff1.uid}`).get()).exists).toBe(false);
      expect((await db.doc(`staffMembers/${orgId}_${staff2.uid}`).get()).exists).toBe(false);

      // Assert DB-01 cleared while preserving immutable role
      for (const uid of [admin.uid, staff1.uid, staff2.uid]) {
        expect((await db.doc(`users/${uid}`).get()).data()).toMatchObject({
          role: "service_provider",
          orgId: null,
          memberRole: null,
          assignedQueueIds: [],
        });
      }

      // Assert DB-05 revoked & DB-06 deleted
      const inviteData = (await db.doc(`staffInvites/${inviteId}`).get()).data()!;
      expect(inviteData["status"]).toBe("revoked");
      expect((await db.doc(`inviteCodes/${inviteCode}`).get()).exists).toBe(false);

      // Assert DB-07 archived + DB-08/DB-09 deleted
      for (const qId of [q1Id, q2Id, qArcId]) {
        expect((await db.doc(`queues/${qId}`).get()).data()).toMatchObject({
          archived: true,
          assignedStaffUids: [],
        });
        expect((await db.doc(`publicQueueProjections/${qId}`).get()).exists).toBe(false);
      }
      expect((await db.doc(`queueCodes/${code1}`).get()).exists).toBe(false);
      expect((await db.doc(`queueCodes/${code2}`).get()).exists).toBe(false);

      // Assert DB-03 deletedAt & purgeChildrenAt = deletedAt + 30 days
      const orgData = (await db.doc(`organizations/${orgId}`).get()).data()!;
      expect(orgData["activeQueueCount"]).toBe(0);
      expect(orgData["staffCount"]).toBe(0);
      expect(orgData["activePrefixes"]).toEqual({});
      const deletedAt = (orgData["deletedAt"] as Timestamp).toDate();
      const purgeChildrenAt = (orgData["purgeChildrenAt"] as Timestamp).toDate();
      expect(purgeChildrenAt.getTime() - deletedAt.getTime()).toBe(THIRTY_DAYS_MS);

      // Historical data retained
      expect((await db.doc(`tickets/${histTicketId}`).get()).exists).toBe(true);
      expect((await db.doc(`dailyQueueStats/${statsId}`).get()).exists).toBe(true);
      expect((await db.doc(`reviews/${reviewId}`).get()).exists).toBe(true);

      // Access Rules immediately deny former Admin, Staff, and Customer reads on deleted Org resources
      const adminFs = testEnv
        .authenticatedContext(admin.uid, { role: "service_provider" })
        .firestore();
      const staffFs = testEnv
        .authenticatedContext(staff1.uid, { role: "service_provider" })
        .firestore();
      const customerFs = testEnv
        .authenticatedContext(customer.uid, { role: "customer" })
        .firestore();

      await assertFails(adminFs.doc(`organizations/${orgId}`).get());
      await assertFails(staffFs.doc(`organizations/${orgId}`).get());
      await assertFails(adminFs.doc(`staffInvites/${inviteId}`).get());
      await assertFails(staffFs.doc(`queues/${q1Id}`).get());
      const deletedProjSnap = await assertSucceeds(
        customerFs.doc(`publicQueueProjections/${q1Id}`).get(),
      );
      expect(deletedProjSnap.exists).toBe(false);
      // Customer still retains read access to their historical Ticket
      await assertSucceeds(customerFs.doc(`tickets/${histTicketId}`).get());
    });
  });
});
