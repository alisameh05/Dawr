import fs from "node:fs";
import path from "node:path";
import {
  initializeTestEnvironment,
  type RulesTestEnvironment,
} from "@firebase/rules-unit-testing";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import {
  assertAllClientWritesDenied,
  assertDefaultDenyWithoutExplicitGrants,
  assertServerOnlyCollectionsDenied,
  assertSpec121DenialSuite,
  assertUnauthenticatedReadsDenied,
  assertUnmatchedPathsDenied,
  createSevenActors,
  seedSyntheticFirestoreData,
  type ActorHandle,
} from "./firestore-denial-harness";
import { assertIsolatedEmulatorEnv, type IsolatedEmulatorEnv } from "./guard";

const RULES_PATH = path.resolve(__dirname, "../../../firebase/firestore.rules");
const PERMISSIVE_FIXTURE_PATH = path.resolve(
  __dirname,
  "../fixtures/rules/permissive-regression.rules",
);

describe("Firestore default-deny and zero-client-write Access Rules (SPEC-1.2.1)", () => {
  let emulatorEnv: IsolatedEmulatorEnv;
  let testEnv: RulesTestEnvironment;
  let actors: readonly ActorHandle[];
  let intendedRules: string;

  beforeAll(async () => {
    emulatorEnv = assertIsolatedEmulatorEnv();
    intendedRules = fs.readFileSync(RULES_PATH, "utf8");

    testEnv = await initializeTestEnvironment({
      projectId: emulatorEnv.projectId,
      firestore: {
        host: emulatorEnv.firestore.host,
        port: emulatorEnv.firestore.port,
        rules: intendedRules,
      },
    });

    await testEnv.clearFirestore();
    await seedSyntheticFirestoreData(testEnv);
    actors = createSevenActors(testEnv);
  });

  afterAll(async () => {
    if (testEnv) {
      await testEnv.clearFirestore().catch(() => undefined);
      await testEnv.cleanup().catch(() => undefined);
    }
  });

  it("denies create, update (on valid targets), and delete (on valid targets) for all seven actors across DB-01 through DB-15", async () => {
    await assertAllClientWritesDenied(actors);
  });

  it("rejects unauthenticated reads across DB-01 through DB-15 and denies unmatched paths across all actors", async () => {
    const unauthenticated = actors[0];
    expect(unauthenticated?.key).toBe("unauthenticated");
    if (!unauthenticated) {
      throw new Error("Missing unauthenticated actor.");
    }

    await assertUnauthenticatedReadsDenied(unauthenticated);
    await assertUnmatchedPathsDenied(actors);
  });

  it("denies all actors get and list on server-only collections (DB-02, DB-06, DB-08, DB-11, DB-14, DB-15), including own private tokens", async () => {
    await assertServerOnlyCollectionsDenied(actors);
  });

  it("enforces default denial across all paths without explicit grants", async () => {
    await assertDefaultDenyWithoutExplicitGrants(actors);
  });

  it("fails the denial suite on an unexpected grant in a disposable permissive rules fixture and passes again with the intended rules", async () => {
    const permissiveRules = fs.readFileSync(PERMISSIVE_FIXTURE_PATH, "utf8");
    const regressionProjectId = `${emulatorEnv.projectId}-regression`;

    const permissiveEnv = await initializeTestEnvironment({
      projectId: regressionProjectId,
      firestore: {
        host: emulatorEnv.firestore.host,
        port: emulatorEnv.firestore.port,
        rules: permissiveRules,
      },
    });

    try {
      await permissiveEnv.clearFirestore();
      await seedSyntheticFirestoreData(permissiveEnv);

      await expect(assertSpec121DenialSuite(permissiveEnv)).rejects.toThrow(
        /permission|PERMISSION_DENIED|Expected request to fail/i,
      );
    } finally {
      await permissiveEnv.clearFirestore().catch(() => undefined);
      await permissiveEnv.cleanup().catch(() => undefined);
    }

    // Intended rules on the primary demo-dawr project remain intact and pass.
    await assertSpec121DenialSuite(testEnv);
  });
});
