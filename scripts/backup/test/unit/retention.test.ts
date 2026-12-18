import { spawnSync } from "node:child_process";
import {
  existsSync,
  lstatSync,
  mkdirSync,
  mkdtempSync,
  rmSync,
  symlinkSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { describe, expect, it } from "vitest";
import {
  MAX_RETENTION_MS,
  buildArchiveFilename,
  enforceSnapshotRetention,
  exportEncryptedSnapshot,
  parseCliArgs,
  parseManagedArchiveFilename,
  runCliAsync,
} from "../../src";

const BACKUP_ROOT = path.resolve(__dirname, "../..");
const COMPILED_CLI = path.join(BACKUP_ROOT, "lib", "cli.js");
const REPO_ROOT = path.resolve(__dirname, "../../../..");
const TEST_PASSPHRASE = "test-retention-passphrase-24plus!";

function invokeCompiledCli(
  args: readonly string[],
  cwd: string,
): { status: number | null; stdout: string; stderr: string } {
  const result = spawnSync(process.execPath, [COMPILED_CLI, ...args], {
    cwd,
    encoding: "utf8",
    env: {
      PATH: process.env["PATH"] ?? "",
      SystemRoot: process.env["SystemRoot"] ?? "",
    },
  });
  return {
    status: result.status,
    stdout: result.stdout ?? "",
    stderr: result.stderr ?? "",
  };
}

function createDisposableArchive(
  dir: string,
  target: "staging" | "prod" | "emulator",
  capturedAt: Date,
  sequence = 0,
): string {
  const filename = buildArchiveFilename(target, capturedAt, sequence);
  const fullPath = path.join(dir, filename);
  writeFileSync(
    fullPath,
    JSON.stringify({
      version: 1,
      alg: "scrypt-aes-256-gcm",
      salt: "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=",
      iv: "BBBBBBBBBBBBBBBB",
      tag: "CCCCCCCCCCCCCCCCCCCCCC==",
      ciphertext: "DDDD",
    }),
    "utf8",
  );
  return fullPath;
}

describe("Managed snapshot retention and isolation", () => {
  it("keeps at most 3 managed snapshots for the selected environment and preserves other environments and unrelated files", () => {
    const workDir = mkdtempSync(path.join(tmpdir(), "dawr-retention-mixed-"));
    try {
      const now = new Date("2026-12-18T12:00:00.000Z");

      const stg1 = createDisposableArchive(
        workDir,
        "staging",
        new Date("2026-12-10T12:00:00.000Z"),
      );
      const stg2 = createDisposableArchive(
        workDir,
        "staging",
        new Date("2026-12-12T12:00:00.000Z"),
      );
      const stg3 = createDisposableArchive(
        workDir,
        "staging",
        new Date("2026-12-14T12:00:00.000Z"),
      );
      const stg4 = createDisposableArchive(
        workDir,
        "staging",
        new Date("2026-12-16T12:00:00.000Z"),
      );
      const stg5 = createDisposableArchive(
        workDir,
        "staging",
        new Date("2026-12-18T10:00:00.000Z"),
      );

      // Other environment's managed snapshots in the same disposable directory (including >3 and >30d).
      const prodOld = createDisposableArchive(
        workDir,
        "prod",
        new Date("2026-10-01T12:00:00.000Z"),
      );
      const prodRecent = createDisposableArchive(
        workDir,
        "prod",
        new Date("2026-12-17T12:00:00.000Z"),
      );

      // Unrelated files and subdirectories that must never be touched.
      const unrelatedNote = path.join(workDir, "operator-notes.txt");
      const customArchive = path.join(workDir, "manual-pre-migration.bak.enc");
      const nestedDir = path.join(workDir, "dawr-staging-20261101-000000-000-00Z.bak.enc");
      writeFileSync(unrelatedNote, "keep me", "utf8");
      writeFileSync(customArchive, "keep me too", "utf8");
      mkdirSync(nestedDir);

      const result = enforceSnapshotRetention({
        target: "staging",
        dir: workDir,
        now,
        checkoutRoots: [REPO_ROOT],
      });

      expect(result.deleted).toEqual([stg1, stg2]);
      expect(result.kept).toEqual([stg5, stg4, stg3]);

      expect(existsSync(stg1)).toBe(false);
      expect(existsSync(stg2)).toBe(false);
      expect(existsSync(stg3)).toBe(true);
      expect(existsSync(stg4)).toBe(true);
      expect(existsSync(stg5)).toBe(true);

      expect(existsSync(prodOld)).toBe(true);
      expect(existsSync(prodRecent)).toBe(true);
      expect(existsSync(unrelatedNote)).toBe(true);
      expect(existsSync(customArchive)).toBe(true);
      expect(existsSync(nestedDir)).toBe(true);
    } finally {
      rmSync(workDir, { recursive: true, force: true });
    }
  });

  it("enforces the 30-day boundary (just before kept, at and beyond deleted) using a controlled clock", () => {
    const baseDir = mkdtempSync(path.join(tmpdir(), "dawr-retention-clock-"));
    try {
      const stagingDir = path.join(baseDir, "staging");
      const prodDir = path.join(baseDir, "prod");
      mkdirSync(stagingDir);
      mkdirSync(prodDir);

      const now = new Date("2026-12-18T12:00:00.000Z");
      const justBefore30d = new Date(now.getTime() - MAX_RETENTION_MS + 1);
      const exact30d = new Date(now.getTime() - MAX_RETENTION_MS);
      const beyond30d = new Date(now.getTime() - MAX_RETENTION_MS - 1);

      const keepBefore = createDisposableArchive(stagingDir, "staging", justBefore30d);
      const expireAt = createDisposableArchive(stagingDir, "staging", exact30d);
      const expireBeyond = createDisposableArchive(stagingDir, "staging", beyond30d);

      // Even if <= 3 snapshots exist in prod, an expired prod snapshot stays untouched when targeting staging.
      const prodExpired = createDisposableArchive(prodDir, "prod", beyond30d);

      const result = enforceSnapshotRetention({
        target: "staging",
        outDir: baseDir,
        now,
        checkoutRoots: [REPO_ROOT],
      });

      expect(result.directory).toBe(stagingDir);
      expect(result.kept).toEqual([keepBefore]);
      expect(result.deleted).toEqual([expireBeyond, expireAt]);
      expect(existsSync(keepBefore)).toBe(true);
      expect(existsSync(expireAt)).toBe(false);
      expect(existsSync(expireBeyond)).toBe(false);
      expect(existsSync(prodExpired)).toBe(true);

      // Advancing the controlled clock by 1ms expires the previously kept snapshot even when no new snapshot is taken.
      const nextTick = new Date(now.getTime() + 1);
      const secondPass = enforceSnapshotRetention({
        target: "staging",
        outDir: baseDir,
        now: nextTick,
        checkoutRoots: [REPO_ROOT],
      });

      expect(secondPass.kept).toEqual([]);
      expect(secondPass.deleted).toEqual([keepBefore]);
      expect(existsSync(keepBefore)).toBe(false);
      expect(existsSync(prodExpired)).toBe(true);
    } finally {
      rmSync(baseDir, { recursive: true, force: true });
    }
  });

  it("refuses to inspect or rotate paths inside the Git checkout and handles missing directories safely", () => {
    const insideDir = path.join(REPO_ROOT, "scripts", "backup", "backups-should-not-exist");
    expect(() =>
      enforceSnapshotRetention({
        target: "staging",
        dir: insideDir,
        checkoutRoots: [REPO_ROOT],
      }),
    ).toThrow(/checkout|repository/i);

    const missingBase = path.join(tmpdir(), `dawr-nonexistent-${Date.now()}`);
    const result = enforceSnapshotRetention({
      target: "prod",
      outDir: missingBase,
      checkoutRoots: [REPO_ROOT],
    });
    expect(result.kept).toEqual([]);
    expect(result.deleted).toEqual([]);
    expect(existsSync(missingBase)).toBe(false);

    expect(() =>
      enforceSnapshotRetention({
        target: "prod",
        outDir: missingBase,
        now: new Date("invalid"),
        checkoutRoots: [REPO_ROOT],
      }),
    ).toThrow(/timestamp/i);
  });

  it("ignores malformed archive timestamps and symlinks", () => {
    const workDir = mkdtempSync(path.join(tmpdir(), "dawr-retention-symlinks-"));
    try {
      expect(parseManagedArchiveFilename("dawr-staging-20260230-000000-000-00Z.bak.enc")).toBeNull();
      expect(parseManagedArchiveFilename("dawr-staging-20261218-101530-123-00Z.bak.enc")?.target).toBe(
        "staging",
      );

      const bogusDateFile = path.join(
        workDir,
        "dawr-staging-20260230-000000-000-00Z.bak.enc",
      );
      writeFileSync(bogusDateFile, "not a managed snapshot", "utf8");

      const realTarget = path.join(workDir, "real-outside-target.txt");
      writeFileSync(realTarget, "preserve target", "utf8");
      const symlinkPath = path.join(
        workDir,
        "dawr-staging-20261001-000000-000-00Z.bak.enc",
      );
      let symlinkCreated = false;
      try {
        symlinkSync(realTarget, symlinkPath);
        symlinkCreated = lstatSync(symlinkPath).isSymbolicLink();
      } catch {
        // Windows without Developer Mode may forbid creating symlinks; skip symlink assertion if disallowed.
      }

      const result = enforceSnapshotRetention({
        target: "staging",
        dir: workDir,
        now: new Date("2026-12-18T12:00:00.000Z"),
        checkoutRoots: [REPO_ROOT],
      });

      expect(result.deleted).toEqual([]);
      expect(existsSync(bogusDateFile)).toBe(true);
      if (symlinkCreated) {
        expect(lstatSync(symlinkPath).isSymbolicLink()).toBe(true);
        expect(existsSync(realTarget)).toBe(true);
      }
    } finally {
      rmSync(workDir, { recursive: true, force: true });
    }
  });
});

describe("Rotate on capture during export", () => {
  it("rotates managed snapshots for the captured target automatically while preserving other targets and unrelated files", async () => {
    const baseDir = mkdtempSync(path.join(tmpdir(), "dawr-export-rotate-"));
    try {
      const emuDir = path.join(baseDir, "emulator");
      const prodDir = path.join(baseDir, "prod");
      mkdirSync(emuDir);
      mkdirSync(prodDir);

      const now = new Date("2026-12-18T12:00:00.000Z");
      // 1 expired (>30d) + 3 recent snapshots already present before capture.
      const expired = createDisposableArchive(
        emuDir,
        "emulator",
        new Date(now.getTime() - MAX_RETENTION_MS - 1000),
      );
      const oldestRecent = createDisposableArchive(
        emuDir,
        "emulator",
        new Date("2026-12-10T12:00:00.000Z"),
      );
      const middleRecent = createDisposableArchive(
        emuDir,
        "emulator",
        new Date("2026-12-14T12:00:00.000Z"),
      );
      const latestRecent = createDisposableArchive(
        emuDir,
        "emulator",
        new Date("2026-12-16T12:00:00.000Z"),
      );

      // Unrelated file & another environment's old archive must survive.
      const unrelated = path.join(emuDir, "readme.txt");
      writeFileSync(unrelated, "unrelated", "utf8");
      const prodExpired = createDisposableArchive(
        prodDir,
        "prod",
        new Date(now.getTime() - MAX_RETENTION_MS - 1000),
      );

      const fakeFirestore = {
        collection() {
          return { get: async () => ({ docs: [] }) };
        },
      };

      const summary = await exportEncryptedSnapshot({
        target: "emulator",
        projectId: "demo-dawr-backup",
        outDir: baseDir,
        now,
        checkoutRoots: [REPO_ROOT],
        env: {
          FIRESTORE_EMULATOR_HOST: "127.0.0.1:8080",
        },
        readPassphrase: async () => TEST_PASSPHRASE,
        firestore: fakeFirestore as never,
      });

      expect(existsSync(summary.archivePath)).toBe(true);
      expect(existsSync(expired)).toBe(false);
      expect(existsSync(oldestRecent)).toBe(false);
      expect(existsSync(middleRecent)).toBe(true);
      expect(existsSync(latestRecent)).toBe(true);
      expect(summary.retention.kept).toEqual([
        summary.archivePath,
        latestRecent,
        middleRecent,
      ]);
      expect(summary.retention.deleted).toEqual([expired, oldestRecent]);
      expect(existsSync(unrelated)).toBe(true);
      expect(existsSync(prodExpired)).toBe(true);

      // Explicit --out writes only that file without sweeping existing managed archives in the same dir.
      const explicitOutFile = path.join(emuDir, "manual-pre-drill.bak.enc");
      const explicitSummary = await exportEncryptedSnapshot({
        target: "emulator",
        projectId: "demo-dawr-backup",
        outFile: explicitOutFile,
        now,
        checkoutRoots: [REPO_ROOT],
        env: {
          FIRESTORE_EMULATOR_HOST: "127.0.0.1:8080",
        },
        readPassphrase: async () => TEST_PASSPHRASE,
        firestore: fakeFirestore as never,
      });
      expect(explicitSummary.archivePath).toBe(explicitOutFile);
      expect(explicitSummary.retention.deleted).toEqual([]);
      expect(existsSync(explicitOutFile)).toBe(true);
      expect(existsSync(middleRecent)).toBe(true);
      expect(existsSync(latestRecent)).toBe(true);
    } finally {
      rmSync(baseDir, { recursive: true, force: true });
    }
  });
});

describe("CLI rotate subcommand (standalone expiry)", () => {
  it("parses valid rotate arguments and rejects invalid or forbidden flags", () => {
    expect(
      parseCliArgs(["rotate", "--target", "staging", "--out-dir", "/tmp/dawr-backups"]),
    ).toEqual({
      kind: "rotate",
      target: "staging",
      outDir: "/tmp/dawr-backups",
    });

    expect(
      parseCliArgs(["rotate", "--target=prod", "--dir=/tmp/mixed"]),
    ).toEqual({
      kind: "rotate",
      target: "prod",
      dir: "/tmp/mixed",
    });

    expect(parseCliArgs(["rotate"]).kind).toBe("error");
    expect(
      parseCliArgs(["rotate", "--target", "staging", "--out-dir", "/a", "--dir", "/b"])
        .kind,
    ).toBe("error");
    expect(
      parseCliArgs(["rotate", "--target", "prod", "--passphrase", "secret-leak"]).kind,
    ).toBe("error");
    expect(
      parseCliArgs(["rotate", "--target", "prod", "--service-account", "./sa.json"])
        .kind,
    ).toBe("error");
  });

  it("runs standalone expiry via runCliAsync with a controlled clock and without credentials or passphrase", async () => {
    const workDir = mkdtempSync(path.join(tmpdir(), "dawr-cli-rotate-"));
    try {
      const now = new Date("2026-12-18T12:00:00.000Z");
      const expired = createDisposableArchive(
        workDir,
        "staging",
        new Date(now.getTime() - MAX_RETENTION_MS),
      );
      const kept = createDisposableArchive(
        workDir,
        "staging",
        new Date(now.getTime() - MAX_RETENTION_MS + 1),
      );
      const prodExpired = createDisposableArchive(
        workDir,
        "prod",
        new Date(now.getTime() - MAX_RETENTION_MS - 1000),
      );

      let stdout = "";
      let stderr = "";
      const code = await runCliAsync(
        ["rotate", "--target", "staging", "--dir", workDir],
        {
          writeOut: (text) => {
            stdout += text;
          },
          writeErr: (text) => {
            stderr += text;
          },
          now: () => now,
          env: {},
        },
      );

      expect(code).toBe(0);
      expect(stderr).toBe("");
      expect(stdout).toContain("Rotated 1");
      expect(stdout).toContain("1 kept");
      expect(existsSync(expired)).toBe(false);
      expect(existsSync(kept)).toBe(true);
      expect(existsSync(prodExpired)).toBe(true);
    } finally {
      rmSync(workDir, { recursive: true, force: true });
    }
  });

  it("executes compiled CLI rotate subcommand cleanly and refuses paths inside checkout", () => {
    const workDir = mkdtempSync(path.join(tmpdir(), "dawr-compiled-rotate-"));
    try {
      const expired = createDisposableArchive(
        workDir,
        "prod",
        new Date("2020-01-01T00:00:00.000Z"),
      );
      const stagingOld = createDisposableArchive(
        workDir,
        "staging",
        new Date("2020-01-01T00:00:00.000Z"),
      );

      const okRes = invokeCompiledCli(
        ["rotate", "--target", "prod", "--dir", workDir],
        workDir,
      );
      expect(okRes.status).toBe(0);
      expect(okRes.stderr).toBe("");
      expect(okRes.stdout).toContain("Rotated 1");
      expect(existsSync(expired)).toBe(false);
      expect(existsSync(stagingOld)).toBe(true);

      const insideCheckout = path.join(BACKUP_ROOT, "bad-backups");
      const badRes = invokeCompiledCli(
        ["rotate", "--target", "prod", "--dir", insideCheckout],
        BACKUP_ROOT,
      );
      expect(badRes.status).not.toBe(0);
      expect(badRes.stderr).toMatch(/checkout|repository/i);
    } finally {
      rmSync(workDir, { recursive: true, force: true });
    }
  });
});
