import { LOOPBACK_HOSTS } from "./validation";

/**
 * Environment variable holding the Hosting origin printed in Queue QR URLs
 * (`https://<host>/q/<fallbackCode>`). Set per project in the gitignored
 * `functions/.env.<projectId>` file (SECURITY.md non-sensitive config).
 */
export const DAWR_HOSTING_ORIGIN_ENV = "DAWR_HOSTING_ORIGIN" as const;

/** Local Hosting emulator origin used when running inside the Functions emulator (API.md Local Emulator). */
export const EMULATOR_HOSTING_ORIGIN = "http://127.0.0.1:5000" as const;

const FIREBASE_PROJECT_ID_PATTERN = /^[a-z][a-z0-9-]{4,28}[a-z0-9]$/;

export type HostingOriginEnv = Readonly<Record<string, string | undefined>>;

function normalizeHostingOrigin(raw: string): string | null {
  let parsed: URL;
  try {
    parsed = new URL(raw);
  } catch {
    return null;
  }
  const isHttps = parsed.protocol === "https:";
  const isLoopbackHttp =
    parsed.protocol === "http:" && LOOPBACK_HOSTS.has(parsed.hostname);
  if (!isHttps && !isLoopbackHttp) {
    return null;
  }
  if (parsed.username !== "" || parsed.password !== "") {
    return null;
  }
  if (parsed.pathname !== "/" || parsed.search !== "" || parsed.hash !== "") {
    return null;
  }
  return parsed.origin;
}

/**
 * Resolves the configured Hosting origin for Queue QR URLs (R-06, API.md Conventions).
 * Precedence: `DAWR_HOSTING_ORIGIN` -> Functions emulator default -> `https://<projectId>.web.app`.
 * Returns null when no valid origin can be resolved so callers fail closed.
 */
export function resolveHostingOrigin(env: HostingOriginEnv): string | null {
  const configured = env[DAWR_HOSTING_ORIGIN_ENV]?.trim();
  if (configured !== undefined && configured.length > 0) {
    return normalizeHostingOrigin(configured);
  }
  if (env["FUNCTIONS_EMULATOR"] === "true") {
    return EMULATOR_HOSTING_ORIGIN;
  }
  const projectId = (env["GCLOUD_PROJECT"] ?? env["GOOGLE_CLOUD_PROJECT"])?.trim();
  if (projectId !== undefined && FIREBASE_PROJECT_ID_PATTERN.test(projectId)) {
    return `https://${projectId}.web.app`;
  }
  return null;
}

/**
 * Returns true when `rawUrl` is an absolute URL on exactly `hostingOrigin`
 * with no credentials, query string or fragment (foreign hosts are rejected).
 */
export function isUrlOnHostingOrigin(rawUrl: string, hostingOrigin: string): boolean {
  let parsed: URL;
  try {
    parsed = new URL(rawUrl.trim());
  } catch {
    return false;
  }
  return (
    parsed.origin === hostingOrigin &&
    parsed.username === "" &&
    parsed.password === "" &&
    parsed.search === "" &&
    parsed.hash === ""
  );
}
