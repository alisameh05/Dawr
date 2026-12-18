import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { describe, expect, it } from "vitest";
import {
  assertFirestoreIndexFilesMatchCatalog,
  parseDatabaseCompositeCatalog,
  type CompositeIndexSpec,
  type FirestoreIndexesFile,
  validateFirestoreIndexes,
} from "./firestore-index-validator";

const REPO_ROOT = path.resolve(__dirname, "../../..");
const DATABASE_MD_PATH = path.join(REPO_ROOT, "docs", "DATABASE.md");
const INDEXES_JSON_PATH = path.join(
  REPO_ROOT,
  "firebase",
  "firestore.indexes.json",
);

const EXPECTED_QR_IDS = [
  "QR-06",
  "QR-08",
  "QR-09",
  "QR-13",
  "QR-14",
  "QR-15",
  "QR-21",
  "QR-22",
  "QR-23",
  "QR-25",
  "QR-30",
  "QR-31",
  "QR-35",
  "QR-36",
  "QR-37",
  "QR-38",
] as const;

interface MutableIndexesPayload {
  indexes: Array<{
    collectionGroup: string;
    queryScope: string;
    fields: Array<Record<string, unknown>>;
  }>;
  fieldOverrides: unknown[];
}

function loadMutableBaselineIndexes(): MutableIndexesPayload {
  return JSON.parse(
    fs.readFileSync(INDEXES_JSON_PATH, "utf8"),
  ) as MutableIndexesPayload;
}

function withDisposableIndexesFile(
  mutate: (payload: MutableIndexesPayload) => void,
  run: (disposablePath: string) => void,
): void {
  const tempDir = fs.mkdtempSync(
    path.join(os.tmpdir(), "dawr-indexes-fixture-"),
  );
  const disposablePath = path.join(tempDir, "firestore.indexes.json");
  try {
    const payload = loadMutableBaselineIndexes();
    mutate(payload);
    fs.writeFileSync(disposablePath, JSON.stringify(payload, null, 2), "utf8");
    run(disposablePath);
  } finally {
    fs.rmSync(tempDir, { recursive: true, force: true });
  }
}

describe("Firestore composite index catalog validation", () => {
  it("extracts all 16 client and background composite queries from docs/DATABASE.md", () => {
    const markdown = fs.readFileSync(DATABASE_MD_PATH, "utf8");
    const catalog = parseDatabaseCompositeCatalog(markdown);

    expect(catalog.map((entry) => entry.qrId)).toEqual([...EXPECTED_QR_IDS]);
    expect(catalog).toHaveLength(16);

    // Verify background EV-02 queries are included alongside client queries.
    const qr09 = catalog.find((entry) => entry.qrId === "QR-09");
    const qr23 = catalog.find((entry) => entry.qrId === "QR-23");
    const qr25 = catalog.find((entry) => entry.qrId === "QR-25");
    expect(qr09?.usedBy).toContain("EV-02");
    expect(qr23?.usedBy).toContain("EV-02");
    expect(qr25?.usedBy).toContain("EV-02");

    // Verify QR-15 preserves assignedStaffUids CONTAINS array mode.
    const qr15 = catalog.find((entry) => entry.qrId === "QR-15");
    expect(qr15).toEqual({
      qrId: "QR-15",
      usedBy: "`API-25` (Staff assigned active queues)",
      collectionGroup: "queues",
      queryScope: "COLLECTION",
      fields: [
        { fieldPath: "orgId", order: "ASCENDING" },
        { fieldPath: "archived", order: "ASCENDING" },
        { fieldPath: "assignedStaffUids", arrayConfig: "CONTAINS" },
        { fieldPath: "createdAt", order: "ASCENDING" },
      ],
    });
  });

  it("validates firebase/firestore.indexes.json declares exactly the 16 catalog composites", () => {
    const catalog = assertFirestoreIndexFilesMatchCatalog(
      INDEXES_JSON_PATH,
      DATABASE_MD_PATH,
    );
    const indexesJson = JSON.parse(
      fs.readFileSync(INDEXES_JSON_PATH, "utf8"),
    ) as FirestoreIndexesFile;

    expect(catalog).toHaveLength(16);
    expect(indexesJson.indexes).toHaveLength(16);
    expect(indexesJson.fieldOverrides).toEqual([]);
  });

  it("demonstrates failure for a missing index using a disposable fixture", () => {
    withDisposableIndexesFile(
      (payload) => {
        // Drop QR-09 background index (staffInvites: status, expiresAt).
        payload.indexes = payload.indexes.filter(
          (idx) =>
            !(
              idx.collectionGroup === "staffInvites" &&
              idx.fields.length === 2 &&
              idx.fields[0]?.["fieldPath"] === "status"
            ),
        );
      },
      (disposablePath) => {
        expect(() =>
          assertFirestoreIndexFilesMatchCatalog(
            disposablePath,
            DATABASE_MD_PATH,
          ),
        ).toThrow(/\[missing_index\].*QR-09/);
      },
    );
  });

  it("demonstrates failure for a reversed direction using a disposable fixture", () => {
    withDisposableIndexesFile(
      (payload) => {
        // Flip QR-06 (staffMembers: orgId ASC, joinedAt DESC -> ASC).
        const qr06 = payload.indexes.find(
          (idx) => idx.collectionGroup === "staffMembers",
        );
        expect(qr06).toBeDefined();
        if (qr06?.fields[1]) {
          qr06.fields[1]["order"] = "ASCENDING";
        }
      },
      (disposablePath) => {
        expect(() =>
          assertFirestoreIndexFilesMatchCatalog(
            disposablePath,
            DATABASE_MD_PATH,
          ),
        ).toThrow(/\[reversed_direction\].*QR-06.*joinedAt/);
      },
    );
  });

  it("demonstrates failure for reordered fields using a disposable fixture", () => {
    withDisposableIndexesFile(
      (payload) => {
        // Swap orgId and status in QR-08 (staffInvites: orgId, status, createdAt).
        const qr08 = payload.indexes.find(
          (idx) =>
            idx.collectionGroup === "staffInvites" && idx.fields.length === 3,
        );
        expect(qr08).toBeDefined();
        if (qr08 && qr08.fields[0] && qr08.fields[1]) {
          const first = qr08.fields[0];
          qr08.fields[0] = qr08.fields[1];
          qr08.fields[1] = first;
        }
      },
      (disposablePath) => {
        expect(() =>
          assertFirestoreIndexFilesMatchCatalog(
            disposablePath,
            DATABASE_MD_PATH,
          ),
        ).toThrow(/\[reordered_fields\].*QR-08/);
      },
    );
  });

  it("demonstrates failure for a wrong queryScope using a disposable fixture", () => {
    withDisposableIndexesFile(
      (payload) => {
        // Change QR-21 (tickets: customerUid, status, joinedAt) scope to COLLECTION_GROUP.
        const qr21 = payload.indexes.find(
          (idx) =>
            idx.collectionGroup === "tickets" &&
            idx.fields[2]?.["fieldPath"] === "joinedAt",
        );
        expect(qr21).toBeDefined();
        if (qr21) {
          qr21.queryScope = "COLLECTION_GROUP";
        }
      },
      (disposablePath) => {
        expect(() =>
          assertFirestoreIndexFilesMatchCatalog(
            disposablePath,
            DATABASE_MD_PATH,
          ),
        ).toThrow(/\[wrong_scope\].*QR-21.*COLLECTION_GROUP/);
      },
    );
  });

  it("demonstrates failure for a wrong array mode on QR-15 using a disposable fixture", () => {
    withDisposableIndexesFile(
      (payload) => {
        // Replace assignedStaffUids arrayConfig: CONTAINS with order: ASCENDING on QR-15.
        const qr15 = payload.indexes.find(
          (idx) =>
            idx.collectionGroup === "queues" &&
            idx.fields.some((f) => f["fieldPath"] === "assignedStaffUids"),
        );
        expect(qr15).toBeDefined();
        const staffField = qr15?.fields.find(
          (f) => f["fieldPath"] === "assignedStaffUids",
        );
        expect(staffField).toBeDefined();
        if (staffField) {
          delete staffField["arrayConfig"];
          staffField["order"] = "ASCENDING";
        }
      },
      (disposablePath) => {
        expect(() =>
          assertFirestoreIndexFilesMatchCatalog(
            disposablePath,
            DATABASE_MD_PATH,
          ),
        ).toThrow(/\[wrong_array_mode\].*QR-15.*assignedStaffUids/);
      },
    );
  });

  it("rejects extra or duplicate composite indexes", () => {
    const markdown = fs.readFileSync(DATABASE_MD_PATH, "utf8");
    const catalog = parseDatabaseCompositeCatalog(markdown);
    const baseline = JSON.parse(
      fs.readFileSync(INDEXES_JSON_PATH, "utf8"),
    ) as { indexes: CompositeIndexSpec[]; fieldOverrides: unknown[] };

    const withExtra: FirestoreIndexesFile = {
      indexes: [
        ...baseline.indexes,
        {
          collectionGroup: "users",
          queryScope: "COLLECTION",
          fields: [
            { fieldPath: "orgId", order: "ASCENDING" },
            { fieldPath: "createdAt", order: "DESCENDING" },
          ],
        },
      ],
      fieldOverrides: [],
    };
    expect(validateFirestoreIndexes(withExtra, catalog)).toEqual([
      expect.objectContaining({ kind: "unexpected_index" }),
    ]);

    const firstIndex = baseline.indexes[0];
    expect(firstIndex).toBeDefined();
    if (firstIndex) {
      const withDuplicate: FirestoreIndexesFile = {
        indexes: [...baseline.indexes, firstIndex],
        fieldOverrides: [],
      };
      expect(validateFirestoreIndexes(withDuplicate, catalog)).toEqual([
        expect.objectContaining({ kind: "duplicate_index" }),
      ]);
    }
  });
});
