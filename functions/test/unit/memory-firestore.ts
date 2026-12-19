import type { TeamDbLike, TeamDocRefLike, TeamQueryLike } from "../../src/commands/team";
import type {
  FirestoreDbLike,
  FirestoreDocumentSnapshotLike,
  FirestoreTransactionLike,
} from "../../src/shared/firestore-ports";

export interface MemoryDocRef {
  readonly path: string;
}

export function createMemoryFirestoreStore() {
  const store = new Map<string, Record<string, unknown>>();
  const db: FirestoreDbLike<MemoryDocRef> = {
    doc(documentPath: string) {
      return { path: documentPath };
    },
  };
  const tx: FirestoreTransactionLike<MemoryDocRef> = {
    async get(ref: MemoryDocRef): Promise<FirestoreDocumentSnapshotLike> {
      const data = store.get(ref.path);
      return {
        exists: data !== undefined,
        data: () => data,
      };
    },
    set(ref: MemoryDocRef, data: Record<string, unknown>) {
      store.set(ref.path, data);
    },
  };
  return { store, db, tx };
}

function cloneValue(value: unknown): unknown {
  if (value instanceof Date) {
    return new Date(value.getTime());
  }
  if (Array.isArray(value)) {
    return value.map((item) => cloneValue(item));
  }
  if (typeof value === "object" && value !== null) {
    const out: Record<string, unknown> = {};
    for (const [k, v] of Object.entries(value)) {
      out[k] = cloneValue(v);
    }
    return out;
  }
  return value;
}

function cloneRecord(record: Record<string, unknown>): Record<string, unknown> {
  return cloneValue(record) as Record<string, unknown>;
}

function applyUpdatePatch(
  existing: Record<string, unknown>,
  patch: Record<string, unknown>,
): Record<string, unknown> {
  const next = cloneRecord(existing);
  for (const [key, rawValue] of Object.entries(patch)) {
    const value = cloneValue(rawValue);
    if (!key.includes(".")) {
      next[key] = value;
      continue;
    }
    const parts = key.split(".");
    let cursor: Record<string, unknown> = next;
    for (let i = 0; i < parts.length - 1; i++) {
      const part = parts[i]!;
      const child = cursor[part];
      if (typeof child !== "object" || child === null || Array.isArray(child)) {
        cursor[part] = {};
      }
      cursor = cursor[part] as Record<string, unknown>;
    }
    const leaf = parts[parts.length - 1]!;
    cursor[leaf] = value;
  }
  return next;
}

export interface MemoryQueryFilter {
  readonly field: string;
  readonly op: "==" | "array-contains";
  readonly value: unknown;
}

export function createTransactionalMemoryDb(options?: {
  readonly transactionRetriesBeforeCommit?: number;
}) {
  const store = new Map<string, Record<string, unknown>>();
  const failUpdatePaths = new Set<string>();
  let remainingForcedRetries = options?.transactionRetriesBeforeCommit ?? 0;
  let autoIdCounter = 1;

  function makeDocRef(docPath: string): TeamDocRefLike {
    const parts = docPath.split("/");
    const id = parts[parts.length - 1] ?? docPath;
    return {
      id,
      path: docPath,
      async update(data: Record<string, unknown>) {
        if (failUpdatePaths.delete(docPath)) {
          throw new Error(`Simulated write failure on ${docPath}`);
        }
        const existing = store.get(docPath);
        if (!existing) {
          throw new Error(`Document not found for update: ${docPath}`);
        }
        store.set(docPath, applyUpdatePatch(existing, data));
      },
    };
  }

  function makeQuery(
    collectionName: string,
    filters: readonly MemoryQueryFilter[],
  ): TeamQueryLike<TeamDocRefLike> {
    return {
      where(field: string, op: "==" | "array-contains", value: unknown) {
        return makeQuery(collectionName, [...filters, { field, op, value }]);
      },
      async get() {
        const prefix = `${collectionName}/`;
        const docs: Array<{
          readonly id: string;
          readonly ref: TeamDocRefLike;
          data(): Record<string, unknown>;
        }> = [];
        for (const [docPath, record] of store.entries()) {
          if (!docPath.startsWith(prefix)) {
            continue;
          }
          const rest = docPath.slice(prefix.length);
          if (rest.includes("/")) {
            continue;
          }
          const matches = filters.every((f) => {
            const actual = record[f.field];
            if (f.op === "==") {
              return actual === f.value;
            }
            return Array.isArray(actual) && actual.includes(f.value);
          });
          if (matches) {
            const ref = makeDocRef(docPath);
            docs.push({
              id: ref.id,
              ref,
              data: () => cloneRecord(record),
            });
          }
        }
        return { docs };
      },
    };
  }

  const db: TeamDbLike<TeamDocRefLike> = {
    doc(documentPath: string) {
      return makeDocRef(documentPath);
    },
    collection(collectionPath: string) {
      return {
        doc(id?: string) {
          const resolvedId =
            id ?? `mem_${String(autoIdCounter++).padStart(16, "0")}`;
          return makeDocRef(`${collectionPath}/${resolvedId}`);
        },
        where(field: string, op: "==" | "array-contains", value: unknown) {
          return makeQuery(collectionPath, [{ field, op, value }]);
        },
      };
    },
    async runTransaction<T>(
      updateFunction: (tx: Parameters<TeamDbLike<TeamDocRefLike>["runTransaction"]>[0] extends (tx: infer TTx) => Promise<unknown> ? TTx : never) => Promise<T>,
    ): Promise<T> {
      const maxAttempts = 5;
      for (let attempt = 1; attempt <= maxAttempts; attempt++) {
        const stagedSets = new Map<string, Record<string, unknown>>();
        const stagedUpdates = new Map<string, Record<string, unknown>>();
        const stagedDeletes = new Set<string>();
        let hasWritten = false;

        const tx = {
          async get(target: TeamDocRefLike | TeamQueryLike<TeamDocRefLike>) {
            if (hasWritten) {
              throw new Error("Firestore transactions require all reads before writes.");
            }
            if ("path" in target) {
              const data = store.get(target.path);
              return {
                exists: data !== undefined,
                data: () => (data ? cloneRecord(data) : undefined),
              };
            }
            return target.get();
          },
          set(ref: TeamDocRefLike, data: Record<string, unknown>) {
            hasWritten = true;
            stagedDeletes.delete(ref.path);
            stagedSets.set(ref.path, cloneRecord(data));
          },
          update(ref: TeamDocRefLike, data: Record<string, unknown>) {
            hasWritten = true;
            const current = stagedSets.get(ref.path) ?? store.get(ref.path);
            if (!current) {
              throw new Error(`Document does not exist: ${ref.path}`);
            }
            stagedUpdates.set(ref.path, applyUpdatePatch(current, data));
          },
          delete(ref: TeamDocRefLike) {
            hasWritten = true;
            stagedSets.delete(ref.path);
            stagedUpdates.delete(ref.path);
            stagedDeletes.add(ref.path);
          },
        };

        const result = await updateFunction(tx as never);
        if (remainingForcedRetries > 0) {
          remainingForcedRetries--;
          continue;
        }
        for (const path of stagedDeletes) {
          store.delete(path);
        }
        for (const [path, data] of stagedSets) {
          store.set(path, data);
        }
        for (const [path, data] of stagedUpdates) {
          store.set(path, data);
        }
        return result;
      }
      throw new Error("Transaction retry limit exceeded in memory store.");
    },
  };

  return {
    db,
    store,
    seedDoc(docPath: string, data: Record<string, unknown>) {
      store.set(docPath, cloneRecord(data));
    },
    getDoc(docPath: string) {
      const data = store.get(docPath);
      return data ? cloneRecord(data) : undefined;
    },
    failNextUpdateOn(docPath: string) {
      failUpdatePaths.add(docPath);
    },
  };
}
