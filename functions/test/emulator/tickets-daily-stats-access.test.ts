import fs from "node:fs";
import path from "node:path";
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
  type RulesTestContext,
  type RulesTestEnvironment,
} from "@firebase/rules-unit-testing";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { assertIsolatedEmulatorEnv, type IsolatedEmulatorEnv } from "./guard";

const RULES_PATH = path.resolve(__dirname, "../../../firebase/firestore.rules");

const ORG_A_ID = "org_td_a_1122334455";
const ORG_B_ID = "org_td_b_1122334455";
const QUEUE_A_ASSIGNED_ID = "que_td_a_assigned01";
const QUEUE_A_UNASSIGNED_ID = "que_td_a_unassign02";
const QUEUE_A_ARCHIVED_ID = "que_td_a_archived03";
const QUEUE_A_CLOSED_ID = "que_td_a_closed0004";
const QUEUE_A_NO_UNDERSCORE_ID = "queTdNoUnderscore01";
const QUEUE_B_ID = "que_td_b_active0001";

const SESSION_A_CURRENT = "ses_20261218_02";
const SESSION_A_STALE = "ses_20261218_01";
const SESSION_B_CURRENT = "ses_20261218_b1";

const CUSTOMER_A_UID = "usr_td_customer_a";
const CUSTOMER_B_UID = "usr_td_customer_b";
const ASSIGNED_STAFF_UID = "usr_td_staff_assigned";
const PEER_STAFF_UID = "usr_td_staff_peer";
const UNASSIGNED_STAFF_UID = "usr_td_staff_unassigned";
const ADMIN_A_UID = "usr_td_admin_a";
const ADMIN_B_UID = "usr_td_admin_b";
const PRE_ROLE_UID = "usr_td_prerole";

const T_HIST_1 = new Date("2026-12-16T10:00:00Z");
const T_HIST_2 = new Date("2026-12-17T11:00:00Z");
const T_HIST_3 = new Date("2026-12-18T07:30:00Z");
const T_ACTIVE_1 = new Date("2026-12-18T08:00:00Z");
const T_ACTIVE_2 = new Date("2026-12-18T08:15:00Z");
const T_ORG_CREATED = new Date("2026-12-15T08:00:00Z");
const T_PURGE_ONE_YEAR = new Date("2027-12-18T22:00:00Z");

const CAIRO_SPRING_DST_DATE = "2026-04-24";
const CAIRO_FALL_DST_DATE = "2026-10-29";
const CAIRO_WINTER_HIST_DATE = "2026-12-17";
const CAIRO_TODAY_DATE = "2026-12-18";

function computeNextCairoMidnightUtc(dateCairo: string): Date {
  const [yearStr, monthStr, dayStr] = dateCairo.split("-");
  const nextUtcDay = new Date(
    Date.UTC(Number(yearStr), Number(monthStr) - 1, Number(dayStr) + 1),
  );
  const nextDateStr = nextUtcDay.toISOString().slice(0, 10);
  const cairoFormatter = new Intl.DateTimeFormat("en-CA", {
    timeZone: "Africa/Cairo",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  });

  // Search UTC hours around 20:00..23:00 on dateCairo to find the exact UTC instant
  // when Africa/Cairo calendar date rolls to nextDateStr (handles spring-forward
  // where 00:00 is skipped and transitions straight to 01:00 EEST).
  for (const utcHour of [20, 21, 22, 23]) {
    const candidate = new Date(
      `${dateCairo}T${String(utcHour).padStart(2, "0")}:00:00Z`,
    );
    const parts = cairoFormatter.formatToParts(candidate);
    const getPart = (type: string) =>
      parts.find((part) => part.type === type)?.value ?? "";
    const formattedDate = `${getPart("year")}-${getPart("month")}-${getPart("day")}`;
    if (formattedDate === nextDateStr) {
      return candidate;
    }
  }
  throw new Error(`Unable to resolve next Cairo midnight for ${dateCairo}`);
}

function buildDailyStatsFixture(overrides: {
  readonly orgId: string;
  readonly queueId: string;
  readonly dateCairo: string;
  readonly staffReadableUntil: Date;
  readonly updatedAt: Date;
}): Record<string, unknown> {
  return {
    orgId: overrides.orgId,
    queueId: overrides.queueId,
    dateCairo: overrides.dateCairo,
    completedCount: 4,
    autoClosedCount: 1,
    missedCount: 1,
    canceledCount: 0,
    totalWaitSeconds: 600,
    waitSampleCount: 5,
    totalValidServiceSeconds: 900,
    validServiceSampleCount: 4,
    hourlyCounts: { "09": 5 },
    staffReadableUntil: overrides.staffReadableUntil,
    purgeAt: T_PURGE_ONE_YEAR,
    updatedAt: overrides.updatedAt,
  };
}

const TKT_CUST_A_WAITING = "tkt_td_ca_wait_01";
const TKT_CUST_A_SERVING = "tkt_td_ca_serv_02";
const TKT_CUST_A_HIST_COMPLETED = "tkt_td_ca_hist_01";
const TKT_CUST_A_HIST_AUTOCLOSED = "tkt_td_ca_hist_02";
const TKT_CUST_A_HIST_ARCHIVED_QUEUE = "tkt_td_ca_hist_03";
const TKT_CUST_A_HIST_ORG_B = "tkt_td_ca_hist_04";
const TKT_CUST_B_WAITING = "tkt_td_cb_wait_01";
const TKT_WALKIN_CURRENT = "tkt_td_walkin_cur";
const TKT_ANONYMIZED_HIST = "tkt_td_anon_hist01";
const TKT_STAFF_CALLED_CURRENT = "tkt_td_called_cur";
const TKT_CLOSED_QUEUE_STALE = "tkt_td_closed_q01";
const TKT_ORG_B_WALKIN = "tkt_td_orgb_walk1";

function queryActiveSessionTickets(
  ctx: RulesTestContext,
  orgId: string,
  queueId: string,
  sessionId: string,
) {
  return ctx
    .firestore()
    .collection("tickets")
    .where("orgId", "==", orgId)
    .where("queueId", "==", queueId)
    .where("sessionId", "==", sessionId)
    .where("status", "in", ["waiting", "called", "serving", "missed"])
    .orderBy("sequenceNumber", "asc")
    .get();
}

interface ActorSet {
  readonly unauthenticated: RulesTestContext;
  readonly customerA: RulesTestContext;
  readonly customerB: RulesTestContext;
  readonly assignedStaff: RulesTestContext;
  readonly unassignedStaff: RulesTestContext;
  readonly adminA: RulesTestContext;
  readonly adminB: RulesTestContext;
  readonly preRoleCaller: RulesTestContext;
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
    preRoleCaller: testEnv.authenticatedContext(PRE_ROLE_UID, {}),
  };
}

function buildQueueFixture(overrides: {
  readonly queueId: string;
  readonly orgId: string;
  readonly prefix: string;
  readonly fallbackCode: string;
  readonly status: "open" | "closed";
  readonly archived: boolean;
  readonly currentSessionId: string | null;
  readonly assignedStaffUids: readonly string[];
}): Record<string, unknown> {
  return {
    queueId: overrides.queueId,
    orgId: overrides.orgId,
    nameAr: "شباك تجريبي",
    nameEn: "Synthetic Window",
    prefix: overrides.prefix,
    fallbackCode: overrides.fallbackCode,
    qrUrl: `https://dawr-staging.web.app/q/${overrides.fallbackCode}`,
    status: overrides.status,
    archived: overrides.archived,
    defaultServiceMinutes: 5,
    alertThreshold: 2,
    graceTimerMinutes: 3,
    capacityCap: 100,
    effectiveAvgServiceMinutes: 5,
    currentSessionId: overrides.currentSessionId,
    assignedStaffUids: [...overrides.assignedStaffUids],
    rollingValidServiceSeconds: [],
    lastSequenceNumber: 2,
    countedSessionTickets: 2,
    activeTicketId: null,
    activeTicketNumber: null,
    activeTicketStatus: null,
    createdAt: T_ORG_CREATED,
    updatedAt: T_ACTIVE_1,
  };
}

function buildTicketFixture(overrides: {
  readonly ticketId: string;
  readonly queueId: string;
  readonly orgId: string;
  readonly sessionId: string;
  readonly ticketNumber: string;
  readonly sequenceNumber: number;
  readonly isWalkIn: boolean;
  readonly customerUid: string | null;
  readonly displayLabel: string | null;
  readonly status:
    | "waiting"
    | "called"
    | "serving"
    | "completed"
    | "completed_auto_closed"
    | "missed"
    | "canceled";
  readonly joinedAt: Date;
  readonly finalizedAt: Date | null;
}): Record<string, unknown> {
  return {
    ticketId: overrides.ticketId,
    queueId: overrides.queueId,
    orgId: overrides.orgId,
    sessionId: overrides.sessionId,
    orgNameAr: "عيادة النيل",
    orgNameEn: "Nile Clinic",
    queueNameAr: "شباك أ",
    queueNameEn: "Window A",
    ticketNumber: overrides.ticketNumber,
    sequenceNumber: overrides.sequenceNumber,
    isWalkIn: overrides.isWalkIn,
    customerUid: overrides.customerUid,
    displayLabel: overrides.displayLabel,
    status: overrides.status,
    joinedAt: overrides.joinedAt,
    calledAt: null,
    graceExpiresAt: null,
    servingStartedAt: null,
    completedAt:
      overrides.status === "completed" ||
      overrides.status === "completed_auto_closed"
        ? overrides.finalizedAt
        : null,
    finalizedAt: overrides.finalizedAt,
    waitDurationSeconds: overrides.finalizedAt ? 120 : null,
    serviceDurationSeconds: overrides.status === "completed" ? 240 : null,
    reviewed: false,
    callNonce: null,
    approachingAlertSent: false,
    statsDateCairo: "2026-12-18",
    purgeAt: overrides.finalizedAt ? T_PURGE_ONE_YEAR : null,
  };
}

async function seedTicketsAndStatsFixtures(
  testEnv: RulesTestEnvironment,
): Promise<void> {
  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();

    await db.doc(`organizations/${ORG_A_ID}`).set({
      orgId: ORG_A_ID,
      nameAr: "عيادة النيل",
      nameEn: "Nile Clinic",
      category: "clinic",
      adminUid: ADMIN_A_UID,
      activeQueueCount: 3,
      staffCount: 2,
      activePrefixes: { A: QUEUE_A_ASSIGNED_ID },
      deletedAt: null,
      purgeChildrenAt: null,
      createdAt: T_ORG_CREATED,
      updatedAt: T_ORG_CREATED,
    });

    await db.doc(`organizations/${ORG_B_ID}`).set({
      orgId: ORG_B_ID,
      nameAr: "مركز القاهرة",
      nameEn: "Cairo Center",
      category: "service_center",
      adminUid: ADMIN_B_UID,
      activeQueueCount: 1,
      staffCount: 0,
      activePrefixes: { B: QUEUE_B_ID },
      deletedAt: null,
      purgeChildrenAt: null,
      createdAt: T_ORG_CREATED,
      updatedAt: T_ORG_CREATED,
    });

    await db.doc(`staffMembers/${ORG_A_ID}_${ASSIGNED_STAFF_UID}`).set({
      orgId: ORG_A_ID,
      uid: ASSIGNED_STAFF_UID,
      displayName: "Assigned Staff",
      memberRole: "staff",
      assignedQueueIds: [QUEUE_A_ASSIGNED_ID, QUEUE_A_CLOSED_ID],
      joinedAt: T_ORG_CREATED,
      updatedAt: T_ORG_CREATED,
    });

    const queues = [
      buildQueueFixture({
        queueId: QUEUE_A_ASSIGNED_ID,
        orgId: ORG_A_ID,
        prefix: "A",
        fallbackCode: "TD7M4P",
        status: "open",
        archived: false,
        currentSessionId: SESSION_A_CURRENT,
        assignedStaffUids: [ASSIGNED_STAFF_UID],
      }),
      buildQueueFixture({
        queueId: QUEUE_A_UNASSIGNED_ID,
        orgId: ORG_A_ID,
        prefix: "U",
        fallbackCode: "TD8N5Q",
        status: "open",
        archived: false,
        currentSessionId: SESSION_A_CURRENT,
        assignedStaffUids: [PEER_STAFF_UID],
      }),
      buildQueueFixture({
        queueId: QUEUE_A_ARCHIVED_ID,
        orgId: ORG_A_ID,
        prefix: "Z",
        fallbackCode: "TD9R7W",
        status: "closed",
        archived: true,
        currentSessionId: null,
        assignedStaffUids: [ASSIGNED_STAFF_UID],
      }),
      buildQueueFixture({
        queueId: QUEUE_A_CLOSED_ID,
        orgId: ORG_A_ID,
        prefix: "C",
        fallbackCode: "TD2K8X",
        status: "closed",
        archived: false,
        currentSessionId: null,
        assignedStaffUids: [ASSIGNED_STAFF_UID],
      }),
      buildQueueFixture({
        queueId: QUEUE_A_NO_UNDERSCORE_ID,
        orgId: ORG_A_ID,
        prefix: "N",
        fallbackCode: "TD5V3L",
        status: "open",
        archived: false,
        currentSessionId: SESSION_A_CURRENT,
        assignedStaffUids: [ASSIGNED_STAFF_UID],
      }),
      buildQueueFixture({
        queueId: QUEUE_B_ID,
        orgId: ORG_B_ID,
        prefix: "B",
        fallbackCode: "TD4B9M",
        status: "open",
        archived: false,
        currentSessionId: SESSION_B_CURRENT,
        assignedStaffUids: [CUSTOMER_A_UID],
      }),
    ];

    for (const queue of queues) {
      await db.doc(`queues/${queue["queueId"] as string}`).set(queue);
    }

    const tickets = [
      buildTicketFixture({
        ticketId: TKT_CUST_A_WAITING,
        queueId: QUEUE_A_ASSIGNED_ID,
        orgId: ORG_A_ID,
        sessionId: SESSION_A_CURRENT,
        ticketNumber: "A-001",
        sequenceNumber: 1,
        isWalkIn: false,
        customerUid: CUSTOMER_A_UID,
        displayLabel: "Customer A",
        status: "waiting",
        joinedAt: T_ACTIVE_1,
        finalizedAt: null,
      }),
      buildTicketFixture({
        ticketId: TKT_CUST_A_SERVING,
        queueId: QUEUE_A_UNASSIGNED_ID,
        orgId: ORG_A_ID,
        sessionId: SESSION_A_CURRENT,
        ticketNumber: "U-001",
        sequenceNumber: 1,
        isWalkIn: false,
        customerUid: CUSTOMER_A_UID,
        displayLabel: "Customer A",
        status: "serving",
        joinedAt: T_ACTIVE_2,
        finalizedAt: null,
      }),
      buildTicketFixture({
        ticketId: TKT_CUST_A_HIST_COMPLETED,
        queueId: QUEUE_A_ASSIGNED_ID,
        orgId: ORG_A_ID,
        sessionId: SESSION_A_STALE,
        ticketNumber: "A-002",
        sequenceNumber: 2,
        isWalkIn: false,
        customerUid: CUSTOMER_A_UID,
        displayLabel: "Customer A",
        status: "completed",
        joinedAt: T_HIST_1,
        finalizedAt: T_HIST_1,
      }),
      buildTicketFixture({
        ticketId: TKT_CUST_A_HIST_AUTOCLOSED,
        queueId: QUEUE_A_ASSIGNED_ID,
        orgId: ORG_A_ID,
        sessionId: SESSION_A_STALE,
        ticketNumber: "A-003",
        sequenceNumber: 3,
        isWalkIn: false,
        customerUid: CUSTOMER_A_UID,
        displayLabel: "Customer A",
        status: "completed_auto_closed",
        joinedAt: T_HIST_2,
        finalizedAt: T_HIST_2,
      }),
      buildTicketFixture({
        ticketId: TKT_CUST_A_HIST_ARCHIVED_QUEUE,
        queueId: QUEUE_A_ARCHIVED_ID,
        orgId: ORG_A_ID,
        sessionId: SESSION_A_STALE,
        ticketNumber: "Z-001",
        sequenceNumber: 1,
        isWalkIn: false,
        customerUid: CUSTOMER_A_UID,
        displayLabel: "Customer A",
        status: "missed",
        joinedAt: T_HIST_3,
        finalizedAt: T_HIST_3,
      }),
      buildTicketFixture({
        ticketId: TKT_CUST_A_HIST_ORG_B,
        queueId: QUEUE_B_ID,
        orgId: ORG_B_ID,
        sessionId: SESSION_B_CURRENT,
        ticketNumber: "B-001",
        sequenceNumber: 1,
        isWalkIn: false,
        customerUid: CUSTOMER_A_UID,
        displayLabel: "Customer A",
        status: "canceled",
        joinedAt: T_HIST_2,
        finalizedAt: new Date("2026-12-17T12:00:00Z"),
      }),
      buildTicketFixture({
        ticketId: TKT_CUST_B_WAITING,
        queueId: QUEUE_A_ASSIGNED_ID,
        orgId: ORG_A_ID,
        sessionId: SESSION_A_CURRENT,
        ticketNumber: "A-004",
        sequenceNumber: 4,
        isWalkIn: false,
        customerUid: CUSTOMER_B_UID,
        displayLabel: "Customer B",
        status: "waiting",
        joinedAt: T_ACTIVE_2,
        finalizedAt: null,
      }),
      buildTicketFixture({
        ticketId: TKT_WALKIN_CURRENT,
        queueId: QUEUE_A_ASSIGNED_ID,
        orgId: ORG_A_ID,
        sessionId: SESSION_A_CURRENT,
        ticketNumber: "A-005",
        sequenceNumber: 5,
        isWalkIn: true,
        customerUid: null,
        displayLabel: "Walk-in Guest",
        status: "missed",
        joinedAt: T_ACTIVE_2,
        finalizedAt: T_ACTIVE_2,
      }),
      buildTicketFixture({
        ticketId: TKT_ANONYMIZED_HIST,
        queueId: QUEUE_A_ASSIGNED_ID,
        orgId: ORG_A_ID,
        sessionId: SESSION_A_STALE,
        ticketNumber: "A-006",
        sequenceNumber: 6,
        isWalkIn: false,
        customerUid: null,
        displayLabel: "Deleted User",
        status: "completed",
        joinedAt: T_HIST_1,
        finalizedAt: T_HIST_1,
      }),
      buildTicketFixture({
        ticketId: TKT_STAFF_CALLED_CURRENT,
        queueId: QUEUE_A_ASSIGNED_ID,
        orgId: ORG_A_ID,
        sessionId: SESSION_A_CURRENT,
        ticketNumber: "A-003",
        sequenceNumber: 3,
        isWalkIn: false,
        customerUid: CUSTOMER_B_UID,
        displayLabel: "Customer B",
        status: "called",
        joinedAt: T_ACTIVE_2,
        finalizedAt: null,
      }),
      buildTicketFixture({
        ticketId: TKT_CLOSED_QUEUE_STALE,
        queueId: QUEUE_A_CLOSED_ID,
        orgId: ORG_A_ID,
        sessionId: SESSION_A_STALE,
        ticketNumber: "C-001",
        sequenceNumber: 1,
        isWalkIn: true,
        customerUid: null,
        displayLabel: "Closed Queue Ticket",
        status: "waiting",
        joinedAt: T_HIST_2,
        finalizedAt: null,
      }),
      buildTicketFixture({
        ticketId: TKT_ORG_B_WALKIN,
        queueId: QUEUE_B_ID,
        orgId: ORG_B_ID,
        sessionId: SESSION_B_CURRENT,
        ticketNumber: "B-002",
        sequenceNumber: 2,
        isWalkIn: true,
        customerUid: null,
        displayLabel: "Org B Walkin",
        status: "waiting",
        joinedAt: T_ACTIVE_1,
        finalizedAt: null,
      }),
    ];

    for (const ticket of tickets) {
      await db.doc(`tickets/${ticket["ticketId"] as string}`).set(ticket);
    }

    const nowMs = Date.now();
    const dailyStatsEntries: ReadonlyArray<
      readonly [string, Record<string, unknown>]
    > = [
      [
        `${QUEUE_A_ASSIGNED_ID}_${CAIRO_SPRING_DST_DATE}`,
        buildDailyStatsFixture({
          orgId: ORG_A_ID,
          queueId: QUEUE_A_ASSIGNED_ID,
          dateCairo: CAIRO_SPRING_DST_DATE,
          staffReadableUntil: computeNextCairoMidnightUtc(CAIRO_SPRING_DST_DATE),
          updatedAt: new Date("2026-04-24T12:00:00Z"),
        }),
      ],
      [
        `${QUEUE_A_ASSIGNED_ID}_${CAIRO_FALL_DST_DATE}`,
        buildDailyStatsFixture({
          orgId: ORG_A_ID,
          queueId: QUEUE_A_ASSIGNED_ID,
          dateCairo: CAIRO_FALL_DST_DATE,
          staffReadableUntil: computeNextCairoMidnightUtc(CAIRO_FALL_DST_DATE),
          updatedAt: new Date("2026-10-29T12:00:00Z"),
        }),
      ],
      [
        `${QUEUE_A_ASSIGNED_ID}_${CAIRO_WINTER_HIST_DATE}`,
        buildDailyStatsFixture({
          orgId: ORG_A_ID,
          queueId: QUEUE_A_ASSIGNED_ID,
          dateCairo: CAIRO_WINTER_HIST_DATE,
          staffReadableUntil: new Date(nowMs - 60_000),
          updatedAt: T_HIST_2,
        }),
      ],
      [
        `${QUEUE_A_ASSIGNED_ID}_${CAIRO_TODAY_DATE}`,
        buildDailyStatsFixture({
          orgId: ORG_A_ID,
          queueId: QUEUE_A_ASSIGNED_ID,
          dateCairo: CAIRO_TODAY_DATE,
          staffReadableUntil: new Date(nowMs + 120_000),
          updatedAt: new Date(nowMs - 60_000),
        }),
      ],
      [
        `${QUEUE_A_UNASSIGNED_ID}_${CAIRO_TODAY_DATE}`,
        buildDailyStatsFixture({
          orgId: ORG_A_ID,
          queueId: QUEUE_A_UNASSIGNED_ID,
          dateCairo: CAIRO_TODAY_DATE,
          staffReadableUntil: new Date(nowMs + 120_000),
          updatedAt: new Date(nowMs - 60_000),
        }),
      ],
      [
        `${QUEUE_A_ARCHIVED_ID}_${CAIRO_WINTER_HIST_DATE}`,
        buildDailyStatsFixture({
          orgId: ORG_A_ID,
          queueId: QUEUE_A_ARCHIVED_ID,
          dateCairo: CAIRO_WINTER_HIST_DATE,
          staffReadableUntil: new Date(nowMs + 120_000),
          updatedAt: T_HIST_2,
        }),
      ],
      [
        `${QUEUE_B_ID}_${CAIRO_TODAY_DATE}`,
        buildDailyStatsFixture({
          orgId: ORG_B_ID,
          queueId: QUEUE_B_ID,
          dateCairo: CAIRO_TODAY_DATE,
          staffReadableUntil: new Date(nowMs + 120_000),
          updatedAt: new Date(nowMs - 60_000),
        }),
      ],
    ];

    for (const [docId, stats] of dailyStatsEntries) {
      await db.doc(`dailyQueueStats/${docId}`).set(stats);
    }
  });
}

describe("DB-10 Tickets and DB-12 Daily Queue Stats Access Rules (SPEC-1.2.5)", () => {
  let emulatorEnv: IsolatedEmulatorEnv;
  let testEnv: RulesTestEnvironment;
  let actors: ActorSet;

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

    actors = createActors(testEnv);
  });

  beforeEach(async () => {
    await testEnv.clearFirestore();
    await seedTicketsAndStatsFixtures(testEnv);
  });

  afterAll(async () => {
    if (testEnv) {
      await testEnv.clearFirestore().catch(() => undefined);
      await testEnv.cleanup().catch(() => undefined);
    }
  });

  describe("DB-10 Customer reads (API-23 active Tickets, API-28 paginated History)", () => {
    it("allows Customers to get and query only their own active Tickets and paginated History while denying cross-Customer, walk-in, anonymized, forged, and unsafe queries", async () => {
      const custADb = actors.customerA.firestore();
      const custBDb = actors.customerB.firestore();

      // Own get succeeds across active, finalized, archived Queue, and Org B history
      await assertSucceeds(custADb.doc(`tickets/${TKT_CUST_A_WAITING}`).get());
      await assertSucceeds(custADb.doc(`tickets/${TKT_CUST_A_SERVING}`).get());
      await assertSucceeds(
        custADb.doc(`tickets/${TKT_CUST_A_HIST_COMPLETED}`).get(),
      );
      await assertSucceeds(
        custADb.doc(`tickets/${TKT_CUST_A_HIST_ARCHIVED_QUEUE}`).get(),
      );
      await assertSucceeds(custBDb.doc(`tickets/${TKT_CUST_B_WAITING}`).get());

      // API-23 / QR-21: active Tickets sorted ascending by joinedAt
      const qr21 = await assertSucceeds(
        custADb
          .collection("tickets")
          .where("customerUid", "==", CUSTOMER_A_UID)
          .where("status", "in", ["waiting", "called", "serving"])
          .orderBy("joinedAt", "asc")
          .get(),
      );
      expect(qr21.docs.map((doc) => doc.id)).toEqual([
        TKT_CUST_A_WAITING,
        TKT_CUST_A_SERVING,
      ]);

      // API-28 / QR-22: cursor-paginated finalized History sorted descending by finalizedAt
      const historyPage1 = await assertSucceeds(
        custADb
          .collection("tickets")
          .where("customerUid", "==", CUSTOMER_A_UID)
          .where("status", "in", [
            "completed",
            "completed_auto_closed",
            "missed",
            "canceled",
          ])
          .orderBy("finalizedAt", "desc")
          .limit(2)
          .get(),
      );
      expect(historyPage1.docs.map((doc) => doc.id)).toEqual([
        TKT_CUST_A_HIST_ARCHIVED_QUEUE,
        TKT_CUST_A_HIST_ORG_B,
      ]);

      const lastDocPage1 = historyPage1.docs[historyPage1.docs.length - 1];
      expect(lastDocPage1).toBeDefined();
      const historyPage2 = await assertSucceeds(
        custADb
          .collection("tickets")
          .where("customerUid", "==", CUSTOMER_A_UID)
          .where("status", "in", [
            "completed",
            "completed_auto_closed",
            "missed",
            "canceled",
          ])
          .orderBy("finalizedAt", "desc")
          .startAfter(lastDocPage1)
          .limit(2)
          .get(),
      );
      expect(historyPage2.docs.map((doc) => doc.id)).toEqual([
        TKT_CUST_A_HIST_AUTOCLOSED,
        TKT_CUST_A_HIST_COMPLETED,
      ]);

      // Customer keeps reading own History even after Org soft-delete (R-20)
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        await ctx.firestore().doc(`organizations/${ORG_B_ID}`).update({
          deletedAt: T_ACTIVE_2,
        });
      });
      await assertSucceeds(
        custADb.doc(`tickets/${TKT_CUST_A_HIST_ORG_B}`).get(),
      );

      // Cross-Customer, walk-in, anonymized, and missing Ticket gets denied
      await assertFails(custADb.doc(`tickets/${TKT_CUST_B_WAITING}`).get());
      await assertFails(custADb.doc(`tickets/${TKT_WALKIN_CURRENT}`).get());
      await assertFails(custADb.doc(`tickets/${TKT_ANONYMIZED_HIST}`).get());
      await assertFails(custADb.doc("tickets/tkt_missing_nonexistent").get());

      // Customer A forged into QUEUE_B_ID.assignedStaffUids still cannot read Org B non-owned docs or run Org queries
      await assertFails(
        custADb
          .collection("tickets")
          .where("orgId", "==", ORG_B_ID)
          .where("queueId", "==", QUEUE_B_ID)
          .where("sessionId", "==", SESSION_B_CURRENT)
          .get(),
      );

      // Unsafe Customer queries (unfiltered, wrong customerUid, pre-role, unauthenticated) denied
      await assertFails(custADb.collection("tickets").get());
      await assertFails(
        custADb
          .collection("tickets")
          .where("customerUid", "==", CUSTOMER_B_UID)
          .where("status", "in", ["waiting", "called", "serving"])
          .orderBy("joinedAt", "asc")
          .get(),
      );
      await assertFails(
        actors.preRoleCaller
          .firestore()
          .doc(`tickets/${TKT_CUST_A_WAITING}`)
          .get(),
      );
      await assertFails(
        actors.unauthenticated
          .firestore()
          .doc(`tickets/${TKT_CUST_A_WAITING}`)
          .get(),
      );
    });
  });

  describe("DB-10 Admin and Staff reads (API-27 active session, cross-Org, revocation)", () => {
    it("allows active Organization Admins to get and list Org Tickets across Queues and sessions while denying cross-Org, unfiltered, and deleted-Org access", async () => {
      const adminADb = actors.adminA.firestore();
      const adminBDb = actors.adminB.firestore();

      // Active Admin A reads active, walk-in, anonymized, stale-session, and archived-Queue Org A Tickets
      await assertSucceeds(adminADb.doc(`tickets/${TKT_CUST_A_WAITING}`).get());
      await assertSucceeds(adminADb.doc(`tickets/${TKT_WALKIN_CURRENT}`).get());
      await assertSucceeds(adminADb.doc(`tickets/${TKT_ANONYMIZED_HIST}`).get());
      await assertSucceeds(
        adminADb.doc(`tickets/${TKT_CUST_A_HIST_ARCHIVED_QUEUE}`).get(),
      );

      // Admin A can run API-27 QR-23 on any Org A Queue (including unassigned Queue)
      const adminQr23 = await assertSucceeds(
        queryActiveSessionTickets(
          actors.adminA,
          ORG_A_ID,
          QUEUE_A_ASSIGNED_ID,
          SESSION_A_CURRENT,
        ),
      );
      expect(adminQr23.docs.map((doc) => doc.id)).toEqual([
        TKT_CUST_A_WAITING,
        TKT_STAFF_CALLED_CURRENT,
        TKT_CUST_B_WAITING,
        TKT_WALKIN_CURRENT,
      ]);
      const adminUnassignedQr23 = await assertSucceeds(
        queryActiveSessionTickets(
          actors.adminA,
          ORG_A_ID,
          QUEUE_A_UNASSIGNED_ID,
          SESSION_A_CURRENT,
        ),
      );
      expect(adminUnassignedQr23.docs.map((doc) => doc.id)).toEqual([
        TKT_CUST_A_SERVING,
      ]);

      // Admin A can query Org A Tickets across Queues/sessions
      const orgWide = await assertSucceeds(
        adminADb.collection("tickets").where("orgId", "==", ORG_A_ID).get(),
      );
      expect(orgWide.size).toBeGreaterThanOrEqual(8);

      // Cross-Org and unfiltered queries denied
      await assertFails(adminADb.doc(`tickets/${TKT_ORG_B_WALKIN}`).get());
      await assertFails(adminBDb.doc(`tickets/${TKT_CUST_A_WAITING}`).get());
      await assertFails(
        queryActiveSessionTickets(
          actors.adminA,
          ORG_B_ID,
          QUEUE_B_ID,
          SESSION_B_CURRENT,
        ),
      );
      await assertFails(adminADb.collection("tickets").get());
    });

    it("restricts Staff DB-10 access to assigned unarchived Queue current session (API-27) and rejects stale sessions, wrong Queues, unsafe queries, and non-provider actors", async () => {
      const staffDb = actors.assignedStaff.firestore();

      // Assigned Staff can get active session Tickets (app & walk-in, including missed for Recall)
      const waitSnap = await assertSucceeds(
        staffDb.doc(`tickets/${TKT_CUST_A_WAITING}`).get(),
      );
      expect(waitSnap.data()).not.toHaveProperty("email");
      expect(waitSnap.data()).not.toHaveProperty("fcmToken");
      await assertSucceeds(
        staffDb.doc(`tickets/${TKT_STAFF_CALLED_CURRENT}`).get(),
      );
      await assertSucceeds(staffDb.doc(`tickets/${TKT_WALKIN_CURRENT}`).get());

      // API-27 / QR-23 query succeeds for assigned unarchived Queue current session
      const staffQr23 = await assertSucceeds(
        queryActiveSessionTickets(
          actors.assignedStaff,
          ORG_A_ID,
          QUEUE_A_ASSIGNED_ID,
          SESSION_A_CURRENT,
        ),
      );
      expect(staffQr23.docs.map((doc) => doc.id)).toEqual([
        TKT_CUST_A_WAITING,
        TKT_STAFF_CALLED_CURRENT,
        TKT_CUST_B_WAITING,
        TKT_WALKIN_CURRENT,
      ]);

      // Reject stale session, unassigned Queue, archived Queue, closed Queue, cross-Org
      await assertFails(
        staffDb.doc(`tickets/${TKT_CUST_A_HIST_COMPLETED}`).get(),
      );
      await assertFails(staffDb.doc(`tickets/${TKT_ANONYMIZED_HIST}`).get());
      await assertFails(
        queryActiveSessionTickets(
          actors.assignedStaff,
          ORG_A_ID,
          QUEUE_A_ASSIGNED_ID,
          SESSION_A_STALE,
        ),
      );
      await assertFails(staffDb.doc(`tickets/${TKT_CUST_A_SERVING}`).get());
      await assertFails(
        queryActiveSessionTickets(
          actors.assignedStaff,
          ORG_A_ID,
          QUEUE_A_UNASSIGNED_ID,
          SESSION_A_CURRENT,
        ),
      );
      await assertFails(
        staffDb.doc(`tickets/${TKT_CUST_A_HIST_ARCHIVED_QUEUE}`).get(),
      );
      await assertFails(
        staffDb.doc(`tickets/${TKT_CLOSED_QUEUE_STALE}`).get(),
      );
      await assertFails(staffDb.doc(`tickets/${TKT_ORG_B_WALKIN}`).get());

      // Reject unsafe Staff queries (missing orgId/queueId/sessionId or mismatched orgId)
      await assertFails(staffDb.collection("tickets").get());
      await assertFails(
        staffDb.collection("tickets").where("orgId", "==", ORG_A_ID).get(),
      );
      await assertFails(
        staffDb
          .collection("tickets")
          .where("orgId", "==", ORG_A_ID)
          .where("queueId", "==", QUEUE_A_ASSIGNED_ID)
          .get(),
      );
      await assertFails(
        staffDb
          .collection("tickets")
          .where("queueId", "==", QUEUE_A_ASSIGNED_ID)
          .where("sessionId", "==", SESSION_A_CURRENT)
          .get(),
      );
      await assertFails(
        queryActiveSessionTickets(
          actors.assignedStaff,
          ORG_B_ID,
          QUEUE_A_ASSIGNED_ID,
          SESSION_A_CURRENT,
        ),
      );

      // Unassigned Staff, Admin B, Customer B, pre-role, and unauthenticated actors denied
      await assertFails(
        actors.unassignedStaff
          .firestore()
          .doc(`tickets/${TKT_CUST_A_WAITING}`)
          .get(),
      );
      await assertFails(
        queryActiveSessionTickets(
          actors.unassignedStaff,
          ORG_A_ID,
          QUEUE_A_ASSIGNED_ID,
          SESSION_A_CURRENT,
        ),
      );
      await assertFails(
        actors.adminB.firestore().doc(`tickets/${TKT_CUST_A_WAITING}`).get(),
      );
      await assertFails(
        actors.customerB.firestore().doc(`tickets/${TKT_WALKIN_CURRENT}`).get(),
      );
      await assertFails(
        actors.preRoleCaller
          .firestore()
          .doc(`tickets/${TKT_WALKIN_CURRENT}`)
          .get(),
      );
      await assertFails(
        actors.unauthenticated
          .firestore()
          .doc(`tickets/${TKT_WALKIN_CURRENT}`)
          .get(),
      );
    });

    it("immediately revokes DB-10 access on assignment removal, session rotation, and Organization deletion with the same client identity", async () => {
      const staffDb = actors.assignedStaff.firestore();
      const adminADb = actors.adminA.firestore();

      // Baseline succeeds
      await assertSucceeds(staffDb.doc(`tickets/${TKT_CUST_A_WAITING}`).get());
      await assertSucceeds(
        queryActiveSessionTickets(
          actors.assignedStaff,
          ORG_A_ID,
          QUEUE_A_ASSIGNED_ID,
          SESSION_A_CURRENT,
        ),
      );

      // 1. Session rotation (new session started on Queue A): stale session immediately denied
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        await ctx.firestore().doc(`queues/${QUEUE_A_ASSIGNED_ID}`).update({
          currentSessionId: "ses_20261218_03",
        });
      });
      await assertFails(staffDb.doc(`tickets/${TKT_CUST_A_WAITING}`).get());
      await assertFails(
        queryActiveSessionTickets(
          actors.assignedStaff,
          ORG_A_ID,
          QUEUE_A_ASSIGNED_ID,
          SESSION_A_CURRENT,
        ),
      );

      // Restore currentSessionId and verify access returns before testing assignment removal
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        await ctx.firestore().doc(`queues/${QUEUE_A_ASSIGNED_ID}`).update({
          currentSessionId: SESSION_A_CURRENT,
        });
      });
      await assertSucceeds(staffDb.doc(`tickets/${TKT_CUST_A_WAITING}`).get());

      // 2. Assignment removal (API-10): same unchanged Staff identity immediately denied
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        const db = ctx.firestore();
        await db.doc(`queues/${QUEUE_A_ASSIGNED_ID}`).update({
          assignedStaffUids: [],
        });
        await db.doc(`staffMembers/${ORG_A_ID}_${ASSIGNED_STAFF_UID}`).update({
          assignedQueueIds: [],
        });
      });
      await assertFails(staffDb.doc(`tickets/${TKT_CUST_A_WAITING}`).get());
      await assertFails(
        queryActiveSessionTickets(
          actors.assignedStaff,
          ORG_A_ID,
          QUEUE_A_ASSIGNED_ID,
          SESSION_A_CURRENT,
        ),
      );

      // Re-assign Staff before testing API-06 Organization deletion
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        const db = ctx.firestore();
        await db.doc(`queues/${QUEUE_A_ASSIGNED_ID}`).update({
          assignedStaffUids: [ASSIGNED_STAFF_UID],
        });
        await db.doc(`staffMembers/${ORG_A_ID}_${ASSIGNED_STAFF_UID}`).set({
          orgId: ORG_A_ID,
          uid: ASSIGNED_STAFF_UID,
          displayName: "Assigned Staff",
          memberRole: "staff",
          assignedQueueIds: [QUEUE_A_ASSIGNED_ID],
          joinedAt: T_ORG_CREATED,
          updatedAt: T_ORG_CREATED,
        });
      });
      await assertSucceeds(adminADb.doc(`tickets/${TKT_CUST_A_WAITING}`).get());
      await assertSucceeds(staffDb.doc(`tickets/${TKT_CUST_A_WAITING}`).get());

      // 3. Organization deletion (API-06): soft-delete DB-03, delete DB-04, archive DB-07
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        const db = ctx.firestore();
        await db.doc(`organizations/${ORG_A_ID}`).update({
          deletedAt: T_ACTIVE_2,
        });
        await db.doc(`staffMembers/${ORG_A_ID}_${ASSIGNED_STAFF_UID}`).delete();
        await db.doc(`queues/${QUEUE_A_ASSIGNED_ID}`).update({
          status: "closed",
          archived: true,
          currentSessionId: null,
        });
      });

      await assertFails(adminADb.doc(`tickets/${TKT_CUST_A_WAITING}`).get());
      await assertFails(
        adminADb.collection("tickets").where("orgId", "==", ORG_A_ID).get(),
      );
      await assertFails(staffDb.doc(`tickets/${TKT_CUST_A_WAITING}`).get());
      await assertFails(
        queryActiveSessionTickets(
          actors.assignedStaff,
          ORG_A_ID,
          QUEUE_A_ASSIGNED_ID,
          SESSION_A_CURRENT,
        ),
      );
    });
  });

  describe("DB-12 Daily Queue Stats reads (API-29 Admin history and Staff Today cutoff)", () => {
    it("allows active Admins DB-12 get and scoped QR-30/QR-31 historical lists across active and archived Queues while denying Staff lists, cross-Org, and deleted-Org reads", async () => {
      const adminADb = actors.adminA.firestore();
      const adminBDb = actors.adminB.firestore();
      const staffDb = actors.assignedStaff.firestore();

      // Admin A can get historical, DST-boundary, Today, and archived-Queue stats in Org A
      await assertSucceeds(
        adminADb
          .doc(`dailyQueueStats/${QUEUE_A_ASSIGNED_ID}_${CAIRO_SPRING_DST_DATE}`)
          .get(),
      );
      await assertSucceeds(
        adminADb
          .doc(`dailyQueueStats/${QUEUE_A_ASSIGNED_ID}_${CAIRO_FALL_DST_DATE}`)
          .get(),
      );
      await assertSucceeds(
        adminADb
          .doc(`dailyQueueStats/${QUEUE_A_ARCHIVED_ID}_${CAIRO_WINTER_HIST_DATE}`)
          .get(),
      );

      // QR-30: Admin All-Queues query over dateCairo range
      const qr30 = await assertSucceeds(
        adminADb
          .collection("dailyQueueStats")
          .where("orgId", "==", ORG_A_ID)
          .where("dateCairo", ">=", CAIRO_SPRING_DST_DATE)
          .where("dateCairo", "<=", CAIRO_TODAY_DATE)
          .orderBy("dateCairo", "asc")
          .get(),
      );
      expect(qr30.docs.map((doc) => doc.id)).toEqual([
        `${QUEUE_A_ASSIGNED_ID}_${CAIRO_SPRING_DST_DATE}`,
        `${QUEUE_A_ASSIGNED_ID}_${CAIRO_FALL_DST_DATE}`,
        `${QUEUE_A_ARCHIVED_ID}_${CAIRO_WINTER_HIST_DATE}`,
        `${QUEUE_A_ASSIGNED_ID}_${CAIRO_WINTER_HIST_DATE}`,
        `${QUEUE_A_ASSIGNED_ID}_${CAIRO_TODAY_DATE}`,
        `${QUEUE_A_UNASSIGNED_ID}_${CAIRO_TODAY_DATE}`,
      ]);

      // QR-31: Admin single-Queue query over dateCairo range (including archived Queue)
      const qr31 = await assertSucceeds(
        adminADb
          .collection("dailyQueueStats")
          .where("orgId", "==", ORG_A_ID)
          .where("queueId", "==", QUEUE_A_ARCHIVED_ID)
          .where("dateCairo", ">=", CAIRO_WINTER_HIST_DATE)
          .where("dateCairo", "<=", CAIRO_TODAY_DATE)
          .orderBy("dateCairo", "asc")
          .get(),
      );
      expect(qr31.docs.map((doc) => doc.id)).toEqual([
        `${QUEUE_A_ARCHIVED_ID}_${CAIRO_WINTER_HIST_DATE}`,
      ]);

      // Staff MUST be denied all DB-12 list queries (unfiltered, QR-30, QR-31)
      await assertFails(staffDb.collection("dailyQueueStats").get());
      await assertFails(
        staffDb
          .collection("dailyQueueStats")
          .where("orgId", "==", ORG_A_ID)
          .where("dateCairo", ">=", CAIRO_TODAY_DATE)
          .where("dateCairo", "<=", CAIRO_TODAY_DATE)
          .orderBy("dateCairo", "asc")
          .get(),
      );
      await assertFails(
        staffDb
          .collection("dailyQueueStats")
          .where("orgId", "==", ORG_A_ID)
          .where("queueId", "==", QUEUE_A_ASSIGNED_ID)
          .where("dateCairo", ">=", CAIRO_TODAY_DATE)
          .where("dateCairo", "<=", CAIRO_TODAY_DATE)
          .orderBy("dateCairo", "asc")
          .get(),
      );

      // Cross-Org, unfiltered Admin queries, and non-Admin actors denied
      await assertFails(adminADb.collection("dailyQueueStats").get());
      await assertFails(
        adminADb.doc(`dailyQueueStats/${QUEUE_B_ID}_${CAIRO_TODAY_DATE}`).get(),
      );
      await assertFails(
        adminBDb
          .doc(`dailyQueueStats/${QUEUE_A_ASSIGNED_ID}_${CAIRO_TODAY_DATE}`)
          .get(),
      );
      await assertFails(
        adminBDb
          .collection("dailyQueueStats")
          .where("orgId", "==", ORG_A_ID)
          .where("dateCairo", ">=", CAIRO_TODAY_DATE)
          .where("dateCairo", "<=", CAIRO_TODAY_DATE)
          .orderBy("dateCairo", "asc")
          .get(),
      );

      // Soft-deleting Org A immediately revokes Admin A DB-12 get and list
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        await ctx.firestore().doc(`organizations/${ORG_A_ID}`).update({
          deletedAt: T_ACTIVE_2,
        });
      });
      await assertFails(
        adminADb
          .doc(`dailyQueueStats/${QUEUE_A_ASSIGNED_ID}_${CAIRO_TODAY_DATE}`)
          .get(),
      );
      await assertFails(
        adminADb
          .collection("dailyQueueStats")
          .where("orgId", "==", ORG_A_ID)
          .where("dateCairo", ">=", CAIRO_TODAY_DATE)
          .where("dateCairo", "<=", CAIRO_TODAY_DATE)
          .orderBy("dateCairo", "asc")
          .get(),
      );
    });

    it("enforces strict server-time staffReadableUntil cutoff and Cairo DST boundary semantics for assigned Staff while denying unauthorized actors", async () => {
      const staffDb = actors.assignedStaff.firestore();

      // Verify Africa/Cairo DST transitions deterministically regardless of workstation TZ
      const springPrevUtc = computeNextCairoMidnightUtc("2026-04-23");
      const springNextUtc = computeNextCairoMidnightUtc(CAIRO_SPRING_DST_DATE);
      expect(springPrevUtc.toISOString()).toBe("2026-04-23T22:00:00.000Z");
      expect(springNextUtc.toISOString()).toBe("2026-04-24T21:00:00.000Z");
      expect(
        (springNextUtc.getTime() - springPrevUtc.getTime()) / 3_600_000,
      ).toBe(23);

      const fallPrevUtc = computeNextCairoMidnightUtc("2026-10-28");
      const fallNextUtc = computeNextCairoMidnightUtc(CAIRO_FALL_DST_DATE);
      expect(fallPrevUtc.toISOString()).toBe("2026-10-28T21:00:00.000Z");
      expect(fallNextUtc.toISOString()).toBe("2026-10-29T22:00:00.000Z");
      expect((fallNextUtc.getTime() - fallPrevUtc.getTime()) / 3_600_000).toBe(
        25,
      );

      // Before expiry (request.time < staffReadableUntil): allowed for assigned unarchived Queue
      await assertSucceeds(
        staffDb
          .doc(`dailyQueueStats/${QUEUE_A_ASSIGNED_ID}_${CAIRO_TODAY_DATE}`)
          .get(),
      );

      // Historical and past Cairo DST dates are expired relative to server request.time: denied
      await assertFails(
        staffDb
          .doc(`dailyQueueStats/${QUEUE_A_ASSIGNED_ID}_${CAIRO_WINTER_HIST_DATE}`)
          .get(),
      );
      await assertFails(
        staffDb
          .doc(`dailyQueueStats/${QUEUE_A_ASSIGNED_ID}_${CAIRO_SPRING_DST_DATE}`)
          .get(),
      );
      await assertFails(
        staffDb
          .doc(`dailyQueueStats/${QUEUE_A_ASSIGNED_ID}_${CAIRO_FALL_DST_DATE}`)
          .get(),
      );

      // Expired cutoff (< request.time) and 23h spring-forward boundary:
      // even when updatedAt is < 24h ago (23.5h), expired staffReadableUntil denies Staff.
      const cutoffNow = Date.now();
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        await ctx
          .firestore()
          .doc(`dailyQueueStats/${QUEUE_A_ASSIGNED_ID}_${CAIRO_TODAY_DATE}`)
          .update({
            staffReadableUntil: new Date(cutoffNow - 5_000),
            updatedAt: new Date(cutoffNow - 23.5 * 3_600_000),
          });
      });
      await assertFails(
        staffDb
          .doc(`dailyQueueStats/${QUEUE_A_ASSIGNED_ID}_${CAIRO_TODAY_DATE}`)
          .get(),
      );

      // 25h fall-back boundary: even when updatedAt is > 24h ago (24.5h), future
      // staffReadableUntil allows Staff get because rules rely strictly on staffReadableUntil.
      const fallBackNow = Date.now();
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        await ctx
          .firestore()
          .doc(`dailyQueueStats/${QUEUE_A_ASSIGNED_ID}_${CAIRO_TODAY_DATE}`)
          .update({
            staffReadableUntil: new Date(fallBackNow + 1_800_000),
            updatedAt: new Date(fallBackNow - 24.5 * 3_600_000),
          });
      });
      await assertSucceeds(
        staffDb
          .doc(`dailyQueueStats/${QUEUE_A_ASSIGNED_ID}_${CAIRO_TODAY_DATE}`)
          .get(),
      );

      // Unassigned Queue, archived Queue, wrong Org, unassigned Staff, Customer (forged), pre-role, unauthenticated denied
      await assertFails(
        staffDb
          .doc(`dailyQueueStats/${QUEUE_A_UNASSIGNED_ID}_${CAIRO_TODAY_DATE}`)
          .get(),
      );
      await assertFails(
        staffDb
          .doc(`dailyQueueStats/${QUEUE_A_ARCHIVED_ID}_${CAIRO_WINTER_HIST_DATE}`)
          .get(),
      );
      await assertFails(
        staffDb.doc(`dailyQueueStats/${QUEUE_B_ID}_${CAIRO_TODAY_DATE}`).get(),
      );
      await assertFails(
        actors.unassignedStaff
          .firestore()
          .doc(`dailyQueueStats/${QUEUE_A_ASSIGNED_ID}_${CAIRO_TODAY_DATE}`)
          .get(),
      );
      await assertFails(
        actors.customerA
          .firestore()
          .doc(`dailyQueueStats/${QUEUE_B_ID}_${CAIRO_TODAY_DATE}`)
          .get(),
      );
      await assertFails(
        actors.customerB
          .firestore()
          .doc(`dailyQueueStats/${QUEUE_A_ASSIGNED_ID}_${CAIRO_TODAY_DATE}`)
          .get(),
      );
      await assertFails(
        actors.preRoleCaller
          .firestore()
          .doc(`dailyQueueStats/${QUEUE_A_ASSIGNED_ID}_${CAIRO_TODAY_DATE}`)
          .get(),
      );
      await assertFails(
        actors.unauthenticated
          .firestore()
          .doc(`dailyQueueStats/${QUEUE_A_ASSIGNED_ID}_${CAIRO_TODAY_DATE}`)
          .get(),
      );

      // Revoking assignment immediately denies Today DB-12 get for unchanged Staff identity
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        await ctx.firestore().doc(`queues/${QUEUE_A_ASSIGNED_ID}`).update({
          assignedStaffUids: [],
        });
      });
      await assertFails(
        staffDb
          .doc(`dailyQueueStats/${QUEUE_A_ASSIGNED_ID}_${CAIRO_TODAY_DATE}`)
          .get(),
      );
    });

    it("resolves missing DB-12 Daily Stats from canonical document IDs for clean non-existence while denying unauthorized or malformed requests", async () => {
      const adminADb = actors.adminA.firestore();
      const staffDb = actors.assignedStaff.firestore();
      const emptyDate = "2026-12-20";

      // Authorized Admin A gets clean non-existence on active, archived, and auto-ID Queues
      const adminActiveEmpty = await assertSucceeds(
        adminADb
          .doc(`dailyQueueStats/${QUEUE_A_ASSIGNED_ID}_${emptyDate}`)
          .get(),
      );
      expect(adminActiveEmpty.exists).toBe(false);

      const adminArchivedEmpty = await assertSucceeds(
        adminADb
          .doc(`dailyQueueStats/${QUEUE_A_ARCHIVED_ID}_${emptyDate}`)
          .get(),
      );
      expect(adminArchivedEmpty.exists).toBe(false);

      const adminAutoIdEmpty = await assertSucceeds(
        adminADb
          .doc(`dailyQueueStats/${QUEUE_A_NO_UNDERSCORE_ID}_${emptyDate}`)
          .get(),
      );
      expect(adminAutoIdEmpty.exists).toBe(false);

      // Authorized assigned Staff gets clean non-existence on assigned unarchived Queues
      const staffAssignedEmpty = await assertSucceeds(
        staffDb
          .doc(`dailyQueueStats/${QUEUE_A_ASSIGNED_ID}_${emptyDate}`)
          .get(),
      );
      expect(staffAssignedEmpty.exists).toBe(false);

      const staffAutoIdEmpty = await assertSucceeds(
        staffDb
          .doc(`dailyQueueStats/${QUEUE_A_NO_UNDERSCORE_ID}_${emptyDate}`)
          .get(),
      );
      expect(staffAutoIdEmpty.exists).toBe(false);

      // Unauthorized actors & wrong Queues denied on missing Daily Stats
      await assertFails(
        staffDb
          .doc(`dailyQueueStats/${QUEUE_A_UNASSIGNED_ID}_${emptyDate}`)
          .get(),
      );
      await assertFails(
        staffDb
          .doc(`dailyQueueStats/${QUEUE_A_ARCHIVED_ID}_${emptyDate}`)
          .get(),
      );
      await assertFails(
        adminADb.doc(`dailyQueueStats/${QUEUE_B_ID}_${emptyDate}`).get(),
      );
      await assertFails(
        actors.unassignedStaff
          .firestore()
          .doc(`dailyQueueStats/${QUEUE_A_ASSIGNED_ID}_${emptyDate}`)
          .get(),
      );
      await assertFails(
        actors.adminB
          .firestore()
          .doc(`dailyQueueStats/${QUEUE_A_ASSIGNED_ID}_${emptyDate}`)
          .get(),
      );
      await assertFails(
        actors.customerA
          .firestore()
          .doc(`dailyQueueStats/${QUEUE_B_ID}_${emptyDate}`)
          .get(),
      );
      await assertFails(
        actors.customerB
          .firestore()
          .doc(`dailyQueueStats/${QUEUE_A_ASSIGNED_ID}_${emptyDate}`)
          .get(),
      );
      await assertFails(
        actors.preRoleCaller
          .firestore()
          .doc(`dailyQueueStats/${QUEUE_A_ASSIGNED_ID}_${emptyDate}`)
          .get(),
      );
      await assertFails(
        actors.unauthenticated
          .firestore()
          .doc(`dailyQueueStats/${QUEUE_A_ASSIGNED_ID}_${emptyDate}`)
          .get(),
      );

      // Non-existent Queue and malformed / non-canonical document IDs denied even for Admin/Staff
      for (const badDocId of [
        `que_missing_9999_${emptyDate}`,
        "missing_doc",
        QUEUE_A_ASSIGNED_ID,
        `_${emptyDate}`,
        `${QUEUE_A_ASSIGNED_ID}_2026-13-01`,
        `${QUEUE_A_ASSIGNED_ID}_${emptyDate}_extra`,
      ]) {
        await assertFails(adminADb.doc(`dailyQueueStats/${badDocId}`).get());
        await assertFails(staffDb.doc(`dailyQueueStats/${badDocId}`).get());
      }

      // After Org deletion / archival, missing DB-12 reads are immediately denied for Admin and Staff
      await testEnv.withSecurityRulesDisabled(async (ctx) => {
        const db = ctx.firestore();
        await db.doc(`organizations/${ORG_A_ID}`).update({
          deletedAt: T_ACTIVE_2,
        });
        await db.doc(`queues/${QUEUE_A_ASSIGNED_ID}`).update({
          status: "closed",
          archived: true,
        });
      });
      await assertFails(
        adminADb
          .doc(`dailyQueueStats/${QUEUE_A_ASSIGNED_ID}_${emptyDate}`)
          .get(),
      );
      await assertFails(
        staffDb
          .doc(`dailyQueueStats/${QUEUE_A_ASSIGNED_ID}_${emptyDate}`)
          .get(),
      );
    });
  });
});
