export const CLI_VERSION = "0.1.0";

export type CliCommand =
  | { readonly kind: "help" }
  | { readonly kind: "version" }
  | { readonly kind: "error"; readonly message: string };

export interface CliIo {
  readonly writeOut: (text: string) => void;
  readonly writeErr: (text: string) => void;
}

/**
 * Returns the static CLI usage text for harmless help invocations.
 */
export function formatHelpText(): string {
  return [
    `dawr-backup v${CLI_VERSION} — DAWR (دور) Firestore Backup CLI (scaffold)`,
    "",
    "Usage:",
    "  dawr-backup --help | -h       Show this help message and exit",
    "  dawr-backup --version | -v    Show CLI version and exit",
    "",
    "Notes:",
    "  This scaffold verifies packaging, strict TypeScript compilation, and safe CLI handling.",
    "  No live Firestore reads, credentials, or backup archives are executed in SPEC-1.1.3.",
    "  Encrypted export and restore commands arrive in SPEC-1.3.",
  ].join("\n");
}

/**
 * Parses Backup CLI arguments without touching credentials, network, or disk.
 */
export function parseCliArgs(argv: readonly string[]): CliCommand {
  if (argv.length === 0) {
    return {
      kind: "error",
      message: 'No arguments provided. Run "dawr-backup --help" to view supported options.',
    };
  }

  const [first, ...rest] = argv;
  if (first === undefined) {
    return {
      kind: "error",
      message: 'No arguments provided. Run "dawr-backup --help" to view supported options.',
    };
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
 * Executes the parsed Backup CLI command against the provided output writers.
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
    case "error":
      io.writeErr(`Error: ${parsed.message}\n`);
      return 2;
  }
}
