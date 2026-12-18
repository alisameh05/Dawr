import { describe, expect, it } from "vitest";
import { assertIsolatedEmulatorEnv } from "../emulator/guard";

function makeValidEnv(
  overrides: Record<string, string | undefined> = {},
): NodeJS.ProcessEnv {
  return {
    FIREBASE_AUTH_EMULATOR_HOST: "127.0.0.1:9099",
    FIRESTORE_EMULATOR_HOST: "127.0.0.1:8080",
    FIREBASE_EMULATOR_HUB: "127.0.0.1:4400",
    GCLOUD_PROJECT: "demo-dawr",
    ...overrides,
  };
}

describe("assertIsolatedEmulatorEnv", () => {
  it("accepts loopback emulator endpoints and an isolated demo-* project", () => {
    expect(assertIsolatedEmulatorEnv(makeValidEnv())).toEqual({
      projectId: "demo-dawr",
      auth: { raw: "127.0.0.1:9099", host: "127.0.0.1", port: 9099 },
      firestore: { raw: "127.0.0.1:8080", host: "127.0.0.1", port: 8080 },
      functions: { raw: "127.0.0.1:5001", host: "127.0.0.1", port: 5001 },
    });
  });

  it("fails safely when FIREBASE_AUTH_EMULATOR_HOST is missing", () => {
    expect(() =>
      assertIsolatedEmulatorEnv(
        makeValidEnv({ FIREBASE_AUTH_EMULATOR_HOST: undefined }),
      ),
    ).toThrow(/FIREBASE_AUTH_EMULATOR_HOST/);
  });

  it("fails safely when FIRESTORE_EMULATOR_HOST is missing", () => {
    expect(() =>
      assertIsolatedEmulatorEnv(
        makeValidEnv({ FIRESTORE_EMULATOR_HOST: undefined }),
      ),
    ).toThrow(/FIRESTORE_EMULATOR_HOST/);
  });

  it("fails safely when both FIREBASE_EMULATOR_HUB and FUNCTIONS_EMULATOR_HOST are missing", () => {
    expect(() =>
      assertIsolatedEmulatorEnv(
        makeValidEnv({
          FIREBASE_EMULATOR_HUB: undefined,
          FUNCTIONS_EMULATOR_HOST: undefined,
        }),
      ),
    ).toThrow(/FUNCTIONS_EMULATOR_HOST/);
  });

  it("fails safely when an emulator host is not loopback", () => {
    expect(() =>
      assertIsolatedEmulatorEnv(
        makeValidEnv({ FIRESTORE_EMULATOR_HOST: "firestore.googleapis.com:443" }),
      ),
    ).toThrow(/loopback/i);
  });

  it.each(["dawr-staging", "dawr-prod", "my-live-project"])(
    "refuses live or non-demo project %s",
    (projectId) => {
      expect(() =>
        assertIsolatedEmulatorEnv(makeValidEnv({ GCLOUD_PROJECT: projectId })),
      ).toThrow(/non-demo project/i);
    },
  );

  it("fails safely when no project ID is configured", () => {
    expect(() =>
      assertIsolatedEmulatorEnv(
        makeValidEnv({
          GCLOUD_PROJECT: undefined,
          GOOGLE_CLOUD_PROJECT: undefined,
          DAWR_PROJECT_ID: undefined,
          FIREBASE_CONFIG: undefined,
        }),
      ),
    ).toThrow(/Missing local demo project ID/);
  });
});
