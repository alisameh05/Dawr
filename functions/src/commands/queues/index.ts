import { getFirestore } from "firebase-admin/firestore";
import { onCall, type CallableOptions } from "firebase-functions/v2/https";
import { DAWR_REGION } from "../../shared";
import { QueueManagementService } from "./service";

const options: CallableOptions = {
  region: DAWR_REGION,
  maxInstances: 10,
  serviceAccount: "dawr-cmd-sa@",
  enforceAppCheck: false,
};

function queueCallable(command: "createQueue" | "updateQueueConfig" | "regenerateQueueCode" | "archiveQueue") {
  return onCall(options, (request) => {
    const caller = request.auth
      ? { uid: request.auth.uid, role: request.auth.token["role"] }
      : null;
    const service = new QueueManagementService({ db: getFirestore() });
    return service[command](caller, request.data);
  });
}

/** API-11 */
export const createQueue = queueCallable("createQueue");

/** API-12 */
export const updateQueueConfig = queueCallable("updateQueueConfig");

/** API-13 */
export const regenerateQueueCode = queueCallable("regenerateQueueCode");

/** API-14 */
export const archiveQueue = queueCallable("archiveQueue");
