import { getApps, initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { getFirestore } from "firebase-admin/firestore";
import { HttpsError, onCall, type CallableOptions, type CallableRequest } from "firebase-functions/v2/https";
import {
  createDawrError,
  createStructuredLogger,
  DAWR_REGION,
  USER_ROLES,
  type UserRole,
} from "../../shared";
import {
  parseDeleteAccountInput,
  parseRegisterUserInput,
  parseUpdateUserProfileInput,
} from "./account-domain";
import {
  AccountLifecycleService,
  createFirebaseAuthBoundary,
} from "./account-service";
import { createEv03AlertDispatcher } from "./ev03-dispatcher";
import type { CallerAuthSession } from "./types";

const ACCOUNT_CALLABLE_OPTIONS: CallableOptions = {
  region: DAWR_REGION,
  maxInstances: 10,
  serviceAccount: "dawr-cmd-sa@",
  enforceAppCheck: false,
};

const logger = createStructuredLogger({ component: "command-api-account" });

let cachedService: AccountLifecycleService | null = null;

function getAccountLifecycleService(): AccountLifecycleService {
  if (cachedService !== null) {
    return cachedService;
  }
  const app = getApps()[0] ?? initializeApp();
  const db = getFirestore(app);
  const dispatchEv03 = createEv03AlertDispatcher({ db, logger });
  cachedService = new AccountLifecycleService({
    db,
    auth: createFirebaseAuthBoundary(getAuth(app)),
    logger,
    onApproachingTurnEligible: async (candidates) => {
      await dispatchEv03(candidates);
    },
  });
  return cachedService;
}

function requireAuthenticatedUid(request: CallableRequest<unknown>): string {
  const uid = request.auth?.uid;
  if (typeof uid !== "string" || uid.length === 0) {
    throw createDawrError("unauthenticated");
  }
  return uid;
}

function requireRoleClaim(request: CallableRequest<unknown>): UserRole {
  const role = request.auth?.token?.["role"];
  if (typeof role !== "string" || !USER_ROLES.includes(role as UserRole)) {
    throw createDawrError("forbidden_role");
  }
  return role as UserRole;
}

function extractCallerAuthSession(request: CallableRequest<unknown>): CallerAuthSession {
  const uid = requireAuthenticatedUid(request);
  const authHeader = request.rawRequest?.headers?.authorization;
  const headerValue = Array.isArray(authHeader) ? authHeader[0] : authHeader;
  const rawIdToken =
    typeof headerValue === "string"
      ? (/^Bearer\s+(\S+)$/i.exec(headerValue.trim())?.[1] ?? null)
      : null;
  const iat = request.auth?.token?.iat;
  const tokenIatSeconds = typeof iat === "number" && Number.isFinite(iat) ? iat : undefined;
  return {
    uid,
    rawIdToken,
    tokenIatSeconds,
  };
}

function mapUnhandledError(operation: string, uid: string | null, err: unknown): never {
  if (err instanceof HttpsError) {
    throw err;
  }
  logger.error(
    "callable_unexpected_failure",
    {
      ...(uid !== null ? { uid } : {}),
      operation,
      errorCode: "internal_error",
    },
    err instanceof Error ? err.message : "Unexpected error",
  );
  throw createDawrError("internal_error");
}

/**
 * API-01: Register user account and set immutable `role` Custom Claim (`customer` | `service_provider`).
 */
export const registerUser = onCall(ACCOUNT_CALLABLE_OPTIONS, async (request) => {
  let uid: string | null = null;
  try {
    const session = extractCallerAuthSession(request);
    uid = session.uid;
    const input = parseRegisterUserInput(request.data);
    return await getAccountLifecycleService().registerUser(
      session,
      request.auth?.token?.["role"],
      input,
    );
  } catch (err) {
    mapUnhandledError("registerUser", uid, err);
  }
});

/**
 * API-02: Update user Display Name, language, and/or private FCM registration token.
 */
export const updateUserProfile = onCall(ACCOUNT_CALLABLE_OPTIONS, async (request) => {
  let uid: string | null = null;
  try {
    uid = requireAuthenticatedUid(request);
    const role = requireRoleClaim(request);
    const input = parseUpdateUserProfileInput(request.data);
    return await getAccountLifecycleService().updateUserProfile(uid, role, input);
  } catch (err) {
    mapUnhandledError("updateUserProfile", uid, err);
  }
});

/**
 * API-03: Synchronously cancel active turns, detach Staff, anonymize Ticket history,
 * erase DB-01/DB-02, revoke refresh tokens, and delete Firebase Auth user.
 */
export const deleteAccount = onCall(ACCOUNT_CALLABLE_OPTIONS, async (request) => {
  let uid: string | null = null;
  try {
    const session = extractCallerAuthSession(request);
    uid = session.uid;
    const role = requireRoleClaim(request);
    const input = parseDeleteAccountInput(request.data);
    return await getAccountLifecycleService().deleteAccount(
      session,
      role,
      request.auth?.token?.auth_time,
      input,
    );
  } catch (err) {
    mapUnhandledError("deleteAccount", uid, err);
  }
});
