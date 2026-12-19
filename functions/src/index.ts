import { getApps, initializeApp } from "firebase-admin/app";
import { setGlobalOptions } from "firebase-functions/v2";
import { DAWR_REGION } from "./shared";

if (getApps().length === 0) {
  initializeApp();
}

setGlobalOptions({ region: DAWR_REGION });

export { health } from "./commands/health";
export {
  createStaffInvite,
  manageStaffMember,
  redeemStaffInvite,
  revokeStaffInvite,
} from "./commands/team";
