import { DAWR_TIME_ZONE } from "./runtime";

const CAIRO_DATE_TIME_FORMATTER = new Intl.DateTimeFormat("en-CA", {
  timeZone: DAWR_TIME_ZONE,
  year: "numeric",
  month: "2-digit",
  day: "2-digit",
  hour: "2-digit",
  minute: "2-digit",
  second: "2-digit",
  hourCycle: "h23",
});

const CAIRO_DATE_PATTERN = /^(\d{4})-(\d{2})-(\d{2})$/;
const SIX_HOURS_MS = 6 * 60 * 60 * 1000;

export interface CairoDateTimeInfo {
  readonly dateCairo: string;
  readonly hourCairo: string;
  readonly staffReadableUntil: Date;
}

function assertValidDate(date: Date): void {
  if (!(date instanceof Date) || Number.isNaN(date.getTime())) {
    throw new RangeError("Expected a valid Date instance.");
  }
}

function extractCairoParts(date: Date): {
  readonly dateCairo: string;
  readonly hourCairo: string;
} {
  assertValidDate(date);
  const parts = CAIRO_DATE_TIME_FORMATTER.formatToParts(date);
  let year = "";
  let month = "";
  let day = "";
  let hour = "";

  for (const part of parts) {
    switch (part.type) {
      case "year":
        year = part.value;
        break;
      case "month":
        month = part.value;
        break;
      case "day":
        day = part.value;
        break;
      case "hour":
        hour = part.value;
        break;
      default:
        break;
    }
  }

  return {
    dateCairo: `${year}-${month}-${day}`,
    hourCairo: hour,
  };
}

function parseCairoCalendarDate(dateCairo: string): {
  readonly year: number;
  readonly month: number;
  readonly day: number;
} {
  const match = CAIRO_DATE_PATTERN.exec(dateCairo);
  if (!match) {
    throw new RangeError(`Invalid Cairo date string "${dateCairo}". Expected YYYY-MM-DD.`);
  }
  const year = Number(match[1]);
  const month = Number(match[2]);
  const day = Number(match[3]);
  const check = new Date(Date.UTC(year, month - 1, day));
  if (
    check.getUTCFullYear() !== year ||
    check.getUTCMonth() + 1 !== month ||
    check.getUTCDate() !== day
  ) {
    throw new RangeError(`Non-existent calendar date "${dateCairo}".`);
  }
  return { year, month, day };
}

/**
 * Formats an instant as a YYYY-MM-DD calendar date string in Africa/Cairo (AD-06).
 */
export function getCairoDateString(date: Date): string {
  return extractCairoParts(date).dateCairo;
}

/**
 * Formats an instant as a zero-padded "00"-"23" hour key in Africa/Cairo (AD-06).
 */
export function getCairoHourKey(date: Date): string {
  return extractCairoParts(date).hourCairo;
}

/**
 * Computes the exact UTC instant when the given Africa/Cairo calendar date ends
 * and the next Cairo calendar day begins (DST-aware, DR-18).
 */
export function getStaffReadableUntilForCairoDate(dateCairo: string): Date {
  const { year, month, day } = parseCairoCalendarDate(dateCairo);
  const nextUtcDayMs = Date.UTC(year, month - 1, day + 1);
  const nextUtcDayDate = new Date(nextUtcDayMs);
  const nextDateCairo = `${String(nextUtcDayDate.getUTCFullYear()).padStart(4, "0")}-${String(
    nextUtcDayDate.getUTCMonth() + 1,
  ).padStart(2, "0")}-${String(nextUtcDayDate.getUTCDate()).padStart(2, "0")}`;

  let lo = nextUtcDayMs - SIX_HOURS_MS;
  let hi = nextUtcDayMs + SIX_HOURS_MS;

  while (lo + 1 < hi) {
    const mid = Math.floor((lo + hi) / 2);
    const midDate = getCairoDateString(new Date(mid));
    if (midDate >= nextDateCairo) {
      hi = mid;
    } else {
      lo = mid;
    }
  }

  return new Date(hi);
}

/**
 * Computes the UTC instant of the next local midnight in Africa/Cairo strictly after `date` (DR-18).
 */
export function getNextCairoMidnight(date: Date): Date {
  const dateCairo = getCairoDateString(date);
  return getStaffReadableUntilForCairoDate(dateCairo);
}

/**
 * Returns Cairo date string, zero-padded Cairo hour key, and next local midnight timestamp.
 */
export function getCairoDateTimeInfo(date: Date): CairoDateTimeInfo {
  const { dateCairo, hourCairo } = extractCairoParts(date);
  return {
    dateCairo,
    hourCairo,
    staffReadableUntil: getStaffReadableUntilForCairoDate(dateCairo),
  };
}

/**
 * Formats a Date as an ISO 8601 UTC string (`YYYY-MM-DDTHH:mm:ssZ`) per API.md Conventions.
 */
export function toIsoUtcString(date: Date): string {
  assertValidDate(date);
  return date.toISOString().replace(/\.\d{3}Z$/, "Z");
}
