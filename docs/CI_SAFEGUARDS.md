# Repository Safeguards and CI Pre-Gate Checks (`GW-01`, `GW-04`–`GW-06`, `SC-08`)

This document describes the repository-wide safeguards implemented in [`.gitignore`](../.gitignore), [`scripts/ci/`](../scripts/ci), and [`.github/workflows/ci.yml`](../.github/workflows/ci.yml). They run on standard `ubuntu-latest` runners with minimal read-only permissions, zero deployment or signing secrets, and no package-path exclusions—so documentation-only PRs still receive the applicable checks.

## Named Checks

| Job ID | Triggers | Minimum Permissions | Enforces |
| --- | --- | --- | --- |
| `pr-meta` | `pull_request` (`develop`, `main`; `opened`, `edited`, `synchronize`, `reopened`) | `contents: read`, `pull-requests: read` | `GW-04` Conventional Commit PR titles (`<= 72` chars, lowercase summary, no trailing period, allowed types/scopes) and `GW-01` `main` source restriction (`develop` or `hotfix/*` from the intended repository) |
| `secret-scan` | `pull_request` & `push` (`develop`, `main`), `workflow_dispatch` | `contents: read`, `pull-requests: read` | `GW-06` / `SC-08` Gitleaks scan with `fetch-depth: 0` (commit range on PR/push; full history on `workflow_dispatch`) plus isolated synthetic-fixture verification |
| `forbidden-files` | `pull_request` & `push` (`develop`, `main`), `workflow_dispatch` | `contents: read` | `GW-06` tracked-file path guard independent of `.gitignore` (rejects `.env*` except `.env.example`, `.jks`/`.keystore`, `key.properties`, service-account JSON, `build/symbols/**`, backup dirs/JSON/encrypted snapshots, `.firebase/`/debug logs, generated build output) |

## Reproducing Checks Locally

All local checks require only Git and Node.js 22+ (plus `gitleaks` on `PATH` or `GITLEAKS_BIN` for secret scanning).

1. **Verify `.gitignore` coverage (protected paths vs. trackable project files):**
   ```bash
   node --test tests/ci/gitignore.test.mjs
   ```
   You can also probe any individual path with:
   ```bash
   git check-ignore -v <path>
   ```

2. **Run `forbidden-files` and its disposable Git fixture tests:**
   ```bash
   node --test tests/ci/forbidden-files.test.mjs
   node scripts/ci/check-forbidden-files.mjs
   ```

3. **Run `pr-meta` validation tests or test a specific PR title/source:**
   ```bash
   node --test tests/ci/pr-meta.test.mjs
   PR_TITLE="chore(ci): add repository safeguards" \
   PR_BASE_REF="develop" \
   PR_HEAD_REF="chore/7-repository-safeguards" \
   PR_HEAD_REPO="alisameh05/Dawr" \
   PR_BASE_REPO="alisameh05/Dawr" \
   node scripts/ci/check-pr-meta.mjs
   ```
   On Windows PowerShell 5.1:
   ```powershell
   $env:PR_TITLE = 'chore(ci): add repository safeguards'
   $env:PR_BASE_REF = 'develop'
   $env:PR_HEAD_REF = 'chore/7-repository-safeguards'
   $env:PR_HEAD_REPO = 'alisameh05/Dawr'
   $env:PR_BASE_REPO = 'alisameh05/Dawr'
   node scripts/ci/check-pr-meta.mjs
   ```

4. **Run `secret-scan` with Gitleaks (full repo + isolated synthetic fixture):**
   ```bash
   gitleaks detect --source . --redact --no-banner --exit-code 2
   REQUIRE_GITLEAKS=1 node --test tests/ci/secret-scan.test.mjs
   ```

## Interpreting Failures

- **`forbidden-files` failure:** Prints each offending tracked path and rule ID without printing file contents. Unstage or untrack accidental files with `git rm --cached <path>`. If a credential or keystore was committed, rotate/revoke it immediately before rewriting Git history (`GW-06`). Verify `.env.example`, `google-services.json`, `firebase.json`, `.firebaserc`, `package-lock.json`, `pubspec.lock`, and Gradle wrapper files remain tracked.
- **`secret-scan` failure:** Gitleaks exits with code `2` when secret-like material is found in the commit diff or history (`workflow_dispatch` full scan). Treat any leaked credential as compromised: revoke/rotate it first (`GW-06`, `SC-08`), then purge it from the branch before re-running.
- **`pr-meta` failure:**
  - *Title error:* Update the PR title to `<type>(<scope>): <lowercase summary>` or `<type>: <lowercase summary>`, at most 72 characters, no trailing period, using allowed types (`feat`, `fix`, `docs`, `chore`, `refactor`, `test`, `ci`, `build`, `perf`, `revert`) and optional scopes (`app`, `functions`, `rules`, `hosting`, `backup`, `ci`, `docs`, `release`). Editing the PR title automatically re-triggers `pr-meta` via the `edited` event type.
  - *Source error on `main`:* PRs targeting `main` only accept `develop` or `hotfix/*` from the same repository (`head.repo.full_name === base.repo.full_name`). Retarget feature/fix/chore PRs to `develop`.

## Integrating into `ci-gate` (`GW-05`)

The later `ci-gate` aggregator job in `.github/workflows/ci.yml` should:

1. Preserve `pr-meta`, `secret-scan`, and `forbidden-files` in `.github/workflows/ci.yml` with their original `pull_request`, `push`, and `workflow_dispatch` triggers (without adding path filters to those three jobs).
2. Add `pr-meta`, `secret-scan`, and `forbidden-files` to `ci-gate.needs` alongside the path-filtered package CI jobs.
3. Run `ci-gate` with `if: always() && github.event_name == 'pull_request'` and require all three safeguard results to equal `'success'`:
   - `needs.pr-meta.result == 'success'`
   - `needs.secret-scan.result == 'success'`
   - `needs.forbidden-files.result == 'success'`
   Unlike path-filtered package jobs, a `'skipped'`, `'failure'`, or `'cancelled'` result on any of these three checks must fail `ci-gate`.
