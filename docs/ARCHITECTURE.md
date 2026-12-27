# Architecture: DAWR (دور)

**Status:** Approved · **Version:** 1.3 · **Date:** 2026-12-24 · **Owner:** Engineering Lead (Ali) · **Source:** [PRD.md](PRD.md), [TRD.md](TRD.md) version 1.0

## Architecture summary

DAWR is built as a single monorepo combining a Flutter Android client (`Mobile App`) with a serverless Firebase backend co-located in `europe-west3` (Frankfurt), designed to run strictly within Firebase Blaze no-cost usage quotas (`TR-20`). The backend follows a CQRS-lite pattern: `Mobile App` subscribes directly to `Cloud Firestore` real-time snapshots under read-only `Access Rules` for low-latency updates (`TR-06`, `NFR-02`), while every state mutation runs through TypeScript `Command API` Callable Cloud Functions (2nd Gen) executing atomic transactions (`TR-01`, `TR-03`). Because `Cloud Firestore` is the only Firebase database hosted in `europe-west3` and Cloud Scheduler's free tier is capped across the billing account, exact Auto-Skip Grace Timers run on `Cloud Tasks` via `Timer Worker` (`TR-04`, `NFR-05`), while stuck-ticket auto-close, `Africa/Cairo` midnight resets, and retention deletes are consolidated into a single hourly `Maintenance Scheduler` job per environment (`TR-05`, `TR-11`). This keeps the design to one primary database, zero paid infrastructure, and simple client security boundaries suited to a two-developer team and the Milestone 1 schedule.

## System context

```mermaid
flowchart LR
    customer["Customer (Android Device)"]
    staff["Organization Staff (Android Device)"]
    admin["Organization Admin (Android Device)"]
    devs["Developers (Backup & Release Ops)"]

    dawr["DAWR System (Flutter App + Firebase europe-west3)"]

    googleOAuth["Google Sign-In (OAuth)"]
    fcm["Firebase Cloud Messaging (FCM)"]
    gmail["Gmail SMTP"]
    playIntegrity["Google Play Integrity (App Check)"]
    dist["Firebase App Distribution & GitHub Releases"]

    customer -->|"QR/code join, ticket watch, cancel, review"| dawr
    staff -->|"Queue ops, walk-ins, call/serve/complete/skip"| dawr
    admin -->|"Org/queue setup, invites, analytics, reviews"| dawr
    devs -->|"Deployments, backups, restore drills, alerts"| dawr

    dawr -->|"OAuth token verification"| googleOAuth
    dawr -->|"Localized push payloads"| fcm
    fcm -->|"Push notifications"| customer
    dawr -->|"Staff invitation emails (TLS)"| gmail
    gmail -->|"Invite email"| staff
    dawr -->|"APK attestation checks"| playIntegrity
    devs -->|"Signed Android APKs"| dist
    dist -->|"APK downloads & updates"| customer
    dist -->|"APK downloads & updates"| staff
    dist -->|"APK downloads & updates"| admin
```

## Components

```mermaid
flowchart TB
    subgraph client["Android Client"]
        mobile["Mobile App"]
        prefs[("Shared Preferences")]
        mobile -->|"Locale cache"| prefs
    end

    subgraph edge["Firebase Edge, Auth & Observability"]
        auth["Firebase Auth"]
        rc["Firebase Remote Config"]
        privacy["Privacy Site"]
        crash["Firebase Crashlytics"]
        mon["Cloud Monitoring"]
    end

    subgraph data["Data & Access Layer (europe-west3)"]
        rules["Access Rules"]
        fs[("Cloud Firestore")]
        rules -->|"Authorized reads"| fs
    end

    subgraph compute["Cloud Functions 2nd Gen (europe-west3)"]
        cmd["Command API"]
        timer["Timer Worker"]
        sched["Maintenance Scheduler"]
        notif["Notification Dispatcher"]
        email["Email Dispatcher"]
    end

    subgraph orchestration["Scheduling & Secrets"]
        tasks["Cloud Tasks"]
        cron["Cloud Scheduler"]
        secrets["Secret Manager"]
    end

    subgraph external["External Delivery"]
        fcm["Firebase Cloud Messaging"]
        smtp["Gmail SMTP"]
    end

    subgraph ops["Developer Workstation"]
        backup["Backup CLI"]
    end

    mobile -->|"Sign-in & ID tokens"| auth
    mobile -->|"Startup flags"| rc
    mobile -->|"Privacy Policy link"| privacy
    mobile -->|"Crash telemetry"| crash
    mobile -->|"Real-time read snapshots"| rules
    mobile -->|"Authenticated Callable HTTPS + App Check"| cmd

    cmd -->|"Atomic transactions"| fs
    cmd -->|"Role claims & user deletion"| auth
    cmd -->|"Enqueue delayed Grace Timer"| tasks
    cmd -->|"Inline push dispatch"| notif
    cmd -->|"Inline invite email"| email

    tasks -->|"Delayed Grace Timer callback"| timer
    timer -->|"Idempotent Auto-Skip transaction"| fs
    timer -->|"Missed-turn push dispatch"| notif

    cron -->|"Hourly trigger"| sched
    sched -->|"Auto-close, midnight reset & retention deletes"| fs
    sched -->|"Cancellation push dispatch"| notif

    notif -->|"Localized FCM send"| fcm
    email -->|"Read SMTP credentials"| secrets
    email -->|"SMTP over TLS"| smtp
    compute -->|"Structured error & metric logs"| mon

    backup -->|"Admin SDK export & restore"| fs
```

| Component | Responsibility | Owns | Must not |
|---|---|---|---|
| `Mobile App` | Renders role-separated Customer and Service Provider UI, subscribes to live queue/ticket snapshots, locks mutations while offline, computes deterministic on-device ETA display from server-owned averages, triggers stream-diff in-app alerts/chimes, and renders bilingual QR posters | Local UI state, cached app language (`Shared Preferences`), offline lock state, on-device QR poster rendering | Write directly to `Cloud Firestore`, bypass `Command API` for state changes, trust local device clocks for authoritative durations, or display Customer contact PII to Staff/Admins |
| `Command API` | Validates inputs, role claims, Org/Queue rules, and rate limits; executes atomic Queue, Ticket, Org, Staff, Review, and Account Deletion transactions (`DB-15` idempotency snapshots); updates Adaptive ETA rolling windows and daily analytics stats; enqueues Grace Timers; invokes `Notification Dispatcher` and `Email Dispatcher` (recording `API-07` delivery confirmation post-commit on `DB-15`) | Authoritative writes to Accounts, Organizations, Staff Memberships, Queues, Public Queue Projections, Tickets, Reviews, Daily Queue Stats, Rate-Limit Counters, and Idempotency Keys in `Cloud Firestore`, plus Auth role claims | Run polling loops, accept client-supplied roles/timestamps/counters, leak private Customer PII into public projections, or let push/email failures roll back committed transactions |
| `Timer Worker` | Handles delayed `Cloud Tasks` callbacks when a `Called` Ticket's Grace Timer expires; atomically marks unchanged Tickets `Missed`, clears the active slot, and dispatches missed-turn alerts via `Notification Dispatcher` | Idempotent Auto-Skip Grace Timer transitions | Automatically call the next waiting Ticket, run on a cron schedule, or transition Tickets whose call nonce no longer matches |
| `Maintenance Scheduler` | Runs on an hourly schedule to auto-close stuck `Serving` Tickets, execute daily `Africa/Cairo` midnight Queue Session resets, and purge expired Tickets, expired/revoked Staff invites, and stale Rate-Limit Counters | Scheduled auto-close, midnight session resets, and retention cleanup | Include auto-closed Ticket durations in Adaptive ETA or service-duration averages, create extra Scheduler jobs beyond one per environment, or rely on billed Firestore Managed TTL |
| `Notification Dispatcher` | Formats localized Arabic/English push payloads from saved user language preferences and dispatches best-effort messages to `Firebase Cloud Messaging` | Push notification template formatting and FCM invocation | Write domain state to `Cloud Firestore`, throw uncaught errors that fail caller transactions, or bypass single-send approaching-turn deduplication |
| `Email Dispatcher` | Loads Gmail SMTP credentials from `Secret Manager` and sends Staff invitation emails over TLS with a short timeout | Outbound Staff invite email delivery | Fail or roll back invite creation when SMTP fails or throttles, hardcode credentials, or write to `Cloud Firestore` |
| `Access Rules` | Enforces read-only authorization on `Cloud Firestore` using Auth Custom Claims and membership lookups; denies all direct client writes | Document-level read isolation for PII, Reviews, and Staff Queue assignments | Allow direct client writes or grant read access to Customer email/tokens or private Reviews across roles |
| `Privacy Site` | Serves the static bilingual (Arabic/English) Privacy Policy page over HTTPS on `Firebase Hosting` | Public Privacy Policy static assets | Execute backend logic, collect analytics/cookies, or store user data |
| `Backup CLI` | Exports full `Cloud Firestore` snapshots to local encrypted developer archives before releases and restores them to `staging` or `prod` during drills or incidents | Pre-release snapshot export and restore tooling | Commit backups to Git, run on production request paths, or create paid `europe-west3` Cloud Storage buckets |

## Technology stack

| Part | Choice | Version | Reason | Checked |
|---|---|---|---|---|
| Mobile framework | Flutter & Dart | Flutter 3.x (3.50 stable) / Dart 3.x | Required by TRD constraints; single codebase for supported Android targets and future iOS (`TR-17`) with native HarfBuzz Arabic RTL shaping (`TR-18`) | flutterreleases.com / flutter.dev, 2026-12-17 |
| Client state & routing | `flutter_riverpod` & `go_router` | `flutter_riverpod` 3.x, `go_router` 18.x | Concise stream composition for live Firestore + offline locking and strict role-based route guards (`AD-11`) | pub.dev, 2026-12-17 |
| FlutterFire client SDKs | `firebase_core`, `firebase_auth`, `cloud_firestore`, `cloud_functions`, `firebase_messaging`, `firebase_remote_config`, `firebase_app_check`, `firebase_crashlytics` | Core 5.x, Auth/Functions/RemoteConfig 7.x, Firestore 7.x, Messaging 17.x, AppCheck 0.5.x, Crashlytics 6.x | Official Firebase integration for auth, live sync, callables, FCM, startup flags, attestation, and crash telemetry | pub.dev, 2026-12-17 |
| Client device & UI packages | `google_sign_in`, `mobile_scanner`, `qr_flutter`, `pdf`, `connectivity_plus`, `audioplayers`, `shared_preferences`, `flutter_lints` | `google_sign_in` 7.x, `mobile_scanner` 7.x, `qr_flutter` 4.x, `pdf` 3.x, `connectivity_plus` 7.x, `audioplayers` 6.x, `shared_preferences` 2.x, `flutter_lints` 6.x | Covers 1-tap OAuth, QR scan/display, `RepaintBoundary`-to-PDF poster export (`printing` dropped — saving and sharing via `file_picker`/`share_plus` cover `R-07`, and Android prints any saved or shared PDF), offline detection, in-app alert chime, locale persistence, and lint checks | pub.dev, 2026-12-27 |
| Client startup metadata & external links | `package_info_plus` & `url_launcher` | `package_info_plus` 10.x, `url_launcher` 6.x | Reads installed Android `versionCode` for the `API-31` minimum-build gate and opens external HTTPS `update_download_url` links (`TR-22`) | pub.dev, 2026-12-20 |
| Notification permission | `permission_handler` | 13.x | Reads and requests notification permission and opens the app’s device settings (`R-17`, `TR-09`) | pub.dev, 2026-12-24 |
| File save & share | `file_picker` & `share_plus` | `file_picker` 13.x, `share_plus` 13.x | Saves files through the system save dialog (Android SAF, no storage permission) and shares files or text via the system share sheet (`R-06`, `R-07`, `AD-15`) | pub.dev, 2026-12-26 |
| Backend runtime & language | Node.js LTS & TypeScript | Node.js 22 LTS, TypeScript 7.x | Supported Cloud Functions 2nd Gen runtime (Node 18/20 deprecated); strong typing on atomic transitions and mature Emulator/rules test tooling | firebase.google.com & npmjs.com, 2026-12-17 |
| Backend Firebase & mail SDKs | `firebase-functions`, `firebase-admin`, `nodemailer` | `firebase-functions` 7.x, `firebase-admin` 14.x, `nodemailer` 10.x | Native v2 Callable, `onTaskDispatched`, and `onSchedule` triggers, Firestore Admin transactions, and Gmail SMTP TLS delivery | npmjs.com, 2026-12-17 |
| Primary database | Cloud Firestore (`europe-west3`) | Managed (Native mode) | Only Firebase database available in `europe-west3`; supports real-time listeners, ACID transactions, and composite queries within daily free quotas (`AD-01`) | firebase.google.com & cloud.google.com, 2026-12-17 |
| Delayed task & cron orchestration | Google Cloud Tasks & Cloud Scheduler (`europe-west3`) | Managed | Cloud Tasks meets exact Grace Timer delivery (`AD-02`) at 1M free ops/mo; consolidated Cloud Scheduler stays within 3 free jobs/billing account (`AD-03`) | cloud.google.com, 2026-12-17 |
| Auth, attestation, config, hosting & secrets | Firebase Auth, App Check (Play Integrity), Remote Config, Firebase Hosting, Cloud Secret Manager | Managed | Zero-cost free tiers for OAuth/Email auth, outside-Play SHA-256 attestation (`AD-14`), startup gates, Privacy Policy hosting, and SMTP secret storage (`AD-09`, `AD-15`) | firebase.google.com & cloud.google.com, 2026-12-17 |

## Key decisions

### AD-01: Cloud Firestore with CQRS-lite Callable Cloud Functions

- **Context:** The backend must stay co-located in `europe-west3` (`TR-20`), enforce strict server-side invariants and atomic queue numbering (`TR-01`, `TR-03`), rate-limit lookups and joins (`TR-15`), and sync live queue changes rapidly (`TR-06`, `NFR-02`).
- **Choice:** Use `Cloud Firestore` as the single database with read-only `Access Rules` for `Mobile App` snapshot listeners, and route all state mutations through `Command API` Callable Cloud Functions (2nd Gen).
- **Rejected:** *Firebase Realtime Database (alone or hybrid):* Not supported in `europe-west3` (only `us-central1`, `europe-west1`, `asia-southeast1`), lacks multi-field analytics/history queries (`TR-10`), and a hybrid store breaks single-transaction atomicity (`TR-03`). *Hybrid direct client writes or thick client with reactive triggers:* Splits validation between CEL Security Rules and TypeScript, complicates rate limiting (`TR-15`), and raises bug risk under the Milestone 1 schedule.
- **Reason:** Simplest single-store design that co-locates cleanly in `europe-west3` and keeps every state transition, cap check, Adaptive ETA update, and notification trigger in one testable TypeScript boundary.
- **Trade-off:** Adds a Callable HTTPS hop on every write and increases Cloud Functions invocation count (still well within free-tier quotas at `NFR-01` load). Reconsider direct writes only if `NFR-03` join latency tests fail due to function cold starts.
- **Serves:** TR-01, TR-02, TR-03, TR-06, TR-10, TR-14, TR-15, TR-20, NFR-01, NFR-02, NFR-03

### AD-02: Cloud Tasks (`onTaskDispatched`) for Server-Side Auto-Skip Grace Timers

- **Context:** When a Ticket is `Called`, Auto-Skip must expire server-side within `NFR-05` even if the Staff device is offline (`TR-04`), while remaining within the strict zero-cost budget (`TR-20`).
- **Choice:** When `Command API` transitions a Ticket to `Called` (via Call Next or Recall), it assigns a unique call nonce and enqueues a delayed `Cloud Tasks` task targeting `Timer Worker` (`onTaskDispatched`) scheduled for the Grace Timer expiry timestamp. `Timer Worker` runs an idempotent transaction verifying the Ticket is still `Called` with the matching nonce before marking it `Missed`.
- **Rejected:** *Cloud Scheduler 1-minute sweep:* Minimum 1-minute cron granularity violates `NFR-05` and consumes a scarce free Scheduler job. *External polling worker (e.g., Cloudflare Worker / GitHub Actions):* Adds external credentials, non-Firebase operational surface, and cron jitter.
- **Reason:** Cloud Tasks provides sub-second-to-few-second scheduled dispatch natively integrated with Cloud Functions 2nd Gen and includes 1,000,000 free billable operations/month per billing account.
- **Trade-off:** Requires one-time Cloud Tasks API enablement and IAM invoker setup in `staging` and `prod`, plus a local task-dispatch harness in Emulator tests. Reconsider only if Firebase introduces a simpler zero-cost native delayed trigger.
- **Serves:** TR-04, TR-20, NFR-05

### AD-03: Consolidated Hourly Maintenance Scheduler and Standard Free-Tier Retention Deletes

- **Context:** The backend must run stuck-ticket auto-close and `Africa/Cairo` midnight resets (`TR-05`) plus automated Ticket and Invite retention purges (`TR-11`) at zero monthly cost (`TR-20`). Google Cloud Scheduler allows only 3 free jobs per billing account across all projects combined, and Firestore Managed TTL deletes are billed rather than covered by the daily free delete quota.
- **Choice:** Deploy exactly one hourly `Cloud Scheduler` job per environment (`staging` and `prod`, totaling 2 of 3 free billing-account jobs) invoking `Maintenance Scheduler` in the `Africa/Cairo` IANA timezone. Every hourly tick auto-closes stuck `Serving` Tickets (`TR-05`); during the `00:00 Africa/Cairo` hour, the same job runs daily Queue Session resets (`TR-05`) and deletes expired Tickets, expired/revoked Invites, and stale Rate-Limit Counters in batches using standard Firestore deletes (covered by the 20,000/day free delete quota).
- **Rejected:** *Separate Scheduler jobs per task in both environments + native Firestore TTL:* Exceeds the 3-job billing-account free tier and triggers billed Managed TTL deletes, breaking `TR-20`. *Two prod jobs + manual-only staging trigger:* Prevents continuous verification of live scheduled execution in `staging`.
- **Reason:** Satisfies `TR-05` and `TR-11` at strictly $0/month while exercising the exact same scheduled code path in both `staging` and `prod`.
- **Trade-off:** Stuck-ticket auto-close runs on hourly boundaries (up to 60 minutes past the threshold), whereas midnight resets fire on the `00:00 Africa/Cairo` boundary. Reconsider if a future requirement demands minute-level stuck-ticket precision or budget opens up.
- **Serves:** TR-05, TR-11, TR-15, TR-20

### AD-04: Zero-PII Public Queue Projection for Live Position and Adaptive ETA

- **Context:** Waiting Customers must see live position, people ahead, and deterministic Adaptive ETA updates rapidly (`TR-06`, `TR-07`, `NFR-02`) without reading other Customers' identities (`TR-14`) or exhausting Firestore's 50,000 reads/day and 20,000 writes/day free quotas under `NFR-01`.
- **Choice:** Maintain a sanitized Public Queue Projection updated atomically by `Command API` on every Queue or Ticket transition, holding Queue status, the server-computed effective average service duration, current active Ticket summary, and an ordered list of active waiting Ticket IDs (opaque IDs only, zero Customer PII). Each waiting `Mobile App` listens to exactly two documents: its own Ticket and the Queue's Public Queue Projection, computing position, people ahead, and Adaptive ETA deterministically on-device from the server-owned values.
- **Rejected:** *Rewriting position and ETA onto every waiting Ticket document on each transition:* Causes O(N) writes per queue movement, risking transaction contention and daily write limits. *Letting Customers query a shared waiting-tickets subcollection:* Causes O(N²) document reads per queue change, exhausting the 50,000 reads/day free tier under `NFR-01` load.
- **Reason:** Reduces fan-out to 1 projection write per transition and 1 read per connected listener while keeping Customer identities strictly private (`TR-14`) and Adaptive ETA identical across devices (`TR-07`).
- **Trade-off:** Projection list size scales with concurrent active Tickets in one Queue (bounded by `R-05` capacity caps and well under Firestore's 1 MiB document limit). Reconsider only if single-queue concurrency grows into thousands of simultaneous waiting Tickets.
- **Serves:** TR-06, TR-07, TR-14, TR-20, NFR-01, NFR-02

### AD-05: Auth Custom Claims for Immutable Role + Firestore Lookup for Instant Staff Revocation

- **Context:** Account roles (`Customer` vs `Service Provider`) are permanent per account (`R-01`), whereas Admin removal of a Staff member or Queue reassignment must revoke access immediately (`R-04`, `TR-01`).
- **Choice:** Store the immutable account role in `Firebase Auth` Custom Claims (set during registration by `Command API`) for zero-read role checks in `Access Rules` and `Command API`, while resolving Organization membership, Admin/Staff role, and assigned Queue IDs from `Cloud Firestore` membership records.
- **Rejected:** *Storing Organization and Queue assignments inside Auth Custom Claims:* Stale ID tokens remain valid for up to 1 hour after Admin removes a Staff member unless extra token-revocation checks are layered on. *Storing everything in Firestore with no Custom Claims:* Adds a redundant user-profile read on every Customer Security Rule check.
- **Reason:** Gives zero-read enforcement of the permanent Customer/Provider boundary while guaranteeing instant Staff revocation on the very next read or Callable request.
- **Trade-off:** Provider read rules perform one membership lookup read per query evaluation (negligible against daily quotas at v1 scale). Reconsider only if provider read volume approaches Firestore free-tier limits.
- **Serves:** TR-01, TR-14

### AD-06: Pre-Aggregated Daily Queue Statistics for Admin Analytics

- **Context:** Organization Admins filter Analytics across multi-day ranges and per-Queue comparisons with `Africa/Cairo` hourly peak breakdowns (`R-19`, `TR-10`) without risking high Firestore read counts.
- **Choice:** Whenever `Command API` or `Maintenance Scheduler` finalizes a Ticket, it atomically updates a per-Queue Daily Queue Stats record keyed by `Africa/Cairo` calendar date (storing status counts, wait/service duration totals, and hourly buckets). `Mobile App` Admin Analytics reads only the matching daily summary records (one document per Queue per day across the `R-19` date range and `R-04` active Queue cap).
- **Rejected:** *On-demand raw Ticket queries for multi-day ranges:* Read volume grows linearly with Ticket history and demands additional composite indexes. *Nightly rollup + live Today query:* Splits aggregation math across two code paths.
- **Reason:** Bounds Analytics read cost to a tiny constant per day/queue, guarantees clean empty-state rendering on zero-activity dates, and keeps `Africa/Cairo` timezone bucketing authoritative on the server.
- **Trade-off:** Adds one document update to Ticket finalization transactions and requires keeping aggregation logic aligned with any future KPI definitions. Reconsider if v2 introduces arbitrary ad-hoc filtering (e.g., per-Staff breakdowns).
- **Serves:** TR-05, TR-10, TR-20, NFR-01

### AD-07: Inline Best-Effort Dispatch for FCM Push and Gmail SMTP Invites

- **Context:** Push alerts must be dispatched within `NFR-04` (`TR-09`), and Staff invitation creation must still succeed and return the single-use invite code if `Gmail SMTP` fails or throttles (`TR-08`), without Firestore transaction retries or `requestId` replays sending duplicate emails.
- **Choice:** After committing the Firestore transaction, `Command API` (and `Timer Worker` / `Maintenance Scheduler` for system transitions) invokes `Notification Dispatcher` or `Email Dispatcher` inline inside the same function execution, wrapped in isolated error handling with a short SMTP timeout so external failures log alerts (`TR-23`) without rolling back state or blocking invite-code return. For `API-07` (`createStaffInvite`), the transaction commits `DB-05`/`DB-06`, reserves optional `DB-14` email quota, and records `DB-15` (`emailSent: false`, `emailDeliveryStatus`); only the winning invocation with `"pending"` calls `Email Dispatcher` (`EXT-03`) once post-commit and best-effort updates `DB-15` (`emailSent: true` only on `250 OK`).
- **Rejected:** *Async outbox via Firestore `onDocumentCreated` triggers or Cloud Tasks for every push/email:* Doubles function count, adds extra Firestore writes/reads, and risks a second cold-start hop eating into `NFR-04`.
- **Reason:** Simplest low-latency path with zero extra triggers and guaranteed `TR-08` fallback semantics while keeping `EXT-03` strictly outside retried transactions and preventing repeat sends on replay.
- **Trade-off:** Slight tail latency added to the invite-creation Callable while waiting on `Gmail SMTP` up to the configured timeout, no automatic retry queue for failed pushes (acceptable because live Firestore updates and in-app alerts remain active), and no promise of exactly-once external delivery (an interrupted post-commit recording or overlapping retry reports `emailSent: false` so the Admin shares the single-use code manually). Reconsider if SMTP latency exceeds acceptable UX or email volume grows past pilot levels.
- **Serves:** TR-08, TR-09, TR-23, NFR-04

### AD-08: Firestore Rate-Limit Counters in Stateless Callables

- **Context:** Fallback Queue Code lookups and Queue joins must enforce per-user/device server-side rate limits (`TR-15`) across stateless Cloud Functions instances at zero extra cost (`TR-20`).
- **Choice:** Store fixed-window Rate-Limit Counter records in `Cloud Firestore`, checked and incremented transactionally inside the lookup and join Callables in `Command API`, and purged daily by `Maintenance Scheduler`.
- **Rejected:** *In-memory per-instance rate limiter:* Resets on cold starts and does not coordinate across parallel Function instances. *Managed Redis / Memorystore:* Paid service violating `TR-20`.
- **Reason:** Delivers authoritative, cross-instance rate limiting inside the existing zero-cost database without new infrastructure.
- **Trade-off:** Adds one small document read/write on lookup/join calls (negligible within `NFR-01` burst limits). Reconsider if abuse traffic threatens Firestore write quotas before App Check enforcement.
- **Serves:** TR-15, TR-20

### AD-09: Firebase Remote Config for Startup Gates and Firebase Hosting for Privacy Policy

- **Context:** `Mobile App` must enforce remote maintenance notices and minimum APK version checks on startup (`TR-22`), and DAWR must host a free public Privacy Policy page (`TR-16`).
- **Choice:** Use `Firebase Remote Config` (100,000 free fetches/day) for startup maintenance and minimum-version parameters, and deploy `Privacy Site` on `Firebase Hosting` (10 GB storage, 360 MB/day transfer free) from the same monorepo.
- **Rejected:** *Firestore config document for `TR-22`:* Consumes Firestore daily reads on every app launch and lacks built-in console parameter staging. *GitHub Pages for `TR-16`:* Splits deployment configuration outside `firebase deploy`.
- **Reason:** Keeps startup checks off Firestore read quotas and unifies backend and static Privacy Policy releases in one Firebase workflow at $0/month.
- **Trade-off:** Adds the Remote Config SDK to `Mobile App` and requires keeping Firebase Hosting retained release count clean within 10 GB. Reconsider GitHub Pages only if Hosting transfer ever nears 360 MB/day.
- **Serves:** TR-16, TR-20, TR-22

### AD-10: Local Admin-SDK Snapshot Backup and Restore CLI Scripts

- **Context:** Releases require pre-release database snapshots (`TR-21`) and staging restore drills meeting `NFR-08` while preserving the strict $0/month budget (`TR-20`). Google Cloud Storage's Always Free tier is limited to US regions (`us-central1`, `us-west1`, `us-east1`), so `gcloud firestore export` to a `europe-west3` bucket incurs storage and operation charges.
- **Choice:** Maintain `Backup CLI` TypeScript scripts using `firebase-admin` in the monorepo to export and restore `Cloud Firestore` collections as timestamped JSON archives stored encrypted off-cloud by the two developers.
- **Rejected:** *Native `gcloud firestore export` to a `europe-west3` GCS bucket:* Generates minor monthly GCS billing, breaking the strict $0/month constraint (`TR-20`).
- **Reason:** Keeps pre-release backups and `NFR-08` staging restore drills at $0.00/month and executes quickly at v1 dataset sizes.
- **Trade-off:** Developers must safeguard encrypted off-cloud archives containing PII (`TR-12`) and maintain the script if subcollection structure changes. Reconsider native GCS exports once the project has a paid cloud budget or dataset exceeds tens of megabytes.
- **Serves:** TR-20, TR-21, NFR-08

### AD-11: Feature-First Layered Flutter Client with Riverpod, `go_router`, and Automated Lint Boundaries

- **Context:** A two-developer team must deliver a bilingual RTL/LTR, accessible, Android-first app that remains iOS-ready (`TR-17`, `TR-18`, `TR-19`) with strict separation between Customer and Service Provider surfaces (`R-01`).
- **Choice:** Structure `Mobile App` into feature-first folders (`auth`, `organization`, `queue_ops`, `customer_ticket`, `analytics`, `reviews`, `settings`) plus `core`, each split into `data`, `domain`, and `presentation` layers. Use `flutter_riverpod` for reactive Firestore/offline state, `go_router` for role-locked navigation guards, ESLint `no-restricted-imports` in `functions/`, and `dart analyze` (`flutter_lints`) with barrel-file boundaries in `app/`.
- **Rejected:** *BLoC (`flutter_bloc`):* Higher boilerplate overhead for the tight Milestone 1 schedule. *`provider` without lint boundaries:* Weaker async stream ergonomics and higher risk of UI layers importing Firestore write paths directly.
- **Reason:** Balances rapid Milestone 1 delivery with clear module ownership so both developers (and coding agents) can work on Customer and Provider features in parallel without cross-layer coupling.
- **Trade-off:** Requires upfront Riverpod provider discipline and maintaining ESLint/barrel rules. Reconsider only if the team expands and adopts code-generated architecture checks.
- **Serves:** TR-01, TR-06, TR-17, TR-18, TR-19

### AD-12: Combined Connectivity Guard and Stream-Diff In-App Alert Engine

- **Context:** `Mobile App` must clearly detect offline drops inside buildings, disable all mutating buttons while keeping cached state readable (`TR-06`), and fire in-app alert banners and sounds even when OS push permission is denied (`TR-09`, `R-17`).
- **Choice:** Derive offline status in a central Riverpod provider combining `connectivity_plus` OS network state with `Cloud Firestore` snapshot metadata (`isFromCache` after initial server sync). Run a client-side stream-diff alert watcher on the active Ticket and Queue snapshots that fires Material alert banners and a bundled chime via `audioplayers` on turn-approaching, called, missed, paused, or closed transitions, deduplicated against foreground FCM callbacks.
- **Rejected:** *`connectivity_plus` only:* Misses captive-portal or dead-4G indoor states where the OS still reports a network interface. *`FirebaseMessaging.onMessage` only for in-app alerts:* Fails `R-17` when OS push permission is denied. *System haptic/click sound only:* Inconsistent audibility across Android OEMs.
- **Reason:** Reliably detects indoor connectivity loss without extra polling and guarantees `R-17` foreground audio/visual alerts regardless of OS notification permissions.
- **Trade-off:** Slightly larger APK size for the bundled chime asset and careful initial-load gating so cached startup snapshots do not flash false offline banners. Reconsider if FlutterFire adds a native Firestore connection-state stream.
- **Serves:** TR-06, TR-09, NFR-02

### AD-13: Synchronous Account Deletion Callable

- **Context:** In-app account deletion must require re-confirmation, immediately cancel active Customer Tickets, block Org Admins owning open Queues or an Organization, anonymize retained Ticket/Review references to `"Deleted User"`, and permanently erase PII within the `R-02` ceiling (`TR-12`).
- **Choice:** Execute the entire account deletion workflow synchronously inside a dedicated `Command API` Callable Function after client re-authentication/confirmation: validate preconditions, cancel active Tickets, batch-anonymize historical Tickets and Reviews, erase private User Account data and push tokens, and delete the `Firebase Auth` user immediately.
- **Rejected:** *Mark account `pending_deletion` and offload cleanup to `Cloud Tasks`:* Adds an extra async worker, intermediate blocked-login state, and partial-failure complexity unnecessary at v1 account history sizes.
- **Reason:** Completes erasure in seconds (far inside the `R-02` window) with straightforward deterministic error reporting if an Org Admin still has open Queues.
- **Trade-off:** If a single user accumulates thousands of historical Tickets in future versions, the Callable could approach timeout limits; reconsider async `Cloud Tasks` chunking if per-user history grows past a few hundred Tickets.
- **Serves:** TR-12, TR-14

### AD-14: Play Integrity App Check with GMS-Only Android Scope in Milestone 2

- **Context:** `TR-16` mandates enforcing `Firebase App Check` prior to Milestone 2 public APK distribution, while v1 distributes signed APKs outside Google Play via Firebase App Distribution and GitHub Releases at $0 (`TRD Constraints`).
- **Choice:** Enable `Firebase App Check` using the Play Integrity provider registered with DAWR's custom release keystore SHA-256 fingerprint (officially supported by Firebase for outside-Play APKs), starting in monitor mode during Milestone 1 and enforcing in Milestone 2. Explicitly scope app attestation to supported Android devices (`TR-17`) with Google Play Services (GMS); visitors on non-GMS/Huawei devices are served via Staff's one-tap Walk-in Ticket flow (`R-11`), matching the deferred-iOS mitigation.
- **Rejected:** *Monitor-only mode indefinitely:* Fails `TR-16` enforcement requirement. *Custom App Check attestation backend:* High security maintenance cost for two developers under v1 timeline and budget.
- **Reason:** Satisfies `TR-16` at $0 without requiring a paid Google Play Developer Console account.
- **Trade-off:** De-Googled / non-GMS Android devices fail attestation once enforced in Milestone 2. Reconsider custom attestation or Huawei Safety Detect only if pilot telemetry shows significant non-GMS venue traffic.
- **Serves:** TR-16, TR-17, TR-20

### AD-15: `RepaintBoundary` Bilingual QR Poster Export and Single-Secret SMTP Storage

- **Context:** Admins export printable bilingual Arabic/English QR posters on-device (`R-07`, `TR-10`) without Arabic RTL PDF glyph corruption, and `Email Dispatcher` requires secure `Gmail SMTP` credentials across `staging` and `prod` without exceeding Secret Manager's 6 free active versions (`TR-08`, `TR-20`).
- **Choice:** Render the bilingual QR poster using a Flutter widget tree (leveraging Flutter's native HarfBuzz Arabic RTL shaping and `qr_flutter`), capture it at high DPI via `RepaintBoundary` to PNG (at least 2480 × 3508 px), and optionally wrap the PNG into a single-page A4 PDF via `pdf`. `printing` is dropped because saving and sharing through `file_picker` and `share_plus` cover `R-07` and Android can print any saved or shared PDF. Store `Gmail SMTP` username and App Password together in one JSON secret per environment in `Secret Manager` (2 of 6 free active versions across `staging` + `prod`, single-region replication, destroying old versions on rotation) alongside gitignored `.env.<project>` files for non-sensitive settings.
- **Rejected:** *Direct vector PDF generation in Dart `pdf` widgets:* Susceptible to Arabic RTL/BiDi shaping defects requiring fragile manual reshaping. *Plaintext `.env` files for SMTP passwords:* Leaves credentials on developer laptops.
- **Reason:** Guarantees screen-accurate Arabic typography on printed posters and keeps SMTP secrets protected inside the free tier.
- **Trade-off:** Exported PDF wraps a rasterized high-DPI image rather than selectable text (fine for door posters), and secret rotation must destroy prior versions to stay within 6 active versions. Reconsider vector PDF only if text-searchable multi-page exports are added in v2.
- **Serves:** TR-08, TR-10, TR-18, TR-20

## Main flows

### Flow 1: Customer QR / Fallback Code Join (normal path and rejection paths)

```mermaid
sequenceDiagram
    actor Customer
    participant Mobile as Mobile App
    participant Rules as Access Rules
    participant Cmd as Command API
    participant FS as Cloud Firestore

    Customer->>Mobile: Scan QR or enter Fallback Queue Code
    Mobile->>Cmd: Lookup Queue preview (code/payload + App Check)
    Cmd->>FS: Transaction: check & increment Rate-Limit Counter
    alt Rate limit exceeded (TR-15)
        FS-->>Cmd: Limit breached
        Cmd-->>Mobile: Reject (rate-limited)
        Mobile-->>Customer: Show localized wait/retry message
    else Code invalid, regenerated, or Queue archived (TR-02)
        Cmd->>FS: Validate active Queue code
        FS-->>Cmd: Not found / inactive
        Cmd-->>Mobile: Reject (invalid code)
        Mobile-->>Customer: Show invalid-code guidance
    else Valid active Queue
        Cmd->>FS: Read Public Queue Projection
        FS-->>Cmd: Org/Queue names, status, waiting count, avg duration
        Cmd-->>Mobile: Preview payload
        Mobile-->>Customer: Display join confirmation sheet
        Customer->>Mobile: Tap Join Queue
        Mobile->>Cmd: Join Queue command
        Cmd->>FS: Transaction: check caps, active-ticket limits, cooldown, issue sequential Ticket, update Public Queue Projection
        alt Capacity full, duplicate join, active-ticket limit, or cooldown active (TR-03, R-08)
            FS-->>Cmd: Rule violation
            Cmd-->>Mobile: Reject with reason (or existing Ticket ID)
            Mobile-->>Customer: Show reason or open existing Ticket
        else Committed
            FS-->>Cmd: New Waiting Ticket & updated Projection
            Cmd-->>Mobile: Ticket ID
            Mobile->>Rules: Subscribe to own Ticket + Public Queue Projection
            Rules->>FS: Authorized real-time snapshot streams
            FS-->>Mobile: Live position, people ahead, Adaptive ETA
        end
    end
```

### Flow 2: Staff Call Next, Auto-Skip Grace Timer & Start Serving Race

```mermaid
sequenceDiagram
    actor Staff
    actor Customer
    participant StaffApp as Mobile App
    participant CustApp as Mobile App
    participant Cmd as Command API
    participant FS as Cloud Firestore
    participant Tasks as Cloud Tasks
    participant Timer as Timer Worker
    participant Notif as Notification Dispatcher
    participant FCM as Firebase Cloud Messaging

    Staff->>StaffApp: Tap Call Next
    StaffApp->>Cmd: Call Next command
    Cmd->>FS: Transaction: verify no active Called/Serving, set earliest Waiting to Called + call nonce, update Public Queue Projection
    FS-->>Cmd: Committed
    Cmd->>Tasks: Enqueue delayed Grace Timer task (Ticket ID + call nonce)
    Cmd->>Notif: Dispatch Turn Called (+ Turn Approaching for newly eligible Ticket)
    Notif->>FCM: Send localized push payloads
    FCM-->>Customer: Turn Called push alert
    Cmd-->>StaffApp: Success (Called Ticket + expiry timestamp)
    FS-->>CustApp: Live snapshot (via Access Rules) shows Called + Grace Timer countdown

    alt Normal path: Customer arrives and Staff taps Start Serving before expiry
        Staff->>StaffApp: Tap Start Serving
        StaffApp->>Cmd: Start Serving command
        Cmd->>FS: Transaction: verify Called + nonce, transition to Serving (clears nonce)
        FS-->>Cmd: Committed
        Tasks->>Timer: Grace Timer expires later
        Timer->>FS: Transaction: check nonce (no longer Called) returns no-op
    else Failure/No-show path: Staff offline or Customer absent when timer hits 0:00 (TR-04)
        Tasks->>Timer: Grace Timer expires (within NFR-05)
        Timer->>FS: Transaction: verify Called + matching nonce, set Missed, clear active slot, update Public Queue Projection & Daily Stats
        FS-->>Timer: Committed
        Timer->>Notif: Dispatch Ticket Missed alert
        Notif->>FCM: Send localized Missed push
        FCM-->>Customer: Missed notification
        FS-->>CustApp: Live snapshot (via Access Rules) shows Missed
        FS-->>StaffApp: Re-syncs Missed status (via Access Rules) once Staff reconnects (no auto-call next)
    end
```

### Flow 3: Live Queue Sync, Offline Mutation Lock & Reconnect

```mermaid
sequenceDiagram
    actor User as Customer or Staff
    participant Mobile as Mobile App
    participant Rules as Access Rules
    participant FS as Cloud Firestore

    Mobile->>Rules: Subscribe to live Ticket & Public Queue Projection
    Rules->>FS: Real-time snapshots
    FS-->>Mobile: Server snapshot updates (within NFR-02)
    Mobile-->>User: Update position/ETA & run stream-diff in-app banner + chime (R-17)

    Note over Mobile,FS: Connectivity drops inside building (TR-06)
    Mobile->>Mobile: connectivity_plus / snapshot isFromCache triggers Offline state
    Mobile-->>User: Show persistent offline banner, keep last synced state readable, disable all mutating buttons

    Note over Mobile,FS: Connectivity returns
    Mobile->>Rules: Automatic SDK reconnect & re-sync
    Rules->>FS: Fetch latest server snapshots
    FS-->>Mobile: Fresh server state (isFromCache = false, within NFR-02)
    Mobile-->>User: Clear offline banner, re-enable mutating buttons, display latest state
```

### Flow 4: Staff Invitation with Gmail SMTP Graceful Fallback

```mermaid
sequenceDiagram
    actor Admin as Organization Admin
    participant Mobile as Mobile App
    participant Cmd as Command API
    participant FS as Cloud Firestore
    participant Email as Email Dispatcher
    participant Secrets as Secret Manager
    participant SMTP as Gmail SMTP

    Admin->>Mobile: Invite Staff (requestId + optional email + assigned Queues)
    Mobile->>Cmd: Create Staff Invite command (UUID v4 requestId)
    Cmd->>FS: Transaction: verify Org Admin & Staff cap (TR-01), reserve DB-14 quota (if email & active 24h count < 10), create DB-05/DB-06 & DB-15 (emailSent = false)
    FS-->>Cmd: Committed invite + DB-15 snapshot (or DB-15 replay hit)

    alt Replay hit, no email, or quota exhausted
        Cmd-->>Mobile: Persisted DB-15 invite + emailSent (no EXT-03 call)
    else Winning invocation with emailDeliveryStatus == "pending"
        Cmd->>Email: Send Staff invite email once outside transaction (10s timeout)
        Email->>Secrets: Read cached SMTP credentials
        Secrets-->>Email: Gmail account & App Password
        Email->>SMTP: Send localized invite email over TLS

        alt Normal path: SMTP accepts message
            SMTP-->>Email: 250 OK
            Email-->>Cmd: sent = true
            Cmd->>FS: Best-effort update DB-15 (emailDeliveryStatus = "sent", emailSent = true)
            Cmd-->>Mobile: Invite code + emailSent = true
            Mobile-->>Admin: Confirm invite emailed & show copyable code
        else Failure path: SMTP throttled, timed out, or unavailable (TR-08)
            SMTP--xEmail: Timeout / SMTP error
            Email->>Email: Log structured error for TR-23 developer alert
            Email-->>Cmd: sent = false (does not throw)
            Cmd->>FS: Best-effort update DB-15 ("timed_out" / "failed", emailSent = false)
            Cmd-->>Mobile: Invite code + emailSent = false
            Mobile-->>Admin: Show invite code for manual sharing with fallback notice
        end
    end
```

### Flow 5: Hourly Maintenance Sweep (Auto-Close, `Africa/Cairo` Midnight Reset & Retention Purge)

```mermaid
sequenceDiagram
    participant Cron as Cloud Scheduler
    participant Sched as Maintenance Scheduler
    participant FS as Cloud Firestore
    participant Notif as Notification Dispatcher
    participant FCM as Firebase Cloud Messaging
    participant Alerts as Cloud Monitoring

    Cron->>Sched: Hourly HTTP trigger (Africa/Cairo timezone)
    Sched->>FS: Query stuck Serving Tickets past R-13 threshold
    Sched->>FS: Transaction per Ticket: set Completed (auto-closed), update Daily Stats (exclude from ETA/avg duration)

    opt Cairo hour == 00 (daily midnight reset & retention)
        Sched->>FS: Query non-Closed Queues & active Tickets
        Sched->>FS: Batched idempotent transitions: cancel Waiting/Called, auto-close Serving, set Queue Closed, reset counter
        Sched->>Notif: Notify affected Customers of midnight closure
        Notif->>FCM: Localized closure pushes
        Sched->>FS: Query & standard-delete expired Tickets (TR-11), expired/revoked Invites (TR-11), and stale Rate-Limit Counters (TR-15)
    end

    alt Job throws unhandled error (TR-23)
        Sched-->>Alerts: Structured error log triggers developer alert
        Note over Sched,FS: Re-running sweep manually or on retry is idempotent (no duplicate cancellations)
    end
```

## Data ownership and movement

Schema layouts, collection paths, field names, and indexes belong in `DATABASE.md (planned)`.

| Data | Owner | Read by | How it moves | May be out of date? |
|---|---|---|---|---|
| User Account & PII (Display Name, email, push token, preferred language) | `Command API` (`Cloud Firestore`, `Firebase Auth`) | Owning `Mobile App` (via `Access Rules`), `Command API`, `Timer Worker`, `Maintenance Scheduler` | Written via `Command API` on registration/settings update; backend callers pass saved language & push token to `Notification Dispatcher` without exposing PII to other users or Staff (`TR-14`); erased via `Command API` on account deletion (`TR-12`) | Brief local cache while offline (`TR-06`); language preference syncs immediately when online |
| Auth Role Claims (`Customer` / `Service Provider`) | `Command API` (`Firebase Auth`) | `Access Rules`, `Command API`, `Mobile App` router | Set once at signup in `Firebase Auth` Custom Claims and embedded in signed ID tokens (`AD-05`) | No — immutable for account lifetime (`R-01`) |
| Organization & Staff Memberships | `Command API` (`Cloud Firestore`) | Org Admin & assigned Staff `Mobile App` (via `Access Rules`), `Command API`, `Access Rules` | Written via `Command API`; read live in `Access Rules` and Callables so Staff removal revokes access immediately (`AD-05`) | No on server authorization; cached read-only on `Mobile App` while offline |
| Staff Invites | `Command API` (creation/redemption/revocation), `Maintenance Scheduler` (expiry purge) | Org Admin `Mobile App` (via `Access Rules`), `Command API` | Created in `Cloud Firestore` by `Command API`; emailed best-effort by `Email Dispatcher`; purged after `TR-11` window | No |
| Queue Configuration & Active QR/Fallback Codes | `Command API` (`Cloud Firestore`) | Org Admin & assigned Staff `Mobile App` (via `Access Rules`), `Command API` | Created/edited/regenerated/archived atomically by `Command API`; lookup validated server-side (`TR-02`) | No for joins/mutations; cached read-only on `Mobile App` while offline |
| Public Queue Projection (status, waiting IDs, server-owned Adaptive ETA average — zero PII) | `Command API`, `Timer Worker`, `Maintenance Scheduler` (`Cloud Firestore`) | Any signed-in `Mobile App` with the Queue ID (via `Access Rules`), `Command API` | Updated atomically inside every Queue/Ticket transaction; pushed to `Mobile App` via real-time Firestore snapshot (`AD-04`) | Up to `NFR-02` over 4G; last synced snapshot shown with offline banner when disconnected (`TR-06`) |
| Tickets (active & historical, app & Walk-in) | `Command API`, `Timer Worker`, `Maintenance Scheduler` (`Cloud Firestore`) | Owning Customer `Mobile App` (own Tickets), assigned Staff/Admin `Mobile App` (active session Tickets without Customer email, via `Access Rules`) | Mutated exclusively in atomic transactions; anonymized on account deletion (`TR-12`); purged after `TR-11` retention window | Up to `NFR-02` on live listeners; read-only cache when offline |
| Daily Queue Statistics (`Africa/Cairo` aggregates) | `Command API`, `Maintenance Scheduler` (`Cloud Firestore`) | Org Admin `Mobile App` (via `Access Rules`) | Incremented atomically inside Ticket finalization transactions (`AD-06`); read on-demand by Admin Analytics | Strongly consistent upon Ticket finalization; brief client cache while offline |
| Customer Reviews (private, immutable) | `Command API` (`Cloud Firestore`) | Org Admin `Mobile App` of reviewed Org only (via `Access Rules`) | Created once within `R-21` eligibility window by `Command API` (Customer's reviewed status flag is mirrored on their own Ticket record while the Review itself stays private per `TR-14`); anonymized on Customer deletion (`TR-12`) | Brief client cache; immutable once written |
| Rate-Limit Counters | `Command API` (updates), `Maintenance Scheduler` (cleanup) | `Command API` only (`Access Rules` deny all client reads) | Checked and incremented inside lookup/join Callables (`AD-08`); purged daily | No |
| Remote Startup Configuration (maintenance & minimum APK version) | Developers (`Firebase Remote Config`) | `Mobile App` on launch | Fetched by `Mobile App` on startup (`TR-22`, `AD-09`) | Bounded by Remote Config minimum fetch interval; immediate override via console publish |
| Local Locale Cache | `Mobile App` (`Shared Preferences`) | `Mobile App` | Written locally on language switch (`TR-18`) and synced asynchronously to User Account via `Command API` | Instant locally; profile sync waits for connectivity if switched offline |

## Deployment view

Detailed branching, CI/CD pipelines, and rollback procedures belong in [GIT_WORKFLOW.md](GIT_WORKFLOW.md).

| Environment | Purpose | What runs where | Deployed together as one unit |
|---|---|---|---|
| **Local Emulator** | Developer inner loop and automated unit, integration, and `Access Rules` tests (`TRD Test strategy`) | Developer workstation running Firebase Emulator Suite (`Auth`, `Firestore`, `Functions`, `Hosting`) + Android Emulator/device running `Mobile App` against local emulators | `functions/` TypeScript build + `firebase/firestore.rules` + `firebase/firestore.indexes.json` loaded into Emulator Suite |
| **`staging` (`europe-west3`)** | Pre-release QA, real-device 4G timing tests (`NFR-02`–`NFR-05`), load tests (`NFR-01`), and backup/restore drills (`NFR-08`) | Dedicated Firebase project (`dawr-staging`, `europe-west3`): `Cloud Firestore`, `Access Rules`, Cloud Functions 2nd Gen (`Command API`, `Timer Worker`, `Maintenance Scheduler`, `Notification Dispatcher`, `Email Dispatcher`), `Cloud Tasks`, 1 `Cloud Scheduler` job, `Firebase Auth`, `Remote Config`, `Firebase Hosting` (`Privacy Site`), `Secret Manager` (1 active SMTP secret), `Crashlytics`, `App Check` (debug/monitor); staging APKs via `Firebase App Distribution` | Single Firebase CLI release (`functions` + `firestore:rules` + `firestore:indexes` + `hosting`); separate signed staging APK build for `Mobile App` |
| **`prod` (`europe-west3`)** | Live pilot (Milestone 1) and public Android v1 release (Milestone 2) | Dedicated Firebase project (`dawr-prod`, `europe-west3`): identical managed stack as `staging` (1 `Cloud Scheduler` job, 1 active `Secret Manager` SMTP version, Artifact Registry cleanup policy per `TR-20`, Cloud Monitoring & billing alerts per `TR-20`/`TR-23`, Play Integrity `App Check` enforced in Milestone 2 per `TR-16`); signed release APKs via `Firebase App Distribution` and `GitHub Releases` | Single Firebase CLI release (`functions` + `firestore:rules` + `firestore:indexes` + `hosting`) preceded by a `Backup CLI` snapshot (`TR-21`); separate signed release APK build for `Mobile App` |

## Meeting the targets

### Non-functional targets

| NFR | How the design meets it | Where it could fall short |
|---|---|---|
| `NFR-01` | `AD-04` limits waiting Customers to 2 document reads per transition, `AD-06` bounds Analytics reads to daily summary docs, `AD-08` caps lookup/join spam, and `Command API` transactions serialize bursts cleanly in `europe-west3` | Unbounded retries in a buggy client build or accidental listener leaks in `Mobile App` could spike Firestore reads past daily free quotas |
| `NFR-02` | `Mobile App` holds persistent `Cloud Firestore` real-time snapshot listeners on the Public Queue Projection and own Ticket (`AD-01`, `AD-04`), bypassing polling and secondary triggers; `AD-12` auto-resyncs on reconnect | Severe 4G packet loss inside shielded Egyptian clinic basements or prolonged Firestore SDK backoff after extended offline periods |
| `NFR-03` | Lookup and join run in `europe-west3` (low RTT from Egypt) via single-hop `Command API` Callables (`AD-01`) with a compact transaction and immediate navigation to cached-ready Live Ticket stream | Cold starts on 2nd Gen Cloud Functions after idle periods can add 1–2s to the first join of the day |
| `NFR-04` | `AD-07` dispatches FCM inline right after transaction commit inside the same already-warm Function instance, avoiding a second trigger cold start | Transient FCM backend throttling or Android OEM battery-optimization / Doze delays on end-user receipt (server dispatch itself remains fast) |
| `NFR-05` | `AD-02` schedules an exact per-Ticket delayed `Cloud Tasks` callback (`Timer Worker`) rather than a coarse 1-minute cron poll | Cold start on `Timer Worker` combined with Cloud Tasks dispatch jitter on a completely idle container could consume several seconds of the window |
| `NFR-06` | Strong TypeScript/Dart static typing (`AD-11`), strict offline mutation locking (`AD-12`), automated Emulator test suite (`TRD G-01`), and `Firebase Crashlytics` telemetry alerting developers (`TR-23`) | Device-specific Android camera (`mobile_scanner`) or OEM WebView/Google Sign-In quirks across older supported Android handsets (`TR-17`) |
| `NFR-07` | Core services inherit Google Cloud / Firebase regional SLA in `europe-west3`; all deploys are atomic and scheduled maintenance windows follow `NFR-07` | Single-region `europe-west3` outage (accepted under `TR-20` cost constraint) or a broken `Access Rules` deploy until rolled back within `TR-21` |
| `NFR-08` | `Backup CLI` captures pre-release JSON snapshots (`AD-10`, `TR-21`) and `Firebase CLI` / Artifact Registry retain prior releases (`TR-20`) for rapid rollback and staging restore drills | Corrupted or outdated local backup archive if a developer skips the pre-release `Backup CLI` step |

### Failure handling

| Failure in the TRD | Handled by | How |
|---|---|---|
| Device loses internet connectivity | `Mobile App` (`AD-12`) | `connectivity_plus` + Firestore `isFromCache` triggers persistent localized offline banner, keeps cached state readable, disables all Callable mutation buttons, and auto-resyncs on reconnect (`TR-06`) |
| Camera permission denied or poor lighting on QR scan | `Mobile App` | Camera permission denial or scan fallback routes directly to the Fallback Queue Code entry form (`R-06`, `R-08`), handled by the same `Command API` lookup path |
| Concurrent join hits capacity cap or duplicate join race | `Command API` (`AD-01`) | Single `Cloud Firestore` transaction checks cap, active-ticket limits, and cooldown atomically; excess or duplicate joins fail cleanly and return existing Ticket ID on duplicate join (`TR-03`) |
| Customer taps `Leave Queue` while Staff taps `Call Next` / `Start Serving` | `Command API` (`AD-01`) | Both Callables execute Firestore transactions against the same Queue and Ticket documents; Firestore serializes them so only one valid transition commits and both clients refresh via live snapshot (`NFR-02`) |
| Staff device goes offline while a Ticket is `Called` | `Cloud Tasks` + `Timer Worker` + `Notification Dispatcher` (`AD-02`) | Delayed Cloud Task fires on expiry, transitions unchanged Ticket to `Missed`, clears active slot, notifies Customer via FCM, and Staff `Mobile App` re-syncs `Missed` upon reconnect (`TR-04`, `NFR-05`) |
| Daily midnight reset or stuck-ticket job errors | `Maintenance Scheduler` + `Cloud Monitoring` + `Firebase Remote Config` (`AD-03`, `AD-09`) | Job logs structured failure triggering developer alert (`TR-23`); every transition is idempotent for safe manual/retry execution; developers can enable Remote Config maintenance notice (`TR-22`) if needed |
| Critical regression shipped in a pilot APK | `Firebase Remote Config` + `Mobile App` + `Backup CLI` (`AD-09`, `AD-10`) | Developers raise minimum-version or maintenance flag in Remote Config (`TR-22`) immediately without store review, and roll back backend within `TR-21` if server-related |

### Zero-cost budget verification (`TR-20`)

All estimates below are verified against official Google Cloud / Firebase pricing pages on **2026-12-17** for `NFR-01` load across `staging` and `prod` combined:

| Service | Verified free allowance (billing account / project) | Projected v1 usage (`NFR-01`) | Monthly cost | Source & date |
|---|---|---|---|---|
| `Cloud Firestore` (`europe-west3`) | 50,000 reads/day, 20,000 writes/day, 20,000 standard deletes/day, 1 GiB storage, 10 GiB/mo egress (per project) | < 5,000 reads/day, < 1,000 writes/day, < 200 standard deletes/day, < 50 MiB storage (`AD-03`, `AD-04`, `AD-06`) | **$0.00** | cloud.google.com/firestore/pricing, 2026-12-17 |
| Cloud Functions 2nd Gen / Cloud Run (`europe-west3`, Tier 2) | 2,000,000 requests/mo, 180,000 vCPU-s/mo, 360,000 GiB-s/mo (Tier 1 spending credit; ~40% Tier 2 multiplier) | < 50,000 requests/mo (< 2% of Tier-2-adjusted credit) | **$0.00** | cloud.google.com/run/pricing, 2026-12-17 |
| `Cloud Tasks` (`europe-west3`) | 1,000,000 billable operations/mo per billing account | < 2,000 ops/mo (`AD-02`) | **$0.00** | cloud.google.com/tasks/pricing, 2026-12-17 |
| `Cloud Scheduler` | 3 free jobs/mo per billing account (all projects combined) | **2 jobs** total: 1 `staging` + 1 `prod` (`AD-03`) | **$0.00** | cloud.google.com/scheduler/pricing, 2026-12-17 |
| `Secret Manager` | 6 active secret versions/mo, 10,000 access ops/mo per billing account | **2 active versions** total (1 `staging` + 1 `prod`, old versions destroyed on rotation; `AD-15`) | **$0.00** | cloud.google.com/secret-manager/pricing, 2026-12-17 |
| `Firebase Remote Config` | 100,000 fetch requests/day per project | < 1,000 fetches/day (`AD-09`) | **$0.00** | firebase.google.com/pricing, 2026-12-17 |
| `Firebase Hosting` | 10 GB storage, 360 MB/day transfer | < 5 MB static HTML/CSS (`AD-09`) | **$0.00** | firebase.google.com/pricing, 2026-12-17 |
| `Firebase Auth`, `FCM`, `Crashlytics`, `App Check` (Play Integrity), `App Distribution`, `GitHub Releases`, `Gmail SMTP` | Included free within standard quotas; Artifact Registry capped at 0.5 GB free via `TR-20` cleanup policy; `Backup CLI` avoids `europe-west3` GCS (`AD-10`) | Within all free limits | **$0.00** | firebase.google.com & github.com, 2026-12-17 |

## Code structure

```text
Dawr/
├── app/                                # Mobile App (Flutter Android client)
│   ├── lib/core/                       # Mobile App: routing, theme, RTL/l10n, offline guard, alerts, Remote Config
│   └── lib/features/                   # Mobile App: feature modules (auth, organization, queue_ops, customer_ticket, analytics, reviews, settings)
├── functions/                          # Cloud Functions 2nd Gen (TypeScript, Node.js 22 LTS)
│   ├── src/commands/                   # Command API: Callable handlers & transactional domain use cases
│   ├── src/timers/                     # Timer Worker: onTaskDispatched Auto-Skip Grace Timer handler
│   ├── src/scheduled/                  # Maintenance Scheduler: hourly stuck-ticket, midnight reset & retention sweep
│   ├── src/integrations/               # Notification Dispatcher (notifications/) & Email Dispatcher (email/)
│   └── src/shared/                     # Shared pure domain logic (Adaptive ETA math, validators, Cairo time helpers)
├── firebase/                           # Access Rules & Firestore config
│   ├── firestore.rules                 # Access Rules: read-only authorization & write denial
│   └── firestore.indexes.json          # Composite indexes for History, Analytics & Maintenance queries
├── hosting/                            # Privacy Site (static bilingual HTML/CSS for Firebase Hosting)
│   └── public/                         # Arabic/English Privacy Policy pages
├── scripts/                            # Developer operational scripts
│   └── backup/                         # Backup CLI: Admin SDK Firestore export & restore scripts
└── docs/                               # Architecture & product/technical specifications
```

### Allowed imports and enforcement

- **`app/lib/features/*` (`Mobile App`):**
  - Each feature (`data`, `domain`, `presentation`) may import `app/lib/core/` and its own internal layers (`presentation` → `domain` → `data`; `domain` must not import Flutter UI or Firebase SDKs).
  - Features must not import another feature's private `data/` or `presentation/` internals; cross-feature sharing goes through `core/` or exported feature barrel files.
  - `Mobile App` must never call Firestore write APIs (enforced server-side by `Access Rules` and checked in code review + `dart analyze` with `flutter_lints`).
- **`functions/src/*` (Backend):**
  - `commands/` (`Command API`), `timers/` (`Timer Worker`), and `scheduled/` (`Maintenance Scheduler`) may import `integrations/` (`Notification Dispatcher`, `Email Dispatcher`) and `shared/`.
  - `integrations/` may import `shared/` only — never `commands/`, `timers/`, or `scheduled/`, and never write domain state to `Cloud Firestore`.
  - `shared/` must remain pure TypeScript with zero imports from `commands/`, `timers/`, `scheduled/`, or `integrations/`.
  - Enforced automatically via **ESLint `no-restricted-imports`** in `functions/` and **`dart analyze` (`flutter_lints`)** in `app/` (`AD-11`).

## Coverage

Every P0 and P1 `TR` and every `NFR` from [TRD.md](TRD.md) is covered:

| TR / NFR | Component | Decision | State |
|---|---|---|---|
| `TR-01` | `Command API`, `Access Rules`, `Mobile App` | `AD-01`, `AD-05`, `AD-11` | Met |
| `TR-02` | `Command API` | `AD-01` | Met |
| `TR-03` | `Command API` | `AD-01` | Met |
| `TR-04` | `Command API`, `Timer Worker`, `Notification Dispatcher` | `AD-02`, `AD-07` | Met |
| `TR-05` | `Maintenance Scheduler`, `Notification Dispatcher` | `AD-03`, `AD-06` | Met |
| `TR-06` | `Mobile App`, `Access Rules` | `AD-01`, `AD-04`, `AD-12` | Met |
| `TR-07` | `Command API`, `Mobile App` | `AD-04` | Met |
| `TR-08` | `Command API`, `Email Dispatcher` | `AD-07`, `AD-15` | Met |
| `TR-09` | `Notification Dispatcher`, `Mobile App` | `AD-07`, `AD-12` | Met |
| `TR-10` | `Mobile App`, `Command API`, `Access Rules` | `AD-01`, `AD-06`, `AD-15` | Met |
| `TR-11` | `Maintenance Scheduler` | `AD-03` | Met |
| `TR-12` | `Command API` | `AD-13` | Met |
| `TR-13` | `Command API` | None | Met |
| `TR-14` | `Access Rules`, `Command API` | `AD-04`, `AD-05` | Met |
| `TR-15` | `Command API`, `Maintenance Scheduler` | `AD-08` | Met |
| `TR-16` | `Privacy Site`, `Mobile App`, `Command API` | `AD-09`, `AD-14` | Met |
| `TR-17` | `Mobile App` | `AD-11`, `AD-14` | Met |
| `TR-18` | `Mobile App`, `Notification Dispatcher` | `AD-11`, `AD-15` | Met |
| `TR-19` | `Mobile App` | `AD-11` | Met |
| `TR-20` | `Command API`, `Timer Worker`, `Maintenance Scheduler`, `Email Dispatcher`, `Backup CLI` | `AD-01`, `AD-02`, `AD-03`, `AD-10`, `AD-15` | Met |
| `TR-21` | `Backup CLI` | `AD-10` | Met |
| `TR-22` | `Mobile App` | `AD-09` | Met |
| `TR-23` | `Command API`, `Timer Worker`, `Maintenance Scheduler`, `Email Dispatcher`, `Mobile App` | `AD-07` | Met |
| `NFR-01` | `Command API`, `Access Rules`, `Mobile App` | `AD-01`, `AD-04`, `AD-06`, `AD-08` | Met |
| `NFR-02` | `Mobile App`, `Command API`, `Access Rules` | `AD-01`, `AD-04`, `AD-12` | Met |
| `NFR-03` | `Command API`, `Mobile App` | `AD-01` | Met |
| `NFR-04` | `Notification Dispatcher`, `Command API`, `Timer Worker` | `AD-07` | Met |
| `NFR-05` | `Timer Worker`, `Command API` | `AD-02` | Met |
| `NFR-06` | `Mobile App` | `AD-11`, `AD-12` | Met |
| `NFR-07` | `Command API`, `Timer Worker`, `Maintenance Scheduler`, `Access Rules` | `AD-01` | Met |
| `NFR-08` | `Backup CLI` | `AD-10` | Met |

## Risks and technical debt

| Risk or debt | Impact | Mitigation, or when to pay it back | Owner |
|---|---|---|---|
| Non-GMS Android handsets (e.g., Huawei without Google Play Services) fail Play Integrity attestation in Milestone 2 (`AD-14`) | Visitors on non-GMS phones cannot use the app once `TR-16` enforces App Check | Serve non-GMS visitors via Staff one-tap Walk-in Tickets (`R-11`); monitor Milestone 1 pilot device mix and revisit custom attestation in v2 only if share is material | Engineering Lead (Ali) |
| `europe-west3` Cloud Run Tier 2 pricing multiplier (~40%) consumes free compute credits faster than Tier 1 regions | Runaway client retries or function loops could trigger unexpected Blaze charges (`TR-20`) | Enforce `Cloud Tasks` max retry limits, `Command API` rate limiting (`AD-08`), and `TR-20` billing alerts | Engineering Lead (Ali) |
| Billing-account-wide free caps (3 `Cloud Scheduler` jobs, 6 `Secret Manager` active versions, 0.5 GB Artifact Registry) | Adding a 4th scheduled job or leaving rotated secret versions enabled triggers immediate small charges | Keep strictly 1 Scheduler job and 1 active SMTP secret per environment (`AD-03`, `AD-15`), destroy rotated secret versions, and enforce Artifact Registry cleanup (`TR-20`) | Engineering Lead (Ali) |
| Off-cloud local JSON snapshots from `Backup CLI` contain Customer PII (`AD-10`) | Risk of PII exposure or retaining deleted-user data past `TR-12` windows if local files are mishandled | Encrypt snapshots at rest, keep gitignored outside the repo, restrict to the two developers, and rotate/purge superseded backups; migrate to managed GCS exports when budget permits | Engineering Lead (Ali) |
| First-time `Cloud Tasks` (`onTaskDispatched`) IAM invoker setup under the Milestone 1 schedule | Delayed Auto-Skip verification could slip `G-01` | Provision and test `Timer Worker` end-to-end on `staging` on Day 1 of Milestone 1 | Engineering Lead (Ali) |
| Synchronous account deletion (`AD-13`) and rasterized poster PDFs (`AD-15`) | Very long-lived user accounts could slow deletion; poster PDFs contain high-DPI raster images rather than vector text | Pay back in v2 by chunking deletion via `Cloud Tasks` if per-user history grows large; vector poster export only if multi-page text PDFs are requested | Engineering Lead (Ali) |

## Open questions

None — all architectural decisions for v1 are settled and zero open questions block Milestone 1 or Milestone 2. (The three TRD assumptions on `TR-12`, `TR-13`, and `TR-15` remain unchanged from [TRD.md](TRD.md).)

## Superseded decisions

None — initial version 1.0.

## Related documents

- [PRD.md](PRD.md)
- [TRD.md](TRD.md)
- API.md (planned)
- DATABASE.md (planned)
- [SECURITY.md](SECURITY.md)
- [GIT_WORKFLOW.md](GIT_WORKFLOW.md)

*(No `DOCKER.md` is planned: DAWR runs on serverless Firebase services and the local Firebase Emulator Suite without custom application containers.)*

## Change log

| Version | Date | Change |
|---|---|---|
| 1.0 | 2026-12-17 | Initial full architecture document created from PRD.md and TRD.md v1.0 following four-round architecture interview |
| 1.1 | 2026-12-19 | Updated `AD-07`, `Command API`, and `Flow 4` for `API-07` two-phase commit + post-commit `EXT-03` delivery replay (GitHub `#36` under `SPEC-2.1`) |
| 1.2 | 2026-12-20 | Added `package_info_plus` and `url_launcher` to the technology stack table for the `API-31` startup build gate and external HTTPS update links (GitHub `#67` under `SPEC-3.1`) |
| 1.3 | 2026-12-24 | Added `permission_handler` to the technology stack table for the notification permission explanation and device settings link (GitHub `#96` under `SPEC-3.2`) |
