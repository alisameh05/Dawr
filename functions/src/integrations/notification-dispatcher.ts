import { randomUUID } from "node:crypto";
import { getMessaging } from "firebase-admin/messaging";
import {
  createStructuredLogger,
  isLowercaseUuidV4,
  toIsoUtcString,
  type Language,
  type StructuredLogger,
} from "../shared";

export const FCM_NOTIFICATION_CHANNEL_ID = "dawr_queue_alerts" as const;
export const FCM_MAX_PAYLOAD_BYTES = 4096 as const;

export const QUEUE_ALERT_EVENT_TYPES = [
  "turn_approaching",
  "turn_called",
  "ticket_missed",
  "queue_paused",
  "queue_closed_canceled",
] as const;
export type QueueAlertEventType = (typeof QUEUE_ALERT_EVENT_TYPES)[number];

export const QUEUE_CLOSE_CANCEL_REASONS = ["manual_close", "midnight_reset"] as const;
export type QueueCloseCancelReason = (typeof QUEUE_CLOSE_CANCEL_REASONS)[number];

const UTC_ISO_SECONDS_PATTERN = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/;
const SAFE_FCM_ERROR_CODE_PATTERN = /^messaging\/[a-z0-9-]+$/;
const STALE_TOKEN_ERROR_CODE = "messaging/registration-token-not-registered";

export interface QueueAlertRecipient {
  readonly customerUid: string | null;
  readonly isWalkIn: boolean;
  readonly language: Language;
  readonly fcmToken: string | null;
}

interface QueueAlertBaseInput {
  readonly eventId?: string;
  readonly ticketId: string;
  readonly queueId: string;
  readonly ticketNumber: string;
  readonly queueNameAr: string | null;
  readonly queueNameEn: string | null;
  readonly recipient: QueueAlertRecipient;
}

export interface TurnApproachingAlertInput extends QueueAlertBaseInput {
  readonly eventType: "turn_approaching";
  readonly peopleAhead?: number;
}

export interface TurnCalledAlertInput extends QueueAlertBaseInput {
  readonly eventType: "turn_called";
  readonly graceTimerMinutes: number;
  readonly graceExpiresAt: string;
}

export interface TicketMissedAlertInput extends QueueAlertBaseInput {
  readonly eventType: "ticket_missed";
}

export interface QueuePausedAlertInput extends QueueAlertBaseInput {
  readonly eventType: "queue_paused";
}

export interface QueueClosedCanceledAlertInput extends QueueAlertBaseInput {
  readonly eventType: "queue_closed_canceled";
  readonly reason: QueueCloseCancelReason;
}

export type QueueAlertInput =
  | TurnApproachingAlertInput
  | TurnCalledAlertInput
  | TicketMissedAlertInput
  | QueuePausedAlertInput
  | QueueClosedCanceledAlertInput;

export interface QueueAlertMessageData {
  readonly eventType: QueueAlertEventType;
  readonly eventId: string;
  readonly ticketId: string;
  readonly queueId: string;
  readonly ticketNumber: string;
  readonly graceExpiresAt: string;
  readonly reason?: QueueCloseCancelReason;
}

export interface QueueAlertMessage {
  readonly token: string;
  readonly notification: {
    readonly title: string;
    readonly body: string;
  };
  readonly android: {
    readonly priority: "high";
    readonly notification: {
      readonly channelId: typeof FCM_NOTIFICATION_CHANNEL_ID;
    };
  };
  readonly data: QueueAlertMessageData;
}

export interface FcmMessagingLike {
  send(message: QueueAlertMessage): Promise<string>;
}

export interface NotificationDispatcherDeps {
  readonly messaging?: FcmMessagingLike;
  readonly logger?: StructuredLogger;
  readonly clock?: () => number;
  readonly generateEventId?: () => string;
}

export type NotificationDispatchStatus =
  | "sent"
  | "skipped_walk_in"
  | "skipped_missing_token"
  | "stale_token"
  | "failed";

export interface NotificationDispatchResult {
  readonly status: NotificationDispatchStatus;
  readonly eventType: QueueAlertEventType;
  readonly eventId: string;
  readonly queueId: string;
  readonly ticketId: string;
  readonly latencyMs: number;
  readonly reason?: string;
}

export interface NotificationBatchResult {
  readonly results: readonly NotificationDispatchResult[];
  readonly sentCount: number;
  readonly skippedCount: number;
  readonly staleTokenCount: number;
  readonly failedCount: number;
  readonly maxLatencyMs: number;
}

function defaultEventId(): string {
  return randomUUID().toLowerCase();
}

function sanitizeInlineText(value: string): string {
  return value.replace(/[\r\n\0]+/g, " ").trim();
}

function resolveLocalizedQueueName(
  language: Language,
  queueNameAr: string | null,
  queueNameEn: string | null,
): string {
  const ar = typeof queueNameAr === "string" ? sanitizeInlineText(queueNameAr) : "";
  const en = typeof queueNameEn === "string" ? sanitizeInlineText(queueNameEn) : "";
  if (language === "ar") {
    return ar.length > 0 ? ar : en.length > 0 ? en : "قائمة الانتظار";
  }
  return en.length > 0 ? en : ar.length > 0 ? ar : "Queue";
}

function formatMinutesAr(minutes: number): string {
  if (minutes === 1) {
    return "دقيقة واحدة";
  }
  if (minutes === 2) {
    return "دقيقتين";
  }
  if (minutes >= 3 && minutes <= 10) {
    return `${minutes} دقائق`;
  }
  return `${minutes} دقيقة`;
}

function formatMinutesEn(minutes: number): string {
  return minutes === 1 ? "1 minute" : `${minutes} minutes`;
}

function formatApproachingBodyAr(queueName: string, peopleAhead: number | undefined): string {
  if (peopleAhead === undefined) {
    return `دورك في ${queueName} يقترب، يرجى الاستعداد.`;
  }
  if (peopleAhead <= 0) {
    return `أنت التالي في ${queueName}.`;
  }
  if (peopleAhead === 1) {
    return `شخص واحد قبلك في ${queueName}.`;
  }
  if (peopleAhead === 2) {
    return `شخصان قبلك في ${queueName}.`;
  }
  if (peopleAhead <= 10) {
    return `${peopleAhead} أشخاص قبلك في ${queueName}.`;
  }
  return `${peopleAhead} شخصاً قبلك في ${queueName}.`;
}

function formatApproachingBodyEn(queueName: string, peopleAhead: number | undefined): string {
  if (peopleAhead === undefined) {
    return `Your turn in ${queueName} is coming up soon.`;
  }
  if (peopleAhead <= 0) {
    return `You are next in ${queueName}.`;
  }
  if (peopleAhead === 1) {
    return `1 person ahead of you in ${queueName}.`;
  }
  return `${peopleAhead} people ahead of you in ${queueName}.`;
}

function buildLocalizedCopy(
  input: QueueAlertInput,
  queueName: string,
  ticketNumber: string,
): { readonly title: string; readonly body: string } {
  const isArabic = input.recipient.language === "ar";
  switch (input.eventType) {
    case "turn_approaching":
      return isArabic
        ? {
            title: `اقترب دورك — ${ticketNumber}`,
            body: formatApproachingBodyAr(queueName, input.peopleAhead),
          }
        : {
            title: `Your turn is approaching — ${ticketNumber}`,
            body: formatApproachingBodyEn(queueName, input.peopleAhead),
          };
    case "turn_called":
      return isArabic
        ? {
            title: `حان دورك الآن! — ${ticketNumber}`,
            body: `يرجى التوجه إلى ${queueName} خلال ${formatMinutesAr(input.graceTimerMinutes)}.`,
          }
        : {
            title: `Your turn now! — ${ticketNumber}`,
            body: `Please proceed to ${queueName} within ${formatMinutesEn(input.graceTimerMinutes)}.`,
          };
    case "ticket_missed":
      return isArabic
        ? {
            title: `فاتك دورك — ${ticketNumber}`,
            body: `تم تسجيل تذكرتك في ${queueName} كفائتة. يمكنك مراجعة الموظف للمساعدة.`,
          }
        : {
            title: `Turn missed — ${ticketNumber}`,
            body: `Your ticket in ${queueName} was marked as missed. Please speak with staff for help.`,
          };
    case "queue_paused":
      return isArabic
        ? {
            title: `توقف القائمة مؤقتاً — ${ticketNumber}`,
            body: `تم إيقاف ${queueName} مؤقتاً. تذكرتك محفوظة في مكانها.`,
          }
        : {
            title: `Queue paused — ${ticketNumber}`,
            body: `${queueName} is temporarily paused. Your place in line is saved.`,
          };
    case "queue_closed_canceled":
      if (input.reason === "midnight_reset") {
        return isArabic
          ? {
              title: `انتهى يوم العمل — ${ticketNumber}`,
              body: `تمت إعادة ضبط ${queueName} عند منتصف الليل وإلغاء التذاكر المتبقية.`,
            }
          : {
              title: `Queue reset for the day — ${ticketNumber}`,
              body: `${queueName} was reset at midnight and remaining tickets were canceled.`,
            };
      }
      return isArabic
        ? {
            title: `تم إغلاق القائمة — ${ticketNumber}`,
            body: `تم إغلاق ${queueName} وإلغاء التذاكر المتبقية.`,
          }
        : {
            title: `Queue closed — ${ticketNumber}`,
            body: `${queueName} was closed and remaining tickets were canceled.`,
          };
  }
}

function measurePayloadBytes(payload: Omit<QueueAlertMessage, "token">): number {
  return Buffer.byteLength(JSON.stringify(payload), "utf8");
}

function truncateCodePoints(value: string, maxLength: number): string {
  const codePoints = Array.from(value);
  if (codePoints.length <= maxLength) {
    return value;
  }
  if (maxLength <= 1) {
    return "…";
  }
  return `${codePoints.slice(0, maxLength - 1).join("")}…`;
}

function isValidUtcIsoSeconds(value: string): boolean {
  if (!UTC_ISO_SECONDS_PATTERN.test(value)) {
    return false;
  }
  const parsed = new Date(value);
  return !Number.isNaN(parsed.getTime()) && toIsoUtcString(parsed) === value;
}

/**
 * Pure builder for localized EV-03–07 FCM HTTP v1 single-device payloads (EXT-02, TR-09, TR-18).
 * Guarantees string-only `data`, `dawr_queue_alerts` channel, high Android priority, and < 4096 UTF-8 bytes.
 */
export function buildQueueAlertMessage(
  input: QueueAlertInput,
  generatedEventId?: string,
): QueueAlertMessage {
  const token = typeof input.recipient.fcmToken === "string"
    ? input.recipient.fcmToken.trim()
    : "";
  if (token.length === 0) {
    throw new Error("Missing FCM registration token for Queue alert.");
  }

  const eventId = input.eventId ?? generatedEventId ?? defaultEventId();
  if (!isLowercaseUuidV4(eventId)) {
    throw new Error("Queue alert eventId must be a lowercase UUID v4.");
  }

  let graceExpiresAt = "";
  if (input.eventType === "turn_called") {
    if (!isValidUtcIsoSeconds(input.graceExpiresAt)) {
      throw new Error("turn_called alert requires a valid YYYY-MM-DDTHH:mm:ssZ graceExpiresAt timestamp.");
    }
    if (!Number.isInteger(input.graceTimerMinutes) || input.graceTimerMinutes < 1) {
      throw new Error("turn_called alert requires a positive integer graceTimerMinutes.");
    }
    graceExpiresAt = input.graceExpiresAt;
  }

  if (
    input.eventType === "queue_closed_canceled" &&
    !QUEUE_CLOSE_CANCEL_REASONS.includes(input.reason)
  ) {
    throw new Error("queue_closed_canceled alert requires a valid reason.");
  }

  const ticketNumber = sanitizeInlineText(input.ticketNumber);
  const baseData: QueueAlertMessageData = {
    eventType: input.eventType,
    eventId,
    ticketId: input.ticketId,
    queueId: input.queueId,
    ticketNumber,
    graceExpiresAt,
    ...(input.eventType === "queue_closed_canceled" ? { reason: input.reason } : {}),
  };

  const android: QueueAlertMessage["android"] = {
    priority: "high",
    notification: {
      channelId: FCM_NOTIFICATION_CHANNEL_ID,
    },
  };

  let queueName = resolveLocalizedQueueName(
    input.recipient.language,
    input.queueNameAr,
    input.queueNameEn,
  );
  let notification = buildLocalizedCopy(input, queueName, ticketNumber);
  let payload: Omit<QueueAlertMessage, "token"> = {
    notification,
    android,
    data: baseData,
  };

  if (measurePayloadBytes(payload) >= FCM_MAX_PAYLOAD_BYTES) {
    let maxChars = Array.from(queueName).length;
    while (maxChars > 0 && measurePayloadBytes(payload) >= FCM_MAX_PAYLOAD_BYTES) {
      maxChars = Math.floor(maxChars * 0.6);
      queueName = maxChars > 0
        ? truncateCodePoints(queueName, maxChars)
        : resolveLocalizedQueueName(input.recipient.language, null, null);
      notification = buildLocalizedCopy(input, queueName, ticketNumber);
      payload = { notification, android, data: baseData };
      if (maxChars === 0) {
        break;
      }
    }
  }

  if (measurePayloadBytes(payload) >= FCM_MAX_PAYLOAD_BYTES) {
    throw new Error("Queue alert FCM payload exceeds 4096-byte limit.");
  }

  return {
    token,
    ...payload,
  };
}

function readSafeFcmErrorCode(err: unknown): string {
  if (typeof err === "object" && err !== null) {
    const rawCode = (err as { code?: unknown }).code;
    if (typeof rawCode === "string" && SAFE_FCM_ERROR_CODE_PATTERN.test(rawCode)) {
      return rawCode;
    }
  }
  return "fcm_error";
}

function resolveDefaultMessaging(): FcmMessagingLike {
  const messaging = getMessaging();
  return {
    send: (message) => messaging.send({
      token: message.token,
      notification: { ...message.notification },
      android: {
        priority: message.android.priority,
        notification: { ...message.android.notification },
      },
      data: {
        eventType: message.data.eventType,
        eventId: message.data.eventId,
        ticketId: message.data.ticketId,
        queueId: message.data.queueId,
        ticketNumber: message.data.ticketNumber,
        graceExpiresAt: message.data.graceExpiresAt,
        ...(message.data.reason !== undefined ? { reason: message.data.reason } : {}),
      },
    }),
  };
}

/**
 * Dispatches a single Queue alert inline via FCM HTTP v1 (EXT-02, AD-07).
 * Never throws and never retries failed pushes; logs sanitized SC-10 diagnostics only.
 */
export async function sendQueueAlert(
  input: QueueAlertInput,
  deps: NotificationDispatcherDeps = {},
): Promise<NotificationDispatchResult> {
  const logger = deps.logger ?? createStructuredLogger({ component: "NotificationDispatcher" });
  const clock = deps.clock ?? Date.now;
  const generateEventId = deps.generateEventId ?? defaultEventId;
  const startedAt = clock();

  const candidateEventId = input.eventId ?? generateEventId();
  const safeEventId = isLowercaseUuidV4(candidateEventId) ? candidateEventId : undefined;
  const baseLogContext = {
    eventType: input.eventType,
    ...(safeEventId !== undefined ? { eventId: safeEventId } : {}),
    queueId: input.queueId,
    ticketId: input.ticketId,
  };

  const finish = (
    status: NotificationDispatchStatus,
    reason?: string,
  ): NotificationDispatchResult => ({
    status,
    eventType: input.eventType,
    eventId: safeEventId ?? "",
    queueId: input.queueId,
    ticketId: input.ticketId,
    latencyMs: Math.max(0, clock() - startedAt),
    ...(reason !== undefined ? { reason } : {}),
  });

  if (
    input.recipient.isWalkIn ||
    typeof input.recipient.customerUid !== "string" ||
    input.recipient.customerUid.trim().length === 0
  ) {
    return finish("skipped_walk_in", "walk_in_recipient");
  }

  const trimmedToken = typeof input.recipient.fcmToken === "string"
    ? input.recipient.fcmToken.trim()
    : "";
  if (trimmedToken.length === 0) {
    const result = finish("skipped_missing_token", "missing_fcm_token");
    logger.info("queue_alert_skipped", {
      ...baseLogContext,
      status: result.status,
      latencyMs: result.latencyMs,
      reason: result.reason,
    });
    return result;
  }

  let message: QueueAlertMessage;
  try {
    message = buildQueueAlertMessage(
      {
        ...input,
        recipient: {
          ...input.recipient,
          fcmToken: trimmedToken,
        },
      },
      candidateEventId,
    );
  } catch {
    const result = finish("failed", "invalid_alert_payload");
    logger.error("queue_alert_build_failed", {
      ...baseLogContext,
      status: result.status,
      latencyMs: result.latencyMs,
      reason: result.reason,
    });
    return result;
  }

  try {
    const messaging = deps.messaging ?? resolveDefaultMessaging();
    await messaging.send(message);
    const result = finish("sent");
    logger.info("queue_alert_dispatched", {
      ...baseLogContext,
      status: result.status,
      latencyMs: result.latencyMs,
    });
    return result;
  } catch (err) {
    const errorCode = readSafeFcmErrorCode(err);
    if (errorCode === STALE_TOKEN_ERROR_CODE) {
      const result = finish("stale_token", "registration_token_not_registered");
      logger.warn("queue_alert_stale_token", {
        ...baseLogContext,
        status: result.status,
        errorCode,
        latencyMs: result.latencyMs,
        reason: result.reason,
      });
      return result;
    }

    const result = finish("failed", "fcm_send_error");
    logger.error("queue_alert_dispatch_failed", {
      ...baseLogContext,
      status: result.status,
      errorCode,
      latencyMs: result.latencyMs,
      reason: result.reason,
    });
    return result;
  }
}

/**
 * Dispatches a batch of Queue alerts inline without aborting remaining recipients or throwing (AD-07, NFR-04).
 */
export async function dispatchQueueAlerts(
  alerts: readonly QueueAlertInput[],
  deps: NotificationDispatcherDeps = {},
): Promise<NotificationBatchResult> {
  if (alerts.length === 0) {
    return {
      results: [],
      sentCount: 0,
      skippedCount: 0,
      staleTokenCount: 0,
      failedCount: 0,
      maxLatencyMs: 0,
    };
  }

  const results = await Promise.all(alerts.map((alert) => sendQueueAlert(alert, deps)));
  let sentCount = 0;
  let skippedCount = 0;
  let staleTokenCount = 0;
  let failedCount = 0;
  let maxLatencyMs = 0;

  for (const result of results) {
    if (result.latencyMs > maxLatencyMs) {
      maxLatencyMs = result.latencyMs;
    }
    switch (result.status) {
      case "sent":
        sentCount += 1;
        break;
      case "skipped_walk_in":
      case "skipped_missing_token":
        skippedCount += 1;
        break;
      case "stale_token":
        staleTokenCount += 1;
        break;
      case "failed":
        failedCount += 1;
        break;
    }
  }

  return {
    results,
    sentCount,
    skippedCount,
    staleTokenCount,
    failedCount,
    maxLatencyMs,
  };
}
