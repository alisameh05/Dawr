import test from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, mkdirSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { getChangedFilesFromGit, selectJobs } from '../../scripts/ci/select-ci-jobs.mjs';

const __dirname = dirname(fileURLToPath(import.meta.url));
const repoRoot = resolve(__dirname, '..', '..');
const scriptPath = join(repoRoot, 'scripts', 'ci', 'select-ci-jobs.mjs');

function runGit(cwd, args) {
  return execFileSync('git', args, {
    cwd,
    encoding: 'utf8',
    stdio: ['ignore', 'pipe', 'pipe'],
  }).trim();
}

test('develop PR selects single package job for app-only, backend-only, Firestore-only, hosting-only, and backup-only changes', () => {
  const cases = [
    {
      name: 'app-only',
      files: ['app/lib/main.dart', 'app/test/app_smoke_test.dart'],
      expected: { runApp: true, runFunctions: false, runHosting: false, runBackup: false },
    },
    {
      name: 'backend-only',
      files: ['functions/src/commands/health.ts'],
      expected: { runApp: false, runFunctions: true, runHosting: false, runBackup: false },
    },
    {
      name: 'firestore-only',
      files: ['firebase/firestore.rules', 'firebase/firestore.indexes.json'],
      expected: { runApp: false, runFunctions: true, runHosting: false, runBackup: false },
    },
    {
      name: 'hosting-only',
      files: ['hosting/public/index.html', 'hosting/src/validate-hosting.mjs'],
      expected: { runApp: false, runFunctions: false, runHosting: true, runBackup: false },
    },
    {
      name: 'backup-only',
      files: ['scripts/backup/src/cli.ts'],
      expected: { runApp: false, runFunctions: false, runHosting: false, runBackup: true },
    },
  ];

  for (const tc of cases) {
    const decision = selectJobs({
      eventName: 'pull_request',
      baseRef: 'develop',
      headRef: 'feat/12-sample',
      changedFiles: tc.files,
    });
    assert.equal(decision.bypassFilters, false, tc.name);
    assert.equal(decision.reason, 'develop_pr_path_filter', tc.name);
    assert.equal(decision.runApp, tc.expected.runApp, `${tc.name}: runApp`);
    assert.equal(decision.runFunctions, tc.expected.runFunctions, `${tc.name}: runFunctions`);
    assert.equal(decision.runHosting, tc.expected.runHosting, `${tc.name}: runHosting`);
    assert.equal(decision.runBackup, tc.expected.runBackup, `${tc.name}: runBackup`);
  }
});

test('develop PR selects backend and hosting for shared Firebase config, all four for workflows, and union for multi-package changes', () => {
  for (const sharedFile of ['firebase.json', '.firebaserc']) {
    const shared = selectJobs({
      eventName: 'pull_request',
      baseRef: 'develop',
      headRef: 'chore/14-firebase-config',
      changedFiles: [sharedFile],
    });
    assert.deepEqual(
      {
        runApp: shared.runApp,
        runFunctions: shared.runFunctions,
        runHosting: shared.runHosting,
        runBackup: shared.runBackup,
      },
      { runApp: false, runFunctions: true, runHosting: true, runBackup: false },
      `Shared Firebase file ${sharedFile} should select functions and hosting`,
    );
  }

  for (const ciFile of ['.github/workflows/ci.yml', 'scripts/ci/select-ci-jobs.mjs']) {
    const workflowEdit = selectJobs({
      eventName: 'pull_request',
      baseRef: 'develop',
      headRef: 'chore/8-ci-gate',
      changedFiles: [ciFile],
    });
    assert.deepEqual(
      {
        runApp: workflowEdit.runApp,
        runFunctions: workflowEdit.runFunctions,
        runHosting: workflowEdit.runHosting,
        runBackup: workflowEdit.runBackup,
      },
      { runApp: true, runFunctions: true, runHosting: true, runBackup: true },
      `Workflow/CI file ${ciFile} should select all four package jobs`,
    );
  }

  const multi = selectJobs({
    eventName: 'pull_request',
    baseRef: 'develop',
    headRef: 'feat/20-app-and-backup',
    changedFiles: ['app/lib/app.dart', 'scripts/backup/src/parser.ts', 'docs/PRD.md'],
  });
  assert.deepEqual(
    {
      runApp: multi.runApp,
      runFunctions: multi.runFunctions,
      runHosting: multi.runHosting,
      runBackup: multi.runBackup,
    },
    { runApp: true, runFunctions: false, runHosting: false, runBackup: true },
  );

  const nodeVersion = selectJobs({
    eventName: 'pull_request',
    baseRef: 'develop',
    headRef: 'chore/22-node-lts',
    changedFiles: ['.nvmrc'],
  });
  assert.deepEqual(
    {
      runApp: nodeVersion.runApp,
      runFunctions: nodeVersion.runFunctions,
      runHosting: nodeVersion.runHosting,
      runBackup: nodeVersion.runBackup,
    },
    { runApp: false, runFunctions: true, runHosting: true, runBackup: true },
  );
});

test('develop PR with documentation-only changes skips all four package jobs while keeping safeguards/gate active', () => {
  const docsOnly = selectJobs({
    eventName: 'pull_request',
    baseRef: 'develop',
    headRef: 'docs/update-ci-guide',
    changedFiles: ['docs/CI_SAFEGUARDS.md', 'AGENTS.md', 'README.md'],
  });
  assert.equal(docsOnly.bypassFilters, false);
  assert.equal(docsOnly.runApp, false);
  assert.equal(docsOnly.runFunctions, false);
  assert.equal(docsOnly.runHosting, false);
  assert.equal(docsOnly.runBackup, false);
});

test('bypasses filters and selects full matrix for main PRs, hotfix PRs, main pushes, and workflow_dispatch', () => {
  const fullMatrixTriggers = [
    {
      label: 'release PR to main',
      input: {
        eventName: 'pull_request',
        baseRef: 'main',
        headRef: 'develop',
        changedFiles: ['docs/README.md'],
      },
      expectedReason: 'main_pr',
    },
    {
      label: 'hotfix PR to main',
      input: {
        eventName: 'pull_request',
        baseRef: 'main',
        headRef: 'hotfix/99-urgent-fix',
        changedFiles: ['docs/README.md'],
      },
      expectedReason: 'main_pr',
    },
    {
      label: 'hotfix back-merge PR to develop',
      input: {
        eventName: 'pull_request',
        baseRef: 'develop',
        headRef: 'hotfix/99-urgent-fix',
        changedFiles: ['docs/README.md'],
      },
      expectedReason: 'hotfix_pr',
    },
    {
      label: 'push to main',
      input: {
        eventName: 'push',
        ref: 'refs/heads/main',
        changedFiles: [],
      },
      expectedReason: 'main_push',
    },
    {
      label: 'manual workflow_dispatch',
      input: {
        eventName: 'workflow_dispatch',
        ref: 'refs/heads/develop',
        changedFiles: [],
      },
      expectedReason: 'workflow_dispatch',
    },
  ];

  for (const tc of fullMatrixTriggers) {
    const decision = selectJobs(tc.input);
    assert.equal(decision.bypassFilters, true, tc.label);
    assert.equal(decision.reason, tc.expectedReason, tc.label);
    assert.equal(decision.runApp, true, `${tc.label}: runApp`);
    assert.equal(decision.runFunctions, true, `${tc.label}: runFunctions`);
    assert.equal(decision.runHosting, true, `${tc.label}: runHosting`);
    assert.equal(decision.runBackup, true, `${tc.label}: runBackup`);
  }
});

test('push to develop selects safeguards only without running package matrix', () => {
  const decision = selectJobs({
    eventName: 'push',
    ref: 'refs/heads/develop',
    changedFiles: ['app/lib/main.dart'],
  });
  assert.equal(decision.bypassFilters, false);
  assert.equal(decision.reason, 'develop_push_safeguards_only');
  assert.equal(decision.runApp, false);
  assert.equal(decision.runFunctions, false);
  assert.equal(decision.runHosting, false);
  assert.equal(decision.runBackup, false);
});

test('fails closed on unknown event or unknown PR target branch', () => {
  assert.throws(
    () =>
      selectJobs({
        eventName: 'pull_request',
        baseRef: 'feature/other',
        headRef: 'feat/1-test',
        changedFiles: ['app/lib/main.dart'],
      }),
    /target branch/i,
  );
  assert.throws(
    () =>
      selectJobs({
        eventName: 'schedule',
        ref: 'refs/heads/develop',
        changedFiles: [],
      }),
    /unsupported event/i,
  );
});

test('getChangedFilesFromGit detects changed and renamed-out files in a disposable git repository', () => {
  const dir = mkdtempSync(join(tmpdir(), 'dawr-select-git-'));
  try {
    runGit(dir, ['init', '-q']);
    runGit(dir, ['config', 'user.name', 'Dawr Test']);
    runGit(dir, ['config', 'user.email', 'test@dawr.example']);

    mkdirSync(join(dir, 'app', 'lib'), { recursive: true });
    mkdirSync(join(dir, 'docs'), { recursive: true });
    writeFileSync(join(dir, 'app', 'lib', 'main.dart'), 'void main() {}\n', 'utf8');
    runGit(dir, ['add', '.']);
    runGit(dir, ['commit', '-q', '-m', 'chore: base']);
    const baseSha = runGit(dir, ['rev-parse', 'HEAD']);

    // Rename a file from app/ to docs/ and include a non-ASCII Arabic path so core.quotePath=false and --no-renames are verified.
    runGit(dir, ['mv', 'app/lib/main.dart', 'docs/moved.dart']);
    writeFileSync(join(dir, 'app', 'lib', 'دور.dart'), 'const String label = "دور";\n', 'utf8');
    writeFileSync(join(dir, 'docs', 'notes.md'), '# Notes\n', 'utf8');
    runGit(dir, ['add', '.']);
    runGit(dir, ['commit', '-q', '-m', 'docs: move file and add bilingual asset']);
    const headSha = runGit(dir, ['rev-parse', 'HEAD']);

    const changed = getChangedFilesFromGit({ repoDir: dir, baseSha, headSha });
    assert.ok(changed.includes('app/lib/main.dart'));
    assert.ok(changed.includes('app/lib/دور.dart'));
    assert.ok(changed.includes('docs/moved.dart'));
    assert.ok(changed.includes('docs/notes.md'));
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

test('CLI outputs selection flags for local reproduction via env overrides', () => {
  const stdout = execFileSync('node', [scriptPath], {
    cwd: repoRoot,
    encoding: 'utf8',
    env: {
      ...process.env,
      GITHUB_EVENT_PATH: '',
      GITHUB_OUTPUT: '',
      CI_EVENT_NAME: 'pull_request',
      CI_BASE_REF: 'develop',
      CI_HEAD_REF: 'feat/42-ui',
      CI_CHANGED_FILES: 'firebase.json,app/lib/app.dart',
    },
  });
  const parsed = JSON.parse(stdout);
  assert.equal(parsed.bypassFilters, false);
  assert.equal(parsed.runApp, true);
  assert.equal(parsed.runFunctions, true);
  assert.equal(parsed.runHosting, true);
  assert.equal(parsed.runBackup, false);
});
