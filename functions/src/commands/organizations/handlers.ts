import { getFirestore, type Firestore } from "firebase-admin/firestore";
import { onCall, type CallableOptions } from "firebase-functions/v2/https";
import { DAWR_REGION } from "../../shared";
import { getDefaultAdminApp, resolveProviderAuthContext } from "./auth";
import { createFirestoreOrganizationStore } from "./firestore-store";
import {
  executeCreateOrganization,
  executeDeleteOrganization,
  executeUpdateOrganization,
} from "./service";

const COMMAND_CALLABLE_OPTIONS: CallableOptions = {
  region: DAWR_REGION,
  maxInstances: 10,
  serviceAccount: "dawr-cmd-sa@",
  enforceAppCheck: false,
};

function getAdminFirestore(): Firestore {
  return getFirestore(getDefaultAdminApp());
}

/**
 * API-04: Create Organization (`createOrganization`).
 */
export const createOrganization = onCall(
  COMMAND_CALLABLE_OPTIONS,
  async (request) => {
    const auth = await resolveProviderAuthContext(request);
    const store = createFirestoreOrganizationStore(getAdminFirestore());
    return executeCreateOrganization({ store }, auth, request.data);
  },
);

/**
 * API-05: Update Organization profile (`updateOrganization`).
 */
export const updateOrganization = onCall(
  COMMAND_CALLABLE_OPTIONS,
  async (request) => {
    const auth = await resolveProviderAuthContext(request);
    const store = createFirestoreOrganizationStore(getAdminFirestore());
    return executeUpdateOrganization({ store }, auth, request.data);
  },
);

/**
 * API-06: Soft-delete Organization safely (`deleteOrganization`).
 */
export const deleteOrganization = onCall(
  COMMAND_CALLABLE_OPTIONS,
  async (request) => {
    const auth = await resolveProviderAuthContext(request);
    const store = createFirestoreOrganizationStore(getAdminFirestore());
    return executeDeleteOrganization({ store }, auth, request.data);
  },
);
