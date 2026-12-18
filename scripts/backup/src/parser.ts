import type { BackupTarget } from "./collections";
import { exportEncryptedSnapshot } from "./export";
import { readHiddenPassphrase } from "./prompt";
import { restoreEncryptedSnapshot } from "./restore";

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
      readonly kind: "restore";
      readonly target: BackupTarget;
      readonly inFile: string;
      readonly projectId?: string | undefined;
    }
  | { readonly kind: "error"; readonly message: string };

export interface CliIo {
  readonly writeOut: (text: string) => void;
  readonly writeErr: (text: string) => void;
  readonly readPassphrase?: (() => Promise<string>) | undefined;
  readonly env?: NodeJS.ProcessEnv | undefined;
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
    "  dawr-backup restore --target <staging|prod|emulator> --in <file> [options]",
    "",
    "Export options:",
    "  --target <env>     Explicit environment target: staging, prod, or emulator",
    "  --project <id>     Expected project ID (must be demo-* for emulator)",
    "  --out-dir <dir>    Directory outside the Git checkout (default: ~/dawr-backups)",
    "  --out <file>       Explicit archive path outside the Git checkout",
    "",
    "Restore options:",
    "  --target <env>     Explicit environment target: staging, prod, or emulator",
    "  --in <file>        Path to the encrypted backup archive to validate and restore",
    "  --project <id>     Expected project ID (must be demo-* for emulator)",
    "",
    "Security notes:",
    "  Live targets use short-lived ADC (gcloud auth application-default login).",
    "  Static service-account JSON keys and CLI passphrase flags are prohibited.",
    "  Passphrases (>= 24 random characters) are read via hidden interactive input.",
  ].join("\n");
}

function isForbiddenSecretFlag(flag: string): boolean {
  return FORBIDDEN_SECRET_FLAGS.has(flag) || /^-p.+/i.test(flag);
}

type ParsedSubcommandOptions<TFlag extends string> =
  | {
      readonly ok: true;
      readonly target: BackupTarget;
      readonly values: Record<TFlag, string | undefined>;
    }
  | { readonly ok: false; readonly message: string };

function parseTargetSubcommandArgs<TFlag extends string>(
  subcommand: string,
  args: readonly string[],
  allowedFlags: readonly TFlag[],
): ParsedSubcommandOptions<TFlag> {
  let target: BackupTarget | undefined;
  const allowedFlagSet = new Set<string>(allowedFlags);
  const values = Object.fromEntries(
    allowedFlags.map((flag) => [flag, undefined]),
  ) as Record<TFlag, string | undefined>;

  for (let i = 0; i < args.length; i += 1) {
    const raw = args[i]!;
    const eqIndex = raw.indexOf("=");
    const flag = eqIndex === -1 ? raw : raw.slice(0, eqIndex);
    const inlineValue = eqIndex === -1 ? undefined : raw.slice(eqIndex + 1);

    if (isForbiddenSecretFlag(flag)) {
      return {
        ok: false,
        message:
          'Flag "-p"/passphrase option is prohibited: passphrases must be entered via hidden interactive prompt, never in CLI arguments. Run "dawr-backup --help" for usage.',
      };
    }

    if (FORBIDDEN_KEY_FLAGS.has(flag)) {
      return {
        ok: false,
        message: `Flag "${flag}" is prohibited: static service-account keys are banned. Authenticate live targets with short-lived ADC. Run "dawr-backup --help" for usage.`,
      };
    }

    const consumeValue = (): string | null => {
      if (inlineValue !== undefined) {
        return inlineValue.length > 0 ? inlineValue : null;
      }
      const next = args[i + 1];
      if (next === undefined || next.startsWith("-")) {
        return null;
      }
      i += 1;
      return next;
    };

    if (flag === "--target") {
      if (target !== undefined) {
        return { ok: false, message: 'Duplicate "--target" option.' };
      }
      const value = consumeValue();
      if (!value || !VALID_TARGETS.has(value)) {
        return {
          ok: false,
          message:
            'Invalid or missing "--target" value. Expected staging, prod, or emulator. Run "dawr-backup --help" for usage.',
        };
      }
      target = value as BackupTarget;
      continue;
    }

    if (allowedFlagSet.has(flag)) {
      const typedFlag = flag as TFlag;
      if (values[typedFlag] !== undefined) {
        return { ok: false, message: `Duplicate "${flag}" option.` };
      }
      const value = consumeValue();
      if (!value) {
        return { ok: false, message: `Missing value for "${flag}".` };
      }
      values[typedFlag] = value;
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
  const parsed = parseTargetSubcommandArgs("export", args, [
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

function parseRestoreArgs(args: readonly string[]): CliCommand {
  const parsed = parseTargetSubcommandArgs("restore", args, [
    "--project",
    "--in",
  ]);
  if (!parsed.ok) {
    return { kind: "error", message: parsed.message };
  }

  const projectId = parsed.values["--project"];
  const inFile = parsed.values["--in"];

  if (inFile === undefined) {
    return {
      kind: "error",
      message:
        'Missing required "--in <file>" for "restore". Run "dawr-backup --help" to view supported options.',
    };
  }

  return {
    kind: "restore",
    target: parsed.target,
    inFile,
    ...(projectId !== undefined ? { projectId } : {}),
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

  if (first === "restore") {
    return parseRestoreArgs(rest);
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
      io.writeErr(
        'Error: "export" is asynchronous; invoke runCliAsync or the compiled CLI binary.\n',
      );
      return 2;
    case "restore":
      io.writeErr(
        'Error: "restore" is asynchronous; invoke runCliAsync or the compiled CLI binary.\n',
      );
      return 2;
    case "error":
      io.writeErr(`Error: ${parsed.message}\n`);
      return 2;
  }
}

/**
 * Executes any Backup CLI command (including encrypted export and verified restore) asynchronously.
 */
export async function runCliAsync(
  argv: readonly string[],
  io: CliIo,
): Promise<number> {
  const parsed = parseCliArgs(argv);
  if (parsed.kind !== "export" && parsed.kind !== "restore") {
    return runCli(argv, io);
  }

  try {
    if (parsed.kind === "export") {
      const summary = await exportEncryptedSnapshot({
        target: parsed.target,
        projectId: parsed.projectId,
        outDir: parsed.outDir,
        outFile: parsed.outFile,
        env: io.env,
        readPassphrase: io.readPassphrase ?? (() => readHiddenPassphrase()),
      });

      const collectionCount = Object.keys(summary.collectionCounts).length;
      io.writeOut(
        [
          `Exported ${summary.totalDocuments} document(s) across ${collectionCount} collections for ${summary.target} (${summary.projectId}).`,
          `Archive: ${summary.archivePath}`,
          `SHA-256: ${summary.sha256}`,
        ].join("\n") + "\n",
      );
      return 0;
    }

    const summary = await restoreEncryptedSnapshot({
      target: parsed.target,
      inFile: parsed.inFile,
      projectId: parsed.projectId,
      env: io.env,
      readPassphrase:
        io.readPassphrase ??
        (() =>
          readHiddenPassphrase({
            confirm: false,
            validateLength: false,
            promptLabel: "Enter decryption passphrase: ",
          })),
    });

    const collectionCount = Object.keys(summary.collectionCounts).length;
    io.writeOut(
      [
        `Restored ${summary.totalDocuments} document(s) across ${collectionCount} collections in ${summary.batchCount} batch(es) to ${summary.target} (${summary.projectId}).`,
        `Archive: ${summary.archivePath}`,
      ].join("\n") + "\n",
    );
    return 0;
  } catch (err) {
    const message = err instanceof Error ? err.message : String(err);
    io.writeErr(`Error: ${message}\n`);
    return 1;
  }
}
