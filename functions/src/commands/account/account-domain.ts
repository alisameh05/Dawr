import {
  assertPlainObject,
  createDawrError,
  LANGUAGES,
  MEMBER_ROLES,
  QUEUE_STATUSES,
  readOptionalEnum,
  readOptionalNullableTrimmedString,
  readOptionalTrimmedString,
  readRequiredEnum,
  readRequiredTrimmedString,
  toDateFromTimestampLike,
  toIsoUtcString,
  USER_ROLES,
  type Language,
  type MemberRole,
  type QueueStatus,
  type StringLengthBounds,
  type UserRole,
} from "../../shared";
import type {
  DeleteAccountInput,
  RegisterUserInput,
  UpdateUserProfileInput,
  UserAccountDto,
} from "./types";

export const REAUTH_MAX_AGE_SECONDS = 300 as const;

export const DISPLAY_NAME_BOUNDS: StringLengthBounds = {
  minLength: 2,
  maxLength: 50,
  rejectControlCharacters: true,
};

export const FCM_TOKEN_BOUNDS: StringLengthBounds = {
  minLength: 1,
  maxLength: 4096,
  rejectControlCharacters: true,
};

/**
 * Validates and normalizes `API-01` (`registerUser`) request input.
 */
export function parseRegisterUserInput(rawData: unknown): RegisterUserInput {
  const data = assertPlainObject(rawData);
  const role = readRequiredEnum(data, "role", USER_ROLES);
  const displayName = readRequiredTrimmedString(data, "displayName", DISPLAY_NAME_BOUNDS);
  const language = readRequiredEnum(data, "language", LANGUAGES);
  const fcmTokenField = readOptionalNullableTrimmedString(data, "fcmToken", FCM_TOKEN_BOUNDS);

  return {
    role,
    displayName,
    language,
    fcmToken: fcmTokenField.present ? fcmTokenField.value : null,
  };
}

/**
 * Validates and normalizes `API-02` (`updateUserProfile`) partial update input.
 * Omitted fields remain unchanged; explicit `null` clears `fcmToken`.
 */
export function parseUpdateUserProfileInput(rawData: unknown): UpdateUserProfileInput {
  const data = assertPlainObject(rawData);

  const displayName = readOptionalTrimmedString(
    data,
    "displayName",
    DISPLAY_NAME_BOUNDS,
  );
  const language = readOptionalEnum(data, "language", LANGUAGES);
  const fcmToken = readOptionalNullableTrimmedString(data, "fcmToken", FCM_TOKEN_BOUNDS);

  if (displayName === undefined && language === undefined && !fcmToken.present) {
    throw createDawrError("invalid_input", {
      message: "At least one profile field must be provided.",
      params: { field: "data" },
    });
  }

  return {
    displayName,
    language,
    fcmToken,
  };
}

/**
 * Enforces literal `"DELETE"` confirmation phrase (API-03).
 */
export function assertDeleteConfirmPhrase(confirmPhrase: unknown): "DELETE" {
  if (confirmPhrase !== "DELETE") {
    throw createDawrError("invalid_input", {
      message: 'confirmPhrase must equal "DELETE".',
      params: { field: "confirmPhrase" },
    });
  }
  return "DELETE";
}

/**
 * Validates `API-03` (`deleteAccount`) confirmation phrase (literal `"DELETE"`).
 */
export function parseDeleteAccountInput(rawData: unknown): DeleteAccountInput {
  const data = assertPlainObject(rawData);
  return { confirmPhrase: assertDeleteConfirmPhrase(data["confirmPhrase"]) };
}

/**
 * Enforces `SC-03` recent re-authentication (`auth_time <= 300` seconds).
 */
export function assertRecentAuth(
  authTimeSeconds: unknown,
  now: Date,
): void {
  if (
    typeof authTimeSeconds !== "number" ||
    !Number.isFinite(authTimeSeconds) ||
    authTimeSeconds < 0
  ) {
    throw createDawrError("reauth_required");
  }
  const nowSeconds = Math.floor(now.getTime() / 1000);
  const ageSeconds = nowSeconds - authTimeSeconds;
  if (ageSeconds > REAUTH_MAX_AGE_SECONDS) {
    throw createDawrError("reauth_required");
  }
}

export interface CanceledTicketSummary {
  readonly ticketId: string;
  readonly sessionId: string | null;
}

export interface QueueReconciliationInput {
  readonly queueStatus: QueueStatus;
  readonly currentSessionId: string | null;
  readonly countedSessionTickets: number;
  readonly activeTicketId: string | null;
  readonly activeTicketNumber: string | null;
  readonly activeTicketStatus: string | null;
  readonly waitingTicketIds: readonly string[];
  readonly alertThreshold: number;
  readonly canceledTickets: readonly CanceledTicketSummary[];
}

export interface Ev03CandidateOffset {
  readonly ticketId: string;
  readonly peopleAhead: number;
}

export interface QueueReconciliationResult {
  readonly nextStatus: QueueStatus;
  readonly nextActiveTicketId: string | null;
  readonly nextActiveTicketNumber: string | null;
  readonly nextActiveTicketStatus: string | null;
  readonly nextWaitingTicketIds: string[];
  readonly nextCountedSessionTickets: number;
  readonly ev03CandidateIdsWithPeopleAhead: Ev03CandidateOffset[];
}

/**
 * Reconciles Queue active slot, waiting list, session count, draining auto-close,
 * and post-cancellation EV-03 approaching-turn candidate offsets (R-14, R-17, DR-13, DR-16).
 */
export function computeQueueReconciliationAfterCancellations(
  input: QueueReconciliationInput,
): QueueReconciliationResult {
  const canceledIdSet = new Set(input.canceledTickets.map((t) => t.ticketId));
  const nextWaitingTicketIds = input.waitingTicketIds.filter(
    (id) => !canceledIdSet.has(id),
  );

  const activeWasCanceled =
    input.activeTicketId !== null && canceledIdSet.has(input.activeTicketId);
  const nextActiveTicketId = activeWasCanceled ? null : input.activeTicketId;
  const nextActiveTicketNumber = activeWasCanceled ? null : input.activeTicketNumber;
  const nextActiveTicketStatus = activeWasCanceled ? null : input.activeTicketStatus;

  const currentSessionCancellations =
    input.currentSessionId === null
      ? 0
      : input.canceledTickets.filter((t) => t.sessionId === input.currentSessionId).length;
  const nextCountedSessionTickets = Math.max(
    0,
    input.countedSessionTickets - currentSessionCancellations,
  );

  const hasRemainingActive = nextActiveTicketId !== null;
  const nextStatus: QueueStatus =
    input.queueStatus === "draining" &&
    !hasRemainingActive &&
    nextWaitingTicketIds.length === 0
      ? "closed"
      : input.queueStatus;

  // Also check if queueStatus is valid; default preserves passed status.
  if (!QUEUE_STATUSES.includes(nextStatus)) {
    throw createDawrError("internal_error", {
      message: "Invalid Queue status encountered during reconciliation.",
    });
  }

  const beforeActiveOffset = input.activeTicketId !== null ? 1 : 0;
  const afterActiveOffset = hasRemainingActive ? 1 : 0;
  const beforeIndexById = new Map<string, number>();
  for (let i = 0; i < input.waitingTicketIds.length; i++) {
    const id = input.waitingTicketIds[i];
    if (id !== undefined && !beforeIndexById.has(id)) {
      beforeIndexById.set(id, i);
    }
  }

  const ev03CandidateIdsWithPeopleAhead: Ev03CandidateOffset[] = [];
  for (let i = 0; i < nextWaitingTicketIds.length; i++) {
    const peopleAhead = i + afterActiveOffset;
    if (peopleAhead > input.alertThreshold) {
      break;
    }
    const ticketId = nextWaitingTicketIds[i];
    if (ticketId === undefined) {
      continue;
    }
    const beforeIndex = beforeIndexById.get(ticketId);
    if (beforeIndex !== undefined && beforeIndex + beforeActiveOffset > input.alertThreshold) {
      ev03CandidateIdsWithPeopleAhead.push({ ticketId, peopleAhead });
    }
  }

  return {
    nextStatus,
    nextActiveTicketId,
    nextActiveTicketNumber,
    nextActiveTicketStatus,
    nextWaitingTicketIds,
    nextCountedSessionTickets,
    ev03CandidateIdsWithPeopleAhead,
  };
}

/**
 * Extracts typed Queue reconciliation input from raw `DB-07` and `DB-09` snapshots.
 */
export function buildQueueReconciliationInput(
  queueData: Record<string, unknown> | null,
  projectionData: Record<string, unknown> | null,
  canceledTickets: readonly CanceledTicketSummary[],
): QueueReconciliationInput {
  const rawStatus = queueData?.["status"] ?? projectionData?.["status"] ?? "open";
  if (
    typeof rawStatus !== "string" ||
    !QUEUE_STATUSES.includes(rawStatus as QueueStatus)
  ) {
    throw createDawrError("internal_error", {
      message: "Stored Queue record has invalid status.",
    });
  }

  const currentSessionId =
    typeof queueData?.["currentSessionId"] === "string"
      ? queueData["currentSessionId"]
      : typeof projectionData?.["sessionId"] === "string"
        ? projectionData["sessionId"]
        : null;
  const countedSessionTickets =
    typeof queueData?.["countedSessionTickets"] === "number"
      ? queueData["countedSessionTickets"]
      : typeof projectionData?.["countedSessionTickets"] === "number"
        ? projectionData["countedSessionTickets"]
        : 0;
  const activeTicketId =
    typeof queueData?.["activeTicketId"] === "string"
      ? queueData["activeTicketId"]
      : null;
  const activeTicketNumber =
    typeof queueData?.["activeTicketNumber"] === "string"
      ? queueData["activeTicketNumber"]
      : typeof projectionData?.["nowServingNumber"] === "string"
        ? projectionData["nowServingNumber"]
        : null;
  const activeTicketStatus =
    typeof queueData?.["activeTicketStatus"] === "string"
      ? queueData["activeTicketStatus"]
      : typeof projectionData?.["activeTicketStatus"] === "string"
        ? projectionData["activeTicketStatus"]
        : null;
  const waitingTicketIds = Array.isArray(projectionData?.["waitingTicketIds"])
    ? (projectionData["waitingTicketIds"] as unknown[]).filter(
        (id): id is string => typeof id === "string",
      )
    : [];
  const alertThreshold =
    typeof queueData?.["alertThreshold"] === "number"
      ? queueData["alertThreshold"]
      : 2;

  return {
    queueStatus: rawStatus as QueueStatus,
    currentSessionId,
    countedSessionTickets,
    activeTicketId,
    activeTicketNumber,
    activeTicketStatus,
    waitingTicketIds,
    alertThreshold,
    canceledTickets,
  };
}

function readStringOrThrow(data: Record<string, unknown>, field: string): string {
  const value = data[field];
  if (typeof value !== "string" || value.length === 0) {
    throw createDawrError("internal_error", {
      message: `Stored user record is missing valid "${field}".`,
    });
  }
  return value;
}

function readTimestampIsoOrThrow(data: Record<string, unknown>, field: string): string {
  const parsed = toDateFromTimestampLike(data[field]);
  if (parsed === null) {
    throw createDawrError("internal_error", {
      message: `Stored user record has invalid "${field}" timestamp.`,
    });
  }
  return toIsoUtcString(parsed);
}

/**
 * Maps a `DB-01` `users/{uid}` document to the public `API.md` `UserAccount` DTO,
 * omitting internal lock fields (`lastJoinAt`) and never exposing `fcmToken`.
 */
export function toUserAccountDto(data: Record<string, unknown>): UserAccountDto {
  const uid = readStringOrThrow(data, "uid");
  const rawRole = data["role"];
  if (typeof rawRole !== "string" || !USER_ROLES.includes(rawRole as UserRole)) {
    throw createDawrError("internal_error", {
      message: "Stored user record has invalid role.",
    });
  }
  const displayName = readStringOrThrow(data, "displayName");
  const rawLanguage = data["language"];
  if (typeof rawLanguage !== "string" || !LANGUAGES.includes(rawLanguage as Language)) {
    throw createDawrError("internal_error", {
      message: "Stored user record has invalid language.",
    });
  }

  const rawOrgId = data["orgId"];
  const orgId = typeof rawOrgId === "string" && rawOrgId.length > 0 ? rawOrgId : null;

  const rawMemberRole = data["memberRole"];
  const memberRole: MemberRole | null =
    typeof rawMemberRole === "string" &&
    MEMBER_ROLES.includes(rawMemberRole as MemberRole)
      ? (rawMemberRole as MemberRole)
      : null;

  const rawQueueIds = data["assignedQueueIds"];
  const assignedQueueIds = Array.isArray(rawQueueIds)
    ? rawQueueIds.filter((item): item is string => typeof item === "string")
    : [];

  const hasFcmToken = data["hasFcmToken"] === true;

  return {
    uid,
    role: rawRole as UserRole,
    displayName,
    language: rawLanguage as Language,
    orgId,
    memberRole,
    assignedQueueIds,
    hasFcmToken,
    createdAt: readTimestampIsoOrThrow(data, "createdAt"),
    updatedAt: readTimestampIsoOrThrow(data, "updatedAt"),
  };
}
