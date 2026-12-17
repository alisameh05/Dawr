# DAWR (دور)

Dawr is a bilingual virtual queue app for Egyptian venues. Customers join by QR or six-character code and follow a live Ticket. Staff serve Customers and walk-ins in one Queue. Admins manage their Organization, Team, Queues, Analytics and private Reviews. The v1 implementation targets Flutter **Android**, Arabic RTL and English LTR.

## Start here

1. Check `git status --short --branch`, the current checkout and any local changes. Preserve unrelated work. Verify which packages, scripts and workflows exist before using them. The design documents describe the target system, including work that may still be pending.
2. Match the requested task to its scope. For planning, use [the implementation guide](docs/IMPLEMENTATION_GUIDE.md) to find the relevant SPEC, dependencies and exclusions. For implementation, read the GitHub ticket, comments, parent spec and open blockers. Work within the ticket's acceptance criteria. A request to write a spec or split tickets ends with those deliverables.
3. Read the relevant contract sections below, following the requirement IDs in the ticket. Check [domain guidance](docs/agents/domain.md) for the single-context glossary and relevant ADRs when present. If a discrepancy changes behavior, call it out and resolve it before coding the affected part.
4. Identify the smallest user-visible or developer-verifiable outcome. Add a failing behavior test where practical, implement the change, then run the relevant checks. Keep concurrent work in separate areas and coordinate edits to shared configuration and entry points.

## GitHub and ticket selection

Use `gh` for [alisameh05/Dawr](https://github.com/alisameh05/Dawr). Follow [issue tracker operations](docs/agents/issue-tracker.md) for specs, sub-issues, dependencies and closure. Check [triage labels](docs/agents/triage-labels.md) before assigning or changing a label.

- To inspect a ticket, replace `<n>` in `gh issue view <n> --repo alisameh05/Dawr --json title,state,body,comments,labels,assignees,parent,subIssues,blockedBy`.
- When choosing work, prefer an open, unassigned `ready-for-agent` child with no **open** blockers. Check the parent for shared prerequisites. Closed blockers can still appear in the response. A label alone does not establish readiness.
- For new work, use `to-spec` for a parent spec and `to-tickets` for independently testable children. Confirm the proposed breakdown before publishing tickets. Use native GitHub parent and blocking links. Keep the parent open while delivering individual children.
- On this Windows host, run each `gh` command directly in its own `exec_command` call with `sandbox_permissions: "require_escalated"` from the first attempt. The offline sandbox cannot access the signed-in CLI or GitHub. Report the actual outside-sandbox error if it fails. Never print tokens, copy credentials into the checkout or refresh authentication because of a sandbox denial.

## Which documents to read

| When working on | Read for |
| --- | --- |
| Roles, user journeys, priorities and acceptance | [PRD](docs/PRD.md) for R and NFR requirements, [TRD](docs/TRD.md) for technical constraints and quotas |
| Package boundaries, data flow, workers or integrations | [Architecture](docs/ARCHITECTURE.md) for AD decisions, especially AD-11 for imports |
| Commands, reads, errors, retries, events or fake repositories | [API](docs/API.md) for API, EV and EXT contracts and [Database](docs/DATABASE.md) for DB records, DR invariants and QR queries |
| Authentication, authorization, privacy, logging, Hosting or backups | [Security](docs/SECURITY.md) for SC controls and the get/list access matrix |
| Flutter screens, themes and accessibility | [Design](docs/DESIGN.md) for visual decisions and the relevant PRD flow for behavior |
| Branches, CI, reviews, release or rollback | [Git workflow](docs/GIT_WORKFLOW.md) for GW rules, job selection and human responsibilities |

For a shared field, error code or query change, update the owning contract first in a separate PR. Keep the backend, Access Rules, Flutter models and fakes aligned.

## Implementation boundaries

- **Foundation (1.1–1.3).** Scaffold and CI unlock the other tracks. Firestore rules and indexes belong to `firebase/`, static pages to `hosting/` and the encrypted CLI to `scripts/backup/`. The public QR fallback is a static page with no scripts, tracking or browser-side Queue operations.
- **Backend (2.1–2.3).** Use Node.js 22 and strict TypeScript in `functions/`. Keep shared logic pure. Integrations may depend internally only on shared logic and cannot write domain state. Callable Functions authorize mutations on the server. Preserve transactional invariants, retry idempotency and live Organization membership checks. Use `europe-west3` for Firebase services and `Africa/Cairo` for business-day boundaries.
- **Flutter (3.1–3.3).** After 1.1, frontend and backend can proceed independently. In `app/`, build features against Riverpod repository interfaces and stateful in-memory fakes. Keep domain logic free of Flutter UI and Firebase imports. Share through core or public feature exports. Test both languages, role guards and offline behavior.
- **Integration (4.1).** Connect FlutterFire behind those interfaces and retain fakes for tests. Clients read Firestore under default-deny Access Rules. Send mutations through the Command API only. Disable offline mutations and never replay them on reconnect.

## Verify and hand off

Use the package scripts and GW-05 jobs applicable to the diff. During scaffolding, document the commands introduced by the ticket. Use synthetic data and an isolated demo project for Firebase Emulator Suite tests. Keep live deployment, signing, and real backup or restore operations with the designated human operator.

| Change | Evidence to collect |
| --- | --- |
| Flutter | Formatting, fatal analysis, unit/widget tests, debug APK build. Check RTL, LTR and large text for UI changes. |
| Functions or Firestore | Lint, strict build, unit tests and Auth, Firestore and Functions emulators with Java 21. Test denied access as well as allowed queries, and races for transactional changes. |
| Hosting or backup | Check local HTTP responses and headers, or CLI build and tests. For archive changes, verify round trips and rejection before writes in a disposable emulator. |
| CI or repository safeguards | Exercise path selection, failure and cancellation handling, secret scanning and forbidden files with harmless fixtures. |
| Documentation | Check referenced paths, consistency with the owning spec and `git diff --check`. |

- Keep secrets, signing keys, private data, backups and generated artifacts out of Git, logs and PRs. Respect the TR-20 no-cost budget.
- For ordinary ticket work, verify `develop` exists before branching from it. Use an issue-linked branch such as `feat/42-queue-preview`. If the base is missing, flag the bootstrap step rather than silently targeting `main`. Follow GW-01 and GW-03 for hotfixes and releases.
- When opening a PR, use one ticket per PR into `develop` with a Conventional Commit title of at most 72 characters. Include `Closes #<ticket>` for a complete ticket or `Part of #<ticket>` for partial work, relevant requirement IDs and test results. Agent-authored PRs require human approval before merge. Squash ordinary PRs into `develop`.
- Before handoff, review the diff against each acceptance criterion. Report what changed, checks actually run, failures or unverified items, and remaining blockers. Distinguish local results from GitHub CI.
