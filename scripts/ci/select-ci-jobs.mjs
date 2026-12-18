import { execFileSync } from 'node:child_process';
import { appendFileSync, readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const ALL_ZERO_SHA = /^0+$/;

const PATH_RULES = [
  {
    id: 'app',
    matches: (p) => p.startsWith('app/'),
    jobs: ['runApp'],
  },
  {
    id: 'backend',
    matches: (p) => p.startsWith('functions/') || p.startsWith('firebase/'),
    jobs: ['runFunctions'],
  },
  {
    id: 'hosting',
    matches: (p) => p.startsWith('hosting/'),
    jobs: ['runHosting'],
  },
  {
    id: 'backup',
    matches: (p) => p.startsWith('scripts/backup/'),
    jobs: ['runBackup'],
  },
  {
    id: 'shared-firebase',
    matches: (p) => p === 'firebase.json' || p === '.firebaserc',
    jobs: ['runFunctions', 'runHosting'],
  },
  {
    id: 'shared-node-version',
    matches: (p) => p === '.nvmrc',
    jobs: ['runFunctions', 'runHosting', 'runBackup'],
  },
  {
    id: 'ci-workflow',
    matches: (p) => p.startsWith('.github/workflows/') || p.startsWith('scripts/ci/'),
    jobs: ['runApp', 'runFunctions', 'runHosting', 'runBackup'],
  },
];

function normalizeChangedPath(rawPath) {
  return String(rawPath ?? '')
    .trim()
    .replace(/\\/g, '/')
    .replace(/^\.\//, '');
}

function makeDecision({ bypassFilters, reason, runApp, runFunctions, runHosting, runBackup, matchedRules }) {
  return {
    bypassFilters,
    reason,
    runApp,
    runFunctions,
    runHosting,
    runBackup,
    matchedRules,
  };
}

/**
 * Computes which package CI jobs must run for a given GitHub Actions trigger and changed file list.
 */
export function selectJobs({ eventName, baseRef = '', headRef = '', ref = '', changedFiles = [] }) {
  if (eventName === 'workflow_dispatch') {
    return makeDecision({
      bypassFilters: true,
      reason: 'workflow_dispatch',
      runApp: true,
      runFunctions: true,
      runHosting: true,
      runBackup: true,
      matchedRules: ['bypass:workflow_dispatch'],
    });
  }

  if (eventName === 'push') {
    if (ref === 'refs/heads/main' || baseRef === 'main') {
      return makeDecision({
        bypassFilters: true,
        reason: 'main_push',
        runApp: true,
        runFunctions: true,
        runHosting: true,
        runBackup: true,
        matchedRules: ['bypass:main_push'],
      });
    }
    if (ref === 'refs/heads/develop' || baseRef === 'develop') {
      return makeDecision({
        bypassFilters: false,
        reason: 'develop_push_safeguards_only',
        runApp: false,
        runFunctions: false,
        runHosting: false,
        runBackup: false,
        matchedRules: [],
      });
    }
    throw new Error(`Unsupported push ref "${ref || baseRef}" for CI job selection.`);
  }

  if (eventName === 'pull_request') {
    if (baseRef === 'main') {
      return makeDecision({
        bypassFilters: true,
        reason: 'main_pr',
        runApp: true,
        runFunctions: true,
        runHosting: true,
        runBackup: true,
        matchedRules: ['bypass:main_pr'],
      });
    }

    if (baseRef !== 'develop') {
      throw new Error(`Unsupported pull_request target branch "${baseRef}" for CI job selection.`);
    }

    if (typeof headRef === 'string' && headRef.startsWith('hotfix/')) {
      return makeDecision({
        bypassFilters: true,
        reason: 'hotfix_pr',
        runApp: true,
        runFunctions: true,
        runHosting: true,
        runBackup: true,
        matchedRules: ['bypass:hotfix_pr'],
      });
    }

    const flags = {
      runApp: false,
      runFunctions: false,
      runHosting: false,
      runBackup: false,
    };
    const matchedRules = new Set();

    for (const raw of changedFiles) {
      const filePath = normalizeChangedPath(raw);
      if (!filePath) continue;
      for (const rule of PATH_RULES) {
        if (rule.matches(filePath)) {
          matchedRules.add(rule.id);
          for (const jobKey of rule.jobs) {
            flags[jobKey] = true;
          }
        }
      }
    }

    return makeDecision({
      bypassFilters: false,
      reason: 'develop_pr_path_filter',
      ...flags,
      matchedRules: [...matchedRules],
    });
  }

  throw new Error(`Unsupported event "${eventName ?? ''}" for CI job selection.`);
}

/**
 * Lists changed file paths between baseSha and headSha using git diff with rename detection disabled.
 */
export function getChangedFilesFromGit({ repoDir, baseSha, headSha }) {
  if (!baseSha || ALL_ZERO_SHA.test(baseSha) || !headSha || ALL_ZERO_SHA.test(headSha)) {
    throw new Error(`Invalid commit range for changed-file detection: base="${baseSha}", head="${headSha}".`);
  }

  const output = execFileSync(
    'git',
    ['diff', '--name-only', '--no-renames', `${baseSha}...${headSha}`],
    {
      cwd: repoDir,
      encoding: 'utf8',
      maxBuffer: 16 * 1024 * 1024,
      stdio: ['ignore', 'pipe', 'pipe'],
    },
  );

  return output
    .split(/\r?\n/)
    .map(normalizeChangedPath)
    .filter(Boolean);
}

function loadSelectionInput(env = process.env, repoDir = process.cwd()) {
  const eventPath = env.GITHUB_EVENT_PATH;
  if (eventPath) {
    const event = JSON.parse(readFileSync(eventPath, 'utf8'));
    const eventName = env.GITHUB_EVENT_NAME ?? '';
    const ref = env.GITHUB_REF ?? '';

    if (eventName === 'pull_request' && event.pull_request) {
      const baseRef = event.pull_request.base?.ref ?? '';
      const headRef = event.pull_request.head?.ref ?? '';
      const baseSha = event.pull_request.base?.sha ?? '';
      const headSha = event.pull_request.head?.sha ?? '';
      const needsPathDiff = baseRef === 'develop' && !headRef.startsWith('hotfix/');
      const changedFiles = needsPathDiff
        ? getChangedFilesFromGit({ repoDir, baseSha, headSha })
        : [];
      return { eventName, baseRef, headRef, ref, changedFiles };
    }

    return { eventName, baseRef: '', headRef: '', ref, changedFiles: [] };
  }

  const eventName = env.CI_EVENT_NAME ?? env.GITHUB_EVENT_NAME ?? '';
  const baseRef = env.CI_BASE_REF ?? '';
  const headRef = env.CI_HEAD_REF ?? '';
  const ref = env.CI_REF ?? env.GITHUB_REF ?? '';

  let changedFiles = [];
  if (env.CI_CHANGED_FILES !== undefined) {
    changedFiles = env.CI_CHANGED_FILES.split(',').map(normalizeChangedPath).filter(Boolean);
  } else if (env.CI_BASE_SHA && env.CI_HEAD_SHA) {
    changedFiles = getChangedFilesFromGit({
      repoDir,
      baseSha: env.CI_BASE_SHA,
      headSha: env.CI_HEAD_SHA,
    });
  }

  return { eventName, baseRef, headRef, ref, changedFiles };
}

function writeGithubOutputs(outputFile, decision) {
  if (!outputFile) return;
  const lines = [
    `bypass_filters=${decision.bypassFilters}`,
    `reason=${decision.reason}`,
    `run_app=${decision.runApp}`,
    `run_functions=${decision.runFunctions}`,
    `run_hosting=${decision.runHosting}`,
    `run_backup=${decision.runBackup}`,
  ];
  appendFileSync(outputFile, `${lines.join('\n')}\n`, 'utf8');
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  try {
    const input = loadSelectionInput(process.env, process.cwd());
    const decision = selectJobs(input);
    writeGithubOutputs(process.env.GITHUB_OUTPUT, decision);
    console.log(JSON.stringify(decision));
  } catch (err) {
    console.error(`select-ci-jobs failed: ${err instanceof Error ? err.message : String(err)}`);
    process.exit(1);
  }
}
