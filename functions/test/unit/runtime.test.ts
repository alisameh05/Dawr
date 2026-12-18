import { describe, expect, it } from "vitest";
import {
  buildScaffoldStatus,
  DAWR_REGION,
  DAWR_TIME_ZONE,
} from "../../src/shared";

describe("shared runtime configuration", () => {
  it("aligns backend defaults with europe-west3 and Africa/Cairo", () => {
    expect(DAWR_REGION).toBe("europe-west3");
    expect(DAWR_TIME_ZONE).toBe("Africa/Cairo");
  });

  it("builds unprivileged status for an authenticated demo caller", () => {
    expect(buildScaffoldStatus("demo-dawr", "user-123")).toEqual({
      ok: true,
      region: "europe-west3",
      timeZone: "Africa/Cairo",
      projectId: "demo-dawr",
      authenticated: true,
      uid: "user-123",
    });
  });

  it("normalizes missing or blank project IDs and unauthenticated callers", () => {
    expect(buildScaffoldStatus("   ", null)).toEqual({
      ok: true,
      region: "europe-west3",
      timeZone: "Africa/Cairo",
      projectId: null,
      authenticated: false,
      uid: null,
    });
  });
});
