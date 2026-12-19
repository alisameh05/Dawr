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
