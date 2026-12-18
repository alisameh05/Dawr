import {
  chmodSync,
  existsSync,
  mkdirSync,
  readFileSync,
  realpathSync,
  statSync,
  writeFileSync,
} from "node:fs";
import os from "node:os";
import path from "node:path";
import type { BackupTarget } from "./collections";
import {
  parseEncryptedEnvelope,
  type EncryptedSnapshotEnvelope,
} from "./crypto";

export interface ArchiveLocationOptions {
  readonly target: BackupTarget;
  readonly outDir?: string | undefined;
  readonly outFile?: string | undefined;
  readonly now?: Date | undefined;
  readonly checkoutRoots?: readonly string[] | undefined;
}

export interface WriteEncryptedArchiveOptions extends ArchiveLocationOptions {
  readonly envelope: EncryptedSnapshotEnvelope;
}

function normalizeForComparison(filePath: string): string {
  const resolved = path.resolve(filePath);
  return process.platform === "win32" ? resolved.toLowerCase() : resolved;
}

function resolveWithExistingRealpath(targetPath: string): string {
  const absolute = path.resolve(targetPath);
  const missingSegments: string[] = [];
  let cursor = absolute;

  while (!existsSync(cursor)) {
    const parent = path.dirname(cursor);
    if (parent === cursor) {
      break;
    }
    missingSegments.unshift(path.basename(cursor));
    cursor = parent;
  }

  const realBase = existsSync(cursor) ? realpathSync(cursor) : cursor;
  return path.join(realBase, ...missingSegments);
}

/**
 * Discovers Git checkout root directories (including parent repo when inside a worktree).
 */
export function discoverCheckoutRoots(
  startDirs: readonly string[] = [process.cwd(), __dirname],
): string[] {
  const roots = new Set<string>();

  for (const start of startDirs) {
    let cursor = path.resolve(start);
    while (true) {
      if (existsSync(path.join(cursor, ".git"))) {
        roots.add(resolveWithExistingRealpath(cursor));
      }
      const parent = path.dirname(cursor);
      if (parent === cursor) {
        break;
      }
      cursor = parent;
    }
  }

  return [...roots];
}

function isInsideDirectory(candidatePath: string, directoryPath: string): boolean {
  const normalizedCandidate = normalizeForComparison(candidatePath);
  const normalizedDir = normalizeForComparison(directoryPath);
  const relative = path.relative(normalizedDir, normalizedCandidate);
  return (
    relative === "" ||
    (relative !== ".." &&
      !relative.startsWith(`..${path.sep}`) &&
      !path.isAbsolute(relative))
  );
}

/**
 * Refuses archive destinations inside any discovered Git repository checkout.
 */
export function assertOutsideCheckout(
  targetPath: string,
  checkoutRoots: readonly string[] = discoverCheckoutRoots(),
): void {
  const resolvedTarget = resolveWithExistingRealpath(targetPath);
  for (const root of checkoutRoots) {
    const resolvedRoot = resolveWithExistingRealpath(root);
    if (isInsideDirectory(resolvedTarget, resolvedRoot)) {
      throw new Error(
        "Refusing to write backup archive inside the Git repository checkout. Specify an output location outside the repository.",
      );
    }
  }
}

export interface ManagedArchiveIdentity {
  readonly target: BackupTarget;
  readonly capturedAt: Date;
  readonly sequence: number;
  readonly filename: string;
}

const MANAGED_ARCHIVE_PATTERN =
  /^dawr-(staging|prod|emulator)-(\d{4})(\d{2})(\d{2})-(\d{2})(\d{2})(\d{2})-(\d{3})-(\d{2,})Z\.bak\.enc$/;

function pad2(value: number): string {
  return String(value).padStart(2, "0");
}

function pad3(value: number): string {
  return String(value).padStart(3, "0");
}

/**
 * Formats a UTC archive filename sortable by capture time for #22 rotation compatibility.
 */
export function buildArchiveFilename(
  target: BackupTarget,
  now: Date = new Date(),
  sequence = 0,
): string {
  const yyyy = now.getUTCFullYear();
  const mm = pad2(now.getUTCMonth() + 1);
  const dd = pad2(now.getUTCDate());
  const hh = pad2(now.getUTCHours());
  const mi = pad2(now.getUTCMinutes());
  const ss = pad2(now.getUTCSeconds());
  const ms = pad3(now.getUTCMilliseconds());
  return `dawr-${target}-${yyyy}${mm}${dd}-${hh}${mi}${ss}-${ms}-${pad2(sequence)}Z.bak.enc`;
}

/**
 * Parses a managed snapshot filename produced by buildArchiveFilename.
 * Returns null for unrelated files or invalid calendar timestamps.
 */
export function parseManagedArchiveFilename(
  filename: string,
): ManagedArchiveIdentity | null {
  const match = MANAGED_ARCHIVE_PATTERN.exec(filename);
  if (!match) {
    return null;
  }

  const target = match[1] as BackupTarget;
  const year = Number(match[2]);
  const month = Number(match[3]);
  const day = Number(match[4]);
  const hour = Number(match[5]);
  const minute = Number(match[6]);
  const second = Number(match[7]);
  const millisecond = Number(match[8]);
  const sequence = Number(match[9]);

  const capturedAt = new Date(
    Date.UTC(year, month - 1, day, hour, minute, second, millisecond),
  );
  if (
    Number.isNaN(capturedAt.getTime()) ||
    capturedAt.getUTCFullYear() !== year ||
    capturedAt.getUTCMonth() !== month - 1 ||
    capturedAt.getUTCDate() !== day ||
    capturedAt.getUTCHours() !== hour ||
    capturedAt.getUTCMinutes() !== minute ||
    capturedAt.getUTCSeconds() !== second ||
    capturedAt.getUTCMilliseconds() !== millisecond
  ) {
    return null;
  }

  return {
    target,
    capturedAt,
    sequence,
    filename,
  };
}

/**
 * Resolves the managed per-environment backup directory (<baseDir>/<target>).
 */
export function resolveTargetBackupDir(
  target: BackupTarget,
  outDir?: string,
): string {
  const baseDir = outDir
    ? path.resolve(outDir)
    : path.join(os.homedir(), "dawr-backups");
  return path.join(baseDir, target);
}

/**
 * Resolves and validates the outside-checkout archive destination path.
 */
export function resolveArchiveDestination(options: ArchiveLocationOptions): string {
  const now = options.now ?? new Date();
  let candidate: string;

  if (options.outFile) {
    candidate = path.resolve(options.outFile);
    assertOutsideCheckout(candidate, options.checkoutRoots);
    if (existsSync(candidate)) {
      throw new Error(
        `Refusing to overwrite existing backup archive: ${candidate}`,
      );
    }
    return candidate;
  }

  const targetDir = resolveTargetBackupDir(options.target, options.outDir);
  candidate = path.join(targetDir, buildArchiveFilename(options.target, now));

  let sequence = 1;
  while (existsSync(candidate)) {
    candidate = path.join(
      targetDir,
      buildArchiveFilename(options.target, now, sequence),
    );
    sequence += 1;
  }

  assertOutsideCheckout(candidate, options.checkoutRoots);
  return candidate;
}

function createMissingDirectoriesRestricted(targetDir: string): void {
  const resolved = path.resolve(targetDir);
  const toCreate: string[] = [];
  let cursor = resolved;

  while (!existsSync(cursor)) {
    toCreate.unshift(cursor);
    const parent = path.dirname(cursor);
    if (parent === cursor) {
      break;
    }
    cursor = parent;
  }

  for (const dir of toCreate) {
    mkdirSync(dir, { mode: 0o700 });
    chmodSync(dir, 0o700);
  }
}

/**
 * Writes an encrypted archive envelope outside the checkout with restricted permissions.
 */
export function writeEncryptedArchive(
  options: WriteEncryptedArchiveOptions,
): string {
  const destination = resolveArchiveDestination(options);
  createMissingDirectoriesRestricted(path.dirname(destination));

  const serialized = `${JSON.stringify(options.envelope, null, 2)}\n`;
  writeFileSync(destination, serialized, {
    encoding: "utf8",
    mode: 0o600,
    flag: "wx",
  });
  chmodSync(destination, 0o600);

  return destination;
}

/**
 * Reads and validates an encrypted archive envelope from disk without logging file contents.
 */
export function readEncryptedArchive(inFile: string): EncryptedSnapshotEnvelope {
  const resolved = path.resolve(inFile);
  if (!existsSync(resolved)) {
    throw new Error(`Backup archive not found: ${resolved}`);
  }
  const stats = statSync(resolved);
  if (!stats.isFile()) {
    throw new Error(`Backup archive path is not a file: ${resolved}`);
  }

  const raw = readFileSync(resolved, "utf8");
  let parsed: unknown;
  try {
    parsed = JSON.parse(raw);
  } catch {
    throw new Error(
      "Invalid archive file: corrupted or truncated JSON envelope.",
    );
  }

  return parseEncryptedEnvelope(parsed);
}
