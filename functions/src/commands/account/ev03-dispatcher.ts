import type { Firestore } from "firebase-admin/firestore";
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
import type { Ev03ApproachingTurnCandidate } from "./types";

const USERS_COLLECTION = "users";
const USER_PRIVATE_COLLECTION = "userPrivate";
const QUEUES_COLLECTION = "queues";

export interface Ev03AlertDispatcherDeps {
  readonly db: Firestore;
  readonly messaging?: FcmMessagingLike;
  readonly logger?: StructuredLogger;
  readonly clock?: () => number;
  readonly generateEventId?: () => string;
}

function emptyBatchResult(): NotificationBatchResult {
  return {
    results: [],
    sentCount: 0,
    skippedCount: 0,
    staleTokenCount: 0,
    failedCount: 0,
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

/**
 * Creates a post-commit EV-03 approaching-turn alert dispatcher backed by Firestore reads
 * and the pure Notification Dispatcher integration (AD-07, AD-11, EXT-02, DR-16).
 * Reads `users`, `userPrivate`, and `queues` outside transactions and never throws.
 */
export function createEv03AlertDispatcher(
  deps: Ev03AlertDispatcherDeps,
): (candidates: readonly Ev03ApproachingTurnCandidate[]) => Promise<NotificationBatchResult> {
  const logger = deps.logger ?? createStructuredLogger({ component: "command-api-account" });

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
        deps.db.getAll(...uniqueUids.map((uid) => deps.db.doc(`${USERS_COLLECTION}/${uid}`))),
        deps.db.getAll(
          ...uniqueUids.map((uid) => deps.db.doc(`${USER_PRIVATE_COLLECTION}/${uid}`)),
        ),
        deps.db.getAll(...uniqueQueueIds.map((qId) => deps.db.doc(`${QUEUES_COLLECTION}/${qId}`))),
      ]);

      usersById = new Map();
      for (const snap of userSnaps) {
        if (snap.exists) {
          const data = snap.data();
          if (data !== undefined) {
            usersById.set(snap.id, data);
          }
        }
      }

      privateById = new Map();
      for (const snap of privateSnaps) {
        if (snap.exists) {
          const data = snap.data();
          if (data !== undefined) {
            privateById.set(snap.id, data);
          }
        }
      }

      queuesById = new Map();
      for (const snap of queueSnaps) {
        if (snap.exists) {
          const data = snap.data();
          if (data !== undefined) {
            queuesById.set(snap.id, data);
          }
        }
      }
    } catch {
      logger.warn("queue_alert_recipient_lookup_failed", {
        operation: "deleteAccount",
        eventType: "turn_approaching",
        count: candidates.length,
        reason: "recipient_lookup_error",
      });
      return {
        results: [],
        sentCount: 0,
        skippedCount: 0,
        staleTokenCount: 0,
        failedCount: candidates.length,
        maxLatencyMs: 0,
      };
    }

    const alerts: QueueAlertInput[] = [];
    for (const candidate of candidates) {
      const userData = usersById.get(candidate.customerUid);
      if (userData === undefined) {
        logger.info("queue_alert_skipped", {
          eventType: "turn_approaching",
          queueId: candidate.queueId,
          ticketId: candidate.ticketId,
          status: "skipped_missing_token",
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
      ...(deps.messaging !== undefined ? { messaging: deps.messaging } : {}),
      logger,
      ...(deps.clock !== undefined ? { clock: deps.clock } : {}),
      ...(deps.generateEventId !== undefined ? { generateEventId: deps.generateEventId } : {}),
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
