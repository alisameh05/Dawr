import fs from "node:fs";
import path from "node:path";
import {
  assertFails,
  initializeTestEnvironment,
  type RulesTestEnvironment,
} from "@firebase/rules-unit-testing";
import { deleteApp, initializeApp, type App } from "firebase-admin/app";
import { getFirestore, Timestamp } from "firebase-admin/firestore";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { assertIsolatedEmulatorEnv, type IsolatedEmulatorEnv } from "./guard";

const RULES_PATH = path.resolve(__dirname, "../../../firebase/firestore.rules");

const ORG_ID = "org_idx_test_0001";
const OTHER_ORG_ID = "org_idx_test_0002";
const QUEUE_ACTIVE_ID = "que_idx_active_0001";
const QUEUE_ARCHIVED_ID = "que_idx_arch_0002";
const STAFF_UID = "usr_idx_staff_0001";
const STAFF_UID_2 = "usr_idx_staff_0002";
const CUSTOMER_UID = "usr_idx_cust_0001";
const SESSION_ID = "ses_20261218_01";

const CREATED_DOCS: Array<{ collection: string; id: string }> = [
  { collection: "staffMembers", id: `${ORG_ID}_${STAFF_UID}` },
  { collection: "staffMembers", id: `${ORG_ID}_${STAFF_UID_2}` },
  { collection: "staffInvites", id: "inv_idx_0001" },
  { collection: "staffInvites", id: "inv_idx_0002" },
  { collection: "queues", id: QUEUE_ACTIVE_ID },
  { collection: "queues", id: QUEUE_ARCHIVED_ID },
  { collection: "tickets", id: "tkt_idx_waiting_01" },
  { collection: "tickets", id: "tkt_idx_serving_02" },
  { collection: "tickets", id: "tkt_idx_completed_03" },
  { collection: "tickets", id: "tkt_idx_missed_04" },
  { collection: "dailyQueueStats", id: `${QUEUE_ACTIVE_ID}_2026-12-17` },
  { collection: "dailyQueueStats", id: `${QUEUE_ACTIVE_ID}_2026-12-18` },
  { collection: "dailyQueueStats", id: `${QUEUE_ARCHIVED_ID}_2026-12-18` },
  { collection: "reviews", id: "rev_idx_0001" },
  { collection: "reviews", id: "rev_idx_0002" },
  { collection: "reviews", id: "rev_idx_0003" },
];

describe("Composite index query shapes on isolated Firestore Emulator", () => {
  let emulatorEnv: IsolatedEmulatorEnv;
  let adminApp: App;
  let testEnv: RulesTestEnvironment;

  beforeAll(async () => {
    emulatorEnv = assertIsolatedEmulatorEnv();
    adminApp = initializeApp(
      { projectId: emulatorEnv.projectId },
      `indexes-admin-${Date.now()}`,
    );
    testEnv = await initializeTestEnvironment({
      projectId: emulatorEnv.projectId,
      firestore: {
        host: emulatorEnv.firestore.host,
        port: emulatorEnv.firestore.port,
        rules: fs.readFileSync(RULES_PATH, "utf8"),
      },
    });

    const db = getFirestore(adminApp);
    const t0 = Timestamp.fromDate(new Date("2026-12-18T08:00:00Z"));
    const t1 = Timestamp.fromDate(new Date("2026-12-18T09:00:00Z"));
    const t2 = Timestamp.fromDate(new Date("2026-12-18T10:00:00Z"));
    const t3 = Timestamp.fromDate(new Date("2026-12-18T11:00:00Z"));

    await Promise.all([
      db.doc(`staffMembers/${ORG_ID}_${STAFF_UID}`).set({
        orgId: ORG_ID,
        uid: STAFF_UID,
        joinedAt: t0,
      }),
      db.doc(`staffMembers/${ORG_ID}_${STAFF_UID_2}`).set({
        orgId: ORG_ID,
        uid: STAFF_UID_2,
        joinedAt: t1,
      }),
      db.doc("staffInvites/inv_idx_0001").set({
        orgId: ORG_ID,
        status: "pending",
        expiresAt: t1,
        createdAt: t0,
      }),
      db.doc("staffInvites/inv_idx_0002").set({
        orgId: ORG_ID,
        status: "pending",
        expiresAt: t3,
        createdAt: t2,
      }),
      db.doc(`queues/${QUEUE_ACTIVE_ID}`).set({
        orgId: ORG_ID,
        archived: false,
        assignedStaffUids: [STAFF_UID],
        createdAt: t0,
      }),
      db.doc(`queues/${QUEUE_ARCHIVED_ID}`).set({
        orgId: ORG_ID,
        archived: true,
        assignedStaffUids: [STAFF_UID],
        createdAt: t1,
      }),
      db.doc("tickets/tkt_idx_waiting_01").set({
        orgId: ORG_ID,
        queueId: QUEUE_ACTIVE_ID,
        sessionId: SESSION_ID,
        customerUid: CUSTOMER_UID,
        status: "waiting",
        sequenceNumber: 2,
        joinedAt: t1,
        servingStartedAt: null,
        finalizedAt: null,
      }),
      db.doc("tickets/tkt_idx_serving_02").set({
        orgId: ORG_ID,
        queueId: QUEUE_ACTIVE_ID,
        sessionId: SESSION_ID,
        customerUid: CUSTOMER_UID,
        status: "serving",
        sequenceNumber: 1,
        joinedAt: t0,
        servingStartedAt: t0,
        finalizedAt: null,
      }),
      db.doc("tickets/tkt_idx_completed_03").set({
        orgId: ORG_ID,
        queueId: QUEUE_ACTIVE_ID,
        sessionId: SESSION_ID,
        customerUid: CUSTOMER_UID,
        status: "completed",
        sequenceNumber: 3,
        joinedAt: t0,
        servingStartedAt: t1,
        finalizedAt: t2,
      }),
      db.doc("tickets/tkt_idx_missed_04").set({
        orgId: ORG_ID,
        queueId: QUEUE_ACTIVE_ID,
        sessionId: SESSION_ID,
        customerUid: CUSTOMER_UID,
        status: "missed",
        sequenceNumber: 4,
        joinedAt: t1,
        servingStartedAt: null,
        finalizedAt: t3,
      }),
      db.doc(`dailyQueueStats/${QUEUE_ACTIVE_ID}_2026-12-17`).set({
        orgId: ORG_ID,
        queueId: QUEUE_ACTIVE_ID,
        dateCairo: "2026-12-17",
      }),
      db.doc(`dailyQueueStats/${QUEUE_ACTIVE_ID}_2026-12-18`).set({
        orgId: ORG_ID,
        queueId: QUEUE_ACTIVE_ID,
        dateCairo: "2026-12-18",
      }),
      db.doc(`dailyQueueStats/${QUEUE_ARCHIVED_ID}_2026-12-18`).set({
        orgId: ORG_ID,
        queueId: QUEUE_ARCHIVED_ID,
        dateCairo: "2026-12-18",
      }),
      db.doc("reviews/rev_idx_0001").set({
        orgId: ORG_ID,
        queueId: QUEUE_ACTIVE_ID,
        rating: 5,
        createdAt: t0,
      }),
      db.doc("reviews/rev_idx_0002").set({
        orgId: ORG_ID,
        queueId: QUEUE_ACTIVE_ID,
        rating: 4,
        createdAt: t1,
      }),
      db.doc("reviews/rev_idx_0003").set({
        orgId: ORG_ID,
        queueId: QUEUE_ARCHIVED_ID,
        rating: 5,
        createdAt: t2,
      }),
    ]);
  });

  afterAll(async () => {
    if (adminApp) {
      const db = getFirestore(adminApp);
      await Promise.all(
        CREATED_DOCS.map(({ collection, id }) =>
          db
            .doc(`${collection}/${id}`)
            .delete()
            .catch(() => undefined),
        ),
      );
      await deleteApp(adminApp).catch(() => undefined);
    }
    if (testEnv) {
      await testEnv.cleanup();
    }
  });

  it("keeps Firestore Access Rules unchanged (closed-by-default for client reads)", async () => {
    const authedClient = testEnv.authenticatedContext(STAFF_UID).firestore();
    await assertFails(
      authedClient.collection("queues").where("orgId", "==", ORG_ID).get(),
    );
    await assertFails(
      authedClient
        .collection("tickets")
        .where("customerUid", "==", CUSTOMER_UID)
        .get(),
    );
  });

  it("executes all 16 client and background query shapes against synthetic data", async () => {
    const db = getFirestore(adminApp);
    const expiryCutoff = Timestamp.fromDate(new Date("2026-12-18T10:00:00Z"));
    const stuckCutoff = Timestamp.fromDate(new Date("2026-12-18T08:30:00Z"));

    // QR-06: staffMembers (orgId ASC, joinedAt DESC)
    const qr06 = await db
      .collection("staffMembers")
      .where("orgId", "==", ORG_ID)
      .orderBy("joinedAt", "desc")
      .get();
    expect(qr06.docs.map((d) => d.id)).toEqual([
      `${ORG_ID}_${STAFF_UID_2}`,
      `${ORG_ID}_${STAFF_UID}`,
    ]);

    // QR-08: staffInvites (orgId ASC, status ASC, createdAt DESC)
    const qr08 = await db
      .collection("staffInvites")
      .where("orgId", "==", ORG_ID)
      .where("status", "==", "pending")
      .orderBy("createdAt", "desc")
      .get();
    expect(qr08.docs.map((d) => d.id)).toEqual([
      "inv_idx_0002",
      "inv_idx_0001",
    ]);

    // QR-09 (EV-02 background): staffInvites (status ASC, expiresAt ASC)
    const qr09 = await db
      .collection("staffInvites")
      .where("status", "==", "pending")
      .where("expiresAt", "<=", expiryCutoff)
      .orderBy("expiresAt", "asc")
      .get();
    expect(qr09.docs.map((d) => d.id)).toEqual(["inv_idx_0001"]);

    // QR-13: queues (orgId ASC, archived ASC, createdAt ASC)
    const qr13 = await db
      .collection("queues")
      .where("orgId", "==", ORG_ID)
      .where("archived", "==", false)
      .orderBy("createdAt", "asc")
      .get();
    expect(qr13.docs.map((d) => d.id)).toEqual([QUEUE_ACTIVE_ID]);

    // QR-14: queues (orgId ASC, createdAt ASC)
    const qr14 = await db
      .collection("queues")
      .where("orgId", "==", ORG_ID)
      .orderBy("createdAt", "asc")
      .get();
    expect(qr14.docs.map((d) => d.id)).toEqual([
      QUEUE_ACTIVE_ID,
      QUEUE_ARCHIVED_ID,
    ]);

    // QR-15: queues (orgId ASC, archived ASC, assignedStaffUids CONTAINS, createdAt ASC)
    const qr15 = await db
      .collection("queues")
      .where("orgId", "==", ORG_ID)
      .where("archived", "==", false)
      .where("assignedStaffUids", "array-contains", STAFF_UID)
      .orderBy("createdAt", "asc")
      .get();
    expect(qr15.docs.map((d) => d.id)).toEqual([QUEUE_ACTIVE_ID]);

    // QR-21: tickets (customerUid ASC, status ASC, joinedAt ASC)
    const qr21 = await db
      .collection("tickets")
      .where("customerUid", "==", CUSTOMER_UID)
      .where("status", "in", ["waiting", "called", "serving"])
      .orderBy("joinedAt", "asc")
      .get();
    expect(qr21.docs.map((d) => d.id)).toEqual([
      "tkt_idx_serving_02",
      "tkt_idx_waiting_01",
    ]);

    // QR-22: tickets (customerUid ASC, status ASC, finalizedAt DESC)
    const qr22 = await db
      .collection("tickets")
      .where("customerUid", "==", CUSTOMER_UID)
      .where("status", "in", [
        "completed",
        "completed_auto_closed",
        "missed",
        "canceled",
      ])
      .orderBy("finalizedAt", "desc")
      .limit(20)
      .get();
    expect(qr22.docs.map((d) => d.id)).toEqual([
      "tkt_idx_missed_04",
      "tkt_idx_completed_03",
    ]);

    // QR-23 (client API-27 + background EV-02): tickets (orgId, queueId, sessionId, status, sequenceNumber ASC)
    const qr23 = await db
      .collection("tickets")
      .where("orgId", "==", ORG_ID)
      .where("queueId", "==", QUEUE_ACTIVE_ID)
      .where("sessionId", "==", SESSION_ID)
      .where("status", "in", ["waiting", "called", "serving", "missed"])
      .orderBy("sequenceNumber", "asc")
      .get();
    expect(qr23.docs.map((d) => d.id)).toEqual([
      "tkt_idx_serving_02",
      "tkt_idx_waiting_01",
      "tkt_idx_missed_04",
    ]);

    // QR-25 (EV-02 background): tickets (status ASC, servingStartedAt ASC)
    const qr25 = await db
      .collection("tickets")
      .where("status", "==", "serving")
      .where("servingStartedAt", "<=", stuckCutoff)
      .orderBy("servingStartedAt", "asc")
      .get();
    expect(qr25.docs.map((d) => d.id)).toEqual(["tkt_idx_serving_02"]);

    // QR-30: dailyQueueStats (orgId ASC, dateCairo ASC)
    const qr30 = await db
      .collection("dailyQueueStats")
      .where("orgId", "==", ORG_ID)
      .where("dateCairo", ">=", "2026-12-17")
      .where("dateCairo", "<=", "2026-12-18")
      .orderBy("dateCairo", "asc")
      .get();
    expect(qr30.docs.map((d) => d.id)).toEqual([
      `${QUEUE_ACTIVE_ID}_2026-12-17`,
      `${QUEUE_ACTIVE_ID}_2026-12-18`,
      `${QUEUE_ARCHIVED_ID}_2026-12-18`,
    ]);

    // QR-31: dailyQueueStats (orgId ASC, queueId ASC, dateCairo ASC)
    const qr31 = await db
      .collection("dailyQueueStats")
      .where("orgId", "==", ORG_ID)
      .where("queueId", "==", QUEUE_ACTIVE_ID)
      .where("dateCairo", ">=", "2026-12-17")
      .where("dateCairo", "<=", "2026-12-18")
      .orderBy("dateCairo", "asc")
      .get();
    expect(qr31.docs.map((d) => d.id)).toEqual([
      `${QUEUE_ACTIVE_ID}_2026-12-17`,
      `${QUEUE_ACTIVE_ID}_2026-12-18`,
    ]);

    // QR-35: reviews (orgId ASC, createdAt DESC)
    const qr35 = await db
      .collection("reviews")
      .where("orgId", "==", ORG_ID)
      .orderBy("createdAt", "desc")
      .limit(20)
      .get();
    expect(qr35.docs.map((d) => d.id)).toEqual([
      "rev_idx_0003",
      "rev_idx_0002",
      "rev_idx_0001",
    ]);

    // QR-36: reviews (orgId ASC, queueId ASC, createdAt DESC)
    const qr36 = await db
      .collection("reviews")
      .where("orgId", "==", ORG_ID)
      .where("queueId", "==", QUEUE_ACTIVE_ID)
      .orderBy("createdAt", "desc")
      .limit(20)
      .get();
    expect(qr36.docs.map((d) => d.id)).toEqual([
      "rev_idx_0002",
      "rev_idx_0001",
    ]);

    // QR-37: reviews (orgId ASC, rating ASC, createdAt DESC)
    const qr37 = await db
      .collection("reviews")
      .where("orgId", "==", ORG_ID)
      .where("rating", "==", 5)
      .orderBy("createdAt", "desc")
      .limit(20)
      .get();
    expect(qr37.docs.map((d) => d.id)).toEqual([
      "rev_idx_0003",
      "rev_idx_0001",
    ]);

    // QR-38: reviews (orgId ASC, queueId ASC, rating ASC, createdAt DESC)
    const qr38 = await db
      .collection("reviews")
      .where("orgId", "==", ORG_ID)
      .where("queueId", "==", QUEUE_ACTIVE_ID)
      .where("rating", "==", 5)
      .orderBy("createdAt", "desc")
      .limit(20)
      .get();
    expect(qr38.docs.map((d) => d.id)).toEqual(["rev_idx_0001"]);

    // Verify no cross-org leakage when querying another orgId.
    const emptyOtherOrg = await db
      .collection("reviews")
      .where("orgId", "==", OTHER_ORG_ID)
      .orderBy("createdAt", "desc")
      .get();
    expect(emptyOtherOrg.empty).toBe(true);
  });
});
