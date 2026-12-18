import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = dirname(fileURLToPath(import.meta.url));
const repoRoot = resolve(__dirname, '..', '..');
const workflowPath = join(repoRoot, '.github', 'workflows', 'ci.yml');

function getJobBlock(yaml, jobId) {
  const start = yaml.search(new RegExp(`^  ${jobId}:$`, 'm'));
  assert.notEqual(start, -1, `Missing job "${jobId}" in ci.yml`);
  const rest = yaml.slice(start + 1);
  const nextJobOffset = rest.search(/^  [a-z0-9-]+:\s*$/m);
  return nextJobOffset === -1 ? yaml.slice(start) : yaml.slice(start, start + 1 + nextJobOffset);
}

test('ci.yml triggers pr-meta, secret-scan, and forbidden-files on develop/main without path filters', () => {
  const yaml = readFileSync(workflowPath, 'utf8');

  // Must not filter out documentation-only changes at workflow or job level.
  assert.equal(/\bpaths(-ignore)?\s*:/i.test(yaml), false, 'ci.yml must not define paths or paths-ignore filters');

  assert.match(yaml, /^on:\s*$/m);
  assert.match(yaml, /pull_request:\s*\n\s+branches:\s*\n\s+- develop\s*\n\s+- main/m);
  assert.match(yaml, /push:\s*\n\s+branches:\s*\n\s+- develop\s*\n\s+- main/m);
  assert.match(yaml, /^\s+workflow_dispatch:/m);
  assert.match(yaml, /group:\s*"\$\{\{\s*github\.workflow\s*\}\}-\$\{\{\s*github\.ref\s*\}\}"/);
  assert.match(yaml, /cancel-in-progress:\s*\$\{\{\s*github\.event_name == 'pull_request'\s*\}\}/);

  // Named checks for ci-gate integration and minimal permissions.
  for (const jobId of [
    'pr-meta',
    'secret-scan',
    'forbidden-files',
    'select-jobs',
    'app-ci',
    'functions-emulator-ci',
    'hosting-ci',
    'backup-cli-ci',
    'ci-gate',
  ]) {
    assert.match(yaml, new RegExp(`^  ${jobId}:$`, 'm'), `Missing job ${jobId}`);
  }
  assert.match(yaml, /^permissions:\s*\{\s*\}\s*$/m);
  assert.match(yaml, /fetch-depth:\s*0/);
  assert.equal(/macos-latest|windows-latest/.test(yaml), false, 'Must use ubuntu-latest runners only');
  assert.equal(/pull_request_target/.test(yaml), false, 'Must never use pull_request_target');
});

test('ci.yml preserves #7 safeguards with original triggers and zero duplicate safeguard jobs', () => {
  const yaml = readFileSync(workflowPath, 'utf8');

  const prMetaBlock = getJobBlock(yaml, 'pr-meta');
  assert.match(prMetaBlock, /if:\s*github\.event_name == 'pull_request'/);
  assert.match(prMetaBlock, /amannn\/action-semantic-pull-request@v6/);
  assert.match(prMetaBlock, /node scripts\/ci\/check-pr-meta\.mjs/);

  const secretScanBlock = getJobBlock(yaml, 'secret-scan');
  assert.equal(/^\s+if:/m.test(secretScanBlock), false, 'secret-scan must run on all workflow triggers');
  assert.match(secretScanBlock, /gitleaks\/gitleaks-action@v3/);
  assert.match(secretScanBlock, /fetch-depth:\s*0/);

  const forbiddenBlock = getJobBlock(yaml, 'forbidden-files');
  assert.equal(/^\s+if:/m.test(forbiddenBlock), false, 'forbidden-files must run on all workflow triggers');
  assert.match(forbiddenBlock, /node scripts\/ci\/check-forbidden-files\.mjs/);

  assert.equal((yaml.match(/gitleaks\/gitleaks-action/g) ?? []).length, 1);
  assert.equal((yaml.match(/check-forbidden-files\.mjs/g) ?? []).length, 1);
  assert.equal((yaml.match(/check-pr-meta\.mjs/g) ?? []).length, 1);
});

test('ci.yml configures lock-based caches and expected package commands', () => {
  const yaml = readFileSync(workflowPath, 'utf8');

  const appBlock = getJobBlock(yaml, 'app-ci');
  assert.match(appBlock, /subosito\/flutter-action@v2/);
  assert.match(appBlock, /flutter-version:\s*"3\.47\.5"/);
  assert.match(appBlock, /cache:\s*true/);
  assert.match(appBlock, /hashFiles\('app\/pubspec\.lock'\)/);
  assert.match(appBlock, /gradle\/actions\/setup-gradle@v4/);
  assert.match(appBlock, /java-version:\s*"21"/);
  assert.match(appBlock, /flutter pub get --enforce-lockfile/);
  assert.match(appBlock, /dart format --output=none --set-exit-if-changed \./);
  assert.match(appBlock, /dart analyze --fatal-infos/);
  assert.match(appBlock, /flutter test/);
  assert.match(appBlock, /flutter build apk --debug/);

  const functionsBlock = getJobBlock(yaml, 'functions-emulator-ci');
  assert.match(functionsBlock, /node-version:\s*"22"/);
  assert.match(functionsBlock, /cache:\s*"npm"/);
  assert.match(functionsBlock, /cache-dependency-path:\s*"functions\/package-lock\.json"/);
  assert.match(functionsBlock, /java-version:\s*"21"/);
  assert.match(functionsBlock, /npm ci/);
  assert.match(functionsBlock, /npm run lint/);
  assert.match(functionsBlock, /npm run build/);
  assert.match(functionsBlock, /npm run typecheck/);
  assert.match(functionsBlock, /npm run test:unit/);
  assert.match(functionsBlock, /npm run test:emulator/);

  const hostingBlock = getJobBlock(yaml, 'hosting-ci');
  assert.match(hostingBlock, /cache:\s*"npm"/);
  assert.match(hostingBlock, /cache-dependency-path:\s*"hosting\/package-lock\.json"/);
  assert.match(hostingBlock, /npm ci/);
  assert.match(hostingBlock, /npm run validate/);
  assert.match(hostingBlock, /npm run test:unit/);
  assert.match(hostingBlock, /npm run test:emulator/);

  const backupBlock = getJobBlock(yaml, 'backup-cli-ci');
  assert.match(backupBlock, /node-version:\s*"22"/);
  assert.match(backupBlock, /cache:\s*"npm"/);
  assert.match(backupBlock, /cache-dependency-path:\s*"scripts\/backup\/package-lock\.json"/);
  assert.match(backupBlock, /java-version:\s*"21"/);
  assert.match(backupBlock, /npm ci/);
  assert.match(backupBlock, /npm run lint/);
  assert.match(backupBlock, /npm run build/);
  assert.match(backupBlock, /npm run typecheck/);
  assert.match(backupBlock, /npm run test:unit/);
  assert.match(backupBlock, /npm run test:emulator/);
});

test('ci-gate always evaluates on PRs and depends on selector, safeguards, and all package jobs', () => {
  const yaml = readFileSync(workflowPath, 'utf8');
  const gateBlock = getJobBlock(yaml, 'ci-gate');

  assert.match(gateBlock, /if:\s*\$\{\{\s*always\(\) && github\.event_name == 'pull_request'\s*\}\}/);
  for (const dep of [
    'select-jobs',
    'pr-meta',
    'secret-scan',
    'forbidden-files',
    'app-ci',
    'functions-emulator-ci',
    'hosting-ci',
    'backup-cli-ci',
  ]) {
    assert.match(gateBlock, new RegExp(`- ${dep}\\b`), `ci-gate must depend on ${dep}`);
  }
  assert.match(gateBlock, /node --test tests\/ci\/ci-gate\.test\.mjs/);
  assert.match(gateBlock, /node scripts\/ci\/evaluate-ci-gate\.mjs/);
});
