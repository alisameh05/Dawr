import fs from "node:fs";

export type IndexOrder = "ASCENDING" | "DESCENDING";
export type IndexArrayConfig = "CONTAINS";
export type IndexQueryScope = "COLLECTION" | "COLLECTION_GROUP";

export type IndexFieldSpec =
  | {
      readonly fieldPath: string;
      readonly order: IndexOrder;
    }
  | {
      readonly fieldPath: string;
      readonly arrayConfig: IndexArrayConfig;
    };

export interface CompositeIndexSpec {
  readonly collectionGroup: string;
  readonly queryScope: IndexQueryScope;
  readonly fields: readonly IndexFieldSpec[];
}

export interface CatalogCompositeExpectation extends CompositeIndexSpec {
  readonly qrId: string;
  readonly usedBy: string;
}

export interface FirestoreIndexesFile {
  readonly indexes: readonly CompositeIndexSpec[];
  readonly fieldOverrides: readonly unknown[];
}

export interface ValidationFailure {
  readonly kind:
    | "invalid_schema"
    | "missing_index"
    | "unexpected_index"
    | "duplicate_index"
    | "reversed_direction"
    | "reordered_fields"
    | "wrong_scope"
    | "wrong_array_mode";
  readonly message: string;
  readonly qrId?: string;
}

function isPlainObject(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function parseCatalogFieldToken(
  rawToken: string,
  qrId: string,
): IndexFieldSpec {
  const parts = rawToken.trim().split(/\s+/);
  if (parts.length !== 2) {
    throw new Error(
      `Malformed composite field token "${rawToken}" in ${qrId} inside DATABASE.md.`,
    );
  }

  const fieldPath = parts[0];
  const mode = parts[1];
  if (!fieldPath || !mode) {
    throw new Error(
      `Empty fieldPath or mode in "${rawToken}" for ${qrId} inside DATABASE.md.`,
    );
  }

  if (mode === "ASC") {
    return { fieldPath, order: "ASCENDING" };
  }
  if (mode === "DESC") {
    return { fieldPath, order: "DESCENDING" };
  }
  if (mode === "CONTAINS") {
    return { fieldPath, arrayConfig: "CONTAINS" };
  }

  throw new Error(
    `Unsupported field mode "${mode}" for "${fieldPath}" in ${qrId} inside DATABASE.md.`,
  );
}

/**
 * Parses the `## Queries` -> `### Operations and jobs` markdown table in `docs/DATABASE.md`
 * and extracts every composite index expectation as an independent oracle.
 */
export function parseDatabaseCompositeCatalog(
  databaseMarkdown: string,
): CatalogCompositeExpectation[] {
  const queriesSectionIndex = databaseMarkdown.indexOf("## Queries");
  if (queriesSectionIndex === -1) {
    throw new Error("Could not locate '## Queries' section in DATABASE.md.");
  }

  const derivedSectionIndex = databaseMarkdown.indexOf(
    "### Derived API fields",
    queriesSectionIndex,
  );
  const queriesSlice =
    derivedSectionIndex === -1
      ? databaseMarkdown.slice(queriesSectionIndex)
      : databaseMarkdown.slice(queriesSectionIndex, derivedSectionIndex);

  const expectations: CatalogCompositeExpectation[] = [];
  const seenQrIds = new Set<string>();

  for (const rawLine of queriesSlice.split(/\r?\n/)) {
    const line = rawLine.trim();
    if (!line.startsWith("|")) {
      continue;
    }

    const cells = line
      .split("|")
      .slice(1, -1)
      .map((cell) => cell.trim());

    if (cells.length !== 5) {
      continue;
    }

    const qrCell = cells[0];
    const usedByCell = cells[1];
    const collectionCell = cells[3];
    const indexCell = cells[4];

    if (!qrCell || !usedByCell || !collectionCell || !indexCell) {
      continue;
    }

    const qrMatch = /^`(QR-\d+)`$/.exec(qrCell);
    if (!qrMatch?.[1]) {
      continue;
    }
    const qrId = qrMatch[1];

    if (!indexCell.startsWith("Composite")) {
      continue;
    }

    if (seenQrIds.has(qrId)) {
      throw new Error(`Duplicate query catalog ID "${qrId}" in DATABASE.md.`);
    }
    seenQrIds.add(qrId);

    const collectionMatch = /`DB-\d+`\s+`([a-zA-Z0-9_]+)`/.exec(collectionCell);
    if (!collectionMatch?.[1]) {
      throw new Error(
        `Could not extract collection name from "${collectionCell}" for ${qrId}.`,
      );
    }
    const collectionGroup = collectionMatch[1];

    const compositeMatch = /^Composite\s+`\(([^)]+)\)`$/.exec(indexCell);
    if (!compositeMatch?.[1]) {
      throw new Error(
        `Could not parse composite fields "${indexCell}" for ${qrId}.`,
      );
    }

    const fields = compositeMatch[1]
      .split(",")
      .map((token) => parseCatalogFieldToken(token, qrId));

    expectations.push({
      qrId,
      usedBy: usedByCell,
      collectionGroup,
      queryScope: "COLLECTION",
      fields,
    });
  }

  if (expectations.length === 0) {
    throw new Error(
      "Parsed zero composite indexes from DATABASE.md query catalog.",
    );
  }

  return expectations;
}

function formatField(field: IndexFieldSpec): string {
  return "order" in field
    ? `${field.fieldPath}:${field.order}`
    : `${field.fieldPath}:ARRAY_${field.arrayConfig}`;
}

function formatIndex(index: CompositeIndexSpec): string {
  return `${index.collectionGroup}[${index.queryScope}](${index.fields.map(formatField).join(", ")})`;
}

function indexKey(index: CompositeIndexSpec): string {
  return JSON.stringify([
    index.collectionGroup,
    index.queryScope,
    index.fields.map(formatField),
  ]);
}

function parseIndexesFile(rawConfig: unknown): {
  parsed?: FirestoreIndexesFile;
  failures: ValidationFailure[];
} {
  if (!isPlainObject(rawConfig)) {
    return {
      failures: [
        {
          kind: "invalid_schema",
          message: "firestore.indexes.json root must be a JSON object.",
        },
      ],
    };
  }

  const rawIndexes = rawConfig["indexes"];
  const rawFieldOverrides = rawConfig["fieldOverrides"];

  if (!Array.isArray(rawIndexes)) {
    return {
      failures: [
        {
          kind: "invalid_schema",
          message: "firestore.indexes.json must define an 'indexes' array.",
        },
      ],
    };
  }

  if (!Array.isArray(rawFieldOverrides)) {
    return {
      failures: [
        {
          kind: "invalid_schema",
          message:
            "firestore.indexes.json must define a 'fieldOverrides' array.",
        },
      ],
    };
  }

  const failures: ValidationFailure[] = [];
  const indexes: CompositeIndexSpec[] = [];

  for (let i = 0; i < rawIndexes.length; i += 1) {
    const entry = rawIndexes[i];
    if (!isPlainObject(entry)) {
      failures.push({
        kind: "invalid_schema",
        message: `indexes[${i}] must be an object.`,
      });
      continue;
    }

    if (entry["collectionId"] !== undefined) {
      failures.push({
        kind: "invalid_schema",
        message: `indexes[${i}] uses legacy v1beta1 'collectionId'; use 'collectionGroup'.`,
      });
      continue;
    }

    const collectionGroup = entry["collectionGroup"];
    if (typeof collectionGroup !== "string" || collectionGroup.trim() === "") {
      failures.push({
        kind: "invalid_schema",
        message: `indexes[${i}] is missing a valid 'collectionGroup' string.`,
      });
      continue;
    }

    const queryScope = entry["queryScope"];
    if (queryScope !== "COLLECTION" && queryScope !== "COLLECTION_GROUP") {
      failures.push({
        kind: "invalid_schema",
        message: `indexes[${i}] (${collectionGroup}) has invalid 'queryScope' (${String(queryScope)}).`,
      });
      continue;
    }

    const rawFields = entry["fields"];
    if (!Array.isArray(rawFields) || rawFields.length < 2) {
      failures.push({
        kind: "invalid_schema",
        message: `indexes[${i}] (${collectionGroup}) must declare at least 2 composite fields.`,
      });
      continue;
    }

    const fields: IndexFieldSpec[] = [];
    let fieldValid = true;
    for (let j = 0; j < rawFields.length; j += 1) {
      const rawField = rawFields[j];
      if (!isPlainObject(rawField)) {
        failures.push({
          kind: "invalid_schema",
          message: `indexes[${i}].fields[${j}] (${collectionGroup}) must be an object.`,
        });
        fieldValid = false;
        break;
      }

      const fieldPath = rawField["fieldPath"];
      if (typeof fieldPath !== "string" || fieldPath.trim() === "") {
        failures.push({
          kind: "invalid_schema",
          message: `indexes[${i}].fields[${j}] (${collectionGroup}) has invalid 'fieldPath'.`,
        });
        fieldValid = false;
        break;
      }

      const order = rawField["order"];
      const arrayConfig = rawField["arrayConfig"];
      const hasOrder = order !== undefined;
      const hasArray = arrayConfig !== undefined;

      if (hasOrder === hasArray) {
        failures.push({
          kind: "invalid_schema",
          message: `indexes[${i}].fields[${j}] (${collectionGroup}.${fieldPath}) must set exactly one of 'order' or 'arrayConfig'.`,
        });
        fieldValid = false;
        break;
      }

      if (hasOrder) {
        if (order !== "ASCENDING" && order !== "DESCENDING") {
          failures.push({
            kind: "invalid_schema",
            message: `indexes[${i}].fields[${j}] (${collectionGroup}.${fieldPath}) has invalid 'order' (${String(order)}).`,
          });
          fieldValid = false;
          break;
        }
        fields.push({ fieldPath, order });
      } else {
        if (arrayConfig !== "CONTAINS") {
          failures.push({
            kind: "invalid_schema",
            message: `indexes[${i}].fields[${j}] (${collectionGroup}.${fieldPath}) has invalid 'arrayConfig' (${String(arrayConfig)}).`,
          });
          fieldValid = false;
          break;
        }
        fields.push({ fieldPath, arrayConfig });
      }
    }

    if (fieldValid) {
      indexes.push({
        collectionGroup,
        queryScope,
        fields,
      });
    }
  }

  if (failures.length > 0) {
    return { failures };
  }

  return {
    parsed: {
      indexes,
      fieldOverrides: rawFieldOverrides,
    },
    failures: [],
  };
}

function sameStringSequence(
  left: readonly string[],
  right: readonly string[],
): boolean {
  return (
    left.length === right.length &&
    left.every((value, idx) => value === right[idx])
  );
}

function classifyMismatch(
  expected: CatalogCompositeExpectation,
  candidates: readonly CompositeIndexSpec[],
): ValidationFailure {
  const sameCollection = candidates.filter(
    (c) => c.collectionGroup === expected.collectionGroup,
  );
  const expectedFieldNames = expected.fields.map((f) => f.fieldPath);
  const expectedSortedNames = [...expectedFieldNames].sort();

  for (const candidate of sameCollection) {
    if (candidate.fields.length !== expected.fields.length) {
      continue;
    }

    const candidateNames = candidate.fields.map((f) => f.fieldPath);
    const exactOrderNames = sameStringSequence(
      candidateNames,
      expectedFieldNames,
    );

    if (exactOrderNames) {
      if (candidate.queryScope !== expected.queryScope) {
        return {
          kind: "wrong_scope",
          qrId: expected.qrId,
          message: `${expected.qrId} has wrong queryScope: expected "${expected.queryScope}", found "${candidate.queryScope}" for ${formatIndex(expected)}.`,
        };
      }

      for (let i = 0; i < expected.fields.length; i += 1) {
        const expField = expected.fields[i];
        const actField = candidate.fields[i];
        if (!expField || !actField) {
          continue;
        }
        const expIsArray = "arrayConfig" in expField;
        const actIsArray = "arrayConfig" in actField;
        if (expIsArray !== actIsArray) {
          return {
            kind: "wrong_array_mode",
            qrId: expected.qrId,
            message: `${expected.qrId} has wrong array mode on "${expField.fieldPath}": expected ${formatField(expField)}, found ${formatField(actField)}.`,
          };
        }
        if ("order" in expField && "order" in actField) {
          if (expField.order !== actField.order) {
            return {
              kind: "reversed_direction",
              qrId: expected.qrId,
              message: `${expected.qrId} has reversed direction on "${expField.fieldPath}": expected ${expField.order}, found ${actField.order}.`,
            };
          }
        }
      }
    } else if (
      sameStringSequence([...candidateNames].sort(), expectedSortedNames)
    ) {
      return {
        kind: "reordered_fields",
        qrId: expected.qrId,
        message: `${expected.qrId} has reordered fields: expected (${expectedFieldNames.join(", ")}), found (${candidateNames.join(", ")}).`,
      };
    }
  }

  return {
    kind: "missing_index",
    qrId: expected.qrId,
    message: `Missing composite index for ${expected.qrId}: ${formatIndex(expected)}.`,
  };
}

/**
 * Validates a parsed `firestore.indexes.json` object against the independent
 * DATABASE.md query catalog expectations with exact 1:1 matching.
 */
export function validateFirestoreIndexes(
  rawConfig: unknown,
  expectedCatalog: readonly CatalogCompositeExpectation[],
): ValidationFailure[] {
  const { parsed, failures: schemaFailures } = parseIndexesFile(rawConfig);
  if (!parsed) {
    return schemaFailures;
  }

  const failures: ValidationFailure[] = [];

  if (parsed.fieldOverrides.length > 0) {
    failures.push({
      kind: "invalid_schema",
      message: `Expected zero fieldOverrides in firestore.indexes.json, found ${parsed.fieldOverrides.length}.`,
    });
  }

  const actualByKey = new Map<string, CompositeIndexSpec>();
  for (const actual of parsed.indexes) {
    const key = indexKey(actual);
    if (actualByKey.has(key)) {
      failures.push({
        kind: "duplicate_index",
        message: `Duplicate composite index declared: ${formatIndex(actual)}.`,
      });
    } else {
      actualByKey.set(key, actual);
    }
  }

  const expectedKeys = new Set<string>();
  const unmatchedActuals = new Set<CompositeIndexSpec>(parsed.indexes);

  for (const expected of expectedCatalog) {
    const key = indexKey(expected);
    expectedKeys.add(key);
    const match = actualByKey.get(key);
    if (match) {
      unmatchedActuals.delete(match);
    }
  }

  for (const expected of expectedCatalog) {
    const key = indexKey(expected);
    if (!actualByKey.has(key)) {
      failures.push(classifyMismatch(expected, [...unmatchedActuals]));
    }
  }

  for (const extra of unmatchedActuals) {
    if (!expectedKeys.has(indexKey(extra))) {
      failures.push({
        kind: "unexpected_index",
        message: `Unexpected/drifted composite index declared: ${formatIndex(extra)}.`,
      });
    }
  }

  return failures;
}

/**
 * Formats validation failures into an actionable error message and throws if any exist.
 */
export function assertFirestoreIndexesValid(
  rawConfig: unknown,
  expectedCatalog: readonly CatalogCompositeExpectation[],
): void {
  const failures = validateFirestoreIndexes(rawConfig, expectedCatalog);
  if (failures.length > 0) {
    const details = failures.map((f) => `- [${f.kind}] ${f.message}`).join("\n");
    throw new Error(
      `Firestore composite index drift detected (${failures.length} issue(s)):\n${details}`,
    );
  }
}

/**
 * Reads `firestore.indexes.json` and `docs/DATABASE.md` from disk and asserts
 * exact 1:1 composite index alignment.
 */
export function assertFirestoreIndexFilesMatchCatalog(
  indexesJsonPath: string,
  databaseMarkdownPath: string,
): readonly CatalogCompositeExpectation[] {
  const databaseMarkdown = fs.readFileSync(databaseMarkdownPath, "utf8");
  const expectedCatalog = parseDatabaseCompositeCatalog(databaseMarkdown);
  const rawIndexes: unknown = JSON.parse(
    fs.readFileSync(indexesJsonPath, "utf8"),
  );
  assertFirestoreIndexesValid(rawIndexes, expectedCatalog);
  return expectedCatalog;
}
