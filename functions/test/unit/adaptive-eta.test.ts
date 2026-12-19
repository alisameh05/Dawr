import { describe, expect, it } from "vitest";
import {
  calculateAdaptiveEta,
  recalculateEffectiveAvgServiceMinutes,
  updateRollingServiceWindow,
} from "../../src/shared/adaptive-eta";

describe("R-16 / DR-15 Adaptive ETA rolling window and calculation", () => {
  it("uses defaultServiceMinutes while fewer than 3 valid samples exist", () => {
    const first = updateRollingServiceWindow({
      currentWindow: [],
      defaultServiceMinutes: 5,
      ticketStatus: "completed",
      serviceDurationSeconds: 120,
    });
    expect(first).toEqual({
      accepted: true,
      rollingValidServiceSeconds: [120],
      effectiveAvgServiceMinutes: 5,
    });

    const second = updateRollingServiceWindow({
      currentWindow: first.rollingValidServiceSeconds,
      defaultServiceMinutes: 5,
      ticketStatus: "completed",
      serviceDurationSeconds: 180,
    });
    expect(second).toEqual({
      accepted: true,
      rollingValidServiceSeconds: [120, 180],
      effectiveAvgServiceMinutes: 5,
    });

    // At 3rd valid sample, transitions from cold start to arithmetic mean in minutes.
    const third = updateRollingServiceWindow({
      currentWindow: second.rollingValidServiceSeconds,
      defaultServiceMinutes: 5,
      ticketStatus: "completed",
      serviceDurationSeconds: 600,
    });
    expect(third).toEqual({
      accepted: true,
      rollingValidServiceSeconds: [120, 180, 600],
      effectiveAvgServiceMinutes: 5, // (120 + 180 + 600) / 3 = 300s = 5 min
    });
  });

  it("computes float mean once >= 3 samples exist and adapts across sessions", () => {
    const res = updateRollingServiceWindow({
      currentWindow: [300, 360],
      defaultServiceMinutes: 5,
      ticketStatus: "completed",
      serviceDurationSeconds: 330,
    });
    expect(res).toEqual({
      accepted: true,
      rollingValidServiceSeconds: [300, 360, 330],
      effectiveAvgServiceMinutes: 5.5,
    });

    // Recomputing after defaultServiceMinutes config change keeps learned mean when >= 3.
    expect(recalculateEffectiveAvgServiceMinutes([300, 360, 330], 10)).toBe(5.5);
    // Uses updated default when < 3 samples exist.
    expect(recalculateEffectiveAvgServiceMinutes([300, 360], 10)).toBe(10);
  });

  it("excludes completed_auto_closed visits regardless of duration", () => {
    const res = updateRollingServiceWindow({
      currentWindow: [300, 300, 300],
      defaultServiceMinutes: 5,
      ticketStatus: "completed_auto_closed",
      serviceDurationSeconds: 300,
    });
    expect(res).toEqual({
      accepted: false,
      rollingValidServiceSeconds: [300, 300, 300],
      effectiveAvgServiceMinutes: 5,
    });
  });

  it("accepts inclusive boundaries 15s and 7200s and excludes durations outside 15-7200s", () => {
    const minAccepted = updateRollingServiceWindow({
      currentWindow: [],
      defaultServiceMinutes: 5,
      ticketStatus: "completed",
      serviceDurationSeconds: 15,
    });
    expect(minAccepted.accepted).toBe(true);
    expect(minAccepted.rollingValidServiceSeconds).toEqual([15]);

    const maxAccepted = updateRollingServiceWindow({
      currentWindow: [15],
      defaultServiceMinutes: 5,
      ticketStatus: "completed",
      serviceDurationSeconds: 7200,
    });
    expect(maxAccepted.accepted).toBe(true);
    expect(maxAccepted.rollingValidServiceSeconds).toEqual([15, 7200]);

    const tooShort = updateRollingServiceWindow({
      currentWindow: [300, 300, 300],
      defaultServiceMinutes: 5,
      ticketStatus: "completed",
      serviceDurationSeconds: 14,
    });
    expect(tooShort.accepted).toBe(false);

    const tooLong = updateRollingServiceWindow({
      currentWindow: [3000, 3000, 3000],
      defaultServiceMinutes: 5,
      ticketStatus: "completed",
      serviceDurationSeconds: 7201,
    });
    expect(tooLong.accepted).toBe(false);
  });

  it("applies > 3x rolling average outlier filter only once adapted (>= 3 samples)", () => {
    // Before 3 samples, a 1200s sample is accepted even if > 3x the prior 60s sample.
    const preAdapted = updateRollingServiceWindow({
      currentWindow: [60, 60],
      defaultServiceMinutes: 5,
      ticketStatus: "completed",
      serviceDurationSeconds: 1200,
    });
    expect(preAdapted.accepted).toBe(true);
    expect(preAdapted.rollingValidServiceSeconds).toEqual([60, 60, 1200]);

    // Once adapted with mean 100s (sum 301 / 3 -> 3x mean = 301s), 301s is accepted, 302s is excluded.
    const boundaryAccepted = updateRollingServiceWindow({
      currentWindow: [100, 100, 101],
      defaultServiceMinutes: 5,
      ticketStatus: "completed",
      serviceDurationSeconds: 301,
    });
    expect(boundaryAccepted.accepted).toBe(true);

    const outlierRejected = updateRollingServiceWindow({
      currentWindow: [100, 100, 101],
      defaultServiceMinutes: 5,
      ticketStatus: "completed",
      serviceDurationSeconds: 302,
    });
    expect(outlierRejected.accepted).toBe(false);
    expect(outlierRejected.rollingValidServiceSeconds).toEqual([100, 100, 101]);
  });

  it("retains only the latest 20 valid samples", () => {
    const initial20 = Array.from({ length: 20 }, (_, i) => (i + 1) * 60); // 60..1200
    const res = updateRollingServiceWindow({
      currentWindow: initial20,
      defaultServiceMinutes: 5,
      ticketStatus: "completed",
      serviceDurationSeconds: 600,
    });
    expect(res.accepted).toBe(true);
    expect(res.rollingValidServiceSeconds).toHaveLength(20);
    expect(res.rollingValidServiceSeconds[0]).toBe(120);
    expect(res.rollingValidServiceSeconds[19]).toBe(600);
  });

  it("computes peopleAhead counting Called/Serving ahead, rounds up once, handles Next up and 1-min minimum", () => {
    // Next up when K=0 (waitingAhead=0 and no active ticket)
    expect(
      calculateAdaptiveEta({
        ticketStatus: "waiting",
        waitingAhead: 0,
        hasActiveTicket: false,
        effectiveAvgServiceMinutes: 5,
      }),
    ).toEqual({
      peopleAhead: 0,
      isNextUp: true,
      etaMinutes: null,
    });

    // Next up when ticket is Called
    expect(
      calculateAdaptiveEta({
        ticketStatus: "called",
        waitingAhead: 0,
        hasActiveTicket: true,
        effectiveAvgServiceMinutes: 5,
      }),
    ).toEqual({
      peopleAhead: 0,
      isNextUp: true,
      etaMinutes: null,
    });

    // Counts Called/Serving ahead: waitingAhead=0, hasActiveTicket=true => K=1
    expect(
      calculateAdaptiveEta({
        ticketStatus: "waiting",
        waitingAhead: 0,
        hasActiveTicket: true,
        effectiveAvgServiceMinutes: 5,
      }),
    ).toEqual({
      peopleAhead: 1,
      isNextUp: false,
      etaMinutes: 5,
    });

    // Rounds up ONCE: K=2 * 5.2 = 10.4 -> 11 (not 2 * ceil(5.2) = 12)
    expect(
      calculateAdaptiveEta({
        ticketStatus: "waiting",
        waitingAhead: 1,
        hasActiveTicket: true,
        effectiveAvgServiceMinutes: 5.2,
      }),
    ).toEqual({
      peopleAhead: 2,
      isNextUp: false,
      etaMinutes: 11,
    });

    // Rounds up ONCE: K=2 * 0.25 = 0.5 -> 1 min minimum (not 2 * 1 = 2)
    expect(
      calculateAdaptiveEta({
        ticketStatus: "waiting",
        waitingAhead: 2,
        hasActiveTicket: false,
        effectiveAvgServiceMinutes: 0.25,
      }),
    ).toEqual({
      peopleAhead: 2,
      isNextUp: false,
      etaMinutes: 1,
    });

    // Enforces 1-minute minimum when K >= 1
    expect(
      calculateAdaptiveEta({
        ticketStatus: "waiting",
        waitingAhead: 1,
        hasActiveTicket: false,
        effectiveAvgServiceMinutes: 0.25,
      }),
    ).toEqual({
      peopleAhead: 1,
      isNextUp: false,
      etaMinutes: 1,
    });

    // Returns null ETA for serving and terminal statuses
    expect(
      calculateAdaptiveEta({
        ticketStatus: "serving",
        waitingAhead: 3,
        hasActiveTicket: true,
        effectiveAvgServiceMinutes: 5,
      }),
    ).toEqual({
      peopleAhead: 0,
      isNextUp: false,
      etaMinutes: null,
    });
  });
});
