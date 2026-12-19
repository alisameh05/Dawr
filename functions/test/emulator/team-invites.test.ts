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
import { getFirestore, Timestamp, type Firestore } from "firebase-admin/firestore";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import {
  getIdempotencyDocPath,
  getRateLimitDocPath,
  IDEMPOTENCY_TTL_MS,
} from "../../src/shared";
import { assertIsolatedEmulatorEnv, type IsolatedEmulatorEnv } from "./guard";
import { startMockSmtpServer, type MockSmtpServer } from "./mock-smtp-server";

const RULES_PATH = path.resolve(__dirname, "../../../firebase/firestore.rules");
const DAY_MS = 24 * 60 * 60 * 1000;

interface SyntheticUser {
  readonly uid: string;
  readonly email: string;
  readonly idToken: string;
}

interface CallableErrorBody {
  readonly error?: {
    readonly status?: string;
    readonly message?: string;
    readonly details?: {
      readonly errorCode?: string;
      readonly params?: Record<string, unknown>;
    };
  };
}

describe("SPEC-2.1.4 Team invites, redemption, and access revocation (Auth, Firestore, Functions Emulators)", () => {
  let emulatorEnv: IsolatedEmulatorEnv;
  let adminApp: App;
  let auth: Auth;
  let db: Firestore;
  let testEnv: RulesTestEnvironment;
  let smtpServer: MockSmtpServer;

  const createdUids: string[] = [];
  const trackedPaths: string[] = [];
  let userSeq = 0;

  function trackDoc(docPath: string): string {
    trackedPaths.push(docPath);
    return docPath;
  }

  async function createSignedInUser(options: {
    readonly role?: "customer" | "service_provider";
    readonly emailVerified?: boolean;
    readonly displayName?: string;
    readonly seedFirestoreUser?: boolean;
  }): Promise<SyntheticUser> {
    userSeq++;
    const email = `team-emu-${Date.now()}-${userSeq}@dawr.test`;
    const password = "TeamTestPassword123!";
    const created = await auth.createUser({
      email,
      password,
      displayName: options.displayName ?? `User ${userSeq}`,
      emailVerified: options.emailVerified ?? true,
    });
    createdUids.push(created.uid);

    if (options.role) {
      await auth.setCustomUserClaims(created.uid, { role: options.role });
    }

    if (options.seedFirestoreUser && options.role) {
      const now = Timestamp.now();
      await db.doc(trackDoc(`users/${created.uid}`)).set({
        uid: created.uid,
        role: options.role,
        displayName: options.displayName ?? `User ${userSeq}`,
        language: "en",
        orgId: null,
        memberRole: null,
        assignedQueueIds: [],
        hasFcmToken: false,
        lastJoinAt: null,
        createdAt: now,
        updatedAt: now,
      });
    }

    const signInRes = await fetch(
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
    if (signInRes.status !== 200) {
      throw new Error(`Auth emulator signIn failed: ${await signInRes.text()}`);
    }
    const payload = (await signInRes.json()) as { idToken: string };
    return {
      uid: created.uid,
      email,
      idToken: payload.idToken,
    };
  }

  async function callFunction<TResult>(
    functionName: string,
    data: unknown,
    idToken: string | null,
  ): Promise<{
    readonly ok: boolean;
    readonly httpStatus: number;
    readonly result?: TResult;
    readonly error?: CallableErrorBody["error"];
  }> {
    const url = `http://${emulatorEnv.functions.raw}/${emulatorEnv.projectId}/europe-west3/${functionName}`;
    const headers: Record<string, string> = {
      "Content-Type": "application/json",
    };
    if (idToken !== null) {
      headers["Authorization"] = `Bearer ${idToken}`;
    }

    const response = await fetch(url, {
      method: "POST",
      headers,
      body: JSON.stringify({ data }),
    });

    const json = (await response.json()) as { result?: TResult } & CallableErrorBody;
    if (response.ok && json.result !== undefined) {
      return {
        ok: true,
        httpStatus: response.status,
        result: json.result,
      };
    }
    return {
      ok: false,
      httpStatus: response.status,
      ...(json.error !== undefined ? { error: json.error } : {}),
    };
  }

  async function seedOrgWithQueues(options: {
    readonly orgId: string;
    readonly adminUid: string;
    readonly queueIds: readonly string[];
    readonly staffCount?: number;
    readonly nameAr?: string | null;
    readonly nameEn?: string | null;
    readonly archivedQueueIds?: readonly string[];
    readonly deletedAt?: Date | null;
  }) {
    const now = Timestamp.now();
    await db.doc(trackDoc(`organizations/${options.orgId}`)).set({
      orgId: options.orgId,
      nameAr: options.nameAr === undefined ? "عيادة الأمل" : options.nameAr,
      nameEn: options.nameEn === undefined ? "Al-Amal Clinic" : options.nameEn,
      category: "clinic",
      adminUid: options.adminUid,
      activeQueueCount: options.queueIds.length,
      staffCount: options.staffCount ?? 0,
      activePrefixes: {},
      deletedAt: options.deletedAt ? Timestamp.fromDate(options.deletedAt) : null,
      purgeChildrenAt: null,
      createdAt: now,
      updatedAt: now,
    });

    for (const queueId of options.queueIds) {
      await db.doc(trackDoc(`queues/${queueId}`)).set({
        queueId,
        orgId: options.orgId,
        nameAr: `شباك ${queueId}`,
        nameEn: `Window ${queueId}`,
        prefix: "A",
        fallbackCode: "K7M4P9",
        qrUrl: "https://dawr-staging.web.app/q/K7M4P9",
        status: "closed",
        archived: false,
        defaultServiceMinutes: 5,
        alertThreshold: 2,
        graceTimerMinutes: 3,
        capacityCap: null,
        effectiveAvgServiceMinutes: 5,
        currentSessionId: null,
        assignedStaffUids: [],
        rollingValidServiceSeconds: [],
        lastSequenceNumber: 0,
        countedSessionTickets: 0,
        activeTicketId: null,
        activeTicketNumber: null,
        activeTicketStatus: null,
        createdAt: now,
        updatedAt: now,
      });
    }

    for (const archivedId of options.archivedQueueIds ?? []) {
      await db.doc(trackDoc(`queues/${archivedId}`)).set({
        queueId: archivedId,
        orgId: options.orgId,
        nameAr: "مؤرشف",
        nameEn: "Archived",
        archived: true,
        assignedStaffUids: [],
        createdAt: now,
        updatedAt: now,
      });
    }
  }

  async function clearTrackedFirestoreDocs() {
    const collectionsToClear = [
      "users",
      "organizations",
      "staffMembers",
      "staffInvites",
      "inviteCodes",
      "queues",
      "rateLimits",
      "idempotencyKeys",
    ];
    for (const col of collectionsToClear) {
      const snap = await db.collection(col).get();
      await Promise.all(snap.docs.map((d) => d.ref.delete().catch(() => undefined)));
    }
    trackedPaths.length = 0;
  }

  beforeAll(async () => {
    emulatorEnv = assertIsolatedEmulatorEnv();
    adminApp = initializeApp(
      { projectId: emulatorEnv.projectId },
      `team-emu-admin-${Date.now()}`,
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

    const smtpPort = Number(process.env["DAWR_EMULATOR_SMTP_PORT"] ?? "25025");
    smtpServer = await startMockSmtpServer(smtpPort, "127.0.0.1");
  });

  beforeEach(async () => {
    smtpServer.clear();
    await clearTrackedFirestoreDocs();
  });

  afterAll(async () => {
    await clearTrackedFirestoreDocs();
    await Promise.all(
      createdUids.map((uid) => auth.deleteUser(uid).catch(() => undefined)),
    );
    if (smtpServer) {
      await smtpServer.close();
    }
    if (adminApp) {
      await deleteApp(adminApp).catch(() => undefined);
    }
    if (testEnv) {
      await testEnv.cleanup();
    }
  });

  it("enforces auth, role, verification, and input validation gates across API-07..API-10", async () => {
    const admin = await createSignedInUser({ role: "service_provider" });
    const customer = await createSignedInUser({ role: "customer", seedFirestoreUser: true });
    const preRole = await createSignedInUser({});
    const unverifiedProvider = await createSignedInUser({
      role: "service_provider",
      emailVerified: false,
      seedFirestoreUser: true,
    });

    const orgId = "org_gate_1122334455";
    const queueId = "que_gate_1122334455";
    const archivedQueueId = "que_gate_archived11";
    await seedOrgWithQueues({
      orgId,
      adminUid: admin.uid,
      queueIds: [queueId],
      archivedQueueIds: [archivedQueueId],
    });

    // Unauthenticated
    const unauthCreate = await callFunction(
      "createStaffInvite",
      {
        requestId: "550e8400-e29b-41d4-a716-446655440100",
        orgId,
        assignedQueueIds: [queueId],
      },
      null,
    );
    expect(unauthCreate.ok).toBe(false);
    expect(unauthCreate.error?.details?.errorCode).toBe("unauthenticated");

    // Pre-role
    const preRoleCall = await callFunction(
      "redeemStaffInvite",
      { inviteCode: "W4K9R2NP" },
      preRole.idToken,
    );
    expect(preRoleCall.error?.details?.errorCode).toBe("forbidden_role");

    // Customer denied across all 4
    expect(
      (
        await callFunction(
          "createStaffInvite",
          {
            requestId: "550e8400-e29b-41d4-a716-446655440101",
            orgId,
            assignedQueueIds: [queueId],
          },
          customer.idToken,
        )
      ).error?.details?.errorCode,
    ).toBe("forbidden_role");
    expect(
      (
        await callFunction(
          "revokeStaffInvite",
          { orgId, inviteId: "inv_1" },
          customer.idToken,
        )
      ).error?.details?.errorCode,
    ).toBe("forbidden_role");
    expect(
      (
        await callFunction(
          "redeemStaffInvite",
          { inviteCode: "W4K9R2NP" },
          customer.idToken,
        )
      ).error?.details?.errorCode,
    ).toBe("customer_cannot_redeem_invite");
    expect(
      (
        await callFunction(
          "manageStaffMember",
          { orgId, staffUid: "usr_x", action: "remove" },
          customer.idToken,
        )
      ).error?.details?.errorCode,
    ).toBe("forbidden_role");

    // Unverified provider rejected on API-09
    expect(
      (
        await callFunction(
          "redeemStaffInvite",
          { inviteCode: "W4K9R2NP" },
          unverifiedProvider.idToken,
        )
      ).error?.details?.errorCode,
    ).toBe("email_not_verified");

    // Malformed email (>254 chars, CR/LF), invalid archived queue
    expect(
      (
        await callFunction(
          "createStaffInvite",
          {
            requestId: "550e8400-e29b-41d4-a716-446655440102",
            orgId,
            assignedQueueIds: [queueId],
            email: `${"a".repeat(245)}@dawr.test`,
          },
          admin.idToken,
        )
      ).error?.details?.errorCode,
    ).toBe("invalid_input");
    expect(
      (
        await callFunction(
          "createStaffInvite",
          {
            requestId: "550e8400-e29b-41d4-a716-446655440103",
            orgId,
            assignedQueueIds: [archivedQueueId],
          },
          admin.idToken,
        )
      ).error?.details?.errorCode,
    ).toBe("invalid_input");
  });

  it("exercises API-07 email delivery outcomes, HTML/CRLF sanitization, 24h replay, caller isolation, and daily quota reset", async () => {
    const adminA = await createSignedInUser({ role: "service_provider" });
    const adminB = await createSignedInUser({ role: "service_provider" });
    const orgA = "org_smtp_a_11223344";
    const orgB = "org_smtp_b_11223344";
    const qA = "que_smtp_a_11223344";
    const qB = "que_smtp_b_11223344";

    await seedOrgWithQueues({
      orgId: orgA,
      adminUid: adminA.uid,
      queueIds: [qA],
      nameAr: "عيادة <الأمل>",
      nameEn: `Clinic & "Care"\r\nBcc: evil@attacker.test`,
    });
    await seedOrgWithQueues({
      orgId: orgB,
      adminUid: adminB.uid,
      queueIds: [qB],
    });

    // 1. No recipient (email omitted): emailSent=false, DB-14 untouched, 0 SMTP sends, replay matches
    const reqNoEmail = "550e8400-e29b-41d4-a716-446655440201";
    const noEmailRes = await callFunction<{
      invite: { inviteId: string; inviteCode: string; email: string | null; orgId: string };
      emailSent: boolean;
    }>(
      "createStaffInvite",
      { requestId: reqNoEmail, orgId: orgA, assignedQueueIds: [qA] },
      adminA.idToken,
    );
    expect(noEmailRes.ok).toBe(true);
    expect(noEmailRes.result?.emailSent).toBe(false);
    expect(noEmailRes.result?.invite.email).toBeNull();
    expect(smtpServer.messages).toHaveLength(0);
    expect((await db.doc(getRateLimitDocPath(orgA, "inviteEmail")).get()).exists).toBe(false);

    const noEmailReplay = await callFunction(
      "createStaffInvite",
      { requestId: reqNoEmail, orgId: orgA, assignedQueueIds: [qA] },
      adminA.idToken,
    );
    expect(noEmailReplay.result).toEqual(noEmailRes.result);
    expect(smtpServer.messages).toHaveLength(0);

    // 2. Success (250 OK) + HTML escaping + CR/LF header stripping + lost reply replay + caller isolation
    const reqOk = "550e8400-e29b-41d4-a716-446655440202";
    const concurrentSameId = await Promise.all([
      callFunction<{ invite: { inviteId: string; inviteCode: string }; emailSent: boolean }>(
        "createStaffInvite",
        {
          requestId: reqOk,
          orgId: orgA,
          assignedQueueIds: [qA],
          email: "ok-staff@dawr.test",
        },
        adminA.idToken,
      ),
      callFunction<{ invite: { inviteId: string; inviteCode: string }; emailSent: boolean }>(
        "createStaffInvite",
        {
          requestId: reqOk,
          orgId: orgA,
          assignedQueueIds: [qA],
          email: "ok-staff@dawr.test",
        },
        adminA.idToken,
      ),
    ]);
    expect(concurrentSameId.every((r) => r.ok)).toBe(true);
    expect(concurrentSameId[0]?.result?.invite.inviteId).toBe(
      concurrentSameId[1]?.result?.invite.inviteId,
    );
    expect(smtpServer.messages).toHaveLength(1);
    const rawMime = smtpServer.messages[0]?.rawData ?? "";
    const headerEndIdx = rawMime.indexOf("\r\n\r\n");
    const headerSection = headerEndIdx >= 0 ? rawMime.slice(0, headerEndIdx) : rawMime;
    expect(headerSection).not.toMatch(/^Bcc:/im);

    const unfoldedQp = rawMime.replace(/=\r?\n/g, "");
    const decodedMime = unfoldedQp.replace(/((?:=[0-9A-F]{2})+)/g, (seq) => {
      const bytes = seq
        .split("=")
        .filter((part) => part.length > 0)
        .map((hex) => Number.parseInt(hex, 16));
      return Buffer.from(bytes).toString("utf8");
    });
    expect(decodedMime).toContain("Clinic &amp; &quot;Care&quot;");
    expect(decodedMime).toContain("عيادة &lt;الأمل&gt;");

    const idempPathOk = getIdempotencyDocPath(adminA.uid, reqOk);
    const idempSnapOk = await db.doc(idempPathOk).get();
    const originalExpiresAt = (idempSnapOk.data()?.["expiresAt"] as Timestamp).toMillis();
    const originalCreatedAt = (idempSnapOk.data()?.["createdAt"] as Timestamp).toMillis();
    expect(originalExpiresAt - originalCreatedAt).toBe(IDEMPOTENCY_TTL_MS);
    expect(idempSnapOk.data()?.["emailDeliveryStatus"]).toBe("sent");

    // Lost reply replay after 250 OK returns emailSent: true with 0 extra SMTP sends
    const okReplay = await callFunction(
      "createStaffInvite",
      {
        requestId: reqOk,
        orgId: orgA,
        assignedQueueIds: [qA],
        email: "ok-staff@dawr.test",
      },
      adminA.idToken,
    );
    expect(okReplay.result).toEqual({
      invite: concurrentSameId[0]!.result!.invite,
      emailSent: true,
    });
    expect(smtpServer.messages).toHaveLength(1);

    // Caller isolation: adminB using exact same reqOk creates independent invite on orgB
    const adminBRes = await callFunction<{ invite: { orgId: string; inviteId: string } }>(
      "createStaffInvite",
      { requestId: reqOk, orgId: orgB, assignedQueueIds: [qB] },
      adminB.idToken,
    );
    expect(adminBRes.ok).toBe(true);
    expect(adminBRes.result?.invite.orgId).toBe(orgB);
    expect(adminBRes.result?.invite.inviteId).not.toBe(
      concurrentSameId[0]!.result!.invite.inviteId,
    );

    // Mismatched orgId reuse rejects with invalid_input (even when adminA owns orgC)
    const orgC = "org_smtp_c_11223344";
    await seedOrgWithQueues({ orgId: orgC, adminUid: adminA.uid, queueIds: ["que_c_1"] });
    const mismatchRes = await callFunction(
      "createStaffInvite",
      { requestId: reqOk, orgId: orgC, assignedQueueIds: ["que_c_1"] },
      adminA.idToken,
    );
    expect(mismatchRes.error?.details?.errorCode).toBe("invalid_input");

    // 3. Overlapping delivery in progress (slow-staff@dawr.test)
    smtpServer.clear();
    const reqSlow = "550e8400-e29b-41d4-a716-446655440203";
    const slowInitialPromise = callFunction<{
      invite: { inviteId: string };
      emailSent: boolean;
    }>(
      "createStaffInvite",
      {
        requestId: reqSlow,
        orgId: orgA,
        assignedQueueIds: [qA],
        email: "slow-staff@dawr.test",
      },
      adminA.idToken,
    );
    await new Promise((r) => setTimeout(r, 350));
    const overlappingRetry = await callFunction<{
      invite: { inviteId: string };
      emailSent: boolean;
    }>(
      "createStaffInvite",
      {
        requestId: reqSlow,
        orgId: orgA,
        assignedQueueIds: [qA],
        email: "slow-staff@dawr.test",
      },
      adminA.idToken,
    );
    const slowInitial = await slowInitialPromise;
    expect(slowInitial.ok).toBe(true);
    expect(slowInitial.result?.emailSent).toBe(true);
    expect(overlappingRetry.ok).toBe(true);
    expect(overlappingRetry.result?.invite.inviteId).toBe(slowInitial.result?.invite.inviteId);
    expect(overlappingRetry.result?.emailSent).toBe(false);
    expect(smtpServer.messages).toHaveLength(1);

    // 4. SMTP 550 failure preserves invite with emailSent=false
    smtpServer.clear();
    const reqFail = "550e8400-e29b-41d4-a716-446655440204";
    const failRes = await callFunction<{
      invite: { inviteCode: string };
      emailSent: boolean;
    }>(
      "createStaffInvite",
      {
        requestId: reqFail,
        orgId: orgA,
        assignedQueueIds: [qA],
        email: "fail-staff@dawr.test",
      },
      adminA.idToken,
    );
    expect(failRes.ok).toBe(true);
    expect(failRes.result?.emailSent).toBe(false);
    expect(failRes.result?.invite.inviteCode).toMatch(/^[A-HJ-NP-Z2-9]{8}$/);
    expect((await db.doc(getIdempotencyDocPath(adminA.uid, reqFail)).get()).data()?.["emailDeliveryStatus"]).toBe("failed");

    const failReplay = await callFunction(
      "createStaffInvite",
      {
        requestId: reqFail,
        orgId: orgA,
        assignedQueueIds: [qA],
        email: "fail-staff@dawr.test",
      },
      adminA.idToken,
    );
    expect(failReplay.result).toEqual(failRes.result);
    expect(smtpServer.messages).toHaveLength(1);

    // 5. 10s SMTP timeout preserves invite with emailSent=false and records timed_out
    smtpServer.clear();
    const reqTimeout = "550e8400-e29b-41d4-a716-446655440205";
    const timeoutRes = await callFunction<{
      invite: { inviteCode: string };
      emailSent: boolean;
    }>(
      "createStaffInvite",
      {
        requestId: reqTimeout,
        orgId: orgA,
        assignedQueueIds: [qA],
        email: "timeout-staff@dawr.test",
      },
      adminA.idToken,
    );
    expect(timeoutRes.ok).toBe(true);
    expect(timeoutRes.result?.emailSent).toBe(false);
    expect((await db.doc(getIdempotencyDocPath(adminA.uid, reqTimeout)).get()).data()?.["emailDeliveryStatus"]).toBe("timed_out");

    // 6. Interruption between EXT-03 and DB-15 recording (pending state stays emailSent=false on replay)
    smtpServer.clear();
    const reqInterrupted = "550e8400-e29b-41d4-a716-446655440206";
    const nowTs = Timestamp.now();
    await db.doc(getIdempotencyDocPath(adminA.uid, reqInterrupted)).set({
      uid: adminA.uid,
      requestId: reqInterrupted,
      operation: "createStaffInvite",
      emailDeliveryStatus: "pending",
      responseSnapshot: {
        invite: {
          inviteId: "inv_interrupted_1",
          orgId: orgA,
          inviteCode: "INT23456",
          email: "ok-interrupted@dawr.test",
          assignedQueueIds: [qA],
          status: "pending",
          expiresAt: "2026-12-26T00:00:00Z",
          createdAt: "2026-12-19T00:00:00Z",
        },
        emailSent: false,
      },
      createdAt: nowTs,
      updatedAt: null,
      expiresAt: Timestamp.fromMillis(nowTs.toMillis() + IDEMPOTENCY_TTL_MS),
    });
    const interruptedReplay = await callFunction<{
      invite: { inviteId: string };
      emailSent: boolean;
    }>(
      "createStaffInvite",
      {
        requestId: reqInterrupted,
        orgId: orgA,
        assignedQueueIds: [qA],
        email: "ok-interrupted@dawr.test",
      },
      adminA.idToken,
    );
    expect(interruptedReplay.ok).toBe(true);
    expect(interruptedReplay.result?.emailSent).toBe(false);
    expect(smtpServer.messages).toHaveLength(0);

    // 7. Daily 10/24h Org email cap race + 24h window reset boundary
    smtpServer.clear();
    const nowMs = Date.now();
    await db.doc(getRateLimitDocPath(orgB, "inviteEmail")).set({
      scopeId: orgB,
      action: "inviteEmail",
      windowStart: Timestamp.fromMillis(nowMs - 1000),
      count: 9,
      updatedAt: Timestamp.fromMillis(nowMs - 1000),
    });
    const [capWinnerOrLoser1, capWinnerOrLoser2] = await Promise.all([
      callFunction<{ emailSent: boolean }>(
        "createStaffInvite",
        {
          requestId: "550e8400-e29b-41d4-a716-446655440207",
          orgId: orgB,
          assignedQueueIds: [qB],
          email: "ok-cap1@dawr.test",
        },
        adminB.idToken,
      ),
      callFunction<{ emailSent: boolean }>(
        "createStaffInvite",
        {
          requestId: "550e8400-e29b-41d4-a716-446655440208",
          orgId: orgB,
          assignedQueueIds: [qB],
          email: "ok-cap2@dawr.test",
        },
        adminB.idToken,
      ),
    ]);
    expect(capWinnerOrLoser1.ok && capWinnerOrLoser2.ok).toBe(true);
    expect(
      [capWinnerOrLoser1.result?.emailSent, capWinnerOrLoser2.result?.emailSent].sort(),
    ).toEqual([false, true]);
    expect(smtpServer.messages).toHaveLength(1);
    expect((await db.doc(getRateLimitDocPath(orgB, "inviteEmail")).get()).data()?.["count"]).toBe(10);

    // Seed expired 24h window -> resets cleanly to count=1 and sends
    smtpServer.clear();
    await db.doc(getRateLimitDocPath(orgB, "inviteEmail")).set({
      scopeId: orgB,
      action: "inviteEmail",
      windowStart: Timestamp.fromMillis(Date.now() - DAY_MS - 2000),
      count: 10,
      updatedAt: Timestamp.fromMillis(Date.now() - DAY_MS - 2000),
    });
    const resetRes = await callFunction<{ emailSent: boolean }>(
      "createStaffInvite",
      {
        requestId: "550e8400-e29b-41d4-a716-446655440209",
        orgId: orgB,
        assignedQueueIds: [qB],
        email: "ok-reset@dawr.test",
      },
      adminB.idToken,
    );
    expect(resetRes.ok).toBe(true);
    expect(resetRes.result?.emailSent).toBe(true);
    expect((await db.doc(getRateLimitDocPath(orgB, "inviteEmail")).get()).data()?.["count"]).toBe(1);

    // 8. Live Admin check enforced on replay after Org soft-delete
    await db.doc(`organizations/${orgA}`).update({ deletedAt: Timestamp.now() });
    const deletedOrgReplay = await callFunction(
      "createStaffInvite",
      {
        requestId: reqOk,
        orgId: orgA,
        assignedQueueIds: [qA],
        email: "ok-staff@dawr.test",
      },
      adminA.idToken,
    );
    expect(deletedOrgReplay.error?.details?.errorCode).toBe("forbidden_org_access");
  });

  it("races final Staff slot, two redeemers, revoke vs redeem, API-04 vs API-09 competing write, and verifies 7d expiry & rate limit", async () => {
    const admin = await createSignedInUser({ role: "service_provider" });
    const staffA = await createSignedInUser({
      role: "service_provider",
      displayName: "Staff Alpha",
      seedFirestoreUser: true,
    });
    const staffB = await createSignedInUser({
      role: "service_provider",
      displayName: "Staff Beta",
      seedFirestoreUser: true,
    });
    const staffC = await createSignedInUser({
      role: "service_provider",
      displayName: "Staff Gamma",
      seedFirestoreUser: true,
    });

    const orgId = "org_race_1122334455";
    const queueId = "que_race_1122334455";
    await seedOrgWithQueues({
      orgId,
      adminUid: admin.uid,
      queueIds: [queueId],
      staffCount: 9,
    });

    // 1. Race the 10th Staff slot with two distinct requestIds
    const [slot1, slot2] = await Promise.all([
      callFunction<{ invite: { inviteId: string; inviteCode: string } }>(
        "createStaffInvite",
        {
          requestId: "550e8400-e29b-41d4-a716-446655440301",
          orgId,
          assignedQueueIds: [queueId],
          email: "ok-slot1@dawr.test",
        },
        admin.idToken,
      ),
      callFunction<{ invite: { inviteId: string; inviteCode: string } }>(
        "createStaffInvite",
        {
          requestId: "550e8400-e29b-41d4-a716-446655440302",
          orgId,
          assignedQueueIds: [queueId],
          email: "ok-slot2@dawr.test",
        },
        admin.idToken,
      ),
    ]);

    const slotSuccesses = [slot1, slot2].filter((r) => r.ok);
    const slotFailures = [slot1, slot2].filter((r) => !r.ok);
    expect(slotSuccesses).toHaveLength(1);
    expect(slotFailures).toHaveLength(1);
    expect(slotFailures[0]?.error?.details?.errorCode).toBe("staff_cap_reached");
    expect(smtpServer.messages).toHaveLength(1);

    const tenthInvite = slotSuccesses[0]!.result!.invite;

    // 2. Race two redeemers for the reserved 10th code (one wins, one gets invite_invalid_or_expired)
    // Note tenthInvite was addressed to ok-slot1@dawr.test / ok-slot2@dawr.test, different from staffA/staffB email.
    const [redeem1, redeem2] = await Promise.all([
      callFunction<{ organization: { staffCount: number }; assignedQueueIds: string[] }>(
        "redeemStaffInvite",
        { inviteCode: `  ${tenthInvite.inviteCode.toLowerCase()}  ` },
        staffA.idToken,
      ),
      callFunction<{ organization: { staffCount: number }; assignedQueueIds: string[] }>(
        "redeemStaffInvite",
        { inviteCode: tenthInvite.inviteCode },
        staffB.idToken,
      ),
    ]);
    const redeemWins = [redeem1, redeem2].filter((r) => r.ok);
    const redeemLosses = [redeem1, redeem2].filter((r) => !r.ok);
    expect(redeemWins).toHaveLength(1);
    expect(redeemLosses).toHaveLength(1);
    expect(redeemWins[0]?.result?.organization.staffCount).toBe(10);
    expect(redeemLosses[0]?.error?.details?.errorCode).toBe("invite_invalid_or_expired");
    expect((await db.doc(`organizations/${orgId}`).get()).data()?.["staffCount"]).toBe(10);

    const winningStaffUid = redeem1.ok ? staffA.uid : staffB.uid;
    expect((await db.doc(`inviteCodes/${tenthInvite.inviteCode}`).get()).exists).toBe(false);
    expect((await db.doc(`staffInvites/${tenthInvite.inviteId}`).get()).data()).toMatchObject({
      status: "redeemed",
      redeemedByUid: winningStaffUid,
    });
    expect((await db.doc(`staffMembers/${orgId}_${winningStaffUid}`).get()).data()).toMatchObject({
      orgId,
      uid: winningStaffUid,
      memberRole: "staff",
      assignedQueueIds: [queueId],
    });
    expect((await db.doc(`users/${winningStaffUid}`).get()).data()).toMatchObject({
      orgId,
      memberRole: "staff",
      assignedQueueIds: [queueId],
    });
    expect((await db.doc(`queues/${queueId}`).get()).data()?.["assignedStaffUids"]).toContain(
      winningStaffUid,
    );

    // 24h replay of API-07 still returns original invite even after redemption
    const replayAfterRedeem = await callFunction<{ invite: { inviteId: string } }>(
      "createStaffInvite",
      {
        requestId:
          slot1.ok
            ? "550e8400-e29b-41d4-a716-446655440301"
            : "550e8400-e29b-41d4-a716-446655440302",
        orgId,
        assignedQueueIds: [queueId],
        email: slot1.ok ? "ok-slot1@dawr.test" : "ok-slot2@dawr.test",
      },
      admin.idToken,
    );
    expect(replayAfterRedeem.ok).toBe(true);
    expect(replayAfterRedeem.result?.invite.inviteId).toBe(tenthInvite.inviteId);

    // 3. Repeated revocation idempotency + slot release, then race revoke vs redeem
    await db.doc(`organizations/${orgId}`).update({ staffCount: 8 });
    const revocableRes = await callFunction<{
      invite: { inviteId: string; inviteCode: string };
    }>(
      "createStaffInvite",
      {
        requestId: "550e8400-e29b-41d4-a716-446655440310",
        orgId,
        assignedQueueIds: [queueId],
      },
      admin.idToken,
    );
    const revocable = revocableRes.result!.invite;
    const revokeOnce = await callFunction<{ status: string }>(
      "revokeStaffInvite",
      { orgId, inviteId: revocable.inviteId },
      admin.idToken,
    );
    const revokeTwice = await callFunction<{ status: string }>(
      "revokeStaffInvite",
      { orgId, inviteId: revocable.inviteId },
      admin.idToken,
    );
    expect(revokeOnce.result?.status).toBe("revoked");
    expect(revokeTwice.result?.status).toBe("revoked");
    expect((await db.doc(`inviteCodes/${revocable.inviteCode}`).get()).exists).toBe(false);
    expect((await db.doc(`organizations/${orgId}`).get()).data()?.["staffCount"]).toBe(8);
    expect(
      (await callFunction("redeemStaffInvite", { inviteCode: revocable.inviteCode }, staffC.idToken))
        .error?.details?.errorCode,
    ).toBe("invite_invalid_or_expired");

    // 24h replay of API-07 after API-08 revoke returns original invite snapshot without creating a slot
    const replayAfterRevoke = await callFunction<{
      invite: { inviteId: string; inviteCode: string };
      emailSent: boolean;
    }>(
      "createStaffInvite",
      {
        requestId: "550e8400-e29b-41d4-a716-446655440310",
        orgId,
        assignedQueueIds: [queueId],
      },
      admin.idToken,
    );
    expect(replayAfterRevoke.ok).toBe(true);
    expect(replayAfterRevoke.result?.invite.inviteId).toBe(revocable.inviteId);
    expect(replayAfterRevoke.result?.emailSent).toBe(false);
    expect((await db.doc(`staffInvites/${revocable.inviteId}`).get()).data()?.["status"]).toBe(
      "revoked",
    );

    await db.doc(`organizations/${orgId}`).update({ staffCount: 5 });
    const raceInviteRes = await callFunction<{
      invite: { inviteId: string; inviteCode: string };
    }>(
      "createStaffInvite",
      {
        requestId: "550e8400-e29b-41d4-a716-446655440303",
        orgId,
        assignedQueueIds: [queueId],
      },
      admin.idToken,
    );
    const raceInvite = raceInviteRes.result!.invite;

    const [revokeAttempt, redeemAttempt] = await Promise.all([
      callFunction(
        "revokeStaffInvite",
        { orgId, inviteId: raceInvite.inviteId },
        admin.idToken,
      ),
      callFunction(
        "redeemStaffInvite",
        { inviteCode: raceInvite.inviteCode },
        staffC.idToken,
      ),
    ]);
    expect(revokeAttempt.ok !== redeemAttempt.ok).toBe(true);
    if (revokeAttempt.ok) {
      expect(redeemAttempt.error?.details?.errorCode).toBe("invite_invalid_or_expired");
      expect((await db.doc(`organizations/${orgId}`).get()).data()?.["staffCount"]).toBe(5);
    } else {
      expect(revokeAttempt.error?.details?.errorCode).toBe("invite_invalid_or_expired");
      expect((await db.doc(`organizations/${orgId}`).get()).data()?.["staffCount"]).toBe(6);
    }

    // 4. API-04 vs API-09 competing account write race (single Organization wins)
    const racer = await createSignedInUser({
      role: "service_provider",
      displayName: "Dual Race User",
      seedFirestoreUser: true,
    });
    const dualInviteRes = await callFunction<{
      invite: { inviteId: string; inviteCode: string };
    }>(
      "createStaffInvite",
      {
        requestId: "550e8400-e29b-41d4-a716-446655440304",
        orgId,
        assignedQueueIds: [queueId],
      },
      admin.idToken,
    );
    const dualCode = dualInviteRes.result!.invite.inviteCode;

    // Competing transaction mimicking API-04 createOrganization locking users/{uid}
    const competingOrgId = "org_competing_api04_1";
    const [api09Race, api04Race] = await Promise.allSettled([
      callFunction(
        "redeemStaffInvite",
        { inviteCode: dualCode },
        racer.idToken,
      ),
      db.runTransaction(async (tx) => {
        const userRef = db.doc(`users/${racer.uid}`);
        const userSnap = await tx.get(userRef);
        if (userSnap.data()?.["orgId"] !== null) {
          throw new Error("already_in_organization");
        }
        tx.set(db.doc(`organizations/${competingOrgId}`), {
          orgId: competingOrgId,
          adminUid: racer.uid,
          nameAr: "منافس",
          nameEn: "Competing Org",
          category: "clinic",
          activeQueueCount: 0,
          staffCount: 0,
          activePrefixes: {},
          deletedAt: null,
          purgeChildrenAt: null,
          createdAt: Timestamp.now(),
          updatedAt: Timestamp.now(),
        });
        tx.update(userRef, {
          orgId: competingOrgId,
          memberRole: "admin",
          assignedQueueIds: [],
          updatedAt: Timestamp.now(),
        });
      }),
    ]);

    const finalRacerOrg = (await db.doc(`users/${racer.uid}`).get()).data()?.["orgId"];
    const api09Won =
      api09Race.status === "fulfilled" && api09Race.value.ok === true;
    const api04Won = api04Race.status === "fulfilled";
    expect(api09Won !== api04Won).toBe(true);
    if (api09Won) {
      expect(finalRacerOrg).toBe(orgId);
      expect(api04Race.status).toBe("rejected");
    } else {
      expect(finalRacerOrg).toBe(competingOrgId);
      expect(api09Race.status === "fulfilled" && api09Race.value.error?.details?.errorCode).toBe(
        "already_in_organization",
      );
    }

    // 5. Seven-day expiry enforcement & 5/60s API-09 rate limit with retryAfterSeconds
    const bruteUser = await createSignedInUser({
      role: "service_provider",
      seedFirestoreUser: true,
    });
    const expInviteRes = await callFunction<{
      invite: { inviteId: string; inviteCode: string };
    }>(
      "createStaffInvite",
      {
        requestId: "550e8400-e29b-41d4-a716-446655440305",
        orgId,
        assignedQueueIds: [queueId],
      },
      admin.idToken,
    );
    const expInvite = expInviteRes.result!.invite;
    await db.doc(`staffInvites/${expInvite.inviteId}`).update({
      expiresAt: Timestamp.fromMillis(Date.now() - 1000),
    });

    const expiredAttempt = await callFunction(
      "redeemStaffInvite",
      { inviteCode: expInvite.inviteCode },
      bruteUser.idToken,
    );
    expect(expiredAttempt.error?.details?.errorCode).toBe("invite_invalid_or_expired");

    for (let i = 0; i < 4; i++) {
      const miss = await callFunction(
        "redeemStaffInvite",
        { inviteCode: "WXYZ2345" },
        bruteUser.idToken,
      );
      expect(miss.error?.details?.errorCode).toBe("invite_invalid_or_expired");
    }
    const rateLimited = await callFunction(
      "redeemStaffInvite",
      { inviteCode: "WXYZ2345" },
      bruteUser.idToken,
    );
    expect(rateLimited.ok).toBe(false);
    expect(rateLimited.error?.details?.errorCode).toBe("rate_limited");
    expect(
      Number(rateLimited.error?.details?.params?.["retryAfterSeconds"]),
    ).toBeGreaterThan(0);
  });

  it("enforces immediate Firestore read and command denial using the same Staff token after API-10 reassignment and removal", async () => {
    const admin = await createSignedInUser({ role: "service_provider" });
    const staff = await createSignedInUser({
      role: "service_provider",
      displayName: "Same Token Staff",
      seedFirestoreUser: true,
    });

    const orgId = "org_revoke_tok_1122";
    const q1 = "que_revoke_tok_1";
    const q2 = "que_revoke_tok_2";
    await seedOrgWithQueues({
      orgId,
      adminUid: admin.uid,
      queueIds: [q1, q2],
    });

    const inviteRes = await callFunction<{
      invite: { inviteCode: string };
    }>(
      "createStaffInvite",
      {
        requestId: "550e8400-e29b-41d4-a716-446655440401",
        orgId,
        assignedQueueIds: [q1, q2],
      },
      admin.idToken,
    );
    expect(inviteRes.ok).toBe(true);

    const redeemRes = await callFunction(
      "redeemStaffInvite",
      { inviteCode: inviteRes.result!.invite.inviteCode },
      staff.idToken,
    );
    expect(redeemRes.ok).toBe(true);

    const staffRulesDb = testEnv
      .authenticatedContext(staff.uid, { role: "service_provider" })
      .firestore();

    // Staff can read Org and both assigned Queues immediately
    await assertSucceeds(staffRulesDb.doc(`organizations/${orgId}`).get());
    await assertSucceeds(staffRulesDb.doc(`queues/${q1}`).get());
    await assertSucceeds(staffRulesDb.doc(`queues/${q2}`).get());

    // Admin reassigns Staff to [q2] only
    const reassignRes = await callFunction<{
      staffMember: { assignedQueueIds: string[] };
    }>(
      "manageStaffMember",
      {
        orgId,
        staffUid: staff.uid,
        action: "assignQueues",
        assignedQueueIds: [q2],
      },
      admin.idToken,
    );
    expect(reassignRes.ok).toBe(true);
    expect(reassignRes.result?.staffMember.assignedQueueIds).toEqual([q2]);

    // Same token is immediately denied on q1 while still allowed on q2
    await assertFails(staffRulesDb.doc(`queues/${q1}`).get());
    await assertSucceeds(staffRulesDb.doc(`queues/${q2}`).get());

    // Admin removes Staff completely
    const removeRes = await callFunction<{ staffUid: string; removed: boolean }>(
      "manageStaffMember",
      {
        orgId,
        staffUid: staff.uid,
        action: "remove",
      },
      admin.idToken,
    );
    expect(removeRes.ok).toBe(true);
    expect(removeRes.result).toEqual({ staffUid: staff.uid, removed: true });

    // Immediate read denial using the same Staff context
    await assertFails(staffRulesDb.doc(`organizations/${orgId}`).get());
    await assertFails(staffRulesDb.doc(`queues/${q1}`).get());
    await assertFails(staffRulesDb.doc(`queues/${q2}`).get());
    await assertFails(staffRulesDb.doc(`staffMembers/${orgId}_${staff.uid}`).get());

    // Immediate command denials using the exact same Staff ID token
    const deniedCmd = await callFunction(
      "createStaffInvite",
      {
        requestId: "550e8400-e29b-41d4-a716-446655440402",
        orgId,
        assignedQueueIds: [q2],
      },
      staff.idToken,
    );
    expect(deniedCmd.ok).toBe(false);
    expect(deniedCmd.error?.details?.errorCode).toBe("forbidden_org_access");

    const deniedManage = await callFunction(
      "manageStaffMember",
      {
        orgId,
        staffUid: "usr_other_staff",
        action: "remove",
      },
      staff.idToken,
    );
    expect(deniedManage.ok).toBe(false);
    expect(deniedManage.error?.details?.errorCode).toBe("forbidden_org_access");
  });
});
