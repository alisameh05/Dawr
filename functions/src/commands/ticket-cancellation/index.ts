import { getFirestore } from "firebase-admin/firestore";
import { onCall } from "firebase-functions/v2/https";
import { createDawrError, createStructuredLogger, DAWR_REGION } from "../../shared";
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
    return await executeCancelTicket({
      db: getFirestore(getDefaultAdminApp()),
      logger,
      onApproachingTurnEligible(candidates) {
        // SPEC-2.3 will connect this post-commit port to the Notification Dispatcher.
        logger.info("ev03_handoff_pending", {
          operation: "cancelTicket",
          queueId: candidates[0]?.queueId,
          count: candidates.length,
        });
      },
    }, auth, request.data);
  } catch (error) {
    mapCancelTicketError(error, logger);
  }
});
