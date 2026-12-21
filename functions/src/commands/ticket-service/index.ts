import { getFirestore } from "firebase-admin/firestore";
import { getFunctions } from "firebase-admin/functions";
import { HttpsError, onCall, type CallableOptions } from "firebase-functions/v2/https";
import { createDawrError, createStructuredLogger, DAWR_REGION } from "../../shared";
import { getDefaultAdminApp, resolveProviderAuthContext } from "../organizations/auth";
import { AUTO_SKIP_TASK_FUNCTION_PATH, type AutoSkipTaskWirePayload } from "./domain";
import { TicketService } from "./service";

const options: CallableOptions = {
  region: DAWR_REGION,
  maxInstances: 10,
  serviceAccount: "dawr-cmd-sa@",
  enforceAppCheck: false,
};

const logger = createStructuredLogger({ component: "command-api-ticket-service" });

/** API-21 (P0: callNext, startServing, complete, skip; recall deferred to #59) */
export const advanceTicket = onCall(options, async (request) => {
  try {
    if (!request.auth?.rawToken) {
      throw createDawrError("unauthenticated");
    }
    const auth = await resolveProviderAuthContext(request);
    const app = getDefaultAdminApp();
    const service = new TicketService({
      db: getFirestore(app),
      logger,
      enqueueAutoSkip: async (payload, taskOptions) => {
        const queue = getFunctions(app).taskQueue<AutoSkipTaskWirePayload>(
          AUTO_SKIP_TASK_FUNCTION_PATH,
        );
        await queue.enqueue(payload, { scheduleTime: taskOptions.scheduleTime });
      },
    });
    return await service.advanceTicket({ uid: auth.uid, role: auth.role }, request.data);
  } catch (error) {
    if (error instanceof HttpsError) {
      throw error;
    }
    logger.error("callable_unexpected_failure", {
      operation: "advanceTicket",
      errorCode: "internal_error",
    });
    throw createDawrError("internal_error");
  }
});
