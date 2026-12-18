import { spawnSync } from "node:child_process";
import {
  existsSync,
  mkdtempSync,
  readFileSync,
  rmSync,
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
  createTargetFirestore,
  encodeDocumentData,
  encryptSnapshotJson,
  resolveTargetConfig,
  type FirestoreCollectionName,
  type SerializedDocument,
  type SnapshotPayload,
} from "../../src";

const BACKUP_ROOT = path.resolve(__dirname, "../..");
const COMPILED_CLI = path.join(BACKUP_ROOT, "lib", "cli.js");
const TEST_PROJECT_ID = "demo-dawr-backup";
const TEST_PASSPHRASE = "emulator-only-restore-passphrase-24plus!";
const WRONG_PASSPHRASE = "wrong-emulator-restore-passphrase-24plus!";

const SENTINEL_PLAINTEXT_MARKERS = [
  "نور حسن",
  "Synthetic Display Name 42",
  "synthetic-fcm-token-998877",
  "Synthetic Engineering Affairs",
  "secret-admin-note-do-not-leak",
  "corrupt-final-record-pii-secret",
  TEST_PASSPHRASE,
  WRONG_PASSPHRASE,
];

function invokeBackupCli(
  args: string[],
  stdinSecret: string,
  extraEnv: NodeJS.ProcessEnv = {},
): {
  status: number | null;
  stdout: string;
  stderr: string;
} {
  const cleanEnv: NodeJS.ProcessEnv = {
    PATH: process.env["PATH"] ?? "",
    SystemRoot: process.env["SystemRoot"] ?? "",
    FIRESTORE_EMULATOR_HOST: process.env["FIRESTORE_EMULATOR_HOST"],
    GCLOUD_PROJECT: TEST_PROJECT_ID,
    ...extraEnv,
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

async function commitBatchOperations(
  firestore: Firestore,
  itemCount: number,
  applyOp: (batch: FirebaseFirestore.WriteBatch, index: number) => void,
): Promise<void> {
  for (let offset = 0; offset < itemCount; offset += 400) {
    const batch = firestore.batch();
    const limit = Math.min(offset + 400, itemCount);
    for (let i = offset; i < limit; i += 1) {
      applyOp(batch, i);
    }
    await batch.commit();
  }
}

async function clearDisposableFixture(firestore: Firestore): Promise<void> {
  for (const collectionName of FIRESTORE_COLLECTIONS) {
    const existing = await firestore.collection(collectionName).get();
    await commitBatchOperations(firestore, existing.docs.length, (batch, index) => {
      batch.delete(existing.docs[index]!.ref);
    });
  }
}

async function seedDocumentsInBatches(
  firestore: Firestore,
  seedData: Partial<
    Record<FirestoreCollectionName, Record<string, Record<string, unknown>>>
  >,
): Promise<void> {
  const writes: Array<{
    collectionName: string;
    id: string;
    data: Record<string, unknown>;
  }> = [];

  for (const [collectionName, docs] of Object.entries(seedData)) {
    if (!docs) continue;
    for (const [docId, docData] of Object.entries(docs)) {
      writes.push({ collectionName, id: docId, data: docData });
    }
  }

  await commitBatchOperations(firestore, writes.length, (batch, index) => {
    const entry = writes[index]!;
    batch.set(
      firestore.collection(entry.collectionName).doc(entry.id),
      entry.data,
    );
  });
}

function buildLargeSeedData(
  firestore: Firestore,
): Partial<Record<FirestoreCollectionName, Record<string, Record<string, unknown>>>> {
  const microTs1 = new Timestamp(1766052000, 987654000);
  const microTs2 = new Timestamp(1766052123, 123456000);
  const zeroTs = new Timestamp(1766053000, 0);

  const tickets: Record<string, Record<string, unknown>> = {};
  for (let i = 0; i < 415; i += 1) {
    const ticketId = `tkt_${String(i).padStart(4, "0")}`;
    const joinedAt = new Timestamp(
      1766052000 + i,
      (100000000 + i * 123000) % 1_000_000_000,
    );
    tickets[ticketId] = {
      ticketId,
      queueId: "que_01",
      orgId: "org_01",
      sessionId: "ses_20261218_01",
      ticketNumber: `A-${String(i + 1).padStart(3, "0")}`,
      sequenceNumber: i + 1,
      isWalkIn: i % 3 === 0,
      customerUid: i % 3 === 0 ? null : "usr_01",
      displayLabel: i % 3 === 0 ? `Walk-in ${i + 1}` : "Synthetic Display Name 42",
      status: "waiting",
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
      statsDateCairo: "2026-12-18",
      purgeAt: null,
    };
  }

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
        escapedProbe: { $dawrType: "literal-field", count: 2 },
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
        capacityCap: 500,
        effectiveAvgServiceMinutes: 5.5,
        currentSessionId: "ses_20261218_01",
        assignedStaffUids: ["usr_staff_01"],
        rollingValidServiceSeconds: [300, 330, 360],
        lastSequenceNumber: 415,
        countedSessionTickets: 415,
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
        capacityCap: 500,
        countedSessionTickets: 415,
        waitingTicketIds: ["tkt_0000"],
        nowServingNumber: null,
        activeTicketStatus: null,
        updatedAt: microTs2,
      },
    },
    tickets,
    // Keep rejoinCooldowns and reviews empty to exercise empty-collection handling.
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

async function readAllCollections(
  firestore: Firestore,
): Promise<Record<FirestoreCollectionName, Array<{ id: string; rawData: Record<string, unknown>; encoded: Record<string, unknown> }>>> {
  const result = {} as Record<
    FirestoreCollectionName,
    Array<{ id: string; rawData: Record<string, unknown>; encoded: Record<string, unknown> }>
  >;

  for (const collectionName of FIRESTORE_COLLECTIONS) {
    const snap = await firestore.collection(collectionName).get();
    const docs = snap.docs
      .map((doc) => {
        const rawData = doc.data() as Record<string, unknown>;
        return {
          id: doc.id,
          rawData,
          encoded: encodeDocumentData(rawData),
        };
      })
      .sort((a, b) => (a.id < b.id ? -1 : a.id > b.id ? 1 : 0));
    result[collectionName] = docs;
  }

  return result;
}

describe("Isolated Firestore Emulator verified bounded-batch restore", () => {
  let firestore: Firestore;
  let cleanupClient: () => Promise<void>;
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

    await clearDisposableFixture(firestore);
    outDir = mkdtempSync(path.join(tmpdir(), "dawr-emulator-restore-"));
  });

  afterAll(async () => {
    if (firestore) {
      await clearDisposableFixture(firestore);
    }
    if (cleanupClient) {
      await cleanupClient();
    }
    if (outDir && existsSync(outDir)) {
      rmSync(outDir, { recursive: true, force: true });
    }
  });

  it("exports DB-01..DB-15 with >400 documents and empty collections, clears the disposable fixture, restores in <=400 batches, and preserves IDs, values, and types", async () => {
    await clearDisposableFixture(firestore);
    const seedData = buildLargeSeedData(firestore);
    await seedDocumentsInBatches(firestore, seedData);

    const beforeExport = await readAllCollections(firestore);
    const totalSeeded = Object.values(beforeExport).reduce(
      (sum, docs) => sum + docs.length,
      0,
    );
    expect(totalSeeded).toBe(427);
    expect(beforeExport.rejoinCooldowns).toEqual([]);
    expect(beforeExport.reviews).toEqual([]);

    const archivePath = path.join(outDir, "roundtrip.bak.enc");
    const exportResult = invokeBackupCli(
      [
        "export",
        "--target",
        "emulator",
        "--project",
        TEST_PROJECT_ID,
        "--out",
        archivePath,
      ],
      TEST_PASSPHRASE,
    );
    expect(exportResult.status).toBe(0);
    expect(exportResult.stderr).toBe("");

    await clearDisposableFixture(firestore);
    const afterClear = await readAllCollections(firestore);
    const totalAfterClear = Object.values(afterClear).reduce(
      (sum, docs) => sum + docs.length,
      0,
    );
    expect(totalAfterClear).toBe(0);

    const restoreResult = invokeBackupCli(
      [
        "restore",
        "--target",
        "emulator",
        "--project",
        TEST_PROJECT_ID,
        "--in",
        archivePath,
      ],
      TEST_PASSPHRASE,
    );
    expect(restoreResult.status).toBe(0);
    expect(restoreResult.stderr).toBe("");
    expect(restoreResult.stdout).toContain("Restored 427 document(s)");
    expect(restoreResult.stdout).toContain("2 batch(es)");

    for (const marker of SENTINEL_PLAINTEXT_MARKERS) {
      expect(restoreResult.stdout).not.toContain(marker);
      expect(restoreResult.stderr).not.toContain(marker);
    }

    const afterRestore = await readAllCollections(firestore);
    expect(Object.keys(afterRestore)).toEqual([...FIRESTORE_COLLECTIONS]);
    expect(afterRestore.rejoinCooldowns).toEqual([]);
    expect(afterRestore.reviews).toEqual([]);

    for (const collectionName of FIRESTORE_COLLECTIONS) {
      const expectedEncoded = beforeExport[collectionName].map((doc) => ({
        id: doc.id,
        encoded: doc.encoded,
      }));
      const actualEncoded = afterRestore[collectionName].map((doc) => ({
        id: doc.id,
        encoded: doc.encoded,
      }));
      expect(actualEncoded).toEqual(expectedEncoded);
    }

    // Explicitly verify native Firestore types and cross-batch Timestamp precision.
    const restoredOrg = afterRestore.organizations[0]!.rawData;
    expect(restoredOrg["geoProbe"]).toBeInstanceOf(GeoPoint);
    expect((restoredOrg["geoProbe"] as GeoPoint).latitude).toBeCloseTo(30.0444);
    expect(Buffer.isBuffer(restoredOrg["rawProbe"]) || restoredOrg["rawProbe"] instanceof Uint8Array).toBe(true);
    expect(
      Buffer.compare(
        Buffer.from(restoredOrg["rawProbe"] as Uint8Array),
        Buffer.from([1, 2, 3, 254]),
      ),
    ).toBe(0);
    expect(restoredOrg["linkedRef"]).toBeInstanceOf(DocumentReference);
    expect((restoredOrg["linkedRef"] as DocumentReference).path).toBe("users/usr_01");
    expect(restoredOrg["escapedProbe"]).toEqual({
      $dawrType: "literal-field",
      count: 2,
    });
    expect(restoredOrg["deletedAt"]).toBeNull();

    // Check tickets spanning the 400-document batch boundary (indices 399 and 400+).
    const tkt399 = afterRestore.tickets.find((d) => d.id === "tkt_0399")!.rawData;
    const tkt400 = afterRestore.tickets.find((d) => d.id === "tkt_0400")!.rawData;
    expect(tkt399["joinedAt"]).toBeInstanceOf(Timestamp);
    expect((tkt399["joinedAt"] as Timestamp).seconds).toBe(1766052399);
    expect((tkt399["joinedAt"] as Timestamp).nanoseconds).toBe(149077000);
    expect(tkt400["joinedAt"]).toBeInstanceOf(Timestamp);
    expect((tkt400["joinedAt"] as Timestamp).seconds).toBe(1766052400);
    expect((tkt400["joinedAt"] as Timestamp).nanoseconds).toBe(149200000);
  });

  it("rejects bad passphrases, tampered ciphertext/tag, truncated/malformed/unsupported archives, and corrupt final records with zero writes", async () => {
    await clearDisposableFixture(firestore);

    const sentinelState: Partial<
      Record<FirestoreCollectionName, Record<string, Record<string, unknown>>>
    > = {
      users: {
        usr_sentinel: {
          uid: "usr_sentinel",
          displayName: "Keep Untouched",
          updatedAt: new Timestamp(1766052000, 123000000),
        },
      },
      tickets: {
        tkt_sentinel: {
          ticketId: "tkt_sentinel",
          status: "waiting",
        },
      },
    };
    await seedDocumentsInBatches(firestore, sentinelState);
    const baselineSnapshot = await readAllCollections(firestore);

    const validArchive = path.join(outDir, "valid-base.bak.enc");
    const exportRes = invokeBackupCli(
      [
        "export",
        "--target",
        "emulator",
        "--project",
        TEST_PROJECT_ID,
        "--out",
        validArchive,
      ],
      TEST_PASSPHRASE,
    );
    expect(exportRes.status).toBe(0);

    const envelope = JSON.parse(readFileSync(validArchive, "utf8")) as Record<
      string,
      string | number
    >;

    const badCases: Array<{
      name: string;
      archiveFile: string;
      passphrase: string;
    }> = [];

    // 1. Wrong passphrase
    badCases.push({
      name: "wrong passphrase",
      archiveFile: validArchive,
      passphrase: WRONG_PASSPHRASE,
    });

    // 2. Modified ciphertext
    const tamperedCipherBytes = Buffer.from(envelope["ciphertext"] as string, "base64");
    tamperedCipherBytes[0] = (tamperedCipherBytes[0] ?? 0) ^ 0xff;
    const tamperedCipherPath = path.join(outDir, "tampered-cipher.bak.enc");
    writeFileSync(
      tamperedCipherPath,
      JSON.stringify({
        ...envelope,
        ciphertext: tamperedCipherBytes.toString("base64"),
      }),
      "utf8",
    );
    badCases.push({
      name: "modified ciphertext",
      archiveFile: tamperedCipherPath,
      passphrase: TEST_PASSPHRASE,
    });

    // 3. Modified auth tag
    const tamperedTagBytes = Buffer.from(envelope["tag"] as string, "base64");
    tamperedTagBytes[0] = (tamperedTagBytes[0] ?? 0) ^ 0xff;
    const tamperedTagPath = path.join(outDir, "tampered-tag.bak.enc");
    writeFileSync(
      tamperedTagPath,
      JSON.stringify({
        ...envelope,
        tag: tamperedTagBytes.toString("base64"),
      }),
      "utf8",
    );
    badCases.push({
      name: "modified tag",
      archiveFile: tamperedTagPath,
      passphrase: TEST_PASSPHRASE,
    });

    // 4. Truncated archive
    const truncatedPath = path.join(outDir, "truncated.bak.enc");
    writeFileSync(
      truncatedPath,
      readFileSync(validArchive, "utf8").slice(0, 48),
      "utf8",
    );
    badCases.push({
      name: "truncated archive",
      archiveFile: truncatedPath,
      passphrase: TEST_PASSPHRASE,
    });

    // 5. Malformed archive
    const malformedPath = path.join(outDir, "malformed.bak.enc");
    writeFileSync(malformedPath, "not-valid-json-at-all", "utf8");
    badCases.push({
      name: "malformed archive",
      archiveFile: malformedPath,
      passphrase: TEST_PASSPHRASE,
    });

    // 6. Unsupported version
    const unsupportedVersionPath = path.join(outDir, "v99.bak.enc");
    writeFileSync(
      unsupportedVersionPath,
      JSON.stringify({ ...envelope, version: 99 }),
      "utf8",
    );
    badCases.push({
      name: "unsupported version",
      archiveFile: unsupportedVersionPath,
      passphrase: TEST_PASSPHRASE,
    });

    // 7. Corrupt final record after 404 valid records (which would fill a 400-doc batch)
    const corruptTailCollections = Object.fromEntries(
      FIRESTORE_COLLECTIONS.map((c) => [c, []]),
    ) as unknown as Record<FirestoreCollectionName, SerializedDocument[]>;
    for (let i = 0; i < 404; i += 1) {
      const id = `tkt_valid_${String(i).padStart(4, "0")}`;
      corruptTailCollections.tickets.push({
        id,
        data: { ticketId: id, sequenceNumber: i + 1 },
      });
    }
    corruptTailCollections.tickets.push({
      id: "tkt_final_corrupt",
      data: {
        ticketId: "tkt_final_corrupt",
        displayLabel: "corrupt-final-record-pii-secret",
        joinedAt: {
          $dawrType: "timestamp",
          seconds: 1766052000,
          nanoseconds: -5,
        },
      },
    });
    const corruptTailPayload: SnapshotPayload = {
      schemaVersion: 1,
      environment: "emulator",
      projectId: TEST_PROJECT_ID,
      exportedAt: "2026-12-18T10:00:00.000Z",
      collections: corruptTailCollections,
    };
    const corruptTailPath = path.join(outDir, "corrupt-tail.bak.enc");
    writeFileSync(
      corruptTailPath,
      JSON.stringify(encryptSnapshotJson(corruptTailPayload, TEST_PASSPHRASE)),
      "utf8",
    );
    badCases.push({
      name: "corrupt final record after >400 valid records",
      archiveFile: corruptTailPath,
      passphrase: TEST_PASSPHRASE,
    });

    for (const testCase of badCases) {
      const res = invokeBackupCli(
        [
          "restore",
          "--target",
          "emulator",
          "--project",
          TEST_PROJECT_ID,
          "--in",
          testCase.archiveFile,
        ],
        testCase.passphrase,
      );
      expect(res.status, testCase.name).not.toBe(0);
      expect(res.stdout, testCase.name).toBe("");
      expect(res.stderr, testCase.name).toMatch(/^Error:/);

      for (const marker of SENTINEL_PLAINTEXT_MARKERS) {
        expect(res.stderr, testCase.name).not.toContain(marker);
        expect(res.stdout, testCase.name).not.toContain(marker);
      }

      const afterFailedRestore = await readAllCollections(firestore);
      expect(afterFailedRestore, testCase.name).toEqual(baselineSnapshot);
    }

    // Also verify target/credential guards apply to restore.
    const liveWithEmulatorHost = invokeBackupCli(
      ["restore", "--target", "staging", "--in", validArchive],
      TEST_PASSPHRASE,
    );
    expect(liveWithEmulatorHost.status).not.toBe(0);
    expect(liveWithEmulatorHost.stderr).toMatch(/FIRESTORE_EMULATOR_HOST/i);

    const emulatorWithCreds = invokeBackupCli(
      [
        "restore",
        "--target",
        "emulator",
        "--project",
        TEST_PROJECT_ID,
        "--in",
        validArchive,
      ],
      TEST_PASSPHRASE,
      { GOOGLE_APPLICATION_CREDENTIALS: "/tmp/nonexistent-creds.json" },
    );
    expect(emulatorWithCreds.status).not.toBe(0);
    expect(emulatorWithCreds.stderr).toMatch(/GOOGLE_APPLICATION_CREDENTIALS/);
  });
});
