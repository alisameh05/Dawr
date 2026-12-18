import { DAWR_REGION } from "../shared";

/**
 * Placeholder boundary for outbound integrations (FCM and Gmail SMTP arrive in SPEC-2.1/2.3).
 * Must consume shared utilities only and must never write domain state.
 */
export const INTEGRATIONS_BOUNDARY = {
  region: DAWR_REGION,
  domainWritesAllowed: false,
} as const;
