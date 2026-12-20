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

export {
  buildQueueAlertMessage,
  dispatchQueueAlerts,
  FCM_MAX_PAYLOAD_BYTES,
  FCM_NOTIFICATION_CHANNEL_ID,
  QUEUE_ALERT_EVENT_TYPES,
  QUEUE_CLOSE_CANCEL_REASONS,
  sendQueueAlert,
  type FcmMessagingLike,
  type NotificationBatchResult,
  type NotificationDispatcherDeps,
  type NotificationDispatchResult,
  type NotificationDispatchStatus,
  type QueueAlertEventType,
  type QueueAlertInput,
  type QueueAlertMessage,
  type QueueAlertMessageData,
  type QueueAlertRecipient,
  type QueueClosedCanceledAlertInput,
  type QueueCloseCancelReason,
  type QueuePausedAlertInput,
  type TicketMissedAlertInput,
  type TurnApproachingAlertInput,
  type TurnCalledAlertInput,
} from "./notification-dispatcher";
