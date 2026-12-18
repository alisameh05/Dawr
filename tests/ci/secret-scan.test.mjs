import test from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

function resolveGitleaksBin() {
  const candidate = process.env.GITLEAKS_BIN || 'gitleaks';
  try {
    execFileSync(candidate, ['version'], { stdio: 'ignore' });
    return candidate;
  } catch {
    return null;
  }
}

function runGit(cwd, args) {
  return execFileSync('git', args, { cwd, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] });
}

function runGitleaksDetect(bin, cwd) {
  try {
    const stdout = execFileSync(
      bin,
      ['detect', '--source', '.', '--redact', '--no-banner', '--exit-code', '2'],
      { cwd, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] },
    );
    return { status: 0, stdout, stderr: '' };
  } catch (err) {
    return {
      status: err.status ?? 1,
      stdout: err.stdout?.toString() ?? '',
      stderr: err.stderr?.toString() ?? '',
    };
  }
}

function buildSyntheticTestMaterial() {
  // Construct synthetic test material at runtime so no literal token pattern lives in source.
  const awsPrefix = ['A', 'K', 'I', 'A'].join('');
  const awsBody = ['Z9X8', 'C7V6', 'B5N4', 'M3L2'].join('');
  const pemBegin = ['-----BEGIN ', 'RSA PRIVATE KEY-----'].join('');
  const pemEnd = ['-----END ', 'RSA PRIVATE KEY-----'].join('');
  const pemBody = 'MIIEowIBAAKCAQEA' + '7kLm9pQr2sTv4wXy'.repeat(3);
  return [
    `SYNTHETIC_KEY=${awsPrefix}${awsBody}`,
    `${pemBegin}`,
    `${pemBody}`,
    `${pemEnd}`,
    '',
  ].join('\n');
}

const gitleaksBin = resolveGitleaksBin();
const requireGitleaks = process.env.REQUIRE_GITLEAKS === '1';

test(
  'Gitleaks detects synthetic secret material in an isolated fixture and passes after removal',
  { skip: !gitleaksBin && !requireGitleaks ? 'gitleaks binary not on PATH' : false },
  () => {
    assert.ok(gitleaksBin, 'REQUIRE_GITLEAKS=1 was set, but gitleaks binary was not found.');

    const dir = mkdtempSync(join(tmpdir(), 'dawr-gitleaks-fixture-'));
    try {
      runGit(dir, ['init', '-q']);
      runGit(dir, ['config', 'user.name', 'Dawr Test']);
      runGit(dir, ['config', 'user.email', 'test@dawr.example']);

      // 1. Clean baseline commit passes.
      writeFileSync(join(dir, 'README.md'), '# Clean fixture\n', 'utf8');
      runGit(dir, ['add', 'README.md']);
      runGit(dir, ['commit', '-q', '-m', 'chore: initial clean fixture']);

      const cleanBefore = runGitleaksDetect(gitleaksBin, dir);
      assert.equal(
        cleanBefore.status,
        0,
        `Expected clean fixture to pass, got status=${cleanBefore.status}: ${cleanBefore.stderr}`,
      );

      // 2. Commit with synthetic secret material fails detection (exit code 2).
      writeFileSync(join(dir, 'synthetic.env'), buildSyntheticTestMaterial(), 'utf8');
      runGit(dir, ['add', 'synthetic.env']);
      runGit(dir, ['commit', '-q', '-m', 'test: add synthetic material']);

      const detected = runGitleaksDetect(gitleaksBin, dir);
      assert.equal(
        detected.status,
        2,
        `Expected Gitleaks to detect synthetic material (exit code 2), got ${detected.status}\n${detected.stdout}\n${detected.stderr}`,
      );

      // 3. Remove offending commit from fixture history and verify clean scan.
      runGit(dir, ['reset', '--hard', 'HEAD~1']);
      const cleanAfter = runGitleaksDetect(gitleaksBin, dir);
      assert.equal(
        cleanAfter.status,
        0,
        `Expected clean result after removing synthetic commit, got status=${cleanAfter.status}: ${cleanAfter.stderr}`,
      );
    } finally {
      rmSync(dir, { recursive: true, force: true });
    }
  },
);
