import fs from "node:fs";
import path from "node:path";
import {
  assertFails,
  initializeTestEnvironment,
  type RulesTestEnvironment,
} from "@firebase/rules-unit-testing";
import { deleteApp, initializeApp, type App } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { getFirestore, Timestamp } from "firebase-admin/firestore";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { assertIsolatedEmulatorEnv, type IsolatedEmulatorEnv } from "./guard";

const RULES_PATH = path.resolve(__dirname, "../../../firebase/firestore.rules");
const SYNTHETIC_EMAIL = "scaffold-smoke@dawr.test";
const SYNTHETIC_PASSWORD = "SmokeTestPassword123!";
const DISPOSABLE_DOC_PATH = "scaffoldSmoke/probe";

function splitHostPort(hostPort: string): { host: string; port: number } {
  const idx = hostPort.lastIndexOf(":");
  return {
    host: hostPort.slice(0, idx),
    port: Number(hostPort.slice(idx + 1)),
  };
}

describe("Isolated Firebase Emulators round trip (Auth, Firestore, Functions)", () => {
  let emulatorEnv: IsolatedEmulatorEnv;
  let adminApp: App;
  let testEnv: RulesTestEnvironment;
  let syntheticUid: string | null = null;

  beforeAll(async () => {
    emulatorEnv = assertIsolatedEmulatorEnv();

    adminApp = initializeApp(
      { projectId: emulatorEnv.projectId },
      `smoke-admin-${Date.now()}`,
    );

    const firestoreAddr = splitHostPort(emulatorEnv.firestoreHost);
    testEnv = await initializeTestEnvironment({
      projectId: emulatorEnv.projectId,
      firestore: {
        host: firestoreAddr.host,
        port: firestoreAddr.port,
        rules: fs.readFileSync(RULES_PATH, "utf8"),
      },
    });
  });

  afterAll(async () => {
    if (adminApp) {
      const db = getFirestore(adminApp);
      await db.doc(DISPOSABLE_DOC_PATH).delete().catch(() => undefined);
      if (syntheticUid) {
        await getAuth(adminApp).deleteUser(syntheticUid).catch(() => undefined);
      }
      await deleteApp(adminApp).catch(() => undefined);
    }
    if (testEnv) {
      await testEnv.cleanup();
    }
  });

  it("starts from clean state, enforces closed Firestore rules, exercises synthetic Auth, privileged Firestore round trip, and local Functions invocation", async () => {
    const auth = getAuth(adminApp);
    const adminDb = getFirestore(adminApp);

    // 1. Clean initial state verification (no leftover synthetic user or disposable doc).
    await expect(auth.getUserByEmail(SYNTHETIC_EMAIL)).rejects.toThrow();
    const initialSnap = await adminDb.doc(DISPOSABLE_DOC_PATH).get();
    expect(initialSnap.exists).toBe(false);

    // 2. Closed-by-default Firestore rules deny unauthenticated and authenticated client reads/writes.
    const unauthDb = testEnv.unauthenticatedContext().firestore();
    await assertFails(unauthDb.doc(DISPOSABLE_DOC_PATH).get());
    await assertFails(unauthDb.doc(DISPOSABLE_DOC_PATH).set({ blocked: true }));

    // 3. Synthetic Auth identity creation + Auth Emulator sign-in for ID token.
    const createdUser = await auth.createUser({
      email: SYNTHETIC_EMAIL,
      password: SYNTHETIC_PASSWORD,
      displayName: "Synthetic Smoke User",
    });
    syntheticUid = createdUser.uid;

    const authedClientDb = testEnv.authenticatedContext(createdUser.uid).firestore();
    await assertFails(authedClientDb.doc(DISPOSABLE_DOC_PATH).get());
    await assertFails(authedClientDb.doc(DISPOSABLE_DOC_PATH).set({ blocked: true }));

    const signInResponse = await fetch(
      `http://${emulatorEnv.authHost}/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=fake-emulator-key`,
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email: SYNTHETIC_EMAIL,
          password: SYNTHETIC_PASSWORD,
          returnSecureToken: true,
        }),
      },
    );
    expect(signInResponse.status).toBe(200);
    const signInPayload = (await signInResponse.json()) as {
      idToken: string;
      localId: string;
    };
    expect(signInPayload.localId).toBe(createdUser.uid);
    expect(signInPayload.idToken.length).toBeGreaterThan(20);

    // 4. Disposable Firestore write/read via privileged local test setup (Admin SDK on emulator).
    const marker = `run-${Date.now()}`;
    await adminDb.doc(DISPOSABLE_DOC_PATH).set({
      marker,
      projectId: emulatorEnv.projectId,
      createdAt: Timestamp.now(),
    });
    const writtenSnap = await adminDb.doc(DISPOSABLE_DOC_PATH).get();
    expect(writtenSnap.exists).toBe(true);
    expect(writtenSnap.data()?.["marker"]).toBe(marker);
    expect(writtenSnap.data()?.["projectId"]).toBe("demo-dawr");
    await adminDb.doc(DISPOSABLE_DOC_PATH).delete();

    // 5. Successful local Functions invocation in europe-west3 with synthetic Auth ID token.
    const callableUrl = `http://${emulatorEnv.functionsHost}/${emulatorEnv.projectId}/europe-west3/health`;
    const fnResponse = await fetch(callableUrl, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${signInPayload.idToken}`,
      },
      body: JSON.stringify({ data: {} }),
    });
    expect(fnResponse.status).toBe(200);
    const fnBody = (await fnResponse.json()) as {
      result: {
        ok: boolean;
        region: string;
        timeZone: string;
        projectId: string | null;
        authenticated: boolean;
        uid: string | null;
      };
    };
    expect(fnBody.result).toEqual({
      ok: true,
      region: "europe-west3",
      timeZone: "Africa/Cairo",
      projectId: "demo-dawr",
      authenticated: true,
      uid: createdUser.uid,
    });

    // 6. Unauthenticated invocation confirms no privileged data exposure.
    const unauthFnResponse = await fetch(callableUrl, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ data: {} }),
    });
    expect(unauthFnResponse.status).toBe(200);
    const unauthFnBody = (await unauthFnResponse.json()) as {
      result: Record<string, unknown>;
    };
    expect(unauthFnBody.result).toEqual({
      ok: true,
      region: "europe-west3",
      timeZone: "Africa/Cairo",
      projectId: "demo-dawr",
      authenticated: false,
      uid: null,
    });
  });
});
