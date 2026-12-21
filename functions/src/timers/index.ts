import { getApps, initializeApp } from "firebase-admin/app";
import { getFirestore } from "firebase-admin/firestore";
import { onTaskDispatched } from "firebase-functions/v2/tasks";
import { createStructuredLogger, DAWR_REGION } from "../shared";
import { createTimerAlertSenders } from "./alerts";
import {
  AUTO_SKIP_WORKER_OPTIONS,
  executeAutoSkipGraceTimer,
} from "./auto-skip";

export {
  AUTO_SKIP_DISPATCH_DEADLINE_SECONDS,
  AUTO_SKIP_QUEUE_NAME,
  AUTO_SKIP_RETRY_CONFIG,
  AUTO_SKIP_WORKER_OPTIONS,
  executeAutoSkipGraceTimer,
  parseAutoSkipPayload,
  WORKER_SERVICE_ACCOUNT,
  type AutoSkipAlertSender,
  type AutoSkipApproachingAlertSender,
  type AutoSkipDeps,
  type AutoSkipNoopReason,
  type AutoSkipResult,
  type AutoSkipTaskPayload,
  type TicketMissedAlertEvent,
} from "./auto-skip";
export { createTimerAlertSenders, type TimerAlertSendersDeps } from "./alerts";

/**
 * Runtime boundary metadata for delayed Cloud Tasks workers (EV-01, AD-02).
 */
export const TIMERS_BOUNDARY = {
  region: DAWR_REGION,
} as const;

const logger = createStructuredLogger({ component: "timer-worker" });

/**
 * EV-01: Idempotent Gen 2 Auto-Skip Grace Timer worker triggered by Cloud Tasks (AD-02, TR-04).
 */
export const autoSkipGraceTimer = onTaskDispatched(
  AUTO_SKIP_WORKER_OPTIONS,
  async (request) => {
    const app = getApps()[0] ?? initializeApp();
    const db = getFirestore(app);
    const alertSenders = createTimerAlertSenders({ db, logger });
    await executeAutoSkipGraceTimer(
      {
        db,
        logger,
        ...alertSenders,
      },
      request.data,
    );
  },
);
