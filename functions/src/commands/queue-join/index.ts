import { getAuth } from "firebase-admin/auth";
import { getFirestore } from "firebase-admin/firestore";
import { onCall, type CallableOptions, type CallableRequest } from "firebase-functions/v2/https";
import { createDawrError, createStructuredLogger, DAWR_REGION } from "../../shared";
import { resolveHostingOrigin } from "../../shared/hosting-origin";
import { mapQueueCallableError } from "./errors";
import { QueueJoinService } from "./service";

const options: CallableOptions = {
  region: DAWR_REGION,
  maxInstances: 10,
  serviceAccount: "dawr-cmd-sa@",
  enforceAppCheck: false,
};
const logger = createStructuredLogger({ component: "command-api-queue-join" });

async function requireAuthenticatedCustomer(request: CallableRequest<unknown>): Promise<string> {
  if (!request.auth?.rawToken) {
    throw createDawrError("unauthenticated");
  }
  const token = await getAuth().verifyIdToken(request.auth.rawToken, true).catch(() => {
    throw createDawrError("unauthenticated");
  });
  if (token["role"] !== "customer") {
    throw createDawrError("forbidden_role");
  }
  return token.uid;
}

function customerQueueCallable<T>(
  operation: "lookupQueue" | "joinQueue",
  execute: (service: QueueJoinService, uid: string, data: unknown) => Promise<T>,
) {
  return onCall(options, async (request) => {
    try {
      const uid = await requireAuthenticatedCustomer(request);
      const service = new QueueJoinService({
        db: getFirestore(),
        hostingOrigin: resolveHostingOrigin(process.env),
      });
      return await execute(service, uid, request.data);
    } catch (error) {
      throw mapQueueCallableError(error, operation, logger);
    }
  });
}

/** API-15 */
export const lookupQueue = customerQueueCallable("lookupQueue", (service, uid, data) =>
  service.lookup(uid, data),
);

/** API-16 */
export const joinQueue = customerQueueCallable("joinQueue", (service, uid, data) =>
  service.join(uid, data),
);
