export type BackupTarget = "staging" | "prod" | "emulator";

/**
 * Canonical ordered list of all 15 Cloud Firestore collections (DB-01 through DB-15).
 */
export const FIRESTORE_COLLECTIONS = [
  "users",
  "userPrivate",
  "organizations",
  "staffMembers",
  "staffInvites",
  "inviteCodes",
  "queues",
  "queueCodes",
  "publicQueueProjections",
  "tickets",
  "rejoinCooldowns",
  "dailyQueueStats",
  "reviews",
  "rateLimits",
  "idempotencyKeys",
] as const;

export type FirestoreCollectionName = (typeof FIRESTORE_COLLECTIONS)[number];

export type EncodedFirestoreValue =
  | null
  | boolean
  | number
  | string
  | readonly EncodedFirestoreValue[]
  | { readonly [key: string]: EncodedFirestoreValue };

export interface SerializedDocument {
  readonly id: string;
  readonly data: Record<string, EncodedFirestoreValue>;
}

export interface SnapshotPayload {
  readonly schemaVersion: 1;
  readonly environment: BackupTarget;
  readonly projectId: string;
  readonly exportedAt: string;
  readonly collections: Record<FirestoreCollectionName, readonly SerializedDocument[]>;
}
