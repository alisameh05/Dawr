import { getApps, initializeApp } from "firebase-admin/app";
import { setGlobalOptions } from "firebase-functions/v2";
import { DAWR_REGION } from "./shared";

if (getApps().length === 0) {
  initializeApp();
}

setGlobalOptions({ region: DAWR_REGION });

export { health } from "./commands/health";
export { registerUser, updateUserProfile, deleteAccount } from "./commands/account";
export {
  createOrganization,
  deleteOrganization,
  updateOrganization,
} from "./commands/organizations";
export {
  createStaffInvite,
  manageStaffMember,
  redeemStaffInvite,
  revokeStaffInvite,
} from "./commands/team";
export { createQueue, updateQueueConfig, regenerateQueueCode, archiveQueue } from "./commands/queues";
export { lookupQueue, joinQueue } from "./commands/queue-join";
export { cancelTicket } from "./commands/ticket-cancellation";
export { submitReview } from "./commands/reviews";
export { addWalkInTicket, transitionQueueStatus } from "./commands/queue-sessions";
export { advanceTicket } from "./commands/ticket-service";
export { autoSkipGraceTimer } from "./timers";
export { hourlyMaintenanceSweep } from "./scheduled";
