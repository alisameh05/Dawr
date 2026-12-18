import { existsSync, readFileSync, statSync } from 'node:fs';
import { dirname, isAbsolute, join, relative, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

export const PROJECT_MARKER = 'DAWR';
const LOOPBACK_HOSTS = new Set(['127.0.0.1', 'localhost', '[::1]']);
const LIVE_PROJECTS = new Set(['dawr-staging', 'dawr-prod']);

/**
 * Parses a JSON file and throws an actionable error naming the file on failure.
 */
function readJsonFile(filePath, label) {
  if (!existsSync(filePath)) {
    throw new Error(`Missing ${label} at ${filePath}.`);
  }
  const raw = readFileSync(filePath, 'utf8');
  try {
    return JSON.parse(raw);
  } catch (err) {
    const detail = err instanceof Error ? err.message : String(err);
    throw new Error(`Invalid JSON in ${label}: ${detail}`);
  }
}

/**
 * Ensures local Hosting verification targets an isolated demo-* project only.
 */
export function assertLocalHostingProject(projectId) {
  const trimmed = typeof projectId === 'string' ? projectId.trim() : '';
  if (!trimmed || LIVE_PROJECTS.has(trimmed) || !trimmed.startsWith('demo-')) {
    throw new Error(
      `Refusing to run Hosting check against non-demo project "${trimmed}". Use an isolated demo-* project (e.g., demo-dawr).`,
    );
  }
  return trimmed;
}

/**
 * Parses a host:port endpoint string and verifies it targets a loopback address.
 */
function assertLoopbackEndpoint(rawValue, envName) {
  const trimmed = rawValue.trim();
  const lastColon = trimmed.lastIndexOf(':');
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
}

/**
 * Extracts visible text inside <body> after stripping HTML comments and tags.
 */
function extractVisibleBodyText(html) {
  const withoutComments = html.replace(/<!--[\s\S]*?-->/g, ' ');
  const bodyMatch = /<body\b[^>]*>([\s\S]*?)<\/body>/i.exec(withoutComments);
  const target = bodyMatch ? bodyMatch[1] : '';
  return target.replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' ').trim();
}

/**
 * Verifies static HTML is script-free and carries the expected visible project marker in <body>.
 */
export function assertScriptFreeProjectHtml(html, sourceLabel, marker = PROJECT_MARKER) {
  if (/<script\b/i.test(html) || /\son[a-z]+\s*=/i.test(html) || /javascript\s*:/i.test(html)) {
    throw new Error(`${sourceLabel} must remain script-free (found script tag or inline handler).`);
  }
  const visibleBodyText = extractVisibleBodyText(html);
  if (!visibleBodyText.includes(marker)) {
    throw new Error(`${sourceLabel} is missing the expected visible marker "${marker}" inside <body>.`);
  }
}

/**
 * Resolves and validates local Hosting emulator environment variables.
 */
export function assertIsolatedHostingEmulatorEnv(env = process.env) {
  const hubHost = env.FIREBASE_EMULATOR_HUB?.trim();
  const hostingHost = env.FIREBASE_HOSTING_EMULATOR_HOST?.trim();
  if (!hubHost && !hostingHost) {
    throw new Error(
      'Hosting emulator environment is not active (missing FIREBASE_EMULATOR_HUB). Run via `firebase emulators:exec --only hosting`.',
    );
  }
  if (hubHost) {
    assertLoopbackEndpoint(hubHost, 'FIREBASE_EMULATOR_HUB');
  }
  if (hostingHost) {
    assertLoopbackEndpoint(hostingHost, 'FIREBASE_HOSTING_EMULATOR_HOST');
  }

  let projectId = env.GCLOUD_PROJECT ?? env.GOOGLE_CLOUD_PROJECT ?? env.DAWR_PROJECT_ID;
  if (!projectId && env.FIREBASE_CONFIG?.trim().startsWith('{')) {
    try {
      const parsed = JSON.parse(env.FIREBASE_CONFIG);
      if (typeof parsed.projectId === 'string') {
        projectId = parsed.projectId;
      }
    } catch {
      // Fall through to assertLocalHostingProject which rejects empty project IDs.
    }
  }

  return {
    projectId: assertLocalHostingProject(projectId ?? ''),
  };
}

/**
 * Validates firebase.json, .firebaserc, Hosting public root, and placeholder HTML.
 */
export function validateHostingConfig({
  repoRoot,
  projectId = 'demo-dawr',
  marker = PROJECT_MARKER,
}) {
  const safeProjectId = assertLocalHostingProject(projectId);
  const resolvedRoot = resolve(repoRoot);

  const firebaseJson = readJsonFile(join(resolvedRoot, 'firebase.json'), 'firebase.json');
  const firebasercPath = join(resolvedRoot, '.firebaserc');
  if (existsSync(firebasercPath)) {
    const firebaserc = readJsonFile(firebasercPath, '.firebaserc');
    if (firebaserc?.projects?.default) {
      throw new Error('.firebaserc must not define an implicit "default" project alias.');
    }
  }

  const hostingPublic = firebaseJson?.hosting?.public;
  if (typeof hostingPublic !== 'string' || hostingPublic.trim().length === 0) {
    throw new Error('firebase.json is missing a valid "hosting.public" path.');
  }

  const resolvedPublicDir = resolve(resolvedRoot, hostingPublic);
  const rel = relative(resolvedRoot, resolvedPublicDir);
  if (rel.startsWith('..') || isAbsolute(rel)) {
    throw new Error(`hosting.public ("${hostingPublic}") must resolve inside the repository root.`);
  }
  if (!existsSync(resolvedPublicDir) || !statSync(resolvedPublicDir).isDirectory()) {
    throw new Error(`Hosting public directory does not exist at ${resolvedPublicDir}.`);
  }

  const indexPath = join(resolvedPublicDir, 'index.html');
  if (!existsSync(indexPath) || !statSync(indexPath).isFile()) {
    throw new Error(`Missing landing page at ${indexPath}.`);
  }

  const indexHtml = readFileSync(indexPath, 'utf8');
  assertScriptFreeProjectHtml(indexHtml, 'hosting/public/index.html', marker);

  const hostingEmulator = firebaseJson?.emulators?.hosting;
  if (hostingEmulator !== undefined && (typeof hostingEmulator !== 'object' || hostingEmulator === null || Array.isArray(hostingEmulator))) {
    throw new Error('emulators.hosting in firebase.json must be an object.');
  }
  if (hostingEmulator?.host !== undefined && typeof hostingEmulator.host !== 'string') {
    throw new Error('emulators.hosting.host in firebase.json must be a string.');
  }
  if (hostingEmulator?.port !== undefined && typeof hostingEmulator.port !== 'number') {
    throw new Error('emulators.hosting.port in firebase.json must be a number.');
  }

  const emulatorHost = hostingEmulator?.host !== undefined ? hostingEmulator.host.trim() : '127.0.0.1';
  const emulatorPort = hostingEmulator?.port !== undefined ? hostingEmulator.port : 5000;

  if (!LOOPBACK_HOSTS.has(emulatorHost)) {
    throw new Error(`emulators.hosting.host must be a loopback address, got "${emulatorHost}".`);
  }
  if (!Number.isInteger(emulatorPort) || emulatorPort <= 0 || emulatorPort > 65535) {
    throw new Error(`emulators.hosting.port must be a valid TCP port, got "${emulatorPort}".`);
  }

  return {
    projectId: safeProjectId,
    hostingPublicRelative: hostingPublic,
    resolvedPublicDir,
    indexPath,
    emulatorHost,
    emulatorPort,
  };
}

/**
 * Fetches the local Hosting landing page and verifies HTTP 200, HTML type, marker, and script-free body.
 */
export async function assertHostingHttpResponse({
  url,
  marker = PROJECT_MARKER,
  fetchImpl = fetch,
}) {
  const response = await fetchImpl(url);
  if (response.status !== 200) {
    throw new Error(`Expected HTTP 200 from ${url}, received HTTP ${response.status}.`);
  }

  const contentType = response.headers.get('content-type') ?? '';
  if (!contentType.toLowerCase().includes('text/html')) {
    throw new Error(`Expected text/html Content-Type from ${url}, received "${contentType}".`);
  }

  const body = await response.text();
  assertScriptFreeProjectHtml(body, `HTTP response from ${url}`, marker);
  return body;
}

function parseCliOptions(argv) {
  let repoRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..', '..');
  let projectId = 'demo-dawr';

  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    if (arg === '--root' && argv[i + 1]) {
      repoRoot = resolve(argv[i + 1]);
      i += 1;
    } else if (arg === '--project' && argv[i + 1]) {
      projectId = argv[i + 1];
      i += 1;
    } else {
      throw new Error(`Unsupported argument "${arg}". Supported options: --root <dir> --project <demo-id>.`);
    }
  }

  return { repoRoot, projectId };
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  try {
    const options = parseCliOptions(process.argv.slice(2));
    const result = validateHostingConfig(options);
    console.log(
      `hosting-validate passed: target="${result.hostingPublicRelative}", emulator="http://${result.emulatorHost}:${result.emulatorPort}", project="${result.projectId}".`,
    );
  } catch (err) {
    console.error(`hosting-validate failed: ${err instanceof Error ? err.message : String(err)}`);
    process.exit(1);
  }
}
