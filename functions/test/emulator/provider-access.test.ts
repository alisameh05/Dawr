import fs from "node:fs";
import path from "node:path";
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
  type RulesTestContext,
  type RulesTestEnvironment,
} from "@firebase/rules-unit-testing";
import { Timestamp } from "firebase/firestore";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { assertIsolatedEmulatorEnv, type IsolatedEmulatorEnv } from "./guard";

const RULES_PATH = path.resolve(__dirname, "../../../firebase/firestore.rules");

const ORG_A_ID = "org_prov_a_11223344";
const ORG_B_ID = "org_prov_b_11223344";
const ORG_ZERO_LOOKUP_ID = "org_prov_zero_lookup";
const QUEUE_A_ASSIGNED_ID = "que_prov_a_assigned1";
const QUEUE_A_UNASSIGNED_ID = "que_prov_a_unassign2";
const QUEUE_A_ARCHIVED_ID = "que_prov_a_archived3";
const QUEUE_A_CUSTOMER_FORGED_ID = "que_prov_a_custforg4";
const QUEUE_ZERO_LOOKUP_ID = "que_prov_zero_lookup";
const QUEUE_B_ID = "que_prov_b_active_01";

const CUSTOMER_A_UID = "usr_prov_customer_a";
const CUSTOMER_B_UID = "usr_prov_customer_b";
const ASSIGNED_STAFF_UID = "usr_prov_staff_assigned";
const PEER_STAFF_UID = "usr_prov_staff_peer";
const UNASSIGNED_STAFF_UID = "usr_prov_staff_unassigned";
const ADMIN_A_UID = "usr_prov_admin_a";
const ADMIN_B_UID = "usr_prov_admin_b";
const PRE_ROLE_UID = "usr_prov_prerole";

const T0 = Timestamp.fromDate(new Date("2026-12-18T08:00:00Z"));
const T1 = Timestamp.fromDate(new Date("2026-12-18T09:00:00Z"));
const T2 = Timestamp.fromDate(new Date("2026-12-18T10:00:00Z"));
const T3 = Timestamp.fromDate(new Date("2026-12-18T11:00:00Z"));
const T4 = Timestamp.fromDate(new Date("2026-12-18T12:00:00Z"));
const INVITE_EXPIRY = Timestamp.fromDate(new Date("2026-12-25T08:00:00Z"));
const INVITE_PURGE = Timestamp.fromDate(new Date("2027-01-24T08:00:00Z"));

const INVITE_A_PENDING_1 = "inv_prov_a_pending1";
const INVITE_A_PENDING_2 = "inv_prov_a_pending2";
const INVITE_A_REDEEMED = "inv_prov_a_redeemed";
const INVITE_B_PENDING = "inv_prov_b_pending1";

const REVIEW_A_Q1_R5 = "rev_prov_a_q1_r5_01";
const REVIEW_A_Q1_R3 = "rev_prov_a_q1_r3_02";
const REVIEW_A_Q2_R5 = "rev_prov_a_q2_r5_03";
const REVIEW_B_Q1_R5 = "rev_prov_b_q1_r5_01";

interface ActorSet {
  readonly unauthenticated: RulesTestContext;
  readonly customerA: RulesTestContext;
  readonly customerB: RulesTestContext;
  readonly assignedStaff: RulesTestContext;
  readonly unassignedStaff: RulesTestContext;
  readonly adminA: RulesTestContext;
  readonly adminB: RulesTestContext;
  readonly preRoleProviderUid: RulesTestContext;
}

function createActors(testEnv: RulesTestEnvironment): ActorSet {
  return {
    unauthenticated: testEnv.unauthenticatedContext(),
    customerA: testEnv.authenticatedContext(CUSTOMER_A_UID, { role: "customer" }),
    customerB: testEnv.authenticatedContext(CUSTOMER_B_UID, { role: "customer" }),
    assignedStaff: testEnv.authenticatedContext(ASSIGNED_STAFF_UID, {
      role: "service_provider",
    }),
    unassignedStaff: testEnv.authenticatedContext(UNASSIGNED_STAFF_UID, {
      role: "service_provider",
    }),
    adminA: testEnv.authenticatedContext(ADMIN_A_UID, {
      role: "service_provider",
    }),
    adminB: testEnv.authenticatedContext(ADMIN_B_UID, {
      role: "service_provider",
    }),
    preRoleProviderUid: testEnv.authenticatedContext(PRE_ROLE_UID, {}),
  };
}

async function seedProviderFixtures(testEnv: RulesTestEnvironment): Promise<void> {
  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();

    await db.doc(`organizations/${ORG_A_ID}`).set({
      orgId: ORG_A_ID,
      nameAr: "عيادة النيل",
      nameEn: "Nile Clinic",
      category: "clinic",
      adminUid: ADMIN_A_UID,
      activeQueueCount: 2,
      staffCount: 2,
      activePrefixes: { A: QUEUE_A_ASSIGNED_ID, B: QUEUE_A_UNASSIGNED_ID },
      deletedAt: null,
      purgeChildrenAt: null,
      createdAt: T0,
      updatedAt: T0,
    });

    await db.doc(`organizations/${ORG_B_ID}`).set({
      orgId: ORG_B_ID,
      nameAr: "مركز القاهرة",
      nameEn: "Cairo Center",
      category: "service_center",
      adminUid: ADMIN_B_UID,
      activeQueueCount: 1,
      staffCount: 0,
      activePrefixes: { C: QUEUE_B_ID },
      deletedAt: null,
      purgeChildrenAt: null,
      createdAt: T0,
      updatedAt: T0,
    });

    await db.doc(`staffMembers/${ORG_A_ID}_${ASSIGNED_STAFF_UID}`).set({
      orgId: ORG_A_ID,
      uid: ASSIGNED_STAFF_UID,
      displayName: "Assigned Staff",
      memberRole: "staff",
      assignedQueueIds: [QUEUE_A_ASSIGNED_ID],
      joinedAt: T1,
      updatedAt: T1,
    });

    await db.doc(`staffMembers/${ORG_A_ID}_${PEER_STAFF_UID}`).set({
      orgId: ORG_A_ID,
      uid: PEER_STAFF_UID,
      displayName: "Peer Staff",
      memberRole: "staff",
      assignedQueueIds: [QUEUE_A_UNASSIGNED_ID],
      joinedAt: T2,
      updatedAt: T2,
    });

    // Edge-case fixture: Customer role UID present in a DB-04 record must still be denied
    // because the immutable role claim is not service_provider.
    await db.doc(`staffMembers/${ORG_A_ID}_${CUSTOMER_A_UID}`).set({
      orgId: ORG_A_ID,
      uid: CUSTOMER_A_UID,
      displayName: "Forged Customer Staff",
      memberRole: "staff",
      assignedQueueIds: [],
      joinedAt: T0,
      updatedAt: T0,
    });

    // DB-05: Staff invitations in Org A and Org B
    await db.doc(`staffInvites/${INVITE_A_PENDING_1}`).set({
      inviteId: INVITE_A_PENDING_1,
      orgId: ORG_A_ID,
      inviteCode: "W4K9R2NP",
      email: "staff1@dawr.test",
      assignedQueueIds: [QUEUE_A_ASSIGNED_ID],
      status: "pending",
      expiresAt: INVITE_EXPIRY,
      redeemedByUid: null,
      purgeAt: INVITE_PURGE,
      createdAt: T1,
      updatedAt: T1,
    });

    await db.doc(`staffInvites/${INVITE_A_PENDING_2}`).set({
      inviteId: INVITE_A_PENDING_2,
      orgId: ORG_A_ID,
      inviteCode: "M7P2X8LQ",
      email: "staff2@dawr.test",
      assignedQueueIds: [QUEUE_A_UNASSIGNED_ID],
      status: "pending",
      expiresAt: INVITE_EXPIRY,
      redeemedByUid: null,
      purgeAt: INVITE_PURGE,
      createdAt: T2,
      updatedAt: T2,
    });

    await db.doc(`staffInvites/${INVITE_A_REDEEMED}`).set({
      inviteId: INVITE_A_REDEEMED,
      orgId: ORG_A_ID,
      inviteCode: "H5N9C3RT",
      email: null,
      assignedQueueIds: [QUEUE_A_ASSIGNED_ID],
      status: "redeemed",
      expiresAt: INVITE_EXPIRY,
      redeemedByUid: ASSIGNED_STAFF_UID,
      purgeAt: INVITE_PURGE,
      createdAt: T0,
      updatedAt: T0,
    });

    await db.doc(`staffInvites/${INVITE_B_PENDING}`).set({
      inviteId: INVITE_B_PENDING,
      orgId: ORG_B_ID,
      inviteCode: "B9Q4Z6KY",
      email: "orgb@dawr.test",
      assignedQueueIds: [QUEUE_B_ID],
      status: "pending",
      expiresAt: INVITE_EXPIRY,
      redeemedByUid: null,
      purgeAt: INVITE_PURGE,
      createdAt: T1,
      updatedAt: T1,
    });

    // DB-07: Queues across Org A (assigned, unassigned, archived, customer-forged), Org B,
    // and an isolated zero-lookup fixture with no DB-03/DB-04 parent records.
    await db.doc(`queues/${QUEUE_A_ASSIGNED_ID}`).set({
      queueId: QUEUE_A_ASSIGNED_ID,
      orgId: ORG_A_ID,
      nameAr: "شباك أ",
      nameEn: "Window A",
      prefix: "A",
      fallbackCode: "K7M4P9",
      qrUrl: "https://dawr-staging.web.app/q/K7M4P9",
      status: "open",
      archived: false,
      defaultServiceMinutes: 5,
      alertThreshold: 2,
      graceTimerMinutes: 3,
      capacityCap: 100,
      effectiveAvgServiceMinutes: 5,
      currentSessionId: "ses_20261218_01",
      assignedStaffUids: [ASSIGNED_STAFF_UID],
      rollingValidServiceSeconds: [],
      lastSequenceNumber: 0,
      countedSessionTickets: 0,
      activeTicketId: null,
      activeTicketNumber: null,
      activeTicketStatus: null,
      createdAt: T0,
      updatedAt: T0,
    });

    await db.doc(`queues/${QUEUE_A_UNASSIGNED_ID}`).set({
      queueId: QUEUE_A_UNASSIGNED_ID,
      orgId: ORG_A_ID,
      nameAr: "شباك ب",
      nameEn: "Window B",
      prefix: "B",
      fallbackCode: "M8N5Q3",
      qrUrl: "https://dawr-staging.web.app/q/M8N5Q3",
      status: "closed",
      archived: false,
      defaultServiceMinutes: 5,
      alertThreshold: 2,
      graceTimerMinutes: 3,
      capacityCap: null,
      effectiveAvgServiceMinutes: 5,
      currentSessionId: null,
      assignedStaffUids: [PEER_STAFF_UID],
      rollingValidServiceSeconds: [],
      lastSequenceNumber: 0,
      countedSessionTickets: 0,
      activeTicketId: null,
      activeTicketNumber: null,
      activeTicketStatus: null,
      createdAt: T1,
      updatedAt: T1,
    });

    await db.doc(`queues/${QUEUE_A_ARCHIVED_ID}`).set({
      queueId: QUEUE_A_ARCHIVED_ID,
      orgId: ORG_A_ID,
      nameAr: "شباك مؤرشف",
      nameEn: "Archived Window",
      prefix: "Z",
      fallbackCode: "Z2R7W4",
      qrUrl: "https://dawr-staging.web.app/q/Z2R7W4",
      status: "closed",
      archived: true,
      defaultServiceMinutes: 5,
      alertThreshold: 2,
      graceTimerMinutes: 3,
      capacityCap: null,
      effectiveAvgServiceMinutes: 5,
      currentSessionId: null,
      assignedStaffUids: [ASSIGNED_STAFF_UID],
      rollingValidServiceSeconds: [],
      lastSequenceNumber: 0,
      countedSessionTickets: 0,
      activeTicketId: null,
      activeTicketNumber: null,
      activeTicketStatus: null,
      createdAt: T2,
      updatedAt: T2,
    });

    await db.doc(`queues/${QUEUE_A_CUSTOMER_FORGED_ID}`).set({
      queueId: QUEUE_A_CUSTOMER_FORGED_ID,
      orgId: ORG_A_ID,
      nameAr: "شباك عميل",
      nameEn: "Forged Customer Queue",
      prefix: "C",
      fallbackCode: "C3P9X5",
      qrUrl: "https://dawr-staging.web.app/q/C3P9X5",
      status: "closed",
      archived: false,
      defaultServiceMinutes: 5,
      alertThreshold: 2,
      graceTimerMinutes: 3,
      capacityCap: null,
      effectiveAvgServiceMinutes: 5,
      currentSessionId: null,
      assignedStaffUids: [CUSTOMER_A_UID],
      rollingValidServiceSeconds: [],
      lastSequenceNumber: 0,
      countedSessionTickets: 0,
      activeTicketId: null,
      activeTicketNumber: null,
      activeTicketStatus: null,
      createdAt: T3,
      updatedAt: T3,
    });

    await db.doc(`queues/${QUEUE_B_ID}`).set({
      queueId: QUEUE_B_ID,
      orgId: ORG_B_ID,
      nameAr: "شباك القاهرة",
      nameEn: "Cairo Window",
      prefix: "C",
      fallbackCode: "P4L8K2",
      qrUrl: "https://dawr-staging.web.app/q/P4L8K2",
      status: "open",
      archived: false,
      defaultServiceMinutes: 5,
      alertThreshold: 2,
      graceTimerMinutes: 3,
      capacityCap: 50,
      effectiveAvgServiceMinutes: 5,
      currentSessionId: "ses_20261218_02",
      assignedStaffUids: [],
      rollingValidServiceSeconds: [],
      lastSequenceNumber: 0,
      countedSessionTickets: 0,
      activeTicketId: null,
      activeTicketNumber: null,
      activeTicketStatus: null,
      createdAt: T0,
      updatedAt: T0,
    });

    await db.doc(`queues/${QUEUE_ZERO_LOOKUP_ID}`).set({
      queueId: QUEUE_ZERO_LOOKUP_ID,
      orgId: ORG_ZERO_LOOKUP_ID,
      nameAr: "شباك بدون قراءة إضافية",
      nameEn: "Zero Lookup Queue",
      prefix: "L",
      fallbackCode: "L6W3N8",
      qrUrl: "https://dawr-staging.web.app/q/L6W3N8",
      status: "open",
      archived: false,
      defaultServiceMinutes: 5,
      alertThreshold: 2,
      graceTimerMinutes: 3,
      capacityCap: null,
      effectiveAvgServiceMinutes: 5,
      currentSessionId: "ses_20261218_03",
      assignedStaffUids: [ASSIGNED_STAFF_UID],
      rollingValidServiceSeconds: [],
      lastSequenceNumber: 0,
      countedSessionTickets: 0,
      activeTicketId: null,
      activeTicketNumber: null,
      activeTicketStatus: null,
      createdAt: T0,
      updatedAt: T0,
    });

    // DB-13: Private post-service Reviews across Org A Queues/ratings and Org B
    await db.doc(`reviews/${REVIEW_A_Q1_R5}`).set({
      reviewId: REVIEW_A_Q1_R5,
      orgId: ORG_A_ID,
      queueId: QUEUE_A_ASSIGNED_ID,
      ticketId: "tkt_prov_customer_a_1",
      ticketNumber: "A-001",
      rating: 5,
      comment: "Fast counter service",
      createdAt: T3,
    });

    await db.doc(`reviews/${REVIEW_A_Q1_R3}`).set({
      reviewId: REVIEW_A_Q1_R3,
      orgId: ORG_A_ID,
      queueId: QUEUE_A_ASSIGNED_ID,
      ticketId: "tkt_prov_customer_b_1",
      ticketNumber: "A-002",
      rating: 3,
      comment: "Average wait",
      createdAt: T2,
    });

    await db.doc(`reviews/${REVIEW_A_Q2_R5}`).set({
      reviewId: REVIEW_A_Q2_R5,
      orgId: ORG_A_ID,
      queueId: QUEUE_A_UNASSIGNED_ID,
      ticketId: "tkt_prov_customer_a_2",
      ticketNumber: "B-001",
      rating: 5,
      comment: null,
      createdAt: T1,
    });

    await db.doc(`reviews/${REVIEW_B_Q1_R5}`).set({
      reviewId: REVIEW_B_Q1_R5,
      orgId: ORG_B_ID,
      queueId: QUEUE_B_ID,
      ticketId: "tkt_prov_org_b_1",
      ticketNumber: "C-001",
      rating: 5,
      comment: "Org B private feedback",
      createdAt: T4,
    });
  });
}

describe("Service Provider Firestore Access Rules (SPEC-1.2.4)", () => {
  let emulatorEnv: IsolatedEmulatorEnv;
  let testEnv: RulesTestEnvironment;
  let actors: ActorSet;

  beforeAll(async () => {
    emulatorEnv = assertIsolatedEmulatorEnv();
    testEnv = await initializeTestEnvironment({
      projectId: emulatorEnv.projectId,
      firestore: {
        host: emulatorEnv.firestore.host,
        port: emulatorEnv.firestore.port,
        rules: fs.readFileSync(RULES_PATH, "utf8"),
      },
    });
    actors = createActors(testEnv);
  });

  beforeEach(async () => {
    await testEnv.clearFirestore();
    await seedProviderFixtures(testEnv);
  });

  afterAll(async () => {
    if (testEnv) {
      await testEnv.clearFirestore().catch(() => undefined);
      await testEnv.cleanup().catch(() => undefined);
    }
  });

  describe("DB-03 organizations and DB-04 staffMembers (API-25, API-26, SC-04..SC-06)", () => {
    it("allows active DB-03 get only for its Admin and current Staff, requires service_provider role, and denies list", async () => {
      await assertSucceeds(
        actors.adminA.firestore().doc(`organizations/${ORG_A_ID}`).get(),
      );
      await assertSucceeds(
        actors.assignedStaff.firestore().doc(`organizations/${ORG_A_ID}`).get(),
      );

      // Cross-organization, unassigned/non-member, wrong role, pre-role, and unauthenticated denied
      await assertFails(
        actors.adminB.firestore().doc(`organizations/${ORG_A_ID}`).get(),
      );
      await assertFails(
        actors.adminA.firestore().doc(`organizations/${ORG_B_ID}`).get(),
      );
      await assertFails(
        actors.unassignedStaff.firestore().doc(`organizations/${ORG_A_ID}`).get(),
      );
      await assertFails(
        actors.customerA.firestore().doc(`organizations/${ORG_A_ID}`).get(),
      );
      await assertFails(
        actors.customerB.firestore().doc(`organizations/${ORG_A_ID}`).get(),
      );
      await assertFails(
        actors.preRoleProviderUid.firestore().doc(`organizations/${ORG_A_ID}`).get(),
      );
      await assertFails(
        actors.unauthenticated.firestore().doc(`organizations/${ORG_A_ID}`).get(),
      );

      // List queries on DB-03 are denied for all actors, even scoped by orgId or adminUid
      await assertFails(actors.adminA.firestore().collection("organizations").get());
      await assertFails(
        actors.adminA
          .firestore()
          .collection("organizations")
          .where("adminUid", "==", ADMIN_A_UID)
          .get(),
      );
      await assertFails(
        actors.assignedStaff.firestore().collection("organizations").get(),
      );
      await assertFails(
        actors.customerA.firestore().collection("organizations").get(),
      );
      await assertFails(
        actors.unauthenticated.firestore().collection("organizations").get(),
      );

      // Soft-deleted Organization immediately denies both Admin and Staff get
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        await ctx.firestore().doc(`organizations/${ORG_A_ID}`).update({
          deletedAt: T2,
        });
      });

      await assertFails(
        actors.adminA.firestore().doc(`organizations/${ORG_A_ID}`).get(),
      );
      await assertFails(
        actors.assignedStaff.firestore().doc(`organizations/${ORG_A_ID}`).get(),
      );
    });

    it("allows Staff self-get on DB-04 and restricts Team lists and other member reads to the active Organization Admin", async () => {
      // Staff self-get allowed
      await assertSucceeds(
        actors.assignedStaff
          .firestore()
          .doc(`staffMembers/${ORG_A_ID}_${ASSIGNED_STAFF_UID}`)
          .get(),
      );

      // Staff cannot read another Staff member's DB-04 document or list the Team
      await assertFails(
        actors.assignedStaff
          .firestore()
          .doc(`staffMembers/${ORG_A_ID}_${PEER_STAFF_UID}`)
          .get(),
      );
      await assertFails(
        actors.assignedStaff
          .firestore()
          .collection("staffMembers")
          .where("orgId", "==", ORG_A_ID)
          .orderBy("joinedAt", "desc")
          .get(),
      );
      await assertFails(
        actors.assignedStaff
          .firestore()
          .collection("staffMembers")
          .where("uid", "==", ASSIGNED_STAFF_UID)
          .get(),
      );

      // Customer role denied even for self-matching UID in DB-04
      await assertFails(
        actors.customerA
          .firestore()
          .doc(`staffMembers/${ORG_A_ID}_${CUSTOMER_A_UID}`)
          .get(),
      );

      // Active Admin A can get any Org A Staff doc and run QR-06 scoped Team list
      await assertSucceeds(
        actors.adminA
          .firestore()
          .doc(`staffMembers/${ORG_A_ID}_${ASSIGNED_STAFF_UID}`)
          .get(),
      );
      await assertSucceeds(
        actors.adminA
          .firestore()
          .doc(`staffMembers/${ORG_A_ID}_${PEER_STAFF_UID}`)
          .get(),
      );
      const teamSnap = await assertSucceeds(
        actors.adminA
          .firestore()
          .collection("staffMembers")
          .where("orgId", "==", ORG_A_ID)
          .orderBy("joinedAt", "desc")
          .get(),
      );
      expect(teamSnap.docs.map((doc) => doc.id)).toEqual([
        `${ORG_A_ID}_${PEER_STAFF_UID}`,
        `${ORG_A_ID}_${ASSIGNED_STAFF_UID}`,
        `${ORG_A_ID}_${CUSTOMER_A_UID}`,
      ]);

      // Unsafe unfiltered list, cross-Org reads, wrong roles, and unauthenticated denied
      await assertFails(actors.adminA.firestore().collection("staffMembers").get());
      await assertFails(
        actors.adminB
          .firestore()
          .doc(`staffMembers/${ORG_A_ID}_${ASSIGNED_STAFF_UID}`)
          .get(),
      );
      await assertFails(
        actors.adminB
          .firestore()
          .collection("staffMembers")
          .where("orgId", "==", ORG_A_ID)
          .orderBy("joinedAt", "desc")
          .get(),
      );
      await assertFails(
        actors.unassignedStaff
          .firestore()
          .doc(`staffMembers/${ORG_A_ID}_${ASSIGNED_STAFF_UID}`)
          .get(),
      );
      await assertFails(
        actors.customerB
          .firestore()
          .collection("staffMembers")
          .where("orgId", "==", ORG_A_ID)
          .get(),
      );
      await assertFails(
        actors.unauthenticated
          .firestore()
          .doc(`staffMembers/${ORG_A_ID}_${ASSIGNED_STAFF_UID}`)
          .get(),
      );

      // Soft-deleted Organization immediately revokes Admin A's DB-04 get and list
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        await ctx.firestore().doc(`organizations/${ORG_A_ID}`).update({
          deletedAt: T2,
        });
      });

      await assertFails(
        actors.adminA
          .firestore()
          .doc(`staffMembers/${ORG_A_ID}_${ASSIGNED_STAFF_UID}`)
          .get(),
      );
      await assertFails(
        actors.adminA
          .firestore()
          .collection("staffMembers")
          .where("orgId", "==", ORG_A_ID)
          .orderBy("joinedAt", "desc")
          .get(),
      );
    });
  });

  describe("DB-05 staffInvites and DB-13 private reviews (API-26, API-30, SC-05..SC-06)", () => {
    it("restricts DB-05 invites get and scoped pending list (QR-08) strictly to the active Organization Admin", async () => {
      // Active Admin A can get Org A invites and run QR-08 pending invites query
      await assertSucceeds(
        actors.adminA.firestore().doc(`staffInvites/${INVITE_A_PENDING_1}`).get(),
      );
      const pendingInvitesSnap = await assertSucceeds(
        actors.adminA
          .firestore()
          .collection("staffInvites")
          .where("orgId", "==", ORG_A_ID)
          .where("status", "==", "pending")
          .orderBy("createdAt", "desc")
          .get(),
      );
      expect(pendingInvitesSnap.docs.map((doc) => doc.id)).toEqual([
        INVITE_A_PENDING_2,
        INVITE_A_PENDING_1,
      ]);

      // Unsafe unfiltered list, cross-Org access, Staff, Customers, pre-role, and unauthenticated denied
      await assertFails(actors.adminA.firestore().collection("staffInvites").get());
      await assertFails(
        actors.adminA.firestore().doc(`staffInvites/${INVITE_B_PENDING}`).get(),
      );
      await assertFails(
        actors.adminB.firestore().doc(`staffInvites/${INVITE_A_PENDING_1}`).get(),
      );
      await assertFails(
        actors.adminB
          .firestore()
          .collection("staffInvites")
          .where("orgId", "==", ORG_A_ID)
          .where("status", "==", "pending")
          .orderBy("createdAt", "desc")
          .get(),
      );

      for (const nonAdminActor of [
        actors.assignedStaff,
        actors.unassignedStaff,
        actors.customerA,
        actors.customerB,
        actors.preRoleProviderUid,
        actors.unauthenticated,
      ]) {
        await assertFails(
          nonAdminActor.firestore().doc(`staffInvites/${INVITE_A_PENDING_1}`).get(),
        );
        await assertFails(
          nonAdminActor
            .firestore()
            .collection("staffInvites")
            .where("orgId", "==", ORG_A_ID)
            .where("status", "==", "pending")
            .orderBy("createdAt", "desc")
            .get(),
        );
      }

      // Soft-deleted Organization denies Admin A access to DB-05
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        await ctx.firestore().doc(`organizations/${ORG_A_ID}`).update({
          deletedAt: T3,
        });
      });
      await assertFails(
        actors.adminA.firestore().doc(`staffInvites/${INVITE_A_PENDING_1}`).get(),
      );
      await assertFails(
        actors.adminA
          .firestore()
          .collection("staffInvites")
          .where("orgId", "==", ORG_A_ID)
          .where("status", "==", "pending")
          .orderBy("createdAt", "desc")
          .get(),
      );
    });

    it("restricts DB-13 private Reviews to the active Organization Admin across get and all four API-30 query variants", async () => {
      // Active Admin A can get an Org A Review
      await assertSucceeds(
        actors.adminA.firestore().doc(`reviews/${REVIEW_A_Q1_R5}`).get(),
      );

      // QR-35: All Org reviews sorted newest first + cursor pagination
      const qr35Page1 = await assertSucceeds(
        actors.adminA
          .firestore()
          .collection("reviews")
          .where("orgId", "==", ORG_A_ID)
          .orderBy("createdAt", "desc")
          .limit(2)
          .get(),
      );
      expect(qr35Page1.docs.map((doc) => doc.id)).toEqual([
        REVIEW_A_Q1_R5,
        REVIEW_A_Q1_R3,
      ]);
      const qr35Page2 = await assertSucceeds(
        actors.adminA
          .firestore()
          .collection("reviews")
          .where("orgId", "==", ORG_A_ID)
          .orderBy("createdAt", "desc")
          .startAfter(qr35Page1.docs[1])
          .limit(2)
          .get(),
      );
      expect(qr35Page2.docs.map((doc) => doc.id)).toEqual([REVIEW_A_Q2_R5]);

      // QR-36: Filtered by Queue
      const qr36 = await assertSucceeds(
        actors.adminA
          .firestore()
          .collection("reviews")
          .where("orgId", "==", ORG_A_ID)
          .where("queueId", "==", QUEUE_A_ASSIGNED_ID)
          .orderBy("createdAt", "desc")
          .limit(20)
          .get(),
      );
      expect(qr36.docs.map((doc) => doc.id)).toEqual([
        REVIEW_A_Q1_R5,
        REVIEW_A_Q1_R3,
      ]);

      // QR-37: Filtered by rating
      const qr37 = await assertSucceeds(
        actors.adminA
          .firestore()
          .collection("reviews")
          .where("orgId", "==", ORG_A_ID)
          .where("rating", "==", 5)
          .orderBy("createdAt", "desc")
          .limit(20)
          .get(),
      );
      expect(qr37.docs.map((doc) => doc.id)).toEqual([
        REVIEW_A_Q1_R5,
        REVIEW_A_Q2_R5,
      ]);

      // QR-38: Filtered by Queue and rating
      const qr38 = await assertSucceeds(
        actors.adminA
          .firestore()
          .collection("reviews")
          .where("orgId", "==", ORG_A_ID)
          .where("queueId", "==", QUEUE_A_ASSIGNED_ID)
          .where("rating", "==", 5)
          .orderBy("createdAt", "desc")
          .limit(20)
          .get(),
      );
      expect(qr38.docs.map((doc) => doc.id)).toEqual([REVIEW_A_Q1_R5]);

      // Unsafe queries missing orgId filter and cross-Org reads are denied
      await assertFails(actors.adminA.firestore().collection("reviews").get());
      await assertFails(
        actors.adminA
          .firestore()
          .collection("reviews")
          .where("queueId", "==", QUEUE_A_ASSIGNED_ID)
          .orderBy("createdAt", "desc")
          .get(),
      );
      await assertFails(
        actors.adminA
          .firestore()
          .collection("reviews")
          .where("rating", "==", 5)
          .orderBy("createdAt", "desc")
          .get(),
      );
      await assertFails(
        actors.adminA.firestore().doc(`reviews/${REVIEW_B_Q1_R5}`).get(),
      );
      await assertFails(
        actors.adminB.firestore().doc(`reviews/${REVIEW_A_Q1_R5}`).get(),
      );
      await assertFails(
        actors.adminB
          .firestore()
          .collection("reviews")
          .where("orgId", "==", ORG_A_ID)
          .orderBy("createdAt", "desc")
          .get(),
      );

      // Staff, Customers, pre-role, and unauthenticated denied for get and all query variants
      for (const nonAdminActor of [
        actors.assignedStaff,
        actors.unassignedStaff,
        actors.customerA,
        actors.customerB,
        actors.preRoleProviderUid,
        actors.unauthenticated,
      ]) {
        await assertFails(
          nonAdminActor.firestore().doc(`reviews/${REVIEW_A_Q1_R5}`).get(),
        );
        await assertFails(
          nonAdminActor
            .firestore()
            .collection("reviews")
            .where("orgId", "==", ORG_A_ID)
            .orderBy("createdAt", "desc")
            .get(),
        );
        await assertFails(
          nonAdminActor
            .firestore()
            .collection("reviews")
            .where("orgId", "==", ORG_A_ID)
            .where("queueId", "==", QUEUE_A_ASSIGNED_ID)
            .orderBy("createdAt", "desc")
            .get(),
        );
      }

      // Soft-deleted Organization revokes Admin A's DB-13 get and list
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        await ctx.firestore().doc(`organizations/${ORG_A_ID}`).update({
          deletedAt: T3,
        });
      });
      await assertFails(
        actors.adminA.firestore().doc(`reviews/${REVIEW_A_Q1_R5}`).get(),
      );
      await assertFails(
        actors.adminA
          .firestore()
          .collection("reviews")
          .where("orgId", "==", ORG_A_ID)
          .orderBy("createdAt", "desc")
          .get(),
      );
    });
  });

  describe("DB-07 queues (API-25, QR-13..QR-15, SC-04..SC-05, AD-05)", () => {
    it("allows active Admin to get and list own Queues including archived ones, while denying cross-Org and soft-deleted Admin reads", async () => {
      await assertSucceeds(
        actors.adminA.firestore().doc(`queues/${QUEUE_A_ASSIGNED_ID}`).get(),
      );
      await assertSucceeds(
        actors.adminA.firestore().doc(`queues/${QUEUE_A_ARCHIVED_ID}`).get(),
      );

      // QR-13: Admin active queues
      const qr13 = await assertSucceeds(
        actors.adminA
          .firestore()
          .collection("queues")
          .where("orgId", "==", ORG_A_ID)
          .where("archived", "==", false)
          .orderBy("createdAt", "asc")
          .get(),
      );
      expect(qr13.docs.map((doc) => doc.id)).toEqual([
        QUEUE_A_ASSIGNED_ID,
        QUEUE_A_UNASSIGNED_ID,
        QUEUE_A_CUSTOMER_FORGED_ID,
      ]);

      // QR-14: Admin includeArchived == true
      const qr14 = await assertSucceeds(
        actors.adminA
          .firestore()
          .collection("queues")
          .where("orgId", "==", ORG_A_ID)
          .orderBy("createdAt", "asc")
          .get(),
      );
      expect(qr14.docs.map((doc) => doc.id)).toEqual([
        QUEUE_A_ASSIGNED_ID,
        QUEUE_A_UNASSIGNED_ID,
        QUEUE_A_ARCHIVED_ID,
        QUEUE_A_CUSTOMER_FORGED_ID,
      ]);

      // Unfiltered list and cross-Org reads denied
      await assertFails(actors.adminA.firestore().collection("queues").get());
      await assertFails(
        actors.adminA.firestore().doc(`queues/${QUEUE_B_ID}`).get(),
      );
      await assertFails(
        actors.adminB.firestore().doc(`queues/${QUEUE_A_ASSIGNED_ID}`).get(),
      );
      await assertFails(
        actors.adminB
          .firestore()
          .collection("queues")
          .where("orgId", "==", ORG_A_ID)
          .orderBy("createdAt", "asc")
          .get(),
      );

      // Soft-deleted Organization denies Admin A reads
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        await ctx.firestore().doc(`organizations/${ORG_A_ID}`).update({
          deletedAt: T4,
        });
      });
      await assertFails(
        actors.adminA.firestore().doc(`queues/${QUEUE_A_ASSIGNED_ID}`).get(),
      );
      await assertFails(
        actors.adminA
          .firestore()
          .collection("queues")
          .where("orgId", "==", ORG_A_ID)
          .orderBy("createdAt", "asc")
          .get(),
      );
    });

    it("allows Staff only assigned unarchived DB-07 records, enforces QR-15 constraints with zero extra Staff document lookups, and rejects unsafe queries or wrong roles", async () => {
      // Assigned Staff can get assigned unarchived Queue, denied on unassigned or archived Queue
      await assertSucceeds(
        actors.assignedStaff.firestore().doc(`queues/${QUEUE_A_ASSIGNED_ID}`).get(),
      );
      await assertFails(
        actors.assignedStaff.firestore().doc(`queues/${QUEUE_A_UNASSIGNED_ID}`).get(),
      );
      await assertFails(
        actors.assignedStaff.firestore().doc(`queues/${QUEUE_A_ARCHIVED_ID}`).get(),
      );
      await assertFails(
        actors.assignedStaff.firestore().doc(`queues/${QUEUE_B_ID}`).get(),
      );

      // QR-15: Staff query with orgId, archived == false, assignedStaffUids array-contains uid
      const qr15 = await assertSucceeds(
        actors.assignedStaff
          .firestore()
          .collection("queues")
          .where("orgId", "==", ORG_A_ID)
          .where("archived", "==", false)
          .where("assignedStaffUids", "array-contains", ASSIGNED_STAFF_UID)
          .orderBy("createdAt", "asc")
          .get(),
      );
      expect(qr15.docs.map((doc) => doc.id)).toEqual([QUEUE_A_ASSIGNED_ID]);

      // Zero extra document lookups proof: ORG_ZERO_LOOKUP_ID has neither DB-03 nor DB-04
      // documents, yet get and QR-15 succeed because DB-07 Staff rule does 0 get()/exists() calls.
      await assertSucceeds(
        actors.assignedStaff.firestore().doc(`queues/${QUEUE_ZERO_LOOKUP_ID}`).get(),
      );
      const qr15ZeroLookup = await assertSucceeds(
        actors.assignedStaff
          .firestore()
          .collection("queues")
          .where("orgId", "==", ORG_ZERO_LOOKUP_ID)
          .where("archived", "==", false)
          .where("assignedStaffUids", "array-contains", ASSIGNED_STAFF_UID)
          .orderBy("createdAt", "asc")
          .get(),
      );
      expect(qr15ZeroLookup.docs.map((doc) => doc.id)).toEqual([
        QUEUE_ZERO_LOOKUP_ID,
      ]);

      // Unsafe Staff queries missing archive or assignment constraints or targeting another UID denied
      await assertFails(actors.assignedStaff.firestore().collection("queues").get());
      await assertFails(
        actors.assignedStaff
          .firestore()
          .collection("queues")
          .where("orgId", "==", ORG_A_ID)
          .orderBy("createdAt", "asc")
          .get(),
      );
      await assertFails(
        actors.assignedStaff
          .firestore()
          .collection("queues")
          .where("orgId", "==", ORG_A_ID)
          .where("archived", "==", false)
          .orderBy("createdAt", "asc")
          .get(),
      );
      await assertFails(
        actors.assignedStaff
          .firestore()
          .collection("queues")
          .where("orgId", "==", ORG_A_ID)
          .where("assignedStaffUids", "array-contains", ASSIGNED_STAFF_UID)
          .get(),
      );
      await assertFails(
        actors.assignedStaff
          .firestore()
          .collection("queues")
          .where("orgId", "==", ORG_A_ID)
          .where("archived", "==", true)
          .where("assignedStaffUids", "array-contains", ASSIGNED_STAFF_UID)
          .orderBy("createdAt", "asc")
          .get(),
      );
      await assertFails(
        actors.assignedStaff
          .firestore()
          .collection("queues")
          .where("orgId", "==", ORG_A_ID)
          .where("archived", "==", false)
          .where("assignedStaffUids", "array-contains", PEER_STAFF_UID)
          .orderBy("createdAt", "asc")
          .get(),
      );

      // Unassigned Staff, Customers (even with forged UID in assignedStaffUids), pre-role, and unauthenticated denied
      await assertFails(
        actors.unassignedStaff
          .firestore()
          .doc(`queues/${QUEUE_A_ASSIGNED_ID}`)
          .get(),
      );
      await assertFails(
        actors.customerA
          .firestore()
          .doc(`queues/${QUEUE_A_CUSTOMER_FORGED_ID}`)
          .get(),
      );
      await assertFails(
        actors.customerA
          .firestore()
          .collection("queues")
          .where("orgId", "==", ORG_A_ID)
          .where("archived", "==", false)
          .where("assignedStaffUids", "array-contains", CUSTOMER_A_UID)
          .orderBy("createdAt", "asc")
          .get(),
      );
      await assertFails(
        actors.customerB.firestore().doc(`queues/${QUEUE_A_ASSIGNED_ID}`).get(),
      );
      await assertFails(
        actors.preRoleProviderUid
          .firestore()
          .doc(`queues/${QUEUE_A_ASSIGNED_ID}`)
          .get(),
      );
      await assertFails(
        actors.unauthenticated.firestore().doc(`queues/${QUEUE_A_ASSIGNED_ID}`).get(),
      );
    });
  });

  describe("Live revocation and Organization deletion with unchanged identities (SC-04, AD-05)", () => {
    it("immediately revokes DB-07 access on assignment removal and DB-03/DB-04/DB-07 access on membership revocation", async () => {
      const staffDb = actors.assignedStaff.firestore();

      // Baseline: unchanged assignedStaff identity can read DB-03, self DB-04, and assigned DB-07
      await assertSucceeds(staffDb.doc(`organizations/${ORG_A_ID}`).get());
      await assertSucceeds(
        staffDb.doc(`staffMembers/${ORG_A_ID}_${ASSIGNED_STAFF_UID}`).get(),
      );
      await assertSucceeds(staffDb.doc(`queues/${QUEUE_A_ASSIGNED_ID}`).get());
      const beforeRemoval = await assertSucceeds(
        staffDb
          .collection("queues")
          .where("orgId", "==", ORG_A_ID)
          .where("archived", "==", false)
          .where("assignedStaffUids", "array-contains", ASSIGNED_STAFF_UID)
          .orderBy("createdAt", "asc")
          .get(),
      );
      expect(beforeRemoval.docs.map((doc) => doc.id)).toEqual([QUEUE_A_ASSIGNED_ID]);

      // 1. Assignment removal (API-10 assignQueues): strip UID from Queue assignedStaffUids
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        const adminDb = ctx.firestore();
        await adminDb.doc(`queues/${QUEUE_A_ASSIGNED_ID}`).update({
          assignedStaffUids: [],
        });
        await adminDb.doc(`staffMembers/${ORG_A_ID}_${ASSIGNED_STAFF_UID}`).update({
          assignedQueueIds: [],
        });
      });

      // Unchanged identity still has DB-03 and self DB-04, but immediately loses DB-07
      await assertSucceeds(staffDb.doc(`organizations/${ORG_A_ID}`).get());
      await assertSucceeds(
        staffDb.doc(`staffMembers/${ORG_A_ID}_${ASSIGNED_STAFF_UID}`).get(),
      );
      await assertFails(staffDb.doc(`queues/${QUEUE_A_ASSIGNED_ID}`).get());
      const afterAssignmentRemoval = await assertSucceeds(
        staffDb
          .collection("queues")
          .where("orgId", "==", ORG_A_ID)
          .where("archived", "==", false)
          .where("assignedStaffUids", "array-contains", ASSIGNED_STAFF_UID)
          .orderBy("createdAt", "asc")
          .get(),
      );
      expect(afterAssignmentRemoval.empty).toBe(true);

      // 2. Membership revocation (API-10 remove / API-03): delete DB-04 record
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        await ctx
          .firestore()
          .doc(`staffMembers/${ORG_A_ID}_${ASSIGNED_STAFF_UID}`)
          .delete();
      });

      // Same unchanged identity immediately loses DB-03, DB-04, and DB-07
      await assertFails(staffDb.doc(`organizations/${ORG_A_ID}`).get());
      await assertFails(
        staffDb.doc(`staffMembers/${ORG_A_ID}_${ASSIGNED_STAFF_UID}`).get(),
      );
      await assertFails(staffDb.doc(`queues/${QUEUE_A_ASSIGNED_ID}`).get());
    });

    it("immediately revokes Admin and Staff access after Organization deletion with documented archival and membership cleanup", async () => {
      const adminDb = actors.adminA.firestore();
      const staffDb = actors.assignedStaff.firestore();

      // Baseline: Admin A and Assigned Staff have active Organization access
      await assertSucceeds(adminDb.doc(`organizations/${ORG_A_ID}`).get());
      await assertSucceeds(
        adminDb.doc(`staffMembers/${ORG_A_ID}_${ASSIGNED_STAFF_UID}`).get(),
      );
      await assertSucceeds(adminDb.doc(`staffInvites/${INVITE_A_PENDING_1}`).get());
      await assertSucceeds(adminDb.doc(`queues/${QUEUE_A_ASSIGNED_ID}`).get());
      await assertSucceeds(adminDb.doc(`reviews/${REVIEW_A_Q1_R5}`).get());

      await assertSucceeds(staffDb.doc(`organizations/${ORG_A_ID}`).get());
      await assertSucceeds(
        staffDb.doc(`staffMembers/${ORG_A_ID}_${ASSIGNED_STAFF_UID}`).get(),
      );
      await assertSucceeds(staffDb.doc(`queues/${QUEUE_A_ASSIGNED_ID}`).get());

      // Documented API-06 Organization deletion cleanup:
      // soft-delete DB-03, delete DB-04 memberships, revoke pending DB-05, archive DB-07.
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        const db = ctx.firestore();
        await db.doc(`organizations/${ORG_A_ID}`).update({
          deletedAt: T4,
          purgeChildrenAt: INVITE_PURGE,
          activeQueueCount: 0,
          staffCount: 0,
          activePrefixes: {},
        });
        await db.doc(`staffMembers/${ORG_A_ID}_${ASSIGNED_STAFF_UID}`).delete();
        await db.doc(`staffMembers/${ORG_A_ID}_${PEER_STAFF_UID}`).delete();
        await db.doc(`staffMembers/${ORG_A_ID}_${CUSTOMER_A_UID}`).delete();
        await db.doc(`staffInvites/${INVITE_A_PENDING_1}`).update({
          status: "revoked",
        });
        await db.doc(`staffInvites/${INVITE_A_PENDING_2}`).update({
          status: "revoked",
        });
        await db.doc(`queues/${QUEUE_A_ASSIGNED_ID}`).update({
          status: "closed",
          archived: true,
        });
        await db.doc(`queues/${QUEUE_A_UNASSIGNED_ID}`).update({
          status: "closed",
          archived: true,
        });
      });

      // Unchanged Admin A identity immediately loses DB-03, DB-04, DB-05, DB-07, and DB-13
      await assertFails(adminDb.doc(`organizations/${ORG_A_ID}`).get());
      await assertFails(
        adminDb.doc(`staffMembers/${ORG_A_ID}_${ASSIGNED_STAFF_UID}`).get(),
      );
      await assertFails(
        adminDb
          .collection("staffMembers")
          .where("orgId", "==", ORG_A_ID)
          .orderBy("joinedAt", "desc")
          .get(),
      );
      await assertFails(adminDb.doc(`staffInvites/${INVITE_A_PENDING_1}`).get());
      await assertFails(
        adminDb
          .collection("staffInvites")
          .where("orgId", "==", ORG_A_ID)
          .where("status", "==", "pending")
          .orderBy("createdAt", "desc")
          .get(),
      );
      await assertFails(adminDb.doc(`queues/${QUEUE_A_ASSIGNED_ID}`).get());
      await assertFails(
        adminDb
          .collection("queues")
          .where("orgId", "==", ORG_A_ID)
          .orderBy("createdAt", "asc")
          .get(),
      );
      await assertFails(adminDb.doc(`reviews/${REVIEW_A_Q1_R5}`).get());
      await assertFails(
        adminDb
          .collection("reviews")
          .where("orgId", "==", ORG_A_ID)
          .orderBy("createdAt", "desc")
          .get(),
      );

      // Unchanged Assigned Staff identity immediately loses DB-03, DB-04, and archived DB-07
      await assertFails(staffDb.doc(`organizations/${ORG_A_ID}`).get());
      await assertFails(
        staffDb.doc(`staffMembers/${ORG_A_ID}_${ASSIGNED_STAFF_UID}`).get(),
      );
      await assertFails(staffDb.doc(`queues/${QUEUE_A_ASSIGNED_ID}`).get());
      const afterOrgDeleteQr15 = await assertSucceeds(
        staffDb
          .collection("queues")
          .where("orgId", "==", ORG_A_ID)
          .where("archived", "==", false)
          .where("assignedStaffUids", "array-contains", ASSIGNED_STAFF_UID)
          .orderBy("createdAt", "asc")
          .get(),
      );
      expect(afterOrgDeleteQr15.empty).toBe(true);
    });
  });
});
