import { describe, expect, it } from "vitest";
import { createStructuredLogger, type StructuredLogEntry } from "../../src/shared";
import {
  escapeHtml,
  sendStaffInviteEmail,
  stripHeaderNewlines,
} from "../../src/integrations/email-dispatcher";

describe("EXT-03 Email Dispatcher (unit)", () => {
  it("escapes HTML special characters and strips header CR/LF/NUL characters", () => {
    expect(escapeHtml(`<script>alert("x'&")</script>`)).toBe(
      "&lt;script&gt;alert(&quot;x&#39;&amp;&quot;)&lt;/script&gt;",
    );
    expect(stripHeaderNewlines("Org\r\nBcc: evil@attacker.test\0Name")).toBe(
      "OrgBcc: evil@attacker.testName",
    );
  });

  it("sends Gmail SMTP over TLS with escaped HTML, CR/LF-stripped headers, and 10s timeouts", async () => {
    let capturedTransportOptions: Record<string, unknown> | undefined;
    let capturedMail: Record<string, unknown> | undefined;
    let closed = false;

    const result = await sendStaffInviteEmail(
      {
        orgId: "org_112233",
        inviteId: "inv_112233",
        requestId: "550e8400-e29b-41d4-a716-446655440001",
        recipientEmail: "staff@example.com",
        inviteCode: "W4K9R2NP",
        orgNameAr: "عيادة <الأمل>",
        orgNameEn: `Al-Amal "Clinic" & Care\r\nBcc: attacker@evil.test`,
        queueNames: [
          { nameAr: "الاستقبال", nameEn: `<Reception> & 'Desk'` },
        ],
        expiresAtIso: "2026-12-24T08:20:00Z",
      },
      {
        smtpConfig: { user: "noreply@dawr.app", pass: "super-secret-app-pw" },
        createTransport: (options) => {
          capturedTransportOptions = options as unknown as Record<string, unknown>;
          return {
            async sendMail(mail) {
              capturedMail = mail as unknown as Record<string, unknown>;
              return {
                accepted: ["staff@example.com"],
                rejected: [],
                response: "250 2.0.0 OK",
              };
            },
            close() {
              closed = true;
            },
          };
        },
      },
    );

    expect(result).toEqual({ status: "sent", emailSent: true });
    expect(closed).toBe(true);
    expect(capturedTransportOptions).toMatchObject({
      host: "smtp.gmail.com",
      port: 465,
      secure: true,
      connectionTimeout: 10_000,
      greetingTimeout: 10_000,
      socketTimeout: 10_000,
      auth: {
        user: "noreply@dawr.app",
        pass: "super-secret-app-pw",
      },
    });
    expect(String(capturedMail?.["subject"])).not.toMatch(/[\r\n\0]/);
    expect(String(capturedMail?.["html"])).not.toContain("<script>");
    expect(String(capturedMail?.["html"])).not.toContain("<Reception>");
    expect(String(capturedMail?.["html"])).toContain("عيادة &lt;الأمل&gt;");
    expect(String(capturedMail?.["html"])).toContain(
      "Al-Amal &quot;Clinic&quot; &amp; Care",
    );
    expect(String(capturedMail?.["html"])).toContain(
      "&lt;Reception&gt; &amp; &#39;Desk&#39;",
    );
    expect(String(capturedMail?.["html"])).toContain("W4K9R2NP");
  });

  it("handles 10s timeout gracefully without throwing and logs without leaking PII or secrets", async () => {
    const entries: StructuredLogEntry[] = [];
    const logger = createStructuredLogger({
      component: "EmailDispatcher",
      sink: (entry) => entries.push(entry),
    });

    const result = await sendStaffInviteEmail(
      {
        orgId: "org_timeout",
        inviteId: "inv_timeout",
        requestId: "550e8400-e29b-41d4-a716-446655440002",
        recipientEmail: "private.staff@example.com",
        inviteCode: "SECRET99",
        orgNameAr: null,
        orgNameEn: "Timeout Org",
        queueNames: [{ nameAr: null, nameEn: "Window 1" }],
        expiresAtIso: "2026-12-24T08:20:00Z",
      },
      {
        smtpConfig: JSON.stringify({ user: "sender@dawr.app", pass: "top-secret-pass" }),
        timeoutMs: 25,
        logger,
        createTransport: () => ({
          sendMail: () => new Promise(() => undefined),
          close: () => undefined,
        }),
      },
    );

    expect(result).toEqual({
      status: "timed_out",
      emailSent: false,
      reason: "smtp_timeout",
    });
    expect(entries).toHaveLength(1);
    const serialized = JSON.stringify(entries[0]);
    expect(serialized).not.toContain("private.staff@example.com");
    expect(serialized).not.toContain("SECRET99");
    expect(serialized).not.toContain("top-secret-pass");
    expect(serialized).not.toContain("sender@dawr.app");
    expect(entries[0]?.context).toMatchObject({
      orgId: "org_timeout",
      inviteId: "inv_timeout",
      requestId: "550e8400-e29b-41d4-a716-446655440002",
      emailSent: false,
    });
  });

  it("handles SMTP errors and missing/invalid config gracefully without throwing", async () => {
    const entries: StructuredLogEntry[] = [];
    const logger = createStructuredLogger({
      component: "EmailDispatcher",
      sink: (entry) => entries.push(entry),
    });

    const missingConfigResult = await sendStaffInviteEmail(
      {
        orgId: "org_cfg",
        inviteId: "inv_cfg",
        requestId: "550e8400-e29b-41d4-a716-446655440003",
        recipientEmail: "clerk@example.com",
        inviteCode: "ABCD2345",
        orgNameAr: null,
        orgNameEn: "Org",
        queueNames: [{ nameAr: null, nameEn: "Q1" }],
        expiresAtIso: "2026-12-24T08:20:00Z",
      },
      {
        smtpConfig: undefined,
        logger,
      },
    );
    expect(missingConfigResult).toEqual({
      status: "failed",
      emailSent: false,
      reason: "missing_or_invalid_smtp_config",
    });

    const smtpErrorResult = await sendStaffInviteEmail(
      {
        orgId: "org_err",
        inviteId: "inv_err",
        requestId: "550e8400-e29b-41d4-a716-446655440004",
        recipientEmail: "clerk@example.com",
        inviteCode: "ABCD2345",
        orgNameAr: null,
        orgNameEn: "Org",
        queueNames: [{ nameAr: null, nameEn: "Q1" }],
        expiresAtIso: "2026-12-24T08:20:00Z",
      },
      {
        smtpConfig: { user: "sender@dawr.app", pass: "secret-pw" },
        logger,
        createTransport: () => ({
          async sendMail() {
            throw new Error("535-5.7.8 Username and Password not accepted for sender@dawr.app");
          },
          close: () => undefined,
        }),
      },
    );
    expect(smtpErrorResult).toEqual({
      status: "failed",
      emailSent: false,
      reason: "smtp_error",
    });
    expect(entries).toHaveLength(2);
    const serialized = JSON.stringify(entries);
    expect(serialized).not.toContain("clerk@example.com");
    expect(serialized).not.toContain("ABCD2345");
    expect(serialized).not.toContain("secret-pw");
    expect(serialized).not.toContain("sender@dawr.app");
  });
});
