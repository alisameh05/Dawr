import { onCall } from "firebase-functions/v2/https";
import { buildScaffoldStatus, DAWR_REGION } from "../shared";

/**
 * Minimal unprivileged Callable confirming Functions runtime wiring and region alignment.
 * Performs zero Firestore, Auth admin, or Secret Manager access.
 */
export const health = onCall(
  { region: DAWR_REGION, maxInstances: 10, enforceAppCheck: false },
  (request) => {
    const projectId =
      process.env["GCLOUD_PROJECT"] ?? process.env["GCP_PROJECT"];
    const authenticatedUid = request.auth?.uid ?? null;
    return buildScaffoldStatus(projectId, authenticatedUid);
  },
);
