import { FieldValue, Timestamp, type Firestore } from "firebase-admin/firestore";
import {
  assertPlainObject,
  createDawrError,
  getStaffReadableUntilForCairoDate,
  QUEUE_STATUSES,
  readRequiredResourceId,
  toIsoUtcString,
  type QueueStatus,
  type StructuredLogger,
  type TicketStatus,
} from "../../shared";
import type { Ev03ApproachingTurnCandidate } from "../account/types";
import { findNewApproachingTurns, isApproachingAlertEligible } from "./alerts";

const MS_PER_MINUTE = 60_000;
const MS_PER_DAY = 86_400_000;
const COOLDOWN_MS = 5 * MS_PER_MINUTE;
const RETENTION_MS = 365 * MS_PER_DAY;

export interface CancelTicketResponse {
  readonly ticket: {
    readonly ticketId: string;
    readonly queueId: string;
    readonly orgId: string;
    readonly sessionId: string;
    readonly orgNameAr: string | null;
    readonly orgNameEn: string | null;
    readonly queueNameAr: string | null;
    readonly queueNameEn: string | null;
    readonly ticketNumber: string;
    readonly sequenceNumber: number;
    readonly isWalkIn: false;
    readonly customerUid: string | null;
    readonly displayLabel: string | null;
    readonly status: "canceled";
    readonly joinedAt: string;
    readonly calledAt: string | null;
    readonly graceExpiresAt: null;
    readonly servingStartedAt: string | null;
    readonly completedAt: string | null;
    readonly finalizedAt: string;
    readonly waitDurationSeconds: number | null;
    readonly serviceDurationSeconds: number | null;
    readonly reviewed: boolean;
  };
  readonly cooldownUntil: string;
}

interface TicketRecord {
  readonly queueId: string;
  readonly orgId: string;
  readonly sessionId: string;
  readonly orgNameAr: string | null;
  readonly orgNameEn: string | null;
  readonly queueNameAr: string | null;
  readonly queueNameEn: string | null;
  readonly ticketNumber: string;
  readonly sequenceNumber: number;
  readonly isWalkIn: boolean;
  readonly customerUid: string | null;
  readonly displayLabel: string | null;
  readonly status: TicketStatus;
  readonly joinedAt: Timestamp;
  readonly calledAt: Timestamp | null;
  readonly servingStartedAt: Timestamp | null;
  readonly completedAt: Timestamp | null;
  readonly waitDurationSeconds: number | null;
  readonly serviceDurationSeconds: number | null;
  readonly reviewed: boolean;
  readonly statsDateCairo: string;
  readonly approachingAlertSent: boolean;
}

interface QueueRecord {
  readonly status: QueueStatus;
  readonly currentSessionId: string | null;
  readonly countedSessionTickets: number;
  readonly activeTicketId: string | null;
  readonly alertThreshold: number;
}

interface ProjectionRecord {
  readonly waitingTicketIds: readonly string[];
}

interface CancellationDeps {
  readonly db: Firestore;
  readonly logger: StructuredLogger;
  readonly now?: () => Date;
  readonly onApproachingTurnEligible: (
    candidates: readonly Ev03ApproachingTurnCandidate[],
  ) => void | Promise<void>;
}

function nullableUtc(value: Timestamp | null): string | null {
  return value == null ? null : toIsoUtcString(value.toDate());
}

function toCanceledTicket(ticketId: string, ticket: TicketRecord, now: Date): CancelTicketResponse["ticket"] {
  return {
    ticketId,
    queueId: ticket.queueId,
    orgId: ticket.orgId,
    sessionId: ticket.sessionId,
    orgNameAr: ticket.orgNameAr ?? null,
    orgNameEn: ticket.orgNameEn ?? null,
    queueNameAr: ticket.queueNameAr ?? null,
    queueNameEn: ticket.queueNameEn ?? null,
    ticketNumber: ticket.ticketNumber,
    sequenceNumber: ticket.sequenceNumber,
    isWalkIn: false,
    customerUid: ticket.customerUid,
    displayLabel: ticket.displayLabel ?? null,
    status: "canceled",
    joinedAt: toIsoUtcString(ticket.joinedAt.toDate()),
    calledAt: nullableUtc(ticket.calledAt),
    graceExpiresAt: null,
    servingStartedAt: nullableUtc(ticket.servingStartedAt),
    completedAt: nullableUtc(ticket.completedAt),
    finalizedAt: toIsoUtcString(now),
    waitDurationSeconds: ticket.waitDurationSeconds ?? null,
    serviceDurationSeconds: ticket.serviceDurationSeconds ?? null,
    reviewed: ticket.reviewed,
  };
}

export function buildInitialCanceledDailyStats(params: {
  readonly orgId: string;
  readonly queueId: string;
  readonly dateCairo: string;
  readonly canceledCount: number;
  readonly updatedAt: Timestamp;
}) {
  const dayEnd = getStaffReadableUntilForCairoDate(params.dateCairo);
  return {
    orgId: params.orgId,
    queueId: params.queueId,
    dateCairo: params.dateCairo,
    completedCount: 0,
    autoClosedCount: 0,
    missedCount: 0,
    canceledCount: params.canceledCount,
    totalWaitSeconds: 0,
    waitSampleCount: 0,
    totalValidServiceSeconds: 0,
    validServiceSampleCount: 0,
    hourlyCounts: {},
    staffReadableUntil: Timestamp.fromDate(dayEnd),
    purgeAt: Timestamp.fromMillis(dayEnd.getTime() + RETENTION_MS),
    updatedAt: params.updatedAt,
  };
}

function initialCanceledStats(ticket: TicketRecord, updatedAt: Timestamp) {
  return buildInitialCanceledDailyStats({
    orgId: ticket.orgId,
    queueId: ticket.queueId,
    dateCairo: ticket.statsDateCairo,
    canceledCount: 1,
    updatedAt,
  });
}

export async function executeCancelTicket(
  deps: CancellationDeps,
  auth: { readonly uid: string; readonly role: unknown },
  rawData: unknown,
): Promise<CancelTicketResponse> {
  if (auth.role !== "customer") {
    throw createDawrError("forbidden_role");
  }
  const ticketId = readRequiredResourceId(assertPlainObject(rawData), "ticketId");
  const { db, logger, now = () => new Date(), onApproachingTurnEligible } = deps;
  const { result, candidates } = await db.runTransaction(async (tx) => {
    // Serialize with account deletion and the Customer document lock used by API-16.
    const customer = await tx.get(db.doc(`users/${auth.uid}`));
    if (!customer.exists) {
      throw createDawrError("not_found");
    }
    if (customer.get("role") !== "customer") {
      throw createDawrError("forbidden_role");
    }

    const ticketRef = db.doc(`tickets/${ticketId}`);
    const ticket = (await tx.get(ticketRef)).data() as TicketRecord | undefined;
    if (!ticket || ticket.customerUid !== auth.uid || ticket.isWalkIn !== false) {
      throw createDawrError("not_found");
    }
    if (ticket.status === "serving") {
      throw createDawrError("ticket_already_serving");
    }
    if (ticket.status !== "waiting" && ticket.status !== "called") {
      throw createDawrError("invalid_ticket_state");
    }

    const queueRef = db.doc(`queues/${ticket.queueId}`);
    const projectionRef = db.doc(`publicQueueProjections/${ticket.queueId}`);
    const statsRef = db.doc(`dailyQueueStats/${ticket.queueId}_${ticket.statsDateCairo}`);
    const [queueSnap, projectionSnap, statsSnap] = await tx.getAll(queueRef, projectionRef, statsRef);
    const queue = queueSnap?.data() as QueueRecord | undefined;
    const projection = projectionSnap?.data() as ProjectionRecord | undefined;
    if (
      !queue ||
      !projection ||
      !statsSnap ||
      !QUEUE_STATUSES.includes(queue.status) ||
      !Array.isArray(projection.waitingTicketIds) ||
      !projection.waitingTicketIds.every((id) => typeof id === "string") ||
      !Number.isInteger(queue.alertThreshold) ||
      queue.alertThreshold <= 0 ||
      !Number.isInteger(queue.countedSessionTickets) ||
      queue.countedSessionTickets < 0
    ) {
      throw createDawrError("internal_error");
    }

    const waitingTicketIds = ticket.status === "waiting"
      ? projection.waitingTicketIds.filter((id) => id !== ticketId)
      : projection.waitingTicketIds;
    const clearActiveSlot = ticket.status === "called" && queue.activeTicketId === ticketId;
    const hasActiveTicket = !clearActiveSlot && queue.activeTicketId !== null;
    const status = queue.status === "draining" && !hasActiveTicket && waitingTicketIds.length === 0
      ? "closed"
      : queue.status;
    const countedSessionTickets = queue.currentSessionId === ticket.sessionId
      ? Math.max(0, queue.countedSessionTickets - 1)
      : queue.countedSessionTickets;
    const crossing = findNewApproachingTurns(
      {
        waitingTicketIds: projection.waitingTicketIds,
        hasActiveTicket: queue.activeTicketId !== null,
      },
      { waitingTicketIds, hasActiveTicket },
      queue.alertThreshold,
    );
    const alerts = await Promise.all(crossing.map(async ({ ticketId, peopleAhead }) => {
      const snap = await tx.get(db.doc(`tickets/${ticketId}`));
      const waiting = snap.data() as TicketRecord | undefined;
      if (!waiting || waiting.queueId !== ticket.queueId || !isApproachingAlertEligible(waiting)) {
        return null;
      }
      const candidate: Ev03ApproachingTurnCandidate = {
        ticketId,
        queueId: ticket.queueId,
        orgId: ticket.orgId,
        customerUid: waiting.customerUid,
        ticketNumber: waiting.ticketNumber,
        peopleAhead,
      };
      return { ref: snap.ref, candidate };
    }));

    const finalizedAt = now();
    const updatedAt = Timestamp.fromDate(finalizedAt);
    const expiresAt = Timestamp.fromMillis(updatedAt.toMillis() + COOLDOWN_MS);
    tx.update(ticketRef, {
      status: "canceled",
      finalizedAt: updatedAt,
      purgeAt: Timestamp.fromMillis(updatedAt.toMillis() + RETENTION_MS),
      callNonce: null,
      graceExpiresAt: null,
    });
    tx.update(queueRef, {
      status, updatedAt, countedSessionTickets,
      ...(clearActiveSlot ? {
        activeTicketId: null, activeTicketNumber: null, activeTicketStatus: null,
      } : {}),
    });
    tx.update(projectionRef, {
      status, updatedAt, countedSessionTickets, waitingTicketIds,
      ...(clearActiveSlot ? { nowServingNumber: null, activeTicketStatus: null } : {}),
    });
    tx.set(db.doc(`rejoinCooldowns/${auth.uid}_${ticket.queueId}`), {
      uid: auth.uid,
      queueId: ticket.queueId,
      createdAt: updatedAt,
      expiresAt,
    });
    if (statsSnap.exists) {
      tx.update(statsRef, { canceledCount: FieldValue.increment(1), updatedAt });
    } else {
      tx.create(statsRef, initialCanceledStats(ticket, updatedAt));
    }
    const candidates: Ev03ApproachingTurnCandidate[] = [];
    for (const alert of alerts) {
      if (alert !== null) {
        tx.update(alert.ref, { approachingAlertSent: true });
        candidates.push(alert.candidate);
      }
    }
    return {
      result: {
        ticket: toCanceledTicket(ticketId, ticket, finalizedAt),
        cooldownUntil: toIsoUtcString(expiresAt.toDate()),
      },
      candidates,
    };
  });

  if (candidates.length > 0) {
    try {
      await onApproachingTurnEligible(candidates);
    } catch {
      logger.warn("ev03_handoff_hook_failed", {
        operation: "cancelTicket",
        queueId: result.ticket.queueId,
        count: candidates.length,
      });
    }
  }
  return result;
}
