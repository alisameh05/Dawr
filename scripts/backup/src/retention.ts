import {
  existsSync,
  readdirSync,
  statSync,
  unlinkSync,
} from "node:fs";
import path from "node:path";
import {
  assertOutsideCheckout,
  parseManagedArchiveFilename,
  resolveTargetBackupDir,
  type ManagedArchiveIdentity,
} from "./archive";
import type { BackupTarget } from "./collections";

export const MAX_RETAINED_SNAPSHOTS = 3;
export const MAX_RETENTION_DAYS = 30;
export const MAX_RETENTION_MS = MAX_RETENTION_DAYS * 24 * 60 * 60 * 1000;

export interface RetentionDirectoryOptions {
  readonly target: BackupTarget;
  readonly outDir?: string | undefined;
  readonly dir?: string | undefined;
}

export interface EnforceRetentionOptions extends RetentionDirectoryOptions {
  readonly now?: Date | undefined;
  readonly checkoutRoots?: readonly string[] | undefined;
}

export interface RetentionResult {
  readonly target: BackupTarget;
  readonly directory: string;
  readonly kept: readonly string[];
  readonly deleted: readonly string[];
}

interface ManagedArchiveEntry extends ManagedArchiveIdentity {
  readonly fullPath: string;
}

/**
 * Resolves the target directory for retention without modifying the filesystem.
 */
export function resolveRetentionDirectory(
  options: RetentionDirectoryOptions,
): string {
  if (options.dir !== undefined && options.outDir !== undefined) {
    throw new Error(
      'Cannot combine "--dir" and "--out-dir". Specify at most one directory.',
    );
  }

  if (options.dir !== undefined) {
    return path.resolve(options.dir);
  }

  return resolveTargetBackupDir(options.target, options.outDir);
}

function compareNewestFirst(a: ManagedArchiveEntry, b: ManagedArchiveEntry): number {
  const timeDiff = b.capturedAt.getTime() - a.capturedAt.getTime();
  if (timeDiff !== 0) {
    return timeDiff;
  }
  const seqDiff = b.sequence - a.sequence;
  if (seqDiff !== 0) {
    return seqDiff;
  }
  if (a.filename > b.filename) return -1;
  if (a.filename < b.filename) return 1;
  return 0;
}

/**
 * Enforces the SC-09 retention window (max 3 snapshots, < 30 days) for a single target
 * outside the Git checkout while leaving other environments and unrelated files untouched.
 */
export function enforceSnapshotRetention(
  options: EnforceRetentionOptions,
): RetentionResult {
  const now = options.now ?? new Date();
  if (Number.isNaN(now.getTime())) {
    throw new Error("Invalid retention reference timestamp.");
  }

  const directory = resolveRetentionDirectory(options);
  assertOutsideCheckout(directory, options.checkoutRoots);

  if (!existsSync(directory)) {
    return {
      target: options.target,
      directory,
      kept: [],
      deleted: [],
    };
  }

  if (!statSync(directory).isDirectory()) {
    throw new Error(`Backup retention path is not a directory: ${directory}`);
  }

  const entries = readdirSync(directory, { withFileTypes: true });
  const managed: ManagedArchiveEntry[] = [];

  for (const entry of entries) {
    if (!entry.isFile()) {
      continue;
    }
    const parsed = parseManagedArchiveFilename(entry.name);
    if (!parsed || parsed.target !== options.target) {
      continue;
    }
    managed.push({
      ...parsed,
      fullPath: path.join(directory, entry.name),
    });
  }

  managed.sort(compareNewestFirst);

  const kept: ManagedArchiveEntry[] = [];
  const toDelete: ManagedArchiveEntry[] = [];

  for (const entry of managed) {
    const ageMs = now.getTime() - entry.capturedAt.getTime();
    const expired = ageMs >= MAX_RETENTION_MS;
    if (!expired && kept.length < MAX_RETAINED_SNAPSHOTS) {
      kept.push(entry);
    } else {
      toDelete.push(entry);
    }
  }

  // Delete oldest first for predictable reporting.
  toDelete.sort((a, b) => compareNewestFirst(b, a));
  for (const entry of toDelete) {
    unlinkSync(entry.fullPath);
  }

  return {
    target: options.target,
    directory,
    kept: kept.map((entry) => entry.fullPath),
    deleted: toDelete.map((entry) => entry.fullPath),
  };
}
