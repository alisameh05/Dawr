import { FieldValue, Timestamp, type Firestore } from "firebase-admin/firestore";
import type { TaskQueueOptions } from "firebase-functions/v2/tasks";
import {
  assertPlainObject,
  createDawrError,
  createStructuredLogger,
  DAWR_REGION,
  findNewApproachingTurns,
  getStaffReadableUntilForCairoDate,
  isApproachingAlertEligible,
  QUEUE_STATUSES,
  readRequiredResourceId,
  readRequiredUuidV4,
  toDateFromTimestampLike,
  type ApproachingTurnCandidate,
  type QueueStatus,
  type StructuredLogger,
  type TicketStatus,
} from "../shared";

export const AUTO_SKIP_QUEUE_NAME = "autoSkipGraceTimer" as const;
export const AUTO_SKIP_DISPATCH_DEADLINE_SECONDS = 60 as const;
export const WORKER_SERVICE_ACCOUNT = "dawr-worker-sa@" as const;

const RETENTION_365_DAYS_MS = 365 * 24 * 60 * 60 * 1000;
const UTC_ISO_PATTERN = /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})(?:\.(\d{1,3}))?Z$/;

export const AUTO_SKIP_RETRY_CONFIG = {
  maxAttempts: 5,
  minBackoffSeconds: 5,
  maxBackoffSeconds: 30,
  maxDoublings: 2,
} as const;

export const AUTO_SKIP_WORKER_OPTIONS: TaskQueueOptions = {
  region: DAWR_REGION,
  serviceAccount: WORKER_SERVICE_ACCOUNT,
  maxInstances: 2,
  timeoutSeconds: AUTO_SKIP_DISPATCH_DEADLINE_SECONDS,
  invoker: "private",
  retryConfig: AUTO_SKIP_RETRY_CONFIG,
};

export interface AutoSkipTaskPayload {
  readonly orgId: string;
  readonly queueId: string;
  readonly ticketId: string;
  readonly callNonce: string;
  readonly graceExpiresAt: string;
  readonly graceExpiresAtDate: Date;
}

export interface TicketMissedAlertEvent {
  readonly eventType: "ticket_missed";
  readonly ticketId: string;
  readonly queueId: string;
  readonly orgId: string;
  readonly customerUid: string;
  readonly ticketNumber: string;
}

export type AutoSkipAlertSender = (
  event: TicketMissedAlertEvent,
) => void | Promise<void>;

export type AutoSkipApproachingAlertSender = (
  candidates: readonly ApproachingTurnCandidate[],
) => void | Promise<void>;

export type AutoSkipNoopReason =
  | "ticket_not_found"
  | "org_mismatch"
  | "queue_mismatch"
  | "not_called"
  | "nonce_mismatch"
  | "grace_expiry_mismatch";

export type AutoSkipResult =
  | {
      readonly outcome: "missed";
      readonly ticketId: string;
      readonly queueId: string;
      readonly orgId: string;
      readonly finalizedAt: Date;
      readonly queueClosed: boolean;
      readonly alertEligible: boolean;
    }
  | {
      readonly outcome: "noop";
      readonly reason: AutoSkipNoopReason;
      readonly ticketId: string;
      readonly queueId: string;
      readonly orgId: string;
    };

export interface AutoSkipDeps {
  readonly db: Firestore;
  readonly logger?: StructuredLogger;
  readonly now?: () => Date;
  readonly sendMissedAlert?: AutoSkipAlertSender;
  readonly sendApproachingAlerts?: AutoSkipApproachingAlertSender;
}

interface QueueDoc {
  readonly orgId?: unknown;
  readonly status?: unknown;
  readonly activeTicketId?: unknown;
  readonly alertThreshold?: unknown;
}

interface TicketDoc {
  readonly orgId?: unknown;
  readonly queueId?: unknown;
  readonly ticketNumber?: unknown;
  readonly status?: unknown;
  readonly callNonce?: unknown;
  readonly graceExpiresAt?: unknown;
  readonly isWalkIn?: unknown;
  readonly customerUid?: unknown;
  readonly statsDateCairo?: unknown;
}

interface ProjectionDoc {
  readonly waitingTicketIds?: unknown;
}

function parseUtcIsoTimestamp(raw: unknown, field: string): {
  readonly value: string;
  readonly date: Date;
} {
  if (typeof raw !== "string") {
    throw createDawrError("invalid_input", {
      message: `Invalid field "${field}".`,
      params: { field },
    });
  }
  const trimmed = raw.trim();
  const match = UTC_ISO_PATTERN.exec(trimmed);
  if (!match) {
    throw createDawrError("invalid_input", {
      message: `Invalid UTC ISO timestamp for "${field}".`,
      params: { field },
    });
  }
  const year = Number(match[1]);
  const month = Number(match[2]);
  const day = Number(match[3]);
  const hour = Number(match[4]);
  const minute = Number(match[5]);
  const second = Number(match[6]);
  const ms = match[7] ? Number(match[7].padEnd(3, "0")) : 0;

  const date = new Date(Date.UTC(year, month - 1, day, hour, minute, second, ms));
  if (
    Number.isNaN(date.getTime()) ||
    date.getUTCFullYear() !== year ||
    date.getUTCMonth() + 1 !== month ||
    date.getUTCDate() !== day ||
    date.getUTCHours() !== hour ||
    date.getUTCMinutes() !== minute ||
    date.getUTCSeconds() !== second
  ) {
    throw createDawrError("invalid_input", {
      message: `Non-existent UTC timestamp for "${field}".`,
      params: { field },
    });
  }
  return { value: trimmed, date };
}

/**
 * Validates an incoming EV-01 `autoSkipGraceTimer` Cloud Tasks payload.
 */
export function parseAutoSkipPayload(rawData: unknown): AutoSkipTaskPayload {
  const data = assertPlainObject(rawData);
  const orgId = readRequiredResourceId(data, "orgId");
  const queueId = readRequiredResourceId(data, "queueId");
  const ticketId = readRequiredResourceId(data, "ticketId");
  const callNonce = readRequiredUuidV4(data, "callNonce");
  const grace = parseUtcIsoTimestamp(data["graceExpiresAt"], "graceExpiresAt");

  return {
    orgId,
    queueId,
    ticketId,
    callNonce,
    graceExpiresAt: grace.value,
    graceExpiresAtDate: grace.date,
  };
}

function sameUtcSecond(a: Date, b: Date): boolean {
  return Math.floor(a.getTime() / 1000) === Math.floor(b.getTime() / 1000);
}

function buildInitialMissedStats(params: {
  readonly orgId: string;
  readonly queueId: string;
  readonly dateCairo: string;
  readonly updatedAt: Timestamp;
}): Record<string, unknown> {
  const dayEnd = getStaffReadableUntilForCairoDate(params.dateCairo);
  return {
    orgId: params.orgId,
    queueId: params.queueId,
    dateCairo: params.dateCairo,
    completedCount: 0,
    autoClosedCount: 0,
    missedCount: 1,
    canceledCount: 0,
    totalWaitSeconds: 0,
    waitSampleCount: 0,
    totalValidServiceSeconds: 0,
    validServiceSampleCount: 0,
    hourlyCounts: {},
    staffReadableUntil: Timestamp.fromDate(dayEnd),
    purgeAt: Timestamp.fromMillis(dayEnd.getTime() + RETENTION_365_DAYS_MS),
    updatedAt: params.updatedAt,
  };
}

function noopOutcome(
  payload: AutoSkipTaskPayload,
  reason: AutoSkipNoopReason,
): {
  readonly result: AutoSkipResult;
  readonly alertEvent: null;
  readonly approachingAlerts: ApproachingTurnCandidate[];
} {
  return {
    result: {
      outcome: "noop",
      reason,
      ticketId: payload.ticketId,
      queueId: payload.queueId,
      orgId: payload.orgId,
    },
    alertEvent: null,
    approachingAlerts: [],
  };
}

/**
 * Executes an idempotent EV-01 Auto-Skip Grace Timer transition inside a single
 * Firestore transaction (AD-02, DR-11, DR-12, TR-04), emitting EV-05 after commit.
 */
export async function executeAutoSkipGraceTimer(
  deps: AutoSkipDeps,
  rawData: unknown,
): Promise<AutoSkipResult> {
  const payload = parseAutoSkipPayload(rawData);
  const {
    db,
    logger = createStructuredLogger({ component: "timer-worker-auto-skip" }),
    now = () => new Date(),
    sendMissedAlert,
    sendApproachingAlerts,
  } = deps;

  const txOutcome = await db.runTransaction<{
    readonly result: AutoSkipResult;
    readonly alertEvent: TicketMissedAlertEvent | null;
    readonly approachingAlerts: ApproachingTurnCandidate[];
  }>(async (tx) => {
    const ticketRef = db.doc(`tickets/${payload.ticketId}`);
    const queueRef = db.doc(`queues/${payload.queueId}`);
    const projectionRef = db.doc(`publicQueueProjections/${payload.queueId}`);

    const [ticketSnap, queueSnap, projectionSnap] = await tx.getAll(
      ticketRef,
      queueRef,
      projectionRef,
    );

    if (!ticketSnap?.exists) {
      return noopOutcome(payload, "ticket_not_found");
    }

    const ticket = ticketSnap.data() as TicketDoc;
    if (ticket.orgId !== payload.orgId) {
      return noopOutcome(payload, "org_mismatch");
    }
    if (ticket.queueId !== payload.queueId) {
      return noopOutcome(payload, "queue_mismatch");
    }

    const status = ticket.status as TicketStatus | undefined;
    if (status !== "called") {
      return noopOutcome(payload, "not_called");
    }

    if (ticket.callNonce !== payload.callNonce) {
      return noopOutcome(payload, "nonce_mismatch");
    }

    const storedGrace = toDateFromTimestampLike(ticket.graceExpiresAt);
    if (storedGrace === null || !sameUtcSecond(storedGrace, payload.graceExpiresAtDate)) {
      return noopOutcome(payload, "grace_expiry_mismatch");
    }

    const queue = queueSnap?.data() as QueueDoc | undefined;
    if (!queueSnap?.exists || !queue || queue.orgId !== payload.orgId) {
      return noopOutcome(payload, "queue_mismatch");
    }

    const finalizedAt = now();
    if (finalizedAt.getTime() < storedGrace.getTime()) {
      // Retry via Cloud Tasks rather than acknowledging early and dropping the timer.
      throw createDawrError("conflict_retry", {
        message: "Grace timer has not expired yet.",
      });
    }

    const statsDateCairo = typeof ticket.statsDateCairo === "string" ? ticket.statsDateCairo : null;
    if (statsDateCairo === null) {
      throw createDawrError("internal_error", {
        message: "Called Ticket is missing statsDateCairo.",
      });
    }

    const queueStatus = queue.status;
    if (typeof queueStatus !== "string" || !QUEUE_STATUSES.includes(queueStatus as QueueStatus)) {
      throw createDawrError("internal_error", {
        message: "Queue has invalid status.",
      });
    }

    const projection = projectionSnap?.data() as ProjectionDoc | undefined;
    const projectionExists = projectionSnap?.exists === true && projection !== undefined;
    const waitingTicketIds =
      projectionExists && Array.isArray(projection.waitingTicketIds)
        ? projection.waitingTicketIds.filter((id): id is string => typeof id === "string")
        : [];

    const statsRef = db.doc(`dailyQueueStats/${payload.queueId}_${statsDateCairo}`);
    const statsSnap = await tx.get(statsRef);

    const updatedAt = Timestamp.fromDate(finalizedAt);
    const purgeAt = Timestamp.fromMillis(updatedAt.toMillis() + RETENTION_365_DAYS_MS);

    const clearActiveSlot = queue.activeTicketId === payload.ticketId;
    const hasActiveTicket = !clearActiveSlot && queue.activeTicketId !== null && queue.activeTicketId !== undefined;
    const nextQueueStatus: QueueStatus =
      queueStatus === "draining" &&
      projectionExists &&
      !hasActiveTicket &&
      waitingTicketIds.length === 0
        ? "closed"
        : (queueStatus as QueueStatus);

    const alertThreshold =
      typeof queue.alertThreshold === "number" &&
      Number.isInteger(queue.alertThreshold) &&
      queue.alertThreshold > 0
        ? queue.alertThreshold
        : 2;
    const crossings = clearActiveSlot
      ? findNewApproachingTurns(
          { waitingTicketIds, hasActiveTicket: true },
          { waitingTicketIds, hasActiveTicket: false },
          alertThreshold,
        )
      : [];
    const crossingSnaps =
      crossings.length > 0
        ? await tx.getAll(...crossings.map((c) => db.doc(`tickets/${c.ticketId}`)))
        : [];
    const approachingClaims: Array<{
      readonly ref: FirebaseFirestore.DocumentReference;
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
        cData["orgId"] !== payload.orgId ||
        cData["queueId"] !== payload.queueId ||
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
          queueId: payload.queueId,
          orgId: payload.orgId,
          customerUid: cData["customerUid"] as string,
          ticketNumber: String(cData["ticketNumber"] ?? ""),
          peopleAhead: crossing.peopleAhead,
        },
      });
    }

    tx.update(ticketRef, {
      status: "missed",
      callNonce: null,
      graceExpiresAt: null,
      finalizedAt: updatedAt,
      purgeAt,
    });

    tx.update(queueRef, {
      status: nextQueueStatus,
      updatedAt,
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
        status: nextQueueStatus,
        updatedAt,
        ...(clearActiveSlot
          ? {
              nowServingNumber: null,
              activeTicketStatus: null,
            }
          : {}),
      });
    }

    if (statsSnap.exists) {
      tx.update(statsRef, {
        missedCount: FieldValue.increment(1),
        updatedAt,
      });
    } else {
      tx.create(
        statsRef,
        buildInitialMissedStats({
          orgId: payload.orgId,
          queueId: payload.queueId,
          dateCairo: statsDateCairo,
          updatedAt,
        }),
      );
    }

    const approachingAlerts: ApproachingTurnCandidate[] = [];
    for (const claim of approachingClaims) {
      tx.update(claim.ref, { approachingAlertSent: true });
      approachingAlerts.push(claim.candidate);
    }

    const alertEvent: TicketMissedAlertEvent | null =
      ticket.isWalkIn === false &&
      typeof ticket.customerUid === "string" &&
      ticket.customerUid.length > 0 &&
      typeof ticket.ticketNumber === "string"
        ? {
            eventType: "ticket_missed",
            ticketId: payload.ticketId,
            queueId: payload.queueId,
            orgId: payload.orgId,
            customerUid: ticket.customerUid,
            ticketNumber: ticket.ticketNumber,
          }
        : null;

    return {
      result: {
        outcome: "missed",
        ticketId: payload.ticketId,
        queueId: payload.queueId,
        orgId: payload.orgId,
        finalizedAt,
        queueClosed: queueStatus !== "closed" && nextQueueStatus === "closed",
        alertEligible: alertEvent !== null,
      },
      alertEvent,
      approachingAlerts,
    };
  });

  if (txOutcome.alertEvent !== null && sendMissedAlert !== undefined) {
    try {
      await sendMissedAlert(txOutcome.alertEvent);
    } catch {
      logger.warn("ev05_alert_dispatch_failed", {
        orgId: txOutcome.alertEvent.orgId,
        queueId: txOutcome.alertEvent.queueId,
        ticketId: txOutcome.alertEvent.ticketId,
        operation: "autoSkipGraceTimer",
        errorCode: "internal_error",
      });
    }
  }

  if (txOutcome.approachingAlerts.length > 0 && sendApproachingAlerts !== undefined) {
    try {
      await sendApproachingAlerts(txOutcome.approachingAlerts);
    } catch {
      logger.warn("ev03_alert_dispatch_failed", {
        orgId: payload.orgId,
        queueId: payload.queueId,
        operation: "autoSkipGraceTimer",
        count: txOutcome.approachingAlerts.length,
        errorCode: "internal_error",
      });
    }
  }

  return txOutcome.result;
}
