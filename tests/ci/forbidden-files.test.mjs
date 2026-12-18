import test from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, mkdirSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = dirname(fileURLToPath(import.meta.url));
const repoRoot = resolve(__dirname, '..', '..');
const scriptPath = join(repoRoot, 'scripts', 'ci', 'check-forbidden-files.mjs');

function withTempGitRepo(files, fn) {
  const dir = mkdtempSync(join(tmpdir(), 'dawr-forbidden-test-'));
  try {
    execFileSync('git', ['init', '-q'], { cwd: dir });
    for (const [relPath, content] of Object.entries(files)) {
      const full = join(dir, relPath);
      mkdirSync(dirname(full), { recursive: true });
      writeFileSync(full, content, 'utf8');
      // Force-add (-f) to prove forbidden-files works independently of .gitignore.
      execFileSync('git', ['add', '-f', relPath], { cwd: dir });
    }
    return fn(dir);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

function runForbiddenCheck(targetDir) {
  try {
    const stdout = execFileSync('node', [scriptPath, '--repo', targetDir], {
      encoding: 'utf8',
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

test('clean disposable Git fixture passes forbidden-files check', () => {
  withTempGitRepo(
    {
      '.env.example': 'DAWR_ENV=local\n',
      '.gitignore': '.env*\n!.env.example\n',
      'firebase.json': '{}\n',
      'firebase/firestore.rules': 'rules_version = "2";\n',
      'firebase/firestore.indexes.json': '{"indexes":[]}\n',
      'app/lib/main.dart': 'void main() {}\n',
      'app/android/app/google-services.json': '{"project_info":{}}\n',
      'app/android/gradle/wrapper/gradle-wrapper.jar': 'jar-bytes\n',
      'functions/package-lock.json': '{}\n',
      'scripts/backup/src/index.ts': 'export {};\n',
    },
    (dir) => {
      const res = runForbiddenCheck(dir);
      assert.equal(res.status, 0, `Expected pass, got stderr: ${res.stderr}`);
    },
  );
});

test('force-tracked denied files fail with offending paths and never print file contents', () => {
  const sentinelContent = 'DO_NOT_PRINT_THIS_SECRET_SENTINEL_998877';
  const deniedFixtures = [
    '.env',
    '.envrc',
    'functions/.env.prod',
    'app/android/app/upload.jks',
    'release.keystore',
    'app/android/key.properties',
    'dawr-prod-service-account.json',
    'app/build/symbols/app.symbols',
    'backups/export.json',
    'dawr-prod-backup.json',
    'dawr-prod-20261218.bak.enc',
    '.firebase/hosting.cache',
    'app/.dart_tool/package_config.json',
    'functions/lib/index.js',
    'coverage/lcov.info',
  ];

  for (const deniedPath of deniedFixtures) {
    withTempGitRepo(
      {
        '.gitignore': '*\n',
        [deniedPath]: `${sentinelContent}\n`,
      },
      (dir) => {
        const res = runForbiddenCheck(dir);
        assert.notEqual(res.status, 0, `Expected failure for ${deniedPath}`);
        const combined = `${res.stdout}\n${res.stderr}`;
        assert.ok(
          combined.includes(deniedPath),
          `Expected output to identify offending path "${deniedPath}", got:\n${combined}`,
        );
        assert.ok(
          !combined.includes(sentinelContent),
          `Forbidden-files check must never print file contents for ${deniedPath}`,
        );
      },
    );
  }
});

test('current repository passes forbidden-files check', () => {
  const res = runForbiddenCheck(repoRoot);
  assert.equal(res.status, 0, `Current repo failed forbidden-files: ${res.stderr}`);
});
