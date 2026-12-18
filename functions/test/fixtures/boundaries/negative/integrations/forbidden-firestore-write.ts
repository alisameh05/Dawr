import { getFirestore } from "firebase-admin/firestore";

export function forbiddenIntegrationFirestoreAccess(): unknown {
  return getFirestore();
}
