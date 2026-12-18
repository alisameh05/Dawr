import path from "node:path";
import type { Firestore } from "firebase-admin/firestore";
import { readEncryptedArchive } from "./archive";
import {
  FIRESTORE_COLLECTIONS,
  type BackupTarget,
  type FirestoreCollectionName,
  type SnapshotPayload,
} from "./collections";
import { assertValidSnapshotPayload, decryptSnapshotJson } from "./crypto";
import { decodeDocumentData } from "./serializer";
import { createTargetFirestore, resolveTargetConfig } from "./target";

export const MAX_RESTORE_BATCH_SIZE = 400;

export interface RestoreSnapshotOptions {
  readonly target: BackupTarget;
  readonly inFile: string;
  readonly projectId?: string | undefined;
  readonly firebasercPath?: string | undefined;
  readonly env?: NodeJS.ProcessEnv | undefined;
  readonly readPassphrase: () => Promise<string>;
}

export interface DecodedRestoreDocument {
  readonly collectionName: FirestoreCollectionName;
  readonly id: string;
  readonly data: Record<string, unknown>;
}

export interface RestoreFirestoreSummary {
  readonly totalDocuments: number;
  readonly batchCount: number;
  readonly collectionCounts: Record<FirestoreCollectionName, number>;
}

export interface RestoreEncryptedSummary extends RestoreFirestoreSummary {
  readonly target: BackupTarget;
  readonly projectId: string;
  readonly sourceEnvironment: BackupTarget;
  readonly sourceProjectId: string;
  readonly exportedAt: string;
  readonly archivePath: string;
}

interface PreparedRestorePlan {
  readonly documents: readonly DecodedRestoreDocument[];
  readonly collectionCounts: Record<FirestoreCollectionName, number>;
}

/**
 * Validates and decodes the complete snapshot in memory before any Firestore write.
 */
export function prepareRestoreDocuments(
  snapshot: SnapshotPayload,
  firestore?: Firestore,
): PreparedRestorePlan {
  const validated = assertValidSnapshotPayload(snapshot);
  const documents: DecodedRestoreDocument[] = [];
  const collectionCounts = {} as Record<FirestoreCollectionName, number>;

  for (const collectionName of FIRESTORE_COLLECTIONS) {
    const entries = validated.collections[collectionName];
    collectionCounts[collectionName] = entries.length;
    for (const entry of entries) {
      documents.push({
        collectionName,
        id: entry.id,
        data: decodeDocumentData(entry.data, firestore),
      });
    }
  }

  return { documents, collectionCounts };
}

/**
 * Restores a validated snapshot into Firestore in bounded batches of at most 400 documents.
 */
export async function restoreFirestoreSnapshot(
  firestore: Firestore,
  snapshot: SnapshotPayload,
): Promise<RestoreFirestoreSummary> {
  const plan = prepareRestoreDocuments(snapshot, firestore);
  let batchCount = 0;

  for (
    let offset = 0;
    offset < plan.documents.length;
    offset += MAX_RESTORE_BATCH_SIZE
  ) {
    const chunk = plan.documents.slice(offset, offset + MAX_RESTORE_BATCH_SIZE);
    const batch = firestore.batch();
    for (const docEntry of chunk) {
      batch.set(
        firestore.collection(docEntry.collectionName).doc(docEntry.id),
        docEntry.data,
      );
    }
    await batch.commit();
    batchCount += 1;
  }

  return {
    totalDocuments: plan.documents.length,
    batchCount,
    collectionCounts: plan.collectionCounts,
  };
}

/**
 * Validates an encrypted archive, authenticates and decodes the full snapshot, and restores Firestore.
 */
export async function restoreEncryptedSnapshot(
  options: RestoreSnapshotOptions,
): Promise<RestoreEncryptedSummary> {
  const resolved = resolveTargetConfig({
    target: options.target,
    projectId: options.projectId,
    firebasercPath: options.firebasercPath,
    env: options.env,
  });

  const envelope = readEncryptedArchive(options.inFile);
  const passphrase = await options.readPassphrase();
  if (typeof passphrase !== "string" || passphrase.length === 0) {
    throw new Error("Decryption passphrase must not be empty.");
  }

  const snapshot = decryptSnapshotJson(envelope, passphrase);
  // Decode every document before creating a Firestore client or committing any batch.
  prepareRestoreDocuments(snapshot);

  const client = createTargetFirestore(resolved);
  try {
    const restored = await restoreFirestoreSnapshot(client.firestore, snapshot);
    return {
      target: resolved.target,
      projectId: resolved.projectId,
      sourceEnvironment: snapshot.environment,
      sourceProjectId: snapshot.projectId,
      exportedAt: snapshot.exportedAt,
      archivePath: path.resolve(options.inFile),
      ...restored,
    };
  } finally {
    await client.cleanup();
  }
}
