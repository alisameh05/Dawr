import type { Timestamp } from "firebase-admin/firestore";
import {
  createDawrError,
  readBilingualNames,
  readOptionalInt,
  readOptionalNullableInt,
  readOptionalPrefix,
  toIsoUtcString,
  type QueueStatus,
} from "../../shared";

export interface OrganizationRecord {
  adminUid: string;
  deletedAt: Timestamp | null;
  nameAr: string | null;
  nameEn: string | null;
  activeQueueCount: number;
  activePrefixes: Record<string, string>;
}

interface QueueSettings {
  nameAr: string | null;
  nameEn: string | null;
  prefix: string;
  defaultServiceMinutes: number;
  alertThreshold: number;
  graceTimerMinutes: number;
  capacityCap: number | null;
}

export interface QueueRecord extends QueueSettings {
  queueId: string;
  orgId: string;
  fallbackCode: string;
  qrUrl: string;
  status: QueueStatus;
  archived: boolean;
  effectiveAvgServiceMinutes: number;
  currentSessionId: string | null;
  createdAt: Timestamp;
  updatedAt: Timestamp;
  assignedStaffUids: string[];
  rollingValidServiceSeconds: number[];
  lastSequenceNumber: number;
  countedSessionTickets: number;
  activeTicketId: string | null;
  activeTicketNumber: string | null;
  activeTicketStatus: "called" | "serving" | null;
}

const QUEUE_SETTINGS_FIELDS = [
  "nameAr", "nameEn", "prefix", "defaultServiceMinutes", "alertThreshold",
  "graceTimerMinutes", "capacityCap",
] satisfies (keyof QueueSettings)[];

export function requireOnlyFields(data: Record<string, unknown>, fields: readonly string[]) {
  if (Object.keys(data).some((key) => !fields.includes(key))) {
    throw createDawrError("invalid_input", { params: { field: "data" } });
  }
}

export function readQueueInput(data: Record<string, unknown>, allowedTargetFields: readonly string[]) {
  requireOnlyFields(data, [...allowedTargetFields, ...QUEUE_SETTINGS_FIELDS]);
  return {
    ...readBilingualNames(data, { maxLength: 60, requireAtLeastOne: false }),
    prefix: readOptionalPrefix(data, "prefix"),
    defaultServiceMinutes: readOptionalInt(data, "defaultServiceMinutes", { min: 1, max: 120 }),
    alertThreshold: readOptionalInt(data, "alertThreshold", { min: 1, max: 10 }),
    graceTimerMinutes: readOptionalInt(data, "graceTimerMinutes", { min: 1, max: 10 }),
    capacityCap: readOptionalNullableInt(data, "capacityCap", { min: 10, max: 500 }),
  };
}

export function createQueueSettings(input: ReturnType<typeof readQueueInput>): QueueSettings {
  return mergeQueueSettings(input, {
    nameAr: null,
    nameEn: null,
    prefix: "A",
    defaultServiceMinutes: 5,
    alertThreshold: 2,
    graceTimerMinutes: 3,
    capacityCap: null,
  });
}

export function mergeQueueSettings(input: ReturnType<typeof readQueueInput>, existing: QueueSettings): QueueSettings {
  const nameAr = input.nameAr.present ? input.nameAr.value : existing.nameAr;
  const nameEn = input.nameEn.present ? input.nameEn.value : existing.nameEn;
  if (nameAr === null && nameEn === null) {
    throw createDawrError("invalid_input", { params: { field: "nameAr" } });
  }
  return {
    nameAr,
    nameEn,
    prefix: input.prefix ?? existing.prefix,
    defaultServiceMinutes: input.defaultServiceMinutes ?? existing.defaultServiceMinutes,
    alertThreshold: input.alertThreshold ?? existing.alertThreshold,
    graceTimerMinutes: input.graceTimerMinutes ?? existing.graceTimerMinutes,
    capacityCap: input.capacityCap.present ? input.capacityCap.value : existing.capacityCap,
  };
}

export function sameQueueSettings(first: QueueSettings, second: QueueSettings): boolean {
  return QUEUE_SETTINGS_FIELDS.every((field) => first[field] === second[field]);
}

export function queueConfig(queue: QueueRecord) {
  return {
    queueId: queue.queueId,
    orgId: queue.orgId,
    nameAr: queue.nameAr,
    nameEn: queue.nameEn,
    prefix: queue.prefix,
    fallbackCode: queue.fallbackCode,
    qrUrl: queue.qrUrl,
    status: queue.status,
    archived: queue.archived,
    defaultServiceMinutes: queue.defaultServiceMinutes,
    alertThreshold: queue.alertThreshold,
    graceTimerMinutes: queue.graceTimerMinutes,
    capacityCap: queue.capacityCap,
    effectiveAvgServiceMinutes: queue.effectiveAvgServiceMinutes,
    currentSessionId: queue.currentSessionId,
    createdAt: toIsoUtcString(queue.createdAt.toDate()),
    updatedAt: toIsoUtcString(queue.updatedAt.toDate()),
  };
}
