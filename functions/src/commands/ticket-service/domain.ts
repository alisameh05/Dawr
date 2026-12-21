import {
  assertPlainObject,
  createDawrError,
  DAWR_REGION,
  readRequiredEnum,
  readRequiredResourceId,
  readRequiredUuidV4,
  toIsoUtcString,
  type QueueStatus,
  type TicketStatus,
} from "../../shared";
import { requireOnlyFields } from "../queues/config";

export const P0_ADVANCE_TICKET_ACTIONS = [
  "callNext",
  "startServing",
  "complete",
  "skip",
] as const;
export type P0AdvanceTicketAction = (typeof P0_ADVANCE_TICKET_ACTIONS)[number];

/**
 * Partial Cloud Tasks target path pinning EV-01 enqueueing to `europe-west3`
 * (firebase-admin defaults bare names to `us-central1`).
 */
export const AUTO_SKIP_TASK_FUNCTION_PATH =
  `locations/${DAWR_REGION}/functions/autoSkipGraceTimer` as const;

export const RETENTION_365_DAYS_MS = 365 * 24 * 60 * 60 * 1000;

export interface CallNextInput {
  readonly orgId: string;
  readonly queueId: string;
  readonly action: "callNext";
  readonly requestId: string;
}

export interface TargetedAdvanceTicketInput {
  readonly orgId: string;
  readonly queueId: string;
  readonly action: "startServing" | "complete" | "skip";
  readonly ticketId: string;
}

export type AdvanceTicketInput = CallNextInput | TargetedAdvanceTicketInput;

export interface TicketWire {
  readonly ticketId: string;
  readonly queueId: string;
  readonly orgId: string;
  readonly sessionId: string;
  readonly orgNameAr: string | null;
  readonly orgNameEn: string | null;
  readonly queueNameAr: string | null;
  readonly queueNameEn: string | null;
  readonly ticketNumber: string;
  readonly sequenceNumber: number;
  readonly isWalkIn: boolean;
  readonly customerUid: string | null;
  readonly displayLabel: string | null;
  readonly status: TicketStatus;
  readonly joinedAt: string;
  readonly calledAt: string | null;
  readonly graceExpiresAt: string | null;
  readonly servingStartedAt: string | null;
  readonly completedAt: string | null;
  readonly finalizedAt: string | null;
  readonly waitDurationSeconds: number | null;
  readonly serviceDurationSeconds: number | null;
  readonly reviewed: boolean;
}

export interface AdvanceTicketResponse {
  readonly ticket: TicketWire;
  readonly queueStatus: QueueStatus;
  readonly effectiveAvgServiceMinutes: number;
}

export interface AutoSkipTaskWirePayload {
  readonly orgId: string;
  readonly queueId: string;
  readonly ticketId: string;
  readonly callNonce: string;
  readonly graceExpiresAt: string;
}

export function readAdvanceTicketInput(rawData: unknown): AdvanceTicketInput {
  const data = assertPlainObject(rawData);
  requireOnlyFields(data, ["orgId", "queueId", "action", "requestId", "ticketId"]);

  const orgId = readRequiredResourceId(data, "orgId");
  const queueId = readRequiredResourceId(data, "queueId");
  const action = readRequiredEnum(data, "action", P0_ADVANCE_TICKET_ACTIONS);

  if (action === "callNext") {
    if (data["ticketId"] !== undefined) {
      throw createDawrError("invalid_input", {
        message: 'Field "ticketId" must be omitted for callNext.',
        params: { field: "ticketId" },
      });
    }
    return {
      orgId,
      queueId,
      action,
      requestId: readRequiredUuidV4(data, "requestId"),
    };
  }

  if (data["requestId"] !== undefined) {
    throw createDawrError("invalid_input", {
      message: 'Field "requestId" is only accepted for callNext.',
      params: { field: "requestId" },
    });
  }

  return {
    orgId,
    queueId,
    action,
    ticketId: readRequiredResourceId(data, "ticketId"),
  };
}

function nullableIso(value: Date | null): string | null {
  return value === null ? null : toIsoUtcString(value);
}

export function toTicketWire(doc: {
  readonly ticketId: string;
  readonly queueId: string;
  readonly orgId: string;
  readonly sessionId: string;
  readonly orgNameAr: string | null;
  readonly orgNameEn: string | null;
  readonly queueNameAr: string | null;
  readonly queueNameEn: string | null;
  readonly ticketNumber: string;
  readonly sequenceNumber: number;
  readonly isWalkIn: boolean;
  readonly customerUid: string | null;
  readonly displayLabel: string | null;
  readonly status: TicketStatus;
  readonly joinedAt: Date;
  readonly calledAt: Date | null;
  readonly graceExpiresAt: Date | null;
  readonly servingStartedAt: Date | null;
  readonly completedAt: Date | null;
  readonly finalizedAt: Date | null;
  readonly waitDurationSeconds: number | null;
  readonly serviceDurationSeconds: number | null;
  readonly reviewed: boolean;
}): TicketWire {
  return {
    ticketId: doc.ticketId,
    queueId: doc.queueId,
    orgId: doc.orgId,
    sessionId: doc.sessionId,
    orgNameAr: doc.orgNameAr,
    orgNameEn: doc.orgNameEn,
    queueNameAr: doc.queueNameAr,
    queueNameEn: doc.queueNameEn,
    ticketNumber: doc.ticketNumber,
    sequenceNumber: doc.sequenceNumber,
    isWalkIn: doc.isWalkIn,
    customerUid: doc.customerUid,
    displayLabel: doc.displayLabel,
    status: doc.status,
    joinedAt: toIsoUtcString(doc.joinedAt),
    calledAt: nullableIso(doc.calledAt),
    graceExpiresAt: nullableIso(doc.graceExpiresAt),
    servingStartedAt: nullableIso(doc.servingStartedAt),
    completedAt: nullableIso(doc.completedAt),
    finalizedAt: nullableIso(doc.finalizedAt),
    waitDurationSeconds: doc.waitDurationSeconds,
    serviceDurationSeconds: doc.serviceDurationSeconds,
    reviewed: doc.reviewed,
  };
}
