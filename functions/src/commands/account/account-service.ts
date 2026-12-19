import type { Auth } from "firebase-admin/auth";
import { Timestamp, type DocumentReference, type Firestore } from "firebase-admin/firestore";
import {
  createDawrError,
  createStructuredLogger,
  getCairoDateString,
  getStaffReadableUntilForCairoDate,
  toDateFromTimestampLike,
  USER_ROLES,
  type QueueStatus,
  type StructuredLogger,
  type UserRole,
} from "../../shared";
import {
  assertRecentAuth,
  computeQueueReconciliationAfterCancellations,
  toUserAccountDto,
  type CanceledTicketSummary,
  type QueueReconciliationResult,
} from "./account-domain";
import type {
  DeleteAccountInput,
  DeleteAccountResponse,
  Ev03ApproachingTurnCandidate,
  RegisterUserInput,
  RegisterUserResponse,
  UpdateUserProfileInput,
  UpdateUserProfileResponse,
} from "./types";

const USERS_COLLECTION = "users" as const;
const USER_PRIVATE_COLLECTION = "userPrivate" as const;
const ORGANIZATIONS_COLLECTION = "organizations" as const;
const STAFF_MEMBERS_COLLECTION = "staffMembers" as const;
const QUEUES_COLLECTION = "queues" as const;
const PUBLIC_QUEUE_PROJECTIONS_COLLECTION = "publicQueueProjections" as const;
const TICKETS_COLLECTION = "tickets" as const;
const DAILY_QUEUE_STATS_COLLECTION = "dailyQueueStats" as const;

const DELETED_USER_DISPLAY_LABEL = "Deleted User" as const;
const TICKET_ANONYMIZATION_BATCH_SIZE = 400 as const;
const RETENTION_365_DAYS_MS = 365 * 24 * 60 * 60 * 1000;

export interface AuthUserRecordSnapshot {
  readonly uid: string;
  readonly disabled: boolean;
  readonly customClaims: Record<string, unknown> | undefined;
  readonly tokensValidAfterTime?: string | undefined;
}

export interface AuthAdminBoundary {
  verifyIdToken(idToken: string, checkRevoked: boolean): Promise<{ readonly uid: string }>;
  getUser(uid: string): Promise<AuthUserRecordSnapshot>;
  setCustomUserClaims(uid: string, customUserClaims: Record<string, unknown>): Promise<void>;
  revokeRefreshTokens(uid: string): Promise<void>;
  deleteUser(uid: string): Promise<void>;
}

/**
 * Adapts the Firebase Admin Auth SDK into a narrow boundary interface for `AccountLifecycleService`.
 */
export function createFirebaseAuthBoundary(auth: Auth): AuthAdminBoundary {
  return {
    async verifyIdToken(idToken: string, checkRevoked: boolean) {
      const decoded = await auth.verifyIdToken(idToken, checkRevoked);
      return { uid: decoded.uid };
    },
    async getUser(uid: string) {
      const user = await auth.getUser(uid);
      return {
        uid: user.uid,
        disabled: user.disabled,
        customClaims: user.customClaims as Record<string, unknown> | undefined,
        tokensValidAfterTime: user.tokensValidAfterTime,
      };
    },
    async setCustomUserClaims(uid: string, customUserClaims: Record<string, unknown>) {
      await auth.setCustomUserClaims(uid, customUserClaims);
    },
    async revokeRefreshTokens(uid: string) {
      await auth.revokeRefreshTokens(uid);
    },
    async deleteUser(uid: string) {
      await auth.deleteUser(uid);
    },
  };
}

export interface AccountLifecycleServiceOptions {
  readonly db: Firestore;
  readonly auth: AuthAdminBoundary;
  readonly logger?: StructuredLogger;
  readonly now?: () => Date;
  readonly onApproachingTurnEligible?: (
    candidates: readonly Ev03ApproachingTurnCandidate[],
  ) => Promise<void> | void;
}

function readValidUserRole(value: unknown): UserRole | null {
  if (typeof value === "string" && USER_ROLES.includes(value as UserRole)) {
    return value as UserRole;
  }
  return null;
}

function isFirestoreAbortedError(err: unknown): boolean {
  if (typeof err !== "object" || err === null) {
    return false;
  }
  const code = (err as { code?: unknown }).code;
  return code === 10 || code === "aborted" || code === "ABORTED";
}

function buildInitialCanceledDailyStats(params: {
  readonly orgId: string;
  readonly queueId: string;
  readonly dateCairo: string;
  readonly canceledCount: number;
  readonly nowTs: Timestamp;
}): Record<string, unknown> {
  const staffReadableUntil = getStaffReadableUntilForCairoDate(params.dateCairo);
  const purgeAt = new Date(staffReadableUntil.getTime() + RETENTION_365_DAYS_MS);
  return {
    orgId: params.orgId,
    queueId: params.queueId,
    dateCairo: params.dateCairo,
    completedCount: 0,
    autoClosedCount: 0,
    missedCount: 0,
    canceledCount: params.canceledCount,
    totalWaitSeconds: 0,
    waitSampleCount: 0,
    totalValidServiceSeconds: 0,
    validServiceSampleCount: 0,
    hourlyCounts: {},
    staffReadableUntil: Timestamp.fromDate(staffReadableUntil),
    purgeAt: Timestamp.fromDate(purgeAt),
    updatedAt: params.nowTs,
  };
}

/**
 * Implements API-01 (`registerUser`), API-02 (`updateUserProfile`), and API-03 (`deleteAccount`).
 */
export class AccountLifecycleService {
  private readonly db: Firestore;
  private readonly auth: AuthAdminBoundary;
  private readonly logger: StructuredLogger;
  private readonly now: () => Date;
  private readonly onApproachingTurnEligible:
    | ((candidates: readonly Ev03ApproachingTurnCandidate[]) => Promise<void> | void)
    | undefined;

  constructor(options: AccountLifecycleServiceOptions) {
    this.db = options.db;
    this.auth = options.auth;
    this.logger =
      options.logger ?? createStructuredLogger({ component: "account-lifecycle" });
    this.now = options.now ?? (() => new Date());
    this.onApproachingTurnEligible = options.onApproachingTurnEligible;
  }

  private async verifyActiveAuthSession(
    uid: string,
    rawIdToken: string | null,
    tokenIatSeconds?: number,
  ): Promise<AuthUserRecordSnapshot> {
    if (rawIdToken !== null) {
      try {
        const decoded = await this.auth.verifyIdToken(rawIdToken, true);
        if (decoded.uid !== uid) {
          throw createDawrError("unauthenticated");
        }
      } catch (err) {
        if (err instanceof Error && "code" in err && (err as { code: unknown }).code === "unauthenticated") {
          throw err;
        }
        this.logger.warn("auth_token_verification_failed", {
          uid,
          errorCode: "unauthenticated",
        });
        throw createDawrError("unauthenticated");
      }
    }

    let userRecord: AuthUserRecordSnapshot;
    try {
      userRecord = await this.auth.getUser(uid);
    } catch {
      this.logger.warn("auth_user_missing_or_deleted", {
        uid,
        errorCode: "unauthenticated",
      });
      throw createDawrError("unauthenticated");
    }

    if (userRecord.disabled) {
      throw createDawrError("unauthenticated");
    }

    if (tokenIatSeconds !== undefined && userRecord.tokensValidAfterTime !== undefined) {
      const validAfterMs = Date.parse(userRecord.tokensValidAfterTime);
      if (!Number.isNaN(validAfterMs) && tokenIatSeconds * 1000 < validAfterMs) {
        throw createDawrError("unauthenticated");
      }
    }

    return userRecord;
  }

  private async runFirestoreTransaction<T>(
    fn: (tx: FirebaseFirestore.Transaction) => Promise<T>,
  ): Promise<T> {
    try {
      return await this.db.runTransaction(fn);
    } catch (err) {
      if (isFirestoreAbortedError(err)) {
        throw createDawrError("conflict_retry");
      }
      throw err;
    }
  }

  /**
   * API-01 (`registerUser`): creates DB-01 and DB-02 atomically and sets immutable DB-16 role claim.
   */
  async registerUser(
    uid: string,
    rawIdToken: string | null,
    callerTokenRole: unknown,
    input: RegisterUserInput,
    tokenIatSeconds?: number,
  ): Promise<RegisterUserResponse> {
    const authUser = await this.verifyActiveAuthSession(uid, rawIdToken, tokenIatSeconds);
    const claimRole = readValidUserRole(authUser.customClaims?.["role"]);
    const nowDate = this.now();
    const nowTs = Timestamp.fromDate(nowDate);

    const txResult = await this.runFirestoreTransaction(async (tx) => {
      const userRef = this.db.doc(`${USERS_COLLECTION}/${uid}`);
      const privateRef = this.db.doc(`${USER_PRIVATE_COLLECTION}/${uid}`);
      const [userSnap, privateSnap] = await Promise.all([
        tx.get(userRef),
        tx.get(privateRef),
      ]);

      if (userSnap.exists) {
        const userData = userSnap.data()!;
        const existingRole = readValidUserRole(userData["role"]);
        if (existingRole === null) {
          throw createDawrError("internal_error", {
            message: "Stored user account has invalid role.",
          });
        }
        if (existingRole !== input.role) {
          throw createDawrError("role_immutable");
        }

        // Preserve existing DB-01 profile on same-role retry; repair DB-02 only if missing.
        if (!privateSnap.exists) {
          const hasFcmToken = input.fcmToken !== null;
          tx.set(privateRef, {
            uid,
            fcmToken: input.fcmToken,
            updatedAt: nowTs,
          });
          if (userData["hasFcmToken"] !== hasFcmToken) {
            tx.update(userRef, { hasFcmToken, updatedAt: nowTs });
            return {
              userData: { ...userData, hasFcmToken, updatedAt: nowTs },
              winningRole: existingRole,
              existedBefore: true,
            };
          }
        }

        return {
          userData,
          winningRole: existingRole,
          existedBefore: true,
        };
      }

      if (claimRole !== null && claimRole !== input.role) {
        throw createDawrError("role_immutable");
      }

      const newUserDoc: Record<string, unknown> = {
        uid,
        role: input.role,
        displayName: input.displayName,
        language: input.language,
        orgId: null,
        memberRole: null,
        assignedQueueIds: [],
        hasFcmToken: input.fcmToken !== null,
        lastJoinAt: null,
        createdAt: nowTs,
        updatedAt: nowTs,
      };
      tx.set(userRef, newUserDoc);
      tx.set(privateRef, {
        uid,
        fcmToken: input.fcmToken,
        updatedAt: nowTs,
      });

      return {
        userData: newUserDoc,
        winningRole: input.role,
        existedBefore: false,
      };
    });

    let claimsNewlyWritten = false;
    if (claimRole !== txResult.winningRole) {
      await this.auth.setCustomUserClaims(uid, {
        ...(authUser.customClaims ?? {}),
        role: txResult.winningRole,
      });
      claimsNewlyWritten = true;
    }

    const requiresTokenRefresh =
      claimsNewlyWritten ||
      (!txResult.existedBefore && callerTokenRole !== txResult.winningRole);

    this.logger.info("register_user_completed", {
      uid,
      operation: "registerUser",
      status: txResult.existedBefore ? "idempotent" : "created",
    });

    return {
      user: toUserAccountDto(txResult.userData),
      requiresTokenRefresh,
    };
  }

  /**
   * API-02 (`updateUserProfile`): partial update preserving omitted fields and mirroring
   * displayName onto DB-04 (Staff) or active DB-10 Tickets (Customer).
   */
  async updateUserProfile(
    uid: string,
    callerRole: UserRole,
    input: UpdateUserProfileInput,
  ): Promise<UpdateUserProfileResponse> {
    const nowTs = Timestamp.fromDate(this.now());

    const updatedUserData = await this.runFirestoreTransaction(async (tx) => {
      const userRef = this.db.doc(`${USERS_COLLECTION}/${uid}`);
      const userSnap = await tx.get(userRef);
      if (!userSnap.exists) {
        throw createDawrError("not_found", {
          message: "User profile not found.",
        });
      }

      const userData = userSnap.data()!;
      if (userData["role"] !== callerRole) {
        throw createDawrError("forbidden_role");
      }

      let staffRef: DocumentReference | null = null;
      let staffExists = false;
      let activeTicketRefs: DocumentReference[] = [];

      if (input.displayName !== undefined) {
        if (
          callerRole === "service_provider" &&
          userData["memberRole"] === "staff" &&
          typeof userData["orgId"] === "string" &&
          userData["orgId"].length > 0
        ) {
          staffRef = this.db.doc(
            `${STAFF_MEMBERS_COLLECTION}/${userData["orgId"]}_${uid}`,
          );
          const staffSnap = await tx.get(staffRef);
          staffExists = staffSnap.exists;
        } else if (callerRole === "customer") {
          const activeTicketsSnap = await tx.get(
            this.db
              .collection(TICKETS_COLLECTION)
              .where("customerUid", "==", uid)
              .where("status", "in", ["waiting", "called", "serving"]),
          );
          activeTicketRefs = activeTicketsSnap.docs.map((doc) => doc.ref);
        }
      }

      const userUpdates: Record<string, unknown> = {
        updatedAt: nowTs,
      };
      if (input.displayName !== undefined) {
        userUpdates["displayName"] = input.displayName;
      }
      if (input.language !== undefined) {
        userUpdates["language"] = input.language;
      }
      if (input.fcmToken.present) {
        userUpdates["hasFcmToken"] = input.fcmToken.value !== null;
      }

      tx.update(userRef, userUpdates);

      if (input.fcmToken.present) {
        const privateRef = this.db.doc(`${USER_PRIVATE_COLLECTION}/${uid}`);
        tx.set(privateRef, {
          uid,
          fcmToken: input.fcmToken.value,
          updatedAt: nowTs,
        });
      }

      if (input.displayName !== undefined) {
        if (staffRef !== null && staffExists) {
          tx.update(staffRef, {
            displayName: input.displayName,
            updatedAt: nowTs,
          });
        }
        for (const ticketRef of activeTicketRefs) {
          tx.update(ticketRef, {
            displayLabel: input.displayName,
          });
        }
      }

      return { ...userData, ...userUpdates };
    });

    this.logger.info("update_user_profile_completed", {
      uid,
      operation: "updateUserProfile",
    });

    return {
      user: toUserAccountDto(updatedUserData),
    };
  }

  /**
   * API-03 (`deleteAccount`): enforces DELETE + auth_time <= 300s + org_must_be_deleted,
   * cancels active turns or detaches Staff atomically, scrubs Tickets in batches of 400,
   * revokes refresh tokens, and deletes Firebase Auth user last.
   */
  async deleteAccount(
    uid: string,
    rawIdToken: string | null,
    callerRole: UserRole,
    authTimeSeconds: unknown,
    tokenIatSeconds: number | undefined,
    input: DeleteAccountInput,
  ): Promise<DeleteAccountResponse> {
    await this.verifyActiveAuthSession(uid, rawIdToken, tokenIatSeconds);

    // Confirm phrase is already validated by caller via parseDeleteAccountInput;
    // keep explicit runtime guard so direct callers cannot bypass it.
    if (input.confirmPhrase !== "DELETE") {
      throw createDawrError("invalid_input", {
        message: 'confirmPhrase must equal "DELETE".',
        params: { field: "confirmPhrase" },
      });
    }

    const nowDate = this.now();
    assertRecentAuth(authTimeSeconds, nowDate);
    const nowTs = Timestamp.fromDate(nowDate);
    const oneYearLaterTs = Timestamp.fromDate(
      new Date(nowDate.getTime() + RETENTION_365_DAYS_MS),
    );

    const phase1Result = await this.runFirestoreTransaction(async (tx) => {
      const userRef = this.db.doc(`${USERS_COLLECTION}/${uid}`);
      const privateRef = this.db.doc(`${USER_PRIVATE_COLLECTION}/${uid}`);
      const userSnap = await tx.get(userRef);
      const userData = userSnap.exists ? userSnap.data()! : null;

      if (userData !== null && userData["role"] !== callerRole) {
        throw createDawrError("forbidden_role");
      }

      if (callerRole === "service_provider") {
        return this.executeProviderPhase1(
          tx,
          uid,
          userRef,
          privateRef,
          userData,
          nowTs,
        );
      }

      return this.executeCustomerPhase1(
        tx,
        uid,
        userRef,
        privateRef,
        userData !== null,
        nowDate,
        nowTs,
        oneYearLaterTs,
      );
    });

    if (
      phase1Result.ev03Candidates.length > 0 &&
      this.onApproachingTurnEligible !== undefined
    ) {
      try {
        await this.onApproachingTurnEligible(phase1Result.ev03Candidates);
      } catch (err) {
        this.logger.warn(
          "ev03_handoff_hook_failed",
          { uid, operation: "deleteAccount", count: phase1Result.ev03Candidates.length },
          err instanceof Error ? err.message : "EV-03 hook failure",
        );
      }
    }

    const scrubbedCount = await this.anonymizeRemainingCustomerTickets(uid);

    await this.auth.revokeRefreshTokens(uid);
    await this.auth.deleteUser(uid);

    this.logger.info("delete_account_completed", {
      uid,
      operation: "deleteAccount",
      count: phase1Result.canceledTicketIds.length + scrubbedCount,
    });

    return {
      deleted: true,
      canceledTicketIds: phase1Result.canceledTicketIds,
    };
  }

  private async executeProviderPhase1(
    tx: FirebaseFirestore.Transaction,
    uid: string,
    userRef: DocumentReference,
    privateRef: DocumentReference,
    userData: Record<string, unknown> | null,
    nowTs: Timestamp,
  ): Promise<{
    readonly canceledTicketIds: string[];
    readonly ev03Candidates: Ev03ApproachingTurnCandidate[];
  }> {
    const ownedOrgsQuery = this.db
      .collection(ORGANIZATIONS_COLLECTION)
      .where("adminUid", "==", uid);
    const staffQuery = this.db
      .collection(STAFF_MEMBERS_COLLECTION)
      .where("uid", "==", uid);
    const assignedQueuesQuery = this.db
      .collection(QUEUES_COLLECTION)
      .where("assignedStaffUids", "array-contains", uid);

    const [ownedOrgsSnap, staffQuerySnap, assignedQueuesSnap] = await Promise.all([
      tx.get(ownedOrgsQuery),
      tx.get(staffQuery),
      tx.get(assignedQueuesQuery),
    ]);

    const userOrgId =
      userData !== null && typeof userData["orgId"] === "string" && userData["orgId"].length > 0
        ? userData["orgId"]
        : null;

    const orgIdsToRead = new Set<string>();
    if (userOrgId !== null) {
      orgIdsToRead.add(userOrgId);
    }
    for (const staffDoc of staffQuerySnap.docs) {
      const orgId = staffDoc.data()["orgId"];
      if (typeof orgId === "string" && orgId.length > 0) {
        orgIdsToRead.add(orgId);
      }
    }

    const extraStaffRef =
      userOrgId !== null &&
      userData?.["memberRole"] === "staff" &&
      !staffQuerySnap.docs.some((d) => d.id === `${userOrgId}_${uid}`)
        ? this.db.doc(`${STAFF_MEMBERS_COLLECTION}/${userOrgId}_${uid}`)
        : null;

    const [orgSnaps, extraStaffSnap] = await Promise.all([
      Promise.all(
        [...orgIdsToRead].map((orgId) =>
          tx.get(this.db.doc(`${ORGANIZATIONS_COLLECTION}/${orgId}`)),
        ),
      ),
      extraStaffRef !== null ? tx.get(extraStaffRef) : Promise.resolve(null),
    ]);

    for (const orgSnap of ownedOrgsSnap.docs) {
      if (orgSnap.data()["deletedAt"] === null) {
        throw createDawrError("org_must_be_deleted");
      }
    }
    for (const orgSnap of orgSnaps) {
      if (orgSnap.exists) {
        const orgData = orgSnap.data()!;
        if (orgData["adminUid"] === uid && orgData["deletedAt"] === null) {
          throw createDawrError("org_must_be_deleted");
        }
      }
    }

    // Write phase: detach Staff memberships, decrement active Org staffCount, strip Queue assignments.
    const orgSnapById = new Map<string, FirebaseFirestore.DocumentSnapshot>();
    for (const orgSnap of orgSnaps) {
      orgSnapById.set(orgSnap.id, orgSnap);
    }

    const staffDocsToDelete: FirebaseFirestore.DocumentSnapshot[] = [
      ...staffQuerySnap.docs,
    ];
    if (extraStaffSnap !== null && extraStaffSnap.exists) {
      staffDocsToDelete.push(extraStaffSnap);
    }

    const orgStaffDecrementCounts = new Map<string, number>();
    for (const staffDoc of staffDocsToDelete) {
      tx.delete(staffDoc.ref);
      const orgId = staffDoc.data()?.["orgId"];
      if (typeof orgId === "string" && orgId.length > 0) {
        orgStaffDecrementCounts.set(orgId, (orgStaffDecrementCounts.get(orgId) ?? 0) + 1);
      }
    }

    for (const [orgId, decrementBy] of orgStaffDecrementCounts.entries()) {
      const orgSnap = orgSnapById.get(orgId);
      if (orgSnap?.exists) {
        const orgData = orgSnap.data()!;
        if (orgData["deletedAt"] === null) {
          const currentStaffCount =
            typeof orgData["staffCount"] === "number" ? orgData["staffCount"] : 0;
          tx.update(orgSnap.ref, {
            staffCount: Math.max(0, currentStaffCount - decrementBy),
            updatedAt: nowTs,
          });
        }
      }
    }

    for (const queueDoc of assignedQueuesSnap.docs) {
      const rawAssigned = queueDoc.data()["assignedStaffUids"];
      const filtered = Array.isArray(rawAssigned)
        ? rawAssigned.filter((entry): entry is string => entry !== uid)
        : [];
      tx.update(queueDoc.ref, {
        assignedStaffUids: filtered,
        updatedAt: nowTs,
      });
    }

    if (userData !== null) {
      tx.delete(userRef);
    }
    tx.delete(privateRef);

    return {
      canceledTicketIds: [],
      ev03Candidates: [],
    };
  }

  private async executeCustomerPhase1(
    tx: FirebaseFirestore.Transaction,
    uid: string,
    userRef: DocumentReference,
    privateRef: DocumentReference,
    userDocExists: boolean,
    nowDate: Date,
    nowTs: Timestamp,
    oneYearLaterTs: Timestamp,
  ): Promise<{
    readonly canceledTicketIds: string[];
    readonly ev03Candidates: Ev03ApproachingTurnCandidate[];
  }> {
    const activeTicketsSnap = await tx.get(
      this.db
        .collection(TICKETS_COLLECTION)
        .where("customerUid", "==", uid)
        .where("status", "in", ["waiting", "called"]),
    );

    interface TicketToCancel {
      readonly ref: DocumentReference;
      readonly ticketId: string;
      readonly queueId: string;
      readonly orgId: string;
      readonly sessionId: string | null;
      readonly statsDateCairo: string;
    }

    const ticketsToCancel: TicketToCancel[] = activeTicketsSnap.docs.map((doc) => {
      const data = doc.data();
      const rawStatsDate = data["statsDateCairo"];
      const joinedAt = toDateFromTimestampLike(data["joinedAt"]) ?? nowDate;
      const statsDateCairo =
        typeof rawStatsDate === "string" && /^\d{4}-\d{2}-\d{2}$/.test(rawStatsDate)
          ? rawStatsDate
          : getCairoDateString(joinedAt);
      return {
        ref: doc.ref,
        ticketId: doc.id,
        queueId: String(data["queueId"] ?? ""),
        orgId: String(data["orgId"] ?? ""),
        sessionId: typeof data["sessionId"] === "string" ? data["sessionId"] : null,
        statsDateCairo,
      };
    });

    const ticketsByQueueId = new Map<string, TicketToCancel[]>();
    const statsDeltaByDocId = new Map<
      string,
      { readonly queueId: string; readonly orgId: string; readonly dateCairo: string; delta: number }
    >();

    for (const item of ticketsToCancel) {
      if (item.queueId.length === 0) {
        continue;
      }
      const list = ticketsByQueueId.get(item.queueId) ?? [];
      list.push(item);
      ticketsByQueueId.set(item.queueId, list);

      const statsDocId = `${item.queueId}_${item.statsDateCairo}`;
      const existingStatsEntry = statsDeltaByDocId.get(statsDocId);
      if (existingStatsEntry !== undefined) {
        existingStatsEntry.delta += 1;
      } else {
        statsDeltaByDocId.set(statsDocId, {
          queueId: item.queueId,
          orgId: item.orgId,
          dateCairo: item.statsDateCairo,
          delta: 1,
        });
      }
    }

    const queueIds = [...ticketsByQueueId.keys()];
    const statsDocIds = [...statsDeltaByDocId.keys()];

    const [queueSnaps, projectionSnaps, statsSnaps] = await Promise.all([
      Promise.all(
        queueIds.map((qId) => tx.get(this.db.doc(`${QUEUES_COLLECTION}/${qId}`))),
      ),
      Promise.all(
        queueIds.map((qId) =>
          tx.get(this.db.doc(`${PUBLIC_QUEUE_PROJECTIONS_COLLECTION}/${qId}`)),
        ),
      ),
      Promise.all(
        statsDocIds.map((sId) =>
          tx.get(this.db.doc(`${DAILY_QUEUE_STATS_COLLECTION}/${sId}`)),
        ),
      ),
    ]);

    const reconciliations = new Map<string, QueueReconciliationResult>();
    const candidatePeopleAheadByTicketId = new Map<string, number>();

    for (let i = 0; i < queueIds.length; i++) {
      const queueId = queueIds[i]!;
      const queueSnap = queueSnaps[i]!;
      const projectionSnap = projectionSnaps[i]!;
      const queueData = queueSnap.exists ? queueSnap.data()! : null;
      const projectionData = projectionSnap.exists ? projectionSnap.data()! : null;
      const queueCancellations: CanceledTicketSummary[] = (
        ticketsByQueueId.get(queueId) ?? []
      ).map((t) => ({
        ticketId: t.ticketId,
        sessionId: t.sessionId,
      }));

      if (queueData === null && projectionData === null) {
        continue;
      }

      const rawStatus = (queueData?.["status"] ??
        projectionData?.["status"] ??
        "open") as QueueStatus;
      const currentSessionId =
        typeof queueData?.["currentSessionId"] === "string"
          ? queueData["currentSessionId"]
          : typeof projectionData?.["sessionId"] === "string"
            ? projectionData["sessionId"]
            : null;
      const countedSessionTickets =
        typeof queueData?.["countedSessionTickets"] === "number"
          ? queueData["countedSessionTickets"]
          : typeof projectionData?.["countedSessionTickets"] === "number"
            ? projectionData["countedSessionTickets"]
            : 0;
      const activeTicketId =
        typeof queueData?.["activeTicketId"] === "string"
          ? queueData["activeTicketId"]
          : null;
      const activeTicketNumber =
        typeof queueData?.["activeTicketNumber"] === "string"
          ? queueData["activeTicketNumber"]
          : typeof projectionData?.["nowServingNumber"] === "string"
            ? projectionData["nowServingNumber"]
            : null;
      const activeTicketStatus =
        typeof queueData?.["activeTicketStatus"] === "string"
          ? queueData["activeTicketStatus"]
          : typeof projectionData?.["activeTicketStatus"] === "string"
            ? projectionData["activeTicketStatus"]
            : null;
      const waitingTicketIds = Array.isArray(projectionData?.["waitingTicketIds"])
        ? (projectionData["waitingTicketIds"] as unknown[]).filter(
            (id): id is string => typeof id === "string",
          )
        : [];
      const alertThreshold =
        typeof queueData?.["alertThreshold"] === "number"
          ? queueData["alertThreshold"]
          : 2;

      const rec = computeQueueReconciliationAfterCancellations({
        queueStatus: rawStatus,
        currentSessionId,
        countedSessionTickets,
        activeTicketId,
        activeTicketNumber,
        activeTicketStatus,
        waitingTicketIds,
        alertThreshold,
        canceledTickets: queueCancellations,
      });
      reconciliations.set(queueId, rec);

      for (const candidate of rec.ev03CandidateIdsWithPeopleAhead) {
        candidatePeopleAheadByTicketId.set(candidate.ticketId, candidate.peopleAhead);
      }
    }

    const candidateTicketIds = [...candidatePeopleAheadByTicketId.keys()];
    const candidateSnaps = await Promise.all(
      candidateTicketIds.map((tId) => tx.get(this.db.doc(`${TICKETS_COLLECTION}/${tId}`))),
    );

    // Write phase
    for (const ticket of ticketsToCancel) {
      tx.update(ticket.ref, {
        status: "canceled",
        finalizedAt: nowTs,
        purgeAt: oneYearLaterTs,
        callNonce: null,
        customerUid: null,
        displayLabel: DELETED_USER_DISPLAY_LABEL,
      });
    }

    for (let i = 0; i < queueIds.length; i++) {
      const queueId = queueIds[i]!;
      const rec = reconciliations.get(queueId);
      if (rec === undefined) {
        continue;
      }
      const queueSnap = queueSnaps[i]!;
      const projectionSnap = projectionSnaps[i]!;

      if (queueSnap.exists) {
        tx.update(queueSnap.ref, {
          status: rec.nextStatus,
          activeTicketId: rec.nextActiveTicketId,
          activeTicketNumber: rec.nextActiveTicketNumber,
          activeTicketStatus: rec.nextActiveTicketStatus,
          countedSessionTickets: rec.nextCountedSessionTickets,
          updatedAt: nowTs,
        });
      }
      if (projectionSnap.exists) {
        tx.update(projectionSnap.ref, {
          status: rec.nextStatus,
          waitingTicketIds: rec.nextWaitingTicketIds,
          nowServingNumber: rec.nextActiveTicketNumber,
          activeTicketStatus: rec.nextActiveTicketStatus,
          countedSessionTickets: rec.nextCountedSessionTickets,
          updatedAt: nowTs,
        });
      }
    }

    for (let i = 0; i < statsDocIds.length; i++) {
      const statsDocId = statsDocIds[i]!;
      const statsSnap = statsSnaps[i]!;
      const statsMeta = statsDeltaByDocId.get(statsDocId)!;

      if (statsSnap.exists) {
        const existingCanceled =
          typeof statsSnap.data()?.["canceledCount"] === "number"
            ? (statsSnap.data()?.["canceledCount"] as number)
            : 0;
        tx.update(statsSnap.ref, {
          canceledCount: existingCanceled + statsMeta.delta,
          updatedAt: nowTs,
        });
      } else {
        tx.set(
          statsSnap.ref,
          buildInitialCanceledDailyStats({
            orgId: statsMeta.orgId,
            queueId: statsMeta.queueId,
            dateCairo: statsMeta.dateCairo,
            canceledCount: statsMeta.delta,
            nowTs,
          }),
        );
      }
    }

    const ev03Candidates: Ev03ApproachingTurnCandidate[] = [];
    for (const candidateSnap of candidateSnaps) {
      if (!candidateSnap.exists) {
        continue;
      }
      const data = candidateSnap.data()!;
      const candidateCustomerUid = data["customerUid"];
      if (
        data["status"] !== "waiting" ||
        data["isWalkIn"] === true ||
        typeof candidateCustomerUid !== "string" ||
        candidateCustomerUid.length === 0 ||
        candidateCustomerUid === uid ||
        data["approachingAlertSent"] !== false
      ) {
        continue;
      }
      const peopleAhead = candidatePeopleAheadByTicketId.get(candidateSnap.id);
      if (peopleAhead === undefined) {
        continue;
      }
      tx.update(candidateSnap.ref, { approachingAlertSent: true });
      ev03Candidates.push({
        ticketId: candidateSnap.id,
        queueId: String(data["queueId"] ?? ""),
        orgId: String(data["orgId"] ?? ""),
        customerUid: candidateCustomerUid,
        ticketNumber: String(data["ticketNumber"] ?? ""),
        peopleAhead,
      });
    }

    if (userDocExists) {
      tx.delete(userRef);
    }
    tx.delete(privateRef);

    return {
      canceledTicketIds: ticketsToCancel.map((t) => t.ticketId),
      ev03Candidates,
    };
  }

  private async anonymizeRemainingCustomerTickets(uid: string): Promise<number> {
    let totalScrubbed = 0;
    while (true) {
      const snap = await this.db
        .collection(TICKETS_COLLECTION)
        .where("customerUid", "==", uid)
        .limit(TICKET_ANONYMIZATION_BATCH_SIZE)
        .get();
      if (snap.empty) {
        break;
      }
      const batch = this.db.batch();
      for (const doc of snap.docs) {
        batch.update(doc.ref, {
          customerUid: null,
          displayLabel: DELETED_USER_DISPLAY_LABEL,
        });
      }
      await batch.commit();
      totalScrubbed += snap.size;
    }
    return totalScrubbed;
  }
}
