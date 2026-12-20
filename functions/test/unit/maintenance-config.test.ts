import { describe, expect, it } from "vitest";
import {
  MAINTENANCE_BATCH_LIMIT,
  MAINTENANCE_SCHEDULE,
  MAINTENANCE_WORKER_OPTIONS,
  RATE_LIMIT_RETENTION_MS,
  RETENTION_30_DAYS_MS,
  RETENTION_365_DAYS_MS,
  STUCK_SERVING_THRESHOLD_MS,
  hourlyMaintenanceSweep,
} from "../../src/scheduled";

describe("EV-02 hourlyMaintenanceSweep configuration (SC-07, AD-03, TR-05, TR-11, TR-20)", () => {
  it("configures exactly one hourly Africa/Cairo job in europe-west3 as dawr-worker-sa with max 1 instance", () => {
    expect(MAINTENANCE_SCHEDULE).toBe("0 * * * *");
    expect(STUCK_SERVING_THRESHOLD_MS).toBe(4 * 60 * 60 * 1000);
    expect(MAINTENANCE_BATCH_LIMIT).toBe(400);
    expect(RETENTION_30_DAYS_MS).toBe(30 * 24 * 60 * 60 * 1000);
    expect(RETENTION_365_DAYS_MS).toBe(365 * 24 * 60 * 60 * 1000);
    expect(RATE_LIMIT_RETENTION_MS).toBe(24 * 60 * 60 * 1000);

    expect(MAINTENANCE_WORKER_OPTIONS).toMatchObject({
      schedule: "0 * * * *",
      timeZone: "Africa/Cairo",
      region: "europe-west3",
      serviceAccount: "dawr-worker-sa@",
      maxInstances: 1,
      invoker: "private",
    });

    const endpoint = (hourlyMaintenanceSweep as unknown as {
      __endpoint: {
        platform?: string;
        region?: string[];
        serviceAccountEmail?: string;
        maxInstances?: number;
        scheduleTrigger?: {
          schedule?: string;
          timeZone?: string;
        };
      };
    }).__endpoint;

    expect(endpoint.platform).toBe("gcfv2");
    expect(endpoint.region).toEqual(["europe-west3"]);
    expect(endpoint.serviceAccountEmail).toBe("dawr-worker-sa@");
    expect(endpoint.maxInstances).toBe(1);
    expect(endpoint.scheduleTrigger?.schedule).toBe("0 * * * *");
    expect(endpoint.scheduleTrigger?.timeZone).toBe("Africa/Cairo");
  });

  it("exports strictly one scheduled function from the backend entrypoint (AD-03, TR-20)", async () => {
    const entry = await import("../../src");
    const scheduledExports = Object.entries(entry).filter(([, value]) => {
      if (typeof value !== "function") {
        return false;
      }
      const endpoint = (value as unknown as { __endpoint?: Record<string, unknown> }).__endpoint;
      return endpoint !== undefined && "scheduleTrigger" in endpoint;
    });

    expect(scheduledExports.map(([name]) => name)).toEqual(["hourlyMaintenanceSweep"]);
  });
});
