import type { DocumentReference, Firestore } from "firebase-admin/firestore";
import type { FirestoreDocumentSnapshotLike } from "../../shared";
import {
  QUEUES_COLLECTION,
  STAFF_INVITES_COLLECTION,
  STAFF_MEMBERS_COLLECTION,
  TICKETS_COLLECTION,
  ORGANIZATIONS_COLLECTION,
  type OrganizationStore,
  type OrganizationStoreTransaction,
  type PendingInviteRecordSnapshot,
  type QueueRecordSnapshot,
  type StaffMemberRecordSnapshot,
} from "./types";

const ACTIVE_TICKET_STATUSES = ["waiting", "called", "serving"] as const;

/**
 * Firebase Admin Firestore adapter implementing transactional Organization queries and writes
 * using the exact composite indexes declared in `firebase/firestore.indexes.json` (QR-06, QR-08, QR-13, QR-14, QR-23).
 */
export function createFirestoreOrganizationStore(
  db: Firestore,
): OrganizationStore<DocumentReference> {
  return {
    doc(documentPath: string): DocumentReference {
      return db.doc(documentPath);
    },
    generateOrgId(): string {
      return db.collection(ORGANIZATIONS_COLLECTION).doc().id;
    },
    runTransaction<T>(
      fn: (tx: OrganizationStoreTransaction<DocumentReference>) => Promise<T>,
    ): Promise<T> {
      return db.runTransaction(async (tx) => {
        const txAdapter: OrganizationStoreTransaction<DocumentReference> = {
          async get(documentRef: DocumentReference): Promise<FirestoreDocumentSnapshotLike> {
            const snap = await tx.get(documentRef);
            return {
              exists: snap.exists,
              data: () => snap.data() as Record<string, unknown> | undefined,
            };
          },
          set(documentRef: DocumentReference, data: Record<string, unknown>) {
            tx.set(documentRef, data);
          },
          update(documentRef: DocumentReference, fields: Record<string, unknown>) {
            tx.update(documentRef, fields);
          },
          delete(documentRef: DocumentReference) {
            tx.delete(documentRef);
          },
          async listOrgQueues(
            orgId: string,
            options?: { readonly archivedOnly?: false },
          ): Promise<readonly QueueRecordSnapshot[]> {
            const baseQuery = db
              .collection(QUEUES_COLLECTION)
              .where("orgId", "==", orgId);
            const query =
              options?.archivedOnly === false
                ? baseQuery.where("archived", "==", false).orderBy("createdAt", "asc")
                : baseQuery.orderBy("createdAt", "asc");
            const snap = await tx.get(query);
            return snap.docs.map((docSnap) => ({
              queueId: docSnap.id,
              data: docSnap.data() as Record<string, unknown>,
            }));
          },
          async listOrgStaffMembers(
            orgId: string,
          ): Promise<readonly StaffMemberRecordSnapshot[]> {
            const query = db
              .collection(STAFF_MEMBERS_COLLECTION)
              .where("orgId", "==", orgId)
              .orderBy("joinedAt", "desc");
            const snap = await tx.get(query);
            return snap.docs.map((docSnap) => {
              const data = docSnap.data() as Record<string, unknown>;
              return {
                docId: docSnap.id,
                uid: String(data["uid"]),
              };
            });
          },
          async listPendingOrgInvites(
            orgId: string,
          ): Promise<readonly PendingInviteRecordSnapshot[]> {
            const query = db
              .collection(STAFF_INVITES_COLLECTION)
              .where("orgId", "==", orgId)
              .where("status", "==", "pending")
              .orderBy("createdAt", "desc");
            const snap = await tx.get(query);
            return snap.docs.map((docSnap) => {
              const data = docSnap.data() as Record<string, unknown>;
              return {
                inviteId: docSnap.id,
                inviteCode:
                  typeof data["inviteCode"] === "string" ? data["inviteCode"] : null,
              };
            });
          },
          async hasActiveTicketsInSession(
            orgId: string,
            queueId: string,
            sessionId: string,
          ): Promise<boolean> {
            const query = db
              .collection(TICKETS_COLLECTION)
              .where("orgId", "==", orgId)
              .where("queueId", "==", queueId)
              .where("sessionId", "==", sessionId)
              .where("status", "in", [...ACTIVE_TICKET_STATUSES])
              .limit(1);
            const snap = await tx.get(query);
            return !snap.empty;
          },
        };
        return fn(txAdapter);
      });
    },
  };
}
