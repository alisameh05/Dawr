import { getAuth } from "firebase-admin/auth";
import { getFirestore, GrpcStatus } from "firebase-admin/firestore";
import { HttpsError, onCall, type CallableOptions, type CallableRequest } from "firebase-functions/v2/https";
import { createDawrError, createStructuredLogger, DAWR_REGION } from "../../shared";
import { resolveHostingOrigin } from "../../shared/hosting-origin";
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
      if (error instanceof HttpsError) {
        throw error;
      }
      if (error instanceof Error && "code" in error) {
        if (error.code === GrpcStatus.ABORTED) {
          throw createDawrError("conflict_retry");
        }
        if (error.code === GrpcStatus.UNAVAILABLE) {
          throw createDawrError("service_unavailable");
        }
      }
      // Never log raw Firestore errors, which may contain Queue code document paths.
      logger.error("callable_unexpected_failure", { operation, errorCode: "internal_error" });
      throw createDawrError("internal_error");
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
