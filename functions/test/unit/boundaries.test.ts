import { spawnSync } from "node:child_process";
import path from "node:path";
import { describe, expect, it } from "vitest";

const FUNCTIONS_ROOT = path.resolve(__dirname, "../..");
const ESLINT_BIN = path.join(FUNCTIONS_ROOT, "node_modules", "eslint", "bin", "eslint.js");
const TSC_BIN = path.join(FUNCTIONS_ROOT, "node_modules", "typescript", "bin", "tsc");

function runEslint(relativePaths: string[]): { status: number | null; output: string } {
  const result = spawnSync(process.execPath, [ESLINT_BIN, ...relativePaths], {
    cwd: FUNCTIONS_ROOT,
    encoding: "utf8",
  });
  return {
    status: result.status,
    output: `${result.stdout ?? ""}\n${result.stderr ?? ""}`,
  };
}

describe("AD-11 ESLint boundaries and strict TypeScript compilation", () => {
  it("allows valid AD-11 imports across positive fixtures", () => {
    const res = runEslint([
      "test/fixtures/boundaries/positive/shared/sample.ts",
      "test/fixtures/boundaries/positive/integrations/sample-integration.ts",
      "test/fixtures/boundaries/positive/commands/sample-command.ts",
      "test/fixtures/boundaries/positive/timers/sample-timer.ts",
      "test/fixtures/boundaries/positive/scheduled/sample-scheduled.ts",
    ]);

    expect(res.status, res.output).toBe(0);
  });

  it.each([
    [
      "shared -> command",
      "test/fixtures/boundaries/negative/shared/forbidden-command-import.ts",
    ],
    [
      "integration -> timer worker",
      "test/fixtures/boundaries/negative/integrations/forbidden-timer-import.ts",
    ],
    [
      "integration -> scheduled worker",
      "test/fixtures/boundaries/negative/integrations/forbidden-scheduled-import.ts",
    ],
    [
      "integration -> Firestore domain write",
      "test/fixtures/boundaries/negative/integrations/forbidden-firestore-write.ts",
    ],
  ])("rejects %s imports under the real ESLint config", (_label, fixturePath) => {
    const res = runEslint([fixturePath]);

    expect(res.status).not.toBe(0);
    expect(res.output).toContain("no-restricted-imports");
    expect(res.output).toContain("AD-11");
  });

  it("fails strict TypeScript compilation on a deliberate type error", () => {
    const result = spawnSync(
      process.execPath,
      [TSC_BIN, "-p", "test/fixtures/typecheck/tsconfig.type-error.json", "--noEmit"],
      {
        cwd: FUNCTIONS_ROOT,
        encoding: "utf8",
      },
    );

    const output = `${result.stdout ?? ""}\n${result.stderr ?? ""}`;
    expect(result.status).not.toBe(0);
    expect(output).toContain("TS2322");
  });
});
