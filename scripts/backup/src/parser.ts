import type { BackupTarget } from "./collections";
import { exportEncryptedSnapshot } from "./export";
import { readHiddenPassphrase } from "./prompt";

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
    "",
    "Export options:",
    "  --target <env>     Explicit environment target: staging, prod, or emulator",
    "  --project <id>     Expected project ID (must be demo-* for emulator)",
    "  --out-dir <dir>    Directory outside the Git checkout (default: ~/dawr-backups)",
    "  --out <file>       Explicit archive path outside the Git checkout",
    "",
    "Security notes:",
    "  Live targets use short-lived ADC (gcloud auth application-default login).",
    "  Static service-account JSON keys and CLI passphrase flags are prohibited.",
    "  Passphrases (>= 24 random characters) are read via hidden interactive input.",
  ].join("\n");
}

function parseExportArgs(args: readonly string[]): CliCommand {
  let target: BackupTarget | undefined;
  let projectId: string | undefined;
  let outDir: string | undefined;
  let outFile: string | undefined;

  for (let i = 0; i < args.length; i += 1) {
    const raw = args[i]!;
    const eqIndex = raw.indexOf("=");
    const flag = eqIndex === -1 ? raw : raw.slice(0, eqIndex);
    const inlineValue = eqIndex === -1 ? undefined : raw.slice(eqIndex + 1);

    if (FORBIDDEN_SECRET_FLAGS.has(flag)) {
      return {
        kind: "error",
        message:
          `Flag "${flag}" is prohibited: passphrases must be entered via hidden interactive prompt, never in CLI arguments. Run "dawr-backup --help" for usage.`,
      };
    }

    if (FORBIDDEN_KEY_FLAGS.has(flag)) {
      return {
        kind: "error",
        message:
          `Flag "${flag}" is prohibited: static service-account keys are banned. Authenticate live targets with short-lived ADC. Run "dawr-backup --help" for usage.`,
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

    switch (flag) {
      case "--target": {
        if (target !== undefined) {
          return { kind: "error", message: 'Duplicate "--target" option.' };
        }
        const value = consumeValue();
        if (!value || !VALID_TARGETS.has(value)) {
          return {
            kind: "error",
            message:
              'Invalid or missing "--target" value. Expected staging, prod, or emulator. Run "dawr-backup --help" for usage.',
          };
        }
        target = value as BackupTarget;
        break;
      }
      case "--project": {
        if (projectId !== undefined) {
          return { kind: "error", message: 'Duplicate "--project" option.' };
        }
        const value = consumeValue();
        if (!value) {
          return { kind: "error", message: 'Missing value for "--project".' };
        }
        projectId = value;
        break;
      }
      case "--out-dir": {
        if (outDir !== undefined) {
          return { kind: "error", message: 'Duplicate "--out-dir" option.' };
        }
        const value = consumeValue();
        if (!value) {
          return { kind: "error", message: 'Missing value for "--out-dir".' };
        }
        outDir = value;
        break;
      }
      case "--out": {
        if (outFile !== undefined) {
          return { kind: "error", message: 'Duplicate "--out" option.' };
        }
        const value = consumeValue();
        if (!value) {
          return { kind: "error", message: 'Missing value for "--out".' };
        }
        outFile = value;
        break;
      }
      default:
        return {
          kind: "error",
          message: `Unsupported export option "${flag}". Run "dawr-backup --help" to view supported options.`,
        };
    }
  }

  if (target === undefined) {
    return {
      kind: "error",
      message:
        'Missing required "--target <staging|prod|emulator>" for "export". Run "dawr-backup --help" to view supported options.',
    };
  }

  if (outDir !== undefined && outFile !== undefined) {
    return {
      kind: "error",
      message:
        'Cannot combine "--out-dir" and "--out". Specify at most one output destination.',
    };
  }

  return {
    kind: "export",
    target,
    ...(projectId !== undefined ? { projectId } : {}),
    ...(outDir !== undefined ? { outDir } : {}),
    ...(outFile !== undefined ? { outFile } : {}),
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
    case "error":
      io.writeErr(`Error: ${parsed.message}\n`);
      return 2;
  }
}

/**
 * Executes any Backup CLI command (including encrypted Firestore export) asynchronously.
 */
export async function runCliAsync(
  argv: readonly string[],
  io: CliIo,
): Promise<number> {
  const parsed = parseCliArgs(argv);
  if (parsed.kind !== "export") {
    return runCli(argv, io);
  }

  try {
    const summary = await exportEncryptedSnapshot({
      target: parsed.target,
      projectId: parsed.projectId,
      outDir: parsed.outDir,
      outFile: parsed.outFile,
      env: io.env,
      readPassphrase: io.readPassphrase ?? (() => readHiddenPassphrase()),
    });

    io.writeOut(
      [
        `Exported ${summary.totalDocuments} document(s) across 15 collections for ${summary.target} (${summary.projectId}).`,
        `Archive: ${summary.archivePath}`,
        `SHA-256: ${summary.sha256}`,
      ].join("\n") + "\n",
    );
    return 0;
  } catch (err) {
    const message = err instanceof Error ? err.message : String(err);
    io.writeErr(`Error: ${message}\n`);
    return 1;
  }
}
