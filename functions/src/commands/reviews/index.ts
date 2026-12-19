import { getAuth } from "firebase-admin/auth";
import { getFirestore } from "firebase-admin/firestore";
import { onCall, type CallableOptions } from "firebase-functions/v2/https";
import { createDawrError, createStructuredLogger, DAWR_REGION } from "../../shared";
import { executeSubmitReview } from "./service";

const COMMAND_MAX_INSTANCES = 10;
const logger = createStructuredLogger({ component: "command-api-reviews" });

const REVIEW_CALLABLE_OPTIONS: CallableOptions = {
  region: DAWR_REGION,
  maxInstances: COMMAND_MAX_INSTANCES,
  serviceAccount: "dawr-cmd-sa@",
  enforceAppCheck: false,
};

/** API-18: Submit a private post-service Review. */
export const submitReview = onCall(REVIEW_CALLABLE_OPTIONS, async (request) => {
  if (!request.auth) {
    throw createDawrError("unauthenticated");
  }

  const auth = getAuth();
  const token = await auth.verifyIdToken(request.auth.rawToken, true).catch(() => {
    throw createDawrError("unauthenticated");
  });
  if (token["role"] !== "customer") {
    throw createDawrError("forbidden_role");
  }

  return executeSubmitReview({ db: getFirestore(), logger, now: () => new Date() }, token.uid, request.data);
});
