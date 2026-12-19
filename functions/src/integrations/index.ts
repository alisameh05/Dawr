import { DAWR_REGION } from "../shared";

/**
 * Outbound integrations boundary (FCM and Gmail SMTP).
 * Must consume shared utilities only and must never write domain state.
 */
export const INTEGRATIONS_BOUNDARY = {
  region: DAWR_REGION,
  domainWritesAllowed: false,
} as const;

export {
  DEFAULT_SMTP_TIMEOUT_MS,
  escapeHtml,
  parseGmailSmtpConfig,
  sendStaffInviteEmail,
  stripHeaderNewlines,
  type EmailDispatcherDeps,
  type EmailDispatchResult,
  type EmailDispatchStatus,
  type EmulatorSmtpEndpoint,
  type GmailSmtpConfig,
  type MailSendOptions,
  type MailSendResult,
  type MailTransportLike,
  type SendStaffInviteEmailInput,
  type SmtpQueueName,
  type TransportConfig,
} from "./email-dispatcher";
