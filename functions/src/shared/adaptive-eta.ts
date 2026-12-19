import type { TicketStatus } from "./domain-types";

export const ETA_ROLLING_WINDOW_SIZE = 20;
export const ETA_MIN_ADAPTED_SAMPLES = 3;
export const ETA_MIN_VALID_SERVICE_SECONDS = 15;
export const ETA_MAX_VALID_SERVICE_SECONDS = 7200;
export const ETA_OUTLIER_MULTIPLIER = 3;

export interface UpdateRollingServiceWindowInput {
  readonly currentWindow: readonly number[];
  readonly defaultServiceMinutes: number;
  readonly ticketStatus: TicketStatus;
  readonly serviceDurationSeconds: number | null;
}

export interface UpdateRollingServiceWindowResult {
  readonly accepted: boolean;
  readonly rollingValidServiceSeconds: number[];
  readonly effectiveAvgServiceMinutes: number;
}

export interface CalculateAdaptiveEtaInput {
  readonly ticketStatus: TicketStatus;
  readonly waitingAhead: number;
  readonly hasActiveTicket: boolean;
  readonly effectiveAvgServiceMinutes: number;
}

export interface AdaptiveEtaResult {
  readonly peopleAhead: number;
  readonly isNextUp: boolean;
  readonly etaMinutes: number | null;
}

function sumSamples(samples: readonly number[]): number {
  let total = 0;
  for (const value of samples) {
    total += value;
  }
  return total;
}

/**
 * Checks R-16 / DR-15 validity for a manually completed Ticket's service duration.
 */
export function isValidAdaptiveEtaSample(
  durationSeconds: number,
  currentWindow: readonly number[],
): boolean {
  if (!Number.isFinite(durationSeconds) || !Number.isInteger(durationSeconds)) {
    return false;
  }
  if (
    durationSeconds < ETA_MIN_VALID_SERVICE_SECONDS ||
    durationSeconds > ETA_MAX_VALID_SERVICE_SECONDS
  ) {
    return false;
  }
  // Apply the 3x rolling-average outlier filter only once the Queue has adapted (>= 3 samples).
  if (currentWindow.length >= ETA_MIN_ADAPTED_SAMPLES) {
    const windowSum = sumSamples(currentWindow);
    if (durationSeconds * currentWindow.length > ETA_OUTLIER_MULTIPLIER * windowSum) {
      return false;
    }
  }
  return true;
}

/**
 * Computes effectiveAvgServiceMinutes from a rolling sample window and cold-start default.
 */
export function recalculateEffectiveAvgServiceMinutes(
  rollingValidServiceSeconds: readonly number[],
  defaultServiceMinutes: number,
): number {
  if (rollingValidServiceSeconds.length < ETA_MIN_ADAPTED_SAMPLES) {
    return defaultServiceMinutes;
  }
  const meanSeconds =
    sumSamples(rollingValidServiceSeconds) / rollingValidServiceSeconds.length;
  return meanSeconds / 60;
}

/**
 * Updates the Queue's rolling 20-sample Adaptive ETA window on Ticket finalization (R-16, DR-15).
 */
export function updateRollingServiceWindow(
  input: UpdateRollingServiceWindowInput,
): UpdateRollingServiceWindowResult {
  const baseWindow = input.currentWindow.slice(-ETA_ROLLING_WINDOW_SIZE);

  if (
    input.ticketStatus !== "completed" ||
    input.serviceDurationSeconds === null ||
    !isValidAdaptiveEtaSample(input.serviceDurationSeconds, baseWindow)
  ) {
    return {
      accepted: false,
      rollingValidServiceSeconds: baseWindow,
      effectiveAvgServiceMinutes: recalculateEffectiveAvgServiceMinutes(
        baseWindow,
        input.defaultServiceMinutes,
      ),
    };
  }

  const nextWindow = [...baseWindow, input.serviceDurationSeconds].slice(
    -ETA_ROLLING_WINDOW_SIZE,
  );

  return {
    accepted: true,
    rollingValidServiceSeconds: nextWindow,
    effectiveAvgServiceMinutes: recalculateEffectiveAvgServiceMinutes(
      nextWindow,
      input.defaultServiceMinutes,
    ),
  };
}

/**
 * Computes deterministic Adaptive ETA for a Ticket (R-16).
 * Returns "Next up" when K = 0 or Called, positive rounded-up minutes (>= 1) when Waiting,
 * and null ETA with isNextUp = false for Serving or terminal statuses.
 */
export function calculateAdaptiveEta(
  input: CalculateAdaptiveEtaInput,
): AdaptiveEtaResult {
  if (input.ticketStatus === "called") {
    return {
      peopleAhead: 0,
      isNextUp: true,
      etaMinutes: null,
    };
  }

  if (input.ticketStatus !== "waiting") {
    return {
      peopleAhead: 0,
      isNextUp: false,
      etaMinutes: null,
    };
  }

  const sanitizedWaitingAhead = Math.max(0, Math.floor(input.waitingAhead));
  const peopleAhead = sanitizedWaitingAhead + (input.hasActiveTicket ? 1 : 0);

  if (peopleAhead === 0) {
    return {
      peopleAhead: 0,
      isNextUp: true,
      etaMinutes: null,
    };
  }

  const etaMinutes = Math.max(
    1,
    Math.ceil(peopleAhead * input.effectiveAvgServiceMinutes),
  );

  return {
    peopleAhead,
    isNextUp: false,
    etaMinutes,
  };
}
