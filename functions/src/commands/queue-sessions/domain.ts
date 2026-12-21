import {
  assertPlainObject,
  createDawrError,
  hasControlCharacter,
  QUEUE_TRANSITION_ACTIONS,
  readRequiredEnum,
  readRequiredResourceId,
  readRequiredUuidV4,
  type QueueStatus,
  type QueueTransitionAction,
} from "../../shared";
import { requireOnlyFields } from "../queues/config";

export const WALK_IN_LABEL_MAX_LENGTH = 40 as const;

export interface AddWalkInInput {
  readonly requestId: string;
  readonly orgId: string;
  readonly queueId: string;
  readonly walkInLabel: string | null;
}

export interface TransitionQueueStatusInput {
  readonly orgId: string;
  readonly queueId: string;
  readonly action: QueueTransitionAction;
}

function readOptionalWalkInLabel(data: Record<string, unknown>): string | null {
  if (!Object.prototype.hasOwnProperty.call(data, "walkInLabel") || data["walkInLabel"] === undefined) {
    return null;
  }
  const raw = data["walkInLabel"];
  if (raw === null) {
    return null;
  }
  if (typeof raw !== "string" || hasControlCharacter(raw)) {
    throw createDawrError("invalid_input", {
      message: 'Invalid field "walkInLabel".',
      params: { field: "walkInLabel" },
    });
  }
  const trimmed = raw.trim();
  if (trimmed.length === 0) {
    return null;
  }
  if (trimmed.length > WALK_IN_LABEL_MAX_LENGTH) {
    throw createDawrError("invalid_input", {
      message: `walkInLabel must be at most ${WALK_IN_LABEL_MAX_LENGTH} characters.`,
      params: { field: "walkInLabel" },
    });
  }
  return trimmed;
}

export function readAddWalkInInput(rawData: unknown): AddWalkInInput {
  const data = assertPlainObject(rawData);
  requireOnlyFields(data, ["requestId", "orgId", "queueId", "walkInLabel"]);
  return {
    requestId: readRequiredUuidV4(data, "requestId"),
    orgId: readRequiredResourceId(data, "orgId"),
    queueId: readRequiredResourceId(data, "queueId"),
    walkInLabel: readOptionalWalkInLabel(data),
  };
}

export function readTransitionQueueStatusInput(rawData: unknown): TransitionQueueStatusInput {
  const data = assertPlainObject(rawData);
  requireOnlyFields(data, ["orgId", "queueId", "action"]);
  return {
    orgId: readRequiredResourceId(data, "orgId"),
    queueId: readRequiredResourceId(data, "queueId"),
    action: readRequiredEnum(data, "action", QUEUE_TRANSITION_ACTIONS),
  };
}

export function resolveQueueTransition(
  current: QueueStatus,
  action: QueueTransitionAction,
  isQueueEmpty: boolean,
): QueueStatus {
  switch (action) {
    case "open":
      if (current === "closed") {
        return "open";
      }
      break;
    case "pause":
      if (current === "open") {
        return "paused";
      }
      break;
    case "resume":
      if (current === "paused") {
        return "open";
      }
      break;
    case "closeDrain":
      if (current === "open" || current === "paused") {
        return isQueueEmpty ? "closed" : "draining";
      }
      break;
    case "closeCancel":
      if (current === "open" || current === "paused" || current === "draining") {
        return "closed";
      }
      break;
  }
  throw createDawrError("invalid_queue_transition");
}
