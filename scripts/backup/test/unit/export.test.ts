import {
  mkdtempSync,
  readFileSync,
  rmSync,
  statSync,
} from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { Timestamp } from "firebase-admin/firestore";
import { describe, expect, it } from "vitest";
import { FIRESTORE_COLLECTIONS } from "../../src/collections";
import { decryptSnapshotJson } from "../../src/crypto";
import { decodeDocumentData } from "../../src/serializer";
import {
  buildArchiveFilename,
  assertOutsideCheckout,
  writeEncryptedArchive,
} from "../../src/archive";
import { captureFirestoreSnapshot } from "../../src/export";

const PASSPHRASE = "test-export-passphrase-24plus-chars!";

describe("Archive path isolation and restricted file output", () => {
  it("refuses to write archives inside the repository checkout, including ..-prefixed paths", () => {
    const repoRoot = path.resolve(__dirname, "../../../..");
    const insidePath = path.join(repoRoot, "scripts", "backup", "dawr-emulator-test.bak.enc");
    const dotDotPrefixedFile = path.join(repoRoot, "..snap.bak.enc");
    const dotDotPrefixedDir = path.join(repoRoot, "..backups", "dawr-emulator-test.bak.enc");

    expect(() => assertOutsideCheckout(insidePath, [repoRoot])).toThrow(/checkout|repository/i);
    expect(() => assertOutsideCheckout(dotDotPrefixedFile, [repoRoot])).toThrow(/checkout|repository/i);
    expect(() => assertOutsideCheckout(dotDotPrefixedDir, [repoRoot])).toThrow(/checkout|repository/i);
    expect(() => assertOutsideCheckout(repoRoot, [repoRoot])).toThrow(/checkout|repository/i);
  });

  it("writes only the encrypted envelope outside the checkout with restricted permissions without mutating pre-existing parent dirs", () => {
    const outDir = mkdtempSync(path.join(tmpdir(), "dawr-archive-out-"));
    try {
      if (process.platform !== "win32") {
        // Pre-existing shared/parent dir should keep its original permissions when --out targets it.
        const preExistingMode = statSync(outDir).mode & 0o777;
        const explicitOut = path.join(outDir, "explicit.bak.enc");
        const createdExplicit = writeEncryptedArchive({
          outFile: explicitOut,
          target: "emulator",
          now: new Date("2026-12-18T10:15:30.123Z"),
          envelope: {
            version: 1,
            alg: "scrypt-aes-256-gcm",
            salt: Buffer.alloc(32, 1).toString("base64"),
            iv: Buffer.alloc(12, 2).toString("base64"),
            tag: Buffer.alloc(16, 3).toString("base64"),
            ciphertext: Buffer.from("encrypted-bytes").toString("base64"),
          },
          checkoutRoots: [path.resolve(__dirname, "../../../..")],
        });
        expect(statSync(outDir).mode & 0o777).toBe(preExistingMode);
        expect(statSync(createdExplicit).mode & 0o777).toBe(0o600);
      }

      const fileName = buildArchiveFilename("emulator", new Date("2026-12-18T10:15:30.123Z"));
      expect(fileName).toBe("dawr-emulator-20261218-101530-123-00Z.bak.enc");

      const firstPath = writeEncryptedArchive({
        outDir,
        target: "emulator",
        now: new Date("2026-12-18T10:15:30.123Z"),
        envelope: {
          version: 1,
          alg: "scrypt-aes-256-gcm",
          salt: Buffer.alloc(32, 1).toString("base64"),
          iv: Buffer.alloc(12, 2).toString("base64"),
          tag: Buffer.alloc(16, 3).toString("base64"),
          ciphertext: Buffer.from("encrypted-bytes").toString("base64"),
        },
        checkoutRoots: [path.resolve(__dirname, "../../../..")],
      });

      const secondPath = writeEncryptedArchive({
        outDir,
        target: "emulator",
        now: new Date("2026-12-18T10:15:30.123Z"),
        envelope: {
          version: 1,
          alg: "scrypt-aes-256-gcm",
          salt: Buffer.alloc(32, 1).toString("base64"),
          iv: Buffer.alloc(12, 2).toString("base64"),
          tag: Buffer.alloc(16, 3).toString("base64"),
          ciphertext: Buffer.from("encrypted-bytes").toString("base64"),
        },
        checkoutRoots: [path.resolve(__dirname, "../../../..")],
      });

      expect(firstPath.startsWith(path.join(outDir, "emulator"))).toBe(true);
      expect(path.basename(firstPath) < path.basename(secondPath)).toBe(true);
      const raw = readFileSync(firstPath, "utf8");
      const parsed = JSON.parse(raw) as Record<string, unknown>;
      expect(parsed["version"]).toBe(1);
      expect(parsed["alg"]).toBe("scrypt-aes-256-gcm");

      if (process.platform !== "win32") {
        expect(statSync(firstPath).mode & 0o777).toBe(0o600);
        expect(statSync(path.dirname(firstPath)).mode & 0o777).toBe(0o700);
      }

      expect(() =>
        writeEncryptedArchive({
          outFile: firstPath,
          target: "emulator",
          envelope: {
            version: 1,
            alg: "scrypt-aes-256-gcm",
            salt: Buffer.alloc(32, 1).toString("base64"),
            iv: Buffer.alloc(12, 2).toString("base64"),
            tag: Buffer.alloc(16, 3).toString("base64"),
            ciphertext: Buffer.from("encrypted-bytes").toString("base64"),
          },
          checkoutRoots: [path.resolve(__dirname, "../../../..")],
        }),
      ).toThrow(/overwrite/i);
    } finally {
      rmSync(outDir, { recursive: true, force: true });
    }
  });
});

describe("Snapshot capture across all 15 collections", () => {
  it("captures DB-01 through DB-15 including empty collections and lossless Timestamp nanoseconds", async () => {
    const seeded: Record<string, Array<{ id: string; data: Record<string, unknown> }>> = {
      users: [
        {
          id: "usr_b",
          data: {
            uid: "usr_b",
            displayName: "Nour",
            createdAt: new Timestamp(1766052000, 555666777),
          },
        },
        {
          id: "usr_a",
          data: {
            uid: "usr_a",
            displayName: "Ali",
            createdAt: new Timestamp(1766051000, 111222333),
          },
        },
      ],
    };

    const fakeFirestore = {
      collection(name: string) {
        const docs = (seeded[name] ?? []).map((entry) => ({
          id: entry.id,
          data: () => entry.data,
        }));
        return {
          get: async () => ({ docs }),
        };
      },
    };

    const snapshot = await captureFirestoreSnapshot(
      fakeFirestore as never,
      { target: "emulator", projectId: "demo-dawr-backup" },
      new Date("2026-12-18T10:15:30.000Z"),
    );

    expect(Object.keys(snapshot.collections)).toEqual([...FIRESTORE_COLLECTIONS]);
    expect(snapshot.collections.users.map((d) => d.id)).toEqual(["usr_a", "usr_b"]);
    expect(snapshot.collections.reviews).toEqual([]);
    expect(snapshot.collections.idempotencyKeys).toEqual([]);

    const { encryptSnapshotJson } = await import("../../src/crypto");
    const envelope = encryptSnapshotJson(snapshot, PASSPHRASE);
    const decrypted = decryptSnapshotJson(envelope, PASSPHRASE);
    const decodedUserA = decodeDocumentData(decrypted.collections.users[0]!.data);
    expect(decodedUserA["createdAt"]).toBeInstanceOf(Timestamp);
    expect((decodedUserA["createdAt"] as Timestamp).nanoseconds).toBe(111222333);
  });
});
