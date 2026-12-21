import {
  FieldValue,
  Timestamp,
  type DocumentData,
  type DocumentReference,
  type Firestore,
  type QueryDocumentSnapshot,
} from "firebase-admin/firestore";
import type { ScheduleOptions } from "firebase-functions/v2/scheduler";
import {
  createDawrError,
  createStructuredLogger,
  DAWR_REGION,
  DAWR_TIME_ZONE,
  findNewApproachingTurns,
  getCairoDateTimeInfo,
  getCairoHourKey,
  getStaffReadableUntilForCairoDate,
  isApproachingAlertEligible,
  QUEUE_STATUSES,
  toDateFromTimestampLike,
  type ApproachingTurnCandidate,
  type QueueStatus,
  type StructuredLogger,
} from "../shared";

export const MAINTENANCE_SCHEDULE = "0 * * * *" as const;
export const WORKER_SERVICE_ACCOUNT = "dawr-worker-sa@" as const;
export const STUCK_SERVING_THRESHOLD_MS = 4 * 60 * 60 * 1000;
export const MAINTENANCE_BATCH_LIMIT = 400 as const;
export const INVITE_EXPIRY_BATCH_LIMIT = 200 as const;
export const RETENTION_30_DAYS_MS = 30 * 24 * 60 * 60 * 1000;
export const RETENTION_365_DAYS_MS = 365 * 24 * 60 * 60 * 1000;
export const RATE_LIMIT_RETENTION_MS = 24 * 60 * 60 * 1000;

const MAX_TX_TOTAL_WRITES = 450 as const;

export const MAINTENANCE_WORKER_OPTIONS: ScheduleOptions = {
  schedule: MAINTENANCE_SCHEDULE,
  timeZone: DAWR_TIME_ZONE,
  region: DAWR_REGION,
  serviceAccount: WORKER_SERVICE_ACCOUNT,
  maxInstances: 1,
  invoker: "private",
};

export interface QueueClosedCanceledAlertEvent {
  readonly eventType: "queue_closed_canceled";
  readonly reason: "midnight_reset";
  readonly ticketId: string;
  readonly queueId: string;
  readonly orgId: string;
  readonly customerUid: string;
  readonly ticketNumber: string;
}

export type MaintenanceAlertSender = (
  event: QueueClosedCanceledAlertEvent,
) => void | Promise<void>;

export type MaintenanceApproachingAlertSender = (
  candidates: readonly ApproachingTurnCandidate[],
) => void | Promise<void>;

export interface MaintenanceSweepDeps {
  readonly db: Firestore;
  readonly logger?: StructuredLogger;
  readonly now?: () => Date;
  readonly sendCanceledAlert?: MaintenanceAlertSender;
  readonly sendApproachingAlerts?: MaintenanceApproachingAlertSender;
}

export interface MaintenanceSweepSummary {
  readonly dateCairo: string;
  readonly hourCairo: string;
  readonly isMidnightHour: boolean;
  readonly autoClosedStuckTickets: number;
  readonly midnightResetQueues: number;
  readonly midnightAutoClosedServingTickets: number;
  readonly midnightCanceledTickets: number;
  readonly expiredInvitesFlipped: number;
  readonly deletedInviteCodes: number;
  readonly purgedInvites: number;
  readonly purgedTickets: number;
  readonly purgedDailyStats: number;
  readonly purgedDeletedOrgQueues: number;
  readonly purgedDeletedOrgStats: number;
  readonly purgedDeletedOrgReviews: number;
  readonly purgedDeletedOrgsCleared: number;
  readonly purgedCooldowns: number;
  readonly purgedRateLimits: number;
  readonly purgedIdempotencyKeys: number;
}

interface SessionTarget {
  readonly orgId: string;
  readonly queueId: string;
  readonly sessionId: string;
}

function sessionTargetKey(target: SessionTarget): string {
  return `${target.orgId}\0${target.queueId}\0${target.sessionId}`;
}

function isNonClosedStatus(status: unknown): status is Exclude<QueueStatus, "closed"> {
  return (
    typeof status === "string" &&
    QUEUE_STATUSES.includes(status as QueueStatus) &&
    status !== "closed"
  );
}

function resolveWaitSeconds(ticket: DocumentData, servingStartedAt: Date): number | null {
  const existing = ticket["waitDurationSeconds"];
  if (typeof existing === "number" && Number.isInteger(existing) && existing >= 0) {
    return existing;
  }
  const joinedAt = toDateFromTimestampLike(ticket["joinedAt"]);
  if (joinedAt === null) {
    return null;
  }
  return Math.max(0, Math.floor((servingStartedAt.getTime() - joinedAt.getTime()) / 1000));
}

function buildInitialDailyStats(params: {
  readonly orgId: string;
  readonly queueId: string;
  readonly dateCairo: string;
  readonly updatedAt: Timestamp;
  readonly autoClosedCount?: number;
  readonly canceledCount?: number;
  readonly totalWaitSeconds?: number;
  readonly waitSampleCount?: number;
  readonly hourlyCounts?: Record<string, number>;
}): Record<string, unknown> {
  const dayEnd = getStaffReadableUntilForCairoDate(params.dateCairo);
  return {
    orgId: params.orgId,
    queueId: params.queueId,
    dateCairo: params.dateCairo,
    completedCount: 0,
    autoClosedCount: params.autoClosedCount ?? 0,
    missedCount: 0,
    canceledCount: params.canceledCount ?? 0,
    totalWaitSeconds: params.totalWaitSeconds ?? 0,
    waitSampleCount: params.waitSampleCount ?? 0,
    totalValidServiceSeconds: 0,
    validServiceSampleCount: 0,
    hourlyCounts: params.hourlyCounts ?? {},
    staffReadableUntil: Timestamp.fromDate(dayEnd),
    purgeAt: Timestamp.fromMillis(dayEnd.getTime() + RETENTION_365_DAYS_MS),
    updatedAt: params.updatedAt,
  };
}

function applyAutoCloseStatsIncrement(params: {
  readonly tx: FirebaseFirestore.Transaction;
  readonly statsRef: DocumentReference;
  readonly statsExists: boolean;
  readonly orgId: string;
  readonly queueId: string;
  readonly statsDateCairo: string;
  readonly waitSeconds: number | null;
  readonly servingHourKey: string;
  readonly updatedAt: Timestamp;
}): void {
  const {
    tx,
    statsRef,
    statsExists,
    orgId,
    queueId,
    statsDateCairo,
    waitSeconds,
    servingHourKey,
    updatedAt,
  } = params;

  if (statsExists) {
    tx.update(statsRef, {
      autoClosedCount: FieldValue.increment(1),
      ...(waitSeconds !== null
        ? {
            totalWaitSeconds: FieldValue.increment(waitSeconds),
            waitSampleCount: FieldValue.increment(1),
          }
        : {}),
      [`hourlyCounts.${servingHourKey}`]: FieldValue.increment(1),
      updatedAt,
    });
  } else {
    tx.create(
      statsRef,
      buildInitialDailyStats({
        orgId,
        queueId,
        dateCairo: statsDateCairo,
        updatedAt,
        autoClosedCount: 1,
        totalWaitSeconds: waitSeconds ?? 0,
        waitSampleCount: waitSeconds !== null ? 1 : 0,
        hourlyCounts: { [servingHourKey]: 1 },
      }),
    );
  }
}

function buildAutoClosedTicketUpdate(params: {
  readonly ticket: DocumentData;
  readonly servingStartedAt: Date;
  readonly updatedAt: Timestamp;
}): { readonly update: Record<string, unknown>; readonly waitSeconds: number | null } {
  const waitSeconds = resolveWaitSeconds(params.ticket, params.servingStartedAt);
  const purgeAt = Timestamp.fromMillis(params.updatedAt.toMillis() + RETENTION_365_DAYS_MS);
  return {
    update: {
      status: "completed_auto_closed",
      completedAt: params.updatedAt,
      finalizedAt: params.updatedAt,
      serviceDurationSeconds: null,
      waitDurationSeconds: waitSeconds,
      callNonce: null,
      graceExpiresAt: null,
      purgeAt,
    },
    waitSeconds,
  };
}

async function autoCloseStuckTicket(params: {
  readonly db: Firestore;
  readonly ticketId: string;
  readonly cutoffMs: number;
  readonly nowTs: Timestamp;
}): Promise<{
  readonly closed: boolean;
  readonly approachingAlerts: ApproachingTurnCandidate[];
}> {
  const { db, ticketId, cutoffMs, nowTs } = params;
  return db.runTransaction(async (tx) => {
    const ticketRef = db.doc(`tickets/${ticketId}`);
    const ticketSnap = await tx.get(ticketRef);
    if (!ticketSnap.exists) {
      return { closed: false, approachingAlerts: [] };
    }
    const ticket = ticketSnap.data() ?? {};
    if (ticket["status"] !== "serving") {
      return { closed: false, approachingAlerts: [] };
    }
    const servingStartedAt = toDateFromTimestampLike(ticket["servingStartedAt"]);
    if (servingStartedAt === null || servingStartedAt.getTime() > cutoffMs) {
      return { closed: false, approachingAlerts: [] };
    }

    const queueId = typeof ticket["queueId"] === "string" ? ticket["queueId"] : null;
    const orgId = typeof ticket["orgId"] === "string" ? ticket["orgId"] : null;
    const statsDateCairo =
      typeof ticket["statsDateCairo"] === "string" ? ticket["statsDateCairo"] : null;
    if (queueId === null || orgId === null || statsDateCairo === null) {
      throw createDawrError("internal_error", {
        message: "Serving Ticket is missing required relationship or statsDateCairo fields.",
      });
    }

    const queueRef = db.doc(`queues/${queueId}`);
    const projectionRef = db.doc(`publicQueueProjections/${queueId}`);
    const statsRef = db.doc(`dailyQueueStats/${queueId}_${statsDateCairo}`);
    const [queueSnap, projectionSnap, statsSnap] = await tx.getAll(
      queueRef,
      projectionRef,
      statsRef,
    );

    const queue = queueSnap?.exists ? (queueSnap.data() ?? {}) : null;
    const clearActiveSlot = queue !== null && queue["activeTicketId"] === ticketId;
    const projection = projectionSnap?.data();
    const projectionExists = projectionSnap?.exists === true && projection !== undefined;
    const waitingIds =
      projectionExists && Array.isArray(projection["waitingTicketIds"])
        ? projection["waitingTicketIds"].filter((id): id is string => typeof id === "string")
        : [];
    const alertThreshold =
      queue !== null &&
      typeof queue["alertThreshold"] === "number" &&
      Number.isInteger(queue["alertThreshold"]) &&
      queue["alertThreshold"] > 0
        ? queue["alertThreshold"]
        : 2;

    const crossings = clearActiveSlot
      ? findNewApproachingTurns(
          { waitingTicketIds: waitingIds, hasActiveTicket: true },
          { waitingTicketIds: waitingIds, hasActiveTicket: false },
          alertThreshold,
        )
      : [];
    const crossingSnaps =
      crossings.length > 0
        ? await tx.getAll(...crossings.map((c) => db.doc(`tickets/${c.ticketId}`)))
        : [];
    const approachingClaims: Array<{
      readonly ref: DocumentReference;
      readonly candidate: ApproachingTurnCandidate;
    }> = [];
    for (let i = 0; i < crossings.length; i++) {
      const crossing = crossings[i]!;
      const snap = crossingSnaps[i];
      if (!snap?.exists) {
        continue;
      }
      const cData = snap.data();
      if (
        !cData ||
        cData["orgId"] !== orgId ||
        cData["queueId"] !== queueId ||
        !isApproachingAlertEligible({
          status: cData["status"],
          isWalkIn: cData["isWalkIn"],
          customerUid: cData["customerUid"],
          approachingAlertSent: cData["approachingAlertSent"],
        })
      ) {
        continue;
      }
      approachingClaims.push({
        ref: snap.ref,
        candidate: {
          ticketId: crossing.ticketId,
          queueId,
          orgId,
          customerUid: cData["customerUid"] as string,
          ticketNumber: String(cData["ticketNumber"] ?? ""),
          peopleAhead: crossing.peopleAhead,
        },
      });
    }

    const { update: ticketUpdate, waitSeconds } = buildAutoClosedTicketUpdate({
      ticket,
      servingStartedAt,
      updatedAt: nowTs,
    });
    tx.update(ticketRef, ticketUpdate);

    if (queue !== null) {
      const hasActiveTicket =
        !clearActiveSlot &&
        queue["activeTicketId"] !== null &&
        queue["activeTicketId"] !== undefined;
      const queueStatus = queue["status"];
      const nextQueueStatus =
        queueStatus === "draining" &&
        projectionExists &&
        !hasActiveTicket &&
        waitingIds.length === 0
          ? "closed"
          : queueStatus;

      tx.update(queueRef, {
        ...(typeof nextQueueStatus === "string" ? { status: nextQueueStatus } : {}),
        updatedAt: nowTs,
        ...(clearActiveSlot
          ? {
              activeTicketId: null,
              activeTicketNumber: null,
              activeTicketStatus: null,
            }
          : {}),
      });

      if (projectionSnap?.exists) {
        tx.update(projectionRef, {
          ...(typeof nextQueueStatus === "string" ? { status: nextQueueStatus } : {}),
          updatedAt: nowTs,
          ...(clearActiveSlot
            ? {
                nowServingNumber: null,
                activeTicketStatus: null,
              }
            : {}),
        });
      }
    }

    applyAutoCloseStatsIncrement({
      tx,
      statsRef,
      statsExists: statsSnap?.exists === true,
      orgId,
      queueId,
      statsDateCairo,
      waitSeconds,
      servingHourKey: getCairoHourKey(servingStartedAt),
      updatedAt: nowTs,
    });

    const approachingAlerts: ApproachingTurnCandidate[] = [];
    for (const claim of approachingClaims) {
      tx.update(claim.ref, { approachingAlertSent: true });
      approachingAlerts.push(claim.candidate);
    }

    return { closed: true, approachingAlerts };
  });
}

async function sweepStuckServingTickets(params: {
  readonly db: Firestore;
  readonly nowMs: number;
  readonly nowTs: Timestamp;
  readonly logger: StructuredLogger;
  readonly sendApproachingAlerts: MaintenanceApproachingAlertSender | undefined;
}): Promise<number> {
  const { db, nowMs, nowTs, logger, sendApproachingAlerts } = params;
  const cutoffMs = nowMs - STUCK_SERVING_THRESHOLD_MS;
  const cutoffTs = Timestamp.fromMillis(cutoffMs);
  let totalAutoClosed = 0;

  while (true) {
    const snap = await db
      .collection("tickets")
      .where("status", "==", "serving")
      .where("servingStartedAt", "<=", cutoffTs)
      .orderBy("servingStartedAt", "asc")
      .limit(MAINTENANCE_BATCH_LIMIT)
      .get();

    if (snap.empty) {
      break;
    }

    let closedInPage = 0;
    for (const doc of snap.docs) {
      const outcome = await autoCloseStuckTicket({
        db,
        ticketId: doc.id,
        cutoffMs,
        nowTs,
      });
      if (outcome.closed) {
        closedInPage += 1;
        totalAutoClosed += 1;
        if (outcome.approachingAlerts.length > 0 && sendApproachingAlerts !== undefined) {
          try {
            await sendApproachingAlerts(outcome.approachingAlerts);
          } catch {
            logger.warn("ev03_alert_dispatch_failed", {
              operation: "hourlyMaintenanceSweep",
              count: outcome.approachingAlerts.length,
              errorCode: "internal_error",
            });
          }
        }
      }
    }

    if (closedInPage === 0 || snap.size < MAINTENANCE_BATCH_LIMIT) {
      break;
    }
  }

  return totalAutoClosed;
}

async function gateMidnightQueue(params: {
  readonly db: Firestore;
  readonly queueId: string;
  readonly dateCairo: string;
  readonly nowTs: Timestamp;
}): Promise<{
  readonly gated: boolean;
  readonly autoClosedServing: number;
  readonly target: SessionTarget | null;
}> {
  const { db, queueId, dateCairo, nowTs } = params;
  return db.runTransaction(async (tx) => {
    const queueRef = db.doc(`queues/${queueId}`);
    const projectionRef = db.doc(`publicQueueProjections/${queueId}`);
    const [queueSnap, projectionSnap] = await tx.getAll(queueRef, projectionRef);

    if (!queueSnap?.exists) {
      return { gated: false, autoClosedServing: 0, target: null };
    }
    const queue = queueSnap.data() ?? {};
    if (!isNonClosedStatus(queue["status"])) {
      return { gated: false, autoClosedServing: 0, target: null };
    }
    // Protect sessions already opened after tonight's midnight reset.
    if (queue["lastMidnightResetDateCairo"] === dateCairo) {
      return { gated: false, autoClosedServing: 0, target: null };
    }

    const orgId = typeof queue["orgId"] === "string" ? queue["orgId"] : null;
    const sessionId =
      typeof queue["currentSessionId"] === "string" ? queue["currentSessionId"] : null;
    const activeTicketId =
      typeof queue["activeTicketId"] === "string" ? queue["activeTicketId"] : null;

    let autoClosedServing = 0;
    if (activeTicketId !== null) {
      const activeTicketRef = db.doc(`tickets/${activeTicketId}`);
      const activeTicketSnap = await tx.get(activeTicketRef);
      const activeTicket = activeTicketSnap.data();
      if (activeTicketSnap.exists && activeTicket && activeTicket["status"] === "serving") {
        const servingStartedAt =
          toDateFromTimestampLike(activeTicket["servingStartedAt"]) ?? nowTs.toDate();
        const statsDateCairo =
          typeof activeTicket["statsDateCairo"] === "string"
            ? activeTicket["statsDateCairo"]
            : null;
        const ticketOrgId =
          typeof activeTicket["orgId"] === "string" ? activeTicket["orgId"] : null;
        const ticketQueueId =
          typeof activeTicket["queueId"] === "string" ? activeTicket["queueId"] : null;
        if (
          statsDateCairo === null ||
          ticketOrgId === null ||
          (orgId !== null && ticketOrgId !== orgId) ||
          ticketQueueId !== queueId
        ) {
          throw createDawrError("internal_error", {
            message: "Serving Ticket is missing valid relationship or statsDateCairo fields.",
          });
        }
        const statsRef = db.doc(`dailyQueueStats/${queueId}_${statsDateCairo}`);
        const statsSnap = await tx.get(statsRef);

        const { update: ticketUpdate, waitSeconds } = buildAutoClosedTicketUpdate({
          ticket: activeTicket,
          servingStartedAt,
          updatedAt: nowTs,
        });
        tx.update(activeTicketRef, ticketUpdate);
        applyAutoCloseStatsIncrement({
          tx,
          statsRef,
          statsExists: statsSnap.exists,
          orgId: ticketOrgId,
          queueId,
          statsDateCairo,
          waitSeconds,
          servingHourKey: getCairoHourKey(servingStartedAt),
          updatedAt: nowTs,
        });
        autoClosedServing = 1;
      }
    }

    tx.update(queueRef, {
      status: "closed",
      lastMidnightResetDateCairo: dateCairo,
      lastSequenceNumber: 0,
      countedSessionTickets: 0,
      activeTicketId: null,
      activeTicketNumber: null,
      activeTicketStatus: null,
      updatedAt: nowTs,
    });

    if (projectionSnap?.exists) {
      tx.update(projectionRef, {
        status: "closed",
        countedSessionTickets: 0,
        waitingTicketIds: [],
        nowServingNumber: null,
        activeTicketStatus: null,
        updatedAt: nowTs,
      });
    }

    const target =
      orgId !== null && sessionId !== null
        ? { orgId, queueId, sessionId }
        : null;

    return {
      gated: true,
      autoClosedServing,
      target,
    };
  });
}

async function discoverLeftoverResetTargets(params: {
  readonly db: Firestore;
  readonly dateCairo: string;
  readonly existingKeys: Set<string>;
}): Promise<SessionTarget[]> {
  const { db, dateCairo, existingKeys } = params;
  const discovered: SessionTarget[] = [];
  const queueCache = new Map<string, DocumentData | null>();
  let lastDoc: QueryDocumentSnapshot | null = null;

  while (true) {
    let query = db
      .collection("tickets")
      .where("status", "in", ["waiting", "called"])
      .limit(MAINTENANCE_BATCH_LIMIT);
    if (lastDoc !== null) {
      query = query.startAfter(lastDoc);
    }
    const snap = await query.get();
    if (snap.empty) {
      break;
    }

    for (const doc of snap.docs) {
      const data = doc.data();
      const orgId = typeof data["orgId"] === "string" ? data["orgId"] : null;
      const queueId = typeof data["queueId"] === "string" ? data["queueId"] : null;
      const sessionId = typeof data["sessionId"] === "string" ? data["sessionId"] : null;
      if (orgId === null || queueId === null || sessionId === null) {
        continue;
      }

      const key = sessionTargetKey({ orgId, queueId, sessionId });
      if (existingKeys.has(key)) {
        continue;
      }

      let queueData = queueCache.get(queueId);
      if (queueData === undefined) {
        const qSnap = await db.doc(`queues/${queueId}`).get();
        queueData = qSnap.exists ? (qSnap.data() ?? null) : null;
        queueCache.set(queueId, queueData);
      }

      const isProtectedReopened =
        queueData !== null &&
        isNonClosedStatus(queueData["status"]) &&
        queueData["lastMidnightResetDateCairo"] === dateCairo &&
        queueData["currentSessionId"] === sessionId;

      if (!isProtectedReopened) {
        existingKeys.add(key);
        discovered.push({ orgId, queueId, sessionId });
      }
    }

    lastDoc = snap.docs[snap.docs.length - 1] ?? null;
    if (snap.size < MAINTENANCE_BATCH_LIMIT) {
      break;
    }
  }

  return discovered;
}

async function cancelSessionTicketsInBatches(params: {
  readonly db: Firestore;
  readonly target: SessionTarget;
  readonly dateCairo: string;
  readonly nowTs: Timestamp;
  readonly logger: StructuredLogger;
  readonly sendCanceledAlert: MaintenanceAlertSender | undefined;
}): Promise<number> {
  const { db, target, dateCairo, nowTs, logger, sendCanceledAlert } = params;
  const purgeAt = Timestamp.fromMillis(nowTs.toMillis() + RETENTION_365_DAYS_MS);
  let totalCanceled = 0;

  while (true) {
    // Uses QR-23 composite index: (orgId, queueId, sessionId, status, sequenceNumber).
    const snap = await db
      .collection("tickets")
      .where("orgId", "==", target.orgId)
      .where("queueId", "==", target.queueId)
      .where("sessionId", "==", target.sessionId)
      .where("status", "in", ["waiting", "called"])
      .orderBy("sequenceNumber", "asc")
      .limit(MAINTENANCE_BATCH_LIMIT)
      .get();

    if (snap.empty) {
      break;
    }

    const candidateIds = snap.docs.map((doc) => doc.id);
    const batchResult = await db.runTransaction(async (tx) => {
      const queueRef = db.doc(`queues/${target.queueId}`);
      const queueSnap = await tx.get(queueRef);
      if (queueSnap.exists) {
        const queue = queueSnap.data() ?? {};
        const isProtectedReopened =
          isNonClosedStatus(queue["status"]) &&
          queue["lastMidnightResetDateCairo"] === dateCairo &&
          queue["currentSessionId"] === target.sessionId;
        if (isProtectedReopened) {
          return { canceled: 0, alerts: [] as QueueClosedCanceledAlertEvent[] };
        }
      }

      const ticketRefs = candidateIds.map((id) => db.doc(`tickets/${id}`));
      const ticketSnaps = await tx.getAll(...ticketRefs);

      const eligible: Array<{
        readonly ref: DocumentReference;
        readonly id: string;
        readonly data: DocumentData;
        readonly statsDateCairo: string;
      }> = [];
      const dayCounts = new Map<string, number>();

      for (const ticketSnap of ticketSnaps) {
        if (!ticketSnap.exists) {
          continue;
        }
        const data = ticketSnap.data() ?? {};
        const status = data["status"];
        if (status !== "waiting" && status !== "called") {
          continue;
        }
        if (
          data["orgId"] !== target.orgId ||
          data["queueId"] !== target.queueId ||
          data["sessionId"] !== target.sessionId
        ) {
          continue;
        }
        const statsDateCairo =
          typeof data["statsDateCairo"] === "string" ? data["statsDateCairo"] : dateCairo;
        const nextUniqueDays = dayCounts.has(statsDateCairo)
          ? dayCounts.size
          : dayCounts.size + 1;
        // Keep ticket updates + per-day stats writes strictly within Firestore's 500-write cap.
        if (eligible.length + 1 + nextUniqueDays > MAX_TX_TOTAL_WRITES) {
          break;
        }
        dayCounts.set(statsDateCairo, (dayCounts.get(statsDateCairo) ?? 0) + 1);
        eligible.push({
          ref: ticketSnap.ref,
          id: ticketSnap.id,
          data,
          statsDateCairo,
        });
      }

      if (eligible.length === 0) {
        return { canceled: 0, alerts: [] as QueueClosedCanceledAlertEvent[] };
      }

      const dayEntries = [...dayCounts.entries()];
      const statsRefs = dayEntries.map(([day]) =>
        db.doc(`dailyQueueStats/${target.queueId}_${day}`),
      );
      const statsSnaps = await tx.getAll(...statsRefs);

      const alerts: QueueClosedCanceledAlertEvent[] = [];
      for (const item of eligible) {
        tx.update(item.ref, {
          status: "canceled",
          callNonce: null,
          graceExpiresAt: null,
          finalizedAt: nowTs,
          purgeAt,
        });
        if (
          item.data["isWalkIn"] === false &&
          typeof item.data["customerUid"] === "string" &&
          item.data["customerUid"].length > 0 &&
          typeof item.data["ticketNumber"] === "string"
        ) {
          alerts.push({
            eventType: "queue_closed_canceled",
            reason: "midnight_reset",
            ticketId: item.id,
            queueId: target.queueId,
            orgId: target.orgId,
            customerUid: item.data["customerUid"],
            ticketNumber: item.data["ticketNumber"],
          });
        }
      }

      for (let i = 0; i < dayEntries.length; i++) {
        const entry = dayEntries[i]!;
        const statsSnap = statsSnaps[i]!;
        const statsRef = statsRefs[i]!;
        const [day, count] = entry;
        if (statsSnap.exists) {
          tx.update(statsRef, {
            canceledCount: FieldValue.increment(count),
            updatedAt: nowTs,
          });
        } else {
          tx.create(
            statsRef,
            buildInitialDailyStats({
              orgId: target.orgId,
              queueId: target.queueId,
              dateCairo: day,
              updatedAt: nowTs,
              canceledCount: count,
            }),
          );
        }
      }

      return { canceled: eligible.length, alerts };
    });

    totalCanceled += batchResult.canceled;

    if (sendCanceledAlert !== undefined && batchResult.alerts.length > 0) {
      for (const alert of batchResult.alerts) {
        try {
          await sendCanceledAlert(alert);
        } catch {
          logger.warn("ev07_alert_dispatch_failed", {
            orgId: alert.orgId,
            queueId: alert.queueId,
            ticketId: alert.ticketId,
            operation: "hourlyMaintenanceSweep",
            reason: "midnight_reset",
            errorCode: "internal_error",
          });
        }
      }
    }

    if (batchResult.canceled === 0) {
      break;
    }
  }

  return totalCanceled;
}

async function expirePendingStaffInvites(params: {
  readonly db: Firestore;
  readonly nowTs: Timestamp;
}): Promise<{ readonly flipped: number; readonly deletedCodes: number }> {
  const { db, nowTs } = params;
  let flipped = 0;
  let deletedCodes = 0;

  while (true) {
    // Uses QR-09 composite index: (status ASC, expiresAt ASC).
    const snap = await db
      .collection("staffInvites")
      .where("status", "==", "pending")
      .where("expiresAt", "<=", nowTs)
      .orderBy("expiresAt", "asc")
      .limit(INVITE_EXPIRY_BATCH_LIMIT)
      .get();

    if (snap.empty) {
      break;
    }

    const inviteIds = snap.docs.map((doc) => doc.id);
    const batchCounts = await db.runTransaction(async (tx) => {
      const inviteRefs = inviteIds.map((id) => db.doc(`staffInvites/${id}`));
      const inviteSnaps = await tx.getAll(...inviteRefs);

      const codeRefsToRead: Array<{
        readonly inviteSnap: FirebaseFirestore.DocumentSnapshot;
        readonly codeRef: DocumentReference | null;
      }> = [];

      for (const inviteSnap of inviteSnaps) {
        if (!inviteSnap.exists) {
          continue;
        }
        const data = inviteSnap.data() ?? {};
        if (data["status"] !== "pending") {
          continue;
        }
        const expiresAt = toDateFromTimestampLike(data["expiresAt"]);
        if (expiresAt === null || expiresAt.getTime() > nowTs.toMillis()) {
          continue;
        }
        const inviteCode =
          typeof data["inviteCode"] === "string" && data["inviteCode"].length > 0
            ? data["inviteCode"]
            : null;
        codeRefsToRead.push({
          inviteSnap,
          codeRef: inviteCode !== null ? db.doc(`inviteCodes/${inviteCode}`) : null,
        });
      }

      const existingCodeRefs = codeRefsToRead
        .map((entry) => entry.codeRef)
        .filter((ref): ref is DocumentReference => ref !== null);
      const codeSnaps =
        existingCodeRefs.length > 0 ? await tx.getAll(...existingCodeRefs) : [];
      const codeExistsByPath = new Map<string, boolean>();
      for (const codeSnap of codeSnaps) {
        codeExistsByPath.set(codeSnap.ref.path, codeSnap.exists);
      }

      let localFlipped = 0;
      let localDeletedCodes = 0;
      for (const entry of codeRefsToRead) {
        const data = entry.inviteSnap.data() ?? {};
        const expiresAt = toDateFromTimestampLike(data["expiresAt"])!;
        const existingPurgeAt = toDateFromTimestampLike(data["purgeAt"]);
        const purgeAt =
          existingPurgeAt !== null
            ? Timestamp.fromDate(existingPurgeAt)
            : Timestamp.fromMillis(expiresAt.getTime() + RETENTION_30_DAYS_MS);

        tx.update(entry.inviteSnap.ref, {
          status: "expired",
          purgeAt,
          updatedAt: nowTs,
        });
        localFlipped += 1;

        if (entry.codeRef !== null && codeExistsByPath.get(entry.codeRef.path) === true) {
          tx.delete(entry.codeRef);
          localDeletedCodes += 1;
        }
      }

      return { flipped: localFlipped, deletedCodes: localDeletedCodes };
    });

    flipped += batchCounts.flipped;
    deletedCodes += batchCounts.deletedCodes;

    if (batchCounts.flipped === 0 || snap.size < INVITE_EXPIRY_BATCH_LIMIT) {
      break;
    }
  }

  return { flipped, deletedCodes };
}

async function deleteByQueryInBatches(params: {
  readonly db: Firestore;
  readonly query: FirebaseFirestore.Query;
  readonly shouldDelete?: (data: DocumentData) => boolean;
}): Promise<{ readonly deleted: number; readonly skipped: number }> {
  const { db, query, shouldDelete } = params;
  let deleted = 0;
  let skipped = 0;
  let lastDoc: QueryDocumentSnapshot | null = null;

  while (true) {
    let pageQuery = query.limit(MAINTENANCE_BATCH_LIMIT);
    if (shouldDelete !== undefined && lastDoc !== null) {
      pageQuery = pageQuery.startAfter(lastDoc);
    }
    const snap = await pageQuery.get();
    if (snap.empty) {
      break;
    }

    const batch = db.batch();
    let batchCount = 0;
    for (const doc of snap.docs) {
      if (shouldDelete !== undefined && !shouldDelete(doc.data())) {
        skipped += 1;
        continue;
      }
      batch.delete(doc.ref);
      batchCount += 1;
    }

    if (batchCount > 0) {
      await batch.commit();
      deleted += batchCount;
    }

    if (snap.size < MAINTENANCE_BATCH_LIMIT) {
      break;
    }
    if (shouldDelete !== undefined) {
      lastDoc = snap.docs[snap.docs.length - 1] ?? null;
    } else if (batchCount === 0) {
      break;
    }
  }

  return { deleted, skipped };
}

async function purgeSoftDeletedOrganizations(params: {
  readonly db: Firestore;
  readonly nowTs: Timestamp;
  readonly logger: StructuredLogger;
}): Promise<{
  readonly queues: number;
  readonly stats: number;
  readonly reviews: number;
  readonly orgsCleared: number;
}> {
  const { db, nowTs, logger } = params;
  const orgsSnap = await db
    .collection("organizations")
    .where("purgeChildrenAt", "<=", nowTs)
    .get();

  let queues = 0;
  let stats = 0;
  let reviews = 0;
  let orgsCleared = 0;

  for (const orgDoc of orgsSnap.docs) {
    const data = orgDoc.data();
    const deletedAt = toDateFromTimestampLike(data["deletedAt"]);
    if (deletedAt === null) {
      continue;
    }
    const orgId = orgDoc.id;

    // QR-17: Delete archived Queues belonging to this soft-deleted Org first.
    const queueResult = await deleteByQueryInBatches({
      db,
      query: db.collection("queues").where("orgId", "==", orgId),
      shouldDelete: (queueData) => queueData["archived"] === true,
    });
    queues += queueResult.deleted;

    if (queueResult.skipped > 0) {
      logger.warn(
        "deleted_org_has_unarchived_queues",
        {
          orgId,
          operation: "hourlyMaintenanceSweep",
          count: queueResult.skipped,
        },
        "Skipped purging Org stats/reviews and clearing purgeChildrenAt because unarchived Queues remain.",
      );
      continue;
    }

    // QR-33: Delete dailyQueueStats belonging to this soft-deleted Org.
    const statsResult = await deleteByQueryInBatches({
      db,
      query: db.collection("dailyQueueStats").where("orgId", "==", orgId),
    });
    stats += statsResult.deleted;

    // QR-39: Delete Reviews belonging to this soft-deleted Org.
    const reviewsResult = await deleteByQueryInBatches({
      db,
      query: db.collection("reviews").where("orgId", "==", orgId),
    });
    reviews += reviewsResult.deleted;

    // Preserve the minimal DB-03 audit stub; clear purgeChildrenAt so we don't re-scan.
    await orgDoc.ref.update({
      purgeChildrenAt: null,
      updatedAt: nowTs,
    });
    orgsCleared += 1;
  }

  return { queues, stats, reviews, orgsCleared };
}

/**
 * Executes the consolidated EV-02 hourly maintenance sweep (AD-03, TR-05, TR-11, TR-20):
 * - Every hour: auto-closes stuck `Serving` Tickets (>= 4h) without affecting ETA/duration/completion rate.
 * - Cairo hour 00: atomic midnight reset with 400-ticket idempotent batches (protecting reopened sessions)
 *   followed by standard-delete retention purges (no managed TTL).
 */
export async function executeHourlyMaintenanceSweep(
  deps: MaintenanceSweepDeps,
): Promise<MaintenanceSweepSummary> {
  const {
    db,
    logger = createStructuredLogger({ component: "maintenance-scheduler" }),
    now = () => new Date(),
    sendCanceledAlert,
    sendApproachingAlerts,
  } = deps;

  const currentDate = now();
  const nowMs = currentDate.getTime();
  const nowTs = Timestamp.fromDate(currentDate);
  const { dateCairo, hourCairo } = getCairoDateTimeInfo(currentDate);
  const isMidnightHour = hourCairo === "00";

  let midnightResetQueues = 0;
  let midnightAutoClosedServingTickets = 0;
  let midnightCanceledTickets = 0;
  let expiredInvitesFlipped = 0;
  let deletedInviteCodes = 0;
  let purgedInvites = 0;
  let purgedTickets = 0;
  let purgedDailyStats = 0;
  let purgedDeletedOrgQueues = 0;
  let purgedDeletedOrgStats = 0;
  let purgedDeletedOrgReviews = 0;
  let purgedDeletedOrgsCleared = 0;
  let purgedCooldowns = 0;
  let purgedRateLimits = 0;
  let purgedIdempotencyKeys = 0;

  try {
    const autoClosedStuckTickets = await sweepStuckServingTickets({
      db,
      nowMs,
      nowTs,
      logger,
      sendApproachingAlerts,
    });

    if (isMidnightHour) {
      // Phase 2a: Gate all non-closed Queues atomically (QR-16).
      const nonClosedSnap = await db
        .collection("queues")
        .where("status", "in", ["open", "paused", "draining"])
        .get();

      const resetTargets: SessionTarget[] = [];
      const targetKeys = new Set<string>();

      for (const queueDoc of nonClosedSnap.docs) {
        const gated = await gateMidnightQueue({
          db,
          queueId: queueDoc.id,
          dateCairo,
          nowTs,
        });
        if (gated.gated) {
          midnightResetQueues += 1;
          midnightAutoClosedServingTickets += gated.autoClosedServing;
          if (gated.target !== null) {
            targetKeys.add(sessionTargetKey(gated.target));
            resetTargets.push(gated.target);
          }
        }
      }

      // Recover any leftover waiting/called Tickets from interrupted prior resets.
      const leftoverTargets = await discoverLeftoverResetTargets({
        db,
        dateCairo,
        existingKeys: targetKeys,
      });
      resetTargets.push(...leftoverTargets);

      // Phase 2b: Idempotent batched cancellations (<= 400 per batch) with per-batch stats & EV-07.
      for (const target of resetTargets) {
        midnightCanceledTickets += await cancelSessionTicketsInBatches({
          db,
          target,
          dateCairo,
          nowTs,
          logger,
          sendCanceledAlert,
        });
      }

      // Phase 3: Standard-delete retention purges (<= 400 per batch, never managed TTL).
      const inviteExpiry = await expirePendingStaffInvites({ db, nowTs });
      expiredInvitesFlipped = inviteExpiry.flipped;
      deletedInviteCodes = inviteExpiry.deletedCodes;

      purgedInvites = (
        await deleteByQueryInBatches({
          db,
          query: db.collection("staffInvites").where("purgeAt", "<=", nowTs),
          shouldDelete: (data) => data["status"] !== "pending",
        })
      ).deleted;

      purgedTickets = (
        await deleteByQueryInBatches({
          db,
          query: db.collection("tickets").where("purgeAt", "<=", nowTs),
        })
      ).deleted;

      purgedDailyStats = (
        await deleteByQueryInBatches({
          db,
          query: db.collection("dailyQueueStats").where("purgeAt", "<=", nowTs),
        })
      ).deleted;

      const deletedOrgs = await purgeSoftDeletedOrganizations({ db, nowTs, logger });
      purgedDeletedOrgQueues = deletedOrgs.queues;
      purgedDeletedOrgStats = deletedOrgs.stats;
      purgedDeletedOrgReviews = deletedOrgs.reviews;
      purgedDeletedOrgsCleared = deletedOrgs.orgsCleared;

      purgedCooldowns = (
        await deleteByQueryInBatches({
          db,
          query: db.collection("rejoinCooldowns").where("expiresAt", "<=", nowTs),
        })
      ).deleted;

      const rateLimitCutoff = Timestamp.fromMillis(nowMs - RATE_LIMIT_RETENTION_MS);
      purgedRateLimits = (
        await deleteByQueryInBatches({
          db,
          query: db.collection("rateLimits").where("updatedAt", "<=", rateLimitCutoff),
        })
      ).deleted;

      purgedIdempotencyKeys = (
        await deleteByQueryInBatches({
          db,
          query: db.collection("idempotencyKeys").where("expiresAt", "<=", nowTs),
        })
      ).deleted;
    }

    return {
      dateCairo,
      hourCairo,
      isMidnightHour,
      autoClosedStuckTickets,
      midnightResetQueues,
      midnightAutoClosedServingTickets,
      midnightCanceledTickets,
      expiredInvitesFlipped,
      deletedInviteCodes,
      purgedInvites,
      purgedTickets,
      purgedDailyStats,
      purgedDeletedOrgQueues,
      purgedDeletedOrgStats,
      purgedDeletedOrgReviews,
      purgedDeletedOrgsCleared,
      purgedCooldowns,
      purgedRateLimits,
      purgedIdempotencyKeys,
    };
  } catch (err) {
    logger.error("maintenance_sweep_failed", {
      operation: "hourlyMaintenanceSweep",
      dateCairo,
      errorCode: "internal_error",
    });
    throw err;
  }
}
