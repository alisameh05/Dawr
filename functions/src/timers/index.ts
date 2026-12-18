import { DAWR_REGION } from "../shared";

/**
 * Placeholder boundary for delayed Cloud Tasks workers (EV-01 arrives in SPEC-2.3).
 */
export const TIMERS_BOUNDARY = {
  region: DAWR_REGION,
} as const;
