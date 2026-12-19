import type {
  FirestoreDbLike,
  FirestoreTransactionLike,
  OrgCategory,
} from "../../shared";

export const ORGANIZATIONS_COLLECTION = "organizations" as const;
export const USERS_COLLECTION = "users" as const;
export const STAFF_MEMBERS_COLLECTION = "staffMembers" as const;
export const STAFF_INVITES_COLLECTION = "staffInvites" as const;
export const INVITE_CODES_COLLECTION = "inviteCodes" as const;
export const QUEUES_COLLECTION = "queues" as const;
export const QUEUE_CODES_COLLECTION = "queueCodes" as const;
export const PUBLIC_QUEUE_PROJECTIONS_COLLECTION = "publicQueueProjections" as const;
export const TICKETS_COLLECTION = "tickets" as const;

export const ORG_NAME_MAX_LENGTH = 80 as const;

export interface ProviderAuthContext {
  readonly uid: string;
  readonly role: unknown;
  readonly emailVerified: boolean;
  readonly authTimeSeconds: unknown;
}

export interface OrganizationDto {
  readonly orgId: string;
  readonly nameAr: string | null;
  readonly nameEn: string | null;
  readonly category: OrgCategory;
  readonly adminUid: string;
  readonly activeQueueCount: number;
  readonly staffCount: number;
  readonly createdAt: string;
  readonly updatedAt: string;
}

export interface CreateOrganizationResult {
  readonly organization: OrganizationDto;
}

export interface UpdateOrganizationResult {
  readonly organization: OrganizationDto;
}

export interface DeleteOrganizationResult {
  readonly deleted: true;
  readonly removedStaffCount: number;
  readonly archivedQueueCount: number;
}

export interface QueueRecordSnapshot {
  readonly queueId: string;
  readonly data: Record<string, unknown>;
}

export interface StaffMemberRecordSnapshot {
  readonly docId: string;
  readonly uid: string;
}

export interface PendingInviteRecordSnapshot {
  readonly inviteId: string;
  readonly inviteCode: string | null;
}

export interface OrganizationStoreTransaction<TDocRef>
  extends FirestoreTransactionLike<TDocRef> {
  update(documentRef: TDocRef, fields: Record<string, unknown>): unknown;
  delete(documentRef: TDocRef): unknown;
  listOrgQueues(
    orgId: string,
    options: { readonly includeArchived: boolean },
  ): Promise<readonly QueueRecordSnapshot[]>;
  listOrgStaffMembers(orgId: string): Promise<readonly StaffMemberRecordSnapshot[]>;
  listPendingOrgInvites(orgId: string): Promise<readonly PendingInviteRecordSnapshot[]>;
  hasActiveTicketsInSession(
    orgId: string,
    queueId: string,
    sessionId: string,
  ): Promise<boolean>;
}

export interface OrganizationStore<TDocRef> extends FirestoreDbLike<TDocRef> {
  generateOrgId(): string;
  runTransaction<T>(
    fn: (tx: OrganizationStoreTransaction<TDocRef>) => Promise<T>,
  ): Promise<T>;
}
