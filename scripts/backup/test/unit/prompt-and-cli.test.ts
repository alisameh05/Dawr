import { PassThrough } from "node:stream";
import { describe, expect, it } from "vitest";
import { parseCliArgs } from "../../src/parser";
import { readHiddenPassphrase } from "../../src/prompt";

describe("Export CLI argument parsing and secret rejection", () => {
  it("parses valid export command with explicit target and optional output paths", () => {
    expect(
      parseCliArgs([
        "export",
        "--target",
        "staging",
        "--out-dir",
        "/tmp/dawr-backups",
      ]),
    ).toEqual({
      kind: "export",
      target: "staging",
      outDir: "/tmp/dawr-backups",
    });

    expect(
      parseCliArgs([
        "export",
        "--target=emulator",
        "--project=demo-dawr-backup",
        "--out=/tmp/dawr-backups/snap.bak.enc",
      ]),
    ).toEqual({
      kind: "export",
      target: "emulator",
      projectId: "demo-dawr-backup",
      outFile: "/tmp/dawr-backups/snap.bak.enc",
    });
  });

  it("rejects missing target, invalid target, conflicting output flags, and secret CLI flags", () => {
    const missingTarget = parseCliArgs(["export"]);
    expect(missingTarget.kind).toBe("error");
    if (missingTarget.kind === "error") {
      expect(missingTarget.message).toContain("--target");
    }

    const secretFlag = parseCliArgs([
      "export",
      "--target",
      "staging",
      "--passphrase",
      "my-secret-value-that-must-be-rejected",
    ]);
    expect(secretFlag.kind).toBe("error");
    if (secretFlag.kind === "error") {
      expect(secretFlag.message).toMatch(/interactive|passphrase/i);
      expect(secretFlag.message).not.toContain("my-secret-value-that-must-be-rejected");
    }

    const bundledShortSecretFlag = parseCliArgs([
      "export",
      "--target",
      "staging",
      "-pMyBundledSecretValue",
    ]);
    expect(bundledShortSecretFlag.kind).toBe("error");
    if (bundledShortSecretFlag.kind === "error") {
      expect(bundledShortSecretFlag.message).toMatch(/prohibited|passphrase/i);
      expect(bundledShortSecretFlag.message).not.toContain("MyBundledSecretValue");
    }

    const staticKeyFlag = parseCliArgs([
      "export",
      "--target",
      "prod",
      "--service-account",
      "./sa.json",
    ]);
    expect(staticKeyFlag.kind).toBe("error");
    if (staticKeyFlag.kind === "error") {
      expect(staticKeyFlag.message).toMatch(/service-account|ADC/i);
    }

    const bothOut = parseCliArgs([
      "export",
      "--target",
      "staging",
      "--out",
      "/tmp/a.bak.enc",
      "--out-dir",
      "/tmp",
    ]);
    expect(bothOut.kind).toBe("error");
  });
});

describe("Hidden passphrase reader", () => {
  it("reads passphrase from piped stdin without echoing anything to output", async () => {
    const stdin = new PassThrough();
    let prompted = "";
    const promise = readHiddenPassphrase({
      stdin: stdin as unknown as NodeJS.ReadStream,
      writePrompt: (text) => {
        prompted += text;
      },
    });

    stdin.end("my-24-char-plus-secret-passphrase!\n");
    const secret = await promise;
    expect(secret).toBe("my-24-char-plus-secret-passphrase!");
    expect(prompted).not.toContain("my-24-char-plus-secret-passphrase!");
    expect(prompted).toBe("");
  });

  it("reads passphrase in TTY raw mode without echoing characters and verifies confirmation", async () => {
    const stdin = new PassThrough() as PassThrough & {
      isTTY?: boolean;
      setRawMode?: (mode: boolean) => void;
    };
    stdin.isTTY = true;
    const rawModes: boolean[] = [];
    stdin.setRawMode = (mode: boolean) => {
      rawModes.push(mode);
    };

    let stderrOut = "";
    const promise = readHiddenPassphrase({
      stdin: stdin as unknown as NodeJS.ReadStream,
      writePrompt: (text) => {
        stderrOut += text;
      },
      confirm: true,
    });

    const first = "alpha-beta-gamma-delta-24chars!";
    stdin.write(first);
    stdin.write("\r");
    // Simulate CRLF split across two chunks; trailing \n must not prematurely submit confirmation.
    await new Promise((r) => setTimeout(r, 10));
    stdin.write("\n");
    stdin.write(first);
    stdin.write("\r\n");

    const secret = await promise;
    expect(secret).toBe(first);
    expect(stderrOut).toContain("Enter encryption passphrase");
    expect(stderrOut).toContain("Confirm encryption passphrase");
    expect(stderrOut).not.toContain(first);
    expect(stderrOut).not.toContain("*");
    expect(rawModes).toContain(true);
    expect(rawModes).toContain(false);
  });

  it("rejects mismatched TTY confirmation and Ctrl+C aborts without leaking secret", async () => {
    const stdin = new PassThrough() as PassThrough & {
      isTTY?: boolean;
      setRawMode?: (mode: boolean) => void;
    };
    stdin.isTTY = true;
    stdin.setRawMode = () => undefined;

    const mismatchPromise = readHiddenPassphrase({
      stdin: stdin as unknown as NodeJS.ReadStream,
      writePrompt: () => undefined,
      confirm: true,
    });
    stdin.write("alpha-beta-gamma-delta-24chars!\r");
    await new Promise((r) => setTimeout(r, 10));
    stdin.write("different-beta-gamma-delta-24chars!\r");
    await expect(mismatchPromise).rejects.toThrow(/match/i);

    const abortStdin = new PassThrough() as PassThrough & {
      isTTY?: boolean;
      setRawMode?: (mode: boolean) => void;
    };
    abortStdin.isTTY = true;
    abortStdin.setRawMode = () => undefined;
    const abortPromise = readHiddenPassphrase({
      stdin: abortStdin as unknown as NodeJS.ReadStream,
      writePrompt: () => undefined,
    });
    abortStdin.write("partial-secret");
    abortStdin.write("\u0003");
    await expect(abortPromise).rejects.toThrow(/aborted/i);
  });
});
