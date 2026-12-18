import { existsSync, readFileSync } from "node:fs";
import path from "node:path";
import { applicationDefault, deleteApp, initializeApp } from "firebase-admin/app";
import { getFirestore, type Firestore } from "firebase-admin/firestore";
import type { BackupTarget } from "./collections";

const LOOPBACK_HOSTS = new Set(["127.0.0.1", "localhost", "[::1]"]);
const LIVE_PROJECT_IDS = new Set(["dawr-staging", "dawr-prod"]);
const CANONICAL_PROJECTS: Record<"staging" | "prod", string> = {
  staging: "dawr-staging",
  prod: "dawr-prod",
};

export interface ResolveTargetOptions {
  readonly target: BackupTarget;
  readonly projectId?: string | undefined;
  readonly firebasercPath?: string | undefined;
  readonly env?: NodeJS.ProcessEnv | undefined;
}

export type ResolvedTarget =
  | {
      readonly target: "staging" | "prod";
      readonly projectId: string;
      readonly useEmulator: false;
    }
  | {
      readonly target: "emulator";
      readonly projectId: string;
      readonly useEmulator: true;
      readonly emulatorHost: string;
    };

function parseEmulatorHost(rawHost: string): string {
  const trimmed = rawHost.trim();
  const lastColon = trimmed.lastIndexOf(":");
  if (lastColon <= 0 || lastColon === trimmed.length - 1) {
    throw new Error(
      `FIRESTORE_EMULATOR_HOST must be in host:port format (got "${rawHost}").`,
    );
  }
  const host = trimmed.slice(0, lastColon);
  const port = Number(trimmed.slice(lastColon + 1));
  if (!LOOPBACK_HOSTS.has(host)) {
    throw new Error(
      `FIRESTORE_EMULATOR_HOST must target a local loopback host (127.0.0.1, localhost, or [::1]), got "${host}".`,
    );
  }
  if (!Number.isInteger(port) || port <= 0 || port > 65535) {
    throw new Error(`FIRESTORE_EMULATOR_HOST has an invalid port in "${rawHost}".`);
  }
  return trimmed;
}

function readFirebasercProject(
  target: "staging" | "prod",
  explicitPath?: string,
): string {
  const candidatePath =
    explicitPath ?? path.resolve(__dirname, "../../../.firebaserc");

  if (!existsSync(candidatePath)) {
    return CANONICAL_PROJECTS[target];
  }

  const parsed = JSON.parse(readFileSync(candidatePath, "utf8")) as {
    projects?: Record<string, unknown>;
  };
  const project = parsed.projects?.[target];
  if (typeof project !== "string" || project.trim().length === 0) {
    throw new Error(
      `Missing "${target}" project alias in ${candidatePath}.`,
    );
  }
  return project.trim();
}

/**
 * Ensures live operations never authenticate using static service-account JSON key files.
 */
export function assertNoStaticServiceAccountKey(
  env: NodeJS.ProcessEnv = process.env,
): void {
  const credentialsPath = env["GOOGLE_APPLICATION_CREDENTIALS"]?.trim();
  if (!credentialsPath) {
    return;
  }

  let parsed: Record<string, unknown>;
  try {
    parsed = JSON.parse(readFileSync(credentialsPath, "utf8")) as Record<
      string,
      unknown
    >;
  } catch {
    throw new Error(
      "GOOGLE_APPLICATION_CREDENTIALS must not point to an unreadable or invalid key file. Remove it and use short-lived ADC via 'gcloud auth application-default login'.",
    );
  }

  const credType = parsed["type"];
  if (
    credType === "service_account" ||
    typeof parsed["private_key"] === "string" ||
    (credType !== "authorized_user" && credType !== "external_account")
  ) {
    throw new Error(
      "Refusing static service-account key in GOOGLE_APPLICATION_CREDENTIALS. Use short-lived ADC via 'gcloud auth application-default login'.",
    );
  }
}

/**
 * Resolves and validates the explicit target environment and credential boundaries.
 */
export function resolveTargetConfig(options: ResolveTargetOptions): ResolvedTarget {
  const env = options.env ?? process.env;

  if (options.target === "emulator") {
    if (env["GOOGLE_APPLICATION_CREDENTIALS"]?.trim()) {
      throw new Error(
        "Emulator mode must be isolated from cloud credentials: unset GOOGLE_APPLICATION_CREDENTIALS before running.",
      );
    }
    if (env["FIREBASE_TOKEN"]?.trim()) {
      throw new Error(
        "Emulator mode must be isolated from cloud credentials: unset FIREBASE_TOKEN before running.",
      );
    }

    const emulatorHostRaw = env["FIRESTORE_EMULATOR_HOST"]?.trim();
    if (!emulatorHostRaw) {
      throw new Error(
        "FIRESTORE_EMULATOR_HOST is required for target \"emulator\". Run inside `firebase emulators:exec`.",
      );
    }
    const emulatorHost = parseEmulatorHost(emulatorHostRaw);

    const projectId = (
      options.projectId ??
      env["GCLOUD_PROJECT"] ??
      env["GOOGLE_CLOUD_PROJECT"] ??
      ""
    ).trim();

    if (!projectId) {
      throw new Error(
        'Missing isolated demo project ID for target "emulator". Pass --project demo-... or run inside `firebase emulators:exec`.',
      );
    }
    if (LIVE_PROJECT_IDS.has(projectId) || !projectId.startsWith("demo-")) {
      throw new Error(
        `Refusing to run emulator export against non-demo project "${projectId}". Use a demo-* project ID.`,
      );
    }

    return {
      target: "emulator",
      projectId,
      useEmulator: true,
      emulatorHost,
    };
  }

  if (env["FIRESTORE_EMULATOR_HOST"]?.trim()) {
    throw new Error(
      `Refusing live "${options.target}" export while FIRESTORE_EMULATOR_HOST is set.`,
    );
  }

  assertNoStaticServiceAccountKey(env);

  const expectedProjectId = readFirebasercProject(
    options.target,
    options.firebasercPath,
  );
  if (
    options.projectId !== undefined &&
    options.projectId.trim() !== expectedProjectId
  ) {
    throw new Error(
      `Project ID mismatch for target "${options.target}": expected "${expectedProjectId}", got "${options.projectId}".`,
    );
  }

  return {
    target: options.target,
    projectId: expectedProjectId,
    useEmulator: false,
  };
}

/**
 * Initializes a Firestore Admin SDK client bound strictly to the validated target.
 */
export function createTargetFirestore(resolved: ResolvedTarget): {
  readonly firestore: Firestore;
  readonly cleanup: () => Promise<void>;
} {
  const appName = `dawr-backup-${resolved.target}-${Date.now()}-${Math.random().toString(36).slice(2, 8)}`;
  const app = resolved.useEmulator
    ? initializeApp({ projectId: resolved.projectId }, appName)
    : initializeApp(
        {
          projectId: resolved.projectId,
          credential: applicationDefault(),
        },
        appName,
      );

  const firestore = getFirestore(app);
  if (resolved.useEmulator) {
    firestore.settings({ host: resolved.emulatorHost, ssl: false });
  }
  return {
    firestore,
    cleanup: async () => {
      await deleteApp(app).catch(() => undefined);
    },
  };
}
