import test from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = dirname(fileURLToPath(import.meta.url));
const repoRoot = resolve(__dirname, '..', '..');
const scriptPath = join(repoRoot, 'scripts', 'ci', 'check-pr-meta.mjs');

function runPrMeta(envOverrides) {
  try {
    const stdout = execFileSync('node', [scriptPath], {
      cwd: repoRoot,
      encoding: 'utf8',
      env: {
        ...process.env,
        GITHUB_EVENT_PATH: '',
        ...envOverrides,
      },
      stdio: ['ignore', 'pipe', 'pipe'],
    });
    return { status: 0, stdout, stderr: '' };
  } catch (err) {
    return {
      status: err.status ?? 1,
      stdout: err.stdout?.toString() ?? '',
      stderr: err.stderr?.toString() ?? '',
    };
  }
}

test('accepts valid Conventional Commit PR titles targeting develop', () => {
  const validTitles = [
    'feat(functions): enforce callNonce check in autoSkipGraceTimer',
    'fix(app): mirror queue status badge in Arabic RTL',
    'chore(release): prepare v0.1.0 pilot release',
    'chore(ci): add repository safeguards and PR checks',
    'docs: update workflow verification guide',
    'test(rules): verify empty-day dailyQueueStats read',
    'refactor(hosting): simplify static fallback markup',
    'build(backup): pin TypeScript strict compiler options',
    'perf(functions): batch historical ticket anonymization',
    'revert(app): restore previous queue card spacing',
  ];

  for (const title of validTitles) {
    assert.ok(title.length <= 72, `Test fixture exceeds 72 chars: ${title}`);
    const res = runPrMeta({
      PR_TITLE: title,
      PR_BASE_REF: 'develop',
      PR_HEAD_REF: 'chore/7-repository-safeguards',
      PR_HEAD_REPO: 'alisameh05/Dawr',
      PR_BASE_REPO: 'alisameh05/Dawr',
    });
    assert.equal(res.status, 0, `Expected pass for "${title}", got stderr: ${res.stderr}`);
  }
});

test('rejects malformed, uppercase, overlong, or unknown-type/scope PR titles', () => {
  const invalidTitles = [
    '',
    'Add repository safeguards',
    'feat(functions): Enforce callNonce check',
    'fix(app): mirror queue badge.',
    'unknown(ci): unsupported type',
    'feat(unknown): unsupported monorepo scope',
    'feat(ci) missing colon',
    'feat(ci):no space after colon',
    'chore(ci): ' + 'a'.repeat(65), // > 72 chars
    '  chore(ci): leading whitespace',
    'chore(ci): trailing whitespace  ',
  ];

  for (const title of invalidTitles) {
    const res = runPrMeta({
      PR_TITLE: title,
      PR_BASE_REF: 'develop',
      PR_HEAD_REF: 'feat/10-sample',
      PR_HEAD_REPO: 'alisameh05/Dawr',
      PR_BASE_REPO: 'alisameh05/Dawr',
    });
    assert.notEqual(res.status, 0, `Expected failure for invalid title: "${title}"`);
  }
});

test('permits only develop or hotfix/* from the intended repository when targeting main', () => {
  const validMainSources = [
    { headRef: 'develop', headRepo: 'alisameh05/Dawr' },
    { headRef: 'hotfix/42-fix-race', headRepo: 'alisameh05/Dawr' },
    { headRef: 'hotfix/42-RTL-fix', headRepo: 'alisameh05/Dawr' },
    { headRef: 'hotfix/auth/42', headRepo: 'alisameh05/Dawr' },
    { headRef: 'hotfix/revert-rules', headRepo: 'alisameh05/Dawr' },
  ];

  for (const src of validMainSources) {
    const res = runPrMeta({
      PR_TITLE: 'chore(release): promote staging to production',
      PR_BASE_REF: 'main',
      PR_HEAD_REF: src.headRef,
      PR_HEAD_REPO: src.headRepo,
      PR_BASE_REPO: 'alisameh05/Dawr',
    });
    assert.equal(
      res.status,
      0,
      `Expected main PR from ${src.headRepo}:${src.headRef} to pass, got: ${res.stderr}`,
    );
  }
});

test('rejects unrelated feature sources and external forks when targeting main', () => {
  const invalidMainSources = [
    { headRef: 'feat/7-repository-safeguards', headRepo: 'alisameh05/Dawr' },
    { headRef: 'fix/27-rtl-eta-clipping', headRepo: 'alisameh05/Dawr' },
    { headRef: 'chore/7-repository-safeguards', headRepo: 'alisameh05/Dawr' },
    { headRef: 'docs/readme', headRepo: 'alisameh05/Dawr' },
    { headRef: 'hotfix/', headRepo: 'alisameh05/Dawr' },
    { headRef: 'develop', headRepo: 'attacker/Dawr' },
    { headRef: 'hotfix/42-fix-race', headRepo: 'attacker/Dawr' },
    { headRef: 'develop', headRepo: '' },
  ];

  for (const src of invalidMainSources) {
    const res = runPrMeta({
      PR_TITLE: 'chore(release): attempt release',
      PR_BASE_REF: 'main',
      PR_HEAD_REF: src.headRef,
      PR_HEAD_REPO: src.headRepo,
      PR_BASE_REPO: 'alisameh05/Dawr',
    });
    assert.notEqual(
      res.status,
      0,
      `Expected main PR from "${src.headRepo}:${src.headRef}" to fail`,
    );
  }
});

test('reads pull_request payload from GITHUB_EVENT_PATH', () => {
  const dir = mkdtempSync(join(tmpdir(), 'dawr-pr-meta-event-'));
  try {
    const eventPath = join(dir, 'event.json');
    writeFileSync(
      eventPath,
      JSON.stringify({
        pull_request: {
          title: 'chore(ci): add repository safeguards',
          base: { ref: 'develop', repo: { full_name: 'alisameh05/Dawr' } },
          head: { ref: 'chore/7-repository-safeguards', repo: { full_name: 'alisameh05/Dawr' } },
        },
      }),
      'utf8',
    );
    const res = runPrMeta({
      GITHUB_EVENT_PATH: eventPath,
      GITHUB_REPOSITORY: 'alisameh05/Dawr',
    });
    assert.equal(res.status, 0, `Expected GITHUB_EVENT_PATH pass, got: ${res.stderr}`);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});
