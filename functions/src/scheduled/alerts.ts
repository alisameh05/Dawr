import type { DocumentSnapshot, Firestore } from "firebase-admin/firestore";
import {
  dispatchQueueAlerts,
  type FcmMessagingLike,
  type QueueAlertInput,
} from "../integrations";
import {
  createStructuredLogger,
  LANGUAGES,
  type ApproachingTurnCandidate,
  type Language,
  type StructuredLogger,
} from "../shared";
import type { QueueClosedCanceledAlertEvent } from "./maintenance";

export interface MaintenanceAlertSendersDeps {
  readonly db: Firestore;
  readonly messaging?: FcmMessagingLike | undefined;
  readonly logger?: StructuredLogger | undefined;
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
 * Builds AD-11-compliant EV-07 (`queue_closed_canceled`, `midnight_reset`) and EV-03
 * (`turn_approaching`) senders for the Maintenance Scheduler using Firestore lookups
 * and the Notification Dispatcher integration.
 */
export function createMaintenanceAlertSenders(deps: MaintenanceAlertSendersDeps) {
  const logger =
    deps.logger ?? createStructuredLogger({ component: "maintenance-scheduler" });
  const dispatcherDeps = {
    ...(deps.messaging !== undefined ? { messaging: deps.messaging } : {}),
    logger,
  };

  return {
    async sendCanceledAlert(event: QueueClosedCanceledAlertEvent): Promise<void> {
      let userSnap: DocumentSnapshot | undefined;
      let privateSnap: DocumentSnapshot | undefined;
      let queueSnap: DocumentSnapshot | undefined;
      try {
        [userSnap, privateSnap, queueSnap] = await deps.db.getAll(
          deps.db.doc(`users/${event.customerUid}`),
          deps.db.doc(`userPrivate/${event.customerUid}`),
          deps.db.doc(`queues/${event.queueId}`),
        );
      } catch {
        logger.warn("queue_alert_recipient_lookup_failed", {
          operation: "hourlyMaintenanceSweep",
          eventType: "queue_closed_canceled",
          queueId: event.queueId,
          ticketId: event.ticketId,
          reason: "recipient_lookup_error",
        });
        return;
      }
      if (!userSnap?.exists) {
        logger.info("queue_alert_skipped", {
          eventType: "queue_closed_canceled",
          queueId: event.queueId,
          ticketId: event.ticketId,
          reason: "recipient_account_missing",
        });
        return;
      }
      const userData = userSnap.data() ?? {};
      const privateData = privateSnap?.exists ? (privateSnap.data() ?? {}) : {};
      const queueData = queueSnap?.exists ? (queueSnap.data() ?? {}) : {};

      await dispatchQueueAlerts(
        [
          {
            eventType: "queue_closed_canceled",
            reason: event.reason,
            ticketId: event.ticketId,
            queueId: event.queueId,
            ticketNumber: event.ticketNumber,
            queueNameAr: readNullableString(queueData["nameAr"]),
            queueNameEn: readNullableString(queueData["nameEn"]),
            recipient: {
              customerUid: event.customerUid,
              isWalkIn: false,
              language: readLanguage(userData["language"]),
              fcmToken: readNullableString(privateData["fcmToken"]),
            },
          },
        ],
        dispatcherDeps,
      );
    },

    async sendApproachingAlerts(
      candidates: readonly ApproachingTurnCandidate[],
    ): Promise<void> {
      if (candidates.length === 0) {
        return;
      }
      const uniqueUids = [...new Set(candidates.map((c) => c.customerUid))];
      const uniqueQueueIds = [...new Set(candidates.map((c) => c.queueId))];
      let userSnaps: DocumentSnapshot[];
      let privateSnaps: DocumentSnapshot[];
      let queueSnaps: DocumentSnapshot[];
      try {
        [userSnaps, privateSnaps, queueSnaps] = await Promise.all([
          deps.db.getAll(...uniqueUids.map((uid) => deps.db.doc(`users/${uid}`))),
          deps.db.getAll(...uniqueUids.map((uid) => deps.db.doc(`userPrivate/${uid}`))),
          deps.db.getAll(...uniqueQueueIds.map((qId) => deps.db.doc(`queues/${qId}`))),
        ]);
      } catch {
        logger.warn("queue_alert_recipient_lookup_failed", {
          operation: "hourlyMaintenanceSweep",
          eventType: "turn_approaching",
          count: candidates.length,
          reason: "recipient_lookup_error",
        });
        return;
      }
      const usersById = indexExistingDocs(userSnaps);
      const privateById = indexExistingDocs(privateSnaps);
      const queuesById = indexExistingDocs(queueSnaps);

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

      if (alerts.length > 0) {
        await dispatchQueueAlerts(alerts, dispatcherDeps);
      }
    },
  };
}
