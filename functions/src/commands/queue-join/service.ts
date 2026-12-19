import {
  Timestamp,
  type DocumentReference,
  type Firestore,
  type Transaction,
} from "firebase-admin/firestore";
import {
  consumeRateLimit,
  createDawrError,
  getCairoDateString,
  toDateFromTimestampLike,
  toIsoUtcString,
  type QueueStatus,
  type TicketStatus,
} from "../../shared";
import { formatTicketNumber, readCodeOrUrl, readQueueCode, requireJoinable } from "./domain";

const ACTIVE_TICKET_STATUSES = ["waiting", "called", "serving"] satisfies TicketStatus[];

type QueueAction = "lookupQueue" | "joinQueue";

interface QueueCodeRecord {
  readonly queueId: string;
  readonly orgId: string;
}

interface QueueRecord {
  readonly orgId: string;
  readonly fallbackCode: string;
  readonly archived: boolean;
  readonly nameAr: string | null;
  readonly nameEn: string | null;
  readonly status: QueueStatus;
  readonly prefix: string;
  readonly currentSessionId: string | null;
  readonly lastSequenceNumber: number;
  readonly capacityCap: number | null;
  readonly countedSessionTickets: number;
}

interface QueueNames {
  readonly orgNameAr: string | null;
  readonly orgNameEn: string | null;
  readonly queueNameAr: string | null;
  readonly queueNameEn: string | null;
}

interface QueueProjection extends QueueNames {
  readonly status: QueueStatus;
  readonly waitingTicketIds: readonly string[];
  readonly activeTicketStatus: "called" | "serving" | null;
  readonly effectiveAvgServiceMinutes: number;
  readonly capacityCap: number | null;
  readonly countedSessionTickets: number;
}

interface OrganizationRecord {
  readonly nameAr: string | null;
  readonly nameEn: string | null;
  readonly deletedAt: Timestamp | null;
}

interface CustomerRecord {
  readonly role: "customer";
  readonly displayName: string;
}

interface QueueJoinDeps {
  readonly db: Firestore;
  readonly hostingOrigin: string | null;
  readonly now?: () => Date;
}

async function requireCustomer(
  tx: Transaction,
  userRef: DocumentReference,
): Promise<CustomerRecord> {
  const data = (await tx.get(userRef)).data();
  if (data?.["role"] !== "customer") {
    throw createDawrError("forbidden_role");
  }
  return data as unknown as CustomerRecord;
}

function newWaitingTicket(
  ids: { ticketId: string; queueId: string; orgId: string; sessionId: string },
  names: QueueNames,
  customer: { uid: string; displayName: string },
  sequence: { prefix: string; number: number },
  now: Date,
) {
  return {
    ...ids,
    ...names,
    ticketNumber: formatTicketNumber(sequence.prefix, sequence.number),
    sequenceNumber: sequence.number,
    isWalkIn: false,
    customerUid: customer.uid,
    displayLabel: customer.displayName,
    status: "waiting" as const,
    joinedAt: Timestamp.fromDate(now),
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
}

function toTicket(record: ReturnType<typeof newWaitingTicket>) {
  return {
    ticketId: record.ticketId,
    queueId: record.queueId,
    orgId: record.orgId,
    sessionId: record.sessionId,
    orgNameAr: record.orgNameAr,
    orgNameEn: record.orgNameEn,
    queueNameAr: record.queueNameAr,
    queueNameEn: record.queueNameEn,
    ticketNumber: record.ticketNumber,
    sequenceNumber: record.sequenceNumber,
    isWalkIn: record.isWalkIn,
    customerUid: record.customerUid,
    displayLabel: record.displayLabel,
    status: record.status,
    joinedAt: toIsoUtcString(record.joinedAt.toDate()),
    calledAt: record.calledAt,
    graceExpiresAt: record.graceExpiresAt,
    servingStartedAt: record.servingStartedAt,
    completedAt: record.completedAt,
    finalizedAt: record.finalizedAt,
    waitDurationSeconds: record.waitDurationSeconds,
    serviceDurationSeconds: record.serviceDurationSeconds,
    reviewed: record.reviewed,
  };
}

export class QueueJoinService {
  private readonly db: Firestore;
  private readonly now: () => Date;

  constructor(private readonly deps: QueueJoinDeps) {
    this.db = deps.db;
    this.now = deps.now ?? (() => new Date());
  }

  async lookup(uid: string, raw: unknown) {
    const { code } = await this.beginAttempt(uid, "lookupQueue", raw);
    return this.db.runTransaction(async (tx) => {
      const { mapping, projection } = await this.loadQueue(tx, code);
      const activeTickets = await this.readActiveTickets(tx, uid);
      const existing = activeTickets.docs.find((doc) => doc.get("queueId") === mapping.queueId);

      return {
        preview: {
          queueId: mapping.queueId,
          orgId: mapping.orgId,
          orgNameAr: projection.orgNameAr,
          orgNameEn: projection.orgNameEn,
          queueNameAr: projection.queueNameAr,
          queueNameEn: projection.queueNameEn,
          status: projection.status,
          waitingCount: projection.waitingTicketIds.length,
          hasActiveTicket: projection.activeTicketStatus !== null,
          effectiveAvgServiceMinutes: projection.effectiveAvgServiceMinutes,
          capacityCap: projection.capacityCap,
          countedSessionTickets: projection.countedSessionTickets,
          existingTicketId: existing?.id ?? null,
        },
      };
    });
  }

  async join(uid: string, raw: unknown) {
    const { code, userRef } = await this.beginAttempt(uid, "joinQueue", raw);
    const ticketRef = this.db.collection("tickets").doc();

    return this.db.runTransaction(async (tx) => {
      // Read the Customer before querying active Tickets so joins across Queues
      // serialize on the same DB-01 document.
      const customer = await requireCustomer(tx, userRef);
      const { mapping, queueRef, queue, projectionRef, projection, org } =
        await this.loadQueue(tx, code);
      const cooldown = await tx.get(this.db.doc(`rejoinCooldowns/${uid}_${mapping.queueId}`));
      const activeTickets = await this.readActiveTickets(tx, uid);
      const existing = activeTickets.docs.find((doc) => doc.get("queueId") === mapping.queueId);
      const now = this.now();
      const sessionId = requireJoinable(
        queue,
        existing?.id,
        activeTickets.size,
        toDateFromTimestampLike(cooldown.get("expiresAt")),
        now,
      );

      const sequenceNumber = queue.lastSequenceNumber + 1;
      const countedSessionTickets = queue.countedSessionTickets + 1;
      const record = newWaitingTicket(
        { ticketId: ticketRef.id, queueId: mapping.queueId, orgId: mapping.orgId, sessionId },
        { orgNameAr: org.nameAr, orgNameEn: org.nameEn, queueNameAr: queue.nameAr, queueNameEn: queue.nameEn },
        { uid, displayName: customer.displayName },
        { prefix: queue.prefix, number: sequenceNumber },
        now,
      );

      tx.update(userRef, { lastJoinAt: record.joinedAt });
      tx.update(queueRef, { lastSequenceNumber: sequenceNumber, countedSessionTickets, updatedAt: record.joinedAt });
      tx.create(ticketRef, record);
      tx.update(projectionRef, {
        waitingTicketIds: [...projection.waitingTicketIds, ticketRef.id],
        countedSessionTickets,
        updatedAt: record.joinedAt,
      });
      return { ticket: toTicket(record) };
    });
  }

  private async beginAttempt(uid: string, action: QueueAction, raw: unknown) {
    const input = readCodeOrUrl(raw);
    const { hostingOrigin } = this.deps;
    if (hostingOrigin === null) {
      throw createDawrError("internal_error");
    }

    const userRef = this.db.doc(`users/${uid}`);
    // Commit DB-14 independently so failed Queue code guesses count.
    await this.db.runTransaction(async (tx) => {
      await requireCustomer(tx, userRef);
      await consumeRateLimit(this.db, tx, { action, scopeId: uid, now: this.now() });
    });
    return { code: readQueueCode(input, hostingOrigin), userRef };
  }

  private async loadQueue(tx: Transaction, code: string) {
    const mapping = (await tx.get(this.db.doc(`queueCodes/${code}`))).data() as
      QueueCodeRecord | undefined;
    if (!mapping) {
      throw createDawrError("queue_code_invalid");
    }

    const queueRef = this.db.doc(`queues/${mapping.queueId}`);
    const projectionRef = this.db.doc(`publicQueueProjections/${mapping.queueId}`);
    const orgRef = this.db.doc(`organizations/${mapping.orgId}`);
    const [queueSnap, projectionSnap, orgSnap] = await tx.getAll(queueRef, projectionRef, orgRef);
    const queue = queueSnap?.data() as QueueRecord | undefined;
    const org = orgSnap?.data() as OrganizationRecord | undefined;
    if (!queue || queue.archived || queue.fallbackCode !== code ||
        queue.orgId !== mapping.orgId || !org || org.deletedAt !== null) {
      throw createDawrError("queue_code_invalid");
    }

    const projection = projectionSnap?.data() as QueueProjection | undefined;
    if (!projection) {
      throw createDawrError("internal_error");
    }
    return { mapping, queueRef, queue, projectionRef, projection, org };
  }

  private readActiveTickets(tx: Transaction, uid: string) {
    // QR-21 serves all active Tickets for this Customer, with no Queue filter.
    return tx.get(this.db.collection("tickets")
      .where("customerUid", "==", uid)
      .where("status", "in", ACTIVE_TICKET_STATUSES)
      .orderBy("joinedAt"));
  }
}
