# Implementation Guide: DAWR (دور)

**Status:** Approved for execution · **Version:** 1.0 · **Date:** 2026-12-17 · **Owner:** Engineering Lead (Ali) · **Reviewers:** Co-developer  
**Source Specs:** [PRD.md](PRD.md) · [TRD.md](TRD.md) · [ARCHITECTURE.md](ARCHITECTURE.md) · [API.md](API.md) · [DATABASE.md](DATABASE.md) · [SECURITY.md](SECURITY.md) · [GIT_WORKFLOW.md](GIT_WORKFLOW.md) · [DESIGN.md](DESIGN.md)

## Overview

This guide organizes the entire DAWR v1 build (P0 and P1) into **4 phases** and **12 spec-ready work units** (9 agent-implementable `SPEC-*` units + 3 human-operated `HUMAN-*` milestones). It is designed around three constraints:

1. **Backend first, zero frontend blockage:** Phase 1 + Phase 2 deliver the entire serverless Firebase backend (`europe-west3`, CQRS-lite, `$0/month`), while **Phase 3 (Isolated Frontend)** has **zero dependency on Phase 2**. Phase 3 builds the entire Flutter Android UI against abstract Riverpod repository interfaces backed by stateful Fake In-Memory Repositories — so frontend work can start on Day 1, run in parallel, or run after the backend without ever waiting on Cloud Functions or live Firebase projects.
2. **Few, coarse phases with clear P0/P1 tagging:** Instead of fragmenting the project into many micro-phases, P0 (Milestone 1 Pilot, `G-01`) and P1 (Milestone 2 Full v1, `G-02`) are tagged inline inside each unit so teams can ship `G-01` as soon as P0 slices are green and roll P1 into `G-02`.
3. **Built natively for Matt Pocock's agent skills (`AGENTS.md`):** Each `SPEC-*` unit is structured as a **Spec Seed** — capturing context pointers, locked decisions, the primary testing seam, suggested tracer-bullet vertical slices, and out-of-scope boundaries without brittle file paths or code snippets — ready to convert directly into GitHub Issue specs and sub-issue ticket graphs via `/to-spec`, `/to-tickets`, and `/implement-spec`.

---

## How to Run This Guide with Matt Pocock's Skills

All specs and tickets live as GitHub Issues on `alisameh05/Dawr` (`docs/agents/issue-tracker.md`) using the five triage labels (`docs/agents/triage-labels.md`).

For each **`SPEC-*`** unit below, run this loop in a fresh session (see `.agents/skills/ask-matt/PHASE-BOUNDARIES.md`):

1. **(Optional) Sharpen edge cases & domain terms:** Run `/grill-with-docs` pointing at the `SPEC-*` section and its linked source docs to resolve any remaining ambiguities and lazily populate `GLOSSARY.md` / `docs/adr/` if needed (`docs/agents/domain.md`).
2. **Publish the Spec Issue:** Run `/to-spec` to synthesize the unit into a GitHub Issue labeled `ready-for-agent` (Problem Statement, Solution, User Stories, Implementation Decisions, Testing Seams, Out of Scope).
3. **Break into Tracer-Bullet Tickets:** Run `/to-tickets #<spec-issue>` to split the spec into vertical-slice sub-issues with native GitHub `--blocked-by` edges, labeled `ready-for-agent`.
4. **Implement on an Integration Branch:** Run `/implement-spec #<spec-issue>` to execute the ticket frontier in parallel TDD subagents (worktrees), run `/code-review`, and open a PR targeting `develop` (`GW-01`, `GW-03`, `GW-04`).
5. **For `HUMAN-*` units:** File as `ready-for-human` GitHub Issues (and optionally generate a step-by-step interactive shell script via `/wizard` for GCP/Firebase Console provisioning and release steps).

---

## Phase Map & Dependency Graph

```mermaid
flowchart LR
    subgraph P1["Phase 1: Foundation, Firebase & CI"]
        S11["SPEC-1.1: Monorepo Scaffold & CI (P0)"]
        S12["SPEC-1.2: Firestore Rules & Indexes (P0)"]
        S13["SPEC-1.3: Privacy Site & Backup CLI (P0/P1)"]
        H14["HUMAN-1.4: GCP/Firebase Bootstrap & Rulesets (P0)"]
    end

    subgraph P2["Phase 2: Complete Backend (europe-west3)"]
        S21["SPEC-2.1: Shared Domain, Auth, Orgs & Team (P0)"]
        S22["SPEC-2.2: Queues, Customer Join & Reviews (P0/P1)"]
        S23["SPEC-2.3: Live Ops, Workers & Push Alerts (P0/P1)"]
    end

    subgraph P3["Phase 3: Isolated Frontend (Zero Backend Dependency)"]
        S31["SPEC-3.1: App Shell, DESIGN.md Theme, RTL & Fake Seam (P0)"]
        S32["SPEC-3.2: Auth, Onboarding & Customer UI (P0/P1)"]
        S33["SPEC-3.3: Provider, Live Ops, Poster & Analytics UI (P0/P1)"]
    end

    subgraph P4["Phase 4: Integration, QA & Releases"]
        S41["SPEC-4.1: Firebase Repo Wiring & Android Hardening (P0/P1)"]
        H42["HUMAN-4.2: Staging QA & G-01 Pilot Release v0.1.0 (P0)"]
        H43["HUMAN-4.3: Load/Restore, App Check & G-02 v1.0.0 (P0/P1)"]
    end

    S11 --> S12
    S11 --> S13
    S11 --> H14
    S12 --> H14

    S12 --> S21
    S21 --> S22
    S22 --> S23

    S11 --> S31
    S31 --> S32
    S31 --> S33

    S23 --> S41
    S32 --> S41
    S33 --> S41

    S41 --> H42
    S13 --> H42
    H14 --> H42
    H42 --> H43
```

| Phase | Track | Can Start When | Primary Verification Seam | Exit Milestone |
|---|---|---|---|---|
| **Phase 1: Foundation, Firebase & CI** | Shared + Ops | Immediately | CI pipeline, Firestore Rules Emulator, Backup crypto tests | Green `ci-gate`, locked `Access Rules`, live `dawr-staging`/`dawr-prod` |
| **Phase 2: Complete Backend** | Backend (`functions/`) | After `SPEC-1.2` | Firebase Emulator Suite (`Auth`, `Firestore`, `Functions`) + unit tests | All `API-01`–`API-21`, `EV-01`–`EV-07`, `EXT-02`–`EXT-03` green on Emulator |
| **Phase 3: Isolated Frontend** | Frontend (`app/`) | After `SPEC-1.1` *(independent of Phase 2)* | Flutter widget/flow tests against Fake In-Memory Repositories | Full Customer, Staff & Admin app runnable standalone in Arabic RTL & English LTR |
| **Phase 4: Integration, QA & Releases** | Full-Stack + Release | After Phase 2 + Phase 3 | Emulator E2E → `dawr-staging` 4G QA → `dawr-prod` | `G-01` Pilot (`v0.1.0+1`) and `G-02` Public Android v1 (`v1.0.0+N`) shipped |

> **Fast-track note for Milestone 1 (`G-01` Pilot):** Every unit tags P1 items explicitly (`API-18` Reviews, `API-21` `recall`, `API-28` History, `API-29` Admin multi-day Analytics, `API-30` Reviews list, `R-07` Printable QR Poster). If you want to ship `G-01` faster under the 3-day pilot target, execute only the `[P0]` tickets inside `SPEC-2.2`–`SPEC-4.1` first, ship `HUMAN-4.2`, then finish the `[P1]` tickets and ship `HUMAN-4.3`.

---

## Phase 1: Foundation, Firebase Bootstrap & CI

**Goal:** Establish the monorepo structure, automated CI/secret guards, zero-client-write `Access Rules`, static `Privacy Site`, encrypted `Backup CLI`, and regional `europe-west3` Firebase environments so both Backend (Phase 2) and Isolated Frontend (Phase 3) can execute cleanly.

### SPEC-1.1: Monorepo Scaffold, Lint Boundaries & GitHub Actions CI
- **Priority:** `P0` · **Triage Label:** `ready-for-agent` · **Blocked by:** None
- **Context Pointers:** [ARCHITECTURE.md](ARCHITECTURE.md) (`AD-11`, Code structure), [GIT_WORKFLOW.md](GIT_WORKFLOW.md) (`GW-01`, `GW-04`, `GW-05`, `GW-06`), [SECURITY.md](SECURITY.md) (`SC-08`, `SC-14`)
- **User-Facing / Engineering Scope:**
  - Initialize the five monorepo packages (`app/`, `functions/`, `firebase/`, `hosting/`, `scripts/backup/`) plus Firebase project configuration (`.firebaserc` aliases for `staging` and `prod`, `firebase.json` wiring Emulators, Firestore, Functions, Hosting).
  - Configure architectural import enforcement (`AD-11`): ESLint `no-restricted-imports` in `functions/` (`shared/` pure, `integrations/` isolated from `commands/`/`timers/`/`scheduled/`) and `dart analyze` (`flutter_lints`) in `app/`.
  - Establish root `.gitignore` secret/artifact protections (`GW-06`: `.env*`, `*.jks`, `*.keystore`, `key.properties`, `*service-account*.json`, `build/symbols/`, `backups/`, `*.bak.enc`).
  - Author the GitHub Actions Linux CI pipeline (`GW-05`): always-on `pr-meta` (Conventional Commit PR titles + Release PR source check), `secret-scan` (`gitleaks`), `forbidden-files`, path-filtered `app-ci`, `functions-emulator-ci`, `hosting-ci`, `backup-cli-ci` on `develop` PRs, unfiltered full suite on `main`/Release PRs, and single required `ci-gate` aggregator.
- **Locked Implementation Decisions:**
  - Node.js 22 LTS + TypeScript strict mode for `functions/` and `scripts/backup/`; Flutter 3.x / Dart 3.x for `app/`.
  - Standard `ubuntu-latest` runners only (`$0/month` on public `alisameh05/Dawr`).
  - Concurrency cancel-in-progress enabled on PRs with Flutter, Gradle, and npm caching.
- **Primary Testing Seam:** Running each package's lint/build/test command locally and validating the CI workflow graph (including intentional negative check that `forbidden-files` and `no-restricted-imports` reject violations).
- **Suggested Tracer-Bullet Tickets (`/to-tickets`):**
  1. Monorepo package skeletons, root `.gitignore`, and Firebase Emulator config (`firebase.json` / `.firebaserc`)
  2. Backend ESLint boundary rules (`AD-11`) & Flutter `flutter_lints` setup
  3. GitHub Actions CI coordinator (`pr-meta`, `secret-scan`, `forbidden-files`, path-filtered package jobs, `ci-gate`)
- **Out of Scope:** Domain logic, Firestore rules, Flutter UI screens, or deploying to live GCP projects.

---

### SPEC-1.2: Cloud Firestore Access Rules & Composite Indexes
- **Priority:** `P0` · **Triage Label:** `ready-for-agent` · **Blocked by:** `SPEC-1.1`
- **Context Pointers:** [DATABASE.md](DATABASE.md) (`DB-01`–`DB-15`, `DR-18`, `DR-20`, `QR-01`–`QR-43`, `MG-02`), [SECURITY.md](SECURITY.md) (`SC-04`, `SC-05`, `SC-06`, `TH-01`, `TH-02`, `TH-04`), [API.md](API.md) (`API-22`–`API-30`)
- **User-Facing / Engineering Scope:**
  - Author read-only `Cloud Firestore` `Access Rules` enforcing default deny and zero direct client writes across all 15 collections (`DB-01`–`DB-15`).
  - Implement exact `allow get` / `allow list` policies from [SECURITY.md](SECURITY.md) `SC-05`: Customer self-read (`DB-01`, own `DB-10`), zero-PII `DB-09` single-doc read (no list), live active-Org Admin reads (`DB-03`, `DB-04`, `DB-05`, `DB-07`, `DB-10`, `DB-12`, `DB-13`), live assigned-Staff reads (`DB-03`, self `DB-04`, `DB-07` via `assignedStaffUids` with 0 `get()`, active-session `DB-10`, Today-only `DB-12` via `request.time < staffReadableUntil` plus `resource == null` empty-day branch), and complete client denial on server-only collections (`DB-02`, `DB-06`, `DB-08`, `DB-11`, `DB-14`, `DB-15`).
  - Declare all **16 composite indexes** required by `QR-06`, `QR-08`, `QR-09`, `QR-13`–`QR-15`, `QR-21`–`QR-23`, `QR-25`, `QR-30`, `QR-31`, and `QR-35`–`QR-38`.
- **Locked Implementation Decisions:**
  - Immutable `request.auth.token.role` Custom Claim checked on every rule; Org/Staff membership always checked live against `DB-03`/`DB-04`/`DB-07` (`AD-05`).
  - Soft-deleted Organizations (`deletedAt != null`) immediately fail Provider reads.
  - Every `allow list` predicate must be statically provable against the exact query filters in `API-23`–`API-30`.
- **Primary Testing Seam:** `@firebase/rules-unit-testing` running against the local Firestore Emulator across **6 personas** (Unauthenticated, Customer A, Customer B, Assigned Staff, Unassigned/Removed Staff, Org A Admin, Org B Admin), verifying both positive reads for every `API-22`–`API-30` query shape and negative write/cross-tenant/PII/empty-day/expired-day denials.
- **Suggested Tracer-Bullet Tickets (`/to-tickets`):**
  1. Firestore composite indexes declaration (all 16 indexes) + base default-deny & zero-write rules harness
  2. Identity, Organization, Team & Queue `Access Rules` (`DB-01`–`DB-09`) with 6-persona Emulator tests
  3. Tickets, Today-only `DB-12` (`resource == null` & DST boundary), Private Reviews (`DB-13`), and control collection denials (`DB-10`–`DB-15`)
- **Out of Scope:** Cloud Functions write implementations (Phase 2) and live staging deployment (`HUMAN-1.4`).

---

### SPEC-1.3: Static Privacy Site, `/q/*` Fallback & Encrypted Backup CLI
- **Priority:** `P0` (Hosting `/q/*` + Backup CLI) & `P1` (Full Privacy Policy for `G-02`) · **Triage Label:** `ready-for-agent` · **Blocked by:** `SPEC-1.1`
- **Context Pointers:** [ARCHITECTURE.md](ARCHITECTURE.md) (`AD-09`, `AD-10`, `AD-15`), [SECURITY.md](SECURITY.md) (`SC-09`, `SC-15`, `TH-06`, `TH-10`, `TH-12`), [DATABASE.md](DATABASE.md) (Backup and restore), [GIT_WORKFLOW.md](GIT_WORKFLOW.md) (`GW-05`, `GW-09`)
- **User-Facing / Engineering Scope:**
  - **Privacy Site (`hosting/`):** Static bilingual (Arabic RTL + English LTR) Privacy Policy page (explicitly disclosing `R-02` 24-hour live PII erasure and `SC-09` 30-day encrypted off-cloud disaster-recovery backup retention) and static `/q/*` landing page guiding native-camera QR scanners to install DAWR without cookies, analytics, or inline scripts.
  - **Hosting Security Headers (`firebase.json`):** Enforce `Referrer-Policy: no-referrer`, `X-Robots-Tag: noindex, nofollow, noarchive` on `/q/**`, HSTS, `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`, and zero-script `Content-Security-Policy` (`SC-15`).
  - **Backup CLI (`scripts/backup/`):** TypeScript Admin SDK export/restore CLI authenticating exclusively via ADC (`SC-09`, zero static SA JSON keys), exporting all 15 collections (`DB-01`–`DB-15`) in memory, encrypting via Node.js `crypto` `scrypt` (`N=16384, r=8, p=1`, 32-byte salt) + `AES-256-GCM` (12-byte IV, 16-byte auth tag) into a versioned envelope outside Git, computing SHA-256 receipt, and restoring in 400-doc batches preserving native Firestore `Timestamp` types.
- **Locked Implementation Decisions:**
  - Zero external crypto binaries or paid GCS buckets (`AD-10`, `TR-20`).
  - Passphrase read interactively via hidden stdin prompt (never CLI args or `.env`).
  - Static HTML/CSS only on `Privacy Site`; zero inline `<script>` tags verified in `hosting-ci`.
- **Primary Testing Seam:** Automated `hosting-ci` static/header verifier + `Backup CLI` unit tests (round-trip encrypt/decrypt, wrong passphrase rejection, ciphertext/tag tamper rejection) and Firestore Emulator export → wipe → restore round-trip preserving document IDs and `Timestamp` fidelity.
- **Suggested Tracer-Bullet Tickets (`/to-tickets`):**
  1. Bilingual `Privacy Site` (`/privacy` + `/q/*` fallback), `SC-15` headers, and automated `hosting-ci` verification script
  2. `Backup CLI` crypto envelope (`scrypt` + `AES-256-GCM`) with round-trip and tamper-rejection unit tests
  3. `Backup CLI` Firestore export/restore (400-doc batches + `Timestamp` serialization) verified end-to-end against Firestore Emulator
- **Out of Scope:** Executing live production backups (`HUMAN-4.2` / `HUMAN-4.3`) or Firebase Hosting deploy (`HUMAN-1.4`).

---

### HUMAN-1.4: Greenfield Cloud Bootstrap (`dawr-staging` & `dawr-prod`) & GitHub Governance
- **Priority:** `P0` · **Triage Label:** `ready-for-human` (can generate interactive guide via `/wizard`) · **Blocked by:** `SPEC-1.1`, `SPEC-1.2`
- **Context Pointers:** [GIT_WORKFLOW.md](GIT_WORKFLOW.md) (`GW-01`, `GW-02`, `GW-07`, `GW-08`), [DATABASE.md](DATABASE.md) (`MG-01`–`MG-04`), [SECURITY.md](SECURITY.md) (`SC-01`, `SC-07`, `SC-08`, `SC-13`, `SC-14`), [TRD.md](TRD.md) (`TR-20`, `TR-23`)
- **Checklist (execute on `dawr-staging` first, verify, then repeat on `dawr-prod`):**
  - [ ] Create `develop` branch from `main`; configure GitHub Branch Rulesets on `main` and `develop` (`ci-gate` required, squash on `develop`, merge-commit on `main`, Secret Scanning + Push Protection + Dependabot enabled per `GW-02`).
  - [ ] `MG-01`: Create `Cloud Firestore` (Native mode) strictly in **`europe-west3` (Frankfurt)**; enable Firebase Auth (Email+Password, Google Sign-In, Email Enumeration Protection, 8-char Password Policy `SC-01`); configure GCP Billing alerts at `$1` and `$5` routed to both developers (`TR-20`).
  - [ ] `MG-02`: Deploy `firebase/firestore.rules` and `firebase/firestore.indexes.json` via local 2FA ADC before any function deploys.
  - [ ] `MG-03`: Provision least-privilege service accounts (`dawr-cmd-sa`, `dawr-worker-sa`, `dawr-invoker-sa` per `SC-07`); create `Secret Manager` `gmail-smtp-config` in `europe-west3` (1 active version per env `AD-15`); configure Artifact Registry `keepCount: 3` cleanup policy (`TR-20`); set up `Cloud Monitoring` (`> 1%` function error rate, `EV-02` failure, SMTP failure) and `Crashlytics` alerts (`TR-23`).
  - [ ] `MG-04`: Publish initial `Firebase Remote Config` defaults (`API-31`); generate separate `staging` and `prod` Android `.jks` keystores stored in password managers (`SC-14`); register SHA-256 fingerprints in Play Integrity `Firebase App Check` (monitor mode for M1 `SC-13`).

---

## Phase 2: Complete Backend (`europe-west3`, P0 + P1)

**Goal:** Deliver the entire server-authoritative backend (`Command API` `API-01`–`API-21`, `Timer Worker` `EV-01`, `Maintenance Scheduler` `EV-02`, `Notification Dispatcher` `EV-03`–`EV-07`, `Email Dispatcher` `EXT-03`) verified completely against the Firebase Emulator Suite. Every state transition, cap, rate limit, concurrency lock, Adaptive ETA calculation, and PII boundary is proven before touching the Flutter client.

### SPEC-2.1: Shared Domain Core, Identity, Accounts, Organizations & Team
- **Priority:** `P0` · **Triage Label:** `ready-for-agent` · **Blocked by:** `SPEC-1.2`
- **Context Pointers:** [API.md](API.md) (`API-01`–`API-10`, Errors, Reliability, `EXT-01`, `EXT-03`), [DATABASE.md](DATABASE.md) (`DB-01`–`DB-06`, `DB-14`–`DB-16`, `DR-01`–`DR-03`, `DR-05`, `DR-07`, `DR-19`, `DR-21`), [SECURITY.md](SECURITY.md) (`SC-01`–`SC-04`, `SC-06`, `SC-08`, `SC-10`, `SC-11`, `SC-12`), [ARCHITECTURE.md](ARCHITECTURE.md) (`AD-01`, `AD-05`, `AD-07`, `AD-08`, `AD-13`, `AD-15`)
- **User-Facing / Engineering Scope:**
  - **Shared pure domain utilities (`functions/src/shared/`):** Adaptive ETA rolling-window & outlier filter (`R-16`, `DR-15`), `Africa/Cairo` DST-aware calendar date / hour / `staffReadableUntil` computation (`AD-06`, `DR-18`), CSPRNG unambiguous code generator (`A-HJ-NP-Z2-9`, 6-char Queue / 8-char Invite `SC-11`), strict request validators & canonical `HttpsError` (`ErrorDetails`) factory, PII-free structured logger (`SC-10`), transactional `DB-14` fixed-window rate-limit helper (`SC-11`), and transactional `DB-15` 24h `requestId` idempotency helper (`TR-03`).
  - **Identity & Account Callables:**
    - `API-01` (`registerUser`): Set immutable `role` Custom Claim (`customer` | `service_provider`), create `DB-01`/`DB-02`, idempotent on same role, reject opposite role with `role_immutable`, `checkRevoked: true` guard (`SC-02`, `SC-03`).
    - `API-02` (`updateUserProfile`): Partial update for `displayName`, `language`, `fcmToken` (with explicit `null` clear), mirroring `displayName` to `DB-04` (Staff) or active `DB-10` Tickets (`<= 3` for Customer).
    - `API-03` (`deleteAccount`): Require `auth_time <= 300s` + `"DELETE"`, block Admin if Org not soft-deleted (`org_must_be_deleted`), cancel active Customer Tickets (`<= 3`) updating projections/stats/approaching alerts, remove Staff membership & `assignedStaffUids`, delete `DB-01`/`DB-02`, batch-anonymize historical `DB-10` (`400`/batch → `"Deleted User"`), `revokeRefreshTokens`, delete `DB-16` Auth user (`AD-13`, `SC-03`, `SC-10`).
  - **Organization & Team Callables + `Email Dispatcher`:**
    - `API-04` (`createOrganization`): Require `email_verified == true` (`SC-01`), single-Org check, `requestId` idempotency, bilingual name validation (`DR-03`).
    - `API-05` (`updateOrganization`): Update Org profile and mirror bilingual names to all active `DB-09` projections.
    - `API-06` (`deleteOrganization`): Require `auth_time <= 300s` + `"DELETE"`, verify all Org Queues are `closed`/`archived` with 0 active Tickets, remove all `DB-04`, revoke pending `DB-05` + delete `DB-06`, archive `DB-07` + delete `DB-08`/`DB-09`, clear affected `DB-01`, soft-delete `DB-03` (`deletedAt`, `purgeChildrenAt = +30d`).
    - `API-07` (`createStaffInvite`) + `Email Dispatcher` (`EXT-03`): Enforce Staff cap (`staffCount + pendingInvites <= 10`, `DR-05`), `requestId` idempotency, atomic `DB-06` uniqueness, optional inline Gmail SMTP send (reading `gmail-smtp-config` secret, 10s timeout, HTML-escaping + CRLF stripping, `10/24h` per-Org `DB-14` `inviteEmail` cap) returning `emailSent: false` without rollback on failure/cap (`TR-08`, `AD-07`).
    - `API-08` (`revokeStaffInvite`), `API-09` (`redeemStaffInvite` with `5/60s` rate limit, `email_verified`, `customer_cannot_redeem_invite`, atomic `DB-06` delete + `DB-04` create + `DB-07.assignedStaffUids` mirror), `API-10` (`manageStaffMember` `assignQueues`/`remove` with instant revocation).
- **Locked Implementation Decisions:**
  - All Callables deployed to `europe-west3`, `maxInstances: 10`, bound to `dawr-cmd-sa`, `enforceAppCheck` toggled via environment flag (`false` M1 → `true` M2 per `SC-13`).
  - Only `API-07` binds the `gmail-smtp-config` secret (`SC-07`, `SC-08`).
- **Primary Testing Seam:** Pure unit tests for `shared/` utilities + Firebase Emulator Suite (`Auth`, `Firestore`, `Functions`) calling `API-01`–`API-10` directly with an injectable/mocked SMTP transport for `Email Dispatcher`.
- **Suggested Tracer-Bullet Tickets (`/to-tickets`):**
  1. Shared pure domain engine (Adaptive ETA, Cairo time/DST, validators, CSPRNG, `ErrorDetails`, rate-limit & idempotency helpers)
  2. Identity lifecycle (`API-01` register, `API-02` profile update, `API-03` synchronous account deletion & anonymization)
  3. Organization lifecycle (`API-04` create, `API-05` update + projection mirror, `API-06` safe soft-delete)
  4. Staff invites, `Email Dispatcher` graceful fallback, redemption & instant revocation (`API-07`–`API-10`)
- **Out of Scope:** Queue CRUD (`SPEC-2.2`), Ticket operations (`SPEC-2.2`/`SPEC-2.3`), FCM notifications (`SPEC-2.3`).

---

### SPEC-2.2: Queue Management, Customer Queueing & Reviews
- **Priority:** `P0` (`API-11`–`API-17`) + `P1` (`API-18`) · **Triage Label:** `ready-for-agent` · **Blocked by:** `SPEC-2.1`
- **Context Pointers:** [API.md](API.md) (`API-11`–`API-18`, Errors, Reliability), [DATABASE.md](DATABASE.md) (`DB-07`–`DB-11`, `DB-13`–`DB-15`, `DR-04`, `DR-06`, `DR-08`–`DR-10`, `DR-17`, `DR-21`), [SECURITY.md](SECURITY.md) (`SC-11`, `SC-12`, `TH-05`–`TH-07`), [PRD.md](PRD.md) (`R-05`, `R-06`, `R-08`, `R-10`, `R-21`)
- **User-Facing / Engineering Scope:**
  - **Queue Configuration Callables (`P0`):**
    - `API-11` (`createQueue`): `requestId` idempotency, enforce 5-active-Queue cap (`DR-04`) and unique active `prefix` (`DB-03.activePrefixes`, `DR-06`), generate unique 6-char `fallbackCode` in `DB-08` (`DR-08`) + Hosting `qrUrl`, create `DB-07` (`closed`) and zero-PII `DB-09` projection.
    - `API-12` (`updateQueueConfig`): Update rules immediately without canceling active Tickets; allow `prefix` edit only when `status == 'closed'`; sync `DB-09` names, `capacityCap`, and cold-start `effectiveAvgServiceMinutes`.
    - `API-13` (`regenerateQueueCode`): Atomically delete old `DB-08` and create new `DB-08` + update `DB-07` so old posters immediately fail `API-15`/`API-16` (`TR-02`) while active Tickets remain intact.
    - `API-14` (`archiveQueue`): Require `status == 'closed'` and 0 active Tickets; decrement `activeQueueCount`, free `prefix`, delete `DB-08`, strip `queueId` from `DB-04`/`DB-01` `assignedQueueIds`.
  - **Customer Queueing Callables (`P0`):**
    - `API-15` (`lookupQueue`): Per-`uid` `10/60s` rate limit (`DB-14`), parse raw 6-char code or Hosting QR URL, resolve `DB-08` + `DB-09` + check `QR-21` for `existingTicketId`, return `QueuePreview`.
    - `API-16` (`joinQueue`): Per-`uid` `5/60s` rate limit, serialize on `DB-01.lastJoinAt` (`DR-09`) and `DB-07` (`DR-10`), check active `DB-08` code, `open` status, `capacityCap`, `DB-11` 5-min cooldown, max 1/Queue (return `already_in_queue` with `existingTicketId`), max 3 across Queues; issue next sequential Ticket (`[PREFIX]-001`, continuing `1000+`) in `DB-10` and append opaque `ticketId` to `DB-09.waitingTicketIds`.
    - `API-17` (`cancelTicket`): Customer self-cancels own `Waiting` or `Called` Ticket (`Serving` rejected with `ticket_already_serving`), clears active slot if `Called`, removes from `DB-09`, writes 5-min `DB-11` cooldown, increments `DB-12.canceledCount`, auto-closes `Draining` Queue if last active, and triggers approaching-turn check.
  - **Post-Service Reviews (`P1`):**
    - `API-18` (`submitReview`): Verify Ticket ownership, `status == 'completed'` (reject `completed_auto_closed`/`missed`/`canceled`), `reviewed == false`, and `now <= completedAt + 24h`; atomically flip `DB-10.reviewed = true` and create zero-PII immutable `DB-13` Review (`DR-17`).
- **Locked Implementation Decisions:**
  - Single-transaction atomicity for all joins/cancellations/rotations (`AD-01`, `TR-03`).
  - Zero Customer PII ever enters `DB-09` (`AD-04`) or `DB-13` (`SC-06`).
- **Primary Testing Seam:** Firebase Emulator Suite Callable integration tests covering normal paths, all error codes (`queue_code_invalid`, `queue_paused`, `queue_closed`, `queue_capacity_reached`, `already_in_queue`, `active_ticket_limit_reached`, `rejoin_cooldown_active`, `ticket_already_serving`, `review_window_expired`), and parallel contention races (simultaneous joins on same Queue and across different Queues).
- **Suggested Tracer-Bullet Tickets (`/to-tickets`):**
  1. Queue configuration, code rotation & archiving (`API-11`–`API-14`)
  2. Queue discovery & atomic Customer join with concurrency/cap/cooldown guardrails (`API-15`, `API-16`)
  3. Customer self-cancellation & draining auto-close (`API-17`)
  4. `[P1]` One-time private post-service Review submission (`API-18`)
- **Out of Scope:** Staff serving transitions, Auto-Skip worker, Maintenance scheduler, and FCM push sending (`SPEC-2.3` wires push hooks into `API-17`/`API-03` cleanly via `Notification Dispatcher`).

---

### SPEC-2.3: Live Queue Operations, Auto-Skip Worker, Maintenance Scheduler & Push Alerts
- **Priority:** `P0` (`API-19`–`API-21` core, `EV-01`–`EV-07`) + `P1` (`API-21` `recall`) · **Triage Label:** `ready-for-agent` · **Blocked by:** `SPEC-2.2`
- **Context Pointers:** [API.md](API.md) (`API-19`–`API-21`, `EV-01`–`EV-07`, `EXT-02`), [DATABASE.md](DATABASE.md) (`DB-07`, `DB-09`, `DB-10`, `DB-12`, `DR-10`–`DR-16`), [ARCHITECTURE.md](ARCHITECTURE.md) (`AD-02`, `AD-03`, `AD-06`, `AD-07`), [SECURITY.md](SECURITY.md) (`SC-07`, `SC-10`, `SC-12`), [PRD.md](PRD.md) (`R-11`–`R-17`)
- **User-Facing / Engineering Scope:**
  - **`Notification Dispatcher` (`functions/src/integrations/notifications/`, `P0`):** Inline best-effort FCM HTTP v1 sender (`EXT-02`, Android channel `dawr_queue_alerts`, `priority: "high"`, UUID v4 `eventId` for client dedup) localized into `DB-01.language` (`ar`/`en`) for `EV-03` (`turn_approaching`), `EV-04` (`turn_called`), `EV-05` (`ticket_missed`), `EV-06` (`queue_paused`), and `EV-07` (`queue_closed_canceled`). Never throws back to roll back transactions; logs stale tokens cleanly (`AD-07`, `TR-09`). Wire `EV-03` approaching-turn trigger into `API-17` and `API-03` as well.
  - **Staff/Admin Live Operator Callables:**
    - `API-19` (`addWalkInTicket`, `P0`): Idempotent `requestId`, enforces live Admin/assigned Staff auth, `open` status, `capacityCap`, issues sequential Walk-in Ticket (`isWalkIn: true`, optional `<= 40`-char label) into `DB-10` + `DB-09` (no FCM).
    - `API-20` (`transitionQueueStatus`, `P0`): `open` (resets counter to `0` & starts new `sessionId`), `pause` (blocks joins + dispatches `EV-06`), `resume`, `closeDrain` (auto-closes if 0 active), `closeCancel` (blocks if any Ticket is `serving`, two-phase gate + 400-doc idempotent cancel batches + `DB-12` updates + `EV-07`).
    - `API-21` (`advanceTicket`, `P0` + `P1 recall`):
      - `callNext` (`P0`, `requestId` idempotent): Verifies empty active slot (`DR-11`), pops earliest `Waiting` Ticket, sets `called` + `graceExpiresAt` + UUID v4 `callNonce`, flips `approachingAlertSent` atomically on newly eligible Ticket (`DR-16`), enqueues delayed `EV-01` Cloud Task, dispatches `EV-04` & `EV-03`.
      - `startServing` (`P0`): `called` → `serving`, clears `callNonce`, records `servingStartedAt` & `waitDurationSeconds`.
      - `complete` (`P0`): `serving` → `completed`, computes `serviceDurationSeconds`, updates `DB-07.rollingValidServiceSeconds` (max 20 valid samples) & `effectiveAvgServiceMinutes` (`DR-15`), mirrors `DB-09`, updates `DB-12` (including `Africa/Cairo` `hourlyCounts` & `staffReadableUntil`), auto-closes `Draining` Queue if last active.
      - `skip` (`P0`): `called` → `missed`, clears active slot without auto-calling next, updates `DB-09`/`DB-12`, auto-closes `Draining` if last active, dispatches `EV-05`.
      - `recall` (`P1`): Same-session `missed` → `called` when Queue is `open`/`draining` and active slot empty; decrements `DB-12.missedCount`, clears `finalizedAt`/`purgeAt`, generates fresh `callNonce`, enqueues `EV-01`, dispatches `EV-04`.
  - **`Timer Worker` (`EV-01` `autoSkipGraceTimer`, `P0`):** `onTaskDispatched` (`europe-west3`, `dawr-worker-sa`, `maxInstances: 2`, OIDC-only ingress, 5 retries / 5s–30s backoff). Idempotently checks `status == 'called' && callNonce == payload.callNonce`; if changed, returns `200` no-op; otherwise marks `missed`, clears active slot (no auto-call next), updates `DB-09`/`DB-12`, auto-closes `Draining` if last active, dispatches `EV-05` (`AD-02`, `TR-04`, `NFR-05`).
  - **`Maintenance Scheduler` (`EV-02` `hourlyMaintenanceSweep`, `P0`):** Single hourly `onSchedule` (`0 * * * *`, `Africa/Cairo`, `europe-west3`, `dawr-worker-sa`, `maxInstances: 1`, `AD-03`). Every hour: auto-close `Serving` Tickets past 4h (`completed_auto_closed`, excluded from ETA/avg duration/completion rate). During `00:00` Cairo hour: idempotent midnight reset of all non-`closed` Queues (cancel `Waiting`/`Called` + `EV-07`, auto-close `Serving`, set `closed`, reset counters) + standard batched deletes for 12-month `DB-10`/`DB-12`, 30-day `DB-05` & deleted-Org children, and expired `DB-11`/`DB-14`/`DB-15` (`TR-05`, `TR-11`).
- **Locked Implementation Decisions:**
  - Strictly 1 `Cloud Scheduler` job per environment (2 of 3 free billing-account jobs across `staging` + `prod`, `AD-03`).
  - Standard Firestore deletes in 400-doc batches (never billed Managed TTL, `AD-03`, `TR-20`).
  - `EV-01` and `EV-02` deny `allUsers` ingress (`SC-07`).
- **Primary Testing Seam:** Firebase Emulator Suite integration tests with injectable/mocked FCM sender and Cloud Tasks enqueue/dispatch harness, verifying full serving lifecycle, `startServing` vs `cancelTicket` vs `EV-01` races, Adaptive ETA convergence, Cairo midnight/DST sweeps, and retention purges.
- **Suggested Tracer-Bullet Tickets (`/to-tickets`):**
  1. `Notification Dispatcher` (`EV-03`–`EV-07` bilingual templates, dedup flag, best-effort error isolation)
  2. Walk-in Tickets & Queue status state machine (`API-19`, `API-20` open/pause/resume/drain/closeCancel)
  3. Ticket serving lifecycle, Adaptive ETA updates & Daily Stats (`API-21`: `callNext`, `startServing`, `complete`, `skip`)
  4. `Timer Worker` (`EV-01` idempotent `callNonce` Auto-Skip + race tests) & `Maintenance Scheduler` (`EV-02` stuck auto-close, Cairo midnight reset, retention purges)
  5. `[P1]` Same-session `recall` transition (`API-21` `recall` + `DB-12.missedCount` reversal)
- **Out of Scope:** Flutter client wiring (`SPEC-4.1`) and live Cloud Tasks/Scheduler IAM deployment (`HUMAN-4.2`).

---

## Phase 3: Isolated Frontend (Flutter Android, Zero Backend Dependency, P0 + P1)

**Goal:** Build the complete, polished, bilingual (Arabic RTL / English LTR) Flutter Android application **completely isolated from Phase 2**. Every screen, user journey, state transition, offline lock, in-app alert, QR poster export, and chart runs against **abstract Riverpod repositories + stateful Fake In-Memory Repositories** (`AD-11`), allowing parallel or standalone frontend development and fast widget/flow testing without any Firebase backend running.

### SPEC-3.1: Flutter App Shell, `DESIGN.md` Material 3 Theme, RTL/LTR & Fake Repository Seam
- **Priority:** `P0` · **Triage Label:** `ready-for-agent` · **Blocked by:** `SPEC-1.1` *(Zero dependency on Phase 2)*
- **Context Pointers:** [DESIGN.md](DESIGN.md) (all sections), [ARCHITECTURE.md](ARCHITECTURE.md) (`AD-04`, `AD-09`, `AD-11`, `AD-12`), [TRD.md](TRD.md) (`TR-06`, `TR-07`, `TR-17`, `TR-18`, `TR-19`, `TR-22`), [API.md](API.md) (Errors, Shared Objects, `API-31`)
- **User-Facing / Engineering Scope:**
  - **`DESIGN.md` → Flutter Material 3 + Arabic RTL Theme (`core/theme/`):**
    - Palette: Canvas `#FFFFFF`, Surface Gray `#F7F7F7`, Surface Gray 2 / Divider `#EBEBEB`; Warm Dark Mode (`#121212` canvas, `#1C1C1E` surface 1, `#2A2A2A` surface 2, `#2C2C2E` divider, `#DDDDDD`/`#A0A0A0` text); Primary CTA Coral `#FF385C` (pressed `#E31C5F`), Brand/Splash Rausch `#FF5A5F`, Text Hof `#484848` / Foggy `#767676` / Ink Black `#222222`; Semantic accents paired with icons & text labels (`TR-19`): Success `#008A05`, Warning `#FFB400`, Error `#C13515`, Info `#428BFF`, Babu `#00A699` (Walk-in badge).
    - Typography: `Plus Jakarta Sans` (English LTR) paired with `Cairo` or `IBM Plex Sans Arabic` (Arabic RTL), mapping `DESIGN.md` weights (400/500/700/800), editorial scale, WCAG AA contrast (`TR-19`), and OS font-scaling safety without clipping Ticket numbers or primary single-tap buttons.
    - Geometry & Depth: 4pt spacing scale, `8pt` primary CTAs & inputs (`>= 48pt` tap height), `16pt` hero Ticket/Queue cards, `24pt` bottom sheets, `500pt` filter/status pills, whispered shadows (`rgba(0,0,0,0.08)`), Material/Lucide icons mirroring cleanly in RTL.
  - **Bilingual Localization (`core/l10n/`):** Full Arabic (RTL) + English (LTR) string catalogs (`R-22`, `TR-18`), OS-locale default on first launch, live switching persisted in `Shared Preferences` without sign-out, dual-language Org/Queue name fallback helper, and complete `ErrorDetails.errorCode` → localized copy mapper (`API.md` Errors).
  - **Core Services & Routing (`core/`):**
    - `go_router` role-locked route graph (`StartupGate` → `Auth/Onboarding` → strictly separated `Customer` shell vs. `Service Provider` onboarding/Staff/Admin shells, `AD-11`, `R-01`).
    - Pure Dart domain models matching `API.md` Shared Objects + deterministic on-device Adaptive ETA & position calculator (`R-16`, `TR-07`).
    - `OfflineGuard` Riverpod provider (`AD-12`: combines connectivity state + cache flag, renders persistent localized offline banner, exposes `canMutate` to disable all mutation buttons).
    - `StreamDiffAlertEngine` (`AD-12`: watches active Ticket/Queue streams and fires in-app alert banners + bundled `audioplayers` chime on approaching/called/missed/paused/closed transitions, deduplicated by `eventId`).
  - **Isolated Repository Seam + Fake In-Memory Repositories:**
    - Define abstract interfaces (`AuthRepository`, `OrganizationRepository`, `QueueOpsRepository`, `CustomerTicketRepository`, `AnalyticsRepository`, `ReviewRepository`, `StartupConfigRepository`) consumed exclusively by Riverpod providers.
    - Build realistic **Fake In-Memory Repositories** with live broadcast `StreamController`s, simulated Grace Timers, realistic Arabic/English seed venues, and a debug-only **Dev Scenario Panel** (switch roles, simulate offline/reconnect, simulate Staff calling/pausing/skipping, toggle maintenance/forced-update gate) so the entire app runs interactively with zero backend.
- **Locked Implementation Decisions:**
  - Feature-first layered structure (`core/` + `features/{auth,organization,queue_ops,customer_ticket,analytics,reviews,settings}` with `data/`, `domain/`, `presentation/`); `domain/` imports zero Flutter UI or Firebase SDKs (`AD-11`).
  - Responsive phone + tablet layout without a separate tablet UI (`TR-17`).
- **Primary Testing Seam:** Flutter unit tests (Adaptive ETA edge cases, bilingual fallback, error-code localization, offline mutation lock, stream-diff alert dedup) + widget tests verifying Material 3 theme contrast/scaling, RTL mirroring, and `go_router` role guards using Fake repositories.
- **Suggested Tracer-Bullet Tickets (`/to-tickets`):**
  1. `DESIGN.md` Material 3 light/dark theme, Arabic/English typography, reusable DAWR primitives (Coral CTA, Hero Card, Status Pill, Offline Banner)
  2. Bilingual `ar`/`en` localization, `Shared Preferences` live switcher, dual-name fallback & `ErrorDetails` mapper
  3. Domain models, deterministic Adaptive ETA math, `OfflineGuard`, `StreamDiffAlertEngine` + bundled chime
  4. `go_router` role guards, abstract repository contracts & stateful Fake In-Memory Repositories (+ Dev Scenario Panel)
- **Out of Scope:** Any `firebase_*` or `cloud_*` SDK implementation code (deferred strictly to `SPEC-4.1`).

---

### SPEC-3.2: Onboarding, Auth, Settings & Complete Customer Experience (Isolated UI)
- **Priority:** `P0` (Auth, Join, Live Ticket, Leave, Settings, Delete) + `P1` (History & Reviews) · **Triage Label:** `ready-for-agent` · **Blocked by:** `SPEC-3.1` *(Zero dependency on Phase 2)*
- **Context Pointers:** [PRD.md](PRD.md) (Flows 1–2, `R-01`, `R-02`, `R-08`–`R-10`, `R-16`–`R-18`, `R-20`–`R-22`), [API.md](API.md) (`API-01`–`API-03`, `API-15`–`API-18`, `API-22`–`API-24`, `API-28`, `API-31`), [DESIGN.md](DESIGN.md), [TRD.md](TRD.md) (`TR-06`, `TR-17`–`TR-19`, `TR-22`)
- **User-Facing / Engineering Scope:**
  - **Startup Gate & Auth (`P0`):** Maintenance & forced-update blocking screens (`API-31`), Welcome/Onboarding with instant Arabic/English toggle, strict **Customer vs. Service Provider** role picker (`R-01`), Email+Password sign-up/sign-in (8-char validation, Forgot Password, Service Provider email-verification notice `SC-01`), Google Sign-In button, Display Name completion step, and push-permission rationale + denied-permission non-blocking warning banner.
  - **Customer Home & Join Flow (`P0`):** Active Tickets list (up to 3) with empty state, **Scan QR Code** (`mobile_scanner` with graceful camera-denied switch to manual entry) & **Enter 6-char Fallback Code** (`R-08`), Join Confirmation Preview Sheet (`QueuePreview` showing Org/Queue name, status, waiting count, preview ETA), and localized rejection states (`queue_paused`, `queue_closed`, `queue_capacity_reached`, `already_in_queue` with "Open My Ticket" CTA, `active_ticket_limit_reached`, `rejoin_cooldown_active` live `MM:SS` countdown, `rate_limited` button cooldown).
  - **Live Ticket Screen (`P0`):** Hero Ticket number card (`A-014`), bilingual Org/Queue header, Queue Status banner (`Paused`/`Draining`), live position, people ahead, Adaptive ETA (or `"Next up"` / `"Paused — wait time on hold"`), high-contrast `"It's your turn!"` `Called` state with live Grace Timer countdown, **Leave Queue** confirmation dialog warning of 5-min cooldown (disabled when `Serving` or offline), Completion summary card (with P1 Rate Service prompt), and in-app alert banners.
  - **Customer History & Private Reviews (`P1`):** Cursor-paginated 12-month History tab (`API-28`, displaying `completed_auto_closed` as `Completed` without review CTA, clean empty state `R-20`), plus one-time 24h Review submission sheet (`1–5` star selector in `#FFB400` per `DESIGN.md`, optional `<= 300`-char comment, `"Review window closed"` expired state `R-21`).
  - **Shared Settings (`P0`):** Language switcher, Display Name update, Privacy Policy link (`TR-16`), Sign Out, and **Delete Account** re-authentication + `"DELETE"` confirmation flow (`R-02`).
- **Locked Implementation Decisions:**
  - All screen controllers read/write strictly through `SPEC-3.1` abstract Riverpod repositories; every mutating CTA obeys `OfflineGuard.canMutate`.
  - All screens tested in both Arabic RTL and English LTR at normal and large OS font scales (`TR-18`, `TR-19`).
- **Primary Testing Seam:** Flutter widget & user-journey tests exercising every Customer flow, error banner, offline lock, and RTL layout end-to-end against Fake In-Memory Repositories.
- **Suggested Tracer-Bullet Tickets (`/to-tickets`):**
  1. Startup Gate, Onboarding, Role Selection, Email/Google Auth UI & Notification permission flow
  2. Customer Home, QR Scanner / Fallback Code entry & Join Confirmation Sheet (all `R-08` error/cooldown states)
  3. Live Ticket screen (Waiting, Called + Grace Timer, Serving, Paused/Draining, Leave Queue, offline lock, in-app alerts)
  4. Shared Settings & Delete Account confirmation flow (`R-02`)
  5. `[P1]` Paginated Customer Ticket History & 24-hour Private Review submission sheet (`R-20`, `R-21`)
- **Out of Scope:** Firebase SDK calls (`SPEC-4.1`) and Service Provider screens (`SPEC-3.3`).

---

### SPEC-3.3: Service Provider Experience — Organization, Live Queue Ops, QR Poster, Analytics & Reviews (Isolated UI)
- **Priority:** `P0` (Org, Queues, Team, Live Ops, Walk-ins, Raw QR) + `P1` (Bilingual QR Poster, Recall, Analytics Dashboard, Reviews) · **Triage Label:** `ready-for-agent` · **Blocked by:** `SPEC-3.1` *(Zero dependency on Phase 2)*
- **Context Pointers:** [PRD.md](PRD.md) (Flows 3–6, `R-03`–`R-07`, `R-11`–`R-15`, `R-19`, `R-21`, Roles matrix), [API.md](API.md) (`API-04`–`API-14`, `API-19`–`API-21`, `API-25`–`API-27`, `API-29`–`API-30`), [ARCHITECTURE.md](ARCHITECTURE.md) (`AD-06`, `AD-15`), [DESIGN.md](DESIGN.md)
- **User-Facing / Engineering Scope:**
  - **Provider Onboarding & Organization Settings (`P0`):** Post-signup choice (**Create Organization** vs. **Join with 8-char Invite Code**, showing clear message if Customer attempts invite), Org setup/edit form (`nameAr`/`nameEn`, venue category `R-03`), Delete Organization flow (closed-queues guard + re-auth + `"DELETE"`).
  - **Queue Configuration & QR Screen (`P0` + `P1` Poster):** Active/Archived Queues list (Admin sees all + 5-Queue cap indicator; Staff sees assigned only), Create/Edit Queue form (`R-05`: bilingual names, `prefix` locked when open, default service min, alert threshold, Grace Timer, optional capacity cap), Archive Queue (`closed` only), QR & Fallback Code screen with Regenerate QR confirmation (`R-06`), raw QR save (`P0`), and **`P1` Bilingual Printable QR Poster export** via `RepaintBoundary` → high-DPI PNG & single-page A4 PDF (`pdf`/`printing`, `AD-15`, `R-07`).
  - **Team Management (`P0`, Admin-only):** Staff list (10-Staff cap indicator), Assign Queues sheet, Remove Staff confirmation, Invite Staff form (optional email + assigned Queues + copyable code + `emailSent: false` manual-sharing fallback notice `TR-08`), Pending Invites list with Revoke.
  - **Live Queue Operations Deck (`P0` + `P1` Recall):**
    - One-tap operator controls (`Call Next`, `Start Serving`, `Complete`, `Skip`) designed for speed (`PRD Goals: Turn-calling speed`) with unmistakable active Ticket card, live Grace Timer countdown, and 30-min stuck-`Serving` non-blocking reminder banner (`R-13`).
    - One-tap **Add Walk-in** modal (optional `<= 40`-char label `R-11`); ordered `Waiting` list displaying Ticket # + Display Name or `Walk-in` badge only (zero Customer email `TR-14`).
    - Queue Session controls: **Open / Start New Session**, **Pause / Resume**, **Close Queue** sheet (**Drain remaining** vs. **Close & cancel remaining**, blocking cancel while a Ticket is `Serving` `R-14`).
    - Today's basic counts strip (`Waiting`, `Served`, `Missed`, `Canceled`) visible to both Staff and Admin (`R-19`).
    - **`P1` Missed List & Recall:** Current-session `Missed` list with **Recall** action (disabled when active slot occupied or queue closed, `R-15`).
  - **Admin Analytics Dashboard & Private Reviews (`P1`, Admin-only):**
    - Date-range selector (`Today`, `Last 7 Days`, `Last 30 Days`) + Queue filter (`All Queues` or single Queue), KPI cards (Total Served, Avg Wait Time, Avg Service Duration, Completion Rate %, Missed count/%), Peak Service Hours chart (`Africa/Cairo`), Per-Queue comparison list, and clean localized empty states (`R-19`, `TR-10`).
    - Private Reviews tab filterable by Queue and star rating (1–5), cursor-paginated, displaying rating, comment, Queue name, Ticket #, timestamp — zero Customer email (`R-21`, `TR-14`).
- **Locked Implementation Decisions:**
  - Strictly enforce role-based UI visibility (Staff never sees Admin Team/Org Edit/Multi-day Analytics/Reviews; all buttons locked while offline via `OfflineGuard`).
  - Printable QR Poster uses Flutter widget rendering (`RepaintBoundary`) to preserve HarfBuzz Arabic RTL shaping (`AD-15`).
- **Primary Testing Seam:** Flutter widget & flow tests verifying Admin setup, Staff live queue operations (Call/Serve/Complete/Skip/Walk-in/Pause/Close/Recall), offline lock, RTL mirroring, `RepaintBoundary` poster PNG/PDF generation, and Analytics/Reviews empty & populated states against Fake In-Memory Repositories.
- **Suggested Tracer-Bullet Tickets (`/to-tickets`):**
  1. Provider onboarding (Create Org / Redeem Invite), Org Settings & Admin Team Management (`R-03`, `R-04`, `TR-08`)
  2. Queue Management (Create/Edit/Archive) & QR Screen (`R-05`, `R-06`)
  3. Staff Live Queue Operations deck (Open/Pause/Close, Walk-in, Call/Serve/Complete/Skip, 30-min reminder, Today counts, `[P1]` Recall)
  4. `[P1]` On-device `RepaintBoundary` Bilingual Printable QR Poster export (PNG + A4 PDF, `AD-15`)
  5. `[P1]` Admin Analytics Dashboard (KPIs, Peak Hours chart, Per-Queue breakdown, empty states) & Admin Private Reviews tab
- **Out of Scope:** Live Firebase/Firestore/Callable integration (`SPEC-4.1`).

---

## Phase 4: Integration, Real-Device QA & Releases (`G-01` → `G-02`)

**Goal:** Swap Phase 3's Fake Repositories for real FlutterFire implementations connected to Phase 2's backend, verify all functional and non-functional targets on physical Android devices over 4G, and execute the two zero-cost release gates (`G-01` Milestone 1 Pilot → `G-02` Milestone 2 Public Android v1).

### SPEC-4.1: FlutterFire Repository Wiring, FCM/Remote Config/Crashlytics & Android Release Hardening
- **Priority:** `P0` (Core Wiring + Hardening) + `P1` (History/Analytics/Reviews/Recall Wiring) · **Triage Label:** `ready-for-agent` · **Blocked by:** `SPEC-2.3`, `SPEC-3.2`, `SPEC-3.3`
- **Context Pointers:** [ARCHITECTURE.md](ARCHITECTURE.md) (`AD-01`, `AD-04`, `AD-09`, `AD-12`, `AD-14`), [API.md](API.md) (`API-01`–`API-31`, `EXT-01`–`EXT-05`, Reliability), [SECURITY.md](SECURITY.md) (`SC-01`–`SC-03`, `SC-10`, `SC-13`, `SC-14`), [GIT_WORKFLOW.md](GIT_WORKFLOW.md) (`GW-10`)
- **User-Facing / Engineering Scope:**
  - Implement production FlutterFire repositories behind the `SPEC-3.1` abstract contracts and wire them as the default Riverpod providers (keeping Fake repositories available for tests/debug):
    - `FirebaseAuth` + `google_sign_in` + `API-01` immediate `getIdToken(true)` refresh + recent re-auth flow for `API-03`/`API-06` (`SC-02`, `SC-03`).
    - `FirebaseFunctions` (`europe-west3`) adapters for `API-01`–`API-21` with UUID v4 `requestId` generation/retry reuse, configured timeouts (`15s` default, `30s` `API-03`/`API-07`), and `FirebaseFunctionsException.details` → `ErrorDetails` parsing.
    - Read-only `CloudFirestore` snapshot & cursor-paginated query adapters for `API-22`–`API-30`, feeding snapshot `metadata.isFromCache` into `OfflineGuard` (`AD-12`).
    - `FirebaseMessaging` (`EXT-02`): Android channel `dawr_queue_alerts`, FCM token registration/refresh via `API-02` (cleared on sign-out), notification tap deep-linking to Live Ticket, and foreground deduplication with `StreamDiffAlertEngine`.
    - `FirebaseRemoteConfig` (`API-31`, `10s` timeout, `15m` prod / `5m` staging interval, offline-safe defaults), `FirebaseCrashlytics` (PII-scrubbed custom keys `SC-10`), and `FirebaseAppCheck` Play Integrity provider (`AD-14`, monitor mode M1 → enforced M2).
  - **Android Release Hardening (`SC-14`, `GW-10`):** Configure `staging`/`prod` flavors & `google-services.json`, `android:allowBackup="false"`, `android:fullBackupContent="false"`, `android:usesCleartextTraffic="false"` (release manifest), R8 shrinking (`minifyEnabled true`, `shrinkResources true`), Gradle Crashlytics symbol upload, and `key.properties` signing wiring (gitignored).
- **Locked Implementation Decisions:**
  - Zero direct Firestore write calls anywhere in `app/` (`AD-01`, verified in review + lint).
  - Client never queues offline Callable writes for background replay (`API.md` Reliability).
  - Never log PII (`email`, `fcmToken`, `displayName`, `comment`, `fallbackCode`, `inviteCode`) to Crashlytics (`SC-10`).
- **Primary Testing Seam:** Flutter integration tests running `Mobile App` against the Local Firebase Emulator Suite (`Auth`, `Firestore`, `Functions`), verifying end-to-end Customer join → Staff call/serve/complete → live snapshot sync → offline cache/reconnect → Account/Org deletion without Fake repositories.
- **Suggested Tracer-Bullet Tickets (`/to-tickets`):**
  1. Firebase Auth, Google Sign-In, `API-01` token refresh & Callable client infrastructure (`requestId` + `ErrorDetails` + timeouts)
  2. Live Firestore read repositories (`API-22`–`API-27`), `isFromCache` offline guard wiring & P0 Callable repositories
  3. FCM push registration/deep-linking, Remote Config startup gate, PII-free Crashlytics & Play Integrity App Check wiring
  4. `[P1]` Real repositories for Customer History (`API-28`), Admin Analytics (`API-29`), Reviews (`API-18`, `API-30`) & Recall
  5. Android release hardening (`SC-14` manifest/R8/signing config) + full Emulator E2E integration test suite
- **Out of Scope:** Manual `dawr-prod` deploys, physical 4G device QA, and `.jks` APK signing (`HUMAN-4.2` / `HUMAN-4.3`).

---

### HUMAN-4.2: Staging Deployment, Real-Device 4G QA & Milestone 1 Pilot Release (`G-01` · `v0.1.0+1`)
- **Priority:** `P0` · **Triage Label:** `ready-for-human` · **Blocked by:** `SPEC-4.1`, `SPEC-1.3`, `HUMAN-1.4`
- **Context Pointers:** [TRD.md](TRD.md) (`G-01`, `NFR-02`–`NFR-06`), [GIT_WORKFLOW.md](GIT_WORKFLOW.md) (`GW-07`–`GW-11`, `RB-01`–`RB-05`), [SECURITY.md](SECURITY.md) (`SC-07`, `SC-09`, `SC-13`, `SC-14`, `SC-15`)
- **Release Gate Checklist (tracked on dedicated `G-01` Gate Issue with dual-developer sign-off):**
  - [ ] Deploy `develop` to `dawr-staging` (`europe-west3`) via local 2FA ADC; verify `EV-01` Cloud Tasks & `EV-02` Scheduler execute cleanly and return `403` on unauthenticated `curl` (`SC-07`); verify `SC-15` Hosting headers via `curl -I`.
  - [ ] Run real-device Android 4G QA (`TR-17`) recording build ID & timings for: `NFR-02` (≤ 2s live sync & reconnect), `NFR-03` (≤ 3s QR/code join), `NFR-04` (≤ 5s FCM push dispatch), `NFR-05` (± 15s Auto-Skip with Staff offline), `NFR-06` (0 crashes), `TR-18` (live Arabic RTL / English LTR), `TR-19` (WCAG AA & OS font scaling), and `TR-08` (Gmail SMTP send + fallback).
  - [ ] Bump `pubspec.yaml` to `0.1.0+1`, merge Release PR (`develop` → `main` via **Create a merge commit**, full unfiltered CI green).
  - [ ] Execute `GW-09` pre-release encrypted `Backup CLI` snapshot on `dawr-prod` and log filename + SHA-256 receipt on `G-01` Issue.
  - [ ] Ali deploys `dawr-prod` (`firestore:rules,firestore:indexes,functions,hosting`), builds obfuscated `prod`-signed APK (`--obfuscate --split-debug-info`), uploads Crashlytics symbols, generates `SHA256SUMS.txt`, tags `v0.1.0`, publishes to Firebase App Distribution (`pilot-testers`) and GitHub Releases (`Pre-release`), and records dual sign-off (Ali + Co-developer).

---

### HUMAN-4.3: Load Test, Restore Drill, App Check Cutover & Milestone 2 Public v1 Release (`G-02` · `v1.0.0+N`)
- **Priority:** `P0` + `P1` · **Triage Label:** `ready-for-human` · **Blocked by:** `HUMAN-4.2` (and all `[P1]` slices complete)
- **Context Pointers:** [TRD.md](TRD.md) (`G-02`, `TR-10`, `TR-16`, `NFR-01`, `NFR-06`–`NFR-08`), [SECURITY.md](SECURITY.md) (`SC-09`, `SC-13`, `G-02` AppSec checklist), [GIT_WORKFLOW.md](GIT_WORKFLOW.md) (`GW-09`–`GW-11`)
- **Release Gate Checklist (tracked on dedicated `G-02` Gate Issue with dual-developer sign-off):**
  - [ ] Verify all P1 features (`R-07` QR Poster export, `R-15` Recall, `R-19` Admin Analytics, `R-20` History, `R-21` Reviews) on `dawr-staging` physical Android devices.
  - [ ] Execute `NFR-01` load test on `dawr-staging` (10 orgs, 100 concurrent tickets, 20 joins/min) and capture Firebase Blaze free-tier quota screenshot (`TR-20`).
  - [ ] Execute timed `NFR-08` encrypted `Backup CLI` export → wipe → restore drill on `dawr-staging` verifying RTO ≤ 4 hours and post-restore smoke tests.
  - [ ] Verify live bilingual `Privacy Site` Privacy Policy URL (including `SC-09` 30-day backup disclosure) and `SC-15` headers (`TR-16`).
  - [ ] Review M1 pilot Crashlytics (`NFR-06`) and Play Integrity monitor telemetry (≥ 95% verified GMS traffic, zero debug tokens in `prod`); complete manual AppSec IDOR & `jadx` APK inspection checklist (`SECURITY.md`).
  - [ ] During `02:00–05:00 Africa/Cairo` maintenance window (`NFR-07`): run `GW-09` backup snapshot, switch Play Integrity `App Check` to **enforced** (`enforceAppCheck: true` on `Command API` + Firestore enforcement `SC-13`), deploy `dawr-prod`, raise `API-31` `min_supported_build_number`, ship `1.0.0+N` signed APK + `SHA256SUMS.txt` (`v1.0.0` Latest on GitHub Releases & Firebase App Distribution), verify real GMS vs. re-signed APK rejection, and close `G-02` with dual sign-off.

---

## Requirement & Document Coverage Matrix

| Source Document | Covered IDs | Assigned Phase / Spec Units |
|---|---|---|
| [PRD.md](PRD.md) | `R-01`–`R-06`, `R-08`–`R-14`, `R-16`–`R-18`, `R-22` (P0) | `SPEC-1.2`, `SPEC-2.1`–`SPEC-2.3`, `SPEC-3.1`–`SPEC-3.3`, `SPEC-4.1`, `HUMAN-4.2` |
| [PRD.md](PRD.md) | `R-07`, `R-15`, `R-19`, `R-20`, `R-21` (P1) | `SPEC-2.2`, `SPEC-2.3`, `SPEC-3.2`, `SPEC-3.3`, `SPEC-4.1`, `HUMAN-4.3` |
| [TRD.md](TRD.md) | `TR-01`–`TR-23`, `NFR-01`–`NFR-08`, `G-01`, `G-02` | All 4 Phases (`HUMAN-1.4`, `SPEC-1.1`–`SPEC-4.1`, `HUMAN-4.2`, `HUMAN-4.3`) |
| [ARCHITECTURE.md](ARCHITECTURE.md) | `AD-01`–`AD-15` | `SPEC-1.1` (`AD-11`), `SPEC-1.3` (`AD-09`, `AD-10`), `SPEC-2.1`–`SPEC-2.3` (`AD-01`–`AD-08`, `AD-13`, `AD-15`), `SPEC-3.1`–`SPEC-3.3` (`AD-11`, `AD-12`, `AD-15`), `SPEC-4.1` (`AD-09`, `AD-12`, `AD-14`) |
| [API.md](API.md) | `API-01`–`API-31`, `EV-01`–`EV-07`, `EXT-01`–`EXT-05` | Backend: `SPEC-2.1` (`API-01`–`API-10`, `EXT-03`), `SPEC-2.2` (`API-11`–`API-18`), `SPEC-2.3` (`API-19`–`API-21`, `EV-01`–`EV-07`, `EXT-02`); Rules: `SPEC-1.2` (`API-22`–`API-30`); Client: `SPEC-3.1`–`SPEC-3.3` (contracts/fakes) → `SPEC-4.1` (live wiring + `API-31`, `EXT-01`, `EXT-04`, `EXT-05`) |
| [DATABASE.md](DATABASE.md) | `DB-01`–`DB-16`, `DR-01`–`DR-21`, `QR-01`–`QR-44`, `MG-01`–`MG-04` | `SPEC-1.2` (rules & 16 indexes), `SPEC-1.3` (backup/restore), `HUMAN-1.4` (`MG-01`–`MG-04`), `SPEC-2.1`–`SPEC-2.3` (all mutations & `DR-01`–`DR-21`) |
| [SECURITY.md](SECURITY.md) | `SC-01`–`SC-16`, `TH-01`–`TH-12` | `SPEC-1.1` (`GW-06`), `SPEC-1.2` (`SC-05`, `SC-06`), `SPEC-1.3` (`SC-09`, `SC-15`), `HUMAN-1.4` (`SC-01`, `SC-07`, `SC-08`, `SC-13`), `SPEC-2.1`–`SPEC-2.3` (`SC-01`–`SC-04`, `SC-10`–`SC-12`), `SPEC-4.1` (`SC-10`, `SC-13`, `SC-14`, `SC-16`), `HUMAN-4.2`–`HUMAN-4.3` |
| [GIT_WORKFLOW.md](GIT_WORKFLOW.md) | `GW-01`–`GW-12`, `RB-01`–`RB-05` | `SPEC-1.1` (`GW-05`, `GW-06`), `HUMAN-1.4` (`GW-01`–`GW-04`, `GW-07`, `GW-08`), `SPEC-4.1` (`GW-10`), `HUMAN-4.2`–`HUMAN-4.3` (`GW-09`–`GW-12`, `RB-01`–`RB-05`) |
| [DESIGN.md](DESIGN.md) | Palette, Typography, Spacing, Radii, Elevation, Dark Mode | Adapted to Flutter Material 3 + Arabic RTL in `SPEC-3.1` and applied across `SPEC-3.2` and `SPEC-3.3` |

---

## Change Log

| Version | Date | Change |
|---|---|---|
| 1.0 | 2026-12-17 | Initial 4-phase, Matt Pocock spec-ready implementation guide synthesized from all 8 project docs (backend-first with isolated Fake-repository Flutter frontend phase) |
