import { HttpsError } from "firebase-functions/v2/https";
import { describe, expect, it } from "vitest";
import {
  assertRecentAuth,
  buildQueueReconciliationInput,
  computeQueueReconciliationAfterCancellations,
  parseDeleteAccountInput,
  parseRegisterUserInput,
  parseUpdateUserProfileInput,
  toUserAccountDto,
} from "../../src/commands/account/account-domain";

function expectInvalidInput(fn: () => unknown, expectedField?: string): void {
  try {
    fn();
    expect.unreachable("Expected invalid_input HttpsError");
  } catch (err) {
    expect(err).toBeInstanceOf(HttpsError);
    const httpsErr = err as HttpsError;
    expect(httpsErr.code).toBe("invalid-argument");
    expect((httpsErr.details as { errorCode: string }).errorCode).toBe("invalid_input");
    if (expectedField !== undefined) {
      expect((httpsErr.details as { params?: { field?: string } }).params?.field).toBe(
        expectedField,
      );
    }
  }
}

describe("API-01 registerUser domain parsing & DTO mapping", () => {
  it("validates trimmed 2-50 char displayName (including Arabic), ar/en language, role, and optional nullable fcmToken up to 4096 chars", () => {
    expect(
      parseRegisterUserInput({
        role: " customer ",
        displayName: "  Nour Hassan  ",
        language: "ar",
        fcmToken: "  tok_abc_123  ",
      }),
    ).toEqual({
      role: "customer",
      displayName: "Nour Hassan",
      language: "ar",
      fcmToken: "tok_abc_123",
    });

    expect(
      parseRegisterUserInput({
        role: "service_provider",
        displayName: "نور حسن",
        language: "en",
      }),
    ).toEqual({
      role: "service_provider",
      displayName: "نور حسن",
      language: "en",
      fcmToken: null,
    });

    expect(
      parseRegisterUserInput({
        role: "customer",
        displayName: "AB",
        language: "en",
        fcmToken: null,
      }),
    ).toEqual({
      role: "customer",
      displayName: "AB",
      language: "en",
      fcmToken: null,
    });

    const maxToken = "t".repeat(4096);
    expect(
      parseRegisterUserInput({
        role: "customer",
        displayName: "X".repeat(50),
        language: "ar",
        fcmToken: maxToken,
      }).fcmToken,
    ).toBe(maxToken);
  });

  it("rejects out-of-range displayName, invalid role/language, control characters, and >4096 or whitespace fcmToken", () => {
    expectInvalidInput(() => parseRegisterUserInput(null), "data");
    expectInvalidInput(
      () =>
        parseRegisterUserInput({
          role: "admin",
          displayName: "Valid Name",
          language: "en",
        }),
      "role",
    );
    expectInvalidInput(
      () =>
        parseRegisterUserInput({
          role: "customer",
          displayName: " A ",
          language: "en",
        }),
      "displayName",
    );
    expectInvalidInput(
      () =>
        parseRegisterUserInput({
          role: "customer",
          displayName: "A".repeat(51),
          language: "en",
        }),
      "displayName",
    );
    expectInvalidInput(
      () =>
        parseRegisterUserInput({
          role: "customer",
          displayName: "Bad\nName",
          language: "en",
        }),
      "displayName",
    );
    expectInvalidInput(
      () =>
        parseRegisterUserInput({
          role: "customer",
          displayName: "Valid Name",
          language: "fr",
        }),
      "language",
    );
    expectInvalidInput(
      () =>
        parseRegisterUserInput({
          role: "customer",
          displayName: "Valid Name",
          language: "ar",
          fcmToken: "   ",
        }),
      "fcmToken",
    );
    expectInvalidInput(
      () =>
        parseRegisterUserInput({
          role: "customer",
          displayName: "Valid Name",
          language: "ar",
          fcmToken: "x".repeat(4097),
        }),
      "fcmToken",
    );
  });

  it("maps DB-01 record to UserAccount DTO without leaking internal lastJoinAt or fcmToken", () => {
    const dto = toUserAccountDto({
      uid: "usr_123",
      role: "customer",
      displayName: "Nour Hassan",
      language: "ar",
      orgId: null,
      memberRole: null,
      assignedQueueIds: [],
      hasFcmToken: true,
      lastJoinAt: new Date("2026-12-17T08:00:00Z"),
      createdAt: new Date("2026-12-17T08:00:00.500Z"),
      updatedAt: new Date("2026-12-17T09:15:00.999Z"),
    });

    expect(dto).toEqual({
      uid: "usr_123",
      role: "customer",
      displayName: "Nour Hassan",
      language: "ar",
      orgId: null,
      memberRole: null,
      assignedQueueIds: [],
      hasFcmToken: true,
      createdAt: "2026-12-17T08:00:00Z",
      updatedAt: "2026-12-17T09:15:00Z",
    });
    expect("lastJoinAt" in dto).toBe(false);
    expect("fcmToken" in dto).toBe(false);
  });
});

describe("API-02 updateUserProfile domain parsing", () => {
  it("preserves omitted fields and accepts partial displayName, language, and nullable fcmToken up to 4096 chars", () => {
    expect(parseUpdateUserProfileInput({ language: "en" })).toEqual({
      displayName: undefined,
      language: "en",
      fcmToken: { present: false },
    });

    expect(parseUpdateUserProfileInput({ fcmToken: null })).toEqual({
      displayName: undefined,
      language: undefined,
      fcmToken: { present: true, value: null },
    });

    const maxToken = "f".repeat(4096);
    expect(
      parseUpdateUserProfileInput({
        displayName: "  تحديث الاسم  ",
        fcmToken: `  ${maxToken}  `,
      }),
    ).toEqual({
      displayName: "تحديث الاسم",
      language: undefined,
      fcmToken: { present: true, value: maxToken },
    });
  });

  it("rejects empty payload, explicit null on displayName/language, control characters, and >4096 fcmToken", () => {
    expectInvalidInput(() => parseUpdateUserProfileInput({}), "data");
    expectInvalidInput(() => parseUpdateUserProfileInput({ unknown: "x" }), "data");
    expectInvalidInput(() => parseUpdateUserProfileInput({ displayName: null }), "displayName");
    expectInvalidInput(() => parseUpdateUserProfileInput({ displayName: "A" }), "displayName");
    expectInvalidInput(
      () => parseUpdateUserProfileInput({ displayName: "A".repeat(51) }),
      "displayName",
    );
    expectInvalidInput(() => parseUpdateUserProfileInput({ language: null }), "language");
    expectInvalidInput(() => parseUpdateUserProfileInput({ language: "de" }), "language");
    expectInvalidInput(() => parseUpdateUserProfileInput({ fcmToken: "" }), "fcmToken");
    expectInvalidInput(
      () => parseUpdateUserProfileInput({ fcmToken: "a".repeat(4097) }),
      "fcmToken",
    );
    expectInvalidInput(
      () => parseUpdateUserProfileInput({ fcmToken: "tok\r\n" }),
      "fcmToken",
    );
  });
});

describe("API-03 deleteAccount gates & Queue/EV-03 reconciliation", () => {
  it("requires literal DELETE confirmation phrase", () => {
    expect(parseDeleteAccountInput({ confirmPhrase: "DELETE" })).toEqual({
      confirmPhrase: "DELETE",
    });

    for (const bad of ["delete", " DELETE ", "", "CONFIRM", null, 123]) {
      expectInvalidInput(() => parseDeleteAccountInput({ confirmPhrase: bad }), "confirmPhrase");
    }
    expectInvalidInput(() => parseDeleteAccountInput({}), "confirmPhrase");
  });

  it("enforces auth_time <= 300 seconds (300 allowed, 301 rejected with reauth_required)", () => {
    const authTimeSeconds = 1_700_000_000;
    expect(() =>
      assertRecentAuth(authTimeSeconds, new Date((authTimeSeconds + 300) * 1000 + 900)),
    ).not.toThrow();

    try {
      assertRecentAuth(authTimeSeconds, new Date((authTimeSeconds + 301) * 1000));
      expect.unreachable("Expected reauth_required");
    } catch (err) {
      expect(err).toBeInstanceOf(HttpsError);
      const httpsErr = err as HttpsError;
      expect(httpsErr.code).toBe("failed-precondition");
      expect(httpsErr.details).toEqual({ errorCode: "reauth_required" });
    }

    try {
      assertRecentAuth(undefined, new Date((authTimeSeconds + 10) * 1000));
      expect.unreachable("Expected reauth_required for missing auth_time");
    } catch (err) {
      expect(err).toBeInstanceOf(HttpsError);
      expect((err as HttpsError).details).toEqual({ errorCode: "reauth_required" });
    }
  });

  it("reconciles Queue active slot, waiting list, draining auto-close, and EV-03 candidate indices", () => {
    const result = computeQueueReconciliationAfterCancellations({
      queueStatus: "draining",
      currentSessionId: "ses_1",
      countedSessionTickets: 5,
      activeTicketId: "tkt_called_user",
      activeTicketNumber: "A-002",
      activeTicketStatus: "called",
      waitingTicketIds: ["tkt_w1", "tkt_wait_user", "tkt_w2", "tkt_w3"],
      alertThreshold: 1,
      canceledTickets: [
        { ticketId: "tkt_called_user", sessionId: "ses_1" },
        { ticketId: "tkt_wait_user", sessionId: "ses_1" },
      ],
    });

    expect(result).toEqual({
      nextStatus: "draining",
      nextActiveTicketId: null,
      nextActiveTicketNumber: null,
      nextActiveTicketStatus: null,
      nextWaitingTicketIds: ["tkt_w1", "tkt_w2", "tkt_w3"],
      nextCountedSessionTickets: 3,
      ev03CandidateIdsWithPeopleAhead: [
        // tkt_w1 started at 1 (0 waiting + 1 active) <= threshold 1, so it did not cross.
        // tkt_w2 moved from 3 (2 waiting + 1 active) -> 1 (1 waiting + 0 active).
        { ticketId: "tkt_w2", peopleAhead: 1 },
      ],
    });

    // Auto-closes draining queue when last active ticket is removed
    const drained = computeQueueReconciliationAfterCancellations({
      queueStatus: "draining",
      currentSessionId: "ses_1",
      countedSessionTickets: 1,
      activeTicketId: null,
      activeTicketNumber: null,
      activeTicketStatus: null,
      waitingTicketIds: ["tkt_last"],
      alertThreshold: 2,
      canceledTickets: [{ ticketId: "tkt_last", sessionId: "ses_1" }],
    });
    expect(drained.nextStatus).toBe("closed");
    expect(drained.nextWaitingTicketIds).toEqual([]);
    expect(drained.nextCountedSessionTickets).toBe(0);
    expect(drained.ev03CandidateIdsWithPeopleAhead).toEqual([]);
  });

  it("counts occupied active slot and skips non-crossing positions on EV-03 reconciliation", () => {
    const slotClearedOnly = computeQueueReconciliationAfterCancellations({
      queueStatus: "open",
      currentSessionId: "ses_1",
      countedSessionTickets: 5,
      activeTicketId: "tkt_active",
      activeTicketNumber: "A-001",
      activeTicketStatus: "called",
      waitingTicketIds: ["tkt_1", "tkt_2", "tkt_3", "tkt_4"],
      alertThreshold: 2,
      canceledTickets: [{ ticketId: "tkt_active", sessionId: "ses_1" }],
    });
    // Before: tkt_1=1, tkt_2=2, tkt_3=3, tkt_4=4 (with occupied active slot)
    // After:  tkt_1=0, tkt_2=1, tkt_3=2, tkt_4=3 -> only tkt_3 crosses >2 to <=2
    expect(slotClearedOnly.ev03CandidateIdsWithPeopleAhead).toEqual([
      { ticketId: "tkt_3", peopleAhead: 2 },
    ]);

    const behindCanceled = computeQueueReconciliationAfterCancellations({
      queueStatus: "open",
      currentSessionId: "ses_1",
      countedSessionTickets: 4,
      activeTicketId: "tkt_active",
      activeTicketNumber: "A-001",
      activeTicketStatus: "serving",
      waitingTicketIds: ["tkt_1", "tkt_2", "tkt_tail"],
      alertThreshold: 2,
      canceledTickets: [{ ticketId: "tkt_tail", sessionId: "ses_1" }],
    });
    expect(behindCanceled.ev03CandidateIdsWithPeopleAhead).toEqual([]);
  });

  it("extracts typed Queue reconciliation input and rejects invalid stored Queue status", () => {
    const input = buildQueueReconciliationInput(
      null,
      {
        status: "paused",
        sessionId: "ses_p1",
        countedSessionTickets: 3,
        waitingTicketIds: ["tkt_1"],
        nowServingNumber: "A-001",
        activeTicketStatus: "serving",
      },
      [{ ticketId: "tkt_1", sessionId: "ses_p1" }],
    );
    expect(input).toEqual({
      queueStatus: "paused",
      currentSessionId: "ses_p1",
      countedSessionTickets: 3,
      activeTicketId: null,
      activeTicketNumber: "A-001",
      activeTicketStatus: "serving",
      waitingTicketIds: ["tkt_1"],
      alertThreshold: 2,
      canceledTickets: [{ ticketId: "tkt_1", sessionId: "ses_p1" }],
    });

    expect(() =>
      buildQueueReconciliationInput({ status: "corrupt_status" }, null, []),
    ).toThrow(HttpsError);
  });
});
