import type { BackupTarget } from "./collections";
import { exportEncryptedSnapshot } from "./export";
import { readHiddenPassphrase } from "./prompt";
import { enforceSnapshotRetention } from "./retention";

export const CLI_VERSION = "0.1.0";

export type CliCommand =
  | { readonly kind: "help" }
  | { readonly kind: "version" }
  | {
      readonly kind: "export";
      readonly target: BackupTarget;
      readonly projectId?: string | undefined;
      readonly outDir?: string | undefined;
      readonly outFile?: string | undefined;
    }
  | {
      readonly kind: "rotate";
      readonly target: BackupTarget;
      readonly outDir?: string | undefined;
      readonly dir?: string | undefined;
    }
  | { readonly kind: "error"; readonly message: string };

export interface CliIo {
  readonly writeOut: (text: string) => void;
  readonly writeErr: (text: string) => void;
  readonly readPassphrase?: (() => Promise<string>) | undefined;
  readonly env?: NodeJS.ProcessEnv | undefined;
  readonly now?: (() => Date) | undefined;
  readonly checkoutRoots?: readonly string[] | undefined;
}

const VALID_TARGETS = new Set<string>(["staging", "prod", "emulator"]);
const FORBIDDEN_SECRET_FLAGS = new Set([
  "--passphrase",
  "--password",
  "--secret",
  "-p",
]);
const FORBIDDEN_KEY_FLAGS = new Set([
  "--service-account",
  "--key",
  "--key-file",
  "--credentials",
]);

/**
 * Returns the static CLI usage text for harmless help invocations.
 */
export function formatHelpText(): string {
  return [
    `dawr-backup v${CLI_VERSION} — DAWR (دور) Encrypted Firestore Backup CLI`,
    "",
    "Usage:",
    "  dawr-backup --help | -h       Show this help message and exit",
    "  dawr-backup --version | -v    Show CLI version and exit",
    "  dawr-backup export --target <staging|prod|emulator> [options]",
    "  dawr-backup rotate --target <staging|prod|emulator> [options]",
    "",
    "Export options:",
    "  --target <env>     Explicit environment target: staging, prod, or emulator",
    "  --project <id>     Expected project ID (must be demo-* for emulator)",
    "  --out-dir <dir>    Directory outside the Git checkout (default: ~/dawr-backups)",
    "  --out <file>       Explicit archive path outside the Git checkout",
    "",
    "Rotate options (standalone retention & 30-day expiry):",
    "  --target <env>     Explicit environment target: staging, prod, or emulator",
    "  --out-dir <dir>    Base directory outside the Git checkout (scans <dir>/<env>)",
    "  --dir <dir>        Explicit target directory outside the Git checkout",
    "",
    "Security notes:",
    "  Live targets use short-lived ADC (gcloud auth application-default login).",
    "  Static service-account JSON keys and CLI passphrase flags are prohibited.",
    "  Passphrases (>= 24 random characters) are read via hidden interactive input.",
    "  Retention keeps at most 3 managed snapshots per environment for under 30 days.",
  ].join("\n");
}

function isForbiddenSecretFlag(flag: string): boolean {
  return FORBIDDEN_SECRET_FLAGS.has(flag) || /^-p.+/i.test(flag);
}

function checkForbiddenFlag(flag: string): string | null {
  if (isForbiddenSecretFlag(flag)) {
    return 'Flag "-p"/passphrase option is prohibited: passphrases must be entered via hidden interactive prompt, never in CLI arguments. Run "dawr-backup --help" for usage.';
  }
  if (FORBIDDEN_KEY_FLAGS.has(flag)) {
    return `Flag "${flag}" is prohibited: static service-account keys are banned. Authenticate live targets with short-lived ADC. Run "dawr-backup --help" for usage.`;
  }
  return null;
}

function splitFlagToken(raw: string): {
  readonly flag: string;
  readonly inlineValue: string | undefined;
} {
  const eqIndex = raw.indexOf("=");
  return eqIndex === -1
    ? { flag: raw, inlineValue: undefined }
    : { flag: raw.slice(0, eqIndex), inlineValue: raw.slice(eqIndex + 1) };
}

function consumeOptionValue(
  args: readonly string[],
  index: number,
  inlineValue: string | undefined,
): { readonly value: string; readonly nextIndex: number } | null {
  if (inlineValue !== undefined) {
    return inlineValue.length > 0
      ? { value: inlineValue, nextIndex: index }
      : null;
  }
  const next = args[index + 1];
  if (next === undefined || next.startsWith("-")) {
    return null;
  }
  return { value: next, nextIndex: index + 1 };
}

function parseNamedOptions(
  subcommand: "export" | "rotate",
  args: readonly string[],
  allowedValueFlags: readonly string[],
):
  | {
      readonly ok: true;
      readonly target: BackupTarget;
      readonly values: Readonly<Record<string, string | undefined>>;
    }
  | { readonly ok: false; readonly message: string } {
  const allowedSet = new Set(allowedValueFlags);
  const values: Record<string, string | undefined> = {};
  let target: BackupTarget | undefined;

  for (let i = 0; i < args.length; i += 1) {
    const raw = args[i]!;
    const { flag, inlineValue } = splitFlagToken(raw);

    const forbiddenMessage = checkForbiddenFlag(flag);
    if (forbiddenMessage !== null) {
      return { ok: false, message: forbiddenMessage };
    }

    if (flag === "--target") {
      if (target !== undefined) {
        return { ok: false, message: 'Duplicate "--target" option.' };
      }
      const consumed = consumeOptionValue(args, i, inlineValue);
      if (!consumed || !VALID_TARGETS.has(consumed.value)) {
        return {
          ok: false,
          message:
            'Invalid or missing "--target" value. Expected staging, prod, or emulator. Run "dawr-backup --help" for usage.',
        };
      }
      i = consumed.nextIndex;
      target = consumed.value as BackupTarget;
      continue;
    }

    if (allowedSet.has(flag)) {
      if (values[flag] !== undefined) {
        return { ok: false, message: `Duplicate "${flag}" option.` };
      }
      const consumed = consumeOptionValue(args, i, inlineValue);
      if (!consumed) {
        return { ok: false, message: `Missing value for "${flag}".` };
      }
      i = consumed.nextIndex;
      values[flag] = consumed.value;
      continue;
    }

    return {
      ok: false,
      message: `Unsupported ${subcommand} option "${flag}". Run "dawr-backup --help" to view supported options.`,
    };
  }

  if (target === undefined) {
    return {
      ok: false,
      message: `Missing required "--target <staging|prod|emulator>" for "${subcommand}". Run "dawr-backup --help" to view supported options.`,
    };
  }

  return { ok: true, target, values };
}

function parseExportArgs(args: readonly string[]): CliCommand {
  const parsed = parseNamedOptions("export", args, [
    "--project",
    "--out-dir",
    "--out",
  ]);
  if (!parsed.ok) {
    return { kind: "error", message: parsed.message };
  }

  const projectId = parsed.values["--project"];
  const outDir = parsed.values["--out-dir"];
  const outFile = parsed.values["--out"];

  if (outDir !== undefined && outFile !== undefined) {
    return {
      kind: "error",
      message:
        'Cannot combine "--out-dir" and "--out". Specify at most one output destination.',
    };
  }

  return {
    kind: "export",
    target: parsed.target,
    ...(projectId !== undefined ? { projectId } : {}),
    ...(outDir !== undefined ? { outDir } : {}),
    ...(outFile !== undefined ? { outFile } : {}),
  };
}

function parseRotateArgs(args: readonly string[]): CliCommand {
  const parsed = parseNamedOptions("rotate", args, ["--out-dir", "--dir"]);
  if (!parsed.ok) {
    return { kind: "error", message: parsed.message };
  }

  const outDir = parsed.values["--out-dir"];
  const dir = parsed.values["--dir"];

  if (outDir !== undefined && dir !== undefined) {
    return {
      kind: "error",
      message:
        'Cannot combine "--out-dir" and "--dir". Specify at most one directory.',
    };
  }

  return {
    kind: "rotate",
    target: parsed.target,
    ...(outDir !== undefined ? { outDir } : {}),
    ...(dir !== undefined ? { dir } : {}),
  };
}

/**
 * Parses Backup CLI arguments without touching credentials, network, or disk.
 */
export function parseCliArgs(argv: readonly string[]): CliCommand {
  const [first, ...rest] = argv;
  if (first === undefined) {
    return {
      kind: "error",
      message:
        'No arguments provided. Run "dawr-backup --help" to view supported options.',
    };
  }

  if (first === "export") {
    return parseExportArgs(rest);
  }

  if (first === "rotate") {
    return parseRotateArgs(rest);
  }

  if (rest.length > 0) {
    return {
      kind: "error",
      message: `Unexpected extra argument "${rest[0]}". Run "dawr-backup --help" to view supported options.`,
    };
  }

  if (first === "--help" || first === "-h" || first === "help") {
    return { kind: "help" };
  }

  if (first === "--version" || first === "-v") {
    return { kind: "version" };
  }

  return {
    kind: "error",
    message: `Unsupported argument "${first}". Run "dawr-backup --help" to view supported options.`,
  };
}

/**
 * Synchronous runner for harmless help/version/validation CLI invocations.
 */
export function runCli(argv: readonly string[], io: CliIo): number {
  const parsed = parseCliArgs(argv);
  switch (parsed.kind) {
    case "help":
      io.writeOut(`${formatHelpText()}\n`);
      return 0;
    case "version":
      io.writeOut(`dawr-backup v${CLI_VERSION}\n`);
      return 0;
    case "export":
    case "rotate":
      io.writeErr(
        `Error: "${parsed.kind}" is asynchronous; invoke runCliAsync or the compiled CLI binary.\n`,
      );
      return 2;
    case "error":
      io.writeErr(`Error: ${parsed.message}\n`);
      return 2;
  }
}

/**
 * Executes any Backup CLI command (including encrypted Firestore export and rotation) asynchronously.
 */
export async function runCliAsync(
  argv: readonly string[],
  io: CliIo,
): Promise<number> {
  const parsed = parseCliArgs(argv);
  const now = io.now ? io.now() : new Date();

  try {
    switch (parsed.kind) {
      case "help":
      case "version":
      case "error":
        return runCli(argv, io);
      case "rotate": {
        const result = enforceSnapshotRetention({
          target: parsed.target,
          outDir: parsed.outDir,
          dir: parsed.dir,
          now,
          checkoutRoots: io.checkoutRoots,
        });

        io.writeOut(
          `Rotated ${result.deleted.length} expired or excess ${result.target} snapshot(s) in ${result.directory}; ${result.kept.length} kept.\n`,
        );
        return 0;
      }
      case "export": {
        const summary = await exportEncryptedSnapshot({
          target: parsed.target,
          projectId: parsed.projectId,
          outDir: parsed.outDir,
          outFile: parsed.outFile,
          env: io.env,
          now,
          checkoutRoots: io.checkoutRoots,
          readPassphrase: io.readPassphrase ?? (() => readHiddenPassphrase()),
        });

        const collectionCount = Object.keys(summary.collectionCounts).length;
        const lines = [
          `Exported ${summary.totalDocuments} document(s) across ${collectionCount} collections for ${summary.target} (${summary.projectId}).`,
          `Archive: ${summary.archivePath}`,
          `SHA-256: ${summary.sha256}`,
        ];
        if (summary.retention.deleted.length > 0) {
          lines.push(
            `Rotated ${summary.retention.deleted.length} expired or excess ${summary.target} snapshot(s); ${summary.retention.kept.length} kept.`,
          );
        }
        io.writeOut(`${lines.join("\n")}\n`);
        return 0;
      }
    }
  } catch (err) {
    const message = err instanceof Error ? err.message : String(err);
    io.writeErr(`Error: ${message}\n`);
    return 1;
  }
}
