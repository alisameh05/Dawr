# Git Workflow, CI/CD, and Release Operations: DAWR (دور)

**Status:** Approved · **Version:** 1.0 · **Date:** 2026-12-17 · **Owner:** Engineering Lead (Ali) · **Reviewers:** Co-developer · **Source:** [PRD.md](PRD.md), [TRD.md](TRD.md) version 1.0, [ARCHITECTURE.md](ARCHITECTURE.md) version 1.0, [API.md](API.md) version 1.2, [DATABASE.md](DATABASE.md) version 1.1, [SECURITY.md](SECURITY.md) version 1.0, [AGENTS.md](../AGENTS.md)

## Workflow summary

DAWR uses a disciplined **GitFlow-lite** monorepo workflow (`develop` → `dawr-staging`, `main` → `dawr-prod`) tailored to a two-developer team (Engineering Lead Ali and Co-developer), coding-agent assistance (`AGENTS.md`), a compressed 3-day Milestone 1 schedule (`G-01`), and a strict **$0/month** operational budget (`TR-20`). The repository `alisameh05/Dawr` is hosted as a **public** GitHub repository so DAWR benefits from unlimited standard Linux GitHub Actions CI minutes, free Branch Rulesets, native GitHub Secret Scanning with Push Protection, and zero-cost public APK downloads via `GitHub Releases` (`API-31`).

All automated verification runs in **GitHub Actions CI** (workflows under `.github/workflows/` will be created and maintained by coding agents once `app/`, `functions/`, `firebase/`, `hosting/`, and `scripts/backup/` are scaffolded), using path-filtered jobs on `develop` PRs for fast feedback and a full unfiltered monorepo suite on Release PRs (`develop` → `main`) and `hotfix/*` PRs. For v1, all Firebase deployments (`dawr-staging` and `dawr-prod`), pre-release encrypted `Backup CLI` snapshots (`TR-21`, `AD-10`, `SC-09`), and signed Android release APK builds (`SC-14`) execute locally from 2FA developer workstations via short-lived Application Default Credentials (ADC) — keeping zero static Service Account JSON keys or `.jks` keystores in GitHub Secrets. Faulty backend, rules, hosting, or client releases are contained within **≤ 15 minutes** (`TR-21`) using a two-tier rollback protocol (`RB-01`–`RB-05`): instant Cloud Run traffic shifting, `firebase hosting:rollback`, or `API-31` Remote Config kill-switch containment, followed by a `git revert` PR and `firebase deploy` to resynchronize Git and cloud state.

## Workflow rules catalog

| ID | Rule / Procedure | Scope | Enforced From | Serves |
|---|---|---|---|---|
| `GW-01` | GitFlow-lite branching topology: `develop` → `dawr-staging`, `main` → `dawr-prod`, short-lived work branches off `develop`, urgent `hotfix/*` off `main` with immediate back-merge to `develop` | Monorepo Git | M1 (`G-01`) | `TR-21`, `NFR-07` |
| `GW-02` | Public repository governance & GitHub Branch Rulesets on `main` and `develop` (PR required, no force-push, no deletion, green CI checks, native Secret Scanning + Push Protection) | `alisameh05/Dawr` | M1 (`G-01`) | `TR-16`, `TR-20`, `SC-08`, `SC-14` |
| `GW-03` | PR review & merge discipline: Squash-and-merge into `develop`; Create-a-merge-commit (no-squash) on `develop` → `main` & `hotfix/*` back-merges; 1 peer review on runtime code (strict on `firestore.rules`/security); dual sign-off on `G-01`/`G-02` | Pull requests | M1 (`G-01`) | `TR-01`, `TR-21`, `SC-05` |
| `GW-04` | Conventional Commits enforced via CI PR-title lint, issue-linked branch names (`feat\|fix\|hotfix/<issue>-<slug>`), and `AGENTS.md` 5-label GitHub Issues triage workflow | Issues, commits, PRs | M1 (`G-01`) | `AGENTS.md`, `TR-21` |
| `GW-05` | Agent-scaffolded GitHub Actions Linux CI: path-filtered jobs on `develop` PRs (`app/`, `functions/` + `firebase/` Emulator tests, `hosting/` `SC-15` checks, `scripts/backup/` crypto tests) and full unfiltered suite on `main` / Release PRs | `.github/workflows/` | M1 (`G-01`) | `AD-11`, `TR-01`–`TR-20`, `G-01`, `G-02` |
| `GW-06` | Public-repo secret & artifact hygiene: mandatory `.gitignore`, `gitleaks` CI scan, forbidden-file path guard, and pre-public Git-history verification (zero `.env*`, `.jks`, SA keys, `build/symbols/`, or backups in Git) | Repo & CI | M1 (`G-01`) | `SC-08`, `SC-09`, `SC-14`, `TH-10` |
| `GW-07` | Local 2FA ADC environment promotion (`Local Emulator` → `dawr-staging` → `dawr-prod`) with `SC-08` GCP IAM separation (both `Owner` on `staging`; Ali `Owner` on `prod`; optional post-v1 keyless WIF auto-staging) | Firebase CLI & GCP | M1 (`G-01`) | `TR-20`, `TR-21`, `SC-08` |
| `GW-08` | Greenfield environment bootstrap (`MG-01` → `MG-02` → `MG-03` → `MG-04`) and zero-cost guard verification (`europe-west3`, Artifact Registry `≤ 3` image versions, `$1`/`$5` billing alerts, 1 Scheduler job/env, 1 SMTP secret version/env) | `dawr-staging` & `dawr-prod` | M1 (`G-01`) | `TR-13`, `TR-20`, `TR-23`, `SC-07`, `SC-08` |
| `GW-09` | Mandatory pre-release encrypted `Backup CLI` snapshot (`scrypt` + AES-256-GCM via ADC) captured before every `dawr-prod` deploy, with SHA-256 archive receipt logged on Release PR / Gate Issue and ≤ 3 snapshots / 30-day purge | `scripts/backup/` & `dawr-prod` | M1 (`G-01`) | `TR-20`, `TR-21`, `NFR-08`, `SC-09` |
| `GW-10` | Android release versioning (`0.1.0+1` M1 pilot → `1.0.0+N` M2 v1, monotonic `+1` `versionCode`), separate `.jks` signing, R8 + `--obfuscate --split-debug-info`, Crashlytics symbol upload, `SHA256SUMS.txt`, dual distribution (`Firebase App Distribution` + `GitHub Releases`), and annotated `vX.Y.Z` tags | `app/` & Releases | M1 (`G-01`) | `TR-16`, `TR-22`, `NFR-06`, `SC-13`, `SC-14` |
| `GW-11` | Release Gate (`G-01`, `G-02`) two-developer sign-off on Release PR + dedicated Gate Issue checklist + public Release notes, honoring `NFR-07` planned maintenance window (`02:00–05:00 Africa/Cairo`) | Releases & Gates | M1 (`G-01`) & M2 (`G-02`) | `G-01`, `G-02`, `NFR-01`–`NFR-08`, `TR-16` |
| `GW-12` | Additive-first schema rollout and breaking Callable retirement (`<name>V2` side-by-side ≥ 30 days or until `API-31` `min_supported_build_number` blocks legacy APKs, then removal PR + `API.md` log) | `functions/` & `app/` | Post-M1 | `API.md` Versioning, `DATABASE.md` Migrations, `TR-22` |

## Branching, CI, and release promotion diagram

```mermaid
flowchart TB
    subgraph triage["GitHub Issues Triage (AGENTS.md)"]
        issue["Issue Created (needs-triage)"] --> ready["Triaged: ready-for-agent / ready-for-human"]
    end

    subgraph devLoop["Feature & Fix Inner Loop"]
        ready --> feat["Branch: feat/fix/docs/chore off develop"]
        feat --> localEmu["Local Firebase Emulator Suite & Unit Tests"]
        localEmu --> prDev["PR -> develop (Path-Filtered CI + gitleaks + PR-Title Lint)"]
        prDev -->|"1 Peer Review + Squash & Merge"| develop["develop Branch"]
    end

    subgraph stagingEnv["Staging Verification (dawr-staging · europe-west3)"]
        develop --> deployStg["Local 2FA ADC Deploy: firebase use staging"]
        deployStg --> qaStg["Real-Device 4G QA, NFR Checks & Restore Drill"]
    end

    subgraph prodRelease["Production Release (dawr-prod · europe-west3)"]
        qaStg --> bump["Version Bump on develop (pubspec.yaml versionName+versionCode)"]
        bump --> prMain["Release PR: develop -> main (Full Unfiltered CI + Gate Sign-Off)"]
        prMain -->|"Create a Merge Commit (No Squash)"| main["main Branch"]
        main --> backupGate["Mandatory Pre-Release Backup CLI Snapshot (scrypt + AES-256-GCM)"]
        backupGate --> deployProd["Ali Local 2FA ADC Deploy: firebase use prod"]
        deployProd --> apkBuild["Local prod .jks Release APK + Crashlytics Symbols + SHA256SUMS.txt"]
        apkBuild --> tagDist["Annotated Tag vX.Y.Z -> Firebase App Distribution & GitHub Releases"]
    end

    subgraph hotfixLoop["Emergency Production Hotfix"]
        main -.->|"Urgent Prod Bug"| hotfix["Branch: hotfix/{issue}-{slug} off main"]
        hotfix --> prHotfix["Hotfix PR -> main (Full CI + Peer Review + Merge Commit)"]
        prHotfix --> main
        main -.->|"Immediate Back-Merge Commit"| develop
    end

    subgraph rollbackPath["Rapid Rollback (<= 15 min · TR-21)"]
        deployProd -.->|"Fault Detected"| rbFast["Tier 1 (< 3 min): Cloud Run Traffic Shift / Hosting Rollback / API-31 Kill-Switch"]
        rbFast --> rbSync["Tier 2: git revert PR -> main + firebase deploy + Back-Merge -> develop"]
    end
```

## Branching, PR governance, and GitHub Issues triage (`GW-01`–`GW-04`)

### Branch topology (`GW-01`)

| Branch | Purpose | Branches From | Merges Into | Deploy Target | Lifetime |
|---|---|---|---|---|---|
| `main` | Authoritative production source of truth; every release commit carries an annotated `vX.Y.Z` tag | *(default branch)* | `develop` (back-merge after hotfixes only) | `dawr-prod` (`europe-west3`) | Permanent |
| `develop` | Integration branch for next release and `staging` verification | `main` | `main` (via Release PR) | `dawr-staging` (`europe-west3`) | Permanent |
| `feat/<issue>-<slug>` | New P0/P1 product or technical feature (e.g., `feat/14-auto-skip-timer`) | `develop` | `develop` | Local Emulator | Short-lived (delete on merge) |
| `fix/<issue>-<slug>` | Non-urgent bug fix targeting next staging/prod release (e.g., `fix/27-rtl-eta-clipping`) | `develop` | `develop` | Local Emulator | Short-lived (delete on merge) |
| `docs/<slug>` | Documentation updates under `docs/` or `AGENTS.md` | `develop` | `develop` | None | Short-lived (delete on merge) |
| `chore/<slug>` | Dependency bumps, CI workflow updates, lint config, or repo tooling | `develop` | `develop` | Local Emulator | Short-lived (delete on merge) |
| `hotfix/<issue>-<slug>` | Urgent production fix when `develop` already contains unreleased work | `main` | `main`, then immediately back-merged `main` → `develop` | `dawr-prod` (after staging smoke check if feasible) | Short-lived (delete on merge) |

**Bootstrap note:** On Day 1 of Milestone 1, create the long-lived `develop` branch from `main` (`git checkout -b develop && git push -u origin develop`) and set `develop` as the default PR base for day-to-day feature work while keeping `main` as the repository default branch on GitHub.

### Public repository governance & GitHub Branch Rulesets (`GW-02`)

Because `alisameh05/Dawr` is **public** (verified clean of secrets prior to exposure per `GW-06`), enable GitHub's free native protections immediately:

- **GitHub Advanced Security (free on public repos):** Enable **Secret Scanning**, **Push Protection**, and **Dependabot Alerts** in Repository Settings → Code security.
- **Branch Ruleset — `main`:**
  - Restrict deletions and block force pushes (`non-fast-forward` denied).
  - Require pull requests before merging; require **at least 1 approving review** (with stale-approval dismissal on new commits); **2 approvals / explicit two-developer sign-off** enforced procedurally on `G-01` and `G-02` Release PRs (`GW-11`).
  - Require all **Full Unfiltered CI** status checks (`GW-05`), `gitleaks`, forbidden-file guard, and PR-title Conventional Commit lint to pass before merging.
  - Require conversation resolution before merging.
- **Branch Ruleset — `develop`:**
  - Restrict deletions and block force pushes.
  - Require pull requests before merging with green CI checks (`GW-05`), `gitleaks`, forbidden-file guard, and PR-title lint.
  - Require **1 peer review** for runtime code (`app/`, `functions/`, `firebase/`, `hosting/`, `scripts/backup/`), with an explicit team rule that `firebase/firestore.rules` and `functions/` authorization/security changes **never** bypass peer review (`GW-03`).
- **Repository merge settings:** Enable **Allow squash merging** (default commit message = PR title + PR number) and **Allow merge commits**; disable rebase merging to avoid mismatched SHAs on `develop` ↔ `main` promotions. Enable **Automatically delete head branches** after PR merge.

### PR review & merge strategy (`GW-03`)

1. **Feature / fix / docs / chore PRs → `develop`:** Always use **Squash and merge**. Each merged PR becomes a single clean Conventional Commit on `develop`, keeping `git log` readable and making individual feature reverts trivial (`TR-21`).
2. **Release PRs (`develop` → `main`) and Hotfix PRs (`hotfix/*` → `main` + back-merge `main` → `develop`):** Always use **Create a merge commit** (never squash). Preserving the merge parent link guarantees Git recognizes shared history between `develop` and `main` so future Release PRs never generate phantom merge conflicts.
3. **Peer review policy for 2 developers:**
   - **Always mandatory (zero exceptions):** Any PR touching `firebase/firestore.rules`, `firebase/firestore.indexes.json`, `functions/src/commands/`, `functions/src/timers/`, `functions/src/scheduled/`, `hosting/`, or `scripts/backup/` requires **1 peer approval** from the other developer before merge.
   - **Standard runtime code (`app/`):** Requires **1 peer approval** from the other developer.
   - **Milestone 1 crunch escape hatch:** Only for pure `docs/` updates or trivial non-security chores during the 3-day M1 sprint when the other developer is offline, the author may merge after all CI checks pass and post a brief summary comment on the PR for async review.
   - **AI/agent-authored PRs:** Any PR authored by a coding agent (from a `ready-for-agent` Issue) **must** be reviewed and approved by at least one human developer (Ali or Co-developer) before merge.

### Commits, PR titles, and `AGENTS.md` Issue triage (`GW-04`)

- **Conventional Commits (enforced on PR titles by CI):** Format `<type>(<scope>): <imperative summary>` (max 72 chars; lowercase summary, no trailing period).
  - **Allowed types:** `feat`, `fix`, `docs`, `chore`, `refactor`, `test`, `ci`, `build`, `perf`, `revert`.
  - **Optional monorepo scopes:** `app`, `functions`, `rules`, `hosting`, `backup`, `ci`, `docs`, `release`.
  - **Examples:** `feat(functions): enforce callNonce check in autoSkipGraceTimer`, `fix(app): mirror queue status badge in Arabic RTL`, `chore(release): prepare v0.1.0 pilot release`.
  - Individual work-in-progress commits on feature branches are not linted so developers can checkpoint freely; the CI PR-title check guarantees every squashed commit on `develop` and every release merge on `main` is strictly compliant.
- **GitHub Issues & `AGENTS.md` triage workflow:** All tasks, bugs, specs, and release gates are tracked as GitHub Issues on `alisameh05/Dawr` using the `gh` CLI (`docs/agents/issue-tracker.md`) and the five canonical triage labels (`docs/agents/triage-labels.md`):
  1. New issues open with **`needs-triage`**.
  2. Ali or Co-developer evaluates scope against `PRD.md`–`SECURITY.md` and applies one transition label:
     - **`needs-info`** — missing reproduction steps or spec decision; waiting on reporter.
     - **`ready-for-agent`** — fully specified with clear acceptance criteria and file scope; safe for a coding agent to implement on a branch and open a PR.
     - **`ready-for-human`** — requires human judgment, physical Android hardware, 2FA GCP Console access, `.jks` signing, or `Backup CLI` execution.
     - **`wontfix`** — out of v1 scope (e.g., `PRD Non-goals` or budget-deferred iOS/Play Store items).
  3. Use GitHub native **sub-issues** (`gh issue edit <parent> --add-sub-issue <child>`) and **blocking dependencies** (`gh issue edit <child> --add-blocked-by <blocker>`) for milestone tracking (`docs/agents/issue-tracker.md`).
  4. Every non-trivial PR body includes `Closes #<n>` (or `Part of #<n>` for incremental slices), references impacted spec IDs (e.g., `TR-03`, `API-21`, `SC-05`), and confirms local Emulator / unit test results.

## Monorepo CI pipelines and secret guards (`GW-05`–`GW-06`)

### Agent-scaffolded `.github/workflows/` ownership (`GW-05`)

No workflow YAML files exist yet because `app/`, `functions/`, `firebase/`, `hosting/`, and `scripts/backup/` are not yet scaffolded. **Coding agents will create and maintain `.github/workflows/`** (via PRs reviewed by a human developer per `GW-03`) as each monorepo package is initialized, implementing the exact pipeline contract below:

- **Runner & cost governance (`TR-20`):** Use `ubuntu-latest` standard GitHub-hosted Linux runners exclusively ($0/month on public `alisameh05/Dawr`; never use `macos-latest` or `windows-latest` runners).
- **Concurrency control:** Every workflow sets `concurrency: { group: "${{ github.workflow }}-${{ github.ref }}", cancel-in-progress: true }` on PRs so pushing a new commit cancels obsolete in-flight runs immediately.
- **Caching:** Cache Flutter SDK / pub cache (`subosito/flutter-action` with `cache: true`), Gradle build cache (`gradle/actions/setup-gradle`), and npm dependencies (`actions/setup-node` with `cache: 'npm'` per `functions/package-lock.json` and `scripts/backup/package-lock.json`) to keep typical path-filtered PR runs under **4–6 minutes**.
- **Path filtering vs. full verification:**
  - **PRs targeting `develop`:** Use `dorny/paths-filter` (or equivalent native path gating inside one coordinator workflow `ci.yml` with a final aggregator `ci-gate` job) so only affected packages execute, while `pr-meta`, `secret-scan`, and `forbidden-files` **always** run. Using a single aggregator job `ci-gate` as the required Ruleset status check ensures skipped path-filtered jobs never block merge.
  - **Release PRs (`develop` → `main`), Hotfix PRs (`hotfix/*` → `main`), pushes to `main`, and manual `workflow_dispatch`:** Bypass path filters and execute the **entire monorepo test matrix** unconditionally.

### CI job matrix

| Workflow / Job | Runs On | Path Filter (`develop` PRs) | Toolchain & Key Commands | Enforces / Verifies |
|---|---|---|---|---|
| `pr-meta` | All PRs (`develop`, `main`) | *(always runs)* | Conventional Commit PR-title validator (`amannn/action-semantic-pull-request`); verifies Release PRs to `main` originate from `develop` or `hotfix/*` | `GW-01`, `GW-04` |
| `secret-scan` | All PRs & pushes (`develop`, `main`) | *(always runs)* | `gitleaks/gitleaks-action` scanning commit diff (and full history on `workflow_dispatch`) | `GW-06`, `SC-08`, `SC-09`, `SC-14`, `TH-10` |
| `forbidden-files` | All PRs & pushes (`develop`, `main`) | *(always runs)* | Shell check failing if Git tracks any `.env*`, `*.jks`, `*.keystore`, `key.properties`, `*service-account*.json`, `build/symbols/**`, or `*.bak.enc` / `backup-*.json*` | `GW-06`, `SC-08`, `SC-09`, `SC-14` |
| `app-ci` | `develop` PRs (filtered), `main` PRs/push (always) | `app/**`, `.github/workflows/**` | Flutter 3.x (`TR-17`): `flutter pub get`, `dart format --output=none --set-exit-if-changed .`, `dart analyze --fatal-infos`, `flutter test` (Adaptive ETA `TR-07`, Arabic RTL / fallback names `TR-18`, offline lock `AD-12`, validators), `flutter build apk --debug` (Android compile & Gradle integrity check) | `AD-11`, `AD-12`, `TR-06`, `TR-07`, `TR-17`, `TR-18`, `TR-19`, `NFR-06` |
| `functions-emulator-ci` | `develop` PRs (filtered), `main` PRs/push (always) | `functions/**`, `firebase/**`, `firebase.json`, `.github/workflows/**` | Node.js 22 LTS + Java 21 (for Firebase Emulators): `npm ci`, `npm run lint` (ESLint `no-restricted-imports` per `AD-11`), `npm run build` (TypeScript strict compile), `firebase emulators:exec --only auth,firestore,functions` running `@firebase/rules-unit-testing` (`DB-01`–`DB-15` 6-persona suite per `SC-05`) and `Command API` / `Timer Worker` / `Maintenance Scheduler` integration tests (`TR-01`–`TR-09`, `TR-11`–`TR-15`, `SC-01`–`SC-04`, `SC-11`, `SC-12`) | `AD-01`–`AD-08`, `AD-11`, `AD-13`, `TR-01`–`TR-15`, `SC-01`–`SC-12`, `G-01`, `G-02` |
| `hosting-ci` | `develop` PRs (filtered), `main` PRs/push (always) | `hosting/**`, `firebase.json`, `.github/workflows/**` | Validate `firebase.json` JSON syntax; assert `hosting.headers` contains all mandatory `SC-15` headers (`Referrer-Policy: no-referrer`, `X-Robots-Tag: noindex, nofollow, noarchive` on `/q/**`, `Strict-Transport-Security`, `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`, zero-script `Content-Security-Policy`); verify bilingual Privacy Policy & `/q/` fallback HTML contain zero inline `<script>` tags | `AD-09`, `TR-16`, `SC-15`, `TH-06` |
| `backup-cli-ci` | `develop` PRs (filtered), `main` PRs/push (always) | `scripts/backup/**`, `.github/workflows/**` | Node.js 22 LTS: `npm ci`, `npm run lint`, `npm run build` (TypeScript), `npm test` (unit tests verifying `scrypt` + AES-256-GCM round-trip encryption, wrong-passphrase rejection, and ciphertext tamper rejection per `SC-09`) | `AD-10`, `TR-21`, `NFR-08`, `SC-09` |
| `ci-gate` | All PRs (`develop`, `main`) | *(always runs)* | Required Ruleset check verifying every non-skipped job above succeeded (`success` or `skipped` only; any `failure` or `cancelled` fails the gate) | `GW-02`, `GW-05` |

### Public-repo secret scanning & `.gitignore` guardrails (`GW-06`)

Because `alisameh05/Dawr` is public, **four defense-in-depth layers** prevent accidental credential or PII commits (`SC-08`, `SC-09`, `SC-14`, `TH-10`):

1. **Mandatory root `.gitignore` entries** (added when scaffolding `app/`, `functions/`, and `scripts/backup/`):
   - Environment & secret files: `.env`, `.env.*`, `!.env.example`, `*service-account*.json`, `*-firebase-adminsdk-*.json`
   - Android signing & build symbols: `*.jks`, `*.keystore`, `app/android/key.properties`, `app/build/symbols/`, `build/symbols/`
   - Off-cloud `Backup CLI` archives: `backups/`, `*.bak.enc`, `firestore-backup-*.json*` (archives should also be written to an external local folder outside the Git clone per `SC-09`)
   - Local Firebase Emulator state: `.firebase/`, `firebase-debug.log*`, `firestore-debug.log*`, `ui-debug.log*`
   - *(Note: `google-services.json` and `firebase_options.dart` contain public Firebase client project identifiers by design; security relies on `Access Rules` `SC-05`, Auth `SC-01`–`SC-04`, rate limits `SC-11`, and Milestone 2 Play Integrity App Check `SC-13`.)*
2. **GitHub native Secret Scanning & Push Protection (`GW-02`):** Blocks accidental pushes containing recognized tokens/private keys before they reach the remote.
3. **CI `gitleaks` + `forbidden-files` jobs (`GW-05`):** Fail any PR attempting to introduce secrets or denylisted file patterns.
4. **Incident response if a secret ever enters Git history:** Immediately treat the secret as compromised — rotate/revoke it first (`SC-08` Gmail App Password, `SC-09` backup passphrase, or `SC-14` keystore SHA-256) before rewriting history; never rely solely on `git filter-repo` without revoking the leaked credential.

## Environment promotion, `MG-01`–`MG-04` bootstrap, and pre-release backup (`GW-07`–`GW-09`)

### Environment promotion & IAM custody (`GW-07`)

DAWR uses three isolated environments (`ARCHITECTURE.md` Deployment view) with `.firebaserc` project aliases (`staging` → `dawr-staging`, `prod` → `dawr-prod`):

| Stage | Source | Target Firebase Project | Who Deploys (`SC-08`) | Auth Mechanism | Trigger |
|---|---|---|---|---|---|
| **1. Local Emulator** | Feature branch (`feat/*`, `fix/*`) | Local Firebase Emulator Suite (`Auth`, `Firestore`, `Functions`, `Hosting`) | Ali, Co-developer, or coding agent | None (local loopback `127.0.0.1`) | Continuous during development & CI (`GW-05`) |
| **2. `staging`** | `develop` branch (green CI) | `dawr-staging` (`europe-west3`) | Ali or Co-developer (both `Owner` on `staging`) | Short-lived 2FA local ADC (`firebase login` + `gcloud auth application-default login`) | Manual local deploy after merging PRs to `develop` |
| **3. `prod`** | `main` branch (green full CI + Release PR approved + `GW-09` backup) | `dawr-prod` (`europe-west3`) | **Ali** (`Owner` on `prod`; Co-developer holds least-privilege deployer/viewer roles for `TR-23` incident cover without `Owner` or unilateral `Secret Manager Admin`) | Short-lived 2FA local ADC (zero static SA JSON keys) | Manual local deploy after `GW-09` encrypted `Backup CLI` snapshot |

- **Why local 2FA ADC for v1:** Eliminates static GCP Service Account JSON keys (`SC-08`), keeps the `prod` `.jks` keystore exclusively in Ali's encrypted password manager (`SC-14`), avoids Workload Identity Federation IAM setup risk during the 3-day M1 sprint, and physically enforces the pre-release local `Backup CLI` snapshot (`GW-09`) in one release sequence.
- **Optional post-v1 upgrade:** Once Milestone 2 stabilizes, `dawr-staging` backend deploys on push to `develop` may optionally be automated via keyless **Google Cloud Workload Identity Federation (OIDC)** in GitHub Actions scoped strictly to `dawr-staging` (never `dawr-prod` or `.jks` signing).

### Initial greenfield bootstrap (`MG-01`–`MG-04`) and cost governance (`GW-08`)

Execute once on `dawr-staging`, verify end-to-end, then repeat identically on `dawr-prod` (greenfield launch per `TR-13`; zero seed documents required per `DATABASE.md` Starting data):

1. **`MG-01` — Regional Database & Project Hardening (`TR-20`, `SC-01`):**
   - Create `Cloud Firestore` in Native mode strictly in **`europe-west3` (Frankfurt)** — verify the region string twice because it is irreversible after creation.
   - Enable `Firebase Auth` providers (Email + Password, Google Sign-In), **Email Enumeration Protection**, and the server-side **8-character Password Policy** (`SC-01`).
   - Configure **Google Cloud Billing budget alerts at `$1` and `$5` per month** routed to both developers (`TR-20`, `TR-23`).
2. **`MG-02` — `Access Rules` & Composite Indexes (`SC-05`, `DATABASE.md`):**
   - Deploy `firebase/firestore.rules` and `firebase/firestore.indexes.json` (all 16 composite indexes: `QR-06`, `QR-08`, `QR-09`, `QR-13`–`QR-15`, `QR-21`–`QR-23`, `QR-25`, `QR-30`, `QR-31`, `QR-35`–`QR-38`) **before** any Cloud Function is live:
     ```bash
     firebase use <staging|prod>
     firebase deploy --only firestore:rules,firestore:indexes
     ```
3. **`MG-03` — IAM Service Accounts, `Secret Manager`, Cloud Functions 2nd Gen, `Cloud Tasks`, `Cloud Scheduler` & Artifact Registry (`SC-07`, `SC-08`, `TR-20`):**
   - Provision the three custom service accounts (`dawr-cmd-sa`, `dawr-worker-sa`, `dawr-invoker-sa`) with the exact least-privilege IAM roles in [SECURITY.md](SECURITY.md) `SC-07` (never use the default Compute Engine SA).
   - Create `Secret Manager` secret `gmail-smtp-config` with **user-managed single-region replication in `europe-west3`** (`AD-15`, `SC-08`; 1 active version per env = 2 of 6 free billing-account versions) and grant `roles/secretmanager.secretAccessor` strictly on that secret to `dawr-cmd-sa`.
   - Configure the **Google Cloud Artifact Registry cleanup policy** on `gcf-artifacts` in `europe-west3` to keep at most **3 most recent image versions** per function (`keepCount: 3`, `TR-20`), preventing container-image storage creep past the 0.5 GB free tier.
   - Build and deploy Cloud Functions 2nd Gen (`Command API`, `Timer Worker` `EV-01`, `Maintenance Scheduler` `EV-02`) with `maxInstances` caps (`10`/`2`/`1`, `SC-12`) and `dawr-invoker-sa` OIDC-only ingress on `EV-01`/`EV-02` (`allUsers` denied):
     ```bash
     cd functions && npm ci && npm run lint && npm run build
     cd .. && firebase deploy --only functions
     ```
   - Verify `Cloud Tasks` queue `autoSkipGraceTimer` (`europe-west3`) and exactly **1** hourly `Cloud Scheduler` job (`0 * * * *`, `Africa/Cairo`, `AD-03`) per environment (totaling 2 of 3 free billing-account jobs across `staging` + `prod`), and verify unauthenticated `curl` against `EV-01` and `EV-02` URLs returns `403` (`SC-07`).
   - Configure `Cloud Monitoring` log-based alerts for `TR-23` (Cloud Functions error rate > 1%, `EV-02` midnight reset failure, `EXT-03` Gmail SMTP errors) and `Crashlytics` velocity alerts (`NFR-06`), notifying both developers.
4. **`MG-04` — `Firebase Remote Config` (`API-31`), `Privacy Site` (`Firebase Hosting`) & `App Check` (`SC-13`, `SC-15`):**
   - Publish initial `API-31` Remote Config defaults (`maintenance_enabled: false`, bilingual notices, `min_supported_build_number: 1`, `update_download_url: "https://github.com/alisameh05/Dawr/releases/latest"`).
   - Deploy `Privacy Site` (`/q/*` fallback page and bilingual Privacy Policy with `SC-15` headers):
     ```bash
     firebase deploy --only hosting
     ```
   - Verify all `SC-15` HTTP response headers via `curl -I https://<host>/q/TEST01` and `curl -I https://<host>/privacy`.
   - Register the release `.jks` SHA-256 fingerprint in **Play Integrity `Firebase App Check`** (`AD-14`): run in **monitor mode** for M1 (`G-01`) and switch to **enforced** on `Command API` + `Cloud Firestore` only after meeting the `SC-13` cutover gate at M2 (`G-02`).

### Pre-release `Backup CLI` snapshot gate (`GW-09`)

Before **every** `dawr-prod` backend deployment (`TR-21`, `AD-10`, `SC-09`), Ali executes the pre-release backup gate from a 2FA workstation:

1. Authenticate with short-lived ADC (zero static SA JSON keys): `gcloud auth application-default login`.
2. Run `scripts/backup/` targeting `dawr-prod`, supplying the `prod` high-entropy passphrase (≥ 24 chars from password manager via hidden stdin prompt) to export all 15 collections (`DB-01`–`DB-15`) into an encrypted archive (`scrypt` + `AES-256-GCM`) stored **outside the Git working tree** (e.g., `~/dawr-backups/prod/dawr-prod-<YYYYMMDD-HHMMZ>-pre-vX.Y.Z.bak.enc`).
3. Compute the archive's integrity hash (`sha256sum`) and record **only** the timestamped filename and SHA-256 receipt in the Release PR / Gate Issue checklist — **never** commit or upload the archive or passphrase to GitHub.
4. Enforce the `SC-09` retention cap immediately after release verification: permanently delete encrypted archives older than **30 days** or beyond the **3 most recent** production snapshots.
5. **Atomic production backend deploy:** Once the backup receipt is logged, deploy the tested release unit from clean `main`:
   ```bash
   git checkout main && git pull origin main
   firebase use prod
   firebase deploy --only firestore:rules,firestore:indexes,functions,hosting
   ```
   *(If `firestore.indexes.json` adds a new composite index required by new function/client code, deploy `firestore:indexes` first and wait until index build status is `READY` in Firebase Console before deploying `functions`.)*

## Android release versioning, signing, tagging, and distribution (`GW-10`)

### Versioning & Git tagging rules

- **`pubspec.yaml` format:** `version: <MAJOR>.<MINOR>.<PATCH>+<BUILD_NUMBER>` (`versionName` + monotonic integer `versionCode`).
  - **Milestone 1 Pilot (`G-01`):** Starts at **`0.1.0+1`**. Pilot bug fixes increment patch and build (`0.1.1+2`, `0.1.2+3`, ...).
  - **Milestone 2 Public Android v1 (`G-02`):** Promotes to **`1.0.0+<N>`** (continuing monotonic `versionCode` without ever resetting or reusing a prior `versionCode`).
  - **Staging RC builds:** Increment `versionCode` by `+1` for every distributed `staging` APK (e.g., `0.1.0-rc.1+1` or `1.0.0-rc.1+8`) so Android devices upgrade cleanly over prior staging builds without uninstalling, and `API-31` `min_supported_build_number` comparisons remain unambiguous.
- **Version bump timing:** Bump `pubspec.yaml` in the final commit on `develop` (or `hotfix/*`) **before** merging the Release/Hotfix PR into `main`, so the merged commit on `main` and its annotated Git tag always match `pubspec.yaml` verbatim.
- **Annotated Git tags:** Immediately after a `dawr-prod` backend deploy and APK release succeed, tag the merge commit on `main`:
  ```bash
  git tag -a v0.1.0 -m "DAWR v0.1.0 (build 1) — Milestone 1 Android P0 Pilot"
  git push origin v0.1.0
  ```

### Local signed APK build, Crashlytics symbols & dual distribution (`SC-14`, `NFR-06`)

Executed locally on Ali's 2FA workstation using the separate `prod` `.jks` keystore (`staging` uses a distinct `staging` `.jks`; both `.jks` and `app/android/key.properties` remain gitignored per `GW-06`):

1. **Verify clean `main` checkout & Android hardening flags (`SC-14`):** Confirm `android:allowBackup="false"`, `android:fullBackupContent="false"`, `android:usesCleartextTraffic="false"` (release manifest), R8 shrinking (`minifyEnabled true`, `shrinkResources true`), and `prod` `google-services.json` / flavor config.
2. **Build obfuscated release APK with split debug symbols:**
   ```bash
   cd app
   flutter clean && flutter pub get
   flutter build apk --release --obfuscate --split-debug-info=build/symbols
   ```
3. **Upload Dart & R8 mapping symbols to `Firebase Crashlytics` (`NFR-06`):** Upload `build/symbols` (and R8 `mapping.txt` via Gradle Crashlytics plugin) so production stack traces deobfuscate cleanly; keep `build/symbols` out of Git (`GW-06`).
4. **Generate `SHA256SUMS.txt` (`SC-14`, `TH-11`):** Rename output to `dawr-vX.Y.Z-buildN-release.apk` and generate its SHA-256 digest file (`sha256sum dawr-vX.Y.Z-buildN-release.apk > SHA256SUMS.txt`).
5. **Verify APK signature & metadata:** Inspect with `apksigner verify --print-certs` confirming the SHA-256 fingerprint matches the `dawr-prod` Play Integrity App Check registration (`SC-13`, `AD-14`).
6. **Publish to dual zero-cost distribution channels (`TRD Outside services`):**
   - **Firebase App Distribution (pilot testers & update alerts):** Upload signed APK with bilingual release notes to the `pilot-testers` group via `firebase appdistribution:distribute`.
   - **GitHub Releases (public download & `API-31` `update_download_url` target):** Create release `vX.Y.Z` via `gh release create vX.Y.Z dawr-vX.Y.Z-buildN-release.apk SHA256SUMS.txt` with concise bilingual (Arabic/English) changelog and sideload verification instructions (`TRD Risks`). Mark M1 pilot releases (`v0.1.x`) as **Pre-release** until M2 `v1.0.0` becomes **Latest** (or mark latest active pilot as Latest if `API-31` points to `/releases/latest`).

## Rapid rollback runbooks (`RB-01`–`RB-05`, `≤ 15 minutes` per `TR-21`)

All production rollbacks follow a **two-tier protocol** guaranteeing containment within **`≤ 15 minutes`** without data loss (`TR-21`, `SC-16`), and align with `TR-23` developer response windows (**≤ 4 hours** during **08:00–22:00 `Africa/Cairo`**, **≤ 24 hours** overnight).

| ID | Target Surface | Tier 1 Containment (Target Time) | Tier 2 Git & State Resync | Data Loss Risk |
|---|---|---|---|---|
| `RB-01` | Cloud Functions 2nd Gen (`Command API`, `Timer Worker`, `Maintenance Scheduler`) | Instant Cloud Run traffic shift to prior Artifact Registry revision (`< 3 min`) | `git revert` PR → `main` + `firebase deploy --only functions` + back-merge `main` → `develop` | None (Firestore state preserved) |
| `RB-02` | `Cloud Firestore` `Access Rules` (`firebase/firestore.rules`) | Checkout last known-good tag `vX.Y.Z` + `firebase deploy --only firestore:rules` (`< 2 min`) | `git revert` PR → `main` + add regression test to `G-01` rules suite + back-merge | None |
| `RB-03` | `Cloud Firestore` Composite Indexes (`firebase/firestore.indexes.json`) | Keep additive indexes live (zero impact); revert accidental index removal via `firebase deploy --only firestore:indexes` (`< 5 min`) | `git revert` PR → `main` + enforce additive-only index rule | None |
| `RB-04` | `Privacy Site` (`Firebase Hosting` `/q/*` & Privacy Policy) | `firebase hosting:rollback` or Firebase Console Hosting Release History revert (`< 2 min`) | `curl -I` `SC-15` header verification + `git revert` PR → `main` + back-merge | None |
| `RB-05` | Client Emergency Kill-Switch & Broken APK Block (`API-31` `Firebase Remote Config`) | Publish `maintenance_enabled: true` or raise `min_supported_build_number` in Firebase Console (`< 2 min`; active within 15-min `prod` fetch interval) | Ship patched APK (`GW-10`), publish updated `update_download_url`, disable maintenance flag | None (stops corrupt writes immediately) |

---

### `RB-01`: Cloud Functions 2nd Gen rollback (`Command API`, `EV-01`, `EV-02`)

**When to use:** Post-deploy Cloud Functions error rate exceeds `1%` (`TR-23`), a Callable introduces state/transaction errors (`TR-03`), or `EV-01`/`EV-02` fails.

1. **Tier 1 — Instant Cloud Run traffic shift (`< 3 min`):**
   - Cloud Functions 2nd Gen services run as Cloud Run services in `europe-west3`, and `TR-20`'s Artifact Registry cleanup policy (`GW-08`) retains up to **3** recent container image versions.
   - List revisions for the faulty function (`<service-name>`):
     ```bash
     gcloud run revisions list --service=<service-name> --region=europe-west3 --project=dawr-prod
     ```
   - Shift 100% of traffic immediately to the previous known-good revision `<prev-rev>`:
     ```bash
     gcloud run services update-traffic <service-name> --to-revisions=<prev-rev>=100 --region=europe-west3 --project=dawr-prod
     ```
   - Verify error rate drops in Cloud Monitoring and run a smoke check on the affected Callable. *(Do not push > 2 broken redeploys in a row before checking Artifact Registry, or the 3-version cleanup policy could prune the last known-good image.)*
2. **Tier 2 — Resync Git & Firebase CLI (`within 15–30 min`):**
   - Create a `hotfix/revert-<release>` branch from `main`, run `git revert -m 1 <bad-merge-sha>` (or revert specific commits), pass full CI (`GW-05`), merge into `main`, and run `firebase deploy --only functions` so Firebase CLI state matches Cloud Run and Git.
   - Back-merge `main` → `develop` and add a failing-first regression test in the Emulator suite before re-attempting the feature.

### `RB-02`: `Cloud Firestore` `Access Rules` rollback (`firebase/firestore.rules`)

**When to use:** A deployed rules change causes unexpected `permission-denied` errors for valid callers or opens an unintended read path (`SC-05`, `TH-02`).

1. **Immediate containment (`< 2 min`):**
   - If an overly permissive read path was exposed, engage `RB-05` (`maintenance_enabled: true`) only if needed while reverting rules immediately.
   - Check out the last known-good production tag in a clean worktree or temporary checkout and deploy rules directly:
     ```bash
     git checkout v<last-good-tag> -- firebase/firestore.rules
     firebase use prod
     firebase deploy --only firestore:rules
     ```
   - *(Alternative: revert to the prior Rules release directly in Firebase Console → Firestore → Rules → Releases in < 30 seconds.)*
2. **Resync & hardening:** Open a `hotfix/revert-rules` PR into `main`, back-merge into `develop`, audit Cloud Monitoring logs if a security leak occurred (`SECURITY.md` Incident Response), and add positive/negative `@firebase/rules-unit-testing` assertions covering the regression (`G-01`).

### `RB-03`: `Cloud Firestore` composite indexes rollback (`firebase/firestore.indexes.json`)

**Policy (zero-downtime additive-only rule):** Never remove an existing composite index in the same release that stops querying it. Remove unused indexes only in a follow-up cleanup PR after all older APK builds using that query are blocked by `API-31` `min_supported_build_number`.

1. **If a release accidentally dropped an active index (causing `FAILED_PRECONDITION` query errors):**
   - Restore `firebase/firestore.indexes.json` from `v<last-good-tag>` and run `firebase deploy --only firestore:indexes` immediately (`< 5 min`; small v1 collections rebuild in seconds to a few minutes).
2. **If a release added a new composite index and backend code is rolled back (`RB-01`):**
   - Leave the newly added composite index in place — extra indexes are harmless to prior code versions and incur negligible storage overhead at `NFR-01` scale.

### `RB-04`: `Privacy Site` (`Firebase Hosting`) rollback

**When to use:** Broken HTML/CSS, broken `/q/*` download landing page, or missing `SC-15` HTTP security headers.

1. **Tier 1 — Instant Hosting rollback (`< 2 min`):**
   - Revert immediately to the previous live release in Firebase Console → Hosting → Release history → **Rollback** (or run `firebase hosting:clone` / checkout `v<last-good-tag>` + `firebase deploy --only hosting`).
   - Confirm headers with `curl -I https://dawr-prod.web.app/q/TEST01` (`Referrer-Policy: no-referrer`, `X-Robots-Tag: noindex, nofollow, noarchive`, HSTS, CSP per `SC-15`).
2. **Tier 2 — Git resync:** Merge a `git revert` PR to `main` and back-merge to `develop`.

### `RB-05`: Emergency kill-switch & forced APK update (`API-31` `Firebase Remote Config`)

**When to use:** Critical client-side crash (`NFR-06`), active Firestore data-corruption bug, denial-of-wallet abuse spike threatening `$1`/`$5` billing alerts (`TR-20`, `TH-09`), or compromised `.jks` keystore (`TH-10`, `SC-16`).

1. **Engage maintenance notice (`< 2 min`):**
   - In Firebase Console → Remote Config (`dawr-prod`), set `maintenance_enabled = true` (verifying localized `maintenance_message_ar` and `maintenance_message_en`) and click **Publish changes**.
   - Active clients fetch the updated flag within the 15-minute `prod` `minimumFetchInterval` (or immediately on cold launch past the interval, `API-31`), displaying the blocking maintenance screen without waiting on app store review (`TR-22`).
2. **Force-block a broken or compromised APK build (`< 2 min`):**
   - Once a patched APK (`versionCode = N`) is published (`GW-10`), update `min_supported_build_number = N` and verify `update_download_url` in Remote Config, then publish. Every client with `versionCode < N` is blocked on launch and directed to download the patched APK (`API-31`, `SC-16`).
3. **Severe data-corruption restore (`NFR-08`, RTO ≤ 4 hours):**
   - Keep `maintenance_enabled = true` during recovery, verify the target encrypted `Backup CLI` snapshot (`GW-09`) via `scripts/backup/` tamper/passphrase check, restore collections in 400-doc batches onto `dawr-prod` (after confirming recovery steps on `dawr-staging` if time permits), run smoke tests, then set `maintenance_enabled = false`.

## Release gate sign-off (`G-01` / `G-02`) and breaking Callable retirement (`GW-11`–`GW-12`)

### Gate sign-off procedure & evidence storage (`GW-11`)

Every production release follows the **Planned Maintenance Window** of **`02:00–05:00 Africa/Cairo`** (`NFR-07`) whenever a release carries elevated operational risk (such as M2 App Check enforcement cutover or breaking backend changes); zero-downtime additive releases may deploy outside peak daytime queue hours after `staging` verification.

Sign-off evidence is split cleanly across three GitHub surfaces (never committing raw PII, `.env` files, or backup archives to the public repository):

1. **Dedicated Gate Issue (`G-01` or `G-02`, labeled `ready-for-human`):** Created before the milestone release, holding the verifiable checklist and linked evidence:
   - Passing **Full Unfiltered CI** run URL on the Release PR (`GW-05`).
   - Real-device Android QA checklist with tested device models, Android OS versions (`TR-17`), APK `versionName+versionCode`, and measured results for `NFR-02` (≤ 2s sync), `NFR-03` (≤ 3s join), `NFR-04` (≤ 5s push dispatch), `NFR-05` (± 15s Auto-Skip), `NFR-06` (0 pilot crashes), `TR-18` (Arabic RTL / English LTR), and `TR-19` (WCAG AA & font scaling).
   - Infrastructure & security verification checkmarks: `MG-01`–`MG-04` complete, `dawr-cmd-sa`/`dawr-worker-sa`/`dawr-invoker-sa` verified (`SC-07`), Artifact Registry `keepCount: 3` & `$1`/`$5` billing alerts verified (`TR-20`), `gmail-smtp-config` active versions ≤ 2 (`SC-08`), `SC-15` headers verified (`curl -I`), and `Backup CLI` pre-release archive filename + SHA-256 receipt (`GW-09`).
   - **Additional `G-02` mandatory items:** `NFR-01` staging load-test report, `NFR-08` timed `dawr-staging` encrypted export-and-restore drill log (within 4-hour RTO), live bilingual `Privacy Site` Privacy Policy URL check (`TR-16`, including 30-day backup retention disclosure per `SC-09`), `SC-13` Play Integrity App Check cutover verification (≥ 95% pilot verified traffic, zero debug tokens in `prod`, `min_supported_build_number` bumped, real GMS vs. re-signed APK test), manual AppSec IDOR/`jadx` checklist (`SECURITY.md` `G-02`), and pilot `Crashlytics` telemetry snapshot (`NFR-06`).
   - Explicit sign-off comments from **both Engineering Lead (Ali) and Co-developer** before closing the Gate Issue (`TRD.md` Release Gates).
2. **Release PR (`develop` → `main`):** Links `Part of #<gate-issue>`, records the `GW-09` pre-release backup receipt placeholder/confirmation, and requires **both Ali and Co-developer** review/sign-off on `G-01`/`G-02` releases (1 peer review on routine post-gate patch releases).
3. **Public `GitHub Release` (`vX.Y.Z`):** Publishes concise bilingual changelog, build ID (`versionName+versionCode`), signed APK asset, and `SHA256SUMS.txt` (`SC-14`).

### Breaking Callable retirement & additive schema rollout (`GW-12`)

Implements [API.md](API.md) Versioning and compatibility and [DATABASE.md](DATABASE.md) Migrations across Git and release cycles:

1. **Additive-first changes (no version bump required):**
   - Adding optional Callable request fields, new response/Firestore fields (ignored by existing clients), new `errorCode`s, or new composite indexes (`RB-03`) ships in one release: deploy `firestore:indexes` → `functions` → `Mobile App` APK.
2. **Breaking Callable replacement (`<name>V2` side-by-side workflow):**
   - **Phase 1 — Introduce `<name>V2`:** Implement and deploy the new Callable `<name>V2` alongside the existing `<name>` in `functions/` while keeping `<name>` 100% functional for already-installed APKs.
   - **Phase 2 — Migrate client:** Update `Mobile App` on `develop` to call `<name>V2`, bump `versionName+versionCode` (`GW-10`), and release the new APK (`vX.Y.Z`, build `N`).
   - **Phase 3 — Wait or enforce floor:** Keep the legacy `<name>` Callable deployed and monitored for at least **30 calendar days**, **OR** raise `API-31` `min_supported_build_number = N` in `Firebase Remote Config` so all older APK builds calling `<name>` are blocked on startup.
   - **Phase 4 — Retire legacy Callable:** Confirm zero production invocations of `<name>` in Cloud Monitoring over 24 hours, open a dedicated cleanup PR removing `<name>` from `functions/` (and deleting any retired Cloud Run service), document the removal in [API.md](API.md) `Removed operations`, and remove any obsolete Firestore fields/indexes only after zero active builds reference them.

## Coverage

Every workflow, CI/CD, governance, deployment, backup, and rollback `TR` and `NFR` from [TRD.md](TRD.md):

| TR / NFR | Workflow Rules & Runbooks | Verified By | State |
|---|---|---|---|
| `TR-01`–`TR-09`, `TR-11`, `TR-12`, `TR-14`, `TR-15` | `GW-03` (mandatory review on runtime/rules/security PRs), `GW-05` (`functions-emulator-ci` & `app-ci` automated unit, integration, and 6-persona `Access Rules` suites) | `G-01`, `G-02` | Met |
| `TR-10` | `GW-05` (P1 Analytics/History/Reviews/Recall Emulator & unit tests), `GW-11` (`G-02` gate sign-off) | `G-02` | Met |
| `TR-13` | `GW-08` (greenfield `MG-01`–`MG-04` bootstrap with zero legacy data import) | `G-01` | Met |
| `TR-16` | `GW-02` (public repo), `GW-05` (`hosting-ci` `SC-15` header checks), `GW-08` (`MG-04` Privacy Site & App Check registration), `GW-10` (`.jks` SHA-256 verification), `GW-11` (`G-02` App Check cutover & Privacy Policy URL sign-off) | `G-01`, `G-02` | Met |
| `TR-17`, `TR-18`, `TR-19` | `GW-05` (`app-ci` `dart analyze`, RTL/unit tests, Android APK compile check), `GW-11` (`G-01`/`G-02` real-device Android phone/tablet, RTL & accessibility QA checklist) | `G-01`, `G-02` | Met |
| `TR-20` | `GW-02` & `GW-05` ($0 public-repo Linux CI), `GW-08` (`europe-west3` verification, Artifact Registry `keepCount: 3`, `$1`/`$5` billing alerts, 1 Scheduler job/env, 1 SMTP secret version/env), `GW-09` (local `Backup CLI` avoiding `europe-west3` GCS) | `G-01`, `G-02` | Met |
| `TR-21` | `GW-01` & `GW-03` (linear squashed `develop` + non-squashed `main` tags), `GW-09` (mandatory pre-release `Backup CLI` snapshot), `RB-01`–`RB-05` (≤ 15-minute two-tier rollback runbooks) | `G-01`, `G-02` | Met |
| `TR-22` | `GW-08` (`MG-04` Remote Config defaults), `GW-10` (monotonic `versionCode`), `GW-12` (`min_supported_build_number` retirement floor), `RB-05` (Remote Config kill-switch & forced update) | `G-01`, `G-02` | Met |
| `TR-23` | `GW-07` (`SC-08` two-developer Console observability), `GW-08` (`MG-03` Cloud Monitoring & Crashlytics alert setup), `RB-01`–`RB-05` (`TR-23` response windows) | `G-01`, `G-02` | Met |
| `NFR-01`–`NFR-05` | `GW-05` (automated Emulator checks), `GW-07` (`dawr-staging` verification stage), `GW-11` (`G-01`/`G-02` Gate Issue timing & load-test evidence) | `G-01`, `G-02` | Met |
| `NFR-06` | `GW-05` (`app-ci` static analysis & tests), `GW-10` (Crashlytics symbol upload on every release), `GW-11` (0 pilot crashes & telemetry sign-off), `RB-05` (broken APK block) | `G-01`, `G-02` | Met |
| `NFR-07` | `GW-01` (`main`/`develop` isolation), `GW-11` (`02:00–05:00 Africa/Cairo` planned maintenance window), `RB-01`–`RB-05` (rapid rollback) | `G-01`, `G-02` | Met |
| `NFR-08` | `GW-05` (`backup-cli-ci` encryption/tamper tests), `GW-09` (pre-release encrypted `Backup CLI` snapshots), `GW-11` (`G-02` timed `dawr-staging` restore drill ≤ 4h RTO), `RB-05` (maintenance-gated restore) | `G-02` | Met |

## Risks and operational trade-offs

| Risk or Trade-off | Impact | Mitigation | Owner |
|---|---|---|---|
| Public repository (`alisameh05/Dawr`) exposes any accidentally committed secret or backup immediately | Credential hijack, SMTP abuse, or PII leak (`TH-10`, `TH-12`) | Enforce 4-layer guard (`GW-06`: `.gitignore`, GitHub Push Protection, CI `gitleaks`, `forbidden-files`); store `.jks` and encrypted backups strictly outside the Git clone | Engineering Lead (Ali) |
| Manual local 2FA ADC releases (`GW-07`) depend on Ali's workstation for `dawr-prod` | Temporary release delay if Ali is unavailable during an urgent incident | Co-developer holds an encrypted offline recovery copy of `prod` `.jks` (`SC-14`) and least-privilege `dawr-prod` deployer/viewer IAM (`SC-08`) to execute `RB-01`/`RB-02`/`RB-04`/`RB-05` emergency rollbacks | Engineering Lead (Ali) & Co-developer |
| Artifact Registry `keepCount: 3` (`TR-20`, `GW-08`) prunes older container images after repeated rapid deploys | Multiple consecutive broken deploys could push the last known-good image out of Cloud Run instant rollback (`RB-01`) | Never redeploy blindly > 2 times during an incident; shift traffic back immediately (`RB-01` Tier 1) and reproduce locally on Emulator / `dawr-staging` first | Engineering Lead (Ali) |
| Skipping `main` → `develop` back-merge after a `hotfix/*` (`GW-01`) | Next Release PR from `develop` reintroduces the production bug | Make `main` → `develop` merge commit the mandatory final checkbox on every Hotfix PR template (`GW-03`) | Co-developer |
| Skipping the manual `GW-09` `Backup CLI` snapshot under release pressure | Stale restore point during a severe incident (`NFR-08`) | Gate every Release PR on logging the timestamped archive filename + SHA-256 receipt (`GW-09`, `GW-11`) before running `firebase use prod` | Engineering Lead (Ali) |

## Open questions

None — all v1 Git, CI/CD, deployment, release, and rollback decisions are settled. (Automated keyless GCP Workload Identity Federation deploys for `dawr-staging` remain an optional post-v1 enhancement under `GW-07`.)

## Related documents

- [PRD.md](PRD.md)
- [TRD.md](TRD.md)
- [ARCHITECTURE.md](ARCHITECTURE.md)
- [API.md](API.md)
- [DATABASE.md](DATABASE.md)
- [SECURITY.md](SECURITY.md)
- [AGENTS.md](../AGENTS.md)

*(No `DOCKER.md` is planned: DAWR runs on serverless Firebase services and the local Firebase Emulator Suite without custom application containers.)*

## Change log

| Version | Date | Change |
|---|---|---|
| 1.0 | 2026-12-17 | Initial Git workflow, CI/CD, release governance, and rollback specification created from PRD.md, TRD.md v1.0, ARCHITECTURE.md v1.0, API.md v1.2, DATABASE.md v1.1, SECURITY.md v1.0, and AGENTS.md following two-round workflow interview |
