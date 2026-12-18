import { execFileSync } from 'node:child_process';
import { basename } from 'node:path';
import { fileURLToPath } from 'node:url';

const FORBIDDEN_RULES = [
  {
    id: 'env-file',
    reason: 'Environment file (only .env.example may be tracked)',
    test: (_filePath, name) => /^\.env/i.test(name) && name !== '.env.example',
  },
  {
    id: 'local-secret',
    reason: 'Local secret file (.secret.local)',
    test: (_filePath, name) => name === '.secret.local',
  },
  {
    id: 'signing-material',
    reason: 'Keystore, JKS, or private key material',
    test: (filePath) => /\.(jks|keystore|key|p12|pfx)$/i.test(filePath),
  },
  {
    id: 'key-properties',
    reason: 'Android key.properties or local.properties',
    test: (_filePath, name) => name === 'key.properties' || name === 'local.properties',
  },
  {
    id: 'service-account-json',
    reason: 'Service account, Firebase Admin SDK, or ADC JSON credentials',
    test: (_filePath, name) =>
      /service[-_]?account.*\.json$/i.test(name) ||
      /firebase-adminsdk.*\.json$/i.test(name) ||
      name === 'application_default_credentials.json',
  },
  {
    id: 'build-symbols',
    reason: 'Debug symbols or compiled Android package binary',
    test: (filePath) =>
      /(^|\/)build\/symbols(\/|$)/i.test(filePath) ||
      /\.(symbols|apk|aab|map\.json)$/i.test(filePath),
  },
  {
    id: 'backup-artifact',
    reason: 'Backup directory, plaintext backup JSON, or encrypted snapshot',
    test: (filePath, name) =>
      /(^|\/)backups\//i.test(filePath) ||
      /^backup\//i.test(filePath) ||
      /\.(bak|backup)\.enc$/i.test(filePath) ||
      /^backup(\..*)?\.json/i.test(name) ||
      /^backup-.*\.json/i.test(name) ||
      /^firestore-backup-.*\.json/i.test(name) ||
      /.*-backup(-.*)?\.json/i.test(name) ||
      /.*\.backup\.json/i.test(name),
  },
  {
    id: 'firebase-cache',
    reason: 'Local Firebase cache, emulator export, or debug log',
    test: (filePath, name) =>
      /(^|\/)\.firebase(\/|$)/i.test(filePath) ||
      /(^|\/)\.emulators(\/|$)/i.test(filePath) ||
      /(^|\/)firebase-export-[^/]*(\/|$)/i.test(filePath) ||
      /(^|\/)emulator-data(\/|$)/i.test(filePath) ||
      /-debug(\.[^/]*)?\.log/i.test(name),
  },
  {
    id: 'generated-build-output',
    reason: 'Generated package build output, dependency cache, or test report',
    test: (filePath, name) =>
      /(^|\/)node_modules(\/|$)/i.test(filePath) ||
      /(^|\/)\.dart_tool(\/|$)/i.test(filePath) ||
      /(^|\/)\.packages$/i.test(filePath) ||
      /(^|\/)\.pub(-cache)?(\/|$)/i.test(filePath) ||
      /^\.flutter-plugins(-dependencies)?$/i.test(name) ||
      /(^|\/)\.gradle(\/|$)/i.test(filePath) ||
      /(^|\/)\.cxx(\/|$)/i.test(filePath) ||
      /(^|\/)\.externalNativeBuild(\/|$)/i.test(filePath) ||
      /(^|\/)build(\/|$)/i.test(filePath) ||
      /^app\/android\/app\/(debug|profile|release)(\/|$)/i.test(filePath) ||
      name === 'GeneratedPluginRegistrant.java' ||
      /^functions\/lib(\/|$)/i.test(filePath) ||
      /^scripts\/backup\/lib(\/|$)/i.test(filePath) ||
      /(^|\/)dist(\/|$)/i.test(filePath) ||
      /(^|\/)(coverage|\.nyc_output|test-results)(\/|$)/i.test(filePath) ||
      /\.tsbuildinfo$/i.test(name) ||
      name === '.eslintcache',
  },
];

/**
 * Normalizes a Git-tracked path and checks it against the forbidden-file rules.
 * Only inspects path strings and never reads file contents.
 */
export function findForbiddenFiles(trackedPaths) {
  const violations = [];
  for (const rawPath of trackedPaths) {
    const normalized = rawPath.replace(/\\/g, '/');
    if (!normalized) continue;
    const name = basename(normalized);
    for (const rule of FORBIDDEN_RULES) {
      if (rule.test(normalized, name)) {
        violations.push({ path: normalized, rule: rule.id, reason: rule.reason });
        break;
      }
    }
  }
  return violations;
}

/**
 * Lists Git-tracked paths in `repoDir` (independently of .gitignore) and validates them.
 */
export function checkRepositoryForbiddenFiles(repoDir) {
  const output = execFileSync('git', ['ls-files', '-z'], {
    cwd: repoDir,
    encoding: 'utf8',
    maxBuffer: 32 * 1024 * 1024,
  });
  const trackedPaths = output.split('\0').filter(Boolean);
  const violations = findForbiddenFiles(trackedPaths);
  return { checkedCount: trackedPaths.length, violations };
}

function parseRepoArg(argv) {
  const idx = argv.indexOf('--repo');
  if (idx !== -1 && argv[idx + 1]) {
    return argv[idx + 1];
  }
  return process.cwd();
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const repoDir = parseRepoArg(process.argv.slice(2));
  const { checkedCount, violations } = checkRepositoryForbiddenFiles(repoDir);
  if (violations.length > 0) {
    console.error(`forbidden-files failed: ${violations.length} disallowed tracked path(s) found:`);
    for (const v of violations) {
      console.error(`  - ${v.path} [${v.rule}: ${v.reason}]`);
    }
    process.exit(1);
  }
  console.log(`forbidden-files passed: ${checkedCount} tracked file(s) checked, 0 violations.`);
}
