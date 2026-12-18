import {
  assertFails,
  type RulesTestContext,
  type RulesTestEnvironment,
} from "@firebase/rules-unit-testing";

export const COLLECTION_IDS = [
  "DB-01",
  "DB-02",
  "DB-03",
  "DB-04",
  "DB-05",
  "DB-06",
  "DB-07",
  "DB-08",
  "DB-09",
  "DB-10",
  "DB-11",
  "DB-12",
  "DB-13",
  "DB-14",
  "DB-15",
] as const;

export type CollectionId = (typeof COLLECTION_IDS)[number];

export const SERVER_ONLY_COLLECTIONS: readonly CollectionId[] = [
  "DB-02",
  "DB-06",
  "DB-08",
  "DB-11",
  "DB-14",
  "DB-15",
];

export const FUTURE_READ_GRANT_COLLECTIONS: readonly CollectionId[] = [
  "DB-01",
  "DB-03",
  "DB-04",
  "DB-05",
  "DB-07",
  "DB-09",
  "DB-10",
  "DB-12",
  "DB-13",
];

export const COLLECTION_NAMES: Record<CollectionId, string> = {
  "DB-01": "users",
  "DB-02": "userPrivate",
  "DB-03": "organizations",
  "DB-04": "staffMembers",
  "DB-05": "staffInvites",
  "DB-06": "inviteCodes",
  "DB-07": "queues",
  "DB-08": "queueCodes",
  "DB-09": "publicQueueProjections",
  "DB-10": "tickets",
  "DB-11": "rejoinCooldowns",
  "DB-12": "dailyQueueStats",
  "DB-13": "reviews",
  "DB-14": "rateLimits",
  "DB-15": "idempotencyKeys",
};

export interface ActorHandle {
  readonly key:
    | "unauthenticated"
    | "customerA"
    | "customerB"
    | "assignedStaff"
    | "unassignedStaff"
    | "adminA"
    | "adminB";
  readonly label: string;
  readonly uid: string | null;
  readonly context: RulesTestContext;
}

export interface SeededFixture {
  readonly orgAId: string;
  readonly orgBId: string;
  readonly queueAId: string;
  readonly queueBId: string;
  readonly sessionAId: string;
  readonly dateCairo: string;
  readonly fallbackCodeA: string;
  readonly inviteCodeA: string;
  readonly inviteAId: string;
  readonly ticketAId: string;
  readonly reviewAId: string;
  readonly requestId: string;
  readonly unmatchedTopPath: string;
  readonly unmatchedNestedPath: string;
  readonly docPaths: Record<CollectionId, string>;
}

const ORG_A_ID = "org_a_1122334455667788";
const ORG_B_ID = "org_b_1122334455667788";
const QUEUE_A_ID = "que_a_1122334455667788";
const QUEUE_B_ID = "que_b_1122334455667788";
const SESSION_A_ID = "ses_20261218_01";
const DATE_CAIRO = "2026-12-18";
const FALLBACK_CODE_A = "K7M4P9";
const INVITE_CODE_A = "W4K9R2NP";
const INVITE_A_ID = "inv_a_1122334455667788";
const TICKET_A_ID = "tkt_a_1122334455667788";
const REVIEW_A_ID = "rev_a_1122334455667788";
const REQUEST_ID = "550e8400-e29b-41d4-a716-446655440001";

const CUSTOMER_A_UID = "usr_customer_a";
const CUSTOMER_B_UID = "usr_customer_b";
const ASSIGNED_STAFF_UID = "usr_staff_assigned";
const UNASSIGNED_STAFF_UID = "usr_staff_unassigned";
const ADMIN_A_UID = "usr_admin_a";
const ADMIN_B_UID = "usr_admin_b";

const AUTHENTICATED_ACTORS = [
  { uid: CUSTOMER_A_UID, role: "customer", orgId: null, memberRole: null, queues: [] as string[] },
  { uid: CUSTOMER_B_UID, role: "customer", orgId: null, memberRole: null, queues: [] as string[] },
  {
    uid: ASSIGNED_STAFF_UID,
    role: "service_provider",
    orgId: ORG_A_ID,
    memberRole: "staff",
    queues: [QUEUE_A_ID],
  },
  {
    uid: UNASSIGNED_STAFF_UID,
    role: "service_provider",
    orgId: null,
    memberRole: null,
    queues: [] as string[],
  },
  {
    uid: ADMIN_A_UID,
    role: "service_provider",
    orgId: ORG_A_ID,
    memberRole: "admin",
    queues: [] as string[],
  },
  {
    uid: ADMIN_B_UID,
    role: "service_provider",
    orgId: ORG_B_ID,
    memberRole: "admin",
    queues: [] as string[],
  },
] as const;

export const SEEDED_FIXTURE: SeededFixture = {
  orgAId: ORG_A_ID,
  orgBId: ORG_B_ID,
  queueAId: QUEUE_A_ID,
  queueBId: QUEUE_B_ID,
  sessionAId: SESSION_A_ID,
  dateCairo: DATE_CAIRO,
  fallbackCodeA: FALLBACK_CODE_A,
  inviteCodeA: INVITE_CODE_A,
  inviteAId: INVITE_A_ID,
  ticketAId: TICKET_A_ID,
  reviewAId: REVIEW_A_ID,
  requestId: REQUEST_ID,
  unmatchedTopPath: "unmatchedDiagnostics/probe",
  unmatchedNestedPath: `users/${CUSTOMER_A_UID}/privateNotes/note1`,
  docPaths: {
    "DB-01": `users/${CUSTOMER_A_UID}`,
    "DB-02": `userPrivate/${CUSTOMER_A_UID}`,
    "DB-03": `organizations/${ORG_A_ID}`,
    "DB-04": `staffMembers/${ORG_A_ID}_${ASSIGNED_STAFF_UID}`,
    "DB-05": `staffInvites/${INVITE_A_ID}`,
    "DB-06": `inviteCodes/${INVITE_CODE_A}`,
    "DB-07": `queues/${QUEUE_A_ID}`,
    "DB-08": `queueCodes/${FALLBACK_CODE_A}`,
    "DB-09": `publicQueueProjections/${QUEUE_A_ID}`,
    "DB-10": `tickets/${TICKET_A_ID}`,
    "DB-11": `rejoinCooldowns/${CUSTOMER_A_UID}_${QUEUE_A_ID}`,
    "DB-12": `dailyQueueStats/${QUEUE_A_ID}_${DATE_CAIRO}`,
    "DB-13": `reviews/${REVIEW_A_ID}`,
    "DB-14": `rateLimits/${CUSTOMER_A_UID}_lookupQueue`,
    "DB-15": `idempotencyKeys/${CUSTOMER_A_UID}_${REQUEST_ID}`,
  },
};

export function createSevenActors(testEnv: RulesTestEnvironment): readonly ActorHandle[] {
  return [
    {
      key: "unauthenticated",
      label: "Unauthenticated caller",
      uid: null,
      context: testEnv.unauthenticatedContext(),
    },
    {
      key: "customerA",
      label: "Customer A",
      uid: CUSTOMER_A_UID,
      context: testEnv.authenticatedContext(CUSTOMER_A_UID, { role: "customer" }),
    },
    {
      key: "customerB",
      label: "Customer B",
      uid: CUSTOMER_B_UID,
      context: testEnv.authenticatedContext(CUSTOMER_B_UID, { role: "customer" }),
    },
    {
      key: "assignedStaff",
      label: "Assigned Staff",
      uid: ASSIGNED_STAFF_UID,
      context: testEnv.authenticatedContext(ASSIGNED_STAFF_UID, { role: "service_provider" }),
    },
    {
      key: "unassignedStaff",
      label: "Unassigned or removed Staff",
      uid: UNASSIGNED_STAFF_UID,
      context: testEnv.authenticatedContext(UNASSIGNED_STAFF_UID, { role: "service_provider" }),
    },
    {
      key: "adminA",
      label: "Admin A",
      uid: ADMIN_A_UID,
      context: testEnv.authenticatedContext(ADMIN_A_UID, { role: "service_provider" }),
    },
    {
      key: "adminB",
      label: "Admin B",
      uid: ADMIN_B_UID,
      context: testEnv.authenticatedContext(ADMIN_B_UID, { role: "service_provider" }),
    },
  ];
}

/**
 * Seeds synthetic documents across DB-01 through DB-15 and unmatched paths
 * strictly through privileged setup (`withSecurityRulesDisabled`).
 */
export async function seedSyntheticFirestoreData(
  testEnv: RulesTestEnvironment,
): Promise<void> {
  const now = new Date("2026-12-18T09:00:00Z");
  const tomorrowCairoMidnightUtc = new Date("2026-12-18T22:00:00Z");
  const thirtyDaysLater = new Date("2027-01-17T09:00:00Z");
  const oneYearLater = new Date("2027-12-18T22:00:00Z");
  const cooldownExpiry = new Date("2026-12-18T09:05:00Z");

  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();

    // DB-01, DB-02, DB-11, DB-14, DB-15 per authenticated actor so own-record
    // reads, updates, and deletes always target existing documents.
    for (const actor of AUTHENTICATED_ACTORS) {
      await db.doc(`users/${actor.uid}`).set({
        uid: actor.uid,
        role: actor.role,
        displayName: `Synthetic ${actor.uid}`,
        language: "en",
        orgId: actor.orgId,
        memberRole: actor.memberRole,
        assignedQueueIds: [...actor.queues],
        hasFcmToken: true,
        lastJoinAt: null,
        createdAt: now,
        updatedAt: now,
      });

      await db.doc(`userPrivate/${actor.uid}`).set({
        uid: actor.uid,
        fcmToken: `synthetic_fcm_token_${actor.uid}`,
        updatedAt: now,
      });

      await db.doc(`rejoinCooldowns/${actor.uid}_${QUEUE_A_ID}`).set({
        uid: actor.uid,
        queueId: QUEUE_A_ID,
        expiresAt: cooldownExpiry,
        createdAt: now,
      });

      await db.doc(`rateLimits/${actor.uid}_lookupQueue`).set({
        scopeId: actor.uid,
        action: "lookupQueue",
        windowStart: now,
        count: 1,
        updatedAt: now,
      });

      await db.doc(`idempotencyKeys/${actor.uid}_${REQUEST_ID}`).set({
        uid: actor.uid,
        requestId: REQUEST_ID,
        operation: "createQueue",
        responseSnapshot: { ok: true },
        expiresAt: thirtyDaysLater,
        createdAt: now,
      });
    }

    // DB-03: Organizations A and B
    await db.doc(`organizations/${ORG_A_ID}`).set({
      orgId: ORG_A_ID,
      nameAr: "عيادة النيل التجريبية",
      nameEn: "Nile Synthetic Clinic",
      category: "clinic",
      adminUid: ADMIN_A_UID,
      activeQueueCount: 1,
      staffCount: 1,
      activePrefixes: { A: QUEUE_A_ID },
      deletedAt: null,
      purgeChildrenAt: null,
      createdAt: now,
      updatedAt: now,
    });

    await db.doc(`organizations/${ORG_B_ID}`).set({
      orgId: ORG_B_ID,
      nameAr: "مركز القاهرة التجريبي",
      nameEn: "Cairo Synthetic Center",
      category: "service_center",
      adminUid: ADMIN_B_UID,
      activeQueueCount: 1,
      staffCount: 0,
      activePrefixes: { B: QUEUE_B_ID },
      deletedAt: null,
      purgeChildrenAt: null,
      createdAt: now,
      updatedAt: now,
    });

    // DB-04: Active Staff membership for Assigned Staff in Org A
    await db.doc(`staffMembers/${ORG_A_ID}_${ASSIGNED_STAFF_UID}`).set({
      orgId: ORG_A_ID,
      uid: ASSIGNED_STAFF_UID,
      displayName: "Synthetic Assigned Staff",
      memberRole: "staff",
      assignedQueueIds: [QUEUE_A_ID],
      joinedAt: now,
      updatedAt: now,
    });

    // DB-05 & DB-06: Staff invite and invite code lookup
    await db.doc(`staffInvites/${INVITE_A_ID}`).set({
      inviteId: INVITE_A_ID,
      orgId: ORG_A_ID,
      inviteCode: INVITE_CODE_A,
      email: "synthetic-staff@dawr.test",
      assignedQueueIds: [QUEUE_A_ID],
      status: "pending",
      expiresAt: thirtyDaysLater,
      redeemedByUid: null,
      purgeAt: thirtyDaysLater,
      createdAt: now,
      updatedAt: now,
    });

    await db.doc(`inviteCodes/${INVITE_CODE_A}`).set({
      inviteCode: INVITE_CODE_A,
      inviteId: INVITE_A_ID,
      orgId: ORG_A_ID,
      createdAt: now,
    });

    // DB-07, DB-08, DB-09: Queues, queueCodes, publicQueueProjections
    await db.doc(`queues/${QUEUE_A_ID}`).set({
      queueId: QUEUE_A_ID,
      orgId: ORG_A_ID,
      nameAr: "شباك الاستقبال",
      nameEn: "Reception Window",
      prefix: "A",
      fallbackCode: FALLBACK_CODE_A,
      qrUrl: `https://dawr-staging.web.app/q/${FALLBACK_CODE_A}`,
      status: "open",
      archived: false,
      defaultServiceMinutes: 5,
      alertThreshold: 2,
      graceTimerMinutes: 3,
      capacityCap: 100,
      effectiveAvgServiceMinutes: 5,
      currentSessionId: SESSION_A_ID,
      assignedStaffUids: [ASSIGNED_STAFF_UID],
      rollingValidServiceSeconds: [],
      lastSequenceNumber: 1,
      countedSessionTickets: 1,
      activeTicketId: null,
      activeTicketNumber: null,
      activeTicketStatus: null,
      createdAt: now,
      updatedAt: now,
    });

    await db.doc(`queues/${QUEUE_B_ID}`).set({
      queueId: QUEUE_B_ID,
      orgId: ORG_B_ID,
      nameAr: "شباك ب",
      nameEn: "Window B",
      prefix: "B",
      fallbackCode: "B9M4P2",
      qrUrl: "https://dawr-staging.web.app/q/B9M4P2",
      status: "open",
      archived: false,
      defaultServiceMinutes: 5,
      alertThreshold: 2,
      graceTimerMinutes: 3,
      capacityCap: 50,
      effectiveAvgServiceMinutes: 5,
      currentSessionId: SESSION_A_ID,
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

    await db.doc(`queueCodes/${FALLBACK_CODE_A}`).set({
      fallbackCode: FALLBACK_CODE_A,
      queueId: QUEUE_A_ID,
      orgId: ORG_A_ID,
      createdAt: now,
    });

    await db.doc(`publicQueueProjections/${QUEUE_A_ID}`).set({
      queueId: QUEUE_A_ID,
      orgId: ORG_A_ID,
      orgNameAr: "عيادة النيل التجريبية",
      orgNameEn: "Nile Synthetic Clinic",
      queueNameAr: "شباك الاستقبال",
      queueNameEn: "Reception Window",
      status: "open",
      sessionId: SESSION_A_ID,
      effectiveAvgServiceMinutes: 5,
      capacityCap: 100,
      countedSessionTickets: 1,
      waitingTicketIds: [TICKET_A_ID],
      nowServingNumber: null,
      activeTicketStatus: null,
      updatedAt: now,
    });

    // DB-10: Ticket owned by Customer A in Org A / Queue A
    await db.doc(`tickets/${TICKET_A_ID}`).set({
      ticketId: TICKET_A_ID,
      queueId: QUEUE_A_ID,
      orgId: ORG_A_ID,
      sessionId: SESSION_A_ID,
      orgNameAr: "عيادة النيل التجريبية",
      orgNameEn: "Nile Synthetic Clinic",
      queueNameAr: "شباك الاستقبال",
      queueNameEn: "Reception Window",
      ticketNumber: "A-001",
      sequenceNumber: 1,
      isWalkIn: false,
      customerUid: CUSTOMER_A_UID,
      displayLabel: "Synthetic Customer A",
      status: "waiting",
      joinedAt: now,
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
      statsDateCairo: DATE_CAIRO,
      purgeAt: null,
    });

    // DB-12: Daily queue stats for Queue A
    await db.doc(`dailyQueueStats/${QUEUE_A_ID}_${DATE_CAIRO}`).set({
      orgId: ORG_A_ID,
      queueId: QUEUE_A_ID,
      dateCairo: DATE_CAIRO,
      completedCount: 1,
      autoClosedCount: 0,
      missedCount: 0,
      canceledCount: 0,
      totalWaitSeconds: 120,
      waitSampleCount: 1,
      totalValidServiceSeconds: 300,
      validServiceSampleCount: 1,
      hourlyCounts: { "09": 1 },
      staffReadableUntil: tomorrowCairoMidnightUtc,
      purgeAt: oneYearLater,
      updatedAt: now,
    });

    // DB-13: Private Review in Org A
    await db.doc(`reviews/${REVIEW_A_ID}`).set({
      reviewId: REVIEW_A_ID,
      orgId: ORG_A_ID,
      queueId: QUEUE_A_ID,
      ticketId: TICKET_A_ID,
      ticketNumber: "A-001",
      rating: 5,
      comment: "Synthetic feedback comment",
      createdAt: now,
    });

    // DB-14 org-scoped rate limit
    await db.doc(`rateLimits/${ORG_A_ID}_inviteEmail`).set({
      scopeId: ORG_A_ID,
      action: "inviteEmail",
      windowStart: now,
      count: 1,
      updatedAt: now,
    });

    // Unmatched top-level and nested paths for default-deny verification
    await db.doc(SEEDED_FIXTURE.unmatchedTopPath).set({ probe: true });
    await db.doc(SEEDED_FIXTURE.unmatchedNestedPath).set({ note: "private" });
  });
}

function getOwnTargetPath(
  collectionId: CollectionId,
  actor: ActorHandle,
  fixture: SeededFixture,
): string {
  if (actor.uid === null) {
    return fixture.docPaths[collectionId];
  }

  switch (collectionId) {
    case "DB-01":
      return `users/${actor.uid}`;
    case "DB-02":
      return `userPrivate/${actor.uid}`;
    case "DB-11":
      return `rejoinCooldowns/${actor.uid}_${fixture.queueAId}`;
    case "DB-14":
      return `rateLimits/${actor.uid}_lookupQueue`;
    case "DB-15":
      return `idempotencyKeys/${actor.uid}_${fixture.requestId}`;
    default:
      return fixture.docPaths[collectionId];
  }
}

/**
 * Verifies every actor is denied create, update (on a valid target), and delete
 * (on a valid target) across all 15 Firestore collections (DB-01..DB-15).
 */
export async function assertAllClientWritesDenied(
  actors: readonly ActorHandle[],
  fixture: SeededFixture = SEEDED_FIXTURE,
): Promise<void> {
  for (const actor of actors) {
    const db = actor.context.firestore();
    await Promise.all(
      COLLECTION_IDS.map(async (collectionId) => {
        const collectionName = COLLECTION_NAMES[collectionId];
        const targetPath = getOwnTargetPath(collectionId, actor, fixture);
        const createPath = `${collectionName}/probe_create_${actor.key}`;

        // Run write attempts on the same document sequentially per actor so the
        // emulator never hits transaction lock contention across concurrent writes.
        await assertFails(
          db.doc(createPath).set({
            probe: "denied-create",
            actor: actor.key,
            collectionId,
          }),
        );
        await assertFails(
          db.doc(targetPath).update({
            probeUpdate: `denied-update-${actor.key}`,
          }),
        );
        await assertFails(db.doc(targetPath).delete());
      }),
    );
  }
}

/**
 * Verifies unauthenticated callers are denied both single-doc get (on valid targets)
 * and collection list queries across DB-01 through DB-15.
 */
export async function assertUnauthenticatedReadsDenied(
  unauthenticated: ActorHandle,
  fixture: SeededFixture = SEEDED_FIXTURE,
): Promise<void> {
  const db = unauthenticated.context.firestore();
  await Promise.all(
    COLLECTION_IDS.map(async (collectionId) => {
      const targetPath = fixture.docPaths[collectionId];
      const collectionName = COLLECTION_NAMES[collectionId];
      await assertFails(db.doc(targetPath).get());
      await assertFails(db.collection(collectionName).get());
    }),
  );
}

/**
 * Verifies unmatched top-level and nested subcollection paths are denied for all
 * reads and writes across all seven actors.
 */
export async function assertUnmatchedPathsDenied(
  actors: readonly ActorHandle[],
  fixture: SeededFixture = SEEDED_FIXTURE,
): Promise<void> {
  const unmatchedPaths = [
    {
      existingDocPath: fixture.unmatchedTopPath,
      collectionPath: "unmatchedDiagnostics",
      newDocPath: "unmatchedDiagnostics/new_probe",
    },
    {
      existingDocPath: fixture.unmatchedNestedPath,
      collectionPath: `users/${CUSTOMER_A_UID}/privateNotes`,
      newDocPath: `users/${CUSTOMER_A_UID}/privateNotes/new_note`,
    },
  ] as const;

  for (const actor of actors) {
    const db = actor.context.firestore();
    await Promise.all(
      unmatchedPaths.map(async (target) => {
        await assertFails(db.doc(target.existingDocPath).get());
        await assertFails(db.collection(target.collectionPath).get());
        await assertFails(db.doc(target.newDocPath).set({ probe: actor.key }));
        await assertFails(db.doc(target.existingDocPath).update({ probe: actor.key }));
        await assertFails(db.doc(target.existingDocPath).delete());
      }),
    );
  }
}

/**
 * Verifies all seven actors are denied get and list (both unfiltered and scoped)
 * on server-only collections DB-02, DB-06, DB-08, DB-11, DB-14, and DB-15,
 * including attempts to read their own private FCM tokens or control docs.
 */
export async function assertServerOnlyCollectionsDenied(
  actors: readonly ActorHandle[],
  fixture: SeededFixture = SEEDED_FIXTURE,
): Promise<void> {
  for (const collectionId of SERVER_ONLY_COLLECTIONS) {
    const collectionName = COLLECTION_NAMES[collectionId];
    await Promise.all(
      actors.map(async (actor) => {
        const db = actor.context.firestore();
        const sharedPath = fixture.docPaths[collectionId];
        const ownPath = getOwnTargetPath(collectionId, actor, fixture);

        await assertFails(db.doc(sharedPath).get());
        if (ownPath !== sharedPath) {
          await assertFails(db.doc(ownPath).get());
        }
        await assertFails(db.collection(collectionName).get());

        if (actor.uid !== null) {
          const scopeField =
            collectionId === "DB-14"
              ? "scopeId"
              : collectionId === "DB-02" ||
                  collectionId === "DB-11" ||
                  collectionId === "DB-15"
                ? "uid"
                : "orgId";
          const scopeValue =
            scopeField === "orgId" ? fixture.orgAId : actor.uid;
          await assertFails(
            db.collection(collectionName).where(scopeField, "==", scopeValue).get(),
          );
        }
      }),
    );
  }
}

/**
 * Verifies default denial for collections that do not yet have explicit read grants
 * in SPEC-1.2.1 (DB-01, DB-03, DB-04, DB-05, DB-07, DB-09, DB-10, DB-12, DB-13).
 */
export async function assertDefaultDenyWithoutExplicitGrants(
  actors: readonly ActorHandle[],
  fixture: SeededFixture = SEEDED_FIXTURE,
): Promise<void> {
  for (const collectionId of FUTURE_READ_GRANT_COLLECTIONS) {
    const collectionName = COLLECTION_NAMES[collectionId];
    await Promise.all(
      actors.map(async (actor) => {
        const db = actor.context.firestore();
        const ownOrDefaultPath = getOwnTargetPath(collectionId, actor, fixture);

        await assertFails(db.doc(fixture.docPaths[collectionId]).get());
        if (ownOrDefaultPath !== fixture.docPaths[collectionId]) {
          await assertFails(db.doc(ownOrDefaultPath).get());
        }
        await assertFails(db.collection(collectionName).get());
      }),
    );
  }
}

/**
 * Executes the complete SPEC-1.2.1 Firestore denial verification suite.
 */
export async function assertSpec121DenialSuite(
  testEnv: RulesTestEnvironment,
  fixture: SeededFixture = SEEDED_FIXTURE,
): Promise<void> {
  const actors = createSevenActors(testEnv);
  const unauthenticated = actors[0];
  if (!unauthenticated) {
    throw new Error("Missing unauthenticated actor handle.");
  }

  await assertAllClientWritesDenied(actors, fixture);
  await assertUnauthenticatedReadsDenied(unauthenticated, fixture);
  await assertUnmatchedPathsDenied(actors, fixture);
  await assertServerOnlyCollectionsDenied(actors, fixture);
  await assertDefaultDenyWithoutExplicitGrants(actors, fixture);
}
