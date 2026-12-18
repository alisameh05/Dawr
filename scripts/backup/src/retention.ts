import {
  existsSync,
  readdirSync,
  statSync,
  unlinkSync,
} from "node:fs";
import os from "node:os";
import path from "node:path";
import { assertOutsideCheckout } from "./archive";
import type { BackupTarget } from "./collections";

export const MAX_RETAINED_SNAPSHOTS = 3;
export const MAX_RETENTION_DAYS = 30;
export const MAX_RETENTION_MS = MAX_RETENTION_DAYS * 24 * 60 * 60 * 1000;

const MANAGED_ARCHIVE_PATTERN =
  /^dawr-(staging|prod|emulator)-(\d{4})(\d{2})(\d{2})-(\d{2})(\d{2})(\d{2})-(\d{3})-(\d{2,})Z\.bak\.enc$/;

export interface ManagedArchiveIdentity {
  readonly target: BackupTarget;
  readonly capturedAt: Date;
  readonly sequence: number;
  readonly filename: string;
}

export interface RetentionDirectoryOptions {
  readonly target: BackupTarget;
  readonly outDir?: string | undefined;
  readonly dir?: string | undefined;
}

export interface EnforceRetentionOptions extends RetentionDirectoryOptions {
  readonly now?: Date | undefined;
  readonly checkoutRoots?: readonly string[] | undefined;
  readonly maxSnapshots?: number | undefined;
  readonly maxAgeMs?: number | undefined;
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
 * Parses a managed snapshot filename produced by #15's buildArchiveFilename.
 * Returns null for unrelated files or malformed timestamps.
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

  const baseDir = options.outDir
    ? path.resolve(options.outDir)
    : path.join(os.homedir(), "dawr-backups");
  return path.join(baseDir, options.target);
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
  const maxSnapshots = options.maxSnapshots ?? MAX_RETAINED_SNAPSHOTS;
  const maxAgeMs = options.maxAgeMs ?? MAX_RETENTION_MS;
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
    const expired = ageMs >= maxAgeMs;
    if (!expired && kept.length < maxSnapshots) {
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
