import { spawnSync } from "node:child_process";
import {
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  statSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import {
  DocumentReference,
  GeoPoint,
  Timestamp,
  type Firestore,
} from "firebase-admin/firestore";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import {
  FIRESTORE_COLLECTIONS,
  MAX_RETENTION_MS,
  buildArchiveFilename,
  createTargetFirestore,
  decodeDocumentData,
  decryptSnapshotJson,
  resolveTargetConfig,
  type FirestoreCollectionName,
} from "../../src";

const BACKUP_ROOT = path.resolve(__dirname, "../..");
const REPO_ROOT = path.resolve(__dirname, "../../../..");
const COMPILED_CLI = path.join(BACKUP_ROOT, "lib", "cli.js");
const TEST_PROJECT_ID = "demo-dawr-backup";
const TEST_PASSPHRASE = "emulator-only-synthetic-passphrase-24plus!";

const SENTINEL_PLAINTEXT_MARKERS = [
  "نور حسن",
  "Synthetic Display Name 42",
  "synthetic-fcm-token-998877",
  "Synthetic Engineering Affairs",
  "secret-admin-note-do-not-leak",
  TEST_PASSPHRASE,
];

function invokeExportCli(args: string[], stdinSecret: string): {
  status: number | null;
  stdout: string;
  stderr: string;
} {
  const cleanEnv: NodeJS.ProcessEnv = {
    PATH: process.env["PATH"] ?? "",
    SystemRoot: process.env["SystemRoot"] ?? "",
    FIRESTORE_EMULATOR_HOST: process.env["FIRESTORE_EMULATOR_HOST"],
    GCLOUD_PROJECT: TEST_PROJECT_ID,
  };

  const result = spawnSync(process.execPath, [COMPILED_CLI, ...args], {
    cwd: BACKUP_ROOT,
    encoding: "utf8",
    input: `${stdinSecret}\n`,
    env: cleanEnv,
  });

  return {
    status: result.status,
    stdout: result.stdout ?? "",
    stderr: result.stderr ?? "",
  };
}

function buildSeedData(
  firestore: Firestore,
): Partial<Record<FirestoreCollectionName, Record<string, Record<string, unknown>>>> {
  const microTs1 = new Timestamp(1766052000, 987654000);
  const microTs2 = new Timestamp(1766052123, 123456000);
  const zeroTs = new Timestamp(1766053000, 0);

  return {
    users: {
      usr_01: {
        uid: "usr_01",
        role: "customer",
        displayName: "Synthetic Display Name 42",
        language: "ar",
        orgId: null,
        memberRole: null,
        assignedQueueIds: [],
        hasFcmToken: true,
        lastJoinAt: microTs1,
        createdAt: microTs2,
        updatedAt: zeroTs,
      },
    },
    userPrivate: {
      usr_01: {
        uid: "usr_01",
        fcmToken: "synthetic-fcm-token-998877",
        updatedAt: microTs1,
      },
    },
    organizations: {
      org_01: {
        orgId: "org_01",
        nameAr: "نور حسن",
        nameEn: "Synthetic Engineering Affairs",
        category: "university_office",
        adminUid: "usr_admin_01",
        activeQueueCount: 1,
        staffCount: 1,
        activePrefixes: { A: "que_01" },
        deletedAt: null,
        purgeChildrenAt: null,
        geoProbe: new GeoPoint(30.0444, 31.2357),
        rawProbe: Buffer.from([1, 2, 3, 254]),
        linkedRef: firestore.doc("users/usr_01"),
        createdAt: microTs1,
        updatedAt: microTs2,
      },
    },
    staffMembers: {
      org_01_usr_staff_01: {
        orgId: "org_01",
        uid: "usr_staff_01",
        displayName: "Synthetic Staff",
        memberRole: "staff",
        assignedQueueIds: ["que_01"],
        joinedAt: microTs1,
        updatedAt: microTs1,
      },
    },
    staffInvites: {
      inv_01: {
        inviteId: "inv_01",
        orgId: "org_01",
        inviteCode: "W4K9R2NP",
        email: null,
        assignedQueueIds: ["que_01"],
        status: "pending",
        expiresAt: microTs2,
        redeemedByUid: null,
        purgeAt: microTs2,
        createdAt: microTs1,
        updatedAt: microTs1,
      },
    },
    inviteCodes: {
      W4K9R2NP: {
        inviteCode: "W4K9R2NP",
        inviteId: "inv_01",
        orgId: "org_01",
        createdAt: microTs1,
      },
    },
    queues: {
      que_01: {
        queueId: "que_01",
        orgId: "org_01",
        nameAr: "شباك الشهادات",
        nameEn: "Certificates Window",
        prefix: "A",
        fallbackCode: "K7M4P9",
        qrUrl: "https://dawr-staging.web.app/q/K7M4P9",
        status: "open",
        archived: false,
        defaultServiceMinutes: 5,
        alertThreshold: 2,
        graceTimerMinutes: 3,
        capacityCap: 100,
        effectiveAvgServiceMinutes: 5.5,
        currentSessionId: "ses_20261218_01",
        assignedStaffUids: ["usr_staff_01"],
        rollingValidServiceSeconds: [300, 330, 360],
        lastSequenceNumber: 1,
        countedSessionTickets: 1,
        activeTicketId: null,
        activeTicketNumber: null,
        activeTicketStatus: null,
        createdAt: microTs1,
        updatedAt: microTs2,
      },
    },
    queueCodes: {
      K7M4P9: {
        fallbackCode: "K7M4P9",
        queueId: "que_01",
        orgId: "org_01",
        createdAt: microTs1,
      },
    },
    publicQueueProjections: {
      que_01: {
        queueId: "que_01",
        orgId: "org_01",
        orgNameAr: "نور حسن",
        orgNameEn: "Synthetic Engineering Affairs",
        queueNameAr: "شباك الشهادات",
        queueNameEn: "Certificates Window",
        status: "open",
        sessionId: "ses_20261218_01",
        effectiveAvgServiceMinutes: 5.5,
        capacityCap: 100,
        countedSessionTickets: 1,
        waitingTicketIds: ["tkt_01"],
        nowServingNumber: null,
        activeTicketStatus: null,
        updatedAt: microTs2,
      },
    },
    tickets: {
      tkt_01: {
        ticketId: "tkt_01",
        queueId: "que_01",
        orgId: "org_01",
        sessionId: "ses_20261218_01",
        ticketNumber: "A-001",
        sequenceNumber: 1,
        isWalkIn: false,
        customerUid: "usr_01",
        displayLabel: "Synthetic Display Name 42",
        status: "waiting",
        joinedAt: microTs1,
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
        statsDateCairo: "2026-12-18",
        purgeAt: null,
      },
    },
    // Leave rejoinCooldowns and reviews empty to verify empty-collection preservation.
    dailyQueueStats: {
      "que_01_2026-12-18": {
        orgId: "org_01",
        queueId: "que_01",
        dateCairo: "2026-12-18",
        staffReadableUntil: microTs2,
        totalServed: 0,
        hourlyCounts: { "10": 1 },
        updatedAt: microTs1,
      },
    },
    rateLimits: {
      usr_01_lookupQueue: {
        scopeId: "usr_01",
        action: "lookupQueue",
        windowStart: microTs1,
        count: 1,
        updatedAt: microTs2,
      },
    },
    idempotencyKeys: {
      usr_01_req_01: {
        uid: "usr_01",
        requestId: "550e8400-e29b-41d4-a716-446655440004",
        operation: "createQueue",
        responseSnapshot: {
          note: "secret-admin-note-do-not-leak",
        },
        expiresAt: microTs2,
        createdAt: microTs1,
      },
    },
  };
}

describe("Isolated Firestore Emulator encrypted export", () => {
  let firestore: Firestore;
  let cleanupClient: () => Promise<void>;
  let seedData: Partial<
    Record<FirestoreCollectionName, Record<string, Record<string, unknown>>>
  >;
  let outDir: string;

  beforeAll(async () => {
    const resolved = resolveTargetConfig({
      target: "emulator",
      projectId: TEST_PROJECT_ID,
      env: process.env,
    });
    const client = createTargetFirestore(resolved);
    firestore = client.firestore;
    cleanupClient = client.cleanup;

    // Clear all 15 collections first so the emulator fixture starts clean.
    for (const collectionName of FIRESTORE_COLLECTIONS) {
      const existing = await firestore.collection(collectionName).get();
      for (const doc of existing.docs) {
        await doc.ref.delete();
      }
    }

    seedData = buildSeedData(firestore);
    for (const [collectionName, docs] of Object.entries(seedData)) {
      if (!docs) continue;
      for (const [docId, docData] of Object.entries(docs)) {
        await firestore.collection(collectionName).doc(docId).set(docData);
      }
    }

    outDir = mkdtempSync(path.join(tmpdir(), "dawr-emulator-backup-"));
  });

  afterAll(async () => {
    if (firestore) {
      for (const collectionName of FIRESTORE_COLLECTIONS) {
        const existing = await firestore.collection(collectionName).get();
        for (const doc of existing.docs) {
          await doc.ref.delete();
        }
      }
    }
    if (cleanupClient) {
      await cleanupClient();
    }
    if (outDir && existsSync(outDir)) {
      rmSync(outDir, { recursive: true, force: true });
    }
  });

  it("exports identical synthetic fixtures twice with distinct salt/IV/ciphertext, lossless in-memory decryption, and zero plaintext exposure", () => {
    const firstRun = invokeExportCli(
      ["export", "--target", "emulator", "--project", TEST_PROJECT_ID, "--out-dir", outDir],
      TEST_PASSPHRASE,
    );
    expect(firstRun.status).toBe(0);
    expect(firstRun.stderr).toBe("");

    const secondRun = invokeExportCli(
      ["export", "--target", "emulator", "--project", TEST_PROJECT_ID, "--out-dir", outDir],
      TEST_PASSPHRASE,
    );
    expect(secondRun.status).toBe(0);
    expect(secondRun.stderr).toBe("");

    const extractArchivePath = (stdout: string): string => {
      const match = /^Archive:\s*(.+)$/m.exec(stdout);
      expect(match?.[1]).toBeTruthy();
      return match![1]!.trim();
    };

    const firstPath = extractArchivePath(firstRun.stdout);
    const secondPath = extractArchivePath(secondRun.stdout);
    expect(firstPath).not.toBe(secondPath);

    if (process.platform !== "win32") {
      expect(statSync(firstPath).mode & 0o777).toBe(0o600);
      expect(statSync(secondPath).mode & 0o777).toBe(0o600);
    }

    const firstRaw = readFileSync(firstPath, "utf8");
    const secondRaw = readFileSync(secondPath, "utf8");

    for (const marker of SENTINEL_PLAINTEXT_MARKERS) {
      expect(firstRaw).not.toContain(marker);
      expect(secondRaw).not.toContain(marker);
      expect(firstRun.stdout).not.toContain(marker);
      expect(firstRun.stderr).not.toContain(marker);
      expect(secondRun.stdout).not.toContain(marker);
      expect(secondRun.stderr).not.toContain(marker);
    }

    const env1 = JSON.parse(firstRaw) as Record<string, unknown>;
    const env2 = JSON.parse(secondRaw) as Record<string, unknown>;
    expect(env1["version"]).toBe(1);
    expect(env1["alg"]).toBe("scrypt-aes-256-gcm");
    expect(env1["salt"]).not.toBe(env2["salt"]);
    expect(env1["iv"]).not.toBe(env2["iv"]);
    expect(env1["ciphertext"]).not.toBe(env2["ciphertext"]);

    const decrypted1 = decryptSnapshotJson(env1, TEST_PASSPHRASE);
    const decrypted2 = decryptSnapshotJson(env2, TEST_PASSPHRASE);

    expect(Object.keys(decrypted1.collections)).toEqual([...FIRESTORE_COLLECTIONS]);
    expect(Object.keys(decrypted2.collections)).toEqual([...FIRESTORE_COLLECTIONS]);
    expect(decrypted1.collections).toEqual(decrypted2.collections);

    // Empty collections remain explicitly represented.
    expect(decrypted1.collections.rejoinCooldowns).toEqual([]);
    expect(decrypted1.collections.reviews).toEqual([]);

    // Verify lossless native Timestamp precision, GeoPoint, Bytes, and DocumentReference.
    expect(decrypted1.collections.users[0]?.id).toBe("usr_01");
    const decodedUser = decodeDocumentData(
      decrypted1.collections.users[0]!.data,
      firestore,
    );
    expect(decodedUser["lastJoinAt"]).toBeInstanceOf(Timestamp);
    expect((decodedUser["lastJoinAt"] as Timestamp).seconds).toBe(1766052000);
    expect((decodedUser["lastJoinAt"] as Timestamp).nanoseconds).toBe(987654000);
    expect((decodedUser["createdAt"] as Timestamp).nanoseconds).toBe(123456000);
    expect((decodedUser["updatedAt"] as Timestamp).nanoseconds).toBe(0);

    const decodedOrg = decodeDocumentData(
      decrypted1.collections.organizations[0]!.data,
      firestore,
    );
    expect(decodedOrg["geoProbe"]).toBeInstanceOf(GeoPoint);
    expect((decodedOrg["geoProbe"] as GeoPoint).latitude).toBeCloseTo(30.0444);
    expect(Buffer.isBuffer(decodedOrg["rawProbe"])).toBe(true);
    expect(decodedOrg["linkedRef"]).toBeInstanceOf(DocumentReference);
    expect((decodedOrg["linkedRef"] as DocumentReference).path).toBe("users/usr_01");
  });

  it("refuses to write an archive inside the repository checkout", () => {
    const insideCheckout = path.join(
      REPO_ROOT,
      "scripts",
      "backup",
      "should-never-exist.bak.enc",
    );
    const res = invokeExportCli(
      [
        "export",
        "--target",
        "emulator",
        "--project",
        TEST_PROJECT_ID,
        "--out",
        insideCheckout,
      ],
      TEST_PASSPHRASE,
    );

    expect(res.status).not.toBe(0);
    expect(res.stderr).toMatch(/checkout|repository/i);
    expect(existsSync(insideCheckout)).toBe(false);
  });

  it("rotates excess and expired emulator snapshots on capture without touching other environments or unrelated files", () => {
    const isolatedOutDir = mkdtempSync(path.join(tmpdir(), "dawr-emulator-rotate-"));
    try {
      const emuDir = path.join(isolatedOutDir, "emulator");
      const stagingDir = path.join(isolatedOutDir, "staging");
      mkdirSync(emuDir);
      mkdirSync(stagingDir);

      // Seed 1 expired (>30d) + 2 recent emulator archives, 1 staging archive, and 1 unrelated file.
      const oldExpired = path.join(
        emuDir,
        buildArchiveFilename("emulator", new Date(Date.now() - MAX_RETENTION_MS - 60_000)),
      );
      const olderRecent = path.join(
        emuDir,
        buildArchiveFilename("emulator", new Date(Date.now() - 5 * 24 * 60 * 60 * 1000)),
      );
      const newerRecent = path.join(
        emuDir,
        buildArchiveFilename("emulator", new Date(Date.now() - 2 * 24 * 60 * 60 * 1000)),
      );
      const stagingPreserved = path.join(
        stagingDir,
        buildArchiveFilename("staging", new Date(Date.now() - 45 * 24 * 60 * 60 * 1000)),
      );
      const unrelated = path.join(emuDir, "notes.txt");

      for (const file of [oldExpired, olderRecent, newerRecent, stagingPreserved]) {
        writeFileSync(file, "{}", "utf8");
      }
      writeFileSync(unrelated, "preserve me", "utf8");

      // Two captures bring total recent emulator archives to 4 -> oldestRecent is rotated out too.
      const first = invokeExportCli(
        ["export", "--target", "emulator", "--project", TEST_PROJECT_ID, "--out-dir", isolatedOutDir],
        TEST_PASSPHRASE,
      );
      expect(first.status).toBe(0);
      expect(existsSync(oldExpired)).toBe(false);
      expect(existsSync(olderRecent)).toBe(true);
      expect(existsSync(newerRecent)).toBe(true);

      const second = invokeExportCli(
        ["export", "--target", "emulator", "--project", TEST_PROJECT_ID, "--out-dir", isolatedOutDir],
        TEST_PASSPHRASE,
      );
      expect(second.status).toBe(0);
      expect(second.stdout).toContain("Rotated 1");
      expect(existsSync(olderRecent)).toBe(false);
      expect(existsSync(newerRecent)).toBe(true);
      expect(existsSync(stagingPreserved)).toBe(true);
      expect(existsSync(unrelated)).toBe(true);

      // Standalone rotate exits 0 with 3 kept and 0 deleted.
      const rotateRes = invokeExportCli(
        ["rotate", "--target", "emulator", "--out-dir", isolatedOutDir],
        "",
      );
      expect(rotateRes.status).toBe(0);
      expect(rotateRes.stdout).toContain("Rotated 0");
      expect(rotateRes.stdout).toContain("3 kept");
    } finally {
      rmSync(isolatedOutDir, { recursive: true, force: true });
    }
  });
});
