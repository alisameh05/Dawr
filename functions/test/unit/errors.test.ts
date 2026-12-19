import { HttpsError } from "firebase-functions/v2/https";
import { describe, expect, it } from "vitest";
import {
  createDawrError,
  DAWR_ERROR_SPECS,
  isDawrErrorCode,
} from "../../src/shared/errors";

describe("API.md canonical HttpsError and ErrorDetails", () => {
  it("maps every API.md errorCode to its canonical gRPC status and ErrorDetails payload", () => {
    const expectedMappings: ReadonlyArray<readonly [string, string]> = [
      ["unauthenticated", "unauthenticated"],
      ["app_check_failed", "permission-denied"],
      ["forbidden_role", "permission-denied"],
      ["forbidden_org_access", "permission-denied"],
      ["invalid_input", "invalid-argument"],
      ["not_found", "not-found"],
      ["conflict_retry", "aborted"],
      ["internal_error", "internal"],
      ["service_unavailable", "unavailable"],
      ["rate_limited", "resource-exhausted"],
      ["role_immutable", "failed-precondition"],
      ["reauth_required", "failed-precondition"],
      ["email_not_verified", "failed-precondition"],
      ["org_must_be_deleted", "failed-precondition"],
      ["already_in_organization", "failed-precondition"],
      ["queues_not_closed", "failed-precondition"],
      ["staff_cap_reached", "failed-precondition"],
      ["invite_invalid_or_expired", "not-found"],
      ["customer_cannot_redeem_invite", "permission-denied"],
      ["queue_cap_reached", "failed-precondition"],
      ["prefix_already_used", "already-exists"],
      ["prefix_locked_while_open", "failed-precondition"],
      ["queue_code_invalid", "not-found"],
      ["queue_paused", "failed-precondition"],
      ["queue_closed", "failed-precondition"],
      ["queue_capacity_reached", "failed-precondition"],
      ["already_in_queue", "already-exists"],
      ["active_ticket_limit_reached", "failed-precondition"],
      ["rejoin_cooldown_active", "failed-precondition"],
      ["ticket_already_serving", "failed-precondition"],
      ["invalid_ticket_state", "failed-precondition"],
      ["review_already_submitted", "already-exists"],
      ["review_window_expired", "failed-precondition"],
      ["invalid_queue_transition", "failed-precondition"],
      ["serving_ticket_active", "failed-precondition"],
      ["queue_empty", "failed-precondition"],
      ["active_slot_occupied", "failed-precondition"],
      ["recall_session_closed", "failed-precondition"],
    ];

    expect(Object.keys(DAWR_ERROR_SPECS)).toHaveLength(expectedMappings.length);

    for (const [errorCode, grpcCode] of expectedMappings) {
      expect(isDawrErrorCode(errorCode)).toBe(true);
      if (!isDawrErrorCode(errorCode)) {
        continue;
      }
      const err = createDawrError(errorCode);
      expect(err).toBeInstanceOf(HttpsError);
      expect(err.code).toBe(grpcCode);
      expect(err.message.length).toBeGreaterThan(0);
      expect(err.details).toEqual({ errorCode });
    }
  });

  it("includes structured params in ErrorDetails when provided", () => {
    const err = createDawrError("rejoin_cooldown_active", {
      params: { retryAfterSeconds: 240 },
    });
    expect(err.code).toBe("failed-precondition");
    expect(err.details).toEqual({
      errorCode: "rejoin_cooldown_active",
      params: { retryAfterSeconds: 240 },
    });

    const fieldErr = createDawrError("invalid_input", {
      message: "Invalid requestId.",
      params: { field: "requestId" },
    });
    expect(fieldErr.code).toBe("invalid-argument");
    expect(fieldErr.message).toBe("Invalid requestId.");
    expect(fieldErr.details).toEqual({
      errorCode: "invalid_input",
      params: { field: "requestId" },
    });
  });
});
