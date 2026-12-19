import nodemailer from "nodemailer";
import {
  createStructuredLogger,
  EMAIL_PATTERN,
  type StructuredLogger,
} from "../shared";

export const DEFAULT_SMTP_TIMEOUT_MS = 10_000 as const;
const GMAIL_SMTP_HOST = "smtp.gmail.com" as const;
const GMAIL_SMTP_PORT = 465 as const;
const LOOPBACK_HOSTS = new Set(["127.0.0.1", "localhost", "[::1]"]);

export interface GmailSmtpConfig {
  readonly user: string;
  readonly pass: string;
}

export interface SmtpQueueName {
  readonly nameAr: string | null;
  readonly nameEn: string | null;
}

export interface SendStaffInviteEmailInput {
  readonly orgId: string;
  readonly inviteId: string;
  readonly requestId: string;
  readonly recipientEmail: string;
  readonly inviteCode: string;
  readonly orgNameAr: string | null;
  readonly orgNameEn: string | null;
  readonly queueNames: readonly SmtpQueueName[];
  readonly expiresAtIso: string;
}

export interface MailSendOptions {
  readonly from: string;
  readonly to: string;
  readonly subject: string;
  readonly text: string;
  readonly html: string;
}

export interface MailSendResult {
  readonly accepted?: readonly unknown[];
  readonly rejected?: readonly unknown[];
  readonly response?: string;
}

export interface MailTransportLike {
  sendMail(mail: MailSendOptions): Promise<MailSendResult>;
  close?(): void;
}

export interface TransportConfig {
  readonly host: string;
  readonly port: number;
  readonly secure: boolean;
  readonly ignoreTLS?: boolean;
  readonly connectionTimeout: number;
  readonly greetingTimeout: number;
  readonly socketTimeout: number;
  readonly auth?: {
    readonly user: string;
    readonly pass: string;
  };
}

export interface EmulatorSmtpEndpoint {
  readonly host: string;
  readonly port: number;
}

export interface EmailDispatcherDeps {
  readonly smtpConfig?: unknown;
  readonly createTransport?: (config: TransportConfig) => MailTransportLike;
  readonly timeoutMs?: number;
  readonly logger?: StructuredLogger;
  readonly emulatorEndpoint?: EmulatorSmtpEndpoint | null;
}

export type EmailDispatchStatus = "sent" | "timed_out" | "failed";

export interface EmailDispatchResult {
  readonly status: EmailDispatchStatus;
  readonly emailSent: boolean;
  readonly reason?: string;
}

/**
 * Escapes HTML metacharacters to prevent injection inside HTML email bodies (SC-11).
 */
export function escapeHtml(value: string): string {
  return value
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

/**
 * Strips CR, LF, and NUL bytes from SMTP header values to prevent header injection (SC-11).
 */
export function stripHeaderNewlines(value: string): string {
  return value.replace(/[\r\n\0]/g, "");
}

function hasControlChars(value: string): boolean {
  for (let i = 0; i < value.length; i++) {
    const code = value.charCodeAt(i);
    if (code < 0x20 || code === 0x7f) {
      return true;
    }
  }
  return false;
}

function isValidEmailAddress(value: string): boolean {
  if (hasControlChars(value)) {
    return false;
  }
  const trimmed = value.trim();
  return trimmed.length > 0 && trimmed.length <= 254 && EMAIL_PATTERN.test(trimmed);
}

/**
 * Parses `{ user, pass }` from the Secret Manager `gmail-smtp-config` JSON payload (AD-15, SC-08).
 */
export function parseGmailSmtpConfig(raw: unknown): GmailSmtpConfig | null {
  let candidate: unknown = raw;
  if (typeof raw === "string") {
    const trimmed = raw.trim();
    if (trimmed.length === 0) {
      return null;
    }
    try {
      candidate = JSON.parse(trimmed);
    } catch {
      return null;
    }
  }

  if (typeof candidate !== "object" || candidate === null || Array.isArray(candidate)) {
    return null;
  }

  const record = candidate as Record<string, unknown>;
  const userRaw = record["user"];
  const passRaw = record["pass"];
  if (typeof userRaw !== "string" || typeof passRaw !== "string") {
    return null;
  }

  const user = stripHeaderNewlines(userRaw.trim());
  const pass = passRaw.trim();
  if (!isValidEmailAddress(user) || pass.length === 0) {
    return null;
  }

  return { user, pass };
}

function resolveEmulatorEndpoint(
  explicit: EmulatorSmtpEndpoint | null | undefined,
  hasRealSmtpConfig: boolean,
): EmulatorSmtpEndpoint | null {
  if (explicit) {
    return LOOPBACK_HOSTS.has(explicit.host) ? explicit : null;
  }
  const isEmulator = process.env["FUNCTIONS_EMULATOR"] === "true";
  const projectId =
    process.env["GCLOUD_PROJECT"] ?? process.env["GOOGLE_CLOUD_PROJECT"] ?? "";
  if (!isEmulator || !projectId.startsWith("demo-")) {
    return null;
  }
  const rawPort =
    process.env["DAWR_EMULATOR_SMTP_PORT"]?.trim() ??
    (hasRealSmtpConfig ? undefined : "25025");
  if (!rawPort) {
    return null;
  }
  const port = Number(rawPort);
  const host = (process.env["DAWR_EMULATOR_SMTP_HOST"] ?? "127.0.0.1").trim();
  if (!LOOPBACK_HOSTS.has(host) || !Number.isInteger(port) || port <= 0 || port > 65535) {
    return null;
  }
  return { host, port };
}

function formatOrgDisplayName(orgNameAr: string | null, orgNameEn: string | null): string {
  const names = [orgNameEn, orgNameAr]
    .map((item) => (typeof item === "string" ? stripHeaderNewlines(item.trim()) : ""))
    .filter((item) => item.length > 0);
  return names.length > 0 ? names.join(" / ") : "DAWR Organization";
}

function formatQueueList(queueNames: readonly SmtpQueueName[]): readonly string[] {
  return queueNames.map((q) => {
    const parts = [q.nameEn, q.nameAr]
      .map((item) => (typeof item === "string" ? item.trim() : ""))
      .filter((item) => item.length > 0);
    return parts.length > 0 ? parts.join(" / ") : "Queue";
  });
}

function buildInviteMail(
  input: SendStaffInviteEmailInput,
  fromAddress: string,
): MailSendOptions {
  const safeFrom = stripHeaderNewlines(fromAddress);
  const safeTo = stripHeaderNewlines(input.recipientEmail.trim());
  const safeCode = stripHeaderNewlines(input.inviteCode.trim().toUpperCase());
  const safeOrgTitle = formatOrgDisplayName(input.orgNameAr, input.orgNameEn);
  const subject = stripHeaderNewlines(
    `DAWR Staff Invitation — ${safeOrgTitle}`,
  );
  const formattedQueues = formatQueueList(input.queueNames);
  const escapedOrgEn = input.orgNameEn ? escapeHtml(input.orgNameEn.trim()) : null;
  const escapedOrgAr = input.orgNameAr ? escapeHtml(input.orgNameAr.trim()) : null;
  const escapedOrgLine = [escapedOrgEn, escapedOrgAr].filter(Boolean).join(" / ") || "DAWR";
  const escapedQueueItems = formattedQueues
    .map((name) => `<li>${escapeHtml(name)}</li>`)
    .join("");
  const escapedCode = escapeHtml(safeCode);
  const escapedExpires = escapeHtml(stripHeaderNewlines(input.expiresAtIso));

  const html = [
    `<div style="font-family: Arial, sans-serif; line-height: 1.5;">`,
    `<h2>DAWR Staff Invitation</h2>`,
    `<p>You have been invited to join <strong>${escapedOrgLine}</strong> as Staff.</p>`,
    `<p><strong>Invite code:</strong> <code>${escapedCode}</code></p>`,
    `<p><strong>Assigned queues:</strong></p>`,
    `<ul>${escapedQueueItems}</ul>`,
    `<p>Expires at: ${escapedExpires}</p>`,
    `</div>`,
  ].join("");

  const text = [
    `DAWR Staff Invitation`,
    `Organization: ${safeOrgTitle}`,
    `Invite code: ${safeCode}`,
    `Assigned queues: ${formattedQueues.join(", ")}`,
    `Expires at: ${stripHeaderNewlines(input.expiresAtIso)}`,
  ].join("\n");

  return {
    from: `DAWR <${safeFrom}>`,
    to: safeTo,
    subject,
    text,
    html,
  };
}

function isTimeoutError(err: unknown): boolean {
  if (!(err instanceof Error)) {
    return false;
  }
  const code = (err as { code?: unknown }).code;
  return (
    code === "ETIMEDOUT" ||
    code === "ESOCKET" ||
    err.message.toLowerCase().includes("timeout")
  );
}

/**
 * Sends a single Staff invitation email via Gmail SMTP over TLS (EXT-03).
 * Never throws; logs failures without leaking PII, invite codes, or SMTP secrets (SC-10).
 */
export async function sendStaffInviteEmail(
  input: SendStaffInviteEmailInput,
  deps: EmailDispatcherDeps = {},
): Promise<EmailDispatchResult> {
  const logger = deps.logger ?? createStructuredLogger({ component: "EmailDispatcher" });
  const timeoutMs =
    typeof deps.timeoutMs === "number" && deps.timeoutMs > 0
      ? deps.timeoutMs
      : DEFAULT_SMTP_TIMEOUT_MS;

  if (!isValidEmailAddress(input.recipientEmail)) {
    logger.error("invite_email_failed", {
      orgId: input.orgId,
      inviteId: input.inviteId,
      requestId: input.requestId,
      emailSent: false,
      reason: "invalid_recipient",
    });
    return { status: "failed", emailSent: false, reason: "invalid_recipient" };
  }

  const parsedConfig = parseGmailSmtpConfig(deps.smtpConfig);
  const emulatorEndpoint = resolveEmulatorEndpoint(
    deps.emulatorEndpoint,
    parsedConfig !== null,
  );
  const smtpAuth =
    parsedConfig ??
    (emulatorEndpoint !== null
      ? { user: "emulator@dawr.test", pass: "emulator-local" }
      : null);

  if (smtpAuth === null) {
    logger.error("invite_email_failed", {
      orgId: input.orgId,
      inviteId: input.inviteId,
      requestId: input.requestId,
      emailSent: false,
      reason: "missing_or_invalid_smtp_config",
    });
    return {
      status: "failed",
      emailSent: false,
      reason: "missing_or_invalid_smtp_config",
    };
  }

  const transportConfig: TransportConfig =
    emulatorEndpoint !== null
      ? {
          host: emulatorEndpoint.host,
          port: emulatorEndpoint.port,
          secure: false,
          ignoreTLS: true,
          connectionTimeout: timeoutMs,
          greetingTimeout: timeoutMs,
          socketTimeout: timeoutMs,
        }
      : {
          host: GMAIL_SMTP_HOST,
          port: GMAIL_SMTP_PORT,
          secure: true,
          connectionTimeout: timeoutMs,
          greetingTimeout: timeoutMs,
          socketTimeout: timeoutMs,
          auth: {
            user: smtpAuth.user,
            pass: smtpAuth.pass,
          },
        };

  const createTransport =
    deps.createTransport ??
    ((cfg: TransportConfig): MailTransportLike =>
      nodemailer.createTransport(cfg) as unknown as MailTransportLike);

  const mail = buildInviteMail(input, smtpAuth.user);
  const transport = createTransport(transportConfig);

  let timer: ReturnType<typeof setTimeout> | undefined;
  try {
    const sendPromise = transport.sendMail(mail);
    const timeoutPromise = new Promise<never>((_resolve, reject) => {
      timer = setTimeout(() => {
        const timeoutErr = new Error("SMTP send timeout exceeded");
        (timeoutErr as Error & { code?: string }).code = "ETIMEDOUT";
        reject(timeoutErr);
      }, timeoutMs);
    });

    const result = await Promise.race([sendPromise, timeoutPromise]);
    const rejectedCount = Array.isArray(result.rejected) ? result.rejected.length : 0;
    const acceptedCount = Array.isArray(result.accepted) ? result.accepted.length : 0;
    if (rejectedCount > 0 || (Array.isArray(result.accepted) && acceptedCount === 0)) {
      logger.error("invite_email_failed", {
        orgId: input.orgId,
        inviteId: input.inviteId,
        requestId: input.requestId,
        emailSent: false,
        reason: "smtp_rejected",
      });
      return { status: "failed", emailSent: false, reason: "smtp_rejected" };
    }

    return { status: "sent", emailSent: true };
  } catch (err) {
    if (isTimeoutError(err)) {
      logger.error("invite_email_timed_out", {
        orgId: input.orgId,
        inviteId: input.inviteId,
        requestId: input.requestId,
        emailSent: false,
        reason: "smtp_timeout",
      });
      return { status: "timed_out", emailSent: false, reason: "smtp_timeout" };
    }

    logger.error("invite_email_failed", {
      orgId: input.orgId,
      inviteId: input.inviteId,
      requestId: input.requestId,
      emailSent: false,
      reason: "smtp_error",
    });
    return { status: "failed", emailSent: false, reason: "smtp_error" };
  } finally {
    if (timer !== undefined) {
      clearTimeout(timer);
    }
    try {
      transport.close?.();
    } catch {
      // Ignore transport close errors after dispatch completion.
    }
  }
}
