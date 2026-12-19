import { getFirestore, type DocumentReference } from "firebase-admin/firestore";
import { onCall, type CallableOptions } from "firebase-functions/v2/https";
import { DAWR_REGION } from "../../shared";
import { getDefaultAdminApp, resolveProviderAuthContext } from "./auth";
import { createFirestoreOrganizationStore } from "./firestore-store";
import {
  executeCreateOrganization,
  executeDeleteOrganization,
  executeUpdateOrganization,
  type OrganizationServiceDeps,
  type ProviderAuthContext,
} from "./service";

const COMMAND_CALLABLE_OPTIONS: CallableOptions = {
  region: DAWR_REGION,
  maxInstances: 10,
  serviceAccount: "dawr-cmd-sa@",
  enforceAppCheck: false,
};

function createOrganizationCallable<TResult>(
  executor: (
    deps: OrganizationServiceDeps<DocumentReference>,
    auth: ProviderAuthContext,
    rawData: unknown,
  ) => Promise<TResult>,
) {
  return onCall(COMMAND_CALLABLE_OPTIONS, async (request) => {
    const auth = await resolveProviderAuthContext(request);
    const store = createFirestoreOrganizationStore(
      getFirestore(getDefaultAdminApp()),
    );
    return executor({ store }, auth, request.data);
  });
}

/**
 * API-04: Create Organization (`createOrganization`).
 */
export const createOrganization = createOrganizationCallable(
  executeCreateOrganization,
);

/**
 * API-05: Update Organization profile (`updateOrganization`).
 */
export const updateOrganization = createOrganizationCallable(
  executeUpdateOrganization,
);

/**
 * API-06: Soft-delete Organization safely (`deleteOrganization`).
 */
export const deleteOrganization = createOrganizationCallable(
  executeDeleteOrganization,
);
