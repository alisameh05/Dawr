export interface EmulatorEndpoint {
  readonly raw: string;
  readonly host: string;
  readonly port: number;
}

export interface IsolatedEmulatorEnv {
  readonly projectId: string;
  readonly auth: EmulatorEndpoint;
  readonly firestore: EmulatorEndpoint;
  readonly functions: EmulatorEndpoint;
}

const LOOPBACK_HOSTS = new Set(["127.0.0.1", "localhost", "[::1]"]);
const LIVE_PROJECTS = new Set(["dawr-staging", "dawr-prod"]);

function parseHostPort(rawValue: string, envName: string): EmulatorEndpoint {
  const trimmed = rawValue.trim();
  const lastColon = trimmed.lastIndexOf(":");
  if (lastColon <= 0 || lastColon === trimmed.length - 1) {
    throw new Error(`${envName} must be in host:port format (got "${rawValue}").`);
  }

  const host = trimmed.slice(0, lastColon);
  const port = Number(trimmed.slice(lastColon + 1));
  if (!LOOPBACK_HOSTS.has(host)) {
    throw new Error(
      `${envName} must target a local loopback host (127.0.0.1, localhost, or [::1]), got "${host}".`,
    );
  }
  if (!Number.isInteger(port) || port <= 0 || port > 65535) {
    throw new Error(`${envName} has invalid port in "${rawValue}".`);
  }

  return { raw: trimmed, host, port };
}

function resolveProjectId(env: NodeJS.ProcessEnv): string {
  const direct =
    env["GCLOUD_PROJECT"] ??
    env["GOOGLE_CLOUD_PROJECT"] ??
    env["DAWR_PROJECT_ID"];

  if (direct && direct.trim().length > 0) {
    return direct.trim();
  }

  const firebaseConfig = env["FIREBASE_CONFIG"];
  if (firebaseConfig && firebaseConfig.trim().startsWith("{")) {
    try {
      const parsed = JSON.parse(firebaseConfig) as { projectId?: unknown };
      if (typeof parsed.projectId === "string" && parsed.projectId.trim().length > 0) {
        return parsed.projectId.trim();
      }
    } catch {
      // Ignore malformed FIREBASE_CONFIG and fall through to missing project error.
    }
  }

  throw new Error(
    "Missing local demo project ID (GCLOUD_PROJECT / GOOGLE_CLOUD_PROJECT / DAWR_PROJECT_ID). Refusing to run emulator tests.",
  );
}

/**
 * Fails safely if any Firebase Emulator endpoint is missing, non-loopback,
 * or if a live/non-demo Firebase project is selected.
 */
export function assertIsolatedEmulatorEnv(
  env: NodeJS.ProcessEnv = process.env,
): IsolatedEmulatorEnv {
  const authHostRaw = env["FIREBASE_AUTH_EMULATOR_HOST"]?.trim();
  if (!authHostRaw) {
    throw new Error(
      "FIREBASE_AUTH_EMULATOR_HOST is missing. Run tests inside `firebase emulators:exec`.",
    );
  }
  const auth = parseHostPort(authHostRaw, "FIREBASE_AUTH_EMULATOR_HOST");

  const firestoreHostRaw = env["FIRESTORE_EMULATOR_HOST"]?.trim();
  if (!firestoreHostRaw) {
    throw new Error(
      "FIRESTORE_EMULATOR_HOST is missing. Run tests inside `firebase emulators:exec`.",
    );
  }
  const firestore = parseHostPort(firestoreHostRaw, "FIRESTORE_EMULATOR_HOST");

  const hubHostRaw = env["FIREBASE_EMULATOR_HUB"]?.trim();
  const explicitFunctionsHost = env["FUNCTIONS_EMULATOR_HOST"]?.trim();

  if (!hubHostRaw && !explicitFunctionsHost) {
    throw new Error(
      "Neither FIREBASE_EMULATOR_HUB nor FUNCTIONS_EMULATOR_HOST is set. Refusing to run without Functions emulator.",
    );
  }
  if (hubHostRaw) {
    parseHostPort(hubHostRaw, "FIREBASE_EMULATOR_HUB");
  }

  const functions = parseHostPort(
    explicitFunctionsHost || "127.0.0.1:5001",
    "FUNCTIONS_EMULATOR_HOST",
  );

  const projectId = resolveProjectId(env);
  if (LIVE_PROJECTS.has(projectId) || !projectId.startsWith("demo-")) {
    throw new Error(
      `Refusing to run emulator tests against non-demo project "${projectId}". Use an isolated demo-* project (e.g., demo-dawr).`,
    );
  }

  return {
    projectId,
    auth,
    firestore,
    functions,
  };
}
