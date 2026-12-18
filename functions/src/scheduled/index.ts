import { DAWR_REGION, DAWR_TIME_ZONE } from "../shared";

/**
 * Placeholder boundary for scheduled maintenance sweeps (EV-02 arrives in SPEC-2.3).
 */
export const SCHEDULED_BOUNDARY = {
  region: DAWR_REGION,
  timeZone: DAWR_TIME_ZONE,
} as const;
