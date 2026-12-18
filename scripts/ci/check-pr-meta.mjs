import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

export const ALLOWED_TYPES = [
  'feat',
  'fix',
  'docs',
  'chore',
  'refactor',
  'test',
  'ci',
  'build',
  'perf',
  'revert',
];

export const ALLOWED_SCOPES = [
  'app',
  'functions',
  'rules',
  'hosting',
  'backup',
  'ci',
  'docs',
  'release',
];

export const MAX_TITLE_LENGTH = 72;

const TITLE_PATTERN = new RegExp(
  `^(${ALLOWED_TYPES.join('|')})(?:\\((${ALLOWED_SCOPES.join('|')})\\))?: (.+)$`,
);
const HOTFIX_BRANCH_PATTERN = /^hotfix\/[A-Za-z0-9][A-Za-z0-9._/-]*$/;

/**
 * Validates a PR title against GW-04 Conventional Commits rules.
 * Returns an array of human-readable error strings (empty when valid).
 */
export function validatePrTitle(title) {
  const errors = [];
  if (typeof title !== 'string' || title.length === 0) {
    errors.push('PR title must not be empty.');
    return errors;
  }
  if (title !== title.trim()) {
    errors.push('PR title must not have leading or trailing whitespace.');
  }
  if (title.length > MAX_TITLE_LENGTH) {
    errors.push(
      `PR title must be at most ${MAX_TITLE_LENGTH} characters (got ${title.length}).`,
    );
  }
  const match = TITLE_PATTERN.exec(title);
  if (!match) {
    errors.push(
      `PR title must follow "<type>(<scope>): <summary>" or "<type>: <summary>" using allowed types (${ALLOWED_TYPES.join(', ')}) and optional scopes (${ALLOWED_SCOPES.join(', ')}).`,
    );
    return errors;
  }
  const summary = match[3];
  if (summary !== summary.trimStart()) {
    errors.push('PR title summary must have a single space after ":".');
  }
  if (!/^[a-z0-9]/.test(summary)) {
    errors.push('PR title summary must start with a lowercase letter or digit.');
  }
  if (summary.endsWith('.')) {
    errors.push('PR title summary must not end with a trailing period.');
  }
  return errors;
}

/**
 * Validates PR metadata (GW-01, GW-04) including target branch and source branch/repo rules.
 */
export function validatePrMeta({
  title,
  baseRef,
  headRef,
  headRepo,
  baseRepo,
  expectedRepo,
}) {
  const errors = [...validatePrTitle(title)];

  if (baseRef !== 'develop' && baseRef !== 'main') {
    errors.push(`PR target branch must be "develop" or "main" (got "${baseRef ?? ''}").`);
    return errors;
  }

  if (baseRef === 'main') {
    if (!baseRepo) {
      errors.push('Target repository metadata (base.repo.full_name) is missing for main PR.');
    }
    if (expectedRepo && baseRepo && baseRepo !== expectedRepo) {
      errors.push(
        `PR target repository "${baseRepo}" does not match expected repository "${expectedRepo}".`,
      );
    }
    if (!headRepo || headRepo !== baseRepo) {
      errors.push(
        `PRs targeting "main" must originate from the same repository ("${baseRepo || '<unknown>'}", got "${headRepo || '<deleted/empty>'}").`,
      );
    }
    const isAllowedMainSource =
      headRef === 'develop' || (typeof headRef === 'string' && HOTFIX_BRANCH_PATTERN.test(headRef));
    if (!isAllowedMainSource) {
      errors.push(
        `PRs targeting "main" must originate from "develop" or a "hotfix/*" branch (got "${headRef ?? ''}").`,
      );
    }
  }

  return errors;
}

function loadPrMetadataFromEnv(env = process.env) {
  const eventPath = env.GITHUB_EVENT_PATH;
  if (eventPath) {
    const raw = readFileSync(eventPath, 'utf8');
    const event = JSON.parse(raw);
    if (event.pull_request) {
      return {
        title: event.pull_request.title ?? '',
        baseRef: event.pull_request.base?.ref ?? '',
        headRef: event.pull_request.head?.ref ?? '',
        headRepo: event.pull_request.head?.repo?.full_name ?? '',
        baseRepo: event.pull_request.base?.repo?.full_name ?? '',
        expectedRepo: env.GITHUB_REPOSITORY ?? '',
      };
    }
  }

  return {
    title: env.PR_TITLE ?? '',
    baseRef: env.PR_BASE_REF ?? '',
    headRef: env.PR_HEAD_REF ?? '',
    headRepo: env.PR_HEAD_REPO ?? '',
    baseRepo: env.PR_BASE_REPO ?? '',
    expectedRepo: env.EXPECTED_REPO ?? '',
  };
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const meta = loadPrMetadataFromEnv(process.env);
  const errors = validatePrMeta(meta);
  if (errors.length > 0) {
    console.error('pr-meta failed:');
    for (const err of errors) {
      console.error(`  - ${err}`);
    }
    process.exit(1);
  }
  console.log(
    `pr-meta passed: "${meta.title}" (${meta.headRepo || '<local>'}:${meta.headRef} -> ${meta.baseRepo || '<local>'}:${meta.baseRef}).`,
  );
}
