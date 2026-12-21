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
  type Language,
  type StructuredLogger,
} from "../../shared";

const USERS_COLLECTION = "users";
const USER_PRIVATE_COLLECTION = "userPrivate";
const LOOKUP_CHUNK_SIZE = 400;

export interface SessionAlertTicketCandidate {
  readonly ticketId: string;
  readonly queueId: string;
  readonly ticketNumber: string;
  readonly customerUid: string;
  readonly queueNameAr: string | null;
  readonly queueNameEn: string | null;
}

export interface QueueSessionAlertDispatcherDeps {
  readonly db: Firestore;
  readonly messaging?: FcmMessagingLike | undefined;
  readonly logger?: StructuredLogger | undefined;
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

function readLanguage(value: unknown): Language {
  if (typeof value === "string" && LANGUAGES.includes(value as Language)) {
    return value as Language;
  }
  return "ar";
}

function readNullableString(value: unknown): string | null {
  return typeof value === "string" ? value : null;
}

async function batchReadDocs(
  db: Firestore,
  collection: string,
  ids: readonly string[],
): Promise<Map<string, Record<string, unknown>>> {
  const byId = new Map<string, Record<string, unknown>>();
  for (let i = 0; i < ids.length; i += LOOKUP_CHUNK_SIZE) {
    const chunk = ids.slice(i, i + LOOKUP_CHUNK_SIZE);
    const snaps: DocumentSnapshot[] = await db.getAll(
      ...chunk.map((id) => db.doc(`${collection}/${id}`)),
    );
    for (const snap of snaps) {
      if (snap.exists) {
        const data = snap.data();
        if (data !== undefined) {
          byId.set(snap.id, data);
        }
      }
    }
  }
  return byId;
}

export function createQueueSessionAlertDispatcher(deps: QueueSessionAlertDispatcherDeps) {
  const logger =
    deps.logger ?? createStructuredLogger({ component: "command-api-queue-sessions" });

  async function dispatch(
    eventType: "queue_paused" | "queue_closed_canceled",
    candidates: readonly SessionAlertTicketCandidate[],
  ): Promise<NotificationBatchResult> {
    if (candidates.length === 0) {
      return emptyBatchResult();
    }

    const uniqueUids = [...new Set(candidates.map((c) => c.customerUid))];
    let usersById: Map<string, Record<string, unknown>>;
    let privateById: Map<string, Record<string, unknown>>;
    try {
      [usersById, privateById] = await Promise.all([
        batchReadDocs(deps.db, USERS_COLLECTION, uniqueUids),
        batchReadDocs(deps.db, USER_PRIVATE_COLLECTION, uniqueUids),
      ]);
    } catch {
      logger.warn("queue_alert_recipient_lookup_failed", {
        operation: eventType === "queue_paused" ? "transitionQueueStatus.pause" : "transitionQueueStatus.closeCancel",
        eventType,
        count: candidates.length,
        reason: "recipient_lookup_error",
      });
      return emptyBatchResult(candidates.length);
    }

    const alerts: QueueAlertInput[] = [];
    for (const candidate of candidates) {
      const userData = usersById.get(candidate.customerUid);
      if (userData === undefined) {
        logger.info("queue_alert_skipped", {
          eventType,
          queueId: candidate.queueId,
          ticketId: candidate.ticketId,
          reason: "recipient_account_missing",
        });
        continue;
      }

      const privateData = privateById.get(candidate.customerUid);
      const base = {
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

      if (eventType === "queue_paused") {
        alerts.push({ ...base, eventType: "queue_paused" });
      } else {
        alerts.push({
          ...base,
          eventType: "queue_closed_canceled",
          reason: "manual_close",
        });
      }
    }

    const skippedMissingAccount = candidates.length - alerts.length;
    const dispatched = await dispatchQueueAlerts(alerts, {
      ...(deps.messaging !== undefined ? { messaging: deps.messaging } : {}),
      logger,
    });

    if (skippedMissingAccount === 0) {
      return dispatched;
    }
    return {
      ...dispatched,
      skippedCount: dispatched.skippedCount + skippedMissingAccount,
    };
  }

  return {
    dispatchQueuePaused(candidates: readonly SessionAlertTicketCandidate[]) {
      return dispatch("queue_paused", candidates);
    },
    dispatchQueueClosedCanceled(candidates: readonly SessionAlertTicketCandidate[]) {
      return dispatch("queue_closed_canceled", candidates);
    },
  };
}
