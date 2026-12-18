import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = dirname(fileURLToPath(import.meta.url));
const repoRoot = resolve(__dirname, '..', '..');
const workflowPath = join(repoRoot, '.github', 'workflows', 'ci.yml');

test('ci.yml triggers pr-meta, secret-scan, and forbidden-files on develop/main without path filters', () => {
  const yaml = readFileSync(workflowPath, 'utf8');

  // Must not filter out documentation-only changes at workflow or job level.
  assert.equal(/\bpaths(-ignore)?\s*:/i.test(yaml), false, 'ci.yml must not define paths or paths-ignore filters');

  assert.match(yaml, /^on:\s*$/m);
  assert.match(yaml, /pull_request:\s*\n\s+branches:\s*\n\s+- develop\s*\n\s+- main/m);
  assert.match(yaml, /push:\s*\n\s+branches:\s*\n\s+- develop\s*\n\s+- main/m);
  assert.match(yaml, /^\s+workflow_dispatch:/m);

  // Named checks for ci-gate integration and minimal permissions.
  for (const jobId of ['pr-meta', 'secret-scan', 'forbidden-files']) {
    assert.match(yaml, new RegExp(`^  ${jobId}:$`, 'm'), `Missing job ${jobId}`);
  }
  assert.match(yaml, /^permissions:\s*\{\s*\}\s*$/m);
  assert.match(yaml, /fetch-depth:\s*0/);
  assert.equal(/macos-latest|windows-latest/.test(yaml), false, 'Must use ubuntu-latest runners only');
  assert.equal(/pull_request_target/.test(yaml), false, 'Must never use pull_request_target');
});
