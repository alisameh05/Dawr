import {
  FieldValue,
  Timestamp,
  type DocumentReference,
  type Firestore,
  type Transaction,
} from "firebase-admin/firestore";
import { HttpsError } from "firebase-functions/v2/https";
import {
  assertPlainObject,
  buildQueueQrUrl,
  createDawrError,
  createStructuredLogger,
  ETA_MIN_ADAPTED_SAMPLES,
  generateQueueFallbackCode,
  prepareIdempotencyKey,
  QUEUE_CODE_PATTERN,
  readRequiredResourceId,
  readRequiredUuidV4,
  recalculateEffectiveAvgServiceMinutes,
  toIsoUtcString,
  type StructuredLogger,
} from "../../shared";
import { resolveHostingOrigin } from "../../shared/hosting-origin";
import {
  createQueueSettings,
  mergeQueueSettings,
  queueConfig,
  readQueueInput,
  requireOnlyFields,
  sameQueueSettings,
  type OrganizationRecord,
  type QueueRecord,
} from "./config";

const MAX_QUEUES = 5;
const MAX_CODE_ATTEMPTS = 10;

interface QueueCaller {
  readonly uid: string;
  readonly role: unknown;
}

interface QueueManagementDeps {
  readonly db: Firestore;
  readonly now?: () => Date;
  readonly generateCode?: () => string;
  readonly hostingOrigin?: () => string | null;
  readonly logger?: StructuredLogger;
}

export class QueueManagementService {
  private readonly db: Firestore;
  private readonly now: () => Date;
  private readonly generateCode: () => string;
  private readonly hostingOrigin: () => string | null;
  private readonly logger: StructuredLogger;

  constructor(deps: QueueManagementDeps) {
    this.db = deps.db;
    this.now = deps.now ?? (() => new Date());
    this.generateCode = deps.generateCode ?? generateQueueFallbackCode;
    this.hostingOrigin = deps.hostingOrigin ?? (() => resolveHostingOrigin(process.env));
    this.logger = deps.logger ?? createStructuredLogger({ component: "queue-management" });
  }

  async createQueue(caller: QueueCaller | null, rawData: unknown) {
    const uid = this.requireProvider(caller);
    const data = assertPlainObject(rawData);
    const orgId = readRequiredResourceId(data, "orgId");
    const requestId = readRequiredUuidV4(data, "requestId");
    const settings = createQueueSettings(readQueueInput(data, ["orgId", "requestId"]));
    const queueRef = this.db.collection("queues").doc();

    return this.runTransaction("createQueue", async (tx) => {
      const { ref: orgRef, org } = await this.loadAdminOrg(tx, orgId, uid);
      const now = this.now();
      const idempotency = await prepareIdempotencyKey<
        DocumentReference, { queue: ReturnType<typeof queueConfig> }
      >(this.db, tx, { uid, requestId, operation: "createQueue", now });
      if (idempotency.replayed) {
        if (idempotency.responseSnapshot.queue?.orgId !== orgId) {
          throw createDawrError("invalid_input", {
            params: { field: "orgId" },
          });
        }
        return idempotency.responseSnapshot;
      }

      if (org.activeQueueCount >= MAX_QUEUES) {
        throw createDawrError("queue_cap_reached");
      }
      this.checkPrefixAvailable(org, settings.prefix);
      const { codeRef, fallbackCode, qrUrl } = await this.reserveCode(tx);
      const updatedAt = Timestamp.fromDate(now);
      const queueId = queueRef.id;
      const queue: QueueRecord = {
        ...settings,
        queueId,
        orgId,
        fallbackCode,
        qrUrl,
        status: "closed",
        archived: false,
        effectiveAvgServiceMinutes: settings.defaultServiceMinutes,
        currentSessionId: null,
        createdAt: updatedAt,
        updatedAt,
        assignedStaffUids: [],
        rollingValidServiceSeconds: [],
        lastSequenceNumber: 0,
        countedSessionTickets: 0,
        activeTicketId: null,
        activeTicketNumber: null,
        activeTicketStatus: null,
      };
      const response = { queue: queueConfig(queue) };

      tx.set(queueRef, queue);
      tx.set(codeRef, { fallbackCode, queueId, orgId, createdAt: updatedAt });
      tx.set(this.db.doc(`publicQueueProjections/${queueId}`), {
        queueId,
        orgId,
        orgNameAr: org.nameAr,
        orgNameEn: org.nameEn,
        queueNameAr: queue.nameAr,
        queueNameEn: queue.nameEn,
        status: "closed",
        sessionId: null,
        effectiveAvgServiceMinutes: queue.effectiveAvgServiceMinutes,
        alertThreshold: queue.alertThreshold,
        capacityCap: queue.capacityCap,
        countedSessionTickets: 0,
        waitingTicketIds: [],
        nowServingNumber: null,
        activeTicketStatus: null,
        updatedAt,
      });
      tx.update(orgRef, {
        activeQueueCount: org.activeQueueCount + 1,
        activePrefixes: { ...org.activePrefixes, [queue.prefix]: queueId },
        updatedAt,
      });
      idempotency.commit(tx, response);

      return response;
    });
  }

  async updateQueueConfig(caller: QueueCaller | null, rawData: unknown) {
    const uid = this.requireProvider(caller);
    const data = assertPlainObject(rawData);
    const { orgId, queueId } = this.readTarget(data);
    const input = readQueueInput(data, ["orgId", "queueId"]);

    return this.runTransaction("updateQueueConfig", async (tx) => {
      const { ref: orgRef, org } = await this.loadAdminOrg(tx, orgId, uid);
      const { ref: queueRef, queue } = await this.loadQueue(tx, orgId, queueId);
      const settings = mergeQueueSettings(input, queue);
      if (sameQueueSettings(queue, settings)) {
        return { queue: queueConfig(queue) };
      }

      const updatedAt = Timestamp.fromDate(this.now());
      if (settings.prefix !== queue.prefix) {
        if (queue.status !== "closed") {
          throw createDawrError("prefix_locked_while_open");
        }
        this.checkPrefixAvailable(org, settings.prefix, queueId);
        const activePrefixes = { ...org.activePrefixes };
        if (activePrefixes[queue.prefix] === queueId) {
          delete activePrefixes[queue.prefix];
        }
        activePrefixes[settings.prefix] = queueId;
        tx.update(orgRef, { activePrefixes, updatedAt });
      }

      const effectiveAvgServiceMinutes =
        settings.defaultServiceMinutes !== queue.defaultServiceMinutes &&
        queue.rollingValidServiceSeconds.length < ETA_MIN_ADAPTED_SAMPLES
          ? recalculateEffectiveAvgServiceMinutes(
              queue.rollingValidServiceSeconds, settings.defaultServiceMinutes,
            )
          : queue.effectiveAvgServiceMinutes;

      tx.update(queueRef, { ...settings, effectiveAvgServiceMinutes, updatedAt });
      tx.update(this.db.doc(`publicQueueProjections/${queueId}`), {
        queueNameAr: settings.nameAr,
        queueNameEn: settings.nameEn,
        alertThreshold: settings.alertThreshold,
        capacityCap: settings.capacityCap,
        effectiveAvgServiceMinutes,
        updatedAt,
      });
      return {
        queue: queueConfig({ ...queue, ...settings, effectiveAvgServiceMinutes, updatedAt }),
      };
    });
  }

  async regenerateQueueCode(caller: QueueCaller | null, rawData: unknown) {
    const uid = this.requireProvider(caller);
    const data = assertPlainObject(rawData);
    requireOnlyFields(data, ["orgId", "queueId"]);
    const { orgId, queueId } = this.readTarget(data);

    return this.runTransaction("regenerateQueueCode", async (tx) => {
      await this.loadAdminOrg(tx, orgId, uid);
      const { ref: queueRef, queue } = await this.loadQueue(tx, orgId, queueId);
      const { codeRef, fallbackCode, qrUrl } = await this.reserveCode(tx, queue.fallbackCode);
      const updatedAt = Timestamp.fromDate(this.now());

      tx.set(codeRef, { fallbackCode, queueId, orgId, createdAt: updatedAt });
      tx.delete(this.db.doc(`queueCodes/${queue.fallbackCode}`));
      tx.update(queueRef, { fallbackCode, qrUrl, updatedAt });
      return { queueId, fallbackCode, qrUrl, updatedAt: toIsoUtcString(updatedAt.toDate()) };
    });
  }

  async archiveQueue(caller: QueueCaller | null, rawData: unknown) {
    const uid = this.requireProvider(caller);
    const data = assertPlainObject(rawData);
    requireOnlyFields(data, ["orgId", "queueId"]);
    const { orgId, queueId } = this.readTarget(data);

    return this.runTransaction("archiveQueue", async (tx) => {
      const { ref: orgRef, org } = await this.loadAdminOrg(tx, orgId, uid);
      const { ref: queueRef, queue } = await this.loadQueue(tx, orgId, queueId, true);
      if (queue.archived) {
        return { queueId, archived: true, updatedAt: toIsoUtcString(queue.updatedAt.toDate()) };
      }

      await this.requireEmptyClosedQueue(tx, queue);
      const staff = await tx.get(this.db.collection("staffMembers").where("orgId", "==", orgId));
      const assigned = staff.docs.filter((doc) => {
        const ids: unknown = doc.get("assignedQueueIds");
        return Array.isArray(ids) && ids.includes(queueId);
      });
      const users = await Promise.all(assigned.map((doc) =>
        tx.get(this.db.doc(`users/${doc.get("uid") as string}`)),
      ));

      const updatedAt = Timestamp.fromDate(this.now());
      const activePrefixes = { ...org.activePrefixes };
      if (activePrefixes[queue.prefix] === queueId) {
        delete activePrefixes[queue.prefix];
      }
      tx.update(orgRef, { activeQueueCount: org.activeQueueCount - 1, activePrefixes, updatedAt });
      tx.update(queueRef, { archived: true, assignedStaffUids: [], updatedAt });
      tx.delete(this.db.doc(`queueCodes/${queue.fallbackCode}`));

      const unassign = { assignedQueueIds: FieldValue.arrayRemove(queueId), updatedAt };
      for (const member of assigned) {
        tx.update(member.ref, unassign);
      }
      for (const user of users) {
        if (user.exists && user.get("orgId") === orgId) {
          tx.update(user.ref, unassign);
        }
      }
      return { queueId, archived: true, updatedAt: toIsoUtcString(updatedAt.toDate()) };
    });
  }

  private readTarget(data: Record<string, unknown>) {
    return {
      orgId: readRequiredResourceId(data, "orgId"),
      queueId: readRequiredResourceId(data, "queueId"),
    };
  }

  private async loadQueue(tx: Transaction, orgId: string, queueId: string, includeArchived = false) {
    const ref = this.db.doc(`queues/${queueId}`);
    const queue = (await tx.get(ref)).data() as QueueRecord | undefined;
    if (queue === undefined) {
      throw createDawrError("not_found");
    }
    if (queue.orgId !== orgId) {
      throw createDawrError("forbidden_org_access");
    }
    if (queue.archived && !includeArchived) {
      throw createDawrError("not_found");
    }
    return { ref, queue };
  }

  private async requireEmptyClosedQueue(tx: Transaction, queue: QueueRecord) {
    if (queue.status !== "closed" || queue.activeTicketId !== null) {
      throw createDawrError("queues_not_closed");
    }
    const projection = await tx.get(this.db.doc(`publicQueueProjections/${queue.queueId}`));
    const waitingIds: unknown = projection.get("waitingTicketIds");
    if (!Array.isArray(waitingIds) || waitingIds.length !== 0 ||
        projection.get("activeTicketStatus") !== null) {
      throw createDawrError("queues_not_closed");
    }
    // DB-07 has no session before first open. QR-23 covers any active DB-10 rows
    // that remain in the last session after the Queue and projection are closed.
    if (queue.currentSessionId !== null) {
      const activeTickets = this.db.collection("tickets")
        .where("orgId", "==", queue.orgId)
        .where("queueId", "==", queue.queueId)
        .where("sessionId", "==", queue.currentSessionId)
        .where("status", "in", ["waiting", "called", "serving"])
        .orderBy("sequenceNumber")
        .limit(1);
      if (!(await tx.get(activeTickets)).empty) {
        throw createDawrError("queues_not_closed");
      }
    }
  }

  private requireProvider(caller: QueueCaller | null): string {
    if (caller === null) {
      throw createDawrError("unauthenticated");
    }
    if (caller.role !== "service_provider") {
      throw createDawrError("forbidden_role");
    }
    return caller.uid;
  }

  private async loadAdminOrg(tx: Transaction, orgId: string, uid: string) {
    const ref = this.db.doc(`organizations/${orgId}`);
    const org = (await tx.get(ref)).data() as OrganizationRecord | undefined;
    if (org === undefined) {
      throw createDawrError("not_found");
    }
    if (org.deletedAt !== null || org.adminUid !== uid) {
      throw createDawrError("forbidden_org_access");
    }
    return { ref, org };
  }

  private checkPrefixAvailable(org: OrganizationRecord, prefix: string, queueId?: string) {
    const owner = org.activePrefixes[prefix];
    if (owner !== undefined && owner !== queueId) {
      throw createDawrError("prefix_already_used");
    }
  }

  private async reserveCode(tx: Transaction, retiredCode?: string) {
    const origin = this.hostingOrigin();
    if (origin === null) {
      throw new Error("Queue Hosting origin is unavailable.");
    }
    for (let attempt = 0; attempt < MAX_CODE_ATTEMPTS; attempt++) {
      const fallbackCode = this.generateCode();
      if (!QUEUE_CODE_PATTERN.test(fallbackCode) || fallbackCode === retiredCode) {
        continue;
      }
      const codeRef = this.db.doc(`queueCodes/${fallbackCode}`);
      if (!(await tx.get(codeRef)).exists) {
        return { codeRef, fallbackCode, qrUrl: buildQueueQrUrl(origin, fallbackCode) };
      }
    }
    throw createDawrError("conflict_retry");
  }

  private async runTransaction<T>(operation: string, execute: (tx: Transaction) => Promise<T>) {
    try {
      return await this.db.runTransaction(execute);
    } catch (error) {
      if (error instanceof HttpsError) {
        throw error;
      }
      const code = (error as { code?: unknown } | null)?.code;
      if (code === 10 || code === "ABORTED" || code === "aborted") {
        throw createDawrError("conflict_retry");
      }
      if (code === 14 || code === "UNAVAILABLE" || code === "unavailable") {
        throw createDawrError("service_unavailable");
      }
      this.logger.error("queue_command_failed", { operation, errorCode: "internal_error" });
      throw createDawrError("internal_error");
    }
  }
}
