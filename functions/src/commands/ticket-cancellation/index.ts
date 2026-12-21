import { getFirestore } from "firebase-admin/firestore";
import { onCall } from "firebase-functions/v2/https";
import { createDawrError, createStructuredLogger, DAWR_REGION } from "../../shared";
import { createEv03AlertDispatcher } from "../account/ev03-dispatcher";
import { getDefaultAdminApp, resolveProviderAuthContext } from "../organizations/auth";
import { mapCancelTicketError } from "./errors";
import { executeCancelTicket } from "./service";

const logger = createStructuredLogger({ component: "command-api-ticket-cancellation" });
const MAX_CALLABLE_INSTANCES = 10;

/** API-17 */
export const cancelTicket = onCall({
  region: DAWR_REGION,
  maxInstances: MAX_CALLABLE_INSTANCES,
  serviceAccount: "dawr-cmd-sa@",
  enforceAppCheck: false,
}, async (request) => {
  try {
    if (!request.auth?.rawToken) {
      throw createDawrError("unauthenticated");
    }
    const auth = await resolveProviderAuthContext(request);
    const db = getFirestore(getDefaultAdminApp());
    const dispatchEv03 = createEv03AlertDispatcher({
      db,
      logger,
      operation: "cancelTicket",
    });
    return await executeCancelTicket({
      db,
      logger,
      onApproachingTurnEligible: async (candidates) => {
        await dispatchEv03(candidates);
      },
    }, auth, request.data);
  } catch (error) {
    mapCancelTicketError(error, logger);
  }
});
