# DAWR (دور)

Bilingual (Arabic RTL / English LTR) virtual queue management monorepo for Egyptian venues (`GW-05` CI baseline).

A clean checkout can build, lint, test, and run isolated Firebase emulators **without** production credentials, `.env` secrets, signing keystores, or cloud logins.

## Monorepo Layout

| Path | Purpose | Package Guide |
| --- | --- | --- |
| `app/` | Flutter Android client (`com.dawr.dawr`) | [`app/README.md`](app/README.md) |
| `functions/` | Cloud Functions 2nd Gen (`europe-west3`, `Africa/Cairo`) & Emulator tests | [`functions/README.md`](functions/README.md) |
| `firebase/` | Firestore `Access Rules` and composite indexes | [`docs/DATABASE.md`](docs/DATABASE.md) |
| `hosting/` | Static Firebase Hosting placeholder & HTTP smoke verification | [`hosting/README.md`](hosting/README.md) |
| `scripts/backup/` | Encrypted Backup CLI scaffold | [`scripts/backup/README.md`](scripts/backup/README.md) |
| `scripts/ci/`, `tests/ci/` | Path selector, fail-closed `ci-gate`, and repository safeguard scripts/tests | [`docs/CI_SAFEGUARDS.md`](docs/CI_SAFEGUARDS.md) |

## Setup Versions (Clean Checkout)

CI runs on standard `ubuntu-latest` GitHub-hosted runners with zero cloud secrets:

| Tool | Required / Tested Version | Used By | Notes |
| --- | --- | --- | --- |
| **Node.js** | `22` LTS ([`.nvmrc`](.nvmrc)) | `functions/`, `hosting/`, `scripts/backup/`, `scripts/ci/` | Use `npm ci` in each Node package |
| **Java JDK** | `21` LTS (Eclipse Temurin) | `app/` (Gradle `9.3.1`), `functions/` (Firebase Emulators) | `JAVA_HOME` must point to JDK 21 |
| **Flutter / Dart** | Flutter `3.47.5` (`stable`), Dart `3.13.4` (`^3.13.4`) | `app/` | Resolved against `app/pubspec.lock` |
| **Android SDK** | `compileSdk` 36, `targetSdk` 36, `minSdk` 26 | `app/` | Requires `platform-tools`, `platforms;android-36`, `build-tools;36.0.0`, `ndk;28.2.13676358`, and accepted licenses (`flutter doctor --android-licenses`) |
| **Firebase CLI** | `firebase-tools` `15.40.0` (pinned in `functions/` and `hosting/` `devDependencies`) | `functions/`, `hosting/` | Local emulator runs always use `--project demo-dawr` |
| **Gitleaks** | v8+ (`gitleaks/gitleaks-action@v3` in CI) | `secret-scan` | Optional locally; required when `REQUIRE_GITLEAKS=1` |

No `.env`, service-account JSON, `.jks` keystore, `key.properties`, or `firebase login` session is needed to run any local CI command.

## Local CI Reproduction Commands

Run the exact same commands CI executes on a clean checkout:

### 1. Repository Safeguards & CI Gate Tests

```bash
node --test tests/ci/*.test.mjs
node scripts/ci/check-forbidden-files.mjs
```

To test PR metadata validation or simulate `select-jobs` / `ci-gate` locally:

```bash
# Simulate PR metadata validation (PowerShell: use $env:KEY = 'value')
PR_TITLE="chore(ci): verify local pipeline" \
PR_BASE_REF="develop" \
PR_HEAD_REF="chore/8-ci-gate" \
PR_HEAD_REPO="alisameh05/Dawr" \
PR_BASE_REPO="alisameh05/Dawr" \
node scripts/ci/check-pr-meta.mjs

# Simulate path-aware job selection for changed paths
CI_EVENT_NAME="pull_request" \
CI_BASE_REF="develop" \
CI_HEAD_REF="feat/10-sample" \
CI_CHANGED_FILES="firebase.json,app/lib/main.dart" \
node scripts/ci/select-ci-jobs.mjs

# Simulate fail-closed ci-gate evaluation
SELECT_JOBS_RESULT="success" \
BYPASS_FILTERS="false" \
RUN_APP="true" RUN_FUNCTIONS="false" RUN_HOSTING="false" RUN_BACKUP="false" \
RESULT_PR_META="success" RESULT_SECRET_SCAN="success" RESULT_FORBIDDEN_FILES="success" \
RESULT_APP_CI="success" RESULT_FUNCTIONS_CI="skipped" RESULT_HOSTING_CI="skipped" RESULT_BACKUP_CI="skipped" \
node scripts/ci/evaluate-ci-gate.mjs
```

If `gitleaks` is installed locally, also run:

```bash
gitleaks detect --source . --redact --no-banner --exit-code 2
REQUIRE_GITLEAKS=1 node --test tests/ci/secret-scan.test.mjs
```

### 2. `app-ci` (Flutter Android)

```bash
cd app
flutter pub get --enforce-lockfile
dart format --output=none --set-exit-if-changed .
dart analyze --fatal-infos
flutter test
flutter build apk --debug
```

### 3. `functions-emulator-ci` (Functions & Isolated Emulators)

```bash
cd functions
npm ci
npm run lint
npm run build
npm run typecheck
npm run test:unit
npm run test:emulator
```

### 4. `hosting-ci` (Static Hosting Validation & HTTP Smoke Test)

```bash
cd hosting
npm ci
npm run validate
npm run test:unit
npm run test:emulator
```

### 5. `backup-cli-ci` (Backup CLI Scaffold)

```bash
cd scripts/backup
npm ci
npm run lint
npm run build
npm run typecheck
npm run test:unit
```

## CI Workflow Triggers, Path Selection & `ci-gate`

[`.github/workflows/ci.yml`](.github/workflows/ci.yml) runs on `ubuntu-latest` runners, groups PR runs by `${{ github.workflow }}-${{ github.ref }}` (`cancel-in-progress: true` for PRs), and caches Flutter/pub (`app/pubspec.lock`), Gradle (`gradle/actions/setup-gradle@v4`), and npm (`functions/package-lock.json`, `hosting/package-lock.json`, `scripts/backup/package-lock.json`).

### Job Trigger Matrix

| Job | `develop` PR | `main` PR / `hotfix/*` PR | `push` to `develop` | `push` to `main` | `workflow_dispatch` |
| --- | --- | --- | --- | --- | --- |
| `pr-meta` | Always | Always | Skipped | Skipped | Skipped |
| `secret-scan` | Always | Always | Always | Always | Always (full history) |
| `forbidden-files` | Always | Always | Always | Always | Always |
| `select-jobs` | Always (path filter) | Always (bypass = full) | Skipped | Always (bypass = full) | Always (bypass = full) |
| `app-ci` | If `app/**`, `.github/workflows/**`, `scripts/ci/**` | Always | Skipped | Always | Always |
| `functions-emulator-ci` | If `functions/**`, `firebase/**`, `firebase.json`, `.firebaserc`, `.nvmrc`, `.github/workflows/**`, `scripts/ci/**` | Always | Skipped | Always | Always |
| `hosting-ci` | If `hosting/**`, `firebase.json`, `.firebaserc`, `.nvmrc`, `.github/workflows/**`, `scripts/ci/**` | Always | Skipped | Always | Always |
| `backup-cli-ci` | If `scripts/backup/**`, `.nvmrc`, `.github/workflows/**`, `scripts/ci/**` | Always | Skipped | Always | Always |
| `ci-gate` | Always (`always()`) | Always (`always()`) | Skipped | Skipped | Skipped |

- Documentation-only PRs into `develop` (for example changing only `docs/` or `README.md`) skip all four package jobs while keeping `pr-meta`, `secret-scan`, `forbidden-files`, `select-jobs`, and `ci-gate` active.
- `ci-gate` fails closed if `select-jobs` fails or is cancelled, if any safeguard (`pr-meta`, `secret-scan`, `forbidden-files`) does not report `success`, if any selected package job fails/skips/cancels, if any unselected job reports anything other than `skipped`, or if any upstream job was `cancelled`.

## Troubleshooting

- **`flutter pub get --enforce-lockfile` fails:** Run `flutter pub get` locally only when intentionally updating `app/pubspec.yaml` and commit the resulting `app/pubspec.lock`; never use outdated lockfiles on CI.
- **Gradle or Android build fails locally with Java version mismatch:** Ensure `JAVA_HOME` points to JDK 21 (Gradle 9.3.1 / AGP 9.1.0 requires Java 21) and `ANDROID_HOME` points to a space-free Android SDK path with licenses accepted.
- **`functions` or `hosting` emulator smoke test fails on ports `9099`/`8080`/`5001`/`5000`:** Stop any stray local Firebase Emulator processes holding those loopback ports, verify `java -version` reports Java 21 (needed by `functions`), and confirm `--project demo-dawr` is used (never `dawr-staging` or `dawr-prod`).
- **`npm ci` fails with `EBADENGINE` or lockfile drift:** Use Node.js 22 LTS (`.nvmrc`) and run `npm ci` inside the individual package directory (`functions/`, `hosting/`, or `scripts/backup/`), never at the repo root.
- **`pr-meta`, `forbidden-files`, or `secret-scan` fails:** See [`docs/CI_SAFEGUARDS.md`](docs/CI_SAFEGUARDS.md#interpreting-failures) for exact remediation steps.
- **`ci-gate` fails after cancelling or pushing rapidly:** Pushing a new commit to an open PR cancels the obsolete run via concurrency; wait for the latest run on the newest commit SHA to finish cleanly.
