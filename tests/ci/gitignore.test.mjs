import test from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { resolve, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = dirname(fileURLToPath(import.meta.url));
const repoRoot = resolve(__dirname, '..', '..');

function isGitIgnored(relativePath) {
  try {
    execFileSync('git', ['check-ignore', '--no-index', '-q', relativePath], {
      cwd: repoRoot,
      stdio: 'ignore',
    });
    return true;
  } catch (err) {
    if (err.status === 1) {
      return false;
    }
    throw err;
  }
}

const MUST_BE_IGNORED = [
  // Environment files
  '.env',
  '.env.local',
  '.env.staging',
  '.env.prod',
  'app/.env',
  'functions/.env',
  'scripts/backup/.env',
  '.secret.local',

  // JKS, keystore material, and key properties
  'dawr-prod.jks',
  'app/android/app/upload-keystore.jks',
  'release.keystore',
  'keys/signing.key',
  'certs/cert.p12',
  'certs/cert.pfx',
  'key.properties',
  'app/android/key.properties',
  'app/android/local.properties',

  // Service-account JSON
  'dawr-prod-service-account.json',
  'scripts/backup/service-account-key.json',
  'functions/serviceAccountKey.json',
  'functions/dawr-service_account.json',
  'dawr-prod-firebase-adminsdk-12345.json',
  'application_default_credentials.json',

  // Build symbols
  'build/symbols/app.android-arm64.symbols',
  'app/build/symbols/app.android-arm64.symbols',
  'app.android-arm64.symbols',
  'app/build/outputs/apk/release/app-release.map.json',

  // Backup directories, plaintext backup JSON variants, encrypted snapshots
  'backups/export.json',
  'backup/export.json',
  'backup.json',
  'backup-2026-12-18.json',
  'firestore-backup-prod.json',
  'firestore-backup-prod.json.gz',
  'dawr-prod-backup.json',
  'dawr-prod-20261218-0200Z-pre-v0.1.0.bak.enc',
  'scripts/backup/snapshot.bak.enc',

  // Firebase caches and debug logs
  '.firebase/hosting.cache',
  'functions/.firebase/cache.json',
  '.emulators/state.json',
  'firebase-export-12345/firestore_export/all_namespaces/all_kinds',
  'emulator-data/auth_export/accounts.json',
  'firebase-debug.log',
  'firestore-debug.log',
  'ui-debug.log',
  'ui-debug.log.1',

  // Generated build output across packages
  'app/.dart_tool/package_config.json',
  'app/.gradle/8.0/cache.bin',
  'app/build/app/outputs/flutter-apk/app-debug.apk',
  'app/android/app/debug/output.apk',
  'app/android/app/release/app-release.aab',
  'app/android/app/src/main/java/io/flutter/plugins/GeneratedPluginRegistrant.java',
  'functions/node_modules/firebase-admin/index.js',
  'functions/lib/index.js',
  'functions/tsconfig.tsbuildinfo',
  'functions/.eslintcache',
  'scripts/backup/node_modules/chalk/index.js',
  'scripts/backup/lib/index.js',
  'scripts/backup/dist/index.js',
  'coverage/lcov.info',
];

const MUST_NOT_BE_IGNORED = [
  // Required source
  'AGENTS.md',
  'docs/GIT_WORKFLOW.md',
  '.github/workflows/ci.yml',
  'scripts/ci/check-forbidden-files.mjs',
  'app/lib/main.dart',
  'app/android/app/src/main/kotlin/com/dawr/app/MainActivity.kt',
  'functions/src/index.ts',
  'functions/src/shared/eta.ts',
  'hosting/public/index.html',
  'hosting/public/privacy.html',
  'scripts/backup/src/index.ts',

  // Dependency locks and manifests
  'app/pubspec.yaml',
  'app/pubspec.lock',
  'functions/package.json',
  'functions/package-lock.json',
  'scripts/backup/package.json',
  'scripts/backup/package-lock.json',
  'skills-lock.json',

  // Gradle wrapper
  'app/android/gradle/wrapper/gradle-wrapper.jar',
  'app/android/gradle/wrapper/gradle-wrapper.properties',
  'app/android/gradlew',
  'app/android/gradlew.bat',
  'app/android/build.gradle.kts',

  // Shared Firebase configuration and allowed templates
  '.env.example',
  'firebase.json',
  '.firebaserc',
  'firebase/firestore.rules',
  'firebase/firestore.indexes.json',
  'app/android/app/google-services.json',
  'app/lib/firebase_options.dart',
];

test('local .gitignore protects sensitive material and generated build output', () => {
  const unignored = MUST_BE_IGNORED.filter((p) => !isGitIgnored(p));
  assert.deepEqual(unignored, [], `Expected paths to be ignored: ${unignored.join(', ')}`);
});

test('local .gitignore keeps required source, locks, Gradle wrapper, and Firebase config trackable', () => {
  const accidentallyIgnored = MUST_NOT_BE_IGNORED.filter((p) => isGitIgnored(p));
  assert.deepEqual(
    accidentallyIgnored,
    [],
    `Expected paths to remain eligible for version control: ${accidentallyIgnored.join(', ')}`,
  );
});
