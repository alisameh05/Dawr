import { readFileSync } from "node:fs";
import path from "node:path";
import type { Firestore } from "firebase-admin/firestore";
import {
  resolveArchiveDestination,
  writeEncryptedArchive,
  type ArchiveLocationOptions,
} from "./archive";
import {
  FIRESTORE_COLLECTIONS,
  type BackupTarget,
  type FirestoreCollectionName,
  type SerializedDocument,
  type SnapshotPayload,
} from "./collections";
import {
  encryptSnapshotJson,
  sha256Hex,
  validatePassphrase,
} from "./crypto";
import {
  enforceSnapshotRetention,
  type RetentionResult,
} from "./retention";
import { encodeDocumentData } from "./serializer";
import { createTargetFirestore, resolveTargetConfig } from "./target";

export interface ExportSnapshotOptions {
  readonly target: BackupTarget;
  readonly projectId?: string | undefined;
  readonly outDir?: string | undefined;
  readonly outFile?: string | undefined;
  readonly firebasercPath?: string | undefined;
  readonly env?: NodeJS.ProcessEnv | undefined;
  readonly now?: Date | undefined;
  readonly checkoutRoots?: readonly string[] | undefined;
  readonly readPassphrase: () => Promise<string>;
  readonly firestore?: Firestore | undefined;
}

export interface ExportSnapshotSummary {
  readonly target: BackupTarget;
  readonly projectId: string;
  readonly exportedAt: string;
  readonly archivePath: string;
  readonly sha256: string;
  readonly totalDocuments: number;
  readonly collectionCounts: Record<FirestoreCollectionName, number>;
  readonly retention: RetentionResult;
}

function compareIds(a: SerializedDocument, b: SerializedDocument): number {
  if (a.id < b.id) return -1;
  if (a.id > b.id) return 1;
  return 0;
}

/**
 * Captures all 15 Cloud Firestore collections (DB-01..DB-15) losslessly in memory.
 */
export async function captureFirestoreSnapshot(
  firestore: Firestore,
  targetInfo: { readonly target: BackupTarget; readonly projectId: string },
  now: Date = new Date(),
): Promise<SnapshotPayload> {
  const collections = {} as Record<
    FirestoreCollectionName,
    readonly SerializedDocument[]
  >;

  for (const collectionName of FIRESTORE_COLLECTIONS) {
    const snap = await firestore.collection(collectionName).get();
    const docs: SerializedDocument[] = snap.docs.map((doc) => ({
      id: doc.id,
      data: encodeDocumentData(doc.data() as Record<string, unknown>),
    }));
    docs.sort(compareIds);
    collections[collectionName] = docs;
  }

  return {
    schemaVersion: 1,
    environment: targetInfo.target,
    projectId: targetInfo.projectId,
    exportedAt: now.toISOString(),
    collections,
  };
}

/**
 * Exports all 15 collections for an explicit target into an encrypted archive outside the checkout.
 */
export async function exportEncryptedSnapshot(
  options: ExportSnapshotOptions,
): Promise<ExportSnapshotSummary> {
  const now = options.now ?? new Date();
  const resolved = resolveTargetConfig({
    target: options.target,
    projectId: options.projectId,
    firebasercPath: options.firebasercPath,
    env: options.env,
  });

  const locationOptions: ArchiveLocationOptions = {
    target: resolved.target,
    outDir: options.outDir,
    outFile: options.outFile,
    now,
    checkoutRoots: options.checkoutRoots,
  };

  // Fail fast on checkout/destination errors before prompting or contacting Firestore.
  resolveArchiveDestination(locationOptions);

  const passphrase = await options.readPassphrase();
  validatePassphrase(passphrase);

  const client = options.firestore
    ? { firestore: options.firestore, cleanup: async () => undefined }
    : createTargetFirestore(resolved);
  try {
    const snapshot = await captureFirestoreSnapshot(
      client.firestore,
      { target: resolved.target, projectId: resolved.projectId },
      now,
    );

    const envelope = encryptSnapshotJson(snapshot, passphrase);
    const archivePath = writeEncryptedArchive({
      ...locationOptions,
      envelope,
    });

    const archiveContent = readFileSync(archivePath);
    const sha256 = sha256Hex(archiveContent);

    const retention: RetentionResult =
      options.outFile !== undefined
        ? {
            target: resolved.target,
            directory: path.dirname(archivePath),
            kept: [],
            deleted: [],
          }
        : enforceSnapshotRetention({
            target: resolved.target,
            outDir: options.outDir,
            now,
            checkoutRoots: options.checkoutRoots,
          });

    const collectionCounts = {} as Record<FirestoreCollectionName, number>;
    let totalDocuments = 0;
    for (const collectionName of FIRESTORE_COLLECTIONS) {
      const count = snapshot.collections[collectionName].length;
      collectionCounts[collectionName] = count;
      totalDocuments += count;
    }

    return {
      target: resolved.target,
      projectId: resolved.projectId,
      exportedAt: snapshot.exportedAt,
      archivePath,
      sha256,
      totalDocuments,
      collectionCounts,
      retention,
    };
  } finally {
    await client.cleanup();
  }
}
