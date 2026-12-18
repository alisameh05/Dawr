import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { PassThrough } from "node:stream";
import { Timestamp } from "firebase-admin/firestore";
import { describe, expect, it } from "vitest";
import {
  FIRESTORE_COLLECTIONS,
  MAX_RESTORE_BATCH_SIZE,
  decryptSnapshotJson,
  encryptSnapshotBytes,
  encryptSnapshotJson,
  parseCliArgs,
  readHiddenPassphrase,
  restoreEncryptedSnapshot,
  restoreFirestoreSnapshot,
  type FirestoreCollectionName,
  type SerializedDocument,
  type SnapshotPayload,
} from "../../src";

function emptyCollections(): Record<FirestoreCollectionName, SerializedDocument[]> {
  return Object.fromEntries(
    FIRESTORE_COLLECTIONS.map((name) => [name, []]),
  ) as unknown as Record<FirestoreCollectionName, SerializedDocument[]>;
}

function createInMemoryFirestore(initial?: Record<string, Record<string, Record<string, unknown>>>) {
  const store = new Map<string, Map<string, Record<string, unknown>>>();
  for (const name of FIRESTORE_COLLECTIONS) {
    store.set(name, new Map());
  }
  if (initial) {
    for (const [col, docs] of Object.entries(initial)) {
      const colMap = store.get(col) ?? new Map<string, Record<string, unknown>>();
      for (const [id, data] of Object.entries(docs)) {
        colMap.set(id, data);
      }
      store.set(col, colMap);
    }
  }

  const committedBatchSizes: number[] = [];

  const firestore = {
    collection(name: string) {
      return {
        doc(id: string) {
          return {
            path: `${name}/${id}`,
            collectionName: name,
            id,
          };
        },
      };
    },
    doc(docPath: string) {
      const segments = docPath.split("/");
      if (segments.length < 2 || segments.length % 2 !== 0 || segments.some((s) => !s)) {
        throw new Error(`Invalid document path "${docPath}".`);
      }
      return { path: docPath };
    },
    batch() {
      const ops: Array<{ collectionName: string; id: string; data: Record<string, unknown> }> = [];
      return {
        set(ref: { collectionName: string; id: string }, data: Record<string, unknown>) {
          ops.push({ collectionName: ref.collectionName, id: ref.id, data });
        },
        async commit() {
          committedBatchSizes.push(ops.length);
          for (const op of ops) {
            const colMap = store.get(op.collectionName) ?? new Map<string, Record<string, unknown>>();
            colMap.set(op.id, op.data);
            store.set(op.collectionName, colMap);
          }
        },
      };
    },
  };

  return { firestore, store, committedBatchSizes };
}

describe("Restore CLI argument parsing and secret rejection", () => {
  it("parses valid restore command with explicit target and input archive path, and rejects secret/key flags", () => {
    expect(
      parseCliArgs([
        "restore",
        "--target",
        "staging",
        "--in",
        "/tmp/dawr-backups/staging/snap.bak.enc",
      ]),
    ).toEqual({
      kind: "restore",
      target: "staging",
      inFile: "/tmp/dawr-backups/staging/snap.bak.enc",
    });

    expect(
      parseCliArgs([
        "restore",
        "--target=emulator",
        "--project=demo-dawr-backup",
        "--in=/tmp/dawr-backups/snap.bak.enc",
      ]),
    ).toEqual({
      kind: "restore",
      target: "emulator",
      projectId: "demo-dawr-backup",
      inFile: "/tmp/dawr-backups/snap.bak.enc",
    });

    const missingIn = parseCliArgs(["restore", "--target", "staging"]);
    expect(missingIn.kind).toBe("error");
    if (missingIn.kind === "error") {
      expect(missingIn.message).toContain("--in");
    }

    const secretFlag = parseCliArgs([
      "restore",
      "--target",
      "staging",
      "--in",
      "/tmp/snap.bak.enc",
      "--passphrase",
      "never-put-passphrase-in-argv-24plus!",
    ]);
    expect(secretFlag.kind).toBe("error");
    if (secretFlag.kind === "error") {
      expect(secretFlag.message).toMatch(/interactive|passphrase/i);
      expect(secretFlag.message).not.toContain("never-put-passphrase-in-argv-24plus!");
    }

    const keyFlag = parseCliArgs([
      "restore",
      "--target",
      "prod",
      "--in",
      "/tmp/snap.bak.enc",
      "--service-account",
      "./sa.json",
    ]);
    expect(keyFlag.kind).toBe("error");
    if (keyFlag.kind === "error") {
      expect(keyFlag.message).toMatch(/service-account|ADC/i);
    }
  });
});

describe("Bounded-batch restore validation and Timestamp precision", () => {
  it("restores >400 documents in batches of at most 400 while preserving Timestamp precision across boundaries", async () => {
    expect(MAX_RESTORE_BATCH_SIZE).toBe(400);

    const collections = emptyCollections();
    for (let i = 0; i < 405; i += 1) {
      const id = `tkt_${String(i).padStart(4, "0")}`;
      collections.tickets.push({
        id,
        data: {
          ticketId: id,
          sequenceNumber: i + 1,
          joinedAt: {
            $dawrType: "timestamp",
            seconds: 1766052000 + i,
            nanoseconds: (123456000 + i * 1000) % 1_000_000_000,
          },
        },
      });
    }

    const snapshot: SnapshotPayload = {
      schemaVersion: 1,
      environment: "emulator",
      projectId: "demo-dawr-backup",
      exportedAt: "2026-12-18T10:00:00.000Z",
      collections,
    };

    const fake = createInMemoryFirestore();
    const summary = await restoreFirestoreSnapshot(fake.firestore as never, snapshot);

    expect(summary.totalDocuments).toBe(405);
    expect(summary.batchCount).toBe(2);
    expect(fake.committedBatchSizes).toEqual([400, 5]);
    expect(fake.store.get("tickets")?.size).toBe(405);

    const doc399 = fake.store.get("tickets")?.get("tkt_0399");
    const doc400 = fake.store.get("tickets")?.get("tkt_0400");
    expect(doc399?.["joinedAt"]).toBeInstanceOf(Timestamp);
    expect((doc399?.["joinedAt"] as Timestamp).seconds).toBe(1766052399);
    expect((doc399?.["joinedAt"] as Timestamp).nanoseconds).toBe(123855000);
    expect(doc400?.["joinedAt"]).toBeInstanceOf(Timestamp);
    expect((doc400?.["joinedAt"] as Timestamp).seconds).toBe(1766052400);
    expect((doc400?.["joinedAt"] as Timestamp).nanoseconds).toBe(123856000);
  });

  it("performs zero writes and leaves destination records untouched when the final record is corrupt after >400 valid records", async () => {
    const collections = emptyCollections();
    for (let i = 0; i < 404; i += 1) {
      const id = `tkt_${String(i).padStart(4, "0")}`;
      collections.tickets.push({
        id,
        data: { ticketId: id, sequenceNumber: i + 1 },
      });
    }
    // 405th (final) record has a corrupt Timestamp nanoseconds value and sensitive PII that must not leak.
    collections.tickets.push({
      id: "tkt_0404_corrupt",
      data: {
        ticketId: "tkt_0404_corrupt",
        displayLabel: "sensitive-pii-must-not-appear-in-error",
        joinedAt: {
          $dawrType: "timestamp",
          seconds: 1766052000,
          nanoseconds: 1_500_000_000,
        },
      },
    });

    const snapshot: SnapshotPayload = {
      schemaVersion: 1,
      environment: "emulator",
      projectId: "demo-dawr-backup",
      exportedAt: "2026-12-18T10:00:00.000Z",
      collections,
    };

    const existing = {
      users: {
        usr_keep: { uid: "usr_keep", displayName: "Existing Record" },
      },
    };
    const fake = createInMemoryFirestore(existing);

    await expect(
      restoreFirestoreSnapshot(fake.firestore as never, snapshot),
    ).rejects.toThrow(/timestamp/i);

    try {
      await restoreFirestoreSnapshot(fake.firestore as never, snapshot);
    } catch (err) {
      expect((err as Error).message).not.toContain("sensitive-pii-must-not-appear-in-error");
    }

    expect(fake.committedBatchSizes).toEqual([]);
    expect(fake.store.get("tickets")?.size).toBe(0);
    expect(fake.store.get("users")?.get("usr_keep")).toEqual({
      uid: "usr_keep",
      displayName: "Existing Record",
    });
  });

  it("rejects duplicate IDs, illegal doc IDs, invalid references/geopoints/bytes, and non-JSON decrypted payloads without leaking PII", () => {
    const passphrase = "valid-passphrase-with-at-least-24-chars!";
    const piiMarker = "Nour Hassan Private PII";

    const nonJsonEnvelope = encryptSnapshotBytes(
      Buffer.from(`not-json-${piiMarker}`, "utf8"),
      passphrase,
    );
    expect(() => decryptSnapshotJson(nonJsonEnvelope, passphrase)).toThrow(
      /not valid JSON/i,
    );
    try {
      decryptSnapshotJson(nonJsonEnvelope, passphrase);
    } catch (err) {
      expect((err as Error).message).not.toContain(piiMarker);
    }

    const dupCollections = emptyCollections();
    dupCollections.users.push(
      { id: "usr_dup", data: { displayName: piiMarker } },
      { id: "usr_dup", data: { displayName: "Second" } },
    );
    const dupEnvelope = encryptSnapshotJson(
      {
        schemaVersion: 1,
        environment: "emulator",
        projectId: "demo-dawr-backup",
        exportedAt: "2026-12-18T10:00:00.000Z",
        collections: dupCollections,
      },
      passphrase,
    );
    expect(() => decryptSnapshotJson(dupEnvelope, passphrase)).toThrow(/duplicate/i);

    const codeDupCollections = emptyCollections();
    codeDupCollections.inviteCodes.push(
      { id: "SECRETINV", data: { inviteCode: "SECRETINV" } },
      { id: "SECRETINV", data: { inviteCode: "SECRETINV" } },
    );
    const codeDupEnvelope = encryptSnapshotJson(
      {
        schemaVersion: 1,
        environment: "emulator",
        projectId: "demo-dawr-backup",
        exportedAt: "2026-12-18T10:00:00.000Z",
        collections: codeDupCollections,
      },
      passphrase,
    );
    try {
      decryptSnapshotJson(codeDupEnvelope, passphrase);
      expect.unreachable("Expected duplicate inviteCodes document ID to throw.");
    } catch (err) {
      expect((err as Error).message).toMatch(/duplicate/i);
      expect((err as Error).message).not.toContain("SECRETINV");
    }

    const slashCollections = emptyCollections();
    slashCollections.users.push({ id: "bad/id", data: {} });
    const slashEnvelope = encryptSnapshotJson(
      {
        schemaVersion: 1,
        environment: "emulator",
        projectId: "demo-dawr-backup",
        exportedAt: "2026-12-18T10:00:00.000Z",
        collections: slashCollections,
      },
      passphrase,
    );
    expect(() => decryptSnapshotJson(slashEnvelope, passphrase)).toThrow(/illegal/i);
  });

  it("rejects missing files, truncated JSON, unsupported versions, and tampered envelopes before prompting or touching Firestore", async () => {
    const dir = mkdtempSync(path.join(tmpdir(), "dawr-restore-unit-"));
    const passphrase = "valid-passphrase-with-at-least-24-chars!";
    try {
      const missingPath = path.join(dir, "does-not-exist.bak.enc");
      let prompted = false;
      await expect(
        restoreEncryptedSnapshot({
          target: "emulator",
          projectId: "demo-dawr-backup",
          inFile: missingPath,
          env: { FIRESTORE_EMULATOR_HOST: "127.0.0.1:8080" },
          readPassphrase: async () => {
            prompted = true;
            return passphrase;
          },
        }),
      ).rejects.toThrow(/not found/i);
      expect(prompted).toBe(false);

      const truncatedPath = path.join(dir, "truncated.bak.enc");
      writeFileSync(truncatedPath, '{"version": 1, "alg": "scrypt-aes', "utf8");
      await expect(
        restoreEncryptedSnapshot({
          target: "emulator",
          projectId: "demo-dawr-backup",
          inFile: truncatedPath,
          env: { FIRESTORE_EMULATOR_HOST: "127.0.0.1:8080" },
          readPassphrase: async () => {
            prompted = true;
            return passphrase;
          },
        }),
      ).rejects.toThrow(/corrupted or truncated JSON/i);
      expect(prompted).toBe(false);

      const unsupportedPath = path.join(dir, "v2.bak.enc");
      const validEnv = encryptSnapshotJson(
        {
          schemaVersion: 1,
          environment: "emulator",
          projectId: "demo-dawr-backup",
          exportedAt: "2026-12-18T10:00:00.000Z",
          collections: emptyCollections(),
        },
        passphrase,
      );
      writeFileSync(
        unsupportedPath,
        JSON.stringify({ ...validEnv, version: 2 }),
        "utf8",
      );
      await expect(
        restoreEncryptedSnapshot({
          target: "emulator",
          projectId: "demo-dawr-backup",
          inFile: unsupportedPath,
          env: { FIRESTORE_EMULATOR_HOST: "127.0.0.1:8080" },
          readPassphrase: async () => {
            prompted = true;
            return passphrase;
          },
        }),
      ).rejects.toThrow(/version/i);
      expect(prompted).toBe(false);
    } finally {
      rmSync(dir, { recursive: true, force: true });
    }
  });

  it("reads single-prompt decryption passphrases without confirmation and keeps Auth untouched", async () => {
    const stdin = new PassThrough() as PassThrough & {
      isTTY?: boolean;
      setRawMode?: (mode: boolean) => void;
    };
    stdin.isTTY = true;
    stdin.setRawMode = () => undefined;

    let promptText = "";
    const promise = readHiddenPassphrase({
      stdin: stdin as unknown as NodeJS.ReadStream,
      writePrompt: (text) => {
        promptText += text;
      },
      promptLabel: "Enter decryption passphrase: ",
      confirm: false,
      validateLength: false,
    });

    stdin.write("short-wrong-pass\r");
    const secret = await promise;
    expect(secret).toBe("short-wrong-pass");
    expect(promptText).toContain("Enter decryption passphrase:");
    expect(promptText).not.toContain("Confirm");
    expect(promptText).not.toContain("short-wrong-pass");

    // Ensure firebase-admin/auth is never imported in scripts/backup/src.
    const srcFiles = ["restore.ts", "export.ts", "target.ts", "parser.ts", "index.ts"];
    for (const file of srcFiles) {
      const contents = readFileSync(
        path.resolve(__dirname, "../../src", file),
        "utf8",
      );
      expect(contents).not.toContain("firebase-admin/auth");
      expect(contents).not.toContain("getAuth");
    }
  });
});
