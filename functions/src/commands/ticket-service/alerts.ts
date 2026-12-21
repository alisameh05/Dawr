import type { DocumentSnapshot, Firestore } from "firebase-admin/firestore";
import {
  dispatchQueueAlerts,
  type FcmMessagingLike,
  type NotificationBatchResult,
  type QueueAlertInput,
} from "../../integrations";
import {
  createStructuredLogger,
  LANGUAGES,
  toIsoUtcString,
  type ApproachingTurnCandidate,
  type Language,
  type StructuredLogger,
} from "../../shared";

const USERS_COLLECTION = "users";
const USER_PRIVATE_COLLECTION = "userPrivate";
const QUEUES_COLLECTION = "queues";

export interface TicketServiceAlertDispatcherDeps {
  readonly db: Firestore;
  readonly messaging?: FcmMessagingLike | undefined;
  readonly logger?: StructuredLogger | undefined;
}

export interface TurnCalledAlertCandidate {
  readonly ticketId: string;
  readonly queueId: string;
  readonly ticketNumber: string;
  readonly customerUid: string;
  readonly queueNameAr: string | null;
  readonly queueNameEn: string | null;
  readonly graceTimerMinutes: number;
  readonly graceExpiresAt: Date;
}

export interface TicketMissedAlertCandidate {
  readonly ticketId: string;
  readonly queueId: string;
  readonly ticketNumber: string;
  readonly customerUid: string;
  readonly queueNameAr: string | null;
  readonly queueNameEn: string | null;
}

function emptyBatchResult(failedCount = 0): NotificationBatchResult {
  return {
    results: [],
    sentCount: 0,
    skippedCount: 0,
    staleTokenCount: 0,
    failedCount,
    maxLatencyMs: 0,
  };
}

function indexExistingDocs(
  snaps: readonly DocumentSnapshot[],
): Map<string, Record<string, unknown>> {
  const byId = new Map<string, Record<string, unknown>>();
  for (const snap of snaps) {
    if (snap.exists) {
      const data = snap.data();
      if (data !== undefined) {
        byId.set(snap.id, data);
      }
    }
  }
  return byId;
}

function readLanguage(value: unknown): Language {
  if (typeof value === "string" && LANGUAGES.includes(value as Language)) {
    return value as Language;
  }
  return "ar";
}

function readNullableString(value: unknown): string | null {
  return typeof value === "string" ? value : null;
}

export function createTicketServiceAlertDispatcher(
  deps: TicketServiceAlertDispatcherDeps,
) {
  const logger =
    deps.logger ?? createStructuredLogger({ component: "command-api-ticket-service" });
  const dispatcherDeps = {
    ...(deps.messaging !== undefined ? { messaging: deps.messaging } : {}),
    logger,
  };

  async function lookupRecipients(
    eventType: "turn_called" | "ticket_missed" | "turn_approaching",
    operation: string,
    uids: readonly string[],
    queueIds: readonly string[],
  ): Promise<{
    readonly usersById: Map<string, Record<string, unknown>>;
    readonly privateById: Map<string, Record<string, unknown>>;
    readonly queuesById: Map<string, Record<string, unknown>>;
  } | null> {
    try {
      const [userSnaps, privateSnaps, queueSnaps] = await Promise.all([
        deps.db.getAll(...uids.map((uid) => deps.db.doc(`${USERS_COLLECTION}/${uid}`))),
        deps.db.getAll(...uids.map((uid) => deps.db.doc(`${USER_PRIVATE_COLLECTION}/${uid}`))),
        queueIds.length > 0
          ? deps.db.getAll(...queueIds.map((qId) => deps.db.doc(`${QUEUES_COLLECTION}/${qId}`)))
          : Promise.resolve([] as DocumentSnapshot[]),
      ]);
      return {
        usersById: indexExistingDocs(userSnaps),
        privateById: indexExistingDocs(privateSnaps),
        queuesById: indexExistingDocs(queueSnaps),
      };
    } catch {
      logger.warn("queue_alert_recipient_lookup_failed", {
        operation,
        eventType,
        count: uids.length,
        reason: "recipient_lookup_error",
      });
      return null;
    }
  }

  return {
    async dispatchTurnCalled(
      candidate: TurnCalledAlertCandidate,
      operation = "advanceTicket.callNext",
    ): Promise<NotificationBatchResult> {
      const lookup = await lookupRecipients(
        "turn_called",
        operation,
        [candidate.customerUid],
        [],
      );
      if (lookup === null) {
        return emptyBatchResult(1);
      }
      const userData = lookup.usersById.get(candidate.customerUid);
      if (userData === undefined) {
        logger.info("queue_alert_skipped", {
          eventType: "turn_called",
          queueId: candidate.queueId,
          ticketId: candidate.ticketId,
          reason: "recipient_account_missing",
        });
        return { ...emptyBatchResult(), skippedCount: 1 };
      }
      const privateData = lookup.privateById.get(candidate.customerUid);
      const alert: QueueAlertInput = {
        eventType: "turn_called",
        ticketId: candidate.ticketId,
        queueId: candidate.queueId,
        ticketNumber: candidate.ticketNumber,
        queueNameAr: candidate.queueNameAr,
        queueNameEn: candidate.queueNameEn,
        graceTimerMinutes: candidate.graceTimerMinutes,
        graceExpiresAt: toIsoUtcString(candidate.graceExpiresAt),
        recipient: {
          customerUid: candidate.customerUid,
          isWalkIn: false,
          language: readLanguage(userData["language"]),
          fcmToken: readNullableString(privateData?.["fcmToken"]),
        },
      };
      return dispatchQueueAlerts([alert], dispatcherDeps);
    },

    async dispatchTicketMissed(
      candidate: TicketMissedAlertCandidate,
    ): Promise<NotificationBatchResult> {
      const lookup = await lookupRecipients(
        "ticket_missed",
        "advanceTicket.skip",
        [candidate.customerUid],
        [],
      );
      if (lookup === null) {
        return emptyBatchResult(1);
      }
      const userData = lookup.usersById.get(candidate.customerUid);
      if (userData === undefined) {
        logger.info("queue_alert_skipped", {
          eventType: "ticket_missed",
          queueId: candidate.queueId,
          ticketId: candidate.ticketId,
          reason: "recipient_account_missing",
        });
        return { ...emptyBatchResult(), skippedCount: 1 };
      }
      const privateData = lookup.privateById.get(candidate.customerUid);
      const alert: QueueAlertInput = {
        eventType: "ticket_missed",
        ticketId: candidate.ticketId,
        queueId: candidate.queueId,
        ticketNumber: candidate.ticketNumber,
        queueNameAr: candidate.queueNameAr,
        queueNameEn: candidate.queueNameEn,
        recipient: {
          customerUid: candidate.customerUid,
          isWalkIn: false,
          language: readLanguage(userData["language"]),
          fcmToken: readNullableString(privateData?.["fcmToken"]),
        },
      };
      return dispatchQueueAlerts([alert], dispatcherDeps);
    },

    async dispatchApproachingTurns(
      candidates: readonly ApproachingTurnCandidate[],
      operation: string,
    ): Promise<NotificationBatchResult> {
      if (candidates.length === 0) {
        return emptyBatchResult();
      }
      const uniqueUids = [...new Set(candidates.map((c) => c.customerUid))];
      const uniqueQueueIds = [...new Set(candidates.map((c) => c.queueId))];
      const lookup = await lookupRecipients(
        "turn_approaching",
        operation,
        uniqueUids,
        uniqueQueueIds,
      );
      if (lookup === null) {
        return emptyBatchResult(candidates.length);
      }

      const alerts: QueueAlertInput[] = [];
      for (const candidate of candidates) {
        const userData = lookup.usersById.get(candidate.customerUid);
        if (userData === undefined) {
          logger.info("queue_alert_skipped", {
            eventType: "turn_approaching",
            queueId: candidate.queueId,
            ticketId: candidate.ticketId,
            reason: "recipient_account_missing",
          });
          continue;
        }
        const privateData = lookup.privateById.get(candidate.customerUid);
        const queueData = lookup.queuesById.get(candidate.queueId);
        alerts.push({
          eventType: "turn_approaching",
          ticketId: candidate.ticketId,
          queueId: candidate.queueId,
          ticketNumber: candidate.ticketNumber,
          queueNameAr: readNullableString(queueData?.["nameAr"]),
          queueNameEn: readNullableString(queueData?.["nameEn"]),
          peopleAhead: candidate.peopleAhead,
          recipient: {
            customerUid: candidate.customerUid,
            isWalkIn: false,
            language: readLanguage(userData["language"]),
            fcmToken: readNullableString(privateData?.["fcmToken"]),
          },
        });
      }

      const skippedMissing = candidates.length - alerts.length;
      const dispatched = await dispatchQueueAlerts(alerts, dispatcherDeps);
      if (skippedMissing === 0) {
        return dispatched;
      }
      return {
        ...dispatched,
        skippedCount: dispatched.skippedCount + skippedMissing,
      };
    },
  };
}
