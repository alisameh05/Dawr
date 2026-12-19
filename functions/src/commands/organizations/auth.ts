import { getApps, initializeApp, type App } from "firebase-admin/app";
import { getAuth, type DecodedIdToken } from "firebase-admin/auth";
import type { CallableRequest } from "firebase-functions/v2/https";
import { createDawrError } from "../../shared";
import type { ProviderAuthContext } from "./types";

export type VerifyIdTokenFn = (
  idToken: string,
  checkRevoked?: boolean,
) => Promise<DecodedIdToken>;

/**
 * Returns the default Firebase Admin App, initializing it if only named apps exist.
 */
export function getDefaultAdminApp(): App {
  const existing = getApps().find((app) => app.name === "[DEFAULT]");
  return existing ?? initializeApp();
}

function defaultVerifyIdToken(
  idToken: string,
  checkRevoked?: boolean,
): Promise<DecodedIdToken> {
  return getAuth(getDefaultAdminApp()).verifyIdToken(idToken, checkRevoked);
}

/**
 * Extracts and verifies active (non-revoked) Firebase Auth credentials for
 * organization Command API Callables (SC-02, SC-03, AD-05).
 */
export async function resolveProviderAuthContext(
  request: { readonly auth?: CallableRequest<unknown>["auth"] | undefined },
  verifyIdToken: VerifyIdTokenFn = defaultVerifyIdToken,
): Promise<ProviderAuthContext> {
  if (!request.auth) {
    throw createDawrError("unauthenticated");
  }

  let verifiedToken: DecodedIdToken = request.auth.token;
  if (typeof request.auth.rawToken === "string" && request.auth.rawToken.length > 0) {
    try {
      verifiedToken = await verifyIdToken(request.auth.rawToken, true);
    } catch {
      throw createDawrError("unauthenticated");
    }
  }

  return {
    uid: request.auth.uid,
    role: verifiedToken["role"],
    emailVerified: verifiedToken.email_verified === true,
    authTimeSeconds: verifiedToken.auth_time,
  };
}
