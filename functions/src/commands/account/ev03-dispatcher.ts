import type { DocumentSnapshot, Firestore } from "firebase-admin/firestore";
import {
  dispatchQueueAlerts,
  type NotificationBatchResult,
  type NotificationDispatcherDeps,
  type QueueAlertInput,
} from "../../integrations";
import {
  createStructuredLogger,
  LANGUAGES,
  type Language,
} from "../../shared";
import type { Ev03ApproachingTurnCandidate } from "./types";

const USERS_COLLECTION = "users";
const USER_PRIVATE_COLLECTION = "userPrivate";
const QUEUES_COLLECTION = "queues";

export interface Ev03AlertDispatcherDeps extends NotificationDispatcherDeps {
  readonly db: Firestore;
  readonly operation?: string;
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

/**
 * Creates a post-commit EV-03 approaching-turn alert dispatcher backed by Firestore reads
 * and the pure Notification Dispatcher integration (AD-07, AD-11, EXT-02, DR-16).
 * Reads `users`, `userPrivate`, and `queues` outside transactions and never throws.
 */
export function createEv03AlertDispatcher(
  deps: Ev03AlertDispatcherDeps,
): (candidates: readonly Ev03ApproachingTurnCandidate[]) => Promise<NotificationBatchResult> {
  const { db, operation = "deleteAccount", ...dispatcherDeps } = deps;
  const logger =
    dispatcherDeps.logger ?? createStructuredLogger({ component: "command-api-account" });

  return async (
    candidates: readonly Ev03ApproachingTurnCandidate[],
  ): Promise<NotificationBatchResult> => {
    if (candidates.length === 0) {
      return emptyBatchResult();
    }

    const uniqueUids = [...new Set(candidates.map((c) => c.customerUid))];
    const uniqueQueueIds = [...new Set(candidates.map((c) => c.queueId))];

    let usersById: Map<string, Record<string, unknown>>;
    let privateById: Map<string, Record<string, unknown>>;
    let queuesById: Map<string, Record<string, unknown>>;

    try {
      const [userSnaps, privateSnaps, queueSnaps] = await Promise.all([
        db.getAll(...uniqueUids.map((uid) => db.doc(`${USERS_COLLECTION}/${uid}`))),
        db.getAll(...uniqueUids.map((uid) => db.doc(`${USER_PRIVATE_COLLECTION}/${uid}`))),
        db.getAll(...uniqueQueueIds.map((qId) => db.doc(`${QUEUES_COLLECTION}/${qId}`))),
      ]);

      usersById = indexExistingDocs(userSnaps);
      privateById = indexExistingDocs(privateSnaps);
      queuesById = indexExistingDocs(queueSnaps);
    } catch {
      logger.warn("queue_alert_recipient_lookup_failed", {
        operation,
        eventType: "turn_approaching",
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
          eventType: "turn_approaching",
          queueId: candidate.queueId,
          ticketId: candidate.ticketId,
          reason: "recipient_account_missing",
        });
        continue;
      }

      const privateData = privateById.get(candidate.customerUid);
      const queueData = queuesById.get(candidate.queueId);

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

    const skippedMissingAccountCount = candidates.length - alerts.length;
    const dispatched = await dispatchQueueAlerts(alerts, {
      ...dispatcherDeps,
      logger,
    });

    if (skippedMissingAccountCount === 0) {
      return dispatched;
    }

    return {
      ...dispatched,
      skippedCount: dispatched.skippedCount + skippedMissingAccountCount,
    };
  };
}
