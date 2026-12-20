import { describe, expect, it, vi } from "vitest";
import {
  buildQueueAlertMessage,
  dispatchQueueAlerts,
  FCM_MAX_PAYLOAD_BYTES,
  FCM_NOTIFICATION_CHANNEL_ID,
  sendQueueAlert,
  type FcmMessagingLike,
  type QueueAlertInput,
  type QueueAlertMessage,
} from "../../src/integrations";
import {
  createStructuredLogger,
  isLowercaseUuidV4,
  type StructuredLogEntry,
} from "../../src/shared";

describe("notification dispatcher", () => {
  it("builds a localized Arabic EV-04 turn_called FCM HTTP v1 payload with string data under 4096 bytes", () => {
    const message: QueueAlertMessage = buildQueueAlertMessage({
      eventType: "turn_called",
      eventId: "9a1b2c3d-4e5f-4a7b-8c9d-0e1f2a3b4c5d",
      ticketId: "tkt_9012a3b4c5d6e7f8g9h0",
      queueId: "que_aa11bb22cc33dd44ee55",
      ticketNumber: "A-019",
      queueNameAr: "شباك الشهادات",
      queueNameEn: "Certificates Desk",
      graceTimerMinutes: 3,
      graceExpiresAt: "2026-12-17T09:45:00Z",
      recipient: {
        customerUid: "usr_customer_1",
        isWalkIn: false,
        language: "ar",
        fcmToken: "fcm_tok_example_9a8b7c",
      },
    });

    expect(message.token).toBe("fcm_tok_example_9a8b7c");
    expect(message.android).toEqual({
      priority: "high",
      notification: {
        channelId: FCM_NOTIFICATION_CHANNEL_ID,
      },
    });
    expect(message.notification.title).toContain("A-019");
    expect(message.notification.body).toContain("شباك الشهادات");
    expect(message.notification.body).toContain("3");
    expect(message.data).toEqual({
      eventType: "turn_called",
      eventId: "9a1b2c3d-4e5f-4a7b-8c9d-0e1f2a3b4c5d",
      ticketId: "tkt_9012a3b4c5d6e7f8g9h0",
      queueId: "que_aa11bb22cc33dd44ee55",
      ticketNumber: "A-019",
      graceExpiresAt: "2026-12-17T09:45:00Z",
    });
    for (const value of Object.values(message.data)) {
      expect(typeof value).toBe("string");
    }
    const { token: _token, ...payload } = message;
    expect(Buffer.byteLength(JSON.stringify(payload), "utf8")).toBeLessThan(FCM_MAX_PAYLOAD_BYTES);
  });

  it("sends EV-04 through injected FCM messaging and reports generated UUID v4 eventId and latency", async () => {
    const sent: QueueAlertMessage[] = [];
    const messaging: FcmMessagingLike = {
      send: vi.fn(async (msg: QueueAlertMessage) => {
        sent.push(msg);
        return "projects/demo-dawr/messages/123";
      }),
    };
    let tick = 1_000;
    const result = await sendQueueAlert(
      {
        eventType: "turn_called",
        ticketId: "tkt_01",
        queueId: "que_01",
        ticketNumber: "B-007",
        queueNameAr: null,
        queueNameEn: "Main Desk",
        graceTimerMinutes: 5,
        graceExpiresAt: "2026-12-17T10:00:00Z",
        recipient: {
          customerUid: "usr_01",
          isWalkIn: false,
          language: "en",
          fcmToken: "fcm_tok_en_01",
        },
      },
      {
        messaging,
        clock: () => {
          const current = tick;
          tick += 25;
          return current;
        },
      },
    );

    expect(result.status).toBe("sent");
    expect(result.latencyMs).toBe(25);
    expect(isLowercaseUuidV4(result.eventId)).toBe(true);
    expect(sent).toHaveLength(1);
    expect(sent[0]?.notification.title).toContain("B-007");
    expect(sent[0]?.notification.body).toContain("Main Desk");
    expect(sent[0]?.notification.body).toContain("5");
    expect(sent[0]?.data.eventId).toBe(result.eventId);
  });

  it.each([
    [
      "EV-03 turn_approaching",
      {
        eventType: "turn_approaching" as const,
        peopleAhead: 2,
      },
      { reason: undefined, graceExpiresAt: "" },
    ],
    [
      "EV-05 ticket_missed",
      {
        eventType: "ticket_missed" as const,
      },
      { reason: undefined, graceExpiresAt: "" },
    ],
    [
      "EV-06 queue_paused",
      {
        eventType: "queue_paused" as const,
      },
      { reason: undefined, graceExpiresAt: "" },
    ],
    [
      "EV-07 queue_closed_canceled (manual_close)",
      {
        eventType: "queue_closed_canceled" as const,
        reason: "manual_close" as const,
      },
      { reason: "manual_close", graceExpiresAt: "" },
    ],
    [
      "EV-07 queue_closed_canceled (midnight_reset)",
      {
        eventType: "queue_closed_canceled" as const,
        reason: "midnight_reset" as const,
      },
      { reason: "midnight_reset", graceExpiresAt: "" },
    ],
  ])("builds %s payloads in both Arabic and English", (_label, eventFields, expected) => {
    const base = {
      eventId: "11111111-2222-4333-8444-555555555555",
      ticketId: "tkt_42",
      queueId: "que_42",
      ticketNumber: "C-042",
      queueNameAr: "عيادة الباطنة",
      queueNameEn: "Internal Clinic",
    };

    for (const language of ["ar", "en"] as const) {
      const msg = buildQueueAlertMessage({
        ...base,
        ...eventFields,
        recipient: {
          customerUid: "usr_42",
          isWalkIn: false,
          language,
          fcmToken: "tok_42",
        },
      } as QueueAlertInput);

      expect(msg.android.priority).toBe("high");
      expect(msg.android.notification.channelId).toBe("dawr_queue_alerts");
      expect(msg.notification.title).toContain("C-042");
      expect(msg.notification.body).toContain(language === "ar" ? "عيادة الباطنة" : "Internal Clinic");
      expect(msg.data.eventType).toBe(eventFields.eventType);
      expect(msg.data.eventId).toBe(base.eventId);
      expect(msg.data.ticketId).toBe("tkt_42");
      expect(msg.data.queueId).toBe("que_42");
      expect(msg.data.ticketNumber).toBe("C-042");
      expect(msg.data.graceExpiresAt).toBe(expected.graceExpiresAt);
      if (expected.reason === undefined) {
        expect(msg.data).not.toHaveProperty("reason");
      } else {
        expect(msg.data.reason).toBe(expected.reason);
      }
      for (const value of Object.values(msg.data)) {
        expect(typeof value).toBe("string");
      }
      const { token: _token, ...payload } = msg;
      expect(Buffer.byteLength(JSON.stringify(payload), "utf8")).toBeLessThan(FCM_MAX_PAYLOAD_BYTES);
    }
  });

  it("falls back between bilingual Queue names and truncates oversized Arabic names below 4096 bytes", () => {
    const arFallback = buildQueueAlertMessage({
      eventType: "queue_paused",
      eventId: "22222222-2222-4333-8444-555555555555",
      ticketId: "tkt_fb",
      queueId: "que_fb",
      ticketNumber: "A-001",
      queueNameAr: null,
      queueNameEn: "Service Window",
      recipient: { customerUid: "usr_fb", isWalkIn: false, language: "ar", fcmToken: "tok_fb" },
    });
    expect(arFallback.notification.body).toContain("Service Window");

    const enFallback = buildQueueAlertMessage({
      eventType: "ticket_missed",
      eventId: "33333333-2222-4333-8444-555555555555",
      ticketId: "tkt_fb2",
      queueId: "que_fb2",
      ticketNumber: "A-002",
      queueNameAr: "خدمة العملاء",
      queueNameEn: "   ",
      recipient: { customerUid: "usr_fb2", isWalkIn: false, language: "en", fcmToken: "tok_fb2" },
    });
    expect(enFallback.notification.body).toContain("خدمة العملاء");

    const longArabicName = "شباك".repeat(600);
    const truncated = buildQueueAlertMessage({
      eventType: "turn_called",
      eventId: "44444444-2222-4333-8444-555555555555",
      ticketId: "tkt_big",
      queueId: "que_big",
      ticketNumber: "Z-999",
      queueNameAr: longArabicName,
      queueNameEn: null,
      graceTimerMinutes: 3,
      graceExpiresAt: "2026-12-17T12:00:00Z",
      recipient: { customerUid: "usr_big", isWalkIn: false, language: "ar", fcmToken: "tok_big" },
    });
    const { token: _token, ...payload } = truncated;
    expect(Buffer.byteLength(JSON.stringify(payload), "utf8")).toBeLessThan(FCM_MAX_PAYLOAD_BYTES);
    expect(truncated.notification.body).toContain("…");
    expect(truncated.notification.body).toContain("3");
  });

  it("skips Walk-in recipients and missing/blank tokens without calling FCM", async () => {
    const logs: StructuredLogEntry[] = [];
    const logger = createStructuredLogger({ component: "Test", sink: (entry) => logs.push(entry) });
    const send = vi.fn(async () => "msg_id");
    const messaging: FcmMessagingLike = { send };

    const walkIn = await sendQueueAlert(
      {
        eventType: "turn_approaching",
        ticketId: "tkt_w",
        queueId: "que_1",
        ticketNumber: "A-003",
        queueNameAr: "مكتب",
        queueNameEn: "Desk",
        peopleAhead: 1,
        recipient: { customerUid: null, isWalkIn: true, language: "ar", fcmToken: "should_not_send" },
      },
      { messaging, logger },
    );
    const missingToken = await sendQueueAlert(
      {
        eventType: "turn_approaching",
        ticketId: "tkt_m",
        queueId: "que_1",
        ticketNumber: "A-004",
        queueNameAr: "مكتب",
        queueNameEn: "Desk",
        peopleAhead: 1,
        recipient: { customerUid: "usr_m", isWalkIn: false, language: "en", fcmToken: "   " },
      },
      { messaging, logger },
    );

    expect(walkIn.status).toBe("skipped_walk_in");
    expect(missingToken.status).toBe("skipped_missing_token");
    expect(send).not.toHaveBeenCalled();
    expect(JSON.stringify(logs)).not.toContain("should_not_send");
  });

  it("handles stale tokens and transport failures without throwing, retrying, or logging tokens/PII", async () => {
    const logs: StructuredLogEntry[] = [];
    const logger = createStructuredLogger({ component: "Test", sink: (entry) => logs.push(entry) });
    const staleToken = "secret_stale_fcm_token_abc123";
    const failToken = "secret_fail_fcm_token_xyz789";

    const send = vi.fn(async (msg: QueueAlertMessage) => {
      if (msg.token === staleToken) {
        const err = new Error(`Token ${staleToken} for nour@example.com is unregistered`);
        (err as Error & { code?: string }).code = "messaging/registration-token-not-registered";
        throw err;
      }
      if (msg.token === failToken) {
        const err = new Error(`Internal FCM failure echoing ${failToken} and Nour Hassan`);
        (err as Error & { code?: string }).code = "messaging/internal-error";
        throw err;
      }
      return "ok";
    });
    const messaging: FcmMessagingLike = { send };

    const batch = await dispatchQueueAlerts(
      [
        {
          eventType: "turn_approaching",
          ticketId: "tkt_stale",
          queueId: "que_1",
          ticketNumber: "A-001",
          queueNameAr: "مكتب",
          queueNameEn: "Desk",
          peopleAhead: 1,
          recipient: { customerUid: "usr_stale", isWalkIn: false, language: "ar", fcmToken: staleToken },
        },
        {
          eventType: "queue_paused",
          ticketId: "tkt_fail",
          queueId: "que_1",
          ticketNumber: "A-002",
          queueNameAr: "مكتب",
          queueNameEn: "Desk",
          recipient: { customerUid: "usr_fail", isWalkIn: false, language: "en", fcmToken: failToken },
        },
        {
          eventType: "ticket_missed",
          ticketId: "tkt_ok",
          queueId: "que_1",
          ticketNumber: "A-003",
          queueNameAr: "مكتب",
          queueNameEn: "Desk",
          recipient: { customerUid: "usr_ok", isWalkIn: false, language: "en", fcmToken: "tok_ok" },
        },
      ],
      { messaging, logger },
    );

    expect(send).toHaveBeenCalledTimes(3);
    expect(batch.sentCount).toBe(1);
    expect(batch.staleTokenCount).toBe(1);
    expect(batch.failedCount).toBe(1);
    expect(batch.skippedCount).toBe(0);

    const serialized = JSON.stringify(logs);
    expect(serialized).not.toContain(staleToken);
    expect(serialized).not.toContain(failToken);
    expect(serialized).not.toContain("nour@example.com");
    expect(serialized).not.toContain("Nour Hassan");
    expect(serialized).not.toContain("tok_ok");
    expect(logs.some((e) => e.event === "queue_alert_stale_token" && e.context["errorCode"] === "messaging/registration-token-not-registered")).toBe(true);
    expect(logs.some((e) => e.event === "queue_alert_dispatch_failed" && e.context["errorCode"] === "messaging/internal-error")).toBe(true);
  });

  it("rejects invalid eventId, graceExpiresAt, graceTimerMinutes, or cancellation reason without sending or leaking eventId", async () => {
    const logs: StructuredLogEntry[] = [];
    const logger = createStructuredLogger({ component: "Test", sink: (entry) => logs.push(entry) });
    const send = vi.fn(async () => "msg_id");
    const messaging: FcmMessagingLike = { send };
    const leakedEventId = "secret_token_accidentally_in_eventId";
    const invalidEventId = await sendQueueAlert(
      {
        eventType: "queue_paused",
        eventId: leakedEventId,
        ticketId: "tkt_1",
        queueId: "que_1",
        ticketNumber: "A-001",
        queueNameAr: "مكتب",
        queueNameEn: "Desk",
        recipient: { customerUid: "usr_1", isWalkIn: false, language: "en", fcmToken: "tok_1" },
      },
      { messaging, logger },
    );
    const invalidGrace = await sendQueueAlert(
      {
        eventType: "turn_called",
        ticketId: "tkt_1",
        queueId: "que_1",
        ticketNumber: "A-001",
        queueNameAr: "مكتب",
        queueNameEn: "Desk",
        graceTimerMinutes: 0,
        graceExpiresAt: "not-a-timestamp",
        recipient: { customerUid: "usr_1", isWalkIn: false, language: "en", fcmToken: "tok_1" },
      },
      { messaging, logger },
    );
    const impossibleDate = await sendQueueAlert(
      {
        eventType: "turn_called",
        ticketId: "tkt_1",
        queueId: "que_1",
        ticketNumber: "A-001",
        queueNameAr: "مكتب",
        queueNameEn: "Desk",
        graceTimerMinutes: 3,
        graceExpiresAt: "2026-02-30T10:00:00Z",
        recipient: { customerUid: "usr_1", isWalkIn: false, language: "en", fcmToken: "tok_1" },
      },
      { messaging, logger },
    );
    const fractionalSeconds = await sendQueueAlert(
      {
        eventType: "turn_called",
        ticketId: "tkt_1",
        queueId: "que_1",
        ticketNumber: "A-001",
        queueNameAr: "مكتب",
        queueNameEn: "Desk",
        graceTimerMinutes: 3,
        graceExpiresAt: "2026-12-17T10:00:00.123Z",
        recipient: { customerUid: "usr_1", isWalkIn: false, language: "en", fcmToken: "tok_1" },
      },
      { messaging, logger },
    );
    const invalidReason = await sendQueueAlert(
      {
        eventType: "queue_closed_canceled",
        ticketId: "tkt_1",
        queueId: "que_1",
        ticketNumber: "A-001",
        queueNameAr: "مكتب",
        queueNameEn: "Desk",
        reason: "unexpected" as "manual_close",
        recipient: { customerUid: "usr_1", isWalkIn: false, language: "en", fcmToken: "tok_1" },
      },
      { messaging, logger },
    );
    const blankUid = await sendQueueAlert(
      {
        eventType: "queue_paused",
        ticketId: "tkt_1",
        queueId: "que_1",
        ticketNumber: "A-001",
        queueNameAr: "مكتب",
        queueNameEn: "Desk",
        recipient: { customerUid: "   ", isWalkIn: false, language: "en", fcmToken: "tok_1" },
      },
      { messaging, logger },
    );

    expect(invalidEventId.status).toBe("failed");
    expect(invalidEventId.eventId).toBe("");
    expect(invalidGrace.status).toBe("failed");
    expect(impossibleDate.status).toBe("failed");
    expect(fractionalSeconds.status).toBe("failed");
    expect(invalidReason.status).toBe("failed");
    expect(blankUid.status).toBe("skipped_walk_in");
    expect(JSON.stringify(logs)).not.toContain(leakedEventId);
    expect(send).not.toHaveBeenCalled();
  });
});
