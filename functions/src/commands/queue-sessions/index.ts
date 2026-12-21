import { getFirestore } from "firebase-admin/firestore";
import { HttpsError, onCall, type CallableOptions } from "firebase-functions/v2/https";
import { createDawrError, createStructuredLogger, DAWR_REGION } from "../../shared";
import { getDefaultAdminApp, resolveProviderAuthContext } from "../organizations/auth";
import { QueueSessionsService } from "./service";

const options: CallableOptions = {
  region: DAWR_REGION,
  maxInstances: 10,
  serviceAccount: "dawr-cmd-sa@",
  enforceAppCheck: false,
};

const logger = createStructuredLogger({ component: "command-api-queue-sessions" });

function queueSessionCallable<T>(
  operation: "addWalkInTicket" | "transitionQueueStatus",
  execute: (
    service: QueueSessionsService,
    caller: { readonly uid: string; readonly role: unknown },
    data: unknown,
  ) => Promise<T>,
) {
  return onCall(options, async (request) => {
    try {
      if (!request.auth?.rawToken) {
        throw createDawrError("unauthenticated");
      }
      const auth = await resolveProviderAuthContext(request);
      const service = new QueueSessionsService({
        db: getFirestore(getDefaultAdminApp()),
        logger,
      });
      return await execute(service, { uid: auth.uid, role: auth.role }, request.data);
    } catch (error) {
      if (error instanceof HttpsError) {
        throw error;
      }
      logger.error("callable_unexpected_failure", {
        operation,
        errorCode: "internal_error",
      });
      throw createDawrError("internal_error");
    }
  });
}

/** API-19 */
export const addWalkInTicket = queueSessionCallable(
  "addWalkInTicket",
  (service, caller, data) => service.addWalkInTicket(caller, data),
);

/** API-20 */
export const transitionQueueStatus = queueSessionCallable(
  "transitionQueueStatus",
  (service, caller, data) => service.transitionQueueStatus(caller, data),
);
