import {
  assertPlainObject,
  createDawrError,
  parseQueueCodeOrUrl,
  QUEUE_CODE_PATTERN,
  type QueueStatus,
} from "../../shared";
import { isUrlOnHostingOrigin } from "../../shared/hosting-origin";

const MAX_ACTIVE_TICKETS = 3;
const MAX_CODE_OR_URL_LENGTH = 256;

interface QueueAdmissionState {
  readonly status: QueueStatus;
  readonly capacityCap: number | null;
  readonly countedSessionTickets: number;
  readonly currentSessionId: string | null;
}

export function readCodeOrUrl(raw: unknown): string {
  const field = "codeOrUrl";
  const input = assertPlainObject(raw)[field];
  const trimmed = typeof input === "string" ? input.trim() : null;
  if (trimmed === null || trimmed.length > MAX_CODE_OR_URL_LENGTH) {
    throw createDawrError("invalid_input", { params: { field } });
  }
  return trimmed;
}

export function readQueueCode(input: string, hostingOrigin: string): string {
  const code = parseQueueCodeOrUrl(input);
  const isFallbackCode = QUEUE_CODE_PATTERN.test(input.toUpperCase());
  if (code === null || (!isFallbackCode && !isUrlOnHostingOrigin(input, hostingOrigin))) {
    throw createDawrError("queue_code_invalid");
  }
  return code;
}

export function requireJoinable(
  queue: QueueAdmissionState,
  existingTicketId: string | undefined,
  activeTicketCount: number,
  cooldownExpiresAt: Date | null,
  now: Date,
): string {
  // Recover an existing Ticket even when the Queue can no longer admit a new one.
  if (existingTicketId !== undefined) {
    throw createDawrError("already_in_queue", { params: { existingTicketId } });
  }
  switch (queue.status) {
    case "paused":
      throw createDawrError("queue_paused");
    case "draining":
    case "closed":
      throw createDawrError("queue_closed");
    case "open":
      break;
    default:
      throw createDawrError("internal_error");
  }
  const remainingMs = cooldownExpiresAt === null ? 0 : cooldownExpiresAt.getTime() - now.getTime();
  if (remainingMs > 0) {
    throw createDawrError("rejoin_cooldown_active", {
      params: { retryAfterSeconds: Math.ceil(remainingMs / 1000) },
    });
  }
  if (activeTicketCount >= MAX_ACTIVE_TICKETS) {
    throw createDawrError("active_ticket_limit_reached");
  }
  if (queue.capacityCap !== null && queue.countedSessionTickets >= queue.capacityCap) {
    throw createDawrError("queue_capacity_reached");
  }
  if (!queue.currentSessionId) {
    throw createDawrError("internal_error");
  }
  return queue.currentSessionId;
}

export function formatTicketNumber(prefix: string, sequence: number): string {
  return `${prefix}-${String(sequence).padStart(3, "0")}`;
}
