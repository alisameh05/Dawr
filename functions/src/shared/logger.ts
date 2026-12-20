export type LogSeverity = "INFO" | "WARNING" | "ERROR";

const SAFE_LOG_CONTEXT_KEYS = new Set<string>([
  "uid",
  "orgId",
  "queueId",
  "ticketId",
  "sessionId",
  "inviteId",
  "reviewId",
  "requestId",
  "scopeId",
  "action",
  "operation",
  "errorCode",
  "grpcCode",
  "status",
  "httpStatus",
  "latencyMs",
  "durationMs",
  "count",
  "retryAfterSeconds",
  "emailSent",
  "dateCairo",
  "eventType",
  "eventId",
  "reason",
  "replayed",
]);

export type SafeLogContext = Record<string, string | number | boolean>;

export interface StructuredLogEntry {
  readonly severity: LogSeverity;
  readonly event: string;
  readonly component?: string;
  readonly message?: string;
  readonly context: SafeLogContext;
  readonly timestamp: string;
}

export type StructuredLogSink = (entry: StructuredLogEntry) => void;

export interface StructuredLogger {
  info(event: string, context?: Record<string, unknown>, message?: string): StructuredLogEntry;
  warn(event: string, context?: Record<string, unknown>, message?: string): StructuredLogEntry;
  error(event: string, context?: Record<string, unknown>, message?: string): StructuredLogEntry;
}

const EMAIL_SCRUB_REGEX = /[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/g;
const AUTH_SCHEME_SCRUB_REGEX = /\b(Bearer|Basic)\s+[A-Za-z0-9._~+/=-]+/gi;
const JWT_SCRUB_REGEX = /\beyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\b/g;
const QR_CODE_PATH_SCRUB_REGEX = /\/q\/[A-Za-z0-9]{4,12}\b/gi;

/**
 * Scrubs emails, Authorization tokens, JWTs, and QR Queue codes from free-text log messages (SC-10).
 */
export function scrubLogMessage(raw: string): string {
  return raw
    .replace(EMAIL_SCRUB_REGEX, "[REDACTED]")
    .replace(AUTH_SCHEME_SCRUB_REGEX, "$1 [REDACTED]")
    .replace(JWT_SCRUB_REGEX, "[REDACTED_TOKEN]")
    .replace(QR_CODE_PATH_SCRUB_REGEX, "/q/[REDACTED]");
}

/**
 * Restricts structured log context exclusively to safe opaque IDs, status/error codes,
 * latencies, and counts per SECURITY.md SC-10, omitting all PII, secrets, tokens, and codes.
 */
export function sanitizeLogContext(
  input: Record<string, unknown> | undefined,
): SafeLogContext {
  if (!input) {
    return {};
  }
  const sanitized: SafeLogContext = {};
  for (const [key, value] of Object.entries(input)) {
    if (!SAFE_LOG_CONTEXT_KEYS.has(key)) {
      continue;
    }
    if (typeof value === "string") {
      sanitized[key] = scrubLogMessage(value);
    } else if (
      (typeof value === "number" && Number.isFinite(value)) ||
      typeof value === "boolean"
    ) {
      sanitized[key] = value;
    }
  }
  return sanitized;
}

function defaultSink(entry: StructuredLogEntry): void {
  const line = JSON.stringify(entry);
  if (entry.severity === "ERROR") {
    console.error(line);
  } else if (entry.severity === "WARNING") {
    console.warn(line);
  } else {
    console.info(line);
  }
}

/**
 * Creates a Cloud Monitoring compatible structured logger enforcing SC-10 PII/secret redaction.
 */
export function createStructuredLogger(options?: {
  readonly component?: string;
  readonly sink?: StructuredLogSink;
  readonly now?: () => Date;
}): StructuredLogger {
  const sink = options?.sink ?? defaultSink;
  const now = options?.now ?? (() => new Date());

  function emit(
    severity: LogSeverity,
    event: string,
    context?: Record<string, unknown>,
    message?: string,
  ): StructuredLogEntry {
    const entry: StructuredLogEntry = {
      severity,
      event,
      ...(options?.component !== undefined ? { component: options.component } : {}),
      ...(message !== undefined ? { message: scrubLogMessage(message) } : {}),
      context: sanitizeLogContext(context),
      timestamp: now().toISOString(),
    };
    sink(entry);
    return entry;
  }

  return {
    info: (event, context, message) => emit("INFO", event, context, message),
    warn: (event, context, message) => emit("WARNING", event, context, message),
    error: (event, context, message) => emit("ERROR", event, context, message),
  };
}
