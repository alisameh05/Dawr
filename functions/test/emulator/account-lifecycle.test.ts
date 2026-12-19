import fs from "node:fs";
import path from "node:path";
import {
  assertFails,
  initializeTestEnvironment,
  type RulesTestEnvironment,
} from "@firebase/rules-unit-testing";
import { deleteApp, initializeApp, type App } from "firebase-admin/app";
import { getAuth, type Auth } from "firebase-admin/auth";
import { getFirestore, Timestamp, type Firestore } from "firebase-admin/firestore";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import {
  AccountLifecycleService,
  createFirebaseAuthBoundary,
} from "../../src/commands/account/account-service";
import type { Ev03ApproachingTurnCandidate } from "../../src/commands/account/types";
import { registerUser, updateUserProfile, deleteAccount } from "../../src/index";
import { assertIsolatedEmulatorEnv, type IsolatedEmulatorEnv } from "./guard";

const RULES_PATH = path.resolve(__dirname, "../../../firebase/firestore.rules");

interface AuthSignInResult {
  readonly idToken: string;
  readonly refreshToken: string;
  readonly localId: string;
}

interface CallableHttpErrorBody {
  readonly error?: {
    readonly message?: string;
    readonly status?: string;
    readonly details?: {
      readonly errorCode?: string;
      readonly params?: Record<string, unknown>;
    };
  };
}

describe("API-01..API-03 Account Lifecycle Callables on isolated demo-dawr emulators", () => {
  let emulatorEnv: IsolatedEmulatorEnv;
  let adminApp: App;
  let auth: Auth;
  let db: Firestore;
  let testEnv: RulesTestEnvironment;

  const createdUids = new Set<string>();
  let userCounter = 0;

  async function createSyntheticAuthUser(options?: {
    readonly emailVerified?: boolean;
    readonly roleClaim?: "customer" | "service_provider";
  }): Promise<{
    readonly uid: string;
    readonly email: string;
    readonly password: string;
    readonly idToken: string;
    readonly refreshToken: string;
  }> {
    userCounter += 1;
    const email = `acct-test-${Date.now()}-${userCounter}@dawr.test`;
    const password = "TestPassword123!";
    const created = await auth.createUser({
      email,
      password,
      emailVerified: options?.emailVerified ?? false,
      displayName: "Synthetic Tester",
    });
    createdUids.add(created.uid);

    if (options?.roleClaim !== undefined) {
      await auth.setCustomUserClaims(created.uid, { role: options.roleClaim });
    }

    const signedIn = await signInWithPassword(email, password);
    return {
      uid: created.uid,
      email,
      password,
      idToken: signedIn.idToken,
      refreshToken: signedIn.refreshToken,
    };
  }

  async function signInWithPassword(
    email: string,
    password: string,
  ): Promise<AuthSignInResult> {
    const res = await fetch(
      `http://${emulatorEnv.auth.raw}/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=fake-emulator-key`,
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email,
          password,
          returnSecureToken: true,
        }),
      },
    );
    expect(res.status).toBe(200);
    return (await res.json()) as AuthSignInResult;
  }

  async function refreshIdToken(refreshToken: string): Promise<{
    readonly idToken: string;
    readonly refreshToken: string;
  }> {
    const res = await fetch(
      `http://${emulatorEnv.auth.raw}/securetoken.googleapis.com/v1/token?key=fake-emulator-key`,
      {
        method: "POST",
        headers: { "Content-Type": "application/x-www-form-urlencoded" },
        body: `grant_type=refresh_token&refresh_token=${encodeURIComponent(refreshToken)}`,
      },
    );
    expect(res.status).toBe(200);
    const body = (await res.json()) as { id_token: string; refresh_token: string };
    return {
      idToken: body.id_token,
      refreshToken: body.refresh_token,
    };
  }

  async function callFunction<TResult = unknown>(
    name: "registerUser" | "updateUserProfile" | "deleteAccount",
    data: unknown,
    idToken?: string,
  ): Promise<{
    readonly status: number;
    readonly result?: TResult;
    readonly error?: CallableHttpErrorBody["error"];
  }> {
    const headers: Record<string, string> = {
      "Content-Type": "application/json",
    };
    if (idToken !== undefined) {
      headers["Authorization"] = `Bearer ${idToken}`;
    }
    const url = `http://${emulatorEnv.functions.raw}/${emulatorEnv.projectId}/europe-west3/${name}`;
    const response = await fetch(url, {
      method: "POST",
      headers,
      body: JSON.stringify({ data }),
    });
    const json = (await response.json()) as
      | { result: TResult }
      | CallableHttpErrorBody;
    if (response.status === 200 && "result" in json) {
      return { status: response.status, result: json.result };
    }
    return {
      status: response.status,
      error: (json as CallableHttpErrorBody).error,
    };
  }

  function decodeJwtPayload(token: string): Record<string, unknown> {
    const parts = token.split(".");
    expect(parts.length).toBe(3);
    return JSON.parse(
      Buffer.from(parts[1]!, "base64url").toString("utf8"),
    ) as Record<string, unknown>;
  }

  beforeAll(async () => {
    emulatorEnv = assertIsolatedEmulatorEnv();
    adminApp = initializeApp(
      { projectId: emulatorEnv.projectId },
      `acct-emu-admin-${Date.now()}`,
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
    await testEnv.clearFirestore();
    for (const uid of createdUids) {
      await auth.deleteUser(uid).catch(() => undefined);
    }
    createdUids.clear();
  });

  afterAll(async () => {
    await testEnv.clearFirestore();
    for (const uid of createdUids) {
      await auth.deleteUser(uid).catch(() => undefined);
    }
    createdUids.clear();
    await deleteApp(adminApp).catch(() => undefined);
    await testEnv.cleanup();
  });

  it("configures Callables in europe-west3 with maxInstances 10 and dawr-cmd-sa", () => {
    for (const fn of [registerUser, updateUserProfile, deleteAccount]) {
      const endpoint = (fn as unknown as { __endpoint: Record<string, unknown> })
        .__endpoint;
      expect(endpoint["region"]).toEqual(["europe-west3"]);
      expect(endpoint["maxInstances"]).toBe(10);
      expect(endpoint["serviceAccountEmail"]).toBe("dawr-cmd-sa@");
    }
  });

  it("denies unauthenticated, pre-role, and revoked-token calls on API-01..API-03", async () => {
    for (const fnName of ["registerUser", "updateUserProfile", "deleteAccount"] as const) {
      const res = await callFunction(fnName, {});
      expect(res.status).toBe(401);
      expect(res.error?.details?.errorCode).toBe("unauthenticated");
    }

    const preRoleUser = await createSyntheticAuthUser({ emailVerified: false });

    const preRoleUpdate = await callFunction(
      "updateUserProfile",
      { language: "en" },
      preRoleUser.idToken,
    );
    expect(preRoleUpdate.status).toBe(403);
    expect(preRoleUpdate.error?.details?.errorCode).toBe("forbidden_role");

    const preRoleDelete = await callFunction(
      "deleteAccount",
      { confirmPhrase: "DELETE" },
      preRoleUser.idToken,
    );
    expect(preRoleDelete.status).toBe(403);
    expect(preRoleDelete.error?.details?.errorCode).toBe("forbidden_role");

    // Wait >1s before revoking refresh tokens so tokensValidAfterTime advances past auth_time second.
    await new Promise((resolve) => setTimeout(resolve, 1100));
    await auth.revokeRefreshTokens(preRoleUser.uid);

    const revokedRegister = await callFunction(
      "registerUser",
      {
        role: "customer",
        displayName: "Revoked User",
        language: "en",
        fcmToken: null,
      },
      preRoleUser.idToken,
    );
    expect(revokedRegister.status).toBe(401);
    expect(revokedRegister.error?.details?.errorCode).toBe("unauthenticated");

    // Verify API-03 also enforces token revocation check.
    const revDeleteUser = await createSyntheticAuthUser({
      emailVerified: false,
      roleClaim: "customer",
    });
    await new Promise((resolve) => setTimeout(resolve, 1100));
    await auth.revokeRefreshTokens(revDeleteUser.uid);
    const revokedDelete = await callFunction(
      "deleteAccount",
      { confirmPhrase: "DELETE" },
      revDeleteUser.idToken,
    );
    expect(revokedDelete.status).toBe(401);
    expect(revokedDelete.error?.details?.errorCode).toBe("unauthenticated");
  });

  it("API-01: registers unverified Customer, creates DB-01 + DB-02 + DB-16 claim, handles same-role retry and opposite-role rejection", async () => {
    const user = await createSyntheticAuthUser({ emailVerified: false });

    const first = await callFunction<{
      user: Record<string, unknown>;
      requiresTokenRefresh: boolean;
    }>(
      "registerUser",
      {
        role: "customer",
        displayName: "  Nour Hassan  ",
        language: "ar",
        fcmToken: "fcm_tok_initial_1",
      },
      user.idToken,
    );
    expect(first.status).toBe(200);
    expect(first.result?.requiresTokenRefresh).toBe(true);
    expect(first.result?.user).toMatchObject({
      uid: user.uid,
      role: "customer",
      displayName: "Nour Hassan",
      language: "ar",
      orgId: null,
      memberRole: null,
      assignedQueueIds: [],
      hasFcmToken: true,
    });
    expect("fcmToken" in (first.result?.user ?? {})).toBe(false);
    expect("lastJoinAt" in (first.result?.user ?? {})).toBe(false);

    // Verify DB-01, DB-02, DB-16
    const db01 = await db.doc(`users/${user.uid}`).get();
    const db02 = await db.doc(`userPrivate/${user.uid}`).get();
    expect(db01.exists).toBe(true);
    expect(db01.data()?.["hasFcmToken"]).toBe(true);
    expect(db01.data()?.["lastJoinAt"]).toBeNull();
    expect(db02.exists).toBe(true);
    expect(db02.data()?.["fcmToken"]).toBe("fcm_tok_initial_1");

    const authRecord = await auth.getUser(user.uid);
    expect(authRecord.customClaims?.["role"]).toBe("customer");

    // Token refresh delivers immutable claim
    const refreshed = await refreshIdToken(user.refreshToken);
    expect(decodeJwtPayload(refreshed.idToken)["role"]).toBe("customer");

    // Verify DB-02 remains inaccessible via Access Rules even after token refresh
    const customerClientDb = testEnv
      .authenticatedContext(user.uid, { role: "customer" })
      .firestore();
    await assertFails(customerClientDb.doc(`userPrivate/${user.uid}`).get());

    // Update profile first, then same-role retry preserves account and returns requiresTokenRefresh: false
    await callFunction(
      "updateUserProfile",
      { displayName: "Updated Nour" },
      refreshed.idToken,
    );
    const repeat = await callFunction<{
      user: Record<string, unknown>;
      requiresTokenRefresh: boolean;
    }>(
      "registerUser",
      {
        role: "customer",
        displayName: "Attempted Overwrite",
        language: "en",
        fcmToken: null,
      },
      refreshed.idToken,
    );
    expect(repeat.status).toBe(200);
    expect(repeat.result?.requiresTokenRefresh).toBe(false);
    expect(repeat.result?.user["displayName"]).toBe("Updated Nour");
    expect(repeat.result?.user["language"]).toBe("ar");

    // Opposite role returns role_immutable
    const opposite = await callFunction(
      "registerUser",
      {
        role: "service_provider",
        displayName: "Updated Nour",
        language: "en",
      },
      refreshed.idToken,
    );
    expect(opposite.status).toBe(400);
    expect(opposite.error?.details?.errorCode).toBe("role_immutable");
    expect((await auth.getUser(user.uid)).customClaims?.["role"]).toBe("customer");
  });

  it("API-01: serializes concurrent opposite-role registration races and recovers interrupted Auth/Firestore states", async () => {
    // 1. Concurrent opposite-role race
    const raceUser = await createSyntheticAuthUser({ emailVerified: true });
    const [resA, resB] = await Promise.all([
      callFunction<{ user: { role: string }; requiresTokenRefresh: boolean }>(
        "registerUser",
        { role: "customer", displayName: "Race User", language: "en" },
        raceUser.idToken,
      ),
      callFunction<{ user: { role: string }; requiresTokenRefresh: boolean }>(
        "registerUser",
        { role: "service_provider", displayName: "Race User", language: "ar" },
        raceUser.idToken,
      ),
    ]);

    const successes = [resA, resB].filter((r) => r.status === 200);
    const failures = [resA, resB].filter((r) => r.status !== 200);
    expect(successes).toHaveLength(1);
    expect(failures).toHaveLength(1);
    expect(failures[0]?.error?.details?.errorCode).toBe("role_immutable");

    const winningRole = successes[0]!.result!.user.role;
    const refreshedRace = await refreshIdToken(raceUser.refreshToken);
    expect(decodeJwtPayload(refreshedRace.idToken)["role"]).toBe(winningRole);
    expect((await db.doc(`users/${raceUser.uid}`).get()).data()?.["role"]).toBe(
      winningRole,
    );

    // 2. Recovery A: DB-16 claim set ("service_provider"), DB-01/DB-02 missing
    const claimOnlyUser = await createSyntheticAuthUser({
      emailVerified: true,
      roleClaim: "service_provider",
    });
    const wrongRecovery = await callFunction(
      "registerUser",
      { role: "customer", displayName: "Claim Only", language: "en" },
      claimOnlyUser.idToken,
    );
    expect(wrongRecovery.status).toBe(400);
    expect(wrongRecovery.error?.details?.errorCode).toBe("role_immutable");

    const okRecoveryA = await callFunction<{
      user: { role: string };
      requiresTokenRefresh: boolean;
    }>(
      "registerUser",
      { role: "service_provider", displayName: "Recovered Provider", language: "ar" },
      claimOnlyUser.idToken,
    );
    expect(okRecoveryA.status).toBe(200);
    expect(okRecoveryA.result?.user.role).toBe("service_provider");
    expect((await db.doc(`users/${claimOnlyUser.uid}`).get()).exists).toBe(true);
    expect((await db.doc(`userPrivate/${claimOnlyUser.uid}`).get()).exists).toBe(true);

    // 3. Recovery B: DB-01/DB-02 created ("customer"), DB-16 claim missing (simulated Auth outage)
    const fsOnlyUser = await createSyntheticAuthUser({ emailVerified: false });
    const failingAuthBoundary = {
      ...createFirebaseAuthBoundary(auth),
      async setCustomUserClaims(): Promise<void> {
        throw new Error("Simulated Auth transient failure");
      },
    };
    const brokenService = new AccountLifecycleService({
      db,
      auth: failingAuthBoundary,
    });
    await expect(
      brokenService.registerUser(
        { uid: fsOnlyUser.uid, rawIdToken: fsOnlyUser.idToken },
        undefined,
        {
          role: "customer",
          displayName: "Partial Customer",
          language: "en",
          fcmToken: null,
        },
      ),
    ).rejects.toThrow();

    // DB-01 exists without claim yet; opposite role is rejected and same role recovers claim
    const oppAfterPartial = await callFunction(
      "registerUser",
      { role: "service_provider", displayName: "Partial Customer", language: "en" },
      fsOnlyUser.idToken,
    );
    expect(oppAfterPartial.status).toBe(400);
    expect(oppAfterPartial.error?.details?.errorCode).toBe("role_immutable");

    const recoveredB = await callFunction<{
      user: { role: string };
      requiresTokenRefresh: boolean;
    }>(
      "registerUser",
      { role: "customer", displayName: "Partial Customer", language: "en" },
      fsOnlyUser.idToken,
    );
    expect(recoveredB.status).toBe(200);
    expect(recoveredB.result?.requiresTokenRefresh).toBe(true);
    const refreshedB = await refreshIdToken(fsOnlyUser.refreshToken);
    expect(decodeJwtPayload(refreshedB.idToken)["role"]).toBe("customer");
  });

  it("API-02: preserves omitted fields, clears fcmToken with null, and mirrors displayName onto Staff DB-04 or <=3 active Customer Tickets", async () => {
    // Customer with 3 active tickets (waiting, called, serving) + 1 completed ticket + 1 other customer ticket
    const cust = await createSyntheticAuthUser({ emailVerified: false });
    await callFunction(
      "registerUser",
      {
        role: "customer",
        displayName: "Old Customer",
        language: "ar",
        fcmToken: "tok_old",
      },
      cust.idToken,
    );
    const custRefreshed = await refreshIdToken(cust.refreshToken);

    const nowTs = Timestamp.now();
    await Promise.all([
      db.doc("tickets/tkt_wait").set({
        ticketId: "tkt_wait",
        queueId: "que_1",
        orgId: "org_1",
        sessionId: "ses_1",
        orgNameAr: "عيادة",
        orgNameEn: "Clinic",
        queueNameAr: "أ",
        queueNameEn: "A",
        ticketNumber: "A-001",
        sequenceNumber: 1,
        isWalkIn: false,
        customerUid: cust.uid,
        displayLabel: "Old Customer",
        status: "waiting",
        joinedAt: nowTs,
        calledAt: null,
        graceExpiresAt: null,
        servingStartedAt: null,
        completedAt: null,
        finalizedAt: null,
        waitDurationSeconds: null,
        serviceDurationSeconds: null,
        reviewed: false,
        callNonce: null,
        approachingAlertSent: false,
        statsDateCairo: "2026-12-19",
        purgeAt: null,
      }),
      db.doc("tickets/tkt_call").set({
        ticketId: "tkt_call",
        queueId: "que_2",
        orgId: "org_1",
        sessionId: "ses_1",
        orgNameAr: "عيادة",
        orgNameEn: "Clinic",
        queueNameAr: "ب",
        queueNameEn: "B",
        ticketNumber: "B-001",
        sequenceNumber: 1,
        isWalkIn: false,
        customerUid: cust.uid,
        displayLabel: "Old Customer",
        status: "called",
        joinedAt: nowTs,
        calledAt: nowTs,
        graceExpiresAt: nowTs,
        servingStartedAt: null,
        completedAt: null,
        finalizedAt: null,
        waitDurationSeconds: null,
        serviceDurationSeconds: null,
        reviewed: false,
        callNonce: "550e8400-e29b-41d4-a716-446655440001",
        approachingAlertSent: true,
        statsDateCairo: "2026-12-19",
        purgeAt: null,
      }),
      db.doc("tickets/tkt_serve").set({
        ticketId: "tkt_serve",
        queueId: "que_3",
        orgId: "org_1",
        sessionId: "ses_1",
        orgNameAr: "عيادة",
        orgNameEn: "Clinic",
        queueNameAr: "ج",
        queueNameEn: "C",
        ticketNumber: "C-001",
        sequenceNumber: 1,
        isWalkIn: false,
        customerUid: cust.uid,
        displayLabel: "Old Customer",
        status: "serving",
        joinedAt: nowTs,
        calledAt: nowTs,
        graceExpiresAt: null,
        servingStartedAt: nowTs,
        completedAt: null,
        finalizedAt: null,
        waitDurationSeconds: 60,
        serviceDurationSeconds: null,
        reviewed: false,
        callNonce: null,
        approachingAlertSent: true,
        statsDateCairo: "2026-12-19",
        purgeAt: null,
      }),
      db.doc("tickets/tkt_hist").set({
        ticketId: "tkt_hist",
        queueId: "que_1",
        orgId: "org_1",
        sessionId: "ses_0",
        orgNameAr: "عيادة",
        orgNameEn: "Clinic",
        queueNameAr: "أ",
        queueNameEn: "A",
        ticketNumber: "A-000",
        sequenceNumber: 1,
        isWalkIn: false,
        customerUid: cust.uid,
        displayLabel: "Old Customer",
        status: "completed",
        joinedAt: nowTs,
        calledAt: nowTs,
        graceExpiresAt: null,
        servingStartedAt: nowTs,
        completedAt: nowTs,
        finalizedAt: nowTs,
        waitDurationSeconds: 30,
        serviceDurationSeconds: 120,
        reviewed: false,
        callNonce: null,
        approachingAlertSent: false,
        statsDateCairo: "2026-12-18",
        purgeAt: nowTs,
      }),
    ]);

    const maxToken = "m".repeat(4096);
    const upd1 = await callFunction<{ user: Record<string, unknown> }>(
      "updateUserProfile",
      { displayName: "New Customer", fcmToken: maxToken },
      custRefreshed.idToken,
    );
    expect(upd1.status).toBe(200);
    expect(upd1.result?.user["displayName"]).toBe("New Customer");
    expect(upd1.result?.user["language"]).toBe("ar");
    expect(upd1.result?.user["hasFcmToken"]).toBe(true);
    expect((await db.doc(`userPrivate/${cust.uid}`).get()).data()?.["fcmToken"]).toBe(
      maxToken,
    );

    expect((await db.doc("tickets/tkt_wait").get()).data()?.["displayLabel"]).toBe(
      "New Customer",
    );
    expect((await db.doc("tickets/tkt_call").get()).data()?.["displayLabel"]).toBe(
      "New Customer",
    );
    expect((await db.doc("tickets/tkt_serve").get()).data()?.["displayLabel"]).toBe(
      "New Customer",
    );
    // Completed ticket is untouched by profile update
    expect((await db.doc("tickets/tkt_hist").get()).data()?.["displayLabel"]).toBe(
      "Old Customer",
    );

    // Clear FCM token with explicit null, omit displayName/language
    const upd2 = await callFunction<{ user: Record<string, unknown> }>(
      "updateUserProfile",
      { fcmToken: null },
      custRefreshed.idToken,
    );
    expect(upd2.status).toBe(200);
    expect(upd2.result?.user["hasFcmToken"]).toBe(false);
    expect(upd2.result?.user["displayName"]).toBe("New Customer");
    expect((await db.doc(`userPrivate/${cust.uid}`).get()).data()?.["fcmToken"]).toBeNull();

    // Staff displayName mirror onto DB-04
    const staff = await createSyntheticAuthUser({ emailVerified: true });
    await callFunction(
      "registerUser",
      { role: "service_provider", displayName: "Old Staff", language: "en" },
      staff.idToken,
    );
    const staffRefreshed = await refreshIdToken(staff.refreshToken);
    await db.doc(`users/${staff.uid}`).update({
      orgId: "org_staff_test",
      memberRole: "staff",
      assignedQueueIds: ["que_s1"],
    });
    await db.doc(`staffMembers/org_staff_test_${staff.uid}`).set({
      orgId: "org_staff_test",
      uid: staff.uid,
      displayName: "Old Staff",
      memberRole: "staff",
      assignedQueueIds: ["que_s1"],
      joinedAt: nowTs,
      updatedAt: nowTs,
    });

    const staffUpd = await callFunction<{ user: Record<string, unknown> }>(
      "updateUserProfile",
      { displayName: "Renamed Staff", language: "ar" },
      staffRefreshed.idToken,
    );
    expect(staffUpd.status).toBe(200);
    expect(
      (await db.doc(`staffMembers/org_staff_test_${staff.uid}`).get()).data()?.[
        "displayName"
      ],
    ).toBe("Renamed Staff");
  });

  it("API-03: enforces DELETE, 300/301s reauth_required, and org_must_be_deleted leaving state intact on failed gates", async () => {
    const admin = await createSyntheticAuthUser({ emailVerified: true });
    await callFunction(
      "registerUser",
      { role: "service_provider", displayName: "Org Admin", language: "en" },
      admin.idToken,
    );
    const adminRefreshed = await refreshIdToken(admin.refreshToken);

    const nowTs = Timestamp.now();
    await db.doc("organizations/org_live_1").set({
      orgId: "org_live_1",
      nameAr: "مكتب",
      nameEn: "Office",
      category: "university_office",
      adminUid: admin.uid,
      activeQueueCount: 0,
      staffCount: 0,
      activePrefixes: {},
      deletedAt: null,
      purgeChildrenAt: null,
      createdAt: nowTs,
      updatedAt: nowTs,
    });
    await db.doc(`users/${admin.uid}`).update({
      orgId: "org_live_1",
      memberRole: "admin",
    });

    // Wrong confirmation
    const badConfirm = await callFunction(
      "deleteAccount",
      { confirmPhrase: "delete" },
      adminRefreshed.idToken,
    );
    expect(badConfirm.status).toBe(400);
    expect(badConfirm.error?.details?.errorCode).toBe("invalid_input");

    // 301s stale auth_time via service boundary against real Auth + Firestore Emulators
    const authTimeSeconds = Number(decodeJwtPayload(adminRefreshed.idToken)["auth_time"]);
    const staleService = new AccountLifecycleService({
      db,
      auth: createFirebaseAuthBoundary(auth),
      now: () => new Date((authTimeSeconds + 301) * 1000),
    });
    await expect(
      staleService.deleteAccount(
        { uid: admin.uid, rawIdToken: adminRefreshed.idToken },
        "service_provider",
        authTimeSeconds,
        { confirmPhrase: "DELETE" },
      ),
    ).rejects.toMatchObject({
      code: "failed-precondition",
      details: { errorCode: "reauth_required" },
    });

    // Live org blocks deletion with org_must_be_deleted (even at exact 300s)
    const exact300Service = new AccountLifecycleService({
      db,
      auth: createFirebaseAuthBoundary(auth),
      now: () => new Date((authTimeSeconds + 300) * 1000),
    });
    await expect(
      exact300Service.deleteAccount(
        { uid: admin.uid, rawIdToken: adminRefreshed.idToken },
        "service_provider",
        authTimeSeconds,
        { confirmPhrase: "DELETE" },
      ),
    ).rejects.toMatchObject({
      code: "failed-precondition",
      details: { errorCode: "org_must_be_deleted" },
    });

    // All state remains intact after failed gates
    expect((await db.doc(`users/${admin.uid}`).get()).exists).toBe(true);
    expect((await db.doc(`userPrivate/${admin.uid}`).get()).exists).toBe(true);
    expect((await db.doc("organizations/org_live_1").get()).exists).toBe(true);
    expect((await auth.getUser(admin.uid)).uid).toBe(admin.uid);

    // Once Org is soft-deleted, Admin account deletion succeeds cleanly
    await db.doc("organizations/org_live_1").update({
      deletedAt: nowTs,
      purgeChildrenAt: Timestamp.fromDate(new Date(Date.now() + 30 * 86400_000)),
    });
    const deletedAdmin = await callFunction<{ deleted: boolean; canceledTicketIds: string[] }>(
      "deleteAccount",
      { confirmPhrase: "DELETE" },
      adminRefreshed.idToken,
    );
    expect(deletedAdmin.status).toBe(200);
    expect(deletedAdmin.result).toEqual({ deleted: true, canceledTicketIds: [] });
    expect((await db.doc(`users/${admin.uid}`).get()).exists).toBe(false);
    expect((await db.doc(`userPrivate/${admin.uid}`).get()).exists).toBe(false);
    await expect(auth.getUser(admin.uid)).rejects.toThrow();
  });

  it("API-03: detaches Staff membership, org staffCount, and Queue assignedStaffUids", async () => {
    const staff = await createSyntheticAuthUser({ emailVerified: true });
    await callFunction(
      "registerUser",
      { role: "service_provider", displayName: "Departing Staff", language: "en" },
      staff.idToken,
    );
    const staffRefreshed = await refreshIdToken(staff.refreshToken);
    const nowTs = Timestamp.now();

    await db.doc("organizations/org_detach").set({
      orgId: "org_detach",
      nameAr: "مكتب",
      nameEn: "Office",
      category: "service_center",
      adminUid: "usr_other_admin",
      activeQueueCount: 2,
      staffCount: 3,
      activePrefixes: { A: "que_d1", B: "que_d2" },
      deletedAt: null,
      purgeChildrenAt: null,
      createdAt: nowTs,
      updatedAt: nowTs,
    });
    await db.doc(`users/${staff.uid}`).update({
      orgId: "org_detach",
      memberRole: "staff",
      assignedQueueIds: ["que_d1", "que_d2"],
    });
    await db.doc(`staffMembers/org_detach_${staff.uid}`).set({
      orgId: "org_detach",
      uid: staff.uid,
      displayName: "Departing Staff",
      memberRole: "staff",
      assignedQueueIds: ["que_d1", "que_d2"],
      joinedAt: nowTs,
      updatedAt: nowTs,
    });
    await db.doc("queues/que_d1").set({
      queueId: "que_d1",
      orgId: "org_detach",
      assignedStaffUids: [staff.uid, "usr_peer_staff"],
      status: "open",
      archived: false,
      updatedAt: nowTs,
    });
    await db.doc("queues/que_d2").set({
      queueId: "que_d2",
      orgId: "org_detach",
      assignedStaffUids: [staff.uid],
      status: "closed",
      archived: false,
      updatedAt: nowTs,
    });

    const res = await callFunction<{ deleted: boolean; canceledTicketIds: string[] }>(
      "deleteAccount",
      { confirmPhrase: "DELETE" },
      staffRefreshed.idToken,
    );
    expect(res.status).toBe(200);
    expect(res.result).toEqual({ deleted: true, canceledTicketIds: [] });
    expect((await db.doc(`staffMembers/org_detach_${staff.uid}`).get()).exists).toBe(false);
    expect((await db.doc("organizations/org_detach").get()).data()?.["staffCount"]).toBe(2);
    expect((await db.doc("queues/que_d1").get()).data()?.["assignedStaffUids"]).toEqual([
      "usr_peer_staff",
    ]);
    expect((await db.doc("queues/que_d2").get()).data()?.["assignedStaffUids"]).toEqual([]);
    await expect(auth.getUser(staff.uid)).rejects.toThrow();
  });

  it("API-03: handles 0 turns, 3 active turns (Queue/Projection/DailyStats/EV-03), >400 historical Tickets, Review preservation, and interrupted cleanup recovery", async () => {
    // 1. Customer with 0 turns
    const zeroUser = await createSyntheticAuthUser({ emailVerified: false });
    await callFunction(
      "registerUser",
      { role: "customer", displayName: "Zero Turns", language: "en" },
      zeroUser.idToken,
    );
    const zeroRefreshed = await refreshIdToken(zeroUser.refreshToken);
    const zeroRes = await callFunction<{ deleted: boolean; canceledTicketIds: string[] }>(
      "deleteAccount",
      { confirmPhrase: "DELETE" },
      zeroRefreshed.idToken,
    );
    expect(zeroRes.status).toBe(200);
    expect(zeroRes.result).toEqual({ deleted: true, canceledTicketIds: [] });

    // 2. Customer with 3 active turns (1 called in Q1, 1 waiting in Q1 pushing others to EV-03, 1 last waiting in draining Q2)
    //    plus 405 historical tickets & 2 anonymous reviews
    const cust = await createSyntheticAuthUser({ emailVerified: false });
    await callFunction(
      "registerUser",
      { role: "customer", displayName: "Busy Customer", language: "ar", fcmToken: "tok_busy" },
      cust.idToken,
    );
    const custRefreshed = await refreshIdToken(cust.refreshToken);
    const nowTs = Timestamp.now();

    // Seed Queues & Projections
    await db.doc("queues/que_del_1").set({
      queueId: "que_del_1",
      orgId: "org_del",
      status: "open",
      archived: false,
      alertThreshold: 1,
      currentSessionId: "ses_del_1",
      countedSessionTickets: 6,
      activeTicketId: "tkt_act_called",
      activeTicketNumber: "A-001",
      activeTicketStatus: "called",
      updatedAt: nowTs,
    });
    await db.doc("publicQueueProjections/que_del_1").set({
      queueId: "que_del_1",
      orgId: "org_del",
      status: "open",
      sessionId: "ses_del_1",
      countedSessionTickets: 6,
      waitingTicketIds: ["tkt_other_1", "tkt_act_wait1", "tkt_walkin_2", "tkt_other_3"],
      nowServingNumber: "A-001",
      activeTicketStatus: "called",
      updatedAt: nowTs,
    });

    await db.doc("queues/que_del_2").set({
      queueId: "que_del_2",
      orgId: "org_del",
      status: "draining",
      archived: false,
      alertThreshold: 2,
      currentSessionId: "ses_del_2",
      countedSessionTickets: 1,
      activeTicketId: null,
      activeTicketNumber: null,
      activeTicketStatus: null,
      updatedAt: nowTs,
    });
    await db.doc("publicQueueProjections/que_del_2").set({
      queueId: "que_del_2",
      orgId: "org_del",
      status: "draining",
      sessionId: "ses_del_2",
      countedSessionTickets: 1,
      waitingTicketIds: ["tkt_act_wait2"],
      nowServingNumber: null,
      activeTicketStatus: null,
      updatedAt: nowTs,
    });

    // Seed existing dailyQueueStats for que_del_2 so increment preserves prior counts.
    await db.doc("dailyQueueStats/que_del_2_2026-12-19").set({
      orgId: "org_del",
      queueId: "que_del_2",
      dateCairo: "2026-12-19",
      completedCount: 5,
      autoClosedCount: 0,
      missedCount: 1,
      canceledCount: 1,
      totalWaitSeconds: 300,
      waitSampleCount: 5,
      totalValidServiceSeconds: 600,
      validServiceSampleCount: 5,
      hourlyCounts: { "10": 5 },
      staffReadableUntil: nowTs,
      purgeAt: nowTs,
      updatedAt: nowTs,
    });

    // Seed active tickets (3 owned by cust + 3 others in que_del_1)
    await Promise.all([
      db.doc("tickets/tkt_act_called").set({
        ticketId: "tkt_act_called",
        queueId: "que_del_1",
        orgId: "org_del",
        sessionId: "ses_del_1",
        ticketNumber: "A-001",
        sequenceNumber: 1,
        isWalkIn: false,
        customerUid: cust.uid,
        displayLabel: "Busy Customer",
        status: "called",
        joinedAt: nowTs,
        callNonce: "nonce-1",
        approachingAlertSent: true,
        statsDateCairo: "2026-12-19",
        purgeAt: null,
      }),
      db.doc("tickets/tkt_other_1").set({
        ticketId: "tkt_other_1",
        queueId: "que_del_1",
        orgId: "org_del",
        sessionId: "ses_del_1",
        ticketNumber: "A-002",
        sequenceNumber: 2,
        isWalkIn: false,
        customerUid: "usr_other_1",
        displayLabel: "Other 1",
        status: "waiting",
        joinedAt: nowTs,
        callNonce: null,
        approachingAlertSent: false,
        statsDateCairo: "2026-12-19",
        purgeAt: null,
      }),
      db.doc("tickets/tkt_act_wait1").set({
        ticketId: "tkt_act_wait1",
        queueId: "que_del_1",
        orgId: "org_del",
        sessionId: "ses_del_1",
        ticketNumber: "A-003",
        sequenceNumber: 3,
        isWalkIn: false,
        customerUid: cust.uid,
        displayLabel: "Busy Customer",
        status: "waiting",
        joinedAt: nowTs,
        callNonce: null,
        approachingAlertSent: false,
        statsDateCairo: "2026-12-19",
        purgeAt: null,
      }),
      db.doc("tickets/tkt_walkin_2").set({
        ticketId: "tkt_walkin_2",
        queueId: "que_del_1",
        orgId: "org_del",
        sessionId: "ses_del_1",
        ticketNumber: "A-004",
        sequenceNumber: 4,
        isWalkIn: true,
        customerUid: null,
        displayLabel: "Walk-in",
        status: "waiting",
        joinedAt: nowTs,
        callNonce: null,
        approachingAlertSent: false,
        statsDateCairo: "2026-12-19",
        purgeAt: null,
      }),
      db.doc("tickets/tkt_other_3").set({
        ticketId: "tkt_other_3",
        queueId: "que_del_1",
        orgId: "org_del",
        sessionId: "ses_del_1",
        ticketNumber: "A-005",
        sequenceNumber: 5,
        isWalkIn: false,
        customerUid: "usr_other_3",
        displayLabel: "Other 3",
        status: "waiting",
        joinedAt: nowTs,
        callNonce: null,
        approachingAlertSent: false,
        statsDateCairo: "2026-12-19",
        purgeAt: null,
      }),
      db.doc("tickets/tkt_act_wait2").set({
        ticketId: "tkt_act_wait2",
        queueId: "que_del_2",
        orgId: "org_del",
        sessionId: "ses_del_2",
        ticketNumber: "B-001",
        sequenceNumber: 1,
        isWalkIn: false,
        customerUid: cust.uid,
        displayLabel: "Busy Customer",
        status: "waiting",
        joinedAt: nowTs,
        callNonce: null,
        approachingAlertSent: false,
        statsDateCairo: "2026-12-19",
        purgeAt: null,
      }),
    ]);

    // Seed 405 historical tickets across 2 batches (>400!) + 2 anonymous reviews
    for (let start = 0; start < 405; start += 400) {
      const batch = db.batch();
      const end = Math.min(405, start + 400);
      for (let i = start; i < end; i++) {
        const id = `tkt_hist_${String(i).padStart(3, "0")}`;
        batch.set(db.doc(`tickets/${id}`), {
          ticketId: id,
          queueId: "que_del_1",
          orgId: "org_del",
          sessionId: "ses_old",
          ticketNumber: `A-${100 + i}`,
          sequenceNumber: 100 + i,
          isWalkIn: false,
          customerUid: cust.uid,
          displayLabel: "Busy Customer",
          status: "completed",
          joinedAt: nowTs,
          finalizedAt: nowTs,
          reviewed: i < 2,
          callNonce: null,
          approachingAlertSent: false,
          statsDateCairo: "2026-12-10",
          purgeAt: nowTs,
        });
      }
      await batch.commit();
    }
    await db.doc("reviews/rev_anon_1").set({
      reviewId: "rev_anon_1",
      orgId: "org_del",
      queueId: "que_del_1",
      ticketId: "tkt_hist_000",
      ticketNumber: "A-100",
      rating: 5,
      comment: "Great service!",
      createdAt: nowTs,
    });

    const authTimeSeconds = Number(decodeJwtPayload(custRefreshed.idToken)["auth_time"]);
    const capturedEv03: Ev03ApproachingTurnCandidate[] = [];
    const svc = new AccountLifecycleService({
      db,
      auth: createFirebaseAuthBoundary(auth),
      onApproachingTurnEligible(candidates: readonly Ev03ApproachingTurnCandidate[]) {
        capturedEv03.push(...candidates);
      },
    });
    const delResult = await svc.deleteAccount(
      { uid: cust.uid, rawIdToken: custRefreshed.idToken },
      "customer",
      authTimeSeconds,
      { confirmPhrase: "DELETE" },
    );

    expect(delResult.deleted).toBe(true);
    expect(delResult.canceledTicketIds.sort()).toEqual([
      "tkt_act_called",
      "tkt_act_wait1",
      "tkt_act_wait2",
    ]);

    expect(
      (await db.doc("tickets/tkt_act_called").get()).data()?.["graceExpiresAt"],
    ).toBeNull();
    expect(
      (await db.doc("tickets/tkt_act_called").get()).data()?.["callNonce"],
    ).toBeNull();

    // Queue 1 & Projection 1 reconciled
    const q1 = (await db.doc("queues/que_del_1").get()).data()!;
    expect(q1["activeTicketId"]).toBeNull();
    expect(q1["activeTicketNumber"]).toBeNull();
    expect(q1["activeTicketStatus"]).toBeNull();
    expect(q1["countedSessionTickets"]).toBe(4);
    expect(q1["status"]).toBe("open");

    const p1 = (await db.doc("publicQueueProjections/que_del_1").get()).data()!;
    expect(p1["waitingTicketIds"]).toEqual(["tkt_other_1", "tkt_walkin_2", "tkt_other_3"]);
    expect(p1["nowServingNumber"]).toBeNull();
    expect(p1["activeTicketStatus"]).toBeNull();
    expect(p1["countedSessionTickets"]).toBe(4);

    // Queue 2 auto-closed from draining
    expect((await db.doc("queues/que_del_2").get()).data()?.["status"]).toBe("closed");
    expect(
      (await db.doc("publicQueueProjections/que_del_2").get()).data()?.["status"],
    ).toBe("closed");

    // Daily Stats created with canceledCount & Cairo staffReadableUntil
    const stats1 = (await db.doc("dailyQueueStats/que_del_1_2026-12-19").get()).data()!;
    expect(stats1["canceledCount"]).toBe(2);
    expect(stats1["staffReadableUntil"]).toBeInstanceOf(Timestamp);
    const stats2 = (await db.doc("dailyQueueStats/que_del_2_2026-12-19").get()).data()!;
    expect(stats2["canceledCount"]).toBe(2);
    expect(stats2["completedCount"]).toBe(5);
    expect(stats2["missedCount"]).toBe(1);

    // EV-03 eligibility: tkt_other_1 (peopleAhead=0 <= 1) eligible; tkt_walkin_2 (peopleAhead=1, walk-in) excluded; tkt_other_3 (peopleAhead=2 > 1) not eligible
    expect(capturedEv03).toEqual([
      {
        ticketId: "tkt_other_1",
        queueId: "que_del_1",
        orgId: "org_del",
        customerUid: "usr_other_1",
        ticketNumber: "A-002",
        peopleAhead: 0,
      },
    ]);
    expect((await db.doc("tickets/tkt_other_1").get()).data()?.["approachingAlertSent"]).toBe(
      true,
    );
    expect((await db.doc("tickets/tkt_walkin_2").get()).data()?.["approachingAlertSent"]).toBe(
      false,
    );

    // All 408 tickets scrubbed, zero remaining for cust.uid
    const remainingSnap = await db
      .collection("tickets")
      .where("customerUid", "==", cust.uid)
      .get();
    expect(remainingSnap.empty).toBe(true);
    expect((await db.doc("tickets/tkt_hist_404").get()).data()?.["displayLabel"]).toBe(
      "Deleted User",
    );
    expect((await db.doc("tickets/tkt_hist_404").get()).data()?.["customerUid"]).toBeNull();

    // Anonymous review preserved untouched
    expect((await db.doc("reviews/rev_anon_1").get()).data()).toMatchObject({
      reviewId: "rev_anon_1",
      rating: 5,
      comment: "Great service!",
      ticketId: "tkt_hist_000",
    });

    // Auth user deleted last; cached JWT cannot re-register or delete again
    await expect(auth.getUser(cust.uid)).rejects.toThrow();
    const undoAttempt = await callFunction(
      "registerUser",
      { role: "customer", displayName: "Resurrected", language: "en" },
      custRefreshed.idToken,
    );
    expect(undoAttempt.status).toBe(401);
    expect(undoAttempt.error?.details?.errorCode).toBe("unauthenticated");
    expect((await db.doc(`users/${cust.uid}`).get()).exists).toBe(false);

    // 3. Interrupted cleanup recovery:
    //    (a) Auth deleteUser fails transiently before reporting success -> does NOT report deleted, Auth remains
    const interrupted = await createSyntheticAuthUser({
      emailVerified: false,
      roleClaim: "customer",
    });
    for (let i = 0; i < 5; i++) {
      await db.doc(`tickets/tkt_rec_${i}`).set({
        ticketId: `tkt_rec_${i}`,
        queueId: "que_rec",
        orgId: "org_rec",
        sessionId: "ses_rec",
        ticketNumber: `R-00${i + 1}`,
        sequenceNumber: i + 1,
        isWalkIn: false,
        customerUid: interrupted.uid,
        displayLabel: "Interrupted User",
        status: "completed",
        joinedAt: nowTs,
        finalizedAt: nowTs,
        reviewed: false,
        callNonce: null,
        approachingAlertSent: false,
        statsDateCairo: "2026-12-15",
        purgeAt: nowTs,
      });
    }

    const failingDeleteService = new AccountLifecycleService({
      db,
      auth: {
        ...createFirebaseAuthBoundary(auth),
        async deleteUser(): Promise<void> {
          throw new Error("Simulated Auth deleteUser transient error");
        },
      },
    });
    const interruptedAuthTime = Number(
      decodeJwtPayload(interrupted.idToken)["auth_time"],
    );
    await expect(
      failingDeleteService.deleteAccount(
        { uid: interrupted.uid, rawIdToken: interrupted.idToken },
        "customer",
        interruptedAuthTime,
        { confirmPhrase: "DELETE" },
      ),
    ).rejects.toThrow("Simulated Auth deleteUser transient error");
    // Auth user still exists before recovery
    expect((await auth.getUser(interrupted.uid)).uid).toBe(interrupted.uid);

    //    (b) Re-authenticate & retry deletion (DB-01/DB-02 already gone) -> completes cleanly
    const freshInterrupted = await signInWithPassword(
      interrupted.email,
      interrupted.password,
    );
    const recoveryRes = await callFunction<{ deleted: boolean; canceledTicketIds: string[] }>(
      "deleteAccount",
      { confirmPhrase: "DELETE" },
      freshInterrupted.idToken,
    );
    expect(recoveryRes.status).toBe(200);
    expect(recoveryRes.result).toEqual({ deleted: true, canceledTicketIds: [] });
    expect(
      (await db.collection("tickets").where("customerUid", "==", interrupted.uid).get())
        .empty,
    ).toBe(true);
    expect((await db.doc("tickets/tkt_rec_4").get()).data()?.["displayLabel"]).toBe(
      "Deleted User",
    );
    await expect(auth.getUser(interrupted.uid)).rejects.toThrow();
  });
});
