import { getApps, initializeApp } from "firebase-admin/app";
import { getFirestore } from "firebase-admin/firestore";
import { defineJsonSecret } from "firebase-functions/params";
import { onCall, type CallableRequest } from "firebase-functions/v2/https";
import {
  sendStaffInviteEmail,
  type EmailDispatchResult,
  type GmailSmtpConfig,
  type SendStaffInviteEmailInput,
} from "../integrations";
import {
  assertPlainObject,
  consumeRateLimit,
  createDawrError,
  createStructuredLogger,
  DAWR_REGION,
  generateInviteCode,
  getIdempotencyDocPath,
  INVITE_CODE_PATTERN,
  MANAGE_STAFF_ACTIONS,
  ORG_CATEGORIES,
  prepareIdempotencyKey,
  prepareRateLimitCheck,
  readOptionalNullableEmail,
  readRequiredEnum,
  readRequiredIdArray,
  readRequiredInviteCode,
  readRequiredResourceId,
  readRequiredUuidV4,
  toDateFromTimestampLike,
  toIsoUtcString,
  type EmailDeliveryStatus,
  type FirestoreDbLike,
  type FirestoreDocumentSnapshotLike,
  type FirestoreTransactionLike,
  type OrganizationWire,
  type OrgCategory,
  type StaffInviteWire,
  type StaffMemberWire,
  type StructuredLogger,
} from "../shared";

const MAX_STAFF_CAP = 10 as const;
const MAX_QUEUES_PER_STAFF = 5 as const;
const MAX_INVITE_CODE_ATTEMPTS = 16 as const;
const INVITE_TTL_MS = 7 * 24 * 60 * 60 * 1000;
const INVITE_PURGE_RETENTION_MS = 30 * 24 * 60 * 60 * 1000;
const CMD_SERVICE_ACCOUNT = "dawr-cmd-sa@" as const;

export const gmailSmtpConfig = defineJsonSecret<GmailSmtpConfig>("gmail-smtp-config");

export interface TeamDocRefLike {
  readonly id: string;
  readonly path: string;
  update(data: Record<string, unknown>): Promise<unknown>;
}

export interface TeamQueryDocSnapshotLike<TDocRef extends TeamDocRefLike = TeamDocRefLike> {
  readonly id: string;
  readonly ref: TDocRef;
  data(): Record<string, unknown>;
}

export interface TeamQuerySnapshotLike<TDocRef extends TeamDocRefLike = TeamDocRefLike> {
  readonly docs: readonly TeamQueryDocSnapshotLike<TDocRef>[];
}

export interface TeamQueryLike<TDocRef extends TeamDocRefLike = TeamDocRefLike> {
  where(field: string, op: "==" | "array-contains", value: unknown): TeamQueryLike<TDocRef>;
  get(): Promise<TeamQuerySnapshotLike<TDocRef>>;
}

export interface TeamCollectionRefLike<TDocRef extends TeamDocRefLike = TeamDocRefLike> {
  doc(documentPath?: string): TDocRef;
  where(field: string, op: "==" | "array-contains", value: unknown): TeamQueryLike<TDocRef>;
}

export interface TeamTransactionLike<TDocRef extends TeamDocRefLike = TeamDocRefLike>
  extends FirestoreTransactionLike<TDocRef> {
  get(documentRef: TDocRef): Promise<FirestoreDocumentSnapshotLike>;
  get(query: TeamQueryLike<TDocRef>): Promise<TeamQuerySnapshotLike<TDocRef>>;
  update(documentRef: TDocRef, data: Record<string, unknown>): unknown;
  delete(documentRef: TDocRef): unknown;
}

export interface TeamDbLike<TDocRef extends TeamDocRefLike = TeamDocRefLike>
  extends FirestoreDbLike<TDocRef> {
  collection(collectionPath: string): TeamCollectionRefLike<TDocRef>;
  runTransaction<T>(
    updateFunction: (transaction: TeamTransactionLike<TDocRef>) => Promise<T>,
  ): Promise<T>;
}

export interface CallableAuthContext {
  readonly uid: string;
  readonly role: unknown;
  readonly emailVerified: boolean;
}

export interface CallableExecutionInput {
  readonly auth: CallableAuthContext | null;
  readonly data: unknown;
}

export interface CreateStaffInviteResponse {
  readonly invite: StaffInviteWire;
  readonly emailSent: boolean;
}

export interface CreateStaffInviteDeps<TDocRef extends TeamDocRefLike = TeamDocRefLike> {
  readonly db: TeamDbLike<TDocRef>;
  readonly now?: () => Date;
  readonly generateCode?: () => string;
  readonly sendEmail?: (input: SendStaffInviteEmailInput) => Promise<EmailDispatchResult>;
  readonly logger?: StructuredLogger;
}

function extractCallableAuth(request: CallableRequest): CallableAuthContext | null {
  if (!request.auth) {
    return null;
  }
  const token = request.auth.token as Record<string, unknown>;
  return {
    uid: request.auth.uid,
    role: token["role"],
    emailVerified: token["email_verified"] === true,
  };
}

function assertServiceProviderCaller(auth: CallableAuthContext | null): CallableAuthContext {
  if (!auth) {
    throw createDawrError("unauthenticated");
  }
  if (auth.role !== "service_provider") {
    throw createDawrError("forbidden_role");
  }
  return auth;
}

function readNullableString(data: Record<string, unknown>, field: string): string | null {
  const raw = data[field];
  return typeof raw === "string" ? raw : null;
}

async function loadActiveOrgForAdmin<TDocRef extends TeamDocRefLike>(
  tx: TeamTransactionLike<TDocRef>,
  db: TeamDbLike<TDocRef>,
  orgId: string,
  callerUid: string,
): Promise<{
  readonly orgRef: TDocRef;
  readonly orgData: Record<string, unknown>;
}> {
  const orgRef = db.doc(`organizations/${orgId}`);
  const orgSnap = await tx.get(orgRef);
  if (!orgSnap.exists) {
    throw createDawrError("not_found", { message: "Organization not found." });
  }
  const orgData = orgSnap.data() ?? {};
  const deletedAt = toDateFromTimestampLike(orgData["deletedAt"]);
  if (deletedAt !== null || orgData["adminUid"] !== callerUid) {
    throw createDawrError("forbidden_org_access");
  }
  return { orgRef, orgData };
}

async function loadActiveOrgQueues<TDocRef extends TeamDocRefLike>(
  tx: TeamTransactionLike<TDocRef>,
  db: TeamDbLike<TDocRef>,
  orgId: string,
  queueIds: readonly string[],
): Promise<
  Array<{
    readonly queueId: string;
    readonly ref: TDocRef;
    readonly data: Record<string, unknown>;
  }>
> {
  const results: Array<{
    readonly queueId: string;
    readonly ref: TDocRef;
    readonly data: Record<string, unknown>;
  }> = [];

  for (const queueId of queueIds) {
    const ref = db.doc(`queues/${queueId}`);
    const snap = await tx.get(ref);
    if (!snap.exists) {
      throw createDawrError("not_found", {
        message: "Assigned Queue not found.",
        params: { field: "assignedQueueIds" },
      });
    }
    const data = snap.data() ?? {};
    if (data["orgId"] !== orgId) {
      throw createDawrError("forbidden_org_access");
    }
    if (data["archived"] === true) {
      throw createDawrError("invalid_input", {
        message: "Archived Queues cannot be assigned.",
        params: { field: "assignedQueueIds" },
      });
    }
    results.push({ queueId, ref, data });
  }

  return results;
}

async function reserveUniqueInviteCode<TDocRef extends TeamDocRefLike>(
  tx: TeamTransactionLike<TDocRef>,
  db: TeamDbLike<TDocRef>,
  generateCode: () => string,
): Promise<{ readonly inviteCode: string; readonly codeRef: TDocRef }> {
  for (let attempt = 0; attempt < MAX_INVITE_CODE_ATTEMPTS; attempt++) {
    const candidate = generateCode().trim().toUpperCase();
    if (!INVITE_CODE_PATTERN.test(candidate)) {
      continue;
    }
    const codeRef = db.doc(`inviteCodes/${candidate}`);
    const codeSnap = await tx.get(codeRef);
    if (!codeSnap.exists) {
      return { inviteCode: candidate, codeRef };
    }
  }
  throw createDawrError("internal_error", {
    message: "Failed to allocate a unique invite code.",
  });
}

function resolveSmtpConfigFromSecret(): unknown {
  try {
    return gmailSmtpConfig.value();
  } catch {
    return undefined;
  }
}

/**
 * Executes API-07 (`createStaffInvite`) with DB-03 Staff-cap serialization,
 * DB-06 uniqueness reservation, DB-14 daily email quota, DB-15 24h replay,
 * and post-commit EXT-03 best-effort delivery recording.
 */
export async function executeCreateStaffInvite<TDocRef extends TeamDocRefLike>(
  input: CallableExecutionInput,
  deps: CreateStaffInviteDeps<TDocRef>,
): Promise<CreateStaffInviteResponse> {
  const auth = assertServiceProviderCaller(input.auth);
  const data = assertPlainObject(input.data);
  const requestId = readRequiredUuidV4(data, "requestId");
  const orgId = readRequiredResourceId(data, "orgId");
  const assignedQueueIds = readRequiredIdArray(data, "assignedQueueIds", {
    minItems: 1,
    maxItems: MAX_QUEUES_PER_STAFF,
    unique: true,
  });
  const emailField = readOptionalNullableEmail(data, "email");
  const email = emailField.present ? emailField.value : null;

  const nowFn = deps.now ?? (() => new Date());
  const generateCode = deps.generateCode ?? generateInviteCode;
  const logger = deps.logger ?? createStructuredLogger({ component: "CommandAPI" });
  const sendEmail =
    deps.sendEmail ??
    ((mailInput: SendStaffInviteEmailInput) =>
      sendStaffInviteEmail(mailInput, {
        smtpConfig: resolveSmtpConfigFromSecret(),
        logger,
      }));

  type TxOutcome =
    | {
        readonly kind: "replay";
        readonly response: CreateStaffInviteResponse;
      }
    | {
        readonly kind: "created";
        readonly response: CreateStaffInviteResponse;
        readonly emailDeliveryStatus: EmailDeliveryStatus;
        readonly orgNameAr: string | null;
        readonly orgNameEn: string | null;
        readonly queueNames: readonly {
          readonly nameAr: string | null;
          readonly nameEn: string | null;
        }[];
      };

  const txOutcome = await deps.db.runTransaction<TxOutcome>(async (tx) => {
    const txNow = nowFn();
    const { orgRef, orgData } = await loadActiveOrgForAdmin(
      tx,
      deps.db,
      orgId,
      auth.uid,
    );

    const idempotency = await prepareIdempotencyKey<
      TDocRef,
      CreateStaffInviteResponse
    >(deps.db, tx, {
      uid: auth.uid,
      requestId,
      operation: "createStaffInvite",
      now: txNow,
    });

    if (idempotency.replayed) {
      if (idempotency.responseSnapshot.invite?.orgId !== orgId) {
        throw createDawrError("invalid_input", {
          message: "Idempotency key cannot be reused across different Organizations.",
          params: { field: "orgId" },
        });
      }
      return {
        kind: "replay",
        response: idempotency.responseSnapshot,
      };
    }

    const queues = await loadActiveOrgQueues(tx, deps.db, orgId, assignedQueueIds);

    const pendingQuery = deps.db
      .collection("staffInvites")
      .where("orgId", "==", orgId)
      .where("status", "==", "pending");
    const pendingSnap = await tx.get(pendingQuery);
    let activePendingCount = 0;
    for (const docSnap of pendingSnap.docs) {
      const docData = docSnap.data();
      const docExpiresAt = toDateFromTimestampLike(docData["expiresAt"]);
      if (docExpiresAt !== null && docExpiresAt.getTime() > txNow.getTime()) {
        activePendingCount++;
      }
    }

    const staffCountRaw = orgData["staffCount"];
    const staffCount =
      typeof staffCountRaw === "number" && Number.isInteger(staffCountRaw) && staffCountRaw >= 0
        ? staffCountRaw
        : 0;
    if (staffCount + activePendingCount >= MAX_STAFF_CAP) {
      throw createDawrError("staff_cap_reached");
    }

    const { inviteCode, codeRef } = await reserveUniqueInviteCode(
      tx,
      deps.db,
      generateCode,
    );

    const emailRateCheck =
      email !== null
        ? await prepareRateLimitCheck(deps.db, tx, {
            scopeId: orgId,
            action: "inviteEmail",
            now: txNow,
          })
        : null;

    const inviteRef = deps.db.collection("staffInvites").doc();
    const inviteId = inviteRef.id;
    const expiresAt = new Date(txNow.getTime() + INVITE_TTL_MS);
    const purgeAt = new Date(expiresAt.getTime() + INVITE_PURGE_RETENTION_MS);

    tx.set(inviteRef, {
      inviteId,
      orgId,
      inviteCode,
      email,
      assignedQueueIds: [...assignedQueueIds],
      status: "pending",
      expiresAt,
      redeemedByUid: null,
      purgeAt,
      createdAt: txNow,
      updatedAt: txNow,
    });

    tx.set(codeRef, {
      inviteCode,
      inviteId,
      orgId,
      createdAt: txNow,
    });

    tx.update(orgRef, {
      updatedAt: txNow,
    });

    let emailDeliveryStatus: EmailDeliveryStatus = "not_requested";
    if (emailRateCheck !== null) {
      if (emailRateCheck.allowed) {
        emailDeliveryStatus = "pending";
        emailRateCheck.commit(tx);
      } else {
        emailDeliveryStatus = "quota_exhausted";
      }
    }

    const inviteWire: StaffInviteWire = {
      inviteId,
      orgId,
      inviteCode,
      email,
      assignedQueueIds: [...assignedQueueIds],
      status: "pending",
      expiresAt: toIsoUtcString(expiresAt),
      createdAt: toIsoUtcString(txNow),
    };

    const initialResponse: CreateStaffInviteResponse = {
      invite: inviteWire,
      emailSent: false,
    };

    idempotency.commit(tx, initialResponse, { emailDeliveryStatus });

    return {
      kind: "created",
      response: initialResponse,
      emailDeliveryStatus,
      orgNameAr: readNullableString(orgData, "nameAr"),
      orgNameEn: readNullableString(orgData, "nameEn"),
      queueNames: queues.map((q) => ({
        nameAr: readNullableString(q.data, "nameAr"),
        nameEn: readNullableString(q.data, "nameEn"),
      })),
    };
  });

  if (txOutcome.kind === "replay") {
    return txOutcome.response;
  }

  const { invite } = txOutcome.response;

  if (txOutcome.emailDeliveryStatus === "not_requested") {
    return txOutcome.response;
  }

  if (txOutcome.emailDeliveryStatus === "quota_exhausted") {
    logger.warn("invite_email_quota_exhausted", {
      orgId,
      inviteId: invite.inviteId,
      requestId,
      count: 10,
      emailSent: false,
      reason: "daily_org_email_cap_reached",
    });
    return txOutcome.response;
  }

  const dispatchResult = await sendEmail({
    orgId,
    inviteId: invite.inviteId,
    requestId,
    recipientEmail: invite.email!,
    inviteCode: invite.inviteCode,
    orgNameAr: txOutcome.orgNameAr,
    orgNameEn: txOutcome.orgNameEn,
    queueNames: txOutcome.queueNames,
    expiresAtIso: invite.expiresAt,
  });

  const idempotencyRef = deps.db.doc(getIdempotencyDocPath(auth.uid, requestId));
  try {
    await idempotencyRef.update({
      emailDeliveryStatus: dispatchResult.status,
      "responseSnapshot.emailSent": dispatchResult.emailSent,
      updatedAt: nowFn(),
    });
  } catch {
    logger.error("invite_idempotency_update_failed", {
      uid: auth.uid,
      orgId,
      inviteId: invite.inviteId,
      requestId,
      emailSent: dispatchResult.emailSent,
      reason: "db15_post_commit_update_failed",
    });
  }

  return {
    invite,
    emailSent: dispatchResult.emailSent,
  };
}

export interface RevokeStaffInviteResponse {
  readonly inviteId: string;
  readonly status: "revoked";
}

export interface RevokeStaffInviteDeps<TDocRef extends TeamDocRefLike = TeamDocRefLike> {
  readonly db: TeamDbLike<TDocRef>;
  readonly now?: () => Date;
}

/**
 * Executes API-08 (`revokeStaffInvite`), marking a pending invite revoked and deleting DB-06 atomically.
 * Repeated revocation of an already-revoked invite succeeds idempotently without freeing another slot.
 */
export async function executeRevokeStaffInvite<TDocRef extends TeamDocRefLike>(
  input: CallableExecutionInput,
  deps: RevokeStaffInviteDeps<TDocRef>,
): Promise<RevokeStaffInviteResponse> {
  const auth = assertServiceProviderCaller(input.auth);
  const data = assertPlainObject(input.data);
  const orgId = readRequiredResourceId(data, "orgId");
  const inviteId = readRequiredResourceId(data, "inviteId");
  const nowFn = deps.now ?? (() => new Date());

  return deps.db.runTransaction<RevokeStaffInviteResponse>(async (tx) => {
    const txNow = nowFn();
    const { orgRef } = await loadActiveOrgForAdmin(tx, deps.db, orgId, auth.uid);

    const inviteRef = deps.db.doc(`staffInvites/${inviteId}`);
    const inviteSnap = await tx.get(inviteRef);
    if (!inviteSnap.exists) {
      throw createDawrError("invite_invalid_or_expired");
    }

    const inviteData = inviteSnap.data() ?? {};
    if (inviteData["orgId"] !== orgId) {
      throw createDawrError("invite_invalid_or_expired");
    }

    const status = inviteData["status"];
    const inviteCode =
      typeof inviteData["inviteCode"] === "string"
        ? inviteData["inviteCode"].trim().toUpperCase()
        : "";
    const codeRef = inviteCode.length > 0 ? deps.db.doc(`inviteCodes/${inviteCode}`) : null;
    const codeSnap = codeRef !== null ? await tx.get(codeRef) : null;

    if (status === "revoked") {
      if (codeRef !== null && codeSnap?.exists) {
        tx.delete(codeRef);
      }
      return { inviteId, status: "revoked" };
    }

    const expiresAt = toDateFromTimestampLike(inviteData["expiresAt"]);
    if (status !== "pending" || expiresAt === null || expiresAt.getTime() <= txNow.getTime()) {
      throw createDawrError("invite_invalid_or_expired");
    }

    const purgeAt = new Date(txNow.getTime() + INVITE_PURGE_RETENTION_MS);
    tx.update(inviteRef, {
      status: "revoked",
      purgeAt,
      updatedAt: txNow,
    });
    if (codeRef !== null && codeSnap?.exists) {
      tx.delete(codeRef);
    }
    tx.update(orgRef, { updatedAt: txNow });

    return { inviteId, status: "revoked" };
  });
}

export interface RedeemStaffInviteResponse {
  readonly organization: OrganizationWire;
  readonly assignedQueueIds: readonly string[];
}

export interface RedeemStaffInviteDeps<TDocRef extends TeamDocRefLike = TeamDocRefLike> {
  readonly db: TeamDbLike<TDocRef>;
  readonly now?: () => Date;
}

function assertRedeemEligibleCaller(auth: CallableAuthContext | null): CallableAuthContext {
  if (!auth) {
    throw createDawrError("unauthenticated");
  }
  if (auth.role === "customer") {
    throw createDawrError("customer_cannot_redeem_invite");
  }
  if (auth.role !== "service_provider") {
    throw createDawrError("forbidden_role");
  }
  if (!auth.emailVerified) {
    throw createDawrError("email_not_verified");
  }
  return auth;
}

function toStringArray(value: unknown): string[] {
  if (!Array.isArray(value)) {
    return [];
  }
  return value.filter((item): item is string => typeof item === "string");
}

function buildOrganizationWire(
  orgId: string,
  orgData: Record<string, unknown>,
  staffCount: number,
  updatedAt: Date,
): OrganizationWire {
  const categoryRaw = orgData["category"];
  const category: OrgCategory =
    typeof categoryRaw === "string" &&
    (ORG_CATEGORIES as readonly string[]).includes(categoryRaw)
      ? (categoryRaw as OrgCategory)
      : "other";
  const createdAt = toDateFromTimestampLike(orgData["createdAt"]) ?? updatedAt;
  const activeQueueCountRaw = orgData["activeQueueCount"];
  const activeQueueCount =
    typeof activeQueueCountRaw === "number" && Number.isInteger(activeQueueCountRaw)
      ? activeQueueCountRaw
      : 0;

  return {
    orgId,
    nameAr: readNullableString(orgData, "nameAr"),
    nameEn: readNullableString(orgData, "nameEn"),
    category,
    adminUid: typeof orgData["adminUid"] === "string" ? orgData["adminUid"] : "",
    activeQueueCount,
    staffCount,
    createdAt: toIsoUtcString(createdAt),
    updatedAt: toIsoUtcString(updatedAt),
  };
}

/**
 * Executes API-09 (`redeemStaffInvite`), enforcing per-UID 5/60s rate limit, verification,
 * single-Org rule, DB-06 single-use code consumption, and atomic Staff/Queue mirror updates.
 */
export async function executeRedeemStaffInvite<TDocRef extends TeamDocRefLike>(
  input: CallableExecutionInput,
  deps: RedeemStaffInviteDeps<TDocRef>,
): Promise<RedeemStaffInviteResponse> {
  const auth = assertRedeemEligibleCaller(input.auth);
  const data = assertPlainObject(input.data);
  const inviteCode = readRequiredInviteCode(data, "inviteCode");
  const nowFn = deps.now ?? (() => new Date());

  // Commit rate-limit attempt independently so failed code guesses still count toward 5/60s (SC-11).
  await deps.db.runTransaction((tx) =>
    consumeRateLimit(deps.db, tx, {
      scopeId: auth.uid,
      action: "redeemStaffInvite",
      now: nowFn(),
    }),
  );

  return deps.db.runTransaction<RedeemStaffInviteResponse>(async (tx) => {
    const txNow = nowFn();

    const userRef = deps.db.doc(`users/${auth.uid}`);
    const userSnap = await tx.get(userRef);
    if (!userSnap.exists) {
      throw createDawrError("not_found", { message: "User account not found." });
    }
    const userData = userSnap.data() ?? {};
    if (userData["role"] === "customer") {
      throw createDawrError("customer_cannot_redeem_invite");
    }
    if (userData["role"] !== "service_provider") {
      throw createDawrError("forbidden_role");
    }
    if (userData["orgId"] !== null || userData["memberRole"] !== null) {
      throw createDawrError("already_in_organization");
    }

    const codeRef = deps.db.doc(`inviteCodes/${inviteCode}`);
    const codeSnap = await tx.get(codeRef);
    if (!codeSnap.exists) {
      throw createDawrError("invite_invalid_or_expired");
    }
    const codeData = codeSnap.data() ?? {};
    const inviteId =
      typeof codeData["inviteId"] === "string" ? codeData["inviteId"].trim() : "";
    if (inviteId.length === 0) {
      throw createDawrError("invite_invalid_or_expired");
    }

    const inviteRef = deps.db.doc(`staffInvites/${inviteId}`);
    const inviteSnap = await tx.get(inviteRef);
    if (!inviteSnap.exists) {
      throw createDawrError("invite_invalid_or_expired");
    }
    const inviteData = inviteSnap.data() ?? {};
    const orgId = typeof inviteData["orgId"] === "string" ? inviteData["orgId"] : "";
    const expiresAt = toDateFromTimestampLike(inviteData["expiresAt"]);
    if (
      orgId.length === 0 ||
      orgId !== codeData["orgId"] ||
      inviteData["inviteCode"] !== inviteCode ||
      inviteData["status"] !== "pending" ||
      expiresAt === null ||
      expiresAt.getTime() <= txNow.getTime()
    ) {
      throw createDawrError("invite_invalid_or_expired");
    }

    const orgRef = deps.db.doc(`organizations/${orgId}`);
    const orgSnap = await tx.get(orgRef);
    const orgData = orgSnap.data() ?? {};
    if (!orgSnap.exists || toDateFromTimestampLike(orgData["deletedAt"]) !== null) {
      throw createDawrError("invite_invalid_or_expired");
    }

    const staffRef = deps.db.doc(`staffMembers/${orgId}_${auth.uid}`);
    const staffSnap = await tx.get(staffRef);
    if (staffSnap.exists) {
      throw createDawrError("already_in_organization");
    }

    const pendingSnap = await tx.get(
      deps.db
        .collection("staffInvites")
        .where("orgId", "==", orgId)
        .where("status", "==", "pending"),
    );
    let otherActivePendingCount = 0;
    for (const docSnap of pendingSnap.docs) {
      if (docSnap.id === inviteId) {
        continue;
      }
      const docExpiresAt = toDateFromTimestampLike(docSnap.data()["expiresAt"]);
      if (docExpiresAt !== null && docExpiresAt.getTime() > txNow.getTime()) {
        otherActivePendingCount++;
      }
    }

    const staffCountRaw = orgData["staffCount"];
    const staffCount =
      typeof staffCountRaw === "number" && Number.isInteger(staffCountRaw) && staffCountRaw >= 0
        ? staffCountRaw
        : 0;
    if (
      staffCount >= MAX_STAFF_CAP ||
      staffCount + 1 + otherActivePendingCount > MAX_STAFF_CAP
    ) {
      throw createDawrError("staff_cap_reached");
    }

    const assignedQueueIds = readRequiredIdArray(
      { assignedQueueIds: inviteData["assignedQueueIds"] },
      "assignedQueueIds",
      { minItems: 1, maxItems: MAX_QUEUES_PER_STAFF, unique: true },
    );

    const queueRecords: Array<{
      readonly ref: TDocRef;
      readonly data: Record<string, unknown>;
    }> = [];
    for (const queueId of assignedQueueIds) {
      const qRef = deps.db.doc(`queues/${queueId}`);
      const qSnap = await tx.get(qRef);
      const qData = qSnap.data() ?? {};
      if (!qSnap.exists || qData["orgId"] !== orgId || qData["archived"] === true) {
        throw createDawrError("invalid_input", {
          message: "Invite references missing or archived Queue assignment.",
          params: { field: "assignedQueueIds" },
        });
      }
      queueRecords.push({ ref: qRef, data: qData });
    }

    const displayName =
      typeof userData["displayName"] === "string" ? userData["displayName"] : "";
    const purgeAt = new Date(txNow.getTime() + INVITE_PURGE_RETENTION_MS);
    const newStaffCount = staffCount + 1;

    tx.update(inviteRef, {
      status: "redeemed",
      redeemedByUid: auth.uid,
      purgeAt,
      updatedAt: txNow,
    });
    tx.delete(codeRef);
    tx.set(staffRef, {
      orgId,
      uid: auth.uid,
      displayName,
      memberRole: "staff",
      assignedQueueIds: [...assignedQueueIds],
      joinedAt: txNow,
      updatedAt: txNow,
    });
    tx.update(orgRef, {
      staffCount: newStaffCount,
      updatedAt: txNow,
    });
    tx.update(userRef, {
      orgId,
      memberRole: "staff",
      assignedQueueIds: [...assignedQueueIds],
      updatedAt: txNow,
    });
    for (const q of queueRecords) {
      const existingUids = toStringArray(q.data["assignedStaffUids"]);
      const nextUids = existingUids.includes(auth.uid)
        ? existingUids
        : [...existingUids, auth.uid];
      tx.update(q.ref, {
        assignedStaffUids: nextUids,
        updatedAt: txNow,
      });
    }

    return {
      organization: buildOrganizationWire(orgId, orgData, newStaffCount, txNow),
      assignedQueueIds: [...assignedQueueIds],
    };
  });
}

export type ManageStaffMemberResponse =
  | { readonly staffMember: StaffMemberWire }
  | { readonly staffUid: string; readonly removed: true };

export interface ManageStaffMemberDeps<TDocRef extends TeamDocRefLike = TeamDocRefLike> {
  readonly db: TeamDbLike<TDocRef>;
  readonly now?: () => Date;
}

/**
 * Executes API-10 (`manageStaffMember`), replacing Staff Queue assignments (0..5)
 * or removing Staff membership and clearing all Organization/Queue associations atomically.
 */
export async function executeManageStaffMember<TDocRef extends TeamDocRefLike>(
  input: CallableExecutionInput,
  deps: ManageStaffMemberDeps<TDocRef>,
): Promise<ManageStaffMemberResponse> {
  const auth = assertServiceProviderCaller(input.auth);
  const data = assertPlainObject(input.data);
  const orgId = readRequiredResourceId(data, "orgId");
  const staffUid = readRequiredResourceId(data, "staffUid");
  const action = readRequiredEnum(data, "action", MANAGE_STAFF_ACTIONS);
  const assignedQueueIds =
    action === "assignQueues"
      ? readRequiredIdArray(data, "assignedQueueIds", {
          minItems: 0,
          maxItems: MAX_QUEUES_PER_STAFF,
          unique: true,
        })
      : [];

  if (staffUid === auth.uid) {
    throw createDawrError("invalid_input", {
      message: "Admin cannot target their own uid.",
      params: { field: "staffUid" },
    });
  }

  const nowFn = deps.now ?? (() => new Date());

  return deps.db.runTransaction<ManageStaffMemberResponse>(async (tx) => {
    const txNow = nowFn();
    const { orgRef, orgData } = await loadActiveOrgForAdmin(
      tx,
      deps.db,
      orgId,
      auth.uid,
    );

    const staffRef = deps.db.doc(`staffMembers/${orgId}_${staffUid}`);
    const staffSnap = await tx.get(staffRef);
    if (!staffSnap.exists) {
      throw createDawrError("not_found", { message: "Staff member not found." });
    }
    const staffData = staffSnap.data() ?? {};

    const staffUserRef = deps.db.doc(`users/${staffUid}`);
    const staffUserSnap = await tx.get(staffUserRef);
    if (!staffUserSnap.exists) {
      throw createDawrError("not_found", { message: "Staff user account not found." });
    }

    const orgQueuesSnap = await tx.get(
      deps.db.collection("queues").where("orgId", "==", orgId),
    );

    if (action === "assignQueues") {
      const targetQueues = await loadActiveOrgQueues(
        tx,
        deps.db,
        orgId,
        assignedQueueIds,
      );
      const targetQueueSet = new Set(assignedQueueIds);
      const updatedQueueIds = new Set<string>();

      // Add staffUid to newly assigned Queues if absent
      for (const q of targetQueues) {
        const existingUids = toStringArray(q.data["assignedStaffUids"]);
        if (!existingUids.includes(staffUid)) {
          tx.update(q.ref, {
            assignedStaffUids: [...existingUids, staffUid],
            updatedAt: txNow,
          });
        }
        updatedQueueIds.add(q.queueId);
      }

      // Remove staffUid from any Org Queue no longer in assignedQueueIds
      for (const qDoc of orgQueuesSnap.docs) {
        if (targetQueueSet.has(qDoc.id) || updatedQueueIds.has(qDoc.id)) {
          continue;
        }
        const qData = qDoc.data();
        const existingUids = toStringArray(qData["assignedStaffUids"]);
        if (existingUids.includes(staffUid)) {
          tx.update(qDoc.ref, {
            assignedStaffUids: existingUids.filter((u) => u !== staffUid),
            updatedAt: txNow,
          });
        }
      }

      tx.update(staffRef, {
        assignedQueueIds: [...assignedQueueIds],
        updatedAt: txNow,
      });
      tx.update(staffUserRef, {
        assignedQueueIds: [...assignedQueueIds],
        updatedAt: txNow,
      });

      const joinedAt = toDateFromTimestampLike(staffData["joinedAt"]) ?? txNow;
      const displayName =
        typeof staffData["displayName"] === "string" ? staffData["displayName"] : "";

      return {
        staffMember: {
          uid: staffUid,
          displayName,
          memberRole: "staff",
          assignedQueueIds: [...assignedQueueIds],
          joinedAt: toIsoUtcString(joinedAt),
        },
      };
    }

    // action === "remove"
    const staffCountRaw = orgData["staffCount"];
    const staffCount =
      typeof staffCountRaw === "number" && Number.isInteger(staffCountRaw) && staffCountRaw > 0
        ? staffCountRaw
        : 0;
    const nextStaffCount = Math.max(0, staffCount - 1);

    tx.delete(staffRef);
    tx.update(orgRef, {
      staffCount: nextStaffCount,
      updatedAt: txNow,
    });
    tx.update(staffUserRef, {
      orgId: null,
      memberRole: null,
      assignedQueueIds: [],
      updatedAt: txNow,
    });

    for (const qDoc of orgQueuesSnap.docs) {
      const existingUids = toStringArray(qDoc.data()["assignedStaffUids"]);
      if (existingUids.includes(staffUid)) {
        tx.update(qDoc.ref, {
          assignedStaffUids: existingUids.filter((u) => u !== staffUid),
          updatedAt: txNow,
        });
      }
    }

    return {
      staffUid,
      removed: true,
    };
  });
}

function getDefaultTeamDb(): TeamDbLike<TeamDocRefLike> {
  if (getApps().length === 0) {
    initializeApp();
  }
  return getFirestore() as unknown as TeamDbLike<TeamDocRefLike>;
}

/**
 * API-07: Create a single-use Staff invite and send best-effort email outside transactions.
 */
export const createStaffInvite = onCall(
  {
    region: DAWR_REGION,
    maxInstances: 10,
    enforceAppCheck: false,
    serviceAccount: CMD_SERVICE_ACCOUNT,
    secrets: [gmailSmtpConfig],
  },
  (request) =>
    executeCreateStaffInvite(
      {
        auth: extractCallableAuth(request),
        data: request.data,
      },
      { db: getDefaultTeamDb() },
    ),
);

/**
 * API-08: Revoke an unredeemed Staff invite atomically.
 */
export const revokeStaffInvite = onCall(
  {
    region: DAWR_REGION,
    maxInstances: 10,
    enforceAppCheck: false,
    serviceAccount: CMD_SERVICE_ACCOUNT,
  },
  (request) =>
    executeRevokeStaffInvite(
      {
        auth: extractCallableAuth(request),
        data: request.data,
      },
      { db: getDefaultTeamDb() },
    ),
);

/**
 * API-09: Redeem an 8-character Staff invite code atomically.
 */
export const redeemStaffInvite = onCall(
  {
    region: DAWR_REGION,
    maxInstances: 10,
    enforceAppCheck: false,
    serviceAccount: CMD_SERVICE_ACCOUNT,
  },
  (request) =>
    executeRedeemStaffInvite(
      {
        auth: extractCallableAuth(request),
        data: request.data,
      },
      { db: getDefaultTeamDb() },
    ),
);

/**
 * API-10: Reassign Staff Queues or remove Staff from an Organization atomically.
 */
export const manageStaffMember = onCall(
  {
    region: DAWR_REGION,
    maxInstances: 10,
    enforceAppCheck: false,
    serviceAccount: CMD_SERVICE_ACCOUNT,
  },
  (request) =>
    executeManageStaffMember(
      {
        auth: extractCallableAuth(request),
        data: request.data,
      },
      { db: getDefaultTeamDb() },
    ),
);
