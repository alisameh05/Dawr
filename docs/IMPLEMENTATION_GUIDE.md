# Implementation Guide: DAWR (دور)

**Status:** Approved for development · **Version:** 2.3 · **Date:** 2026-12-19 · **Owner:** Engineering Lead (Ali) · **Reviewers:** Co-developer
**Source Specs:** [PRD.md](PRD.md) · [TRD.md](TRD.md) · [ARCHITECTURE.md](ARCHITECTURE.md) · [API.md](API.md) · [DATABASE.md](DATABASE.md) · [SECURITY.md](SECURITY.md) · [GIT_WORKFLOW.md](GIT_WORKFLOW.md) · [DESIGN.md](DESIGN.md)

## Overview

This guide organizes the DAWR v1 development process into **4 focused engineering phases** built from **9 agent-implementable `SPEC-*` units**, with QA and release ceremonies removed so you can move straight through normal software development:

1. **Backend first, zero frontend blockage:** Phase 1 + Phase 2 build the full Firebase backend (`europe-west3`, CQRS-lite), while **Phase 3 (Isolated Frontend)** has **zero dependency on Phase 2**. Phase 3 builds the entire Flutter Android UI against abstract Riverpod repository interfaces backed by stateful Fake In-Memory Repositories — so frontend work can start anytime without waiting on Cloud Functions.
2. **Parallel Phase 1 + Phase 2 execution:** Because Cloud Functions use the Admin SDK (bypassing Firestore `Access Rules`) and schemas are already locked in [DATABASE.md](DATABASE.md), Phase 1 and Phase 2 combine into **4 parallel waves** with zero file overlap.
3. **Clean integration at the end:** Phase 4 is a single focused integration spec (`SPEC-4.1`) that swaps the Fake Riverpod repositories for real FlutterFire implementations and verifies full-stack behavior against the Firebase Emulator Suite.
4. **Built natively for Matt Pocock's agent skills (`AGENTS.md`):** Each `SPEC-*` unit is formatted as a **Spec Seed** — context pointers, locked decisions (no brittle file paths or code snippets), primary testing seam, suggested tracer-bullet vertical slices, and out-of-scope rules — ready to turn into GitHub Issue specs and sub-issue ticket graphs via `/to-spec`, `/to-tickets`, and `/implement-spec`.

---

## How to Run This Guide with Matt Pocock's Skills

All specs and tickets live as GitHub Issues on `alisameh05/Dawr` (`docs/agents/issue-tracker.md`) using the five triage labels (`docs/agents/triage-labels.md`).

For each **`SPEC-*`** unit below, run this normal dev loop:

1. **(Optional) Clarify domain terms or edge cases:** Run `/grill-with-docs` on the `SPEC-*` section and its linked docs (`docs/agents/domain.md`).
2. **Create the Spec Issue:** Run `/to-spec` to publish a GitHub Issue labeled `ready-for-agent` (Problem Statement, Solution, User Stories, Implementation Decisions, Testing Seams, Out of Scope).
3. **Create Tracer-Bullet Tickets:** Run `/to-tickets #<spec-issue>` to generate vertical-slice sub-issues with native `--blocked-by` edges.
4. **Build & Review:** Run `/implement-spec #<spec-issue>` to implement tickets with TDD in parallel worktrees, run `/code-review`, and open a PR into `develop`.

---

## Phase Map & Dependency Graph

```mermaid
flowchart LR
    subgraph P1["Phase 1: Foundation & Setup"]
        S11["SPEC-1.1: Monorepo Scaffold & CI"]
        S12["SPEC-1.2: Firestore Rules & 16 Indexes"]
        S13["SPEC-1.3: Privacy Site & Backup CLI"]
    end

    subgraph P2["Phase 2: Complete Backend (functions/)"]
        S21["SPEC-2.1: Shared Core, Auth, Orgs & Team"]
        S22["SPEC-2.2: Queues, Customer Join & Reviews"]
        S23["SPEC-2.3: Live Ops, Workers & Push Alerts"]
    end

    subgraph P3["Phase 3: Isolated Frontend (Zero Backend Dependency)"]
        S31["SPEC-3.1: App Shell, DESIGN.md Theme, RTL & Fake Seam"]
        S32["SPEC-3.2: Auth, Onboarding & Customer UI"]
        S33["SPEC-3.3: Provider, Live Ops, Poster & Analytics UI"]
    end

    subgraph P4["Phase 4: Integration"]
        S41["SPEC-4.1: FlutterFire Wiring & Full-Stack E2E"]
    end

    S11 --> S12
    S11 --> S13
    S11 --> S21
    S11 --> S31

    S21 --> S22
    S22 --> S23

    S31 --> S32
    S31 --> S33

    S12 --> S41
    S23 --> S41
    S32 --> S41
    S33 --> S41
```

| Phase | Track | Can Start When | Primary Dev Verification | Done When |
|---|---|---|---|---|
| **Phase 1: Foundation & Setup** | Repo + Rules + Infra | Immediately | Lint, CI checks, Firestore Rules Emulator, Backup unit tests | Repo scaffolded, CI green, `Access Rules` & indexes passing |
| **Phase 2: Complete Backend** | Backend (`functions/`) | After `SPEC-1.1` *(in parallel with Phase 1 tracks)* | Unit tests + Firebase Emulator Suite (`Auth`, `Firestore`, `Functions`) | All `API-01`–`API-21`, `EV-01`–`EV-07`, `EXT-02`–`EXT-03` green on Emulator |
| **Phase 3: Isolated Frontend** | Frontend (`app/`) | After `SPEC-1.1` *(independent of Phase 2)* | Flutter unit + widget/flow tests on Fake In-Memory Repositories | Full Customer, Staff & Admin app runnable standalone in Arabic RTL & English LTR |
| **Phase 4: Integration** | Full-Stack (`app/` ↔ Firebase) | After Phase 2 + Phase 3 | Flutter integration tests against Firebase Emulator Suite & dev project | Fake repos swapped for real FlutterFire SDKs; end-to-end flows passing |

> **P0 vs. P1 priority tags:** Each spec tags `[P1]` items inline (`API-18` Reviews, `API-21` `recall`, `API-28` History, `API-29` Admin multi-day Analytics, `API-30` Reviews list, `R-07` Printable QR Poster). You can build P0 tickets first for a working core app, then complete P1 tickets in the same specs.

---

## Parallel Execution Plan: All 9 Units

The 9 units run across **3 lanes** in **5 waves**. Each lane owns its own directories, so parallel work never touches the same files.

| Lane | Owner | Owns directories | Units |
|---|---|---|---|
| **Lane A: Backend** | Ali + backend agents | `functions/` | `SPEC-2.1`, `SPEC-2.2`, `SPEC-2.3` |
| **Lane B: Frontend** | Co-developer + frontend agents | `app/` | `SPEC-3.1`, `SPEC-3.2`, `SPEC-3.3` |
| **Lane C: Platform** | Whoever is free (mostly agents) | repo root, `.github/`, `firebase/`, `hosting/`, `scripts/backup/` | `SPEC-1.1`, `SPEC-1.2`, `SPEC-1.3` |
| **Join point** | Both developers | `app/` data layer + tests | `SPEC-4.1` |

```mermaid
flowchart LR
    subgraph W0["Wave 0: Kickoff"]
        U11["SPEC-1.1 Monorepo & CI"]
    end

    subgraph W1["Wave 1: All 3 lanes open (4 units)"]
        U12["C: SPEC-1.2 Rules & Indexes"]
        U13["C: SPEC-1.3 Privacy Site & Backup CLI"]
        U21["A: SPEC-2.1 Shared Core, Auth, Orgs & Team"]
        U31["B: SPEC-3.1 App Shell, Theme & Fake Repos"]
    end

    subgraph W2["Wave 2: Feature fan-out (4 units)"]
        U22["A: SPEC-2.2 Queues, Join & Reviews"]
        U23a["A: SPEC-2.3 part 1 Notifications & Workers"]
        U32["B: SPEC-3.2 Customer UI"]
        U33["B: SPEC-3.3 Provider UI"]
    end

    subgraph W3["Wave 3: Backend convergence"]
        U23b["A: SPEC-2.3 part 2 Live Ops API-19..21 & Backend E2E"]
        P1B["B: Finish P1 screens (History, Reviews, Poster, Analytics)"]
    end

    subgraph W4["Wave 4: Join"]
        U41["SPEC-4.1 FlutterFire Wiring & Full-Stack E2E"]
    end

    U11 --> U12
    U11 --> U13
    U11 --> U21
    U11 --> U31

    U21 --> U22
    U21 --> U23a
    U31 --> U32
    U31 --> U33

    U22 --> U23b
    U23a --> U23b
    U32 --> P1B
    U33 --> P1B

    U12 --> U41
    U23b --> U41
    P1B --> U41
```

### Wave-by-wave

| Wave | Lane A: Backend | Lane B: Frontend | Lane C: Platform | Units running at once |
|---|---|---|---|---|
| **0: Kickoff** | — | — | `SPEC-1.1` | 1 |
| **1: All lanes open** | `SPEC-2.1` | `SPEC-3.1` | `SPEC-1.2` **∥** `SPEC-1.3` | 4 |
| **2: Feature fan-out** | `SPEC-2.2` **∥** `SPEC-2.3` part 1 (`Notification Dispatcher`, `EV-01`, `EV-02`) | `SPEC-3.2` **∥** `SPEC-3.3` | Idle, or help Lane A with tests | 4 |
| **3: Convergence** | `SPEC-2.3` part 2 (`API-19`–`API-21` + backend E2E) | P1 tickets in `SPEC-3.2` / `SPEC-3.3` | — | 2 |
| **4: Join** | `SPEC-4.1` tickets 1, 2, 4 (Auth, Callables, Firestore reads) | `SPEC-4.1` tickets 3, 5 (FCM, Remote Config, build config, E2E) | — | 1 unit, 2 people |

### Start work earlier at the ticket level

The waves above use whole units as the gate. After `/to-tickets`, you can start some tickets sooner:

| Can start | As soon as this ticket is done | Why |
|---|---|---|
| `SPEC-2.2` (all tickets) | `SPEC-2.1` ticket 1 (shared core) | Queue Callables only need the shared helpers, not the Auth/Org Callables |
| `SPEC-2.3` tickets 1–2 (notifications, workers) | `SPEC-2.1` ticket 1 (shared core) | Same reason |
| `SPEC-3.2` / `SPEC-3.3` | `SPEC-3.1` ticket 4 (repository contracts + fakes) | Screens only need the contracts and fake data |
| `SPEC-4.1` ticket 1 (Auth + Callable client) | `SPEC-2.1` + `SPEC-3.2` ticket 1 | Sign-up and onboarding can be wired before queues exist |

### Rules that keep lanes conflict-free

1. **Shared contract = the docs.** Lane A and Lane B never wait on each other because both code against [API.md](API.md) and [DATABASE.md](DATABASE.md). If a field or error code has to change, update the doc first in its own PR, then both lanes follow.
2. **One agent per directory.** Two agents should never edit the same folder in the same wave (for example, `functions/src/commands/queues/` is only touched by the `SPEC-2.2` agent).
3. **`functions/src/index.ts` and `app/lib/main.dart`** hold only one-line exports or registrations, grouped by module, so parallel PRs merge cleanly.
4. **Merge small and often into `develop`.** Each ticket is its own PR (squash merge), so lanes keep pulling each other's changes instead of building up big conflicts.

**Critical path:** `SPEC-1.1` → `SPEC-2.1` → `SPEC-2.2` → `SPEC-2.3` part 2 → `SPEC-4.1`. The frontend lane has more slack, so if Lane B finishes early it can help write backend Emulator tests or Firestore rules tests.

---

## Phase 1: Foundation & Setup

**Goal:** Scaffold the monorepo, lint/CI checks, read-only Firestore `Access Rules` + composite indexes, static hosting pages, and encrypted backup tool.

### SPEC-1.1: Monorepo Scaffold, Lint Boundaries & GitHub Actions CI
- **Priority:** `P0` · **Triage Label:** `ready-for-agent` · **Blocked by:** None
- **Context Pointers:** [ARCHITECTURE.md](ARCHITECTURE.md) (`AD-11`, Code structure), [GIT_WORKFLOW.md](GIT_WORKFLOW.md) (`GW-01`, `GW-04`, `GW-05`, `GW-06`), [SECURITY.md](SECURITY.md) (`SC-08`)
- **User-Facing / Engineering Scope:**
  - Initialize the five monorepo packages (`app/`, `functions/`, `firebase/`, `hosting/`, `scripts/backup/`) plus Firebase config (`.firebaserc`, `firebase.json` wiring Emulators, Firestore, Functions, Hosting).
  - Configure architectural import boundaries (`AD-11`): ESLint `no-restricted-imports` in `functions/` (`shared/` pure, `integrations/` isolated from `commands/`/`timers/`/`scheduled/`) and `dart analyze` (`flutter_lints`) in `app/`.
  - Add root `.gitignore` secret/artifact guards (`GW-06`: `.env*`, `*.jks`, `*.keystore`, `key.properties`, `*service-account*.json`, `backups/`, `*.bak.enc`, `.firebase/`).
  - Create GitHub Actions CI (`GW-05`): `pr-meta` (Conventional Commit PR title), `secret-scan` (`gitleaks`), `forbidden-files`, path-filtered `app-ci`, `functions-emulator-ci`, `hosting-ci`, `backup-cli-ci`, and `ci-gate`.
- **Locked Implementation Decisions:**
  - Node.js 22 LTS + TypeScript strict mode (`functions/`, `scripts/backup/`); Flutter 3.x / Dart 3.x (`app/`).
  - `ubuntu-latest` GitHub Actions runners with npm, Flutter, and Gradle caching.
- **Primary Testing Seam:** Running lint/build/test commands across all packages and verifying forbidden-file and import-boundary checks reject violations.
- **Suggested Tracer-Bullet Tickets (`/to-tickets`):**
  1. Monorepo package skeletons, root `.gitignore`, and Firebase Emulator config (`firebase.json` / `.firebaserc`)
  2. Backend ESLint boundary rules (`AD-11`) & Flutter `flutter_lints` setup
  3. GitHub Actions CI workflow (`pr-meta`, `secret-scan`, `forbidden-files`, path-filtered jobs, `ci-gate`)
- **Out of Scope:** Domain logic, Firestore rules, Flutter UI screens, or cloud console provisioning.

---

### SPEC-1.2: Cloud Firestore Access Rules & Composite Indexes
- **Priority:** `P0` · **Triage Label:** `ready-for-agent` · **Blocked by:** `SPEC-1.1`
- **Context Pointers:** [DATABASE.md](DATABASE.md) (`DB-01`–`DB-15`, `DR-18`, `DR-20`, `QR-01`–`QR-43`), [SECURITY.md](SECURITY.md) (`SC-04`, `SC-05`, `SC-06`), [API.md](API.md) (`API-22`–`API-30`)
- **User-Facing / Engineering Scope:**
  - Author read-only `Cloud Firestore` `Access Rules` enforcing default deny and zero direct client writes across all 15 collections (`DB-01`–`DB-15`).
  - Implement exact `allow get` / `allow list` policies from [SECURITY.md](SECURITY.md) `SC-05`: Customer self-read (`DB-01`, own `DB-10`), zero-PII `DB-09` single-doc read (no list), live active-Org Admin reads (`DB-03`, `DB-04`, `DB-05`, `DB-07`, `DB-10`, `DB-12`, `DB-13`), live assigned-Staff reads (`DB-03`, self `DB-04`, `DB-07` via `assignedStaffUids` with 0 `get()`, active-session `DB-10`, Today-only `DB-12` via `request.time < staffReadableUntil` plus `resource == null` empty-day branch), and complete denial on server-only collections (`DB-02`, `DB-06`, `DB-08`, `DB-11`, `DB-14`, `DB-15`).
  - Declare all **16 composite indexes** (`QR-06`, `QR-08`, `QR-09`, `QR-13`–`QR-15`, `QR-21`–`QR-23`, `QR-25`, `QR-30`, `QR-31`, `QR-35`–`QR-38`).
- **Locked Implementation Decisions:**
  - Immutable `request.auth.token.role` Custom Claim checked on every rule; Org/Staff membership always checked live against `DB-03`/`DB-04`/`DB-07` (`AD-05`).
  - Soft-deleted Organizations (`deletedAt != null`) immediately fail Provider reads.
- **Primary Testing Seam:** `@firebase/rules-unit-testing` against local Firestore Emulator across **6 personas** (Unauthenticated, Customer A, Customer B, Assigned Staff, Unassigned/Removed Staff, Org A Admin, Org B Admin) covering every `API-22`–`API-30` read and negative write/cross-tenant/PII/empty-day/expired-day denials.
- **Suggested Tracer-Bullet Tickets (`/to-tickets`):**
  1. All 16 composite indexes + default-deny / zero-write rules test harness
  2. Identity, Organization, Team & Queue `Access Rules` (`DB-01`–`DB-09`) with 6-persona Emulator tests
  3. Tickets, Today-only `DB-12` (`resource == null` & DST boundary), Private Reviews (`DB-13`), and control collection denials (`DB-10`–`DB-15`)
- **Out of Scope:** Cloud Functions implementations (Phase 2).

---

### SPEC-1.3: Static Privacy Site, `/q/*` Fallback & Encrypted Backup CLI
- **Priority:** `P0` + `P1` · **Triage Label:** `ready-for-agent` · **Blocked by:** `SPEC-1.1`
- **Context Pointers:** [ARCHITECTURE.md](ARCHITECTURE.md) (`AD-09`, `AD-10`), [SECURITY.md](SECURITY.md) (`SC-09`, `SC-15`), [DATABASE.md](DATABASE.md) (Backup and restore)
- **User-Facing / Engineering Scope:**
  - **Privacy Site (`hosting/`):** Static bilingual (Arabic RTL + English LTR) Privacy Policy page (including `R-02` 24-hour PII erasure & `SC-09` 30-day backup disclosure) and static `/q/*` landing page for native camera QR scans, with `SC-15` strict security headers (`Referrer-Policy: no-referrer`, `X-Robots-Tag: noindex, nofollow, noarchive` on `/q/**`, HSTS, `nosniff`, `DENY`, zero-script CSP).
  - **Backup CLI (`scripts/backup/`):** TypeScript Admin SDK export/restore CLI using ADC (`SC-09`, zero static SA JSON keys), exporting `DB-01`–`DB-15` in memory, encrypting via Node.js `crypto` `scrypt` + `AES-256-GCM` into a versioned envelope, and restoring in 400-doc batches preserving native Firestore `Timestamp` types.
- **Locked Implementation Decisions:**
  - Static HTML/CSS only (zero inline `<script>` tags); zero external crypto binaries or paid GCS buckets (`AD-10`, `TR-20`).
- **Primary Testing Seam:** `hosting-ci` static/header validator + `Backup CLI` crypto unit tests (round-trip, wrong passphrase, tamper rejection) and Firestore Emulator export → wipe → restore round-trip.
- **Suggested Tracer-Bullet Tickets (`/to-tickets`):**
  1. Bilingual `Privacy Site` (`/privacy` + `/q/*`), `SC-15` headers & `hosting-ci` validator
  2. `Backup CLI` `scrypt` + `AES-256-GCM` crypto envelope with unit tests
  3. `Backup CLI` Firestore 400-doc batch export/restore verified on Firestore Emulator
- **Out of Scope:** Live cloud deployments.

---


## Phase 2: Complete Backend (`europe-west3`, P0 + P1)

**Goal:** Deliver the entire server-authoritative backend (`Command API` `API-01`–`API-21`, `Timer Worker` `EV-01`, `Maintenance Scheduler` `EV-02`, `Notification Dispatcher` `EV-03`–`EV-07`, `Email Dispatcher` `EXT-03`) verified completely against the Firebase Emulator Suite.

### SPEC-2.1: Shared Domain Core, Identity, Accounts, Organizations & Team
- **Priority:** `P0` · **Triage Label:** `ready-for-agent` · **Blocked by:** `SPEC-1.1` *(runs in parallel with `SPEC-1.2`, `SPEC-1.3`, `SPEC-3.1`)*
- **Context Pointers:** [API.md](API.md) (`API-01`–`API-10`, Errors, Reliability, `EXT-01`, `EXT-03`), [DATABASE.md](DATABASE.md) (`DB-01`–`DB-06`, `DB-14`–`DB-16`, `DR-01`–`DR-03`, `DR-05`, `DR-07`, `DR-19`, `DR-21`), [SECURITY.md](SECURITY.md) (`SC-01`–`SC-04`, `SC-06`, `SC-08`, `SC-10`–`SC-12`), [ARCHITECTURE.md](ARCHITECTURE.md) (`AD-01`, `AD-05`, `AD-07`, `AD-08`, `AD-13`, `AD-15`)
- **User-Facing / Engineering Scope:**
  - **Shared pure domain utilities (`functions/src/shared/`):** Adaptive ETA rolling-window & outlier filter (`R-16`, `DR-15`), `Africa/Cairo` DST-aware calendar date / hour / `staffReadableUntil` helpers (`AD-06`, `DR-18`), CSPRNG unambiguous code generator (6-char Queue from `A-HJKMNP-Z2-9`, 8-char Invite from `A-HJ-NP-Z2-9`, `SC-11`), strict request validators & canonical `HttpsError` (`ErrorDetails`) factory, PII-free structured logger (`SC-10`), transactional `DB-14` rate-limit helper (`SC-11`), and transactional `DB-15` 24h `requestId` idempotency helper (`TR-03`, supporting committed snapshots and `API-07` best-effort post-commit `emailDeliveryStatus` recording without extending `expiresAt`).
  - **Identity & Account Callables:**
    - `API-01` (`registerUser`): Set immutable `role` Custom Claim (`customer` | `service_provider`), create `DB-01`/`DB-02`, idempotent on same role, reject opposite role with `role_immutable`, `checkRevoked: true` guard (`SC-02`, `SC-03`).
    - `API-02` (`updateUserProfile`): Partial update for `displayName`, `language`, `fcmToken` (`null` clears), mirroring `displayName` to `DB-04` (Staff) or active `DB-10` Tickets (`<= 3` for Customer).
    - `API-03` (`deleteAccount`): Require `auth_time <= 300s` + `"DELETE"`, block Admin if Org not soft-deleted (`org_must_be_deleted`), cancel active Customer Tickets (`<= 3`) updating projections/stats/approaching alerts, remove Staff membership & `assignedStaffUids`, delete `DB-01`/`DB-02`, batch-anonymize historical `DB-10` (`400`/batch → `"Deleted User"`), `revokeRefreshTokens`, delete `DB-16` Auth user (`AD-13`, `SC-03`, `SC-10`).
  - **Organization & Team Callables + `Email Dispatcher`:**
    - `API-04` (`createOrganization`): Require `email_verified == true` (`SC-01`), single-Org check, `requestId` idempotency, bilingual name validation (`DR-03`).
    - `API-05` (`updateOrganization`): Update Org profile and mirror bilingual names to all active `DB-09` projections.
    - `API-06` (`deleteOrganization`): Require `auth_time <= 300s` + `"DELETE"`, verify all Org Queues are `closed`/`archived` with 0 active Tickets, remove all `DB-04`, revoke pending `DB-05` + delete `DB-06`, archive `DB-07` + delete `DB-08`/`DB-09`, clear affected `DB-01`, soft-delete `DB-03` (`deletedAt`, `purgeChildrenAt = +30d`).
    - `API-07` (`createStaffInvite`) + `Email Dispatcher` (`EXT-03`): Enforce Staff cap (`staffCount + pendingInvites <= 10`, `DR-05`), `DB-15` `{uid}_{requestId}` idempotency (with live Admin auth re-check and `operation`/`orgId` match on replay), atomic `DB-06` uniqueness, and atomic `DB-14` `inviteEmail` quota reservation (`10/24h` per Org, resetting when `windowStart + 24h <= now`, only when `email != null` and active-window `count < 10`). Strictly after commit, run inline Gmail SMTP once (`10s` timeout, HTML-escaping + CRLF stripping, never inside retried transactions) only when `DB-15.emailDeliveryStatus == "pending"`, best-effort recording `"sent"` (`emailSent: true`), `"timed_out"`, or `"failed"` on `DB-15`. Return the shareable code with `emailSent: false` for no address, exhausted quota, in-progress replay, timeout, failure, or unrecorded interruption (`TR-08`, `AD-07`). Log failures and cap events safely; never roll back the invite or resend on replay.
    - `API-08` (`revokeStaffInvite`), `API-09` (`redeemStaffInvite` with `5/60s` rate limit, `email_verified`, `customer_cannot_redeem_invite`, atomic `DB-06` delete + `DB-04` create + `DB-07.assignedStaffUids` mirror), `API-10` (`manageStaffMember` `assignQueues`/`remove` with instant revocation).
- **Locked Implementation Decisions:**
  - All Callables in `europe-west3`, `maxInstances: 10`, bound to `dawr-cmd-sa`; only `API-07` binds `gmail-smtp-config` (`SC-07`, `SC-08`).
- **Primary Testing Seam:** Pure unit tests for `shared/` + Firebase Emulator Suite (`Auth`, `Firestore`, `Functions`) calling `API-01`–`API-10` with mocked SMTP transport.
- **Test expectations for `SPEC-2.1` ticket 4 (Staff invites & Team, `API-07`–`API-10`):** Exercise all 8 `API-07` decision-table outcomes in [API.md](API.md) (no recipient, exhausted quota and 24h window reset boundary, overlapping delivery in progress, SMTP `250 OK` success, 10s timeout, SMTP/config failure, lost reply after both success and non-sent outcomes, and simulated crash/write failure between `EXT-03` send and `DB-15` recording). Verify simultaneous same-`requestId` calls, repeated 24h retries (including after `API-08` revoke or `API-09` redeem), different `requestId` races on the 10th Staff slot (`staff_cap_reached`) and 10th daily email (`DB-14` cap), transaction contention retries keeping `EXT-03` send count `<= 1`, caller isolation across distinct `uid`s with identical `requestId`, live Admin authorization enforcement on replay, unchanged `DB-15.expiresAt` retention, and `operation`/`orgId` mismatch rejection (`invalid_input`).
- **Suggested Tracer-Bullet Tickets (`/to-tickets`):**
  1. Shared pure domain engine (Adaptive ETA, Cairo time/DST, validators, CSPRNG, `ErrorDetails`, rate-limit & idempotency helpers)
  2. Identity lifecycle (`API-01` register, `API-02` profile update, `API-03` synchronous account deletion & anonymization)
  3. Organization lifecycle (`API-04` create, `API-05` update + projection mirror, `API-06` safe soft-delete)
  4. Staff invites, `Email Dispatcher` graceful fallback, redemption & instant revocation (`API-07`–`API-10`)
- **Out of Scope:** Queue CRUD (`SPEC-2.2`), Ticket operations (`SPEC-2.2`/`SPEC-2.3`), FCM notifications (`SPEC-2.3`).

---

### SPEC-2.2: Queue Management, Customer Queueing & Reviews
- **Priority:** `P0` (`API-11`–`API-17`) + `P1` (`API-18`) · **Triage Label:** `ready-for-agent` · **Blocked by:** `SPEC-2.1` Shared Core *(can run in parallel with `SPEC-2.1` Callables & `SPEC-2.3` Workers)*
- **Context Pointers:** [API.md](API.md) (`API-11`–`API-18`, Errors, Reliability), [DATABASE.md](DATABASE.md) (`DB-07`–`DB-11`, `DB-13`–`DB-15`, `DR-04`, `DR-06`, `DR-08`–`DR-10`, `DR-17`, `DR-21`), [SECURITY.md](SECURITY.md) (`SC-11`, `SC-12`), [PRD.md](PRD.md) (`R-05`, `R-06`, `R-08`, `R-10`, `R-21`)
- **User-Facing / Engineering Scope:**
  - **Queue Configuration Callables (`P0`):**
    - `API-11` (`createQueue`): `requestId` idempotency, 5-active-Queue cap (`DR-04`), unique active `prefix` (`DB-03.activePrefixes`, `DR-06`), unique 6-char `fallbackCode` in `DB-08` (`DR-08`) + Hosting `qrUrl`, create `DB-07` (`closed`) + zero-PII `DB-09` projection.
    - `API-12` (`updateQueueConfig`): Update rules without canceling active Tickets; `prefix` editable only when `status == 'closed'`; sync `DB-09` names, `capacityCap`, and cold-start `effectiveAvgServiceMinutes`.
    - `API-13` (`regenerateQueueCode`): Atomically swap `DB-08` so old codes immediately fail `API-15`/`API-16` (`TR-02`) while active Tickets remain unaffected.
    - `API-14` (`archiveQueue`): Require `closed` and 0 active Tickets; decrement `activeQueueCount`, free `prefix`, delete `DB-08`, strip `queueId` from `DB-04`/`DB-01`.
  - **Customer Queueing Callables (`P0`):**
    - `API-15` (`lookupQueue`): Per-`uid` `10/60s` rate limit (`DB-14`), parse 6-char code or Hosting QR URL, resolve `DB-08` + `DB-09` + `existingTicketId`, return `QueuePreview`.
    - `API-16` (`joinQueue`): Per-`uid` `5/60s` rate limit, serialize on `DB-01.lastJoinAt` (`DR-09`) & `DB-07` (`DR-10`), enforce active `DB-08`, `open` status, `capacityCap`, `DB-11` 5-min cooldown, max 1/Queue (`already_in_queue` + `existingTicketId`), max 3 across Queues; issue next sequential Ticket (`[PREFIX]-001`, continuing `1000+`) in `DB-10` and append opaque `ticketId` to `DB-09.waitingTicketIds`.
    - `API-17` (`cancelTicket`): Customer self-cancels own `Waiting` or `Called` Ticket (`Serving` rejected with `ticket_already_serving`), clears active slot if `Called`, removes from `DB-09`, writes 5-min `DB-11` cooldown, increments `DB-12.canceledCount`, auto-closes `Draining` Queue if last active, triggers approaching-turn check.
  - **Post-Service Reviews (`P1`):**
    - `API-18` (`submitReview`): Verify ownership, `status == 'completed'` (reject `completed_auto_closed`/`missed`/`canceled`), `reviewed == false`, and `now <= completedAt + 24h`; atomically flip `DB-10.reviewed = true` and create zero-PII immutable `DB-13` Review (`DR-17`).
- **Locked Implementation Decisions:**
  - Single-transaction atomicity for all joins/cancellations/rotations (`AD-01`, `TR-03`); zero Customer PII in `DB-09` (`AD-04`) or `DB-13` (`SC-06`).
- **Primary Testing Seam:** Firebase Emulator Suite Callable integration tests covering normal flows, all error codes, and concurrent join/capacity/cooldown races.
- **Suggested Tracer-Bullet Tickets (`/to-tickets`):**
  1. Queue configuration, code rotation & archiving (`API-11`–`API-14`)
  2. Queue discovery & atomic Customer join with concurrency/cap/cooldown guardrails (`API-15`, `API-16`)
  3. Customer self-cancellation & draining auto-close (`API-17`)
  4. `[P1]` One-time private post-service Review submission (`API-18`)
- **Out of Scope:** Staff serving transitions, Auto-Skip worker, and Maintenance scheduler (`SPEC-2.3`).

---

### SPEC-2.3: Live Queue Operations, Auto-Skip Worker, Maintenance Scheduler & Push Alerts
- **Priority:** `P0` (`API-19`–`API-21` core, `EV-01`–`EV-07`) + `P1` (`API-21` `recall`) · **Triage Label:** `ready-for-agent` · **Blocked by:** `SPEC-2.1` Shared Core (for `Notification Dispatcher` + Workers) and `SPEC-2.2` (for Live Ops convergence)
- **Context Pointers:** [API.md](API.md) (`API-19`–`API-21`, `EV-01`–`EV-07`, `EXT-02`), [DATABASE.md](DATABASE.md) (`DB-07`, `DB-09`, `DB-10`, `DB-12`, `DR-10`–`DR-16`), [ARCHITECTURE.md](ARCHITECTURE.md) (`AD-02`, `AD-03`, `AD-06`, `AD-07`), [SECURITY.md](SECURITY.md) (`SC-07`, `SC-10`, `SC-12`), [PRD.md](PRD.md) (`R-11`–`R-17`)
- **User-Facing / Engineering Scope:**
  - **`Notification Dispatcher` (`integrations/notifications/`, `P0`):** Inline best-effort FCM HTTP v1 sender (`EXT-02`, Android channel `dawr_queue_alerts`, `priority: "high"`, UUID v4 `eventId`) localized into `DB-01.language` (`ar`/`en`) for `EV-03`–`EV-07`. Never throws back to roll back transactions (`AD-07`, `TR-09`).
  - **Staff/Admin Live Operator Callables:**
    - `API-19` (`addWalkInTicket`, `P0`): Idempotent `requestId`, live Admin/assigned Staff auth, `open` status, `capacityCap`, sequential Walk-in Ticket (`isWalkIn: true`, optional `<= 40`-char label) into `DB-10` + `DB-09` (no FCM).
    - `API-20` (`transitionQueueStatus`, `P0`): `open` (resets counter & starts new `sessionId`), `pause` (`EV-06`), `resume`, `closeDrain` (auto-closes if 0 active), `closeCancel` (blocks if `serving`, two-phase gate + 400-doc idempotent cancel batches + `DB-12` + `EV-07`).
    - `API-21` (`advanceTicket`, `P0` + `P1 recall`):
      - `callNext` (`P0`, `requestId` idempotent): Verifies empty active slot (`DR-11`), pops earliest `Waiting`, sets `called` + `graceExpiresAt` + UUID v4 `callNonce`, flips `approachingAlertSent` atomically on newly eligible Ticket (`DR-16`), enqueues `EV-01` Cloud Task, dispatches `EV-04` & `EV-03`.
      - `startServing` (`P0`): `called` → `serving`, clears `callNonce`, records `servingStartedAt` & `waitDurationSeconds`.
      - `complete` (`P0`): `serving` → `completed`, computes `serviceDurationSeconds`, updates `DB-07.rollingValidServiceSeconds` (max 20 valid samples) & `effectiveAvgServiceMinutes` (`DR-15`), mirrors `DB-09`, updates `DB-12` (including `Africa/Cairo` `hourlyCounts` & `staffReadableUntil`), auto-closes `Draining` if last active.
      - `skip` (`P0`): `called` → `missed`, clears active slot without auto-calling next, updates `DB-09`/`DB-12`, auto-closes `Draining` if last active, dispatches `EV-05`.
      - `recall` (`P1`): Same-session `missed` → `called` when `open`/`draining` and active slot empty; decrements `DB-12.missedCount`, clears `finalizedAt`/`purgeAt`, fresh `callNonce`, enqueues `EV-01`, dispatches `EV-04`.
  - **`Timer Worker` (`EV-01` `autoSkipGraceTimer`, `P0`):** `onTaskDispatched` (`europe-west3`, `dawr-worker-sa`, `maxInstances: 2`, OIDC-only ingress, 5 retries / 5s–30s backoff). Idempotently verifies `status == 'called' && callNonce == payload.callNonce`; returns `200` no-op if changed; else marks `missed`, clears active slot (no auto-call next), updates `DB-09`/`DB-12`, auto-closes `Draining` if last active, dispatches `EV-05` (`AD-02`, `TR-04`).
  - **`Maintenance Scheduler` (`EV-02` `hourlyMaintenanceSweep`, `P0`):** Single hourly `onSchedule` (`0 * * * *`, `Africa/Cairo`, `europe-west3`, `dawr-worker-sa`, `maxInstances: 1`, `AD-03`). Every hour: auto-close `Serving` Tickets past 4h (`completed_auto_closed`, excluded from ETA/avg duration/completion rate). During `00:00` Cairo hour: idempotent midnight reset of non-`closed` Queues (cancel `Waiting`/`Called` + `EV-07`, auto-close `Serving`, set `closed`, reset counters) + standard batched deletes for 12-month `DB-10`/`DB-12`, 30-day `DB-05` & deleted-Org children, and expired `DB-11`/`DB-14`/`DB-15` (`TR-05`, `TR-11`).
- **Locked Implementation Decisions:**
  - Strictly 1 `Cloud Scheduler` job per environment (`AD-03`); standard Firestore deletes in 400-doc batches (never Managed TTL, `TR-20`); `EV-01`/`EV-02` deny `allUsers` ingress (`SC-07`).
- **Primary Testing Seam:** Firebase Emulator Suite integration tests with injectable/mocked FCM sender and Cloud Tasks dispatch harness, verifying serving lifecycle, `startServing` vs `cancelTicket` vs `EV-01` races, Adaptive ETA convergence, Cairo midnight/DST sweeps, and retention purges.
- **Suggested Tracer-Bullet Tickets (`/to-tickets`):**
  1. `Notification Dispatcher` (`EV-03`–`EV-07` bilingual templates, dedup flag, best-effort isolation)
  2. `Timer Worker` (`EV-01` idempotent `callNonce` Auto-Skip) & `Maintenance Scheduler` (`EV-02` stuck auto-close, Cairo midnight reset, retention purges)
  3. Walk-in Tickets & Queue status state machine (`API-19`, `API-20`)
  4. Ticket serving lifecycle, Adaptive ETA updates & Daily Stats (`API-21`: `callNext`, `startServing`, `complete`, `skip`)
  5. `[P1]` Same-session `recall` (`API-21` `recall` + `DB-12.missedCount` reversal) & full cross-spec Backend E2E test
- **Out of Scope:** Flutter client wiring (`SPEC-4.1`).

---

## Phase 3: Isolated Frontend (Flutter Android, Zero Backend Dependency, P0 + P1)

**Goal:** Build the complete, bilingual (Arabic RTL / English LTR) Flutter Android application **completely isolated from Phase 2**. Every screen, user journey, offline lock, in-app alert, QR poster export, and chart runs against **abstract Riverpod repositories + stateful Fake In-Memory Repositories** (`AD-11`), allowing standalone or parallel frontend development and fast widget/flow testing with zero Firebase backend required.

### SPEC-3.1: Flutter App Shell, `DESIGN.md` Material 3 Theme, RTL/LTR & Fake Repository Seam
- **Priority:** `P0` · **Triage Label:** `ready-for-agent` · **Blocked by:** `SPEC-1.1` *(Zero dependency on Phase 2)*
- **Context Pointers:** [DESIGN.md](DESIGN.md) (all sections), [ARCHITECTURE.md](ARCHITECTURE.md) (`AD-04`, `AD-09`, `AD-11`, `AD-12`), [TRD.md](TRD.md) (`TR-06`, `TR-07`, `TR-17`–`TR-19`, `TR-22`), [API.md](API.md) (Errors, Shared Objects, `API-31`)
- **User-Facing / Engineering Scope:**
  - **`DESIGN.md` → Flutter Material 3 + Arabic RTL Theme (`core/theme/`):**
    - Palette: `DESIGN.md` §3 light and dark tokens mapped onto a Material 3 `ColorScheme` plus a `ThemeExtension` (coral `#FF385C` with `#121212` on-primary, Paper Pass, success/warning/destructive pairs, `star`); status colors always paired with an icon and a localized label (`TR-19`).
    - Typography: `Plus Jakarta Sans` (English LTR) and `Alexandria` (Arabic RTL), bundled as assets, with the `DESIGN.md` §4 scale and per-locale line heights (weights 400/600/700/800); Latin LTR tabular identifiers; WCAG AA contrast (`TR-19`) and OS font scaling without clipping Ticket numbers or primary buttons.
    - Geometry, depth and motion: `DESIGN.md` §5–§8 (4/8/16/20/24/32 dp spacing, `>= 48dp` targets, 16 dp cards/buttons/inputs, 24 dp Paper Pass and sheets, flat surfaces with shadows only on overlays, 120/240 ms motion with reduced-motion end states), RTL-mirrored icons except the brand mark.
  - **Bilingual Localization (`core/l10n/`):** Arabic (RTL) + English (LTR) catalogs (`R-22`, `TR-18`), OS-locale default on first launch, live switching persisted in `Shared Preferences` without sign-out, dual-language Org/Queue name fallback helper, and `ErrorDetails.errorCode` → localized copy mapper (`API.md` Errors).
  - **Core Services & Routing (`core/`):**
    - `go_router` role-locked route graph (`StartupGate` → `Auth/Onboarding` → strictly separated `Customer` shell vs. `Service Provider` onboarding/Staff/Admin shells, `AD-11`, `R-01`).
    - Pure Dart domain models matching `API.md` Shared Objects + deterministic on-device Adaptive ETA & position calculator (`R-16`, `TR-07`).
    - `OfflineGuard` Riverpod provider (`AD-12`: combines connectivity state + cache flag, renders persistent localized offline banner, exposes `canMutate` to disable all mutating buttons).
    - `StreamDiffAlertEngine` (`AD-12`: watches active Ticket/Queue streams and fires in-app alert banners + bundled `audioplayers` chime on approaching/called/missed/paused/closed transitions, deduplicated by `eventId`).
  - **Isolated Repository Seam + Fake In-Memory Repositories:**
    - Define abstract interfaces (`AuthRepository`, `OrganizationRepository`, `QueueOpsRepository`, `CustomerTicketRepository`, `AnalyticsRepository`, `ReviewRepository`, `StartupConfigRepository`) consumed exclusively by Riverpod providers.
    - Build realistic **Fake In-Memory Repositories** with live broadcast `StreamController`s, simulated Grace Timers, Arabic/English seed venues, `API-07` `createStaffInvite` `requestId` deduplication keyed by `(uid, requestId)` (returning the original `StaffInvite` without consuming another slot or email quota and supporting `emailSent: true`/`false` replay simulation), and a debug-only **Dev Scenario Panel** (switch roles, toggle offline/reconnect, simulate Call Next/Pause/Skip, toggle maintenance gate) so the full app runs interactively with zero backend.
- **Locked Implementation Decisions:**
  - Feature-first layered structure (`core/` + `features/{auth,organization,queue_ops,customer_ticket,analytics,reviews,settings}` with `data/`, `domain/`, `presentation/`); `domain/` imports zero Flutter UI or Firebase SDKs (`AD-11`).
  - Responsive phone + tablet layout without a separate tablet UI (`TR-17`).
- **Primary Testing Seam:** Flutter unit tests (Adaptive ETA, bilingual fallback, error mapping, offline lock, stream-diff dedup) + widget tests verifying theme scaling, RTL mirroring, and `go_router` role guards against Fake repositories.
- **Suggested Tracer-Bullet Tickets (`/to-tickets`):**
  1. `DESIGN.md` Material 3 light/dark theme with a System/Light/Dark switch persisted on device (`R-23`), Arabic/English typography, launcher icon & splash, and reusable DAWR primitives (`DESIGN.md` §2, §3, §9)
  2. Bilingual `ar`/`en` localization, `Shared Preferences` switcher, dual-name fallback & `ErrorDetails` mapper
  3. Domain models, deterministic Adaptive ETA math, `OfflineGuard`, `StreamDiffAlertEngine` + bundled chime
  4. `go_router` role guards, abstract repository contracts & stateful Fake In-Memory Repositories (+ Dev Scenario Panel)
- **Out of Scope:** Any `firebase_*` or `cloud_*` SDK implementation code (deferred strictly to `SPEC-4.1`).

---

### SPEC-3.2: Onboarding, Auth, Settings & Complete Customer Experience (Isolated UI)
- **Priority:** `P0` (Auth, Join, Live Ticket, Leave, Settings, Delete) + `P1` (History & Reviews) · **Triage Label:** `ready-for-agent` · **Blocked by:** `SPEC-3.1` *(Zero dependency on Phase 2)*
- **Context Pointers:** [PRD.md](PRD.md) (Flows 1–2, `R-01`, `R-02`, `R-08`–`R-10`, `R-16`–`R-18`, `R-20`–`R-22`), [API.md](API.md) (`API-01`–`API-03`, `API-15`–`API-18`, `API-22`–`API-24`, `API-28`, `API-31`), [DESIGN.md](DESIGN.md)
- **User-Facing / Engineering Scope:**
  - **Startup Gate & Auth (`P0`):** Maintenance & forced-update screens (`API-31`), Welcome/Onboarding with Arabic/English toggle, strict **Customer vs. Service Provider** role picker (`R-01`), Email+Password sign-up/sign-in (8-char validation, Forgot Password, Provider email-verification notice `SC-01`), Google Sign-In button, Display Name completion, and push-permission rationale + denied-permission warning banner.
  - **Customer Home & Join Flow (`P0`):** Active Tickets list (up to 3) + empty state, **Scan QR Code** (`mobile_scanner` with camera-denied fallback) & **Enter 6-char Fallback Code** (`R-08`), Join Confirmation Preview Sheet (`QueuePreview`), and localized block states (`queue_paused`, `queue_closed`, `queue_capacity_reached`, `already_in_queue` → "Open My Ticket" CTA, `active_ticket_limit_reached`, `rejoin_cooldown_active` `MM:SS` countdown, `rate_limited` cooldown).
  - **Live Ticket Screen (`P0`):** Hero Ticket number card (`A-014`), bilingual Org/Queue header, Queue Status banner (`Paused`/`Draining`), live position, people ahead, Adaptive ETA (or `"Next up"` / `"Paused — wait time on hold"`), high-contrast `"It's your turn!"` `Called` state with live Grace Timer countdown, **Leave Queue** confirmation dialog with 5-min cooldown warning (disabled when `Serving` or offline), Completion summary card (with P1 Rate Service prompt), and in-app alert banners.
  - **Customer History & Private Reviews (`P1`):** Cursor-paginated 12-month History tab (`API-28`, showing `completed_auto_closed` as `Completed` without review button, clean empty state `R-20`) + one-time 24h Review sheet (`1–5` `#FFB400` stars, optional `<= 300`-char comment, `"Review window closed"` state `R-21`).
  - **Shared Settings (`P0`):** Language switcher, Display Name update, Privacy Policy link (`TR-16`), Sign Out, and **Delete Account** re-auth + `"DELETE"` confirmation flow (`R-02`).
- **Locked Implementation Decisions:**
  - Controllers interact strictly through `SPEC-3.1` abstract Riverpod repositories; every mutating CTA obeys `OfflineGuard.canMutate`.
  - Verified in both Arabic RTL and English LTR at normal and large OS font scales (`TR-18`, `TR-19`).
- **Primary Testing Seam:** Flutter widget & user-journey tests exercising all Customer flows, error banners, offline locking, and RTL layout against Fake In-Memory Repositories.
- **Suggested Tracer-Bullet Tickets (`/to-tickets`):**
  1. Startup Gate, Onboarding, Role Selection, Email/Google Auth UI & Notification permission flow
  2. Customer Home, QR Scanner / Fallback Code entry & Join Confirmation Sheet (all `R-08` error/cooldown states)
  3. Live Ticket screen (Waiting, Called + Grace Timer, Serving, Paused/Draining, Leave Queue, offline lock, in-app alerts)
  4. Shared Settings & Delete Account confirmation flow (`R-02`)
  5. `[P1]` Paginated Customer Ticket History & 24-hour Private Review sheet (`R-20`, `R-21`)
- **Out of Scope:** Firebase SDK calls (`SPEC-4.1`) and Service Provider screens (`SPEC-3.3`).

---

### SPEC-3.3: Service Provider Experience — Organization, Live Queue Ops, QR Poster, Analytics & Reviews (Isolated UI)
- **Priority:** `P0` (Org, Queues, Team, Live Ops, Walk-ins, Raw QR) + `P1` (Bilingual QR Poster, Recall, Analytics, Reviews) · **Triage Label:** `ready-for-agent` · **Blocked by:** `SPEC-3.1` *(Zero dependency on Phase 2)*
- **Context Pointers:** [PRD.md](PRD.md) (Flows 3–6, `R-03`–`R-07`, `R-11`–`R-15`, `R-19`, `R-21`, Roles matrix), [API.md](API.md) (`API-04`–`API-14`, `API-19`–`API-21`, `API-25`–`API-27`, `API-29`–`API-30`), [ARCHITECTURE.md](ARCHITECTURE.md) (`AD-06`, `AD-15`), [DESIGN.md](DESIGN.md)
- **User-Facing / Engineering Scope:**
  - **Provider Onboarding & Org Settings (`P0`):** **Create Organization** vs. **Join with 8-char Invite Code** (showing clear rejection message for Customer accounts), Org setup/edit form (`nameAr`/`nameEn`, venue category `R-03`), Delete Organization flow (closed-queues guard + re-auth + `"DELETE"`).
  - **Queue Configuration & QR Screen (`P0` + `P1` Poster):** Active/Archived Queues list (Admin sees all + 5-Queue cap indicator; Staff sees assigned only), Create/Edit Queue form (`R-05`: bilingual names, `prefix` locked when open, default service min, alert threshold, Grace Timer, optional capacity cap), Archive Queue (`closed` only), QR & Fallback Code screen with Regenerate QR warning (`R-06`), raw QR save (`P0`), and **`P1` Bilingual Printable QR Poster export** via `RepaintBoundary` → high-DPI PNG & single-page A4 PDF (`pdf`/`printing`, `AD-15`, `R-07`).
  - **Team Management (`P0`, Admin-only):** Staff list (10-Staff cap indicator), Assign Queues sheet, Remove Staff confirmation, Invite Staff form (optional email + assigned Queues + copyable code + `emailSent: false` manual-sharing fallback notice on omitted email, quota exhaustion, failure, or unconfirmed replay per `TR-08`), Pending Invites list with Revoke.
  - **Live Queue Operations Deck (`P0` + `P1` Recall):**
    - One-tap controls (`Call Next`, `Start Serving`, `Complete`, `Skip`) with prominent active Ticket card, live Grace Timer countdown, and 30-min stuck-`Serving` reminder banner (`R-13`).
    - One-tap **Add Walk-in** modal (optional `<= 40`-char label `R-11`); ordered `Waiting` list displaying Ticket # + Display Name or `Walk-in` badge only (zero email `TR-14`).
    - Queue Session controls: **Open / Start New Session**, **Pause / Resume**, **Close Queue** sheet (**Drain remaining** vs. **Close & cancel remaining**, blocking cancel while `Serving` `R-14`).
    - Today's basic counts strip (`Waiting`, `Served`, `Missed`, `Canceled`) visible to Staff & Admin (`R-19`).
    - **`P1` Missed List & Recall:** Current-session `Missed` list with **Recall** action (disabled when active slot occupied or queue closed, `R-15`).
  - **Admin Analytics Dashboard & Private Reviews (`P1`, Admin-only):**
    - Date-range (`Today`, `Last 7 Days`, `Last 30 Days`) + Queue filter (`All Queues` or single Queue), KPI cards (Total Served, Avg Wait, Avg Service, Completion Rate %, Missed count/%), Peak Service Hours chart (`Africa/Cairo`), Per-Queue breakdown, and localized empty states (`R-19`, `TR-10`).
    - Private Reviews tab filterable by Queue & star rating (1–5), cursor-paginated, displaying rating, comment, Queue name, Ticket #, timestamp — zero Customer email (`R-21`, `TR-14`).
- **Locked Implementation Decisions:**
  - Strict role-based UI visibility; all buttons locked while offline via `OfflineGuard`; printable QR Poster uses `RepaintBoundary` for HarfBuzz Arabic RTL shaping (`AD-15`).
- **Primary Testing Seam:** Flutter widget & flow tests verifying Admin setup, Staff live operations (Call/Serve/Complete/Skip/Walk-in/Pause/Close/Recall), offline lock, RTL mirroring, `RepaintBoundary` poster capture, and Analytics/Reviews empty & populated states against Fake In-Memory Repositories.
- **Suggested Tracer-Bullet Tickets (`/to-tickets`):**
  1. Provider onboarding (Create Org / Redeem Invite), Org Settings & Admin Team Management (`R-03`, `R-04`, `TR-08`)
  2. Queue Management (Create/Edit/Archive) & QR Screen (`R-05`, `R-06`)
  3. Staff Live Queue Operations deck (Open/Pause/Close, Walk-in, Call/Serve/Complete/Skip, 30-min reminder, Today counts, `[P1]` Recall)
  4. `[P1]` On-device `RepaintBoundary` Bilingual Printable QR Poster export (PNG + A4 PDF, `AD-15`)
  5. `[P1]` Admin Analytics Dashboard (KPIs, Peak Hours chart, Per-Queue breakdown, empty states) & Admin Private Reviews tab
- **Out of Scope:** Live Firebase/Firestore/Callable integration (`SPEC-4.1`).

---

## Phase 4: Frontend-Backend Integration

**Goal:** Connect Phase 3's Flutter client to Phase 2's Firebase backend by swapping the Fake Riverpod repositories for real FlutterFire implementations and verifying complete end-to-end flows against the Firebase Emulator Suite (and your dev Firebase project).

### SPEC-4.1: FlutterFire Repository Wiring & Full-Stack E2E Integration
- **Priority:** `P0` + `P1` · **Triage Label:** `ready-for-agent` · **Blocked by:** `SPEC-1.2`, `SPEC-2.3`, `SPEC-3.2`, `SPEC-3.3`
- **Context Pointers:** [ARCHITECTURE.md](ARCHITECTURE.md) (`AD-01`, `AD-04`, `AD-09`, `AD-12`, `AD-14`), [API.md](API.md) (`API-01`–`API-31`, `EXT-01`–`EXT-05`, Reliability), [SECURITY.md](SECURITY.md) (`SC-01`–`SC-03`, `SC-10`, `SC-14`)
- **User-Facing / Engineering Scope:**
  - Implement production FlutterFire repositories behind the `SPEC-3.1` abstract interfaces and make them the default Riverpod providers (keeping Fake repositories available for tests/debug):
    - `FirebaseAuth` + `google_sign_in` + `API-01` immediate `getIdToken(true)` refresh + recent re-auth flow for `API-03`/`API-06` (`SC-02`, `SC-03`).
    - `FirebaseFunctions` (`europe-west3`) adapters for `API-01`–`API-21` with UUID v4 `requestId` generation/retry reuse, configured timeouts (`15s` default, `30s` `API-03`/`API-07`), and `FirebaseFunctionsException.details` → `ErrorDetails` parsing.
    - Read-only `CloudFirestore` snapshot & cursor-paginated query adapters for `API-22`–`API-30`, wiring `metadata.isFromCache` into `OfflineGuard` (`AD-12`).
    - `FirebaseMessaging` (`EXT-02`): Android channel `dawr_queue_alerts`, FCM token sync via `API-02` (cleared on sign-out), notification tap deep-linking to Live Ticket, and foreground deduplication with `StreamDiffAlertEngine`.
    - `FirebaseRemoteConfig` (`API-31`, offline-safe defaults), `FirebaseCrashlytics` (PII-scrubbed custom keys `SC-10`), and `FirebaseAppCheck` SDK wiring (`AD-14`, monitor mode during dev).
  - Basic Android manifest & build config (`allowBackup="false"`, `usesCleartextTraffic="false"` in release, R8 shrinking, Firebase Emulator toggle via `--dart-define` for local full-stack dev).
- **Locked Implementation Decisions:**
  - Zero direct Firestore writes anywhere in `app/` (`AD-01`); never queue offline Callable writes for background replay (`API.md` Reliability); zero PII logged to Crashlytics (`SC-10`).
- **Primary Testing Seam:** Flutter integration tests running `Mobile App` against the Local Firebase Emulator Suite (`Auth`, `Firestore`, `Functions`), verifying full round-trip Customer join → Staff call/serve/complete → live snapshot sync → offline cache/reconnect → Review/Analytics/History → Account/Org deletion with real rules & functions.
- **Suggested Tracer-Bullet Tickets (`/to-tickets`):**
  1. Firebase Auth, Google Sign-In, `API-01` token refresh & Callable client infrastructure (`requestId` + `ErrorDetails` + timeouts)
  2. Live Firestore read repositories (`API-22`–`API-27`), `isFromCache` offline guard & P0 Callable repositories
  3. FCM push registration/deep-linking, Remote Config startup gate, PII-free Crashlytics & App Check SDK wiring
  4. `[P1]` Real repositories for Customer History (`API-28`), Admin Analytics (`API-29`), Reviews (`API-18`, `API-30`) & Recall
  5. Android build/manifest config + full-stack Emulator E2E integration test suite
- **Out of Scope:** Production release sign-off ceremonies, store/APK distribution, or load/restore drills.

---

## Requirement & Document Coverage Matrix

| Source Document | Covered IDs | Assigned Phase / Spec Units |
|---|---|---|
| [PRD.md](PRD.md) | `R-01`–`R-06`, `R-08`–`R-14`, `R-16`–`R-18`, `R-22` (P0) | `SPEC-1.2`, `SPEC-2.1`–`SPEC-2.3`, `SPEC-3.1`–`SPEC-3.3`, `SPEC-4.1` |
| [PRD.md](PRD.md) | `R-07`, `R-15`, `R-19`, `R-20`, `R-21` (P1) | `SPEC-2.2`, `SPEC-2.3`, `SPEC-3.2`, `SPEC-3.3`, `SPEC-4.1` |
| [TRD.md](TRD.md) | `TR-01`–`TR-22` (functional & technical) | `SPEC-1.1`–`SPEC-4.1` |
| [ARCHITECTURE.md](ARCHITECTURE.md) | `AD-01`–`AD-15` | `SPEC-1.1` (`AD-11`), `SPEC-1.3` (`AD-09`, `AD-10`), `SPEC-2.1`–`SPEC-2.3` (`AD-01`–`AD-08`, `AD-13`, `AD-15`), `SPEC-3.1`–`SPEC-3.3` (`AD-11`, `AD-12`, `AD-15`), `SPEC-4.1` (`AD-09`, `AD-12`, `AD-14`) |
| [API.md](API.md) | `API-01`–`API-31`, `EV-01`–`EV-07`, `EXT-01`–`EXT-05` | Backend: `SPEC-2.1` (`API-01`–`API-10`, `EXT-03`), `SPEC-2.2` (`API-11`–`API-18`), `SPEC-2.3` (`API-19`–`API-21`, `EV-01`–`EV-07`, `EXT-02`); Rules: `SPEC-1.2` (`API-22`–`API-30`); Client: `SPEC-3.1`–`SPEC-3.3` (fakes) → `SPEC-4.1` (live wiring + `API-31`, `EXT-01`, `EXT-04`, `EXT-05`) |
| [DATABASE.md](DATABASE.md) | `DB-01`–`DB-16`, `DR-01`–`DR-21`, `QR-01`–`QR-44` | `SPEC-1.2` (rules & 16 indexes), `SPEC-1.3` (backup/restore), `SPEC-2.1`–`SPEC-2.3` (all mutations & `DR-01`–`DR-21`) |
| [SECURITY.md](SECURITY.md) | `SC-01`–`SC-16` (code & config controls) | `SPEC-1.1` (`GW-06`), `SPEC-1.2` (`SC-05`, `SC-06`), `SPEC-1.3` (`SC-09`, `SC-15`), `SPEC-2.1`–`SPEC-2.3` (`SC-01`–`SC-04`, `SC-10`–`SC-12`), `SPEC-4.1` (`SC-10`, `SC-14`, `SC-16`) |
| [DESIGN.md](DESIGN.md) | Palette, Typography, Spacing, Radii, Elevation, Dark Mode | Adapted to Flutter Material 3 + Arabic RTL in `SPEC-3.1` and applied across `SPEC-3.2` and `SPEC-3.3` |

---

## Change Log

| Version | Date | Change |
|---|---|---|
| 1.0 | 2026-12-17 | Initial 4-phase, Matt Pocock spec-ready implementation guide synthesized from all 8 project docs |
| 1.1 | 2026-12-17 | Unblocked `SPEC-2.1` from `SPEC-1.2` and added 4-wave Phase 1 + Phase 2 parallel execution plan |
| 2.0 | 2026-12-17 | Removed QA & Release gate phases (`HUMAN-4.2`, `HUMAN-4.3`, `G-01`/`G-02` release ceremonies) to keep the guide streamlined for normal engineering development |
| 2.1 | 2026-12-17 | Replaced Phase 1 + 2 parallel plan with a 3-lane, 5-wave plan covering all 10 units |
| 2.2 | 2026-12-17 | Removed `HUMAN-1.4`; guide now consists of exactly 9 `SPEC-*` units across 4 phases |
| 2.3 | 2026-12-19 | Aligned `SPEC-2.1` (`API-07`), `SPEC-3.1`/`SPEC-3.3` fake/client notes, and added explicit Staff invite replay/race/interruption test expectations for `SPEC-2.1` ticket 4 (GitHub `#36` / `#39`) |
