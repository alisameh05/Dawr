import {
  chmodSync,
  existsSync,
  mkdirSync,
  realpathSync,
  writeFileSync,
} from "node:fs";
import os from "node:os";
import path from "node:path";
import type { BackupTarget } from "./collections";
import type { EncryptedSnapshotEnvelope } from "./crypto";

export interface WriteEncryptedArchiveOptions {
  readonly target: BackupTarget;
  readonly envelope: EncryptedSnapshotEnvelope;
  readonly outDir?: string | undefined;
  readonly outFile?: string | undefined;
  readonly now?: Date | undefined;
  readonly checkoutRoots?: readonly string[] | undefined;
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
  return relative === "" || (!relative.startsWith("..") && !path.isAbsolute(relative));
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

function pad2(value: number): string {
  return String(value).padStart(2, "0");
}

/**
 * Formats a UTC archive filename sortable by capture time for #22 rotation compatibility.
 */
export function buildArchiveFilename(
  target: BackupTarget,
  now: Date = new Date(),
  suffix?: string,
): string {
  const yyyy = now.getUTCFullYear();
  const mm = pad2(now.getUTCMonth() + 1);
  const dd = pad2(now.getUTCDate());
  const hh = pad2(now.getUTCHours());
  const mi = pad2(now.getUTCMinutes());
  const ss = pad2(now.getUTCSeconds());
  const tail = suffix ? `-${suffix}` : "";
  return `dawr-${target}-${yyyy}${mm}${dd}-${hh}${mi}${ss}Z${tail}.bak.enc`;
}

/**
 * Resolves the default outside-checkout archive destination path.
 */
export function resolveArchiveDestination(options: {
  readonly target: BackupTarget;
  readonly outDir?: string | undefined;
  readonly outFile?: string | undefined;
  readonly now?: Date | undefined;
  readonly checkoutRoots?: readonly string[] | undefined;
}): string {
  const now = options.now ?? new Date();
  let candidate: string;

  if (options.outFile) {
    candidate = path.resolve(options.outFile);
  } else {
    const baseDir = options.outDir
      ? path.resolve(options.outDir)
      : path.join(os.homedir(), "dawr-backups");
    const targetDir = path.join(baseDir, options.target);
    candidate = path.join(targetDir, buildArchiveFilename(options.target, now));

    let attempt = 1;
    while (existsSync(candidate)) {
      const ms = String(now.getUTCMilliseconds()).padStart(3, "0");
      const suffix = attempt === 1 ? ms : `${ms}-${attempt}`;
      candidate = path.join(
        targetDir,
        buildArchiveFilename(options.target, now, suffix),
      );
      attempt += 1;
    }
  }

  assertOutsideCheckout(candidate, options.checkoutRoots);
  return candidate;
}

/**
 * Writes an encrypted archive envelope outside the checkout with restricted permissions.
 */
export function writeEncryptedArchive(
  options: WriteEncryptedArchiveOptions,
): string {
  const destination = resolveArchiveDestination({
    target: options.target,
    outDir: options.outDir,
    outFile: options.outFile,
    now: options.now,
    checkoutRoots: options.checkoutRoots,
  });

  const parentDir = path.dirname(destination);
  mkdirSync(parentDir, { recursive: true, mode: 0o700 });
  chmodSync(parentDir, 0o700);

  const serialized = `${JSON.stringify(options.envelope, null, 2)}\n`;
  writeFileSync(destination, serialized, {
    encoding: "utf8",
    mode: 0o600,
    flag: "wx",
  });
  chmodSync(destination, 0o600);

  return destination;
}
