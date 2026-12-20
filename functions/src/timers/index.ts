import { getApps, initializeApp } from "firebase-admin/app";
import { getFirestore } from "firebase-admin/firestore";
import { onTaskDispatched } from "firebase-functions/v2/tasks";
import { createStructuredLogger, DAWR_REGION } from "../shared";
import {
  AUTO_SKIP_WORKER_OPTIONS,
  executeAutoSkipGraceTimer,
} from "./auto-skip";

export {
  AUTO_SKIP_DISPATCH_DEADLINE_SECONDS,
  AUTO_SKIP_ENQUEUE_CONFIG,
  AUTO_SKIP_QUEUE_NAME,
  AUTO_SKIP_RETRY_CONFIG,
  AUTO_SKIP_WORKER_OPTIONS,
  executeAutoSkipGraceTimer,
  INVOKER_SERVICE_ACCOUNT,
  parseAutoSkipPayload,
  WORKER_SERVICE_ACCOUNT,
  type AutoSkipAlertSender,
  type AutoSkipDeps,
  type AutoSkipNoopReason,
  type AutoSkipResult,
  type AutoSkipTaskPayload,
  type TicketMissedAlertEvent,
} from "./auto-skip";

/**
 * Runtime boundary metadata for delayed Cloud Tasks workers (EV-01, AD-02).
 */
export const TIMERS_BOUNDARY = {
  region: DAWR_REGION,
} as const;

const logger = createStructuredLogger({ component: "timer-worker" });

/**
 * EV-01: Idempotent Gen 2 Auto-Skip Grace Timer worker triggered by Cloud Tasks (AD-02, TR-04).
 * Production EV-05 FCM sender wiring is deferred to SPEC-2.3.4 (#58).
 */
export const autoSkipGraceTimer = onTaskDispatched(
  AUTO_SKIP_WORKER_OPTIONS,
  async (request) => {
    const app = getApps()[0] ?? initializeApp();
    await executeAutoSkipGraceTimer(
      {
        db: getFirestore(app),
        logger,
      },
      request.data,
    );
  },
);
