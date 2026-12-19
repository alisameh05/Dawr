import { HttpsError, type FunctionsErrorCode } from "firebase-functions/v2/https";

export interface DawrErrorSpec {
  readonly grpcCode: FunctionsErrorCode;
  readonly defaultMessage: string;
}

export const DAWR_ERROR_SPECS = {
  unauthenticated: {
    grpcCode: "unauthenticated",
    defaultMessage: "Authentication is required.",
  },
  app_check_failed: {
    grpcCode: "permission-denied",
    defaultMessage: "App Check attestation is missing or invalid.",
  },
  forbidden_role: {
    grpcCode: "permission-denied",
    defaultMessage: "Account role is not permitted for this operation.",
  },
  forbidden_org_access: {
    grpcCode: "permission-denied",
    defaultMessage: "Caller does not have access to this Organization or Queue.",
  },
  invalid_input: {
    grpcCode: "invalid-argument",
    defaultMessage: "Request input is invalid.",
  },
  not_found: {
    grpcCode: "not-found",
    defaultMessage: "Requested resource was not found.",
  },
  conflict_retry: {
    grpcCode: "aborted",
    defaultMessage: "Transaction aborted due to concurrent contention; please retry.",
  },
  internal_error: {
    grpcCode: "internal",
    defaultMessage: "An unexpected internal error occurred.",
  },
  service_unavailable: {
    grpcCode: "unavailable",
    defaultMessage: "Service is temporarily unavailable.",
  },
  rate_limited: {
    grpcCode: "resource-exhausted",
    defaultMessage: "Rate limit exceeded.",
  },
  role_immutable: {
    grpcCode: "failed-precondition",
    defaultMessage: "Account role is immutable once registered.",
  },
  reauth_required: {
    grpcCode: "failed-precondition",
    defaultMessage: "Recent re-authentication is required for this action.",
  },
  email_not_verified: {
    grpcCode: "failed-precondition",
    defaultMessage: "Email address must be verified before performing this action.",
  },
  org_must_be_deleted: {
    grpcCode: "failed-precondition",
    defaultMessage: "Organization must be deleted before deleting the Admin account.",
  },
  already_in_organization: {
    grpcCode: "failed-precondition",
    defaultMessage: "Service Provider already belongs to an Organization.",
  },
  queues_not_closed: {
    grpcCode: "failed-precondition",
    defaultMessage: "All target Queues must be closed with zero active Tickets.",
  },
  staff_cap_reached: {
    grpcCode: "failed-precondition",
    defaultMessage: "Organization has reached its maximum Staff limit.",
  },
  invite_invalid_or_expired: {
    grpcCode: "not-found",
    defaultMessage: "Staff invite code is invalid, already used, revoked, or expired.",
  },
  customer_cannot_redeem_invite: {
    grpcCode: "permission-denied",
    defaultMessage: "Customer accounts cannot redeem Staff invites.",
  },
  queue_cap_reached: {
    grpcCode: "failed-precondition",
    defaultMessage: "Organization has reached its maximum active Queue limit.",
  },
  prefix_already_used: {
    grpcCode: "already-exists",
    defaultMessage: "Ticket prefix is already in use by an active Queue in this Organization.",
  },
  prefix_locked_while_open: {
    grpcCode: "failed-precondition",
    defaultMessage: "Queue prefix can only be updated while Queue status is closed.",
  },
  queue_code_invalid: {
    grpcCode: "not-found",
    defaultMessage: "Queue code is invalid, rotated, or Queue is inactive.",
  },
  queue_paused: {
    grpcCode: "failed-precondition",
    defaultMessage: "Queue is paused and not accepting new Tickets.",
  },
  queue_closed: {
    grpcCode: "failed-precondition",
    defaultMessage: "Queue is currently closed.",
  },
  queue_capacity_reached: {
    grpcCode: "failed-precondition",
    defaultMessage: "Queue has reached its capacity limit for this session.",
  },
  already_in_queue: {
    grpcCode: "already-exists",
    defaultMessage: "Customer already holds an active Ticket in this Queue.",
  },
  active_ticket_limit_reached: {
    grpcCode: "failed-precondition",
    defaultMessage: "Customer has reached the maximum concurrent active Tickets limit.",
  },
  rejoin_cooldown_active: {
    grpcCode: "failed-precondition",
    defaultMessage: "Customer is within the self-cancel rejoin cooldown window.",
  },
  ticket_already_serving: {
    grpcCode: "failed-precondition",
    defaultMessage: "Ticket cannot be canceled once serving has started.",
  },
  invalid_ticket_state: {
    grpcCode: "failed-precondition",
    defaultMessage: "Ticket is not in a valid state for the requested action.",
  },
  review_already_submitted: {
    grpcCode: "already-exists",
    defaultMessage: "A review has already been submitted for this Ticket.",
  },
  review_window_expired: {
    grpcCode: "failed-precondition",
    defaultMessage: "Post-completion review eligibility window has expired.",
  },
  invalid_queue_transition: {
    grpcCode: "failed-precondition",
    defaultMessage: "Requested Queue status transition is invalid from the current status.",
  },
  serving_ticket_active: {
    grpcCode: "failed-precondition",
    defaultMessage: "Cannot close-cancel while a Ticket is currently serving.",
  },
  queue_empty: {
    grpcCode: "failed-precondition",
    defaultMessage: "No waiting Tickets exist in this Queue.",
  },
  active_slot_occupied: {
    grpcCode: "failed-precondition",
    defaultMessage: "Another Ticket is currently active in this Queue.",
  },
  recall_session_closed: {
    grpcCode: "failed-precondition",
    defaultMessage: "Missed Ticket cannot be recalled outside its active session.",
  },
} as const satisfies Record<string, DawrErrorSpec>;

export type DawrErrorCode = keyof typeof DAWR_ERROR_SPECS;

export type ErrorDetailsParams = Record<string, string | number | boolean>;

export interface ErrorDetails {
  readonly errorCode: DawrErrorCode;
  readonly params?: ErrorDetailsParams;
}

export interface CreateDawrErrorOptions {
  readonly message?: string;
  readonly params?: ErrorDetailsParams;
}

export function isDawrErrorCode(value: string): value is DawrErrorCode {
  return Object.prototype.hasOwnProperty.call(DAWR_ERROR_SPECS, value);
}

/**
 * Constructs a Firebase HttpsError with the canonical gRPC status and ErrorDetails payload.
 */
export function createDawrError(
  errorCode: DawrErrorCode,
  options?: CreateDawrErrorOptions,
): HttpsError {
  const spec = DAWR_ERROR_SPECS[errorCode];
  const message = options?.message ?? spec.defaultMessage;
  const details: ErrorDetails =
    options?.params !== undefined
      ? { errorCode, params: options.params }
      : { errorCode };

  return new HttpsError(spec.grpcCode, message, details);
}
