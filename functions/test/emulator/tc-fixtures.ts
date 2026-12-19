import { randomUUID } from "node:crypto";
import type { Auth } from "firebase-admin/auth";
import { Timestamp, type Firestore } from "firebase-admin/firestore";
import { expect } from "vitest";
import type { QueueStatus, TicketStatus } from "../../src/shared";
import type { IsolatedEmulatorEnv } from "./guard";

const run = randomUUID().replaceAll("-", "").slice(0, 12);
let nextId = 0;

export function tcId(): string {
  return `tc${run}${(++nextId).toString().padStart(6, "0")}`;
}

export const tcJoinedAt = Timestamp.fromDate(new Date("2026-12-17T21:59:00Z"));
export const tcCalledAt = Timestamp.fromDate(new Date("2026-12-17T21:59:30Z"));
export const tcStatsDay = "2026-12-17";

interface TicketSeed {
  readonly uid: string | null;
  readonly status?: TicketStatus;
  readonly isWalkIn?: boolean;
  readonly alerted?: boolean;
  readonly priorSession?: boolean;
}

export class TcFixtures {
  private readonly paths = new Set<string>();
  private readonly authUids = new Set<string>();

  constructor(
    readonly db: Firestore,
    private readonly auth: Auth,
    private readonly env: IsolatedEmulatorEnv,
  ) {}

  doc(path: string) {
    this.paths.add(path);
    return this.db.doc(path);
  }

  async cleanup() {
    if (this.paths.size > 0) {
      const batch = this.db.batch();
      for (const path of this.paths) {
        batch.delete(this.db.doc(path));
      }
      await batch.commit();
      this.paths.clear();
    }
    await Promise.all([...this.authUids].map((uid) => this.auth.deleteUser(uid)));
    this.authUids.clear();
  }

  async customer(role: "customer" | "service_provider" | null = "customer") {
    const uid = tcId();
    const email = `${uid}@example.test`;
    const password = `tc-${run}-fixture`;
    await this.auth.createUser({ uid, email, password });
    this.authUids.add(uid);
    if (role !== null) {
      await this.auth.setCustomUserClaims(uid, { role });
      await this.doc(`users/${uid}`).set({
        uid,
        role,
        displayName: `tc Customer ${uid}`,
        language: "en",
        orgId: null,
        memberRole: null,
        assignedQueueIds: [],
        hasFcmToken: false,
        lastJoinAt: null,
        createdAt: tcJoinedAt,
        updatedAt: tcJoinedAt,
      });
    }
    const response = await fetch(
      `http://${this.env.auth.raw}/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=tc-demo`,
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ email, password, returnSecureToken: true }),
      },
    );
    expect(response.status).toBe(200);
    const { idToken } = (await response.json()) as { idToken: string };
    return { uid, idToken };
  }

  async queue(
    seeds: readonly TicketSeed[],
    options: {
      readonly status?: QueueStatus;
      readonly count?: number;
      readonly threshold?: number;
    } = {},
  ) {
    const queueId = tcId();
    const orgId = tcId();
    const sessionId = tcId();
    const orgNameEn = `tc Org ${orgId}`;
    const queueNameEn = `tc Queue ${queueId}`;
    const tickets = seeds.map((seed, index) => {
      const ticketId = tcId();
      const status = seed.status ?? "waiting";
      const called = status === "called";
      const serving = status === "serving";
      const completed = status === "completed" || status === "completed_auto_closed";
      const terminal = completed || status === "missed" || status === "canceled";
      return {
        ref: this.doc(`tickets/${ticketId}`),
        data: {
          ticketId,
          queueId,
          orgId,
          sessionId: seed.priorSession ? tcId() : sessionId,
          orgNameAr: null,
          orgNameEn,
          queueNameAr: null,
          queueNameEn,
          sequenceNumber: index + 1,
          ticketNumber: `A-${(index + 1).toString().padStart(3, "0")}`,
          isWalkIn: seed.isWalkIn ?? false,
          customerUid: seed.uid,
          displayLabel: seed.uid === null ? null : `tc Customer ${seed.uid}`,
          status,
          joinedAt: tcJoinedAt,
          calledAt: called || serving || completed || status === "missed" ? tcCalledAt : null,
          graceExpiresAt: called ? Timestamp.fromMillis(tcCalledAt.toMillis() + 180_000) : null,
          servingStartedAt: serving || completed ? tcCalledAt : null,
          completedAt: completed ? Timestamp.fromMillis(tcCalledAt.toMillis() + 60_000) : null,
          finalizedAt: terminal ? Timestamp.fromMillis(tcCalledAt.toMillis() + 60_000) : null,
          waitDurationSeconds: serving || completed ? 30 : null,
          serviceDurationSeconds: status === "completed" ? 60 : null,
          reviewed: false,
          callNonce: called ? randomUUID() : null,
          approachingAlertSent: seed.alerted ?? false,
          statsDateCairo: tcStatsDay,
          purgeAt: terminal ? Timestamp.fromMillis(tcCalledAt.toMillis() + 60_000 + 365 * 86_400_000) : null,
        },
      };
    });
    const active = tickets.find(({ data }) => data.status === "called" || data.status === "serving");
    const status = options.status ?? "open";
    const countedSessionTickets = options.count ?? tickets.length;
    const queue = this.doc(`queues/${queueId}`);
    const projection = this.doc(`publicQueueProjections/${queueId}`);
    const stats = this.doc(`dailyQueueStats/${queueId}_${tcStatsDay}`);
    const cooldown = (uid: string) => this.doc(`rejoinCooldowns/${uid}_${queueId}`);
    const batch = this.db.batch();
    batch.set(queue, {
      queueId, orgId, nameAr: null, nameEn: queueNameEn, prefix: "A",
      fallbackCode: "TC2345", qrUrl: "https://example.test/q/TC2345",
      status, archived: false, defaultServiceMinutes: 5,
      alertThreshold: options.threshold ?? 2, graceTimerMinutes: 3, capacityCap: 10,
      effectiveAvgServiceMinutes: 5, currentSessionId: sessionId, assignedStaffUids: [],
      rollingValidServiceSeconds: [], lastSequenceNumber: countedSessionTickets, countedSessionTickets,
      activeTicketId: active?.data.ticketId ?? null,
      activeTicketNumber: active?.data.ticketNumber ?? null,
      activeTicketStatus: active?.data.status ?? null,
      createdAt: tcJoinedAt, updatedAt: tcJoinedAt,
    });
    batch.set(projection, {
      queueId, orgId, orgNameAr: null, orgNameEn, queueNameAr: null, queueNameEn,
      status, sessionId, effectiveAvgServiceMinutes: 5, capacityCap: 10, countedSessionTickets,
      waitingTicketIds: tickets
        .filter(({ data }) => data.status === "waiting" && data.sessionId === sessionId)
        .map(({ ref }) => ref.id),
      nowServingNumber: active?.data.ticketNumber ?? null,
      activeTicketStatus: active?.data.status ?? null,
      updatedAt: tcJoinedAt,
    });
    for (const { ref, data } of tickets) {
      batch.set(ref, data);
      if (data.customerUid !== null) {
        cooldown(data.customerUid);
      }
    }
    await batch.commit();
    return { queueId, orgId, sessionId, queue, projection, tickets, stats, cooldown };
  }
}
