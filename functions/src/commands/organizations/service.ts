import {
  createDawrError,
  createStructuredLogger,
  prepareIdempotencyKey,
  toDateFromTimestampLike,
  toIsoUtcString,
  type OrgCategory,
} from "../../shared";
import {
  INVITE_CODES_COLLECTION,
  ORGANIZATIONS_COLLECTION,
  PUBLIC_QUEUE_PROJECTIONS_COLLECTION,
  QUEUES_COLLECTION,
  QUEUE_CODES_COLLECTION,
  STAFF_INVITES_COLLECTION,
  STAFF_MEMBERS_COLLECTION,
  USERS_COLLECTION,
  type CreateOrganizationResult,
  type DeleteOrganizationResult,
  type OrganizationDto,
  type OrganizationStore,
  type OrganizationStoreTransaction,
  type ProviderAuthContext,
  type QueueRecordSnapshot,
  type UpdateOrganizationResult,
} from "./types";
import {
  assertAtLeastOneBilingualName,
  parseCreateOrganizationInput,
  parseDeleteOrganizationInput,
  parseUpdateOrganizationInput,
} from "./validation";

const REAUTH_MAX_AGE_SECONDS = 300 as const;
const THIRTY_DAYS_MS = 30 * 24 * 60 * 60 * 1000;

export type {
  CreateOrganizationResult,
  DeleteOrganizationResult,
  OrganizationDto,
  OrganizationStore,
  OrganizationStoreTransaction,
  ProviderAuthContext,
  UpdateOrganizationResult,
} from "./types";

export interface OrganizationServiceDeps<TDocRef> {
  readonly store: OrganizationStore<TDocRef>;
  readonly now?: () => Date;
}

function toOrganizationDto(data: Record<string, unknown>): OrganizationDto {
  const createdAt = toDateFromTimestampLike(data["createdAt"]);
  const updatedAt = toDateFromTimestampLike(data["updatedAt"]);
  if (createdAt === null || updatedAt === null) {
    throw createDawrError("internal_error", {
      message: "Organization document is missing valid timestamps.",
    });
  }

  return {
    orgId: String(data["orgId"]),
    nameAr: typeof data["nameAr"] === "string" ? data["nameAr"] : null,
    nameEn: typeof data["nameEn"] === "string" ? data["nameEn"] : null,
    category: data["category"] as OrgCategory,
    adminUid: String(data["adminUid"]),
    activeQueueCount: Number(data["activeQueueCount"] ?? 0),
    staffCount: Number(data["staffCount"] ?? 0),
    createdAt: toIsoUtcString(createdAt),
    updatedAt: toIsoUtcString(updatedAt),
  };
}

function assertServiceProviderRole(auth: ProviderAuthContext | null): ProviderAuthContext {
  if (!auth) {
    throw createDawrError("unauthenticated");
  }
  if (auth.role !== "service_provider") {
    throw createDawrError("forbidden_role");
  }
  return auth;
}

async function readVerifiedLiveOrgAdmin<TDocRef>(
  store: OrganizationStore<TDocRef>,
  tx: OrganizationStoreTransaction<TDocRef>,
  orgId: string,
  uid: string,
): Promise<{
  readonly orgRef: TDocRef;
  readonly orgData: Record<string, unknown>;
  readonly adminUserRef: TDocRef;
  readonly adminUserData: Record<string, unknown>;
}> {
  const orgRef = store.doc(`${ORGANIZATIONS_COLLECTION}/${orgId}`);
  const adminUserRef = store.doc(`${USERS_COLLECTION}/${uid}`);
  const [orgSnap, adminUserSnap] = await Promise.all([
    tx.get(orgRef),
    tx.get(adminUserRef),
  ]);

  if (!orgSnap.exists) {
    throw createDawrError("not_found", {
      message: "Organization was not found.",
    });
  }

  const orgData = orgSnap.data() ?? {};
  if (orgData["adminUid"] !== uid) {
    throw createDawrError("forbidden_org_access");
  }

  if (orgData["deletedAt"] !== null && orgData["deletedAt"] !== undefined) {
    throw createDawrError("not_found", {
      message: "Organization was not found.",
    });
  }

  if (!adminUserSnap.exists) {
    throw createDawrError("forbidden_org_access");
  }

  const adminUserData = adminUserSnap.data() ?? {};
  if (adminUserData["role"] !== "service_provider") {
    throw createDawrError("forbidden_role");
  }

  if (adminUserData["orgId"] !== orgId || adminUserData["memberRole"] !== "admin") {
    throw createDawrError("forbidden_org_access");
  }

  return { orgRef, orgData, adminUserRef, adminUserData };
}

/**
 * Executes API-04 (`createOrganization`) atomically inside one transaction:
 * deduplicates on DB-15 (`requestId`), locks DB-01 (`users/{uid}`) against concurrent
 * creation/invite redemption, creates DB-03 (`organizations/{orgId}`), and mirrors
 * Admin ownership onto DB-01.
 */
export async function executeCreateOrganization<TDocRef>(
  deps: OrganizationServiceDeps<TDocRef>,
  authInput: ProviderAuthContext | null,
  rawData: unknown,
): Promise<CreateOrganizationResult> {
  const auth = assertServiceProviderRole(authInput);
  const input = parseCreateOrganizationInput(rawData);

  if (!auth.emailVerified) {
    throw createDawrError("email_not_verified");
  }

  const now = (deps.now ?? (() => new Date()))();
  const logger = createStructuredLogger({ component: "CommandAPI" });

  const result = await deps.store.runTransaction(async (tx) => {
    const idempotency = await prepareIdempotencyKey<TDocRef, CreateOrganizationResult>(
      deps.store,
      tx,
      {
        uid: auth.uid,
        requestId: input.requestId,
        operation: "createOrganization",
        now,
      },
    );

    if (idempotency.replayed) {
      return {
        replayed: true as const,
        payload: idempotency.responseSnapshot,
      };
    }

    const userRef = deps.store.doc(`${USERS_COLLECTION}/${auth.uid}`);
    const userSnap = await tx.get(userRef);
    if (!userSnap.exists) {
      throw createDawrError("not_found", {
        message: "Caller user account was not found.",
      });
    }

    const userData = userSnap.data() ?? {};
    if (userData["role"] !== "service_provider") {
      throw createDawrError("forbidden_role");
    }

    if (
      (userData["orgId"] !== null && userData["orgId"] !== undefined) ||
      (userData["memberRole"] !== null && userData["memberRole"] !== undefined)
    ) {
      throw createDawrError("already_in_organization");
    }

    const orgId = deps.store.generateOrgId();
    const orgRef = deps.store.doc(`${ORGANIZATIONS_COLLECTION}/${orgId}`);

    const orgRecord: Record<string, unknown> = {
      orgId,
      nameAr: input.nameAr,
      nameEn: input.nameEn,
      category: input.category,
      adminUid: auth.uid,
      activeQueueCount: 0,
      staffCount: 0,
      activePrefixes: {},
      deletedAt: null,
      purgeChildrenAt: null,
      createdAt: now,
      updatedAt: now,
    };

    const payload: CreateOrganizationResult = {
      organization: toOrganizationDto(orgRecord),
    };

    tx.set(orgRef, orgRecord);
    tx.update(userRef, {
      orgId,
      memberRole: "admin",
      assignedQueueIds: [],
      updatedAt: now,
    });
    idempotency.commit(tx, payload);

    return {
      replayed: false as const,
      payload,
    };
  });

  logger.info("organization.create", {
    uid: auth.uid,
    orgId: result.payload.organization.orgId,
    requestId: input.requestId,
    operation: "createOrganization",
    replayed: result.replayed,
  });

  return result.payload;
}

/**
 * Executes API-05 (`updateOrganization`) atomically inside one transaction:
 * verifies live Org Admin ownership, preserves omitted fields, rejects clearing the
 * last remaining bilingual name, updates DB-03, and mirrors orgNameAr/orgNameEn onto
 * every active DB-09 `publicQueueProjections` document.
 */
export async function executeUpdateOrganization<TDocRef>(
  deps: OrganizationServiceDeps<TDocRef>,
  authInput: ProviderAuthContext | null,
  rawData: unknown,
): Promise<UpdateOrganizationResult> {
  const auth = assertServiceProviderRole(authInput);
  const input = parseUpdateOrganizationInput(rawData);
  const now = (deps.now ?? (() => new Date()))();
  const logger = createStructuredLogger({ component: "CommandAPI" });

  const result = await deps.store.runTransaction(async (tx) => {
    const { orgRef, orgData } = await readVerifiedLiveOrgAdmin(
      deps.store,
      tx,
      input.orgId,
      auth.uid,
    );

    const existingNameAr = typeof orgData["nameAr"] === "string" ? orgData["nameAr"] : null;
    const existingNameEn = typeof orgData["nameEn"] === "string" ? orgData["nameEn"] : null;
    const nextNameAr = input.nameAr.present ? input.nameAr.value : existingNameAr;
    const nextNameEn = input.nameEn.present ? input.nameEn.value : existingNameEn;

    const preferredField =
      input.nameAr.present && input.nameAr.value === null ? "nameAr" : "nameEn";
    assertAtLeastOneBilingualName(nextNameAr, nextNameEn, preferredField);

    const nextCategory = input.category ?? (orgData["category"] as OrgCategory);
    const activeQueues = await tx.listOrgQueues(input.orgId, { includeArchived: false });

    const projectionRefs = activeQueues.map((q) =>
      deps.store.doc(`${PUBLIC_QUEUE_PROJECTIONS_COLLECTION}/${q.queueId}`),
    );
    const projectionSnaps = await Promise.all(projectionRefs.map((ref) => tx.get(ref)));

    tx.update(orgRef, {
      nameAr: nextNameAr,
      nameEn: nextNameEn,
      category: nextCategory,
      updatedAt: now,
    });

    for (let i = 0; i < projectionRefs.length; i++) {
      if (projectionSnaps[i]?.exists) {
        tx.update(projectionRefs[i]!, {
          orgNameAr: nextNameAr,
          orgNameEn: nextNameEn,
          updatedAt: now,
        });
      }
    }

    return {
      organization: toOrganizationDto({
        ...orgData,
        nameAr: nextNameAr,
        nameEn: nextNameEn,
        category: nextCategory,
        updatedAt: now,
      }),
      projectionCount: projectionSnaps.filter((s) => s.exists).length,
    };
  });

  logger.info("organization.update", {
    uid: auth.uid,
    orgId: input.orgId,
    operation: "updateOrganization",
    count: result.projectionCount,
  });

  return { organization: result.organization };
}

function assertRecentReauth(auth: ProviderAuthContext, now: Date): void {
  if (typeof auth.authTimeSeconds !== "number" || !Number.isFinite(auth.authTimeSeconds)) {
    throw createDawrError("reauth_required");
  }
  const ageSeconds = now.getTime() / 1000 - auth.authTimeSeconds;
  if (ageSeconds > REAUTH_MAX_AGE_SECONDS) {
    throw createDawrError("reauth_required");
  }
}

function queueHasActiveState(
  queue: QueueRecordSnapshot,
  projectionData: Record<string, unknown> | undefined,
  hasActiveTicketsInDb: boolean,
): boolean {
  if (hasActiveTicketsInDb) {
    return true;
  }
  const activeTicketId = queue.data["activeTicketId"];
  const activeTicketStatus = queue.data["activeTicketStatus"];
  if (
    (activeTicketId !== null && activeTicketId !== undefined) ||
    (activeTicketStatus !== null && activeTicketStatus !== undefined)
  ) {
    return true;
  }
  const isArchived = queue.data["archived"] === true;
  if (!isArchived && queue.data["status"] !== "closed") {
    return true;
  }
  if (projectionData) {
    const waiting = projectionData["waitingTicketIds"];
    if (Array.isArray(waiting) && waiting.length > 0) {
      return true;
    }
    const projActiveStatus = projectionData["activeTicketStatus"];
    if (projActiveStatus !== null && projActiveStatus !== undefined) {
      return true;
    }
    if (!isArchived && projectionData["status"] !== "closed") {
      return true;
    }
  }
  return false;
}

/**
 * Executes API-06 (`deleteOrganization`) atomically inside one transaction:
 * enforces live Admin ownership, `confirmPhrase === "DELETE"`, `auth_time <= 300s`,
 * and all Queues `closed`/`archived` with zero active Tickets; then removes all DB-04
 * memberships, clears DB-01 org mirrors while preserving immutable roles, revokes
 * pending DB-05 invites and deletes DB-06 lookups, archives DB-07 Queues, removes
 * DB-08 and DB-09, and soft-deletes DB-03 with `purgeChildrenAt = deletedAt + 30 days`.
 */
export async function executeDeleteOrganization<TDocRef>(
  deps: OrganizationServiceDeps<TDocRef>,
  authInput: ProviderAuthContext | null,
  rawData: unknown,
): Promise<DeleteOrganizationResult> {
  const auth = assertServiceProviderRole(authInput);
  const input = parseDeleteOrganizationInput(rawData);
  const now = (deps.now ?? (() => new Date()))();
  assertRecentReauth(auth, now);

  const logger = createStructuredLogger({ component: "CommandAPI" });
  const purgeAt = new Date(now.getTime() + THIRTY_DAYS_MS);

  const outcome = await deps.store.runTransaction(async (tx) => {
    const { orgRef, adminUserRef } = await readVerifiedLiveOrgAdmin(
      deps.store,
      tx,
      input.orgId,
      auth.uid,
    );

    const [queues, staffMembers, pendingInvites] = await Promise.all([
      tx.listOrgQueues(input.orgId, { includeArchived: true }),
      tx.listOrgStaffMembers(input.orgId),
      tx.listPendingOrgInvites(input.orgId),
    ]);

    const queueProjectionRefs = queues.map((q) =>
      deps.store.doc(`${PUBLIC_QUEUE_PROJECTIONS_COLLECTION}/${q.queueId}`),
    );
    const queueCodeRefs = queues.map((q) => {
      const code = q.data["fallbackCode"];
      return typeof code === "string" && code.length > 0
        ? deps.store.doc(`${QUEUE_CODES_COLLECTION}/${code}`)
        : null;
    });
    const uniqueStaffUids = [
      ...new Set(staffMembers.map((m) => m.uid).filter((uid) => uid !== auth.uid)),
    ];
    const staffUserRefs = uniqueStaffUids.map((uid) =>
      deps.store.doc(`${USERS_COLLECTION}/${uid}`),
    );
    const inviteCodeRefs = pendingInvites.map((inv) =>
      inv.inviteCode
        ? deps.store.doc(`${INVITE_CODES_COLLECTION}/${inv.inviteCode}`)
        : null,
    );

    const [
      projectionSnaps,
      queueCodeSnaps,
      activeTicketFlags,
      staffUserSnaps,
      inviteCodeSnaps,
    ] = await Promise.all([
      Promise.all(queueProjectionRefs.map((ref) => tx.get(ref))),
      Promise.all(
        queueCodeRefs.map((ref) => (ref ? tx.get(ref) : Promise.resolve(null))),
      ),
      Promise.all(
        queues.map((q) => {
          const sessionId = q.data["currentSessionId"];
          return typeof sessionId === "string" && sessionId.length > 0
            ? tx.hasActiveTicketsInSession(input.orgId, q.queueId, sessionId)
            : Promise.resolve(false);
        }),
      ),
      Promise.all(staffUserRefs.map((ref) => tx.get(ref))),
      Promise.all(
        inviteCodeRefs.map((ref) => (ref ? tx.get(ref) : Promise.resolve(null))),
      ),
    ]);

    for (let i = 0; i < queues.length; i++) {
      const queue = queues[i]!;
      const projectionSnap = projectionSnaps[i];
      const projectionData = projectionSnap?.exists ? projectionSnap.data() : undefined;
      if (queueHasActiveState(queue, projectionData, activeTicketFlags[i] ?? false)) {
        throw createDawrError("queues_not_closed");
      }
    }

    // All preconditions verified — perform atomic cleanup writes.
    for (const member of staffMembers) {
      tx.delete(deps.store.doc(`${STAFF_MEMBERS_COLLECTION}/${member.docId}`));
    }

    tx.update(adminUserRef, {
      orgId: null,
      memberRole: null,
      assignedQueueIds: [],
      updatedAt: now,
    });

    for (let i = 0; i < staffUserRefs.length; i++) {
      const snap = staffUserSnaps[i];
      if (snap?.exists && snap.data()?.["orgId"] === input.orgId) {
        tx.update(staffUserRefs[i]!, {
          orgId: null,
          memberRole: null,
          assignedQueueIds: [],
          updatedAt: now,
        });
      }
    }

    for (let i = 0; i < pendingInvites.length; i++) {
      const invite = pendingInvites[i]!;
      tx.update(deps.store.doc(`${STAFF_INVITES_COLLECTION}/${invite.inviteId}`), {
        status: "revoked",
        purgeAt,
        updatedAt: now,
      });
      if (inviteCodeRefs[i] && inviteCodeSnaps[i]?.exists) {
        tx.delete(inviteCodeRefs[i]!);
      }
    }

    let archivedQueueCount = 0;
    for (let i = 0; i < queues.length; i++) {
      const queue = queues[i]!;
      const isArchived = queue.data["archived"] === true;
      const assignedStaff = queue.data["assignedStaffUids"];
      const hasAssignedStaff =
        Array.isArray(assignedStaff) && assignedStaff.length > 0;

      if (!isArchived) {
        archivedQueueCount += 1;
        tx.update(deps.store.doc(`${QUEUES_COLLECTION}/${queue.queueId}`), {
          archived: true,
          assignedStaffUids: [],
          updatedAt: now,
        });
      } else if (hasAssignedStaff) {
        tx.update(deps.store.doc(`${QUEUES_COLLECTION}/${queue.queueId}`), {
          assignedStaffUids: [],
          updatedAt: now,
        });
      }

      if (queueCodeRefs[i] && queueCodeSnaps[i]?.exists) {
        tx.delete(queueCodeRefs[i]!);
      }
      if (projectionSnaps[i]?.exists) {
        tx.delete(queueProjectionRefs[i]!);
      }
    }

    tx.update(orgRef, {
      activeQueueCount: 0,
      staffCount: 0,
      activePrefixes: {},
      deletedAt: now,
      purgeChildrenAt: purgeAt,
      updatedAt: now,
    });

    return {
      deleted: true as const,
      removedStaffCount: staffMembers.length,
      archivedQueueCount,
    };
  });

  logger.info("organization.delete", {
    uid: auth.uid,
    orgId: input.orgId,
    operation: "deleteOrganization",
    count: outcome.archivedQueueCount,
  });

  return outcome;
}
