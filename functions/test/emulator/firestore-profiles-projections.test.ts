import fs from "node:fs";
import path from "node:path";
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
  type RulesTestEnvironment,
} from "@firebase/rules-unit-testing";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import {
  AUTHENTICATED_ACTOR_SPECS,
  ORG_A_ID,
  QUEUE_A_ID,
  QUEUE_B_ID,
  TICKET_A_ID,
  createSevenActors,
  seedSyntheticFirestoreData,
  type ActorHandle,
} from "./firestore-denial-harness";
import { assertIsolatedEmulatorEnv, type IsolatedEmulatorEnv } from "./guard";

const RULES_PATH = path.resolve(__dirname, "../../../firebase/firestore.rules");
const PRE_ROLE_UID = "usr_pre_role_identity";
const PRE_ROLE_NO_DOC_UID = "usr_pre_role_no_doc";

const ZERO_PII_PROJECTION_FIELDS = new Set([
  "queueId",
  "orgId",
  "orgNameAr",
  "orgNameEn",
  "queueNameAr",
  "queueNameEn",
  "status",
  "sessionId",
  "effectiveAvgServiceMinutes",
  "capacityCap",
  "countedSessionTickets",
  "waitingTicketIds",
  "nowServingNumber",
  "activeTicketStatus",
  "updatedAt",
]);

const FORBIDDEN_PII_FIELDS = [
  "email",
  "fcmToken",
  "displayName",
  "displayLabel",
  "customerUid",
  "phone",
  "fallbackCode",
  "inviteCode",
] as const;

describe("DB-01 profile and DB-09 public projection Access Rules (SPEC-1.2.3)", () => {
  let emulatorEnv: IsolatedEmulatorEnv;
  let testEnv: RulesTestEnvironment;
  let actors: readonly ActorHandle[];

  beforeAll(async () => {
    emulatorEnv = assertIsolatedEmulatorEnv();
    const rules = fs.readFileSync(RULES_PATH, "utf8");

    testEnv = await initializeTestEnvironment({
      projectId: emulatorEnv.projectId,
      firestore: {
        host: emulatorEnv.firestore.host,
        port: emulatorEnv.firestore.port,
        rules,
      },
    });

    await testEnv.clearFirestore();
    await seedSyntheticFirestoreData(testEnv);

    // Seed a pre-role authenticated user (no `role` custom claim yet, prior to API-01)
    // and its server-only userPrivate record to verify identity-only rules vs private isolation.
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      const now = new Date("2026-12-18T09:00:00Z");
      await db.doc(`users/${PRE_ROLE_UID}`).set({
        uid: PRE_ROLE_UID,
        role: "customer",
        displayName: "Synthetic Pre-Role User",
        language: "ar",
        orgId: null,
        memberRole: null,
        assignedQueueIds: [],
        hasFcmToken: true,
        lastJoinAt: null,
        createdAt: now,
        updatedAt: now,
      });
      await db.doc(`userPrivate/${PRE_ROLE_UID}`).set({
        uid: PRE_ROLE_UID,
        fcmToken: `synthetic_fcm_token_${PRE_ROLE_UID}`,
        updatedAt: now,
      });
    });

    actors = createSevenActors(testEnv);
  });

  afterAll(async () => {
    if (testEnv) {
      await testEnv.clearFirestore().catch(() => undefined);
      await testEnv.cleanup().catch(() => undefined);
    }
  });

  it("allows DB-01 self-get for authenticated identities without a role prerequisite and denies other profiles, unauthenticated reads, and all list queries (API-22, SC-05, SC-06)", async () => {
    const unauthenticated = actors[0];
    expect(unauthenticated?.key).toBe("unauthenticated");
    if (!unauthenticated) {
      throw new Error("Missing unauthenticated actor.");
    }

    const unauthDb = unauthenticated.context.firestore();
    for (const target of AUTHENTICATED_ACTOR_SPECS) {
      await assertFails(unauthDb.doc(`users/${target.uid}`).get());
    }
    await assertFails(unauthDb.collection("users").get());
    await assertFails(unauthDb.collection("users").limit(1).get());

    const preRoleIdentity = {
      label: "Pre-role authenticated identity",
      uid: PRE_ROLE_UID,
      context: testEnv.authenticatedContext(PRE_ROLE_UID),
    };

    const identityCallers = [
      ...actors.flatMap((actor) =>
        actor.uid === null
          ? []
          : [{ label: actor.label, uid: actor.uid, context: actor.context }],
      ),
      preRoleIdentity,
    ];

    for (const caller of identityCallers) {
      const db = caller.context.firestore();

      // Own profile self-get succeeds without any role claim prerequisite.
      const selfSnap = await assertSucceeds(db.doc(`users/${caller.uid}`).get());
      expect(selfSnap.exists).toBe(true);
      expect(selfSnap.data()?.["uid"]).toBe(caller.uid);
      expect(selfSnap.data()?.["email"]).toBeUndefined();
      expect(selfSnap.data()?.["fcmToken"]).toBeUndefined();

      // Other users' profiles are denied.
      const otherUids = [
        ...AUTHENTICATED_ACTOR_SPECS.map((spec) => spec.uid),
        PRE_ROLE_UID,
      ].filter((uid) => uid !== caller.uid);

      await Promise.all(
        otherUids.map((otherUid) => assertFails(db.doc(`users/${otherUid}`).get())),
      );

      // All list queries (unfiltered and filtered, even filtering to own uid) are denied.
      await assertFails(db.collection("users").get());
      await assertFails(db.collection("users").limit(1).get());
      await assertFails(db.collection("users").where("uid", "==", caller.uid).get());
      await assertFails(db.collection("users").where("orgId", "==", ORG_A_ID).get());
      await assertFails(db.collection("users").where("role", "==", "customer").get());

      // Private account token storage (DB-02) stays inaccessible even for self.
      await assertFails(db.doc(`userPrivate/${caller.uid}`).get());
      await assertFails(db.collection("userPrivate").get());
    }

    // Authenticated identity with no role claim and no existing profile doc receives
    // clean non-existence on self-get while still denied on other docs and lists.
    const noDocDb = testEnv.authenticatedContext(PRE_ROLE_NO_DOC_UID).firestore();
    const missingSelfSnap = await assertSucceeds(
      noDocDb.doc(`users/${PRE_ROLE_NO_DOC_UID}`).get(),
    );
    expect(missingSelfSnap.exists).toBe(false);
    await assertFails(noDocDb.doc(`users/${PRE_ROLE_UID}`).get());
    await assertFails(noDocDb.collection("users").get());
  });

  it("allows authenticated get on known zero-PII DB-09 projections without extra lookups and rejects anonymous reads, private account access, and all list enumeration including filtered queries (API-24, SC-05, SC-06)", async () => {
    const unauthenticated = actors[0];
    expect(unauthenticated?.key).toBe("unauthenticated");
    if (!unauthenticated) {
      throw new Error("Missing unauthenticated actor.");
    }

    const unauthDb = unauthenticated.context.firestore();
    await assertFails(unauthDb.doc(`publicQueueProjections/${QUEUE_A_ID}`).get());
    await assertFails(unauthDb.doc(`publicQueueProjections/${QUEUE_B_ID}`).get());
    await assertFails(unauthDb.collection("publicQueueProjections").get());
    await assertFails(
      unauthDb
        .collection("publicQueueProjections")
        .where("orgId", "==", ORG_A_ID)
        .get(),
    );

    const identityCallers = [
      ...actors.flatMap((actor) =>
        actor.uid === null
          ? []
          : [{ label: actor.label, uid: actor.uid, context: actor.context }],
      ),
      {
        label: "Pre-role authenticated identity",
        uid: PRE_ROLE_UID,
        context: testEnv.authenticatedContext(PRE_ROLE_UID),
      },
      // Has no role claim AND no users/organizations/staffMembers document, proving
      // DB-09 get requires zero extra document lookups.
      {
        label: "Pre-role identity without profile doc",
        uid: PRE_ROLE_NO_DOC_UID,
        context: testEnv.authenticatedContext(PRE_ROLE_NO_DOC_UID),
      },
    ];

    for (const caller of identityCallers) {
      const db = caller.context.firestore();

      const projASnap = await assertSucceeds(
        db.doc(`publicQueueProjections/${QUEUE_A_ID}`).get(),
      );
      expect(projASnap.exists).toBe(true);
      const projAData = projASnap.data() ?? {};
      expect(projAData["queueId"]).toBe(QUEUE_A_ID);
      expect(projAData["orgId"]).toBe(ORG_A_ID);
      expect(projAData["waitingTicketIds"]).toEqual([TICKET_A_ID]);

      // Verify fixture is strictly zero-PII and omits private account or secret code fields.
      for (const field of Object.keys(projAData)) {
        expect(ZERO_PII_PROJECTION_FIELDS.has(field)).toBe(true);
      }
      for (const piiField of FORBIDDEN_PII_FIELDS) {
        expect(projAData[piiField]).toBeUndefined();
      }

      // Cross-org known queueId get is allowed without extra lookups.
      const projBSnap = await assertSucceeds(
        db.doc(`publicQueueProjections/${QUEUE_B_ID}`).get(),
      );
      expect(projBSnap.exists).toBe(true);
      expect(projBSnap.data()?.["queueId"]).toBe(QUEUE_B_ID);

      // Unknown queueId returns clean non-existence for authenticated callers.
      const missingSnap = await assertSucceeds(
        db.doc("publicQueueProjections/que_unknown_0000").get(),
      );
      expect(missingSnap.exists).toBe(false);

      // Reject enumeration via unfiltered and filtered list queries.
      await assertFails(db.collection("publicQueueProjections").get());
      await assertFails(db.collection("publicQueueProjections").limit(1).get());
      await assertFails(
        db.collection("publicQueueProjections").where("orgId", "==", ORG_A_ID).get(),
      );
      await assertFails(
        db.collection("publicQueueProjections").where("status", "==", "open").get(),
      );
      await assertFails(
        db
          .collection("publicQueueProjections")
          .where("queueId", "==", QUEUE_A_ID)
          .get(),
      );

      // Private account data (DB-02) stays inaccessible alongside DB-09 access.
      await assertFails(db.doc(`userPrivate/${caller.uid}`).get());
      await assertFails(db.doc(`userPrivate/${PRE_ROLE_UID}`).get());
    }
  });
});
