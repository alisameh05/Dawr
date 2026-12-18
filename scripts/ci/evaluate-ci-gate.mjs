import { resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

export const MANDATORY_SAFEGUARDS = [
  { id: 'pr-meta', key: 'prMeta' },
  { id: 'secret-scan', key: 'secretScan' },
  { id: 'forbidden-files', key: 'forbiddenFiles' },
];

export const PACKAGE_JOBS = [
  { id: 'app-ci', selectedKey: 'runApp', resultKey: 'appCi' },
  { id: 'functions-emulator-ci', selectedKey: 'runFunctions', resultKey: 'functionsCi' },
  { id: 'hosting-ci', selectedKey: 'runHosting', resultKey: 'hostingCi' },
  { id: 'backup-cli-ci', selectedKey: 'runBackup', resultKey: 'backupCi' },
];

function parseBoolFlag(value) {
  if (value === true || value === 'true') return true;
  if (value === false || value === 'false') return false;
  return null;
}

/**
 * Evaluates the fail-closed PR ci-gate decision from selector outputs and upstream job results.
 */
export function evaluateCiGate({
  selectJobsResult,
  bypassFilters,
  selectionReason = '',
  selected = {},
  results = {},
}) {
  const errors = [];

  if (selectJobsResult === 'cancelled') {
    errors.push('select-jobs was cancelled; a cancelled run cannot pass ci-gate.');
  } else if (selectJobsResult !== 'success') {
    errors.push(`select-jobs must succeed (got "${selectJobsResult || '<missing>'}").`);
  }

  const bypass = parseBoolFlag(bypassFilters);
  if (bypass === null) {
    errors.push(`Missing or invalid bypass_filters decision from select-jobs (got "${String(bypassFilters ?? '')}").`);
  }

  const safeguardStatuses = {};
  for (const job of MANDATORY_SAFEGUARDS) {
    const result = results?.[job.key] ?? '';
    safeguardStatuses[job.id] = result || '<missing>';
    if (result === 'cancelled') {
      errors.push(`${job.id} was cancelled; a cancelled run cannot pass ci-gate.`);
    } else if (result !== 'success') {
      errors.push(`${job.id} is mandatory and must succeed (got "${result || '<missing>'}").`);
    }
  }

  const packageStatuses = {};
  for (const pkg of PACKAGE_JOBS) {
    const rawSelected = selected?.[pkg.selectedKey];
    const isSelected = parseBoolFlag(rawSelected);
    const result = results?.[pkg.resultKey] ?? '';
    packageStatuses[pkg.id] = {
      selected: isSelected,
      result: result || '<missing>',
    };

    if (result === 'cancelled') {
      errors.push(`${pkg.id} was cancelled; a cancelled run cannot pass ci-gate.`);
    }

    if (isSelected === null) {
      errors.push(`Missing or invalid selection flag ${pkg.selectedKey} for ${pkg.id}.`);
      continue;
    }

    if (bypass === true && !isSelected) {
      errors.push(`bypass_filters is true (${selectionReason || 'bypass'}) so ${pkg.id} must be selected.`);
    }

    if (isSelected) {
      if (result !== 'success') {
        errors.push(`${pkg.id} was required by path selection and must succeed (got "${result || '<missing>'}").`);
      }
    } else if (result !== 'skipped') {
      errors.push(`${pkg.id} was not selected and must report "skipped" (got "${result || '<missing>'}").`);
    }
  }

  return {
    ok: errors.length === 0,
    errors,
    summary: {
      selectJobsResult: selectJobsResult || '<missing>',
      bypassFilters: bypass,
      selectionReason,
      safeguards: safeguardStatuses,
      packages: packageStatuses,
    },
  };
}

function readGateInputFromEnv(env = process.env) {
  return {
    selectJobsResult: env.SELECT_JOBS_RESULT ?? '',
    bypassFilters: env.BYPASS_FILTERS ?? '',
    selectionReason: env.SELECTION_REASON ?? '',
    selected: {
      runApp: env.RUN_APP ?? '',
      runFunctions: env.RUN_FUNCTIONS ?? '',
      runHosting: env.RUN_HOSTING ?? '',
      runBackup: env.RUN_BACKUP ?? '',
    },
    results: {
      prMeta: env.RESULT_PR_META ?? '',
      secretScan: env.RESULT_SECRET_SCAN ?? '',
      forbiddenFiles: env.RESULT_FORBIDDEN_FILES ?? '',
      appCi: env.RESULT_APP_CI ?? '',
      functionsCi: env.RESULT_FUNCTIONS_CI ?? '',
      hostingCi: env.RESULT_HOSTING_CI ?? '',
      backupCi: env.RESULT_BACKUP_CI ?? '',
    },
  };
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const evaluation = evaluateCiGate(readGateInputFromEnv(process.env));
  console.log(JSON.stringify(evaluation.summary, null, 2));
  if (!evaluation.ok) {
    console.error('ci-gate failed:');
    for (const error of evaluation.errors) {
      console.error(`  - ${error}`);
    }
    process.exit(1);
  }
  console.log('ci-gate passed: all mandatory safeguards and selected package checks succeeded.');
}
