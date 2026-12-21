import {
  FieldValue,
  GrpcStatus,
  Timestamp,
  type DocumentData,
  type DocumentReference,
  type DocumentSnapshot,
  type Firestore,
  type Transaction,
} from "firebase-admin/firestore";
import { HttpsError } from "firebase-functions/v2/https";
import type { FcmMessagingLike } from "../../integrations";
import {
  createDawrError,
  createStructuredLogger,
  findNewApproachingTurns,
  generateCallNonce,
  getCairoDateString,
  getCairoHourKey,
  getStaffReadableUntilForCairoDate,
  isApproachingAlertEligible,
  prepareIdempotencyKey,
  QUEUE_STATUSES,
  toDateFromTimestampLike,
  toIsoUtcString,
  updateRollingServiceWindow,
  type ApproachingTurnCandidate,
  type QueueStatus,
  type StructuredLogger,
  type TicketStatus,
} from "../../shared";
import {
  createTicketServiceAlertDispatcher,
  type TicketMissedAlertCandidate,
  type TurnCalledAlertCandidate,
} from "./alerts";
import {
  readAdvanceTicketInput,
  RETENTION_365_DAYS_MS,
  toTicketWire,
  type AdvanceTicketResponse,
  type AutoSkipTaskWirePayload,
  type CallNextInput,
  type TargetedAdvanceTicketInput,
} from "./domain";

export interface TicketServiceCaller {
  readonly uid: string;
  readonly role: unknown;
}

export interface CapturedAutoSkipTask {
  readonly payload: AutoSkipTaskWirePayload;
  readonly scheduleTime: Date;
}

export type EnqueueAutoSkipFn = (
  payload: AutoSkipTaskWirePayload,
  options: { readonly scheduleTime: Date },
) => Promise<void>;

export interface TicketServiceDeps {
  readonly db: Firestore;
  readonly now?: () => Date;
  readonly logger?: StructuredLogger;
  readonly messaging?: FcmMessagingLike;
  readonly enqueueAutoSkip?: EnqueueAutoSkipFn;
  readonly generateNonce?: () => string;
}

interface OrganizationRecord {
  readonly adminUid: string;
  readonly deletedAt: Timestamp | null;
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
  readonly status: QueueStatus;
  readonly archived: boolean;
  readonly defaultServiceMinutes: number;
  readonly alertThreshold: number;
  readonly graceTimerMinutes: number;
  readonly effectiveAvgServiceMinutes: number;
  readonly currentSessionId: string | null;
  readonly assignedStaffUids: readonly string[];
  readonly rollingValidServiceSeconds: readonly number[];
  readonly activeTicketId: string | null;
  readonly activeTicketNumber: string | null;
  readonly activeTicketStatus: "called" | "serving" | null;
}

interface ProjectionRecord {
  readonly waitingTicketIds: readonly string[];
}

interface AuthorizedContext {
  readonly queueRef: DocumentReference;
  readonly queue: QueueRecord;
  readonly projectionRef: DocumentReference;
  readonly projection: ProjectionRecord;
}

function readNullableString(value: unknown): string | null {
  return typeof value === "string" ? value : null;
}

function readRollingWindow(value: unknown): number[] {
  if (!Array.isArray(value)) {
    return [];
  }
  return value.filter((item): item is number => typeof item === "number" && Number.isFinite(item));
}

function buildTicketWireFromData(
  ticketId: string,
  data: DocumentData,
  overrides: {
    readonly status: TicketStatus;
    readonly calledAt?: Date | null;
    readonly graceExpiresAt?: Date | null;
    readonly servingStartedAt?: Date | null;
    readonly completedAt?: Date | null;
    readonly finalizedAt?: Date | null;
    readonly waitDurationSeconds?: number | null;
    readonly serviceDurationSeconds?: number | null;
  },
) {
  const joinedAt = toDateFromTimestampLike(data["joinedAt"]);
  if (joinedAt === null) {
    throw createDawrError("internal_error", { message: "Ticket is missing joinedAt." });
  }
  return toTicketWire({
    ticketId,
    queueId: String(data["queueId"] ?? ""),
    orgId: String(data["orgId"] ?? ""),
    sessionId: String(data["sessionId"] ?? ""),
    orgNameAr: readNullableString(data["orgNameAr"]),
    orgNameEn: readNullableString(data["orgNameEn"]),
    queueNameAr: readNullableString(data["queueNameAr"]),
    queueNameEn: readNullableString(data["queueNameEn"]),
    ticketNumber: String(data["ticketNumber"] ?? ""),
    sequenceNumber: typeof data["sequenceNumber"] === "number" ? data["sequenceNumber"] : 0,
    isWalkIn: data["isWalkIn"] === true,
    customerUid: readNullableString(data["customerUid"]),
    displayLabel: readNullableString(data["displayLabel"]),
    status: overrides.status,
    joinedAt,
    calledAt:
      overrides.calledAt !== undefined
        ? overrides.calledAt
        : toDateFromTimestampLike(data["calledAt"]),
    graceExpiresAt:
      overrides.graceExpiresAt !== undefined
        ? overrides.graceExpiresAt
        : toDateFromTimestampLike(data["graceExpiresAt"]),
    servingStartedAt:
      overrides.servingStartedAt !== undefined
        ? overrides.servingStartedAt
        : toDateFromTimestampLike(data["servingStartedAt"]),
    completedAt:
      overrides.completedAt !== undefined
        ? overrides.completedAt
        : toDateFromTimestampLike(data["completedAt"]),
    finalizedAt:
      overrides.finalizedAt !== undefined
        ? overrides.finalizedAt
        : toDateFromTimestampLike(data["finalizedAt"]),
    waitDurationSeconds:
      overrides.waitDurationSeconds !== undefined
        ? overrides.waitDurationSeconds
        : typeof data["waitDurationSeconds"] === "number"
          ? data["waitDurationSeconds"]
          : null,
    serviceDurationSeconds:
      overrides.serviceDurationSeconds !== undefined
        ? overrides.serviceDurationSeconds
        : typeof data["serviceDurationSeconds"] === "number"
          ? data["serviceDurationSeconds"]
          : null,
    reviewed: data["reviewed"] === true,
  });
}

function buildInitialDailyStats(params: {
  readonly orgId: string;
  readonly queueId: string;
  readonly dateCairo: string;
  readonly updatedAt: Timestamp;
  readonly completedCount?: number;
  readonly missedCount?: number;
  readonly totalWaitSeconds?: number;
  readonly waitSampleCount?: number;
  readonly totalValidServiceSeconds?: number;
  readonly validServiceSampleCount?: number;
  readonly hourlyCounts?: Record<string, number>;
}): Record<string, unknown> {
  const dayEnd = getStaffReadableUntilForCairoDate(params.dateCairo);
  return {
    orgId: params.orgId,
    queueId: params.queueId,
    dateCairo: params.dateCairo,
    completedCount: params.completedCount ?? 0,
    autoClosedCount: 0,
    missedCount: params.missedCount ?? 0,
    canceledCount: 0,
    totalWaitSeconds: params.totalWaitSeconds ?? 0,
    waitSampleCount: params.waitSampleCount ?? 0,
    totalValidServiceSeconds: params.totalValidServiceSeconds ?? 0,
    validServiceSampleCount: params.validServiceSampleCount ?? 0,
    hourlyCounts: params.hourlyCounts ?? {},
    staffReadableUntil: Timestamp.fromDate(dayEnd),
    purgeAt: Timestamp.fromMillis(dayEnd.getTime() + RETENTION_365_DAYS_MS),
    updatedAt: params.updatedAt,
  };
}

function resolveStatsDateCairo(data: DocumentData, joinedAt: Date): string {
  const raw = data["statsDateCairo"];
  if (typeof raw === "string" && /^\d{4}-\d{2}-\d{2}$/.test(raw)) {
    return raw;
  }
  return getCairoDateString(joinedAt);
}

async function claimApproachingTurnsInTx(params: {
  readonly db: Firestore;
  readonly tx: Transaction;
  readonly orgId: string;
  readonly queueId: string;
  readonly beforeWaitingIds: readonly string[];
  readonly beforeHasActive: boolean;
  readonly afterWaitingIds: readonly string[];
  readonly afterHasActive: boolean;
  readonly alertThreshold: number;
}): Promise<Array<{ readonly ref: DocumentReference; readonly candidate: ApproachingTurnCandidate }>> {
  if (!Number.isInteger(params.alertThreshold) || params.alertThreshold <= 0) {
    throw createDawrError("internal_error", {
      message: "Queue alertThreshold is out of valid range.",
    });
  }
  const crossings = findNewApproachingTurns(
    { waitingTicketIds: params.beforeWaitingIds, hasActiveTicket: params.beforeHasActive },
    { waitingTicketIds: params.afterWaitingIds, hasActiveTicket: params.afterHasActive },
    params.alertThreshold,
  );
  if (crossings.length === 0) {
    return [];
  }

  const refs = crossings.map((entry) => params.db.doc(`tickets/${entry.ticketId}`));
  const snaps: DocumentSnapshot[] = await params.tx.getAll(...refs);
  const claims: Array<{
    readonly ref: DocumentReference;
    readonly candidate: ApproachingTurnCandidate;
  }> = [];

  for (let i = 0; i < crossings.length; i++) {
    const crossing = crossings[i]!;
    const snap = snaps[i];
    if (!snap?.exists) {
      continue;
    }
    const data = snap.data();
    if (!data || data["queueId"] !== params.queueId || data["orgId"] !== params.orgId) {
      continue;
    }
    if (
      !isApproachingAlertEligible({
        status: data["status"],
        isWalkIn: data["isWalkIn"],
        customerUid: data["customerUid"],
        approachingAlertSent: data["approachingAlertSent"],
      })
    ) {
      continue;
    }
    claims.push({
      ref: snap.ref,
      candidate: {
        ticketId: crossing.ticketId,
        queueId: params.queueId,
        orgId: params.orgId,
        customerUid: data["customerUid"] as string,
        ticketNumber: String(data["ticketNumber"] ?? ""),
        peopleAhead: crossing.peopleAhead,
      },
    });
  }

  return claims;
}

export class TicketService {
  private readonly db: Firestore;
  private readonly now: () => Date;
  private readonly logger: StructuredLogger;
  private readonly enqueueAutoSkip: EnqueueAutoSkipFn | undefined;
  private readonly generateNonce: () => string;
  private readonly alertDispatcher: ReturnType<typeof createTicketServiceAlertDispatcher>;

  constructor(deps: TicketServiceDeps) {
    this.db = deps.db;
    this.now = deps.now ?? (() => new Date());
    this.logger = deps.logger ?? createStructuredLogger({ component: "command-api-ticket-service" });
    this.enqueueAutoSkip = deps.enqueueAutoSkip;
    this.generateNonce = deps.generateNonce ?? generateCallNonce;
    this.alertDispatcher = createTicketServiceAlertDispatcher({
      db: deps.db,
      messaging: deps.messaging,
      logger: this.logger,
    });
  }

  async advanceTicket(
    caller: TicketServiceCaller | null,
    rawData: unknown,
  ): Promise<AdvanceTicketResponse> {
    const uid = this.requireProvider(caller);
    const input = readAdvanceTicketInput(rawData);

    switch (input.action) {
      case "callNext":
        return this.executeCallNext(uid, input);
      case "startServing":
        return this.executeStartServing(uid, input);
      case "complete":
        return this.executeComplete(uid, input);
      case "skip":
        return this.executeSkip(uid, input);
      case "recall":
        return this.executeRecall(uid, input);
    }
  }

  private async executeCallNext(
    uid: string,
    input: CallNextInput,
  ): Promise<AdvanceTicketResponse> {
    const txResult = await this.runMapped("advanceTicket.callNext", () =>
      this.db.runTransaction(async (tx) => {
        const { queueRef, queue, projectionRef, projection } =
          await this.loadAuthorizedContext(tx, uid, input.orgId, input.queueId);
        const now = this.now();

        const idempotency = await prepareIdempotencyKey<
          DocumentReference,
          AdvanceTicketResponse
        >(this.db, tx, {
          uid,
          requestId: input.requestId,
          operation: "callNext",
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
          return {
            response: idempotency.responseSnapshot,
            replayed: true as const,
            autoSkipTask: null as CapturedAutoSkipTask | null,
            calledAlert: null as TurnCalledAlertCandidate | null,
          };
        }

        if (queue.activeTicketId !== null) {
          throw createDawrError("active_slot_occupied");
        }
        if (queue.status === "closed" || projection.waitingTicketIds.length === 0) {
          throw createDawrError("queue_empty");
        }

        const nextTicketId = projection.waitingTicketIds[0]!;
        const ticketRef = this.db.doc(`tickets/${nextTicketId}`);
        const ticketSnap = await tx.get(ticketRef);
        const ticketData = ticketSnap.exists ? ticketSnap.data() : undefined;
        if (
          !ticketData ||
          ticketData["orgId"] !== input.orgId ||
          ticketData["queueId"] !== input.queueId ||
          ticketData["status"] !== "waiting" ||
          queue.currentSessionId === null ||
          ticketData["sessionId"] !== queue.currentSessionId
        ) {
          throw createDawrError("invalid_ticket_state");
        }

        const graceMinutes = queue.graceTimerMinutes;
        if (!Number.isInteger(graceMinutes) || graceMinutes < 1 || graceMinutes > 10) {
          throw createDawrError("internal_error", {
            message: "Queue graceTimerMinutes is out of valid range.",
          });
        }

        const nextWaitingTicketIds = projection.waitingTicketIds.slice(1);
        const callNonce = this.generateNonce();
        const calledAtTs = Timestamp.fromDate(now);
        const graceExpiresAt = new Date(now.getTime() + graceMinutes * 60_000);
        const graceExpiresAtTs = Timestamp.fromDate(graceExpiresAt);
        const ticketNumber = String(ticketData["ticketNumber"] ?? "");

        const response: AdvanceTicketResponse = {
          ticket: buildTicketWireFromData(nextTicketId, ticketData, {
            status: "called",
            calledAt: now,
            graceExpiresAt,
          }),
          queueStatus: queue.status,
          effectiveAvgServiceMinutes: queue.effectiveAvgServiceMinutes,
        };

        tx.update(ticketRef, {
          status: "called",
          calledAt: calledAtTs,
          graceExpiresAt: graceExpiresAtTs,
          callNonce,
        });
        tx.update(queueRef, {
          activeTicketId: nextTicketId,
          activeTicketNumber: ticketNumber,
          activeTicketStatus: "called",
          updatedAt: calledAtTs,
        });
        tx.update(projectionRef, {
          waitingTicketIds: nextWaitingTicketIds,
          nowServingNumber: ticketNumber,
          activeTicketStatus: "called",
          updatedAt: calledAtTs,
        });
        idempotency.commit(tx, response);

        const customerUid = readNullableString(ticketData["customerUid"]);
        const calledAlert: TurnCalledAlertCandidate | null =
          ticketData["isWalkIn"] === false && customerUid !== null && customerUid.length > 0
            ? {
                ticketId: nextTicketId,
                queueId: input.queueId,
                ticketNumber,
                customerUid,
                queueNameAr: readNullableString(queue.nameAr),
                queueNameEn: readNullableString(queue.nameEn),
                graceTimerMinutes: graceMinutes,
                graceExpiresAt,
              }
            : null;

        return {
          response,
          replayed: false as const,
          autoSkipTask: {
            payload: {
              orgId: input.orgId,
              queueId: input.queueId,
              ticketId: nextTicketId,
              callNonce,
              graceExpiresAt: toIsoUtcString(graceExpiresAt),
            },
            scheduleTime: graceExpiresAt,
          },
          calledAlert,
        };
      }),
    );

    if (!txResult.replayed) {
      if (txResult.autoSkipTask !== null) {
        await this.scheduleAutoSkip(txResult.autoSkipTask, "advanceTicket.callNext");
      }

      if (txResult.calledAlert !== null) {
        await this.alertDispatcher.dispatchTurnCalled(
          txResult.calledAlert,
          "advanceTicket.callNext",
        );
      }
    }

    return txResult.response;
  }

  private async executeStartServing(
    uid: string,
    input: TargetedAdvanceTicketInput,
  ): Promise<AdvanceTicketResponse> {
    return this.runMapped("advanceTicket.startServing", () =>
      this.db.runTransaction(async (tx) => {
        const { queueRef, queue, projectionRef } = await this.loadAuthorizedContext(
          tx,
          uid,
          input.orgId,
          input.queueId,
        );
        const ticketRef = this.db.doc(`tickets/${input.ticketId}`);
        const ticketSnap = await tx.get(ticketRef);
        const ticketData = ticketSnap.exists ? ticketSnap.data() : undefined;
        if (
          !ticketData ||
          ticketData["orgId"] !== input.orgId ||
          ticketData["queueId"] !== input.queueId
        ) {
          throw createDawrError("not_found");
        }
        if (
          ticketData["status"] !== "called" ||
          queue.activeTicketId !== input.ticketId ||
          queue.currentSessionId === null ||
          ticketData["sessionId"] !== queue.currentSessionId
        ) {
          throw createDawrError("invalid_ticket_state");
        }

        const joinedAt = toDateFromTimestampLike(ticketData["joinedAt"]);
        if (joinedAt === null) {
          throw createDawrError("internal_error", { message: "Ticket is missing joinedAt." });
        }

        const now = this.now();
        const nowTs = Timestamp.fromDate(now);
        const waitDurationSeconds = Math.max(
          0,
          Math.floor((now.getTime() - joinedAt.getTime()) / 1000),
        );

        tx.update(ticketRef, {
          status: "serving",
          callNonce: null,
          graceExpiresAt: null,
          servingStartedAt: nowTs,
          waitDurationSeconds,
        });
        tx.update(queueRef, {
          activeTicketStatus: "serving",
          updatedAt: nowTs,
        });
        tx.update(projectionRef, {
          activeTicketStatus: "serving",
          updatedAt: nowTs,
        });

        return {
          ticket: buildTicketWireFromData(input.ticketId, ticketData, {
            status: "serving",
            graceExpiresAt: null,
            servingStartedAt: now,
            waitDurationSeconds,
          }),
          queueStatus: queue.status,
          effectiveAvgServiceMinutes: queue.effectiveAvgServiceMinutes,
        };
      }),
    );
  }

  private async executeComplete(
    uid: string,
    input: TargetedAdvanceTicketInput,
  ): Promise<AdvanceTicketResponse> {
    const txResult = await this.runMapped("advanceTicket.complete", () =>
      this.db.runTransaction(async (tx) => {
        const { queueRef, queue, projectionRef, projection } =
          await this.loadAuthorizedContext(tx, uid, input.orgId, input.queueId);
        const ticketRef = this.db.doc(`tickets/${input.ticketId}`);
        const ticketSnap = await tx.get(ticketRef);
        const ticketData = ticketSnap.exists ? ticketSnap.data() : undefined;
        if (
          !ticketData ||
          ticketData["orgId"] !== input.orgId ||
          ticketData["queueId"] !== input.queueId
        ) {
          throw createDawrError("not_found");
        }
        if (
          ticketData["status"] !== "serving" ||
          queue.activeTicketId !== input.ticketId ||
          queue.currentSessionId === null ||
          ticketData["sessionId"] !== queue.currentSessionId
        ) {
          throw createDawrError("invalid_ticket_state");
        }

        const joinedAt = toDateFromTimestampLike(ticketData["joinedAt"]);
        const servingStartedAt = toDateFromTimestampLike(ticketData["servingStartedAt"]);
        if (joinedAt === null || servingStartedAt === null) {
          throw createDawrError("internal_error", {
            message: "Serving Ticket is missing joinedAt or servingStartedAt.",
          });
        }

        const statsDateCairo = resolveStatsDateCairo(ticketData, joinedAt);
        const statsRef = this.db.doc(`dailyQueueStats/${input.queueId}_${statsDateCairo}`);
        const statsSnap = await tx.get(statsRef);

        const approachingClaims = await claimApproachingTurnsInTx({
          db: this.db,
          tx,
          orgId: input.orgId,
          queueId: input.queueId,
          beforeWaitingIds: projection.waitingTicketIds,
          beforeHasActive: true,
          afterWaitingIds: projection.waitingTicketIds,
          afterHasActive: false,
          alertThreshold: queue.alertThreshold,
        });

        const now = this.now();
        const nowTs = Timestamp.fromDate(now);
        const purgeAt = Timestamp.fromMillis(nowTs.toMillis() + RETENTION_365_DAYS_MS);
        const storedWait = ticketData["waitDurationSeconds"];
        const waitDurationSeconds =
          typeof storedWait === "number" && Number.isInteger(storedWait) && storedWait >= 0
            ? storedWait
            : Math.max(0, Math.floor((servingStartedAt.getTime() - joinedAt.getTime()) / 1000));
        const serviceDurationSeconds = Math.max(
          0,
          Math.floor((now.getTime() - servingStartedAt.getTime()) / 1000),
        );

        const etaResult = updateRollingServiceWindow({
          currentWindow: readRollingWindow(queue.rollingValidServiceSeconds),
          defaultServiceMinutes: queue.defaultServiceMinutes,
          ticketStatus: "completed",
          serviceDurationSeconds,
        });

        const nextQueueStatus: QueueStatus =
          queue.status === "draining" && projection.waitingTicketIds.length === 0
            ? "closed"
            : queue.status;
        const servingHourKey = getCairoHourKey(servingStartedAt);

        tx.update(ticketRef, {
          status: "completed",
          completedAt: nowTs,
          finalizedAt: nowTs,
          waitDurationSeconds,
          serviceDurationSeconds,
          callNonce: null,
          graceExpiresAt: null,
          purgeAt,
        });
        tx.update(queueRef, {
          status: nextQueueStatus,
          activeTicketId: null,
          activeTicketNumber: null,
          activeTicketStatus: null,
          rollingValidServiceSeconds: etaResult.rollingValidServiceSeconds,
          effectiveAvgServiceMinutes: etaResult.effectiveAvgServiceMinutes,
          updatedAt: nowTs,
        });
        tx.update(projectionRef, {
          status: nextQueueStatus,
          nowServingNumber: null,
          activeTicketStatus: null,
          effectiveAvgServiceMinutes: etaResult.effectiveAvgServiceMinutes,
          updatedAt: nowTs,
        });

        if (statsSnap.exists) {
          tx.update(statsRef, {
            completedCount: FieldValue.increment(1),
            totalWaitSeconds: FieldValue.increment(waitDurationSeconds),
            waitSampleCount: FieldValue.increment(1),
            ...(etaResult.accepted
              ? {
                  totalValidServiceSeconds: FieldValue.increment(serviceDurationSeconds),
                  validServiceSampleCount: FieldValue.increment(1),
                }
              : {}),
            [`hourlyCounts.${servingHourKey}`]: FieldValue.increment(1),
            updatedAt: nowTs,
          });
        } else {
          tx.create(
            statsRef,
            buildInitialDailyStats({
              orgId: input.orgId,
              queueId: input.queueId,
              dateCairo: statsDateCairo,
              updatedAt: nowTs,
              completedCount: 1,
              totalWaitSeconds: waitDurationSeconds,
              waitSampleCount: 1,
              totalValidServiceSeconds: etaResult.accepted ? serviceDurationSeconds : 0,
              validServiceSampleCount: etaResult.accepted ? 1 : 0,
              hourlyCounts: { [servingHourKey]: 1 },
            }),
          );
        }

        const approachingAlerts: ApproachingTurnCandidate[] = [];
        for (const claim of approachingClaims) {
          tx.update(claim.ref, { approachingAlertSent: true });
          approachingAlerts.push(claim.candidate);
        }

        return {
          response: {
            ticket: buildTicketWireFromData(input.ticketId, ticketData, {
              status: "completed",
              graceExpiresAt: null,
              completedAt: now,
              finalizedAt: now,
              waitDurationSeconds,
              serviceDurationSeconds,
            }),
            queueStatus: nextQueueStatus,
            effectiveAvgServiceMinutes: etaResult.effectiveAvgServiceMinutes,
          },
          approachingAlerts,
        };
      }),
    );

    if (txResult.approachingAlerts.length > 0) {
      await this.alertDispatcher.dispatchApproachingTurns(
        txResult.approachingAlerts,
        "advanceTicket.complete",
      );
    }

    return txResult.response;
  }

  private async executeSkip(
    uid: string,
    input: TargetedAdvanceTicketInput,
  ): Promise<AdvanceTicketResponse> {
    const txResult = await this.runMapped("advanceTicket.skip", () =>
      this.db.runTransaction(async (tx) => {
        const { queueRef, queue, projectionRef, projection } =
          await this.loadAuthorizedContext(tx, uid, input.orgId, input.queueId);
        const ticketRef = this.db.doc(`tickets/${input.ticketId}`);
        const ticketSnap = await tx.get(ticketRef);
        const ticketData = ticketSnap.exists ? ticketSnap.data() : undefined;
        if (
          !ticketData ||
          ticketData["orgId"] !== input.orgId ||
          ticketData["queueId"] !== input.queueId
        ) {
          throw createDawrError("not_found");
        }
        if (
          ticketData["status"] !== "called" ||
          queue.activeTicketId !== input.ticketId ||
          queue.currentSessionId === null ||
          ticketData["sessionId"] !== queue.currentSessionId
        ) {
          throw createDawrError("invalid_ticket_state");
        }

        const joinedAt = toDateFromTimestampLike(ticketData["joinedAt"]);
        if (joinedAt === null) {
          throw createDawrError("internal_error", { message: "Ticket is missing joinedAt." });
        }

        const statsDateCairo = resolveStatsDateCairo(ticketData, joinedAt);
        const statsRef = this.db.doc(`dailyQueueStats/${input.queueId}_${statsDateCairo}`);
        const statsSnap = await tx.get(statsRef);

        const approachingClaims = await claimApproachingTurnsInTx({
          db: this.db,
          tx,
          orgId: input.orgId,
          queueId: input.queueId,
          beforeWaitingIds: projection.waitingTicketIds,
          beforeHasActive: true,
          afterWaitingIds: projection.waitingTicketIds,
          afterHasActive: false,
          alertThreshold: queue.alertThreshold,
        });

        const now = this.now();
        const nowTs = Timestamp.fromDate(now);
        const purgeAt = Timestamp.fromMillis(nowTs.toMillis() + RETENTION_365_DAYS_MS);
        const nextQueueStatus: QueueStatus =
          queue.status === "draining" && projection.waitingTicketIds.length === 0
            ? "closed"
            : queue.status;

        tx.update(ticketRef, {
          status: "missed",
          callNonce: null,
          graceExpiresAt: null,
          finalizedAt: nowTs,
          purgeAt,
        });
        tx.update(queueRef, {
          status: nextQueueStatus,
          activeTicketId: null,
          activeTicketNumber: null,
          activeTicketStatus: null,
          updatedAt: nowTs,
        });
        tx.update(projectionRef, {
          status: nextQueueStatus,
          nowServingNumber: null,
          activeTicketStatus: null,
          updatedAt: nowTs,
        });

        if (statsSnap.exists) {
          tx.update(statsRef, {
            missedCount: FieldValue.increment(1),
            updatedAt: nowTs,
          });
        } else {
          tx.create(
            statsRef,
            buildInitialDailyStats({
              orgId: input.orgId,
              queueId: input.queueId,
              dateCairo: statsDateCairo,
              updatedAt: nowTs,
              missedCount: 1,
            }),
          );
        }

        const approachingAlerts: ApproachingTurnCandidate[] = [];
        for (const claim of approachingClaims) {
          tx.update(claim.ref, { approachingAlertSent: true });
          approachingAlerts.push(claim.candidate);
        }

        const customerUid = readNullableString(ticketData["customerUid"]);
        const missedAlert: TicketMissedAlertCandidate | null =
          ticketData["isWalkIn"] === false && customerUid !== null && customerUid.length > 0
            ? {
                ticketId: input.ticketId,
                queueId: input.queueId,
                ticketNumber: String(ticketData["ticketNumber"] ?? ""),
                customerUid,
                queueNameAr: readNullableString(queue.nameAr),
                queueNameEn: readNullableString(queue.nameEn),
              }
            : null;

        return {
          response: {
            ticket: buildTicketWireFromData(input.ticketId, ticketData, {
              status: "missed",
              graceExpiresAt: null,
              finalizedAt: now,
            }),
            queueStatus: nextQueueStatus,
            effectiveAvgServiceMinutes: queue.effectiveAvgServiceMinutes,
          },
          missedAlert,
          approachingAlerts,
        };
      }),
    );

    if (txResult.missedAlert !== null) {
      await this.alertDispatcher.dispatchTicketMissed(txResult.missedAlert);
    }
    if (txResult.approachingAlerts.length > 0) {
      await this.alertDispatcher.dispatchApproachingTurns(
        txResult.approachingAlerts,
        "advanceTicket.skip",
      );
    }

    return txResult.response;
  }

  private async executeRecall(
    uid: string,
    input: TargetedAdvanceTicketInput,
  ): Promise<AdvanceTicketResponse> {
    const txResult = await this.runMapped("advanceTicket.recall", () =>
      this.db.runTransaction(async (tx) => {
        const { queueRef, queue, projectionRef } = await this.loadAuthorizedContext(
          tx,
          uid,
          input.orgId,
          input.queueId,
        );
        const ticketRef = this.db.doc(`tickets/${input.ticketId}`);
        const ticketSnap = await tx.get(ticketRef);
        const ticketData = ticketSnap.exists ? ticketSnap.data() : undefined;
        if (
          !ticketData ||
          ticketData["orgId"] !== input.orgId ||
          ticketData["queueId"] !== input.queueId
        ) {
          throw createDawrError("not_found");
        }
        if (ticketData["status"] !== "missed") {
          throw createDawrError("invalid_ticket_state");
        }
        if (queue.status !== "open" && queue.status !== "draining") {
          throw createDawrError("recall_session_closed");
        }
        if (
          queue.currentSessionId === null ||
          ticketData["sessionId"] !== queue.currentSessionId
        ) {
          throw createDawrError("recall_session_closed");
        }
        if (queue.activeTicketId !== null) {
          throw createDawrError("active_slot_occupied");
        }

        const joinedAt = toDateFromTimestampLike(ticketData["joinedAt"]);
        if (joinedAt === null) {
          throw createDawrError("internal_error", { message: "Ticket is missing joinedAt." });
        }
        const graceMinutes = queue.graceTimerMinutes;
        if (!Number.isInteger(graceMinutes) || graceMinutes < 1 || graceMinutes > 10) {
          throw createDawrError("internal_error", {
            message: "Queue graceTimerMinutes is out of valid range.",
          });
        }

        const statsDateCairo = resolveStatsDateCairo(ticketData, joinedAt);
        const statsRef = this.db.doc(`dailyQueueStats/${input.queueId}_${statsDateCairo}`);
        const statsSnap = await tx.get(statsRef);
        const rawMissed = statsSnap.exists ? statsSnap.data()?.["missedCount"] : undefined;
        const missedStatSkipReason: "stats_doc_missing" | "missed_count_not_positive" | null =
          !statsSnap.exists
            ? "stats_doc_missing"
            : typeof rawMissed === "number" && Number.isInteger(rawMissed) && rawMissed > 0
              ? null
              : "missed_count_not_positive";
        const canDecrementMissed = missedStatSkipReason === null;

        const now = this.now();
        const callNonce = this.generateNonce();
        const calledAtTs = Timestamp.fromDate(now);
        const graceExpiresAt = new Date(now.getTime() + graceMinutes * 60_000);
        const graceExpiresAtTs = Timestamp.fromDate(graceExpiresAt);
        const ticketNumber = String(ticketData["ticketNumber"] ?? "");

        tx.update(ticketRef, {
          status: "called",
          calledAt: calledAtTs,
          graceExpiresAt: graceExpiresAtTs,
          callNonce,
          finalizedAt: null,
          purgeAt: null,
        });
        tx.update(queueRef, {
          activeTicketId: input.ticketId,
          activeTicketNumber: ticketNumber,
          activeTicketStatus: "called",
          updatedAt: calledAtTs,
        });
        tx.update(projectionRef, {
          nowServingNumber: ticketNumber,
          activeTicketStatus: "called",
          updatedAt: calledAtTs,
        });
        if (canDecrementMissed) {
          tx.update(statsRef, {
            missedCount: FieldValue.increment(-1),
            updatedAt: calledAtTs,
          });
        }

        const customerUid = readNullableString(ticketData["customerUid"]);
        const calledAlert: TurnCalledAlertCandidate | null =
          ticketData["isWalkIn"] === false && customerUid !== null && customerUid.length > 0
            ? {
                ticketId: input.ticketId,
                queueId: input.queueId,
                ticketNumber,
                customerUid,
                queueNameAr: readNullableString(queue.nameAr),
                queueNameEn: readNullableString(queue.nameEn),
                graceTimerMinutes: graceMinutes,
                graceExpiresAt,
              }
            : null;

        return {
          response: {
            ticket: buildTicketWireFromData(input.ticketId, ticketData, {
              status: "called",
              calledAt: now,
              graceExpiresAt,
              finalizedAt: null,
            }),
            queueStatus: queue.status,
            effectiveAvgServiceMinutes: queue.effectiveAvgServiceMinutes,
          },
          autoSkipTask: {
            payload: {
              orgId: input.orgId,
              queueId: input.queueId,
              ticketId: input.ticketId,
              callNonce,
              graceExpiresAt: toIsoUtcString(graceExpiresAt),
            },
            scheduleTime: graceExpiresAt,
          },
          calledAlert,
          missedStatSkipReason,
        };
      }),
    );

    if (txResult.missedStatSkipReason !== null) {
      this.logger.warn("recall_missed_stat_decrement_skipped", {
        orgId: input.orgId,
        queueId: input.queueId,
        ticketId: input.ticketId,
        operation: "advanceTicket.recall",
        reason: txResult.missedStatSkipReason,
      });
    }

    await this.scheduleAutoSkip(txResult.autoSkipTask, "advanceTicket.recall");

    if (txResult.calledAlert !== null) {
      await this.alertDispatcher.dispatchTurnCalled(
        txResult.calledAlert,
        "advanceTicket.recall",
      );
    }

    return txResult.response;
  }

  private async scheduleAutoSkip(
    task: CapturedAutoSkipTask,
    operation: "advanceTicket.callNext" | "advanceTicket.recall",
  ): Promise<void> {
    if (this.enqueueAutoSkip === undefined) {
      return;
    }
    try {
      await this.enqueueAutoSkip(task.payload, {
        scheduleTime: task.scheduleTime,
      });
    } catch {
      this.logger.warn("ev01_schedule_failed", {
        orgId: task.payload.orgId,
        queueId: task.payload.queueId,
        ticketId: task.payload.ticketId,
        operation,
        errorCode: "internal_error",
      });
    }
  }

  private requireProvider(caller: TicketServiceCaller | null): string {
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
    if (
      !isAdmin &&
      (!Array.isArray(queue.assignedStaffUids) || !queue.assignedStaffUids.includes(uid))
    ) {
      throw createDawrError("forbidden_org_access");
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

    return { queueRef, queue, projectionRef, projection };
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
