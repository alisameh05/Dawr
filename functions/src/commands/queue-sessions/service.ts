import {
  FieldValue,
  GrpcStatus,
  Timestamp,
  type DocumentData,
  type DocumentReference,
  type DocumentSnapshot,
  type Firestore,
  type Query,
  type Transaction,
} from "firebase-admin/firestore";
import { HttpsError } from "firebase-functions/v2/https";
import type { FcmMessagingLike } from "../../integrations";
import {
  createDawrError,
  createStructuredLogger,
  getCairoDateString,
  getCairoDateTimeInfo,
  prepareIdempotencyKey,
  QUEUE_STATUSES,
  toIsoUtcString,
  type QueueStatus,
  type StructuredLogger,
  type TicketStatus,
} from "../../shared";
import { formatTicketNumber, requireJoinable } from "../queue-join/domain";
import { buildInitialCanceledDailyStats } from "../ticket-cancellation/service";
import {
  createQueueSessionAlertDispatcher,
  type SessionAlertTicketCandidate,
} from "./alerts";
import {
  readAddWalkInInput,
  readTransitionQueueStatusInput,
  resolveQueueTransition,
} from "./domain";

export const CLOSE_CANCEL_BATCH_LIMIT = 400 as const;
const MAX_TX_TOTAL_WRITES = 450 as const;
const RETENTION_365_DAYS_MS = 365 * 24 * 60 * 60 * 1000;
const READ_CHUNK_SIZE = 400 as const;

export interface QueueSessionCaller {
  readonly uid: string;
  readonly role: unknown;
}

export interface QueueSessionsServiceDeps {
  readonly db: Firestore;
  readonly now?: () => Date;
  readonly logger?: StructuredLogger;
  readonly messaging?: FcmMessagingLike;
}

export interface WalkInTicketWire {
  readonly ticketId: string;
  readonly queueId: string;
  readonly orgId: string;
  readonly sessionId: string;
  readonly orgNameAr: string | null;
  readonly orgNameEn: string | null;
  readonly queueNameAr: string | null;
  readonly queueNameEn: string | null;
  readonly ticketNumber: string;
  readonly sequenceNumber: number;
  readonly isWalkIn: true;
  readonly customerUid: null;
  readonly displayLabel: string | null;
  readonly status: "waiting";
  readonly joinedAt: string;
  readonly calledAt: null;
  readonly graceExpiresAt: null;
  readonly servingStartedAt: null;
  readonly completedAt: null;
  readonly finalizedAt: null;
  readonly waitDurationSeconds: null;
  readonly serviceDurationSeconds: null;
  readonly reviewed: false;
}

export interface AddWalkInTicketResponse {
  readonly ticket: WalkInTicketWire;
}

export interface TransitionQueueStatusResponse {
  readonly queueId: string;
  readonly status: QueueStatus;
  readonly sessionId: string | null;
  readonly canceledTicketCount: number;
  readonly updatedAt: string;
}

interface OrganizationRecord {
  readonly adminUid: string;
  readonly deletedAt: Timestamp | null;
  readonly nameAr: string | null;
  readonly nameEn: string | null;
}

interface StaffMemberRecord {
  readonly orgId: string;
  readonly uid: string;
  readonly memberRole: string;
  readonly assignedQueueIds: readonly string[];
}

interface QueueRecord {
  readonly queueId: string;
  readonly orgId: string;
  readonly nameAr: string | null;
  readonly nameEn: string | null;
  readonly prefix: string;
  readonly status: QueueStatus;
  readonly archived: boolean;
  readonly currentSessionId: string | null;
  readonly capacityCap: number | null;
  readonly lastSequenceNumber: number;
  readonly countedSessionTickets: number;
  readonly activeTicketId: string | null;
  readonly activeTicketNumber: string | null;
  readonly activeTicketStatus: "called" | "serving" | null;
}

interface ProjectionRecord {
  readonly waitingTicketIds: readonly string[];
}

interface AuthorizedContext {
  readonly org: OrganizationRecord;
  readonly queueRef: DocumentReference;
  readonly queue: QueueRecord;
  readonly projectionRef: DocumentReference;
  readonly projection: ProjectionRecord;
}

interface CanceledTicketCandidate {
  readonly ref: DocumentReference;
  readonly id: string;
  readonly data: DocumentData;
  readonly statsDateCairo: string;
}

function readNullableString(value: unknown): string | null {
  return typeof value === "string" ? value : null;
}

function toAlertCandidate(
  ticketId: string,
  queueId: string,
  data: DocumentData,
  queueNames: { readonly nameAr: string | null; readonly nameEn: string | null },
): SessionAlertTicketCandidate | null {
  if (
    data["isWalkIn"] !== false ||
    typeof data["customerUid"] !== "string" ||
    data["customerUid"].trim().length === 0 ||
    typeof data["ticketNumber"] !== "string"
  ) {
    return null;
  }
  return {
    ticketId,
    queueId,
    ticketNumber: data["ticketNumber"],
    customerUid: data["customerUid"],
    queueNameAr: queueNames.nameAr,
    queueNameEn: queueNames.nameEn,
  };
}

function toWalkInTicketWire(
  doc: {
    readonly ticketId: string;
    readonly queueId: string;
    readonly orgId: string;
    readonly sessionId: string;
    readonly orgNameAr: string | null;
    readonly orgNameEn: string | null;
    readonly queueNameAr: string | null;
    readonly queueNameEn: string | null;
    readonly ticketNumber: string;
    readonly sequenceNumber: number;
    readonly displayLabel: string | null;
  },
  now: Date,
): WalkInTicketWire {
  return {
    ticketId: doc.ticketId,
    queueId: doc.queueId,
    orgId: doc.orgId,
    sessionId: doc.sessionId,
    orgNameAr: doc.orgNameAr,
    orgNameEn: doc.orgNameEn,
    queueNameAr: doc.queueNameAr,
    queueNameEn: doc.queueNameEn,
    ticketNumber: doc.ticketNumber,
    sequenceNumber: doc.sequenceNumber,
    isWalkIn: true,
    customerUid: null,
    displayLabel: doc.displayLabel,
    status: "waiting",
    joinedAt: toIsoUtcString(now),
    calledAt: null,
    graceExpiresAt: null,
    servingStartedAt: null,
    completedAt: null,
    finalizedAt: null,
    waitDurationSeconds: null,
    serviceDurationSeconds: null,
    reviewed: false,
  };
}

function isCancelableStatus(status: unknown): status is "waiting" | "called" {
  return status === "waiting" || status === "called";
}

function buildQr23Query(
  db: Firestore,
  orgId: string,
  queueId: string,
  sessionId: string,
  statuses: readonly TicketStatus[],
  limit: number,
): Query {
  return db
    .collection("tickets")
    .where("orgId", "==", orgId)
    .where("queueId", "==", queueId)
    .where("sessionId", "==", sessionId)
    .where("status", "in", statuses)
    .orderBy("sequenceNumber", "asc")
    .limit(limit);
}

function partitionCancelableBatch(
  docs: readonly { readonly id: string; readonly ref: DocumentReference; readonly data: DocumentData }[],
  orgId: string,
  queueId: string,
  sessionId: string,
  fallbackDateCairo: string,
  reservedWrites: number,
): {
  readonly eligible: CanceledTicketCandidate[];
  readonly dayCounts: Map<string, number>;
} {
  const eligible: CanceledTicketCandidate[] = [];
  const dayCounts = new Map<string, number>();

  for (const doc of docs) {
    const data = doc.data;
    if (
      !isCancelableStatus(data["status"]) ||
      data["orgId"] !== orgId ||
      data["queueId"] !== queueId ||
      data["sessionId"] !== sessionId
    ) {
      continue;
    }
    if (eligible.length >= CLOSE_CANCEL_BATCH_LIMIT) {
      break;
    }
    const statsDateCairo =
      typeof data["statsDateCairo"] === "string" && data["statsDateCairo"].length > 0
        ? data["statsDateCairo"]
        : fallbackDateCairo;
    const nextUniqueDays = dayCounts.has(statsDateCairo)
      ? dayCounts.size
      : dayCounts.size + 1;
    if (reservedWrites + eligible.length + 1 + nextUniqueDays > MAX_TX_TOTAL_WRITES) {
      break;
    }
    dayCounts.set(statsDateCairo, (dayCounts.get(statsDateCairo) ?? 0) + 1);
    eligible.push({
      ref: doc.ref,
      id: doc.id,
      data,
      statsDateCairo,
    });
  }

  return { eligible, dayCounts };
}

async function applyCancelChunkInTransaction(params: {
  readonly db: Firestore;
  readonly tx: Transaction;
  readonly docs: readonly { readonly id: string; readonly ref: DocumentReference; readonly data: DocumentData }[];
  readonly orgId: string;
  readonly queueId: string;
  readonly sessionId: string;
  readonly queueNames: { readonly nameAr: string | null; readonly nameEn: string | null };
  readonly fallbackDateCairo: string;
  readonly reservedWrites: number;
  readonly updatedAt: Timestamp;
}): Promise<{
  readonly canceledCount: number;
  readonly alerts: SessionAlertTicketCandidate[];
}> {
  const {
    db,
    tx,
    docs,
    orgId,
    queueId,
    sessionId,
    queueNames,
    fallbackDateCairo,
    reservedWrites,
    updatedAt,
  } = params;
  const { eligible, dayCounts } = partitionCancelableBatch(
    docs,
    orgId,
    queueId,
    sessionId,
    fallbackDateCairo,
    reservedWrites,
  );
  if (eligible.length === 0) {
    return { canceledCount: 0, alerts: [] };
  }

  const statsEntries = [...dayCounts.entries()].map(([day, count]) => ({
    day,
    count,
    ref: db.doc(`dailyQueueStats/${queueId}_${day}`),
  }));
  const statsSnaps: DocumentSnapshot[] = await tx.getAll(...statsEntries.map((entry) => entry.ref));
  const purgeAt = Timestamp.fromMillis(updatedAt.toMillis() + RETENTION_365_DAYS_MS);
  const alerts: SessionAlertTicketCandidate[] = [];

  for (const item of eligible) {
    tx.update(item.ref, {
      status: "canceled",
      callNonce: null,
      graceExpiresAt: null,
      finalizedAt: updatedAt,
      purgeAt,
    });
    const candidate = toAlertCandidate(item.id, queueId, item.data, queueNames);
    if (candidate !== null) {
      alerts.push(candidate);
    }
  }

  for (const [index, entry] of statsEntries.entries()) {
    const snap = statsSnaps[index];
    if (snap?.exists === true) {
      tx.update(entry.ref, {
        canceledCount: FieldValue.increment(entry.count),
        updatedAt,
      });
    } else {
      tx.create(
        entry.ref,
        buildInitialCanceledDailyStats({
          orgId,
          queueId,
          dateCairo: entry.day,
          canceledCount: entry.count,
          updatedAt,
        }),
      );
    }
  }

  return { canceledCount: eligible.length, alerts };
}

export class QueueSessionsService {
  private readonly db: Firestore;
  private readonly now: () => Date;
  private readonly logger: StructuredLogger;
  private readonly alertDispatcher: ReturnType<typeof createQueueSessionAlertDispatcher>;

  constructor(deps: QueueSessionsServiceDeps) {
    this.db = deps.db;
    this.now = deps.now ?? (() => new Date());
    this.logger = deps.logger ?? createStructuredLogger({ component: "command-api-queue-sessions" });
    this.alertDispatcher = createQueueSessionAlertDispatcher({
      db: deps.db,
      messaging: deps.messaging,
      logger: this.logger,
    });
  }

  async addWalkInTicket(
    caller: QueueSessionCaller | null,
    rawData: unknown,
  ): Promise<AddWalkInTicketResponse> {
    const uid = this.requireProvider(caller);
    const input = readAddWalkInInput(rawData);
    const ticketRef = this.db.collection("tickets").doc();

    return this.runMapped("addWalkInTicket", () =>
      this.db.runTransaction(async (tx) => {
        const { org, queueRef, queue, projectionRef, projection } =
          await this.loadAuthorizedContext(tx, uid, input.orgId, input.queueId);
        const now = this.now();

        const idempotency = await prepareIdempotencyKey<
          DocumentReference,
          AddWalkInTicketResponse
        >(this.db, tx, {
          uid,
          requestId: input.requestId,
          operation: "addWalkInTicket",
          now,
        });

        if (idempotency.replayed) {
          const snapshotTicket = idempotency.responseSnapshot.ticket;
          if (
            snapshotTicket?.orgId !== input.orgId ||
            snapshotTicket?.queueId !== input.queueId
          ) {
            throw createDawrError("invalid_input", {
              message: "Idempotency key cannot be reused for a different Queue or Organization.",
              params: { field: "requestId" },
            });
          }
          return idempotency.responseSnapshot;
        }

        // Reuse merged admission rules (status, capacityCap, active sessionId).
        const sessionId = requireJoinable(queue, undefined, 0, null, now);
        const sequenceNumber = queue.lastSequenceNumber + 1;
        const countedSessionTickets = queue.countedSessionTickets + 1;
        const ticketNumber = formatTicketNumber(queue.prefix, sequenceNumber);
        const joinedAt = Timestamp.fromDate(now);
        const orgNameAr = org.nameAr ?? null;
        const orgNameEn = org.nameEn ?? null;
        const queueNameAr = queue.nameAr ?? null;
        const queueNameEn = queue.nameEn ?? null;

        const ticketDoc = {
          ticketId: ticketRef.id,
          queueId: input.queueId,
          orgId: input.orgId,
          sessionId,
          orgNameAr,
          orgNameEn,
          queueNameAr,
          queueNameEn,
          ticketNumber,
          sequenceNumber,
          isWalkIn: true as const,
          customerUid: null,
          displayLabel: input.walkInLabel,
          status: "waiting" as const,
          joinedAt,
          calledAt: null,
          graceExpiresAt: null,
          servingStartedAt: null,
          completedAt: null,
          finalizedAt: null,
          waitDurationSeconds: null,
          serviceDurationSeconds: null,
          reviewed: false,
          callNonce: null,
          approachingAlertSent: false,
          statsDateCairo: getCairoDateString(now),
          purgeAt: null,
        };

        const response: AddWalkInTicketResponse = {
          ticket: toWalkInTicketWire(ticketDoc, now),
        };

        tx.update(queueRef, {
          lastSequenceNumber: sequenceNumber,
          countedSessionTickets,
          updatedAt: joinedAt,
        });
        tx.create(ticketRef, ticketDoc);
        tx.update(projectionRef, {
          waitingTicketIds: [...projection.waitingTicketIds, ticketRef.id],
          countedSessionTickets,
          updatedAt: joinedAt,
        });
        idempotency.commit(tx, response);

        return response;
      }),
    );
  }

  async transitionQueueStatus(
    caller: QueueSessionCaller | null,
    rawData: unknown,
  ): Promise<TransitionQueueStatusResponse> {
    const uid = this.requireProvider(caller);
    const input = readTransitionQueueStatusInput(rawData);

    if (input.action === "closeCancel") {
      return this.runMapped("transitionQueueStatus", () =>
        this.executeCloseCancel(uid, input.orgId, input.queueId),
      );
    }

    const { response, pausedWaitingIds, pausedQueueNames } = await this.runMapped(
      "transitionQueueStatus",
      () =>
        this.db.runTransaction(async (tx) => {
          const { queueRef, queue, projectionRef, projection } =
            await this.loadAuthorizedContext(tx, uid, input.orgId, input.queueId);
          const isQueueEmpty =
            projection.waitingTicketIds.length === 0 && queue.activeTicketId === null;
          const nextStatus = resolveQueueTransition(queue.status, input.action, isQueueEmpty);
          const now = this.now();
          const updatedAt = Timestamp.fromDate(now);
          let sessionId: string | null = queue.currentSessionId;
          let pausedWaitingIds: string[] = [];
          const pausedQueueNames = {
            nameAr: readNullableString(queue.nameAr),
            nameEn: readNullableString(queue.nameEn),
          };

          if (input.action === "open") {
            if (queue.currentSessionId !== null) {
              const leftoverSnap = await tx.get(
                buildQr23Query(
                  this.db,
                  input.orgId,
                  input.queueId,
                  queue.currentSessionId,
                  ["waiting", "called"],
                  1,
                ),
              );
              if (!leftoverSnap.empty) {
                throw createDawrError("queues_not_closed", {
                  message: "Cannot open a new session while prior session Tickets are still being canceled.",
                });
              }
            }
            sessionId = this.db.collection("queues").doc().id;
            const cairoInfo = getCairoDateTimeInfo(now);
            tx.update(queueRef, {
              status: nextStatus,
              currentSessionId: sessionId,
              lastSequenceNumber: 0,
              countedSessionTickets: 0,
              activeTicketId: null,
              activeTicketNumber: null,
              activeTicketStatus: null,
              ...(cairoInfo.hourCairo === "00"
                ? { lastMidnightResetDateCairo: cairoInfo.dateCairo }
                : {}),
              updatedAt,
            });
            tx.update(projectionRef, {
              status: nextStatus,
              sessionId,
              countedSessionTickets: 0,
              waitingTicketIds: [],
              nowServingNumber: null,
              activeTicketStatus: null,
              updatedAt,
            });
          } else if (input.action === "pause") {
            pausedWaitingIds = [...projection.waitingTicketIds];
            tx.update(queueRef, { status: nextStatus, updatedAt });
            tx.update(projectionRef, { status: nextStatus, updatedAt });
          } else {
            // resume or closeDrain
            tx.update(queueRef, { status: nextStatus, updatedAt });
            tx.update(projectionRef, { status: nextStatus, updatedAt });
          }

          return {
            response: {
              queueId: input.queueId,
              status: nextStatus,
              sessionId,
              canceledTicketCount: 0,
              updatedAt: toIsoUtcString(now),
            },
            pausedWaitingIds,
            pausedQueueNames,
          };
        }),
    );

    if (pausedWaitingIds.length > 0) {
      await this.dispatchPausedAlertsPostCommit(input.queueId, pausedWaitingIds, pausedQueueNames);
    }

    return response;
  }

  private async executeCloseCancel(
    uid: string,
    orgId: string,
    queueId: string,
  ): Promise<TransitionQueueStatusResponse> {
    const phase1 = await this.db.runTransaction(async (tx) => {
      const { queueRef, queue, projectionRef } =
        await this.loadAuthorizedContext(tx, uid, orgId, queueId);
      const now = this.now();
      const updatedAt = Timestamp.fromDate(now);
      const targetSessionId = queue.currentSessionId;

      if (queue.status === "closed") {
        if (targetSessionId === null) {
          throw createDawrError("invalid_queue_transition");
        }
        const leftoverSnap = await tx.get(
          buildQr23Query(this.db, orgId, queueId, targetSessionId, ["waiting", "called"], 1),
        );
        if (leftoverSnap.empty) {
          throw createDawrError("invalid_queue_transition");
        }
        return {
          sessionId: targetSessionId,
          queueStatus: "closed" as QueueStatus,
          canceledInline: 0,
          alerts: [] as SessionAlertTicketCandidate[],
          hasMore: true,
          updatedAt: now,
        };
      }

      resolveQueueTransition(queue.status, "closeCancel", false);

      if (queue.activeTicketStatus === "serving") {
        throw createDawrError("serving_ticket_active");
      }
      if (queue.activeTicketId !== null) {
        const activeSnap = await tx.get(this.db.doc(`tickets/${queue.activeTicketId}`));
        if (activeSnap.exists && activeSnap.get("status") === "serving") {
          throw createDawrError("serving_ticket_active");
        }
      }

      if (targetSessionId === null) {
        tx.update(queueRef, {
          status: "closed",
          activeTicketId: null,
          activeTicketNumber: null,
          activeTicketStatus: null,
          updatedAt,
        });
        tx.update(projectionRef, {
          status: "closed",
          waitingTicketIds: [],
          nowServingNumber: null,
          activeTicketStatus: null,
          updatedAt,
        });
        return {
          sessionId: null,
          queueStatus: "closed" as QueueStatus,
          canceledInline: 0,
          alerts: [] as SessionAlertTicketCandidate[],
          hasMore: false,
          updatedAt: now,
        };
      }

      const servingSnap = await tx.get(
        buildQr23Query(this.db, orgId, queueId, targetSessionId, ["serving"], 1),
      );
      if (!servingSnap.empty) {
        throw createDawrError("serving_ticket_active");
      }

      const candidateSnap = await tx.get(
        buildQr23Query(
          this.db,
          orgId,
          queueId,
          targetSessionId,
          ["waiting", "called"],
          CLOSE_CANCEL_BATCH_LIMIT + 1,
        ),
      );

      const candidateDocs = candidateSnap.docs.map((doc) => ({
        id: doc.id,
        ref: doc.ref,
        data: doc.data(),
      }));
      const queueNames = {
        nameAr: readNullableString(queue.nameAr),
        nameEn: readNullableString(queue.nameEn),
      };
      const { canceledCount: canceledInline, alerts } = await applyCancelChunkInTransaction({
        db: this.db,
        tx,
        docs: candidateDocs,
        orgId,
        queueId,
        sessionId: targetSessionId,
        queueNames,
        fallbackDateCairo: getCairoDateString(now),
        reservedWrites: 2, // queueRef + projectionRef
        updatedAt,
      });

      const countedSessionTickets = Math.max(0, queue.countedSessionTickets - canceledInline);
      tx.update(queueRef, {
        status: "closed",
        activeTicketId: null,
        activeTicketNumber: null,
        activeTicketStatus: null,
        countedSessionTickets,
        updatedAt,
      });
      tx.update(projectionRef, {
        status: "closed",
        waitingTicketIds: [],
        nowServingNumber: null,
        activeTicketStatus: null,
        countedSessionTickets,
        updatedAt,
      });

      return {
        sessionId: targetSessionId,
        queueStatus: "closed" as QueueStatus,
        canceledInline,
        alerts,
        hasMore: candidateSnap.size > canceledInline,
        updatedAt: now,
      };
    });

    if (phase1.alerts.length > 0) {
      await this.alertDispatcher.dispatchQueueClosedCanceled(phase1.alerts);
    }

    let totalCanceled = phase1.canceledInline;
    let lastUpdatedAt = phase1.updatedAt;

    if (phase1.hasMore && phase1.sessionId !== null) {
      const targetSessionId = phase1.sessionId;
      while (true) {
        const snap = await buildQr23Query(
          this.db,
          orgId,
          queueId,
          targetSessionId,
          ["waiting", "called"],
          CLOSE_CANCEL_BATCH_LIMIT,
        ).get();

        if (snap.empty) {
          break;
        }

        const candidateRefs = snap.docs.map((doc) => this.db.doc(`tickets/${doc.id}`));
        const batchResult = await this.db.runTransaction(async (tx) => {
          const queueRef = this.db.doc(`queues/${queueId}`);
          const projectionRef = this.db.doc(`publicQueueProjections/${queueId}`);
          const [queueSnap, projectionSnap, ...ticketSnaps] = await tx.getAll(
            queueRef,
            projectionRef,
            ...candidateRefs,
          );
          const batchNow = this.now();
          const batchUpdatedAt = Timestamp.fromDate(batchNow);

          const liveDocs = ticketSnaps
            .filter((docSnap) => docSnap.exists && docSnap.data() !== undefined)
            .map((docSnap) => ({
              id: docSnap.id,
              ref: docSnap.ref,
              data: docSnap.data()!,
            }));

          const canDecrementCounted =
            queueSnap?.exists === true &&
            queueSnap.get("status") === "closed" &&
            queueSnap.get("currentSessionId") === targetSessionId;
          const reservedWrites = canDecrementCounted
            ? 1 + (projectionSnap?.exists === true ? 1 : 0)
            : 0;

          const queueNames = {
            nameAr: readNullableString(queueSnap?.get("nameAr")),
            nameEn: readNullableString(queueSnap?.get("nameEn")),
          };
          const { canceledCount: canceled, alerts } = await applyCancelChunkInTransaction({
            db: this.db,
            tx,
            docs: liveDocs,
            orgId,
            queueId,
            sessionId: targetSessionId,
            queueNames,
            fallbackDateCairo: getCairoDateString(batchNow),
            reservedWrites,
            updatedAt: batchUpdatedAt,
          });
          if (canceled === 0) {
            return { canceled: 0, alerts: [] as SessionAlertTicketCandidate[], updatedAt: batchNow };
          }

          if (canDecrementCounted && queueSnap) {
            const currentCounted = queueSnap.get("countedSessionTickets");
            const nextCounted = Math.max(
              0,
              (typeof currentCounted === "number" ? currentCounted : 0) - canceled,
            );
            tx.update(queueRef, { countedSessionTickets: nextCounted, updatedAt: batchUpdatedAt });
            if (projectionSnap?.exists === true) {
              tx.update(projectionRef, {
                countedSessionTickets: nextCounted,
                updatedAt: batchUpdatedAt,
              });
            }
          }

          return {
            canceled,
            alerts,
            updatedAt: batchNow,
          };
        });

        totalCanceled += batchResult.canceled;
        lastUpdatedAt = batchResult.updatedAt;

        if (batchResult.alerts.length > 0) {
          await this.alertDispatcher.dispatchQueueClosedCanceled(batchResult.alerts);
        }

        if (batchResult.canceled === 0 && snap.size < CLOSE_CANCEL_BATCH_LIMIT) {
          break;
        }
      }
    }

    return {
      queueId,
      status: phase1.queueStatus,
      sessionId: phase1.sessionId,
      canceledTicketCount: totalCanceled,
      updatedAt: toIsoUtcString(lastUpdatedAt),
    };
  }

  private requireProvider(caller: QueueSessionCaller | null): string {
    if (caller === null) {
      throw createDawrError("unauthenticated");
    }
    if (caller.role !== "service_provider") {
      throw createDawrError("forbidden_role");
    }
    return caller.uid;
  }

  private async loadAuthorizedContext(
    tx: Transaction,
    uid: string,
    orgId: string,
    queueId: string,
  ): Promise<AuthorizedContext> {
    const orgRef = this.db.doc(`organizations/${orgId}`);
    const queueRef = this.db.doc(`queues/${queueId}`);
    const projectionRef = this.db.doc(`publicQueueProjections/${queueId}`);
    const memberRef = this.db.doc(`staffMembers/${orgId}_${uid}`);
    const [orgSnap, queueSnap, projectionSnap, memberSnap] = await tx.getAll(
      orgRef,
      queueRef,
      projectionRef,
      memberRef,
    );

    const org = orgSnap?.data() as OrganizationRecord | undefined;
    if (!org) {
      throw createDawrError("not_found");
    }
    if (org.deletedAt !== null) {
      throw createDawrError("forbidden_org_access");
    }

    // Authorize caller against live Organization/Staff records before exposing Queue existence or archived state.
    const isAdmin = org.adminUid === uid;
    if (!isAdmin) {
      const member = memberSnap?.data() as StaffMemberRecord | undefined;
      const isAssignedStaff =
        memberSnap?.exists === true &&
        member !== undefined &&
        member.orgId === orgId &&
        member.uid === uid &&
        member.memberRole === "staff" &&
        Array.isArray(member.assignedQueueIds) &&
        member.assignedQueueIds.includes(queueId);
      if (!isAssignedStaff) {
        throw createDawrError("forbidden_org_access");
      }
    }

    const queue = queueSnap?.data() as QueueRecord | undefined;
    if (!queue) {
      throw createDawrError("not_found");
    }
    if (queue.orgId !== orgId) {
      throw createDawrError("forbidden_org_access");
    }
    if (queue.archived) {
      throw createDawrError("not_found");
    }

    const projection = projectionSnap?.data() as ProjectionRecord | undefined;
    if (
      !projection ||
      !QUEUE_STATUSES.includes(queue.status) ||
      !Array.isArray(projection.waitingTicketIds) ||
      !projection.waitingTicketIds.every((id) => typeof id === "string")
    ) {
      throw createDawrError("internal_error");
    }

    return { org, queueRef, queue, projectionRef, projection };
  }

  private async dispatchPausedAlertsPostCommit(
    queueId: string,
    waitingTicketIds: readonly string[],
    queueNames: { readonly nameAr: string | null; readonly nameEn: string | null },
  ): Promise<void> {
    const candidates: SessionAlertTicketCandidate[] = [];
    try {
      for (let i = 0; i < waitingTicketIds.length; i += READ_CHUNK_SIZE) {
        const chunk = waitingTicketIds.slice(i, i + READ_CHUNK_SIZE);
        const snaps = await this.db.getAll(...chunk.map((id) => this.db.doc(`tickets/${id}`)));
        for (const snap of snaps) {
          if (!snap.exists) {
            continue;
          }
          const data = snap.data();
          if (data !== undefined && data["status"] === "waiting") {
            const candidate = toAlertCandidate(snap.id, queueId, data, queueNames);
            if (candidate !== null) {
              candidates.push(candidate);
            }
          }
        }
      }
    } catch {
      this.logger.warn("queue_alert_recipient_lookup_failed", {
        operation: "transitionQueueStatus.pause",
        eventType: "queue_paused",
        queueId,
        count: waitingTicketIds.length,
        reason: "ticket_lookup_error",
      });
      return;
    }

    if (candidates.length > 0) {
      await this.alertDispatcher.dispatchQueuePaused(candidates);
    }
  }

  private async runMapped<T>(operation: string, work: () => Promise<T>): Promise<T> {
    try {
      return await work();
    } catch (error) {
      if (error instanceof HttpsError) {
        throw error;
      }
      if (error instanceof Error && "code" in error) {
        const code = error.code;
        if (code === GrpcStatus.ABORTED || code === "ABORTED" || code === "aborted") {
          throw createDawrError("conflict_retry");
        }
        if (code === GrpcStatus.UNAVAILABLE || code === "UNAVAILABLE" || code === "unavailable") {
          throw createDawrError("service_unavailable");
        }
      }
      this.logger.error("callable_unexpected_failure", {
        operation,
        errorCode: "internal_error",
      });
      throw createDawrError("internal_error");
    }
  }
}
