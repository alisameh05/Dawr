import { describe, expect, it } from "vitest";
import {
  getCairoDateString,
  getCairoDateTimeInfo,
  getCairoHourKey,
  getNextCairoMidnight,
  getStaffReadableUntilForCairoDate,
  toIsoUtcString,
} from "../../src/shared/cairo-time";

describe("AD-06 / DR-18 Africa/Cairo calendar date, hour, and DST-safe midnight", () => {
  it("computes Cairo date, zero-padded hour, and staffReadableUntil in standard time (UTC+2)", () => {
    // 2026-12-17T00:30:00Z is 02:30 Cairo
    const instant = new Date("2026-12-17T00:30:00Z");
    expect(getCairoDateString(instant)).toBe("2026-12-17");
    expect(getCairoHourKey(instant)).toBe("02");
    expect(getNextCairoMidnight(instant).toISOString()).toBe("2026-12-17T22:00:00.000Z");

    // 2026-12-17T21:59:59Z is 23:59:59 Cairo (still 2026-12-17)
    const lateSameDay = new Date("2026-12-17T21:59:59Z");
    expect(getCairoDateString(lateSameDay)).toBe("2026-12-17");
    expect(getCairoHourKey(lateSameDay)).toBe("23");
    expect(getNextCairoMidnight(lateSameDay).toISOString()).toBe(
      "2026-12-17T22:00:00.000Z",
    );

    // 2026-12-17T22:00:00Z is 00:00:00 Cairo on 2026-12-18
    const exactMidnight = new Date("2026-12-17T22:00:00Z");
    expect(getCairoDateString(exactMidnight)).toBe("2026-12-18");
    expect(getCairoHourKey(exactMidnight)).toBe("00");
    expect(getNextCairoMidnight(exactMidnight).toISOString()).toBe(
      "2026-12-18T22:00:00.000Z",
    );
  });

  it("handles spring-forward DST transition (2026-04-23 -> 2026-04-24, skipped 00:00)", () => {
    // 2026-04-23T21:59:59Z is 2026-04-23 23:59:59 EET (UTC+2)
    const beforeJump = new Date("2026-04-23T21:59:59Z");
    expect(getCairoDateTimeInfo(beforeJump)).toEqual({
      dateCairo: "2026-04-23",
      hourCairo: "23",
      staffReadableUntil: new Date("2026-04-23T22:00:00.000Z"),
    });

    // 2026-04-23T22:00:00Z jumps directly to 2026-04-24 01:00:00 EEST (UTC+3)
    const atJump = new Date("2026-04-23T22:00:00Z");
    expect(getCairoDateTimeInfo(atJump)).toEqual({
      dateCairo: "2026-04-24",
      hourCairo: "01",
      staffReadableUntil: new Date("2026-04-24T21:00:00.000Z"),
    });

    // The spring-forward day 2026-04-24 is 23 hours long and ends at 21:00Z
    expect(getStaffReadableUntilForCairoDate("2026-04-24").toISOString()).toBe(
      "2026-04-24T21:00:00.000Z",
    );
  });

  it("handles fall-back DST transition (2026-10-29 -> 2026-10-30, repeated 23:xx hour)", () => {
    // First 23:30 on 2026-10-29 (EEST, UTC+3)
    const firstPass = new Date("2026-10-29T20:30:00Z");
    expect(getCairoDateTimeInfo(firstPass)).toEqual({
      dateCairo: "2026-10-29",
      hourCairo: "23",
      staffReadableUntil: new Date("2026-10-29T22:00:00.000Z"),
    });

    // Second (repeated) 23:30 on 2026-10-29 (EET, UTC+2)
    const secondPass = new Date("2026-10-29T21:30:00Z");
    expect(getCairoDateTimeInfo(secondPass)).toEqual({
      dateCairo: "2026-10-29",
      hourCairo: "23",
      staffReadableUntil: new Date("2026-10-29T22:00:00.000Z"),
    });

    // 2026-10-29T22:00:00Z is 2026-10-30 00:00:00 EET (UTC+2)
    const nextDay = new Date("2026-10-29T22:00:00Z");
    expect(getCairoDateTimeInfo(nextDay)).toEqual({
      dateCairo: "2026-10-30",
      hourCairo: "00",
      staffReadableUntil: new Date("2026-10-30T22:00:00.000Z"),
    });

    expect(getStaffReadableUntilForCairoDate("2026-10-29").toISOString()).toBe(
      "2026-10-29T22:00:00.000Z",
    );
  });

  it("formats UTC instants as YYYY-MM-DDTHH:mm:ssZ without milliseconds", () => {
    expect(toIsoUtcString(new Date("2026-12-17T14:30:00.456Z"))).toBe(
      "2026-12-17T14:30:00Z",
    );
  });
});
