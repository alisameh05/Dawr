import { getApps, initializeApp } from "firebase-admin/app";
import { getFirestore } from "firebase-admin/firestore";
import { onSchedule } from "firebase-functions/v2/scheduler";
import { createStructuredLogger, DAWR_REGION, DAWR_TIME_ZONE } from "../shared";
import { createMaintenanceAlertSenders } from "./alerts";
import {
  executeHourlyMaintenanceSweep,
  MAINTENANCE_WORKER_OPTIONS,
} from "./maintenance";

export {
  executeHourlyMaintenanceSweep,
  INVITE_EXPIRY_BATCH_LIMIT,
  MAINTENANCE_BATCH_LIMIT,
  MAINTENANCE_SCHEDULE,
  MAINTENANCE_WORKER_OPTIONS,
  RATE_LIMIT_RETENTION_MS,
  RETENTION_30_DAYS_MS,
  RETENTION_365_DAYS_MS,
  STUCK_SERVING_THRESHOLD_MS,
  WORKER_SERVICE_ACCOUNT,
  type MaintenanceAlertSender,
  type MaintenanceApproachingAlertSender,
  type MaintenanceSweepDeps,
  type MaintenanceSweepSummary,
  type QueueClosedCanceledAlertEvent,
} from "./maintenance";
export {
  createMaintenanceAlertSenders,
  type MaintenanceAlertSendersDeps,
} from "./alerts";

/**
 * Runtime boundary metadata for scheduled maintenance sweeps (EV-02, AD-03).
 */
export const SCHEDULED_BOUNDARY = {
  region: DAWR_REGION,
  timeZone: DAWR_TIME_ZONE,
} as const;

const logger = createStructuredLogger({ component: "maintenance-scheduler" });

/**
 * EV-02: Single hourly Gen 2 Maintenance Scheduler job per environment in Africa/Cairo (AD-03, TR-05, TR-11).
 */
export const hourlyMaintenanceSweep = onSchedule(
  MAINTENANCE_WORKER_OPTIONS,
  async () => {
    const app = getApps()[0] ?? initializeApp();
    const db = getFirestore(app);
    const alertSenders = createMaintenanceAlertSenders({ db, logger });
    await executeHourlyMaintenanceSweep({
      db,
      logger,
      ...alertSenders,
    });
  },
);
