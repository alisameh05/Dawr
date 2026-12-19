import { setGlobalOptions } from "firebase-functions/v2";
import { DAWR_REGION } from "./shared";

setGlobalOptions({ region: DAWR_REGION });

export { health } from "./commands/health";
export { registerUser, updateUserProfile, deleteAccount } from "./commands/account";
export {
  createOrganization,
  deleteOrganization,
  updateOrganization,
} from "./commands/organizations";
