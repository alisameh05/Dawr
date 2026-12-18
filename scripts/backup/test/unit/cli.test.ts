import { spawnSync } from "node:child_process";
import { mkdtempSync, readdirSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { describe, expect, it } from "vitest";
import { CLI_VERSION, formatHelpText, parseCliArgs, runCli } from "../../src";

const BACKUP_ROOT = path.resolve(__dirname, "../..");
const COMPILED_CLI = path.join(BACKUP_ROOT, "lib", "cli.js");
const TSC_BIN = path.join(BACKUP_ROOT, "node_modules", "typescript", "bin", "tsc");

function invokeCompiledCli(args: string[], cwd: string): {
  status: number | null;
  stdout: string;
  stderr: string;
} {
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

describe("Backup CLI argument parser and pure runner", () => {
  it("parses help and version flags", () => {
    expect(parseCliArgs(["--help"])).toEqual({ kind: "help" });
    expect(parseCliArgs(["-h"])).toEqual({ kind: "help" });
    expect(parseCliArgs(["help"])).toEqual({ kind: "help" });
    expect(parseCliArgs(["--version"])).toEqual({ kind: "version" });
    expect(parseCliArgs(["-v"])).toEqual({ kind: "version" });
  });

  it("rejects empty or unsupported arguments with actionable guidance", () => {
    const emptyRes = parseCliArgs([]);
    expect(emptyRes.kind).toBe("error");
    if (emptyRes.kind === "error") {
      expect(emptyRes.message).toContain("--help");
    }

    const badFlag = parseCliArgs(["--unsupported"]);
    expect(badFlag.kind).toBe("error");
    if (badFlag.kind === "error") {
      expect(badFlag.message).toContain("--unsupported");
      expect(badFlag.message).toContain("--help");
    }

    const unimplementedCmd = parseCliArgs(["export"]);
    expect(unimplementedCmd.kind).toBe("error");
    if (unimplementedCmd.kind === "error") {
      expect(unimplementedCmd.message).toContain("export");
      expect(unimplementedCmd.message).toContain("--help");
    }
  });

  it("writes usage text to stdout and exits 0 on help", () => {
    let stdout = "";
    let stderr = "";
    const code = runCli(["--help"], {
      writeOut: (text) => {
        stdout += text;
      },
      writeErr: (text) => {
        stderr += text;
      },
    });

    expect(code).toBe(0);
    expect(stderr).toBe("");
    expect(stdout).toContain(formatHelpText());
    expect(stdout).toContain("dawr-backup");
    expect(stdout).toContain("--help");
  });

  it("writes version to stdout and exits 0 on --version", () => {
    let stdout = "";
    let stderr = "";
    const code = runCli(["--version"], {
      writeOut: (text) => {
        stdout += text;
      },
      writeErr: (text) => {
        stderr += text;
      },
    });

    expect(code).toBe(0);
    expect(stderr).toBe("");
    expect(stdout.trim()).toBe(`dawr-backup v${CLI_VERSION}`);
  });
});

describe("Compiled Backup CLI invocation (harmless mode)", () => {
  it("exits 0 with usage text on --help without creating archives or requesting credentials", () => {
    const workDir = mkdtempSync(path.join(tmpdir(), "dawr-backup-cli-help-"));
    try {
      const res = invokeCompiledCli(["--help"], workDir);
      expect(res.status).toBe(0);
      expect(res.stderr).toBe("");
      expect(res.stdout).toContain("Usage:");
      expect(res.stdout).toContain("dawr-backup");
      expect(readdirSync(workDir)).toEqual([]);
    } finally {
      rmSync(workDir, { recursive: true, force: true });
    }
  });

  it("exits non-zero with actionable feedback on unsupported arguments without side effects", () => {
    const workDir = mkdtempSync(path.join(tmpdir(), "dawr-backup-cli-err-"));
    try {
      const res = invokeCompiledCli(["--bogus-option"], workDir);
      expect(res.status).not.toBe(0);
      expect(res.stdout).toBe("");
      expect(res.stderr).toContain("--bogus-option");
      expect(res.stderr).toContain("--help");
      expect(readdirSync(workDir)).toEqual([]);
    } finally {
      rmSync(workDir, { recursive: true, force: true });
    }
  });

  it("fails strict TypeScript compilation on a deliberate type error", () => {
    const result = spawnSync(
      process.execPath,
      [TSC_BIN, "-p", "test/fixtures/tsconfig.type-error.json", "--noEmit"],
      {
        cwd: BACKUP_ROOT,
        encoding: "utf8",
      },
    );

    const output = `${result.stdout ?? ""}\n${result.stderr ?? ""}`;
    expect(result.status).not.toBe(0);
    expect(output).toContain("TS2322");
  });
});
