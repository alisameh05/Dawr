import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { describe, expect, it } from "vitest";
import { resolveTargetConfig } from "../../src/target";

const REPO_FIREBASERC = path.resolve(__dirname, "../../../../.firebaserc");

describe("Target and credential isolation guards", () => {
  it("resolves staging and prod project IDs from .firebaserc when emulator and static SA keys are absent", () => {
    const staging = resolveTargetConfig({
      target: "staging",
      firebasercPath: REPO_FIREBASERC,
      env: {},
    });
    expect(staging).toEqual({
      target: "staging",
      projectId: "dawr-staging",
      useEmulator: false,
    });

    const prod = resolveTargetConfig({
      target: "prod",
      firebasercPath: REPO_FIREBASERC,
      env: {},
    });
    expect(prod).toEqual({
      target: "prod",
      projectId: "dawr-prod",
      useEmulator: false,
    });
  });

  it("rejects mismatched explicit project overrides on staging or prod", () => {
    expect(() =>
      resolveTargetConfig({
        target: "staging",
        projectId: "dawr-prod",
        firebasercPath: REPO_FIREBASERC,
        env: {},
      }),
    ).toThrow(/mismatch|dawr-staging/i);
  });

  it("rejects live targets when FIRESTORE_EMULATOR_HOST is set", () => {
    expect(() =>
      resolveTargetConfig({
        target: "staging",
        firebasercPath: REPO_FIREBASERC,
        env: { FIRESTORE_EMULATOR_HOST: "127.0.0.1:8080" },
      }),
    ).toThrow(/emulator/i);
  });

  it("rejects static service-account JSON keys for live targets", () => {
    const dir = mkdtempSync(path.join(tmpdir(), "dawr-sa-test-"));
    try {
      const saPath = path.join(dir, "static-sa.json");
      writeFileSync(
        saPath,
        JSON.stringify({
          type: "service_account",
          project_id: "dawr-staging",
          private_key: "synthetic-not-a-real-key",
        }),
        "utf8",
      );

      expect(() =>
        resolveTargetConfig({
          target: "staging",
          firebasercPath: REPO_FIREBASERC,
          env: { GOOGLE_APPLICATION_CREDENTIALS: saPath },
        }),
      ).toThrow(/static service-account/i);
    } finally {
      rmSync(dir, { recursive: true, force: true });
    }
  });

  it("requires loopback FIRESTORE_EMULATOR_HOST, demo-* project, and no cloud credentials in emulator mode", () => {
    const ok = resolveTargetConfig({
      target: "emulator",
      projectId: "demo-dawr-backup",
      env: { FIRESTORE_EMULATOR_HOST: "127.0.0.1:8080" },
    });
    expect(ok).toEqual({
      target: "emulator",
      projectId: "demo-dawr-backup",
      useEmulator: true,
      emulatorHost: "127.0.0.1:8080",
    });

    expect(() =>
      resolveTargetConfig({
        target: "emulator",
        projectId: "demo-dawr-backup",
        env: {},
      }),
    ).toThrow(/FIRESTORE_EMULATOR_HOST/);

    expect(() =>
      resolveTargetConfig({
        target: "emulator",
        projectId: "demo-dawr-backup",
        env: { FIRESTORE_EMULATOR_HOST: "10.0.0.5:8080" },
      }),
    ).toThrow(/loopback/i);

    expect(() =>
      resolveTargetConfig({
        target: "emulator",
        projectId: "dawr-prod",
        env: { FIRESTORE_EMULATOR_HOST: "127.0.0.1:8080" },
      }),
    ).toThrow(/demo-/);

    expect(() =>
      resolveTargetConfig({
        target: "emulator",
        projectId: "demo-dawr-backup",
        env: {
          FIRESTORE_EMULATOR_HOST: "127.0.0.1:8080",
          GOOGLE_APPLICATION_CREDENTIALS: "/tmp/creds.json",
        },
      }),
    ).toThrow(/GOOGLE_APPLICATION_CREDENTIALS/);
  });
});
