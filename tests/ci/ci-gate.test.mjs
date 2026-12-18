import test from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { evaluateCiGate } from '../../scripts/ci/evaluate-ci-gate.mjs';

const __dirname = dirname(fileURLToPath(import.meta.url));
const repoRoot = resolve(__dirname, '..', '..');
const scriptPath = join(repoRoot, 'scripts', 'ci', 'evaluate-ci-gate.mjs');

function makePassingGateInput(overrides = {}) {
  return {
    selectJobsResult: 'success',
    bypassFilters: 'false',
    selectionReason: 'develop_pr_path_filter',
    selected: {
      runApp: 'false',
      runFunctions: 'false',
      runHosting: 'false',
      runBackup: 'false',
      ...(overrides.selected ?? {}),
    },
    results: {
      prMeta: 'success',
      secretScan: 'success',
      forbiddenFiles: 'success',
      appCi: 'skipped',
      functionsCi: 'skipped',
      hostingCi: 'skipped',
      backupCi: 'skipped',
      ...(overrides.results ?? {}),
    },
  };
}

function runGateCli(envOverrides) {
  try {
    const stdout = execFileSync('node', [scriptPath], {
      cwd: repoRoot,
      encoding: 'utf8',
      env: {
        ...process.env,
        SELECT_JOBS_RESULT: 'success',
        BYPASS_FILTERS: 'false',
        SELECTION_REASON: 'develop_pr_path_filter',
        RUN_APP: 'false',
        RUN_FUNCTIONS: 'false',
        RUN_HOSTING: 'false',
        RUN_BACKUP: 'false',
        RESULT_PR_META: 'success',
        RESULT_SECRET_SCAN: 'success',
        RESULT_FORBIDDEN_FILES: 'success',
        RESULT_APP_CI: 'skipped',
        RESULT_FUNCTIONS_CI: 'skipped',
        RESULT_HOSTING_CI: 'skipped',
        RESULT_BACKUP_CI: 'skipped',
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

test('passes on permitted skips when safeguards succeed and selected jobs succeed', () => {
  const docsOnlyGate = evaluateCiGate(makePassingGateInput());
  assert.equal(docsOnlyGate.ok, true, `Expected docs-only gate pass: ${docsOnlyGate.errors.join('; ')}`);

  const appOnlyGate = evaluateCiGate(
    makePassingGateInput({
      selected: { runApp: 'true' },
      results: { appCi: 'success' },
    }),
  );
  assert.equal(appOnlyGate.ok, true, `Expected app-only gate pass: ${appOnlyGate.errors.join('; ')}`);

  const fullGate = evaluateCiGate({
    selectJobsResult: 'success',
    bypassFilters: 'true',
    selectionReason: 'main_pr',
    selected: {
      runApp: 'true',
      runFunctions: 'true',
      runHosting: 'true',
      runBackup: 'true',
    },
    results: {
      prMeta: 'success',
      secretScan: 'success',
      forbiddenFiles: 'success',
      appCi: 'success',
      functionsCi: 'success',
      hostingCi: 'success',
      backupCi: 'success',
    },
  });
  assert.equal(fullGate.ok, true, `Expected full gate pass: ${fullGate.errors.join('; ')}`);
});

test('fails on failed analyzer or any failed selected package check', () => {
  const failedApp = evaluateCiGate(
    makePassingGateInput({
      selected: { runApp: 'true' },
      results: { appCi: 'failure' },
    }),
  );
  assert.equal(failedApp.ok, false);
  assert.ok(failedApp.errors.some((e) => e.includes('app-ci')));

  for (const [key, jobId] of [
    ['functionsCi', 'functions-emulator-ci'],
    ['hostingCi', 'hosting-ci'],
    ['backupCi', 'backup-cli-ci'],
  ]) {
    const selectedKey =
      key === 'functionsCi' ? 'runFunctions' : key === 'hostingCi' ? 'runHosting' : 'runBackup';
    const res = evaluateCiGate(
      makePassingGateInput({
        selected: { [selectedKey]: 'true' },
        results: { [key]: 'failure' },
      }),
    );
    assert.equal(res.ok, false);
    assert.ok(res.errors.some((e) => e.includes(jobId)));
  }
});

test('fails on rejected metadata or failing repository safeguard', () => {
  for (const [key, jobId] of [
    ['prMeta', 'pr-meta'],
    ['secretScan', 'secret-scan'],
    ['forbiddenFiles', 'forbidden-files'],
  ]) {
    const failed = evaluateCiGate(
      makePassingGateInput({
        results: { [key]: 'failure' },
      }),
    );
    assert.equal(failed.ok, false);
    assert.ok(failed.errors.some((e) => e.includes(jobId)));

    const skipped = evaluateCiGate(
      makePassingGateInput({
        results: { [key]: 'skipped' },
      }),
    );
    assert.equal(skipped.ok, false, `Mandatory safeguard ${jobId} must not pass if skipped`);

    const missing = evaluateCiGate(
      makePassingGateInput({
        results: { [key]: '' },
      }),
    );
    assert.equal(missing.ok, false, `Mandatory safeguard ${jobId} must not pass if missing`);
  }
});

test('fails closed on cancelled jobs, failed selector, unexpected skips, or bypass inconsistency', () => {
  // Cancelled selector
  const cancelledSelector = evaluateCiGate({
    ...makePassingGateInput(),
    selectJobsResult: 'cancelled',
  });
  assert.equal(cancelledSelector.ok, false);

  // Failed selector
  const failedSelector = evaluateCiGate({
    ...makePassingGateInput(),
    selectJobsResult: 'failure',
    selected: { runApp: '', runFunctions: '', runHosting: '', runBackup: '' },
  });
  assert.equal(failedSelector.ok, false);

  // Cancelled mandatory safeguard
  const cancelledSafeguard = evaluateCiGate(
    makePassingGateInput({
      results: { secretScan: 'cancelled' },
    }),
  );
  assert.equal(cancelledSafeguard.ok, false);

  // Cancelled selected package job
  const cancelledApp = evaluateCiGate(
    makePassingGateInput({
      selected: { runApp: 'true' },
      results: { appCi: 'cancelled' },
    }),
  );
  assert.equal(cancelledApp.ok, false);

  // Cancelled even on an unselected job must never pass
  const cancelledUnselected = evaluateCiGate(
    makePassingGateInput({
      results: { hostingCi: 'cancelled' },
    }),
  );
  assert.equal(cancelledUnselected.ok, false);

  // Unexpected skip of a required package job
  const unexpectedSkip = evaluateCiGate(
    makePassingGateInput({
      selected: { runFunctions: 'true' },
      results: { functionsCi: 'skipped' },
    }),
  );
  assert.equal(unexpectedSkip.ok, false);

  // Bypass enabled while a package job was not selected
  const bypassMismatch = evaluateCiGate({
    ...makePassingGateInput({
      selected: { runApp: 'true', runFunctions: 'true', runHosting: 'true', runBackup: 'false' },
      results: { appCi: 'success', functionsCi: 'success', hostingCi: 'success', backupCi: 'skipped' },
    }),
    bypassFilters: 'true',
  });
  assert.equal(bypassMismatch.ok, false);
});

test('CLI exits 0 on valid gate inputs and non-zero on failure or cancellation', () => {
  const pass = runGateCli({
    RUN_HOSTING: 'true',
    RESULT_HOSTING_CI: 'success',
  });
  assert.equal(pass.status, 0, `Expected CLI pass, got stderr: ${pass.stderr}`);

  const failCancelled = runGateCli({
    RUN_APP: 'true',
    RESULT_APP_CI: 'cancelled',
  });
  assert.notEqual(failCancelled.status, 0);
  assert.match(failCancelled.stderr, /cancelled/i);

  const failRejectedMeta = runGateCli({
    RESULT_PR_META: 'failure',
  });
  assert.notEqual(failRejectedMeta.status, 0);
  assert.match(failRejectedMeta.stderr, /pr-meta/);
});
