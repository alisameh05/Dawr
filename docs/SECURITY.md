# Security: DAWR (دور)

**Status:** Approved · **Version:** 1.1 · **Date:** 2026-12-19 · **Owner:** Engineering Lead (Ali) · **Reviewers:** Co-developer · **Source:** [PRD.md](PRD.md), [TRD.md](TRD.md) version 1.0, [ARCHITECTURE.md](ARCHITECTURE.md) version 1.1, [API.md](API.md) version 1.3, [DATABASE.md](DATABASE.md) version 1.2

## Security summary

DAWR enforces security through a **zero-client-write, server-authoritative CQRS-lite boundary** (`AD-01`): `Mobile App` reads `Cloud Firestore` through strict, read-only `Access Rules` (`DB-01`–`DB-15`), while every state mutation executes inside validated, transactional `Command API` Callable Cloud Functions (2nd Gen) co-located in `europe-west3` (`TR-01`, `TR-03`, `TR-20`). Identity and tenancy rely on `Firebase Auth` (`DB-16`) with an immutable `role` Custom Claim for zero-read Customer/Provider separation combined with live Firestore membership lookups (`DB-03`, `DB-04`, `DB-07.assignedStaffUids`) for instant Staff revocation (`AD-05`). Customer contact PII (`email` in `DB-16`, `fcmToken` in `DB-02`) and private Reviews (`DB-13`) are structurally isolated from Staff and public queue projections (`DB-09`, `AD-04`, `TR-14`). Backend execution runs under three least-privilege custom service accounts (eliminating `roles/editor`), internal workers (`EV-01`, `EV-02`) accept Google Cloud IAM OIDC tokens only, SMTP credentials live in a single `Secret Manager` JSON secret per environment (`AD-15`), off-cloud `Backup CLI` snapshots use ADC plus `scrypt` + AES-256-GCM encryption (`AD-10`), and outside-Play `Firebase App Check` (Play Integrity) transitions from monitor mode in Milestone 1 (`G-01`) to enforcement on `Command API` and `Cloud Firestore` in Milestone 2 (`G-02`, `TR-16`, `AD-14`).

## Threat model

### Scope

- **In scope (runtime):** `Mobile App` (Android 8.0+ Flutter client, local `Shared Preferences`, offline Firestore cache), `Firebase Auth` (`DB-16`), `Cloud Firestore` and `Access Rules` (`DB-01`–`DB-15`), Cloud Functions 2nd Gen (`Command API`, `Timer Worker`, `Maintenance Scheduler`, `Notification Dispatcher`, `Email Dispatcher`), `Cloud Tasks` (`EV-01`), `Cloud Scheduler` (`EV-02`), `Secret Manager` (`gmail-smtp-config`), `Firebase Remote Config` (`API-31`), `Privacy Site` (`Firebase Hosting` Privacy Policy and `/q/*` static fallback), and external integrations (`EXT-01`–`EXT-05`).
- **In scope (operational & release tooling):** `Backup CLI` (`scripts/backup/`), Firebase CLI deployments, Android release `.jks` keystores, `Firebase App Distribution`, and `GitHub Releases` APK assets.
- **Out of scope for v1:** iOS builds, APNs, and Sign in with Apple (budget-deferred in [TRD.md](TRD.md) Constraints); payment gateways and billing logic (`PRD Non-goals`); public venue discovery or unauthenticated browser queuing (`PRD Non-goals`).

### Trust boundaries

```mermaid
flowchart TB
    subgraph untrusted["Untrusted Zone: Public Internet & User Devices"]
        custDev["Android Device (Customer / Modified APK)"]
        provDev["Android Device (Staff / Admin)"]
        camBrowser["Mobile Browser (Native Camera QR Scan)"]
    end

    subgraph edge["Firebase Edge & Public Static Layer"]
        auth["Firebase Auth (DB-16)"]
        rc["Firebase Remote Config (API-31)"]
        hosting["Privacy Site (Firebase Hosting /q/* & Policy)"]
        appCheck["Play Integrity App Check (EXT-04)"]
    end

    subgraph gcpData["GCP europe-west3: Data & Rules Boundary"]
        rules["Access Rules (Read-Only, Zero Client Writes)"]
        fs[("Cloud Firestore (DB-01 to DB-15)")]
    end

    subgraph gcpCompute["GCP europe-west3: Least-Privilege Compute"]
        cmd["Command API (dawr-cmd-sa)"]
        workers["Timer Worker EV-01 & Maintenance Scheduler EV-02 (dawr-worker-sa)"]
        secrets["Secret Manager (gmail-smtp-config)"]
    end

    subgraph gcpSched["GCP Internal Orchestration"]
        tasks["Cloud Tasks & Cloud Scheduler (dawr-invoker-sa OIDC)"]
    end

    subgraph ext["External Providers"]
        fcm["Firebase Cloud Messaging (EXT-02)"]
        smtp["Gmail SMTP TLS (EXT-03)"]
    end

    subgraph ops["Developer Workstation (2FA Google Accounts)"]
        devCli["Backup CLI & Release Ops (ADC, .jks Keystores)"]
        archives[("Encrypted Off-Cloud Backups (scrypt + AES-256-GCM)")]
        dist["Firebase App Distribution & GitHub Releases"]
    end

    custDev -->|"TB-01: HTTPS + Auth JWT + App Check"| cmd
    provDev -->|"TB-01: HTTPS + Auth JWT + App Check"| cmd
    custDev -->|"TB-01: TLS Read Snapshots + App Check"| rules
    provDev -->|"TB-01: TLS Read Snapshots + App Check"| rules
    custDev -->|"TB-01: Sign-in / OAuth / Reset"| auth
    provDev -->|"TB-01: Sign-in / OAuth / Reset"| auth
    custDev -->|"TB-01: Startup Gate"| rc
    provDev -->|"TB-01: Startup Gate"| rc
    camBrowser -->|"TB-02: HTTPS Static GET (no-referrer, noindex)"| hosting
    cmd -.->|"Verify attestation (M2 enforce)"| appCheck
    rules -.->|"Verify attestation (M2 enforce)"| appCheck
    rules -->|"Authorized reads only"| fs

    tasks -->|"TB-03: IAM OIDC Token Only (allUsers denied)"| workers
    cmd -->|"TB-04: Enqueue EV-01"| tasks
    cmd -->|"TB-04: ACID Transactions & Auth Admin"| fs
    cmd -->|"TB-04: Custom Claims & Delete"| auth
    cmd -->|"TB-04: Scoped Secret Read (API-07)"| secrets
    workers -->|"TB-04: Idempotent Transactions & Purges"| fs
    cmd -->|"TB-04: Inline Push & Email"| fcm
    cmd -->|"TB-04: SMTP over TLS"| smtp
    workers -->|"TB-04: Inline Push"| fcm

    devCli -->|"TB-05: ADC (Zero Static SA Keys)"| fs
    devCli -->|"TB-05: Encrypted Export/Restore"| archives
    devCli -->|"TB-05: Signed APK + SHA256SUMS"| dist
```

| Boundary | Edge | Protocol & Transport | Auth & Attestation | Enforcement |
|---|---|---|---|---|
| `TB-01` | `Mobile App` → `Command API`, `Access Rules`, `Firebase Auth`, `Remote Config` | HTTPS / TLS 1.2+ (`usesCleartextTraffic="false"` in release) | Firebase Auth ID token (`Authorization: Bearer`) + Play Integrity App Check (`X-Firebase-AppCheck`, M1 monitor / M2 enforce on Callables & Firestore) | `Access Rules` (`SC-05`), `Command API` validators & rate limits (`SC-01`–`SC-04`, `SC-11`, `SC-12`) |
| `TB-02` | Public browser → `Privacy Site` (`/q/*`, Privacy Policy) | HTTPS (HSTS enforced) | Unauthenticated public static read | Strict HTTP security headers in `firebase.json` (`SC-15`); zero backend logic or cookies (`AD-09`) |
| `TB-03` | `Cloud Tasks` (`EV-01`) & `Cloud Scheduler` (`EV-02`) → `Timer Worker` & `Maintenance Scheduler` | Internal HTTPS | Google Cloud IAM OIDC token from `dawr-invoker-sa`; `allUsers` explicitly denied | Cloud Run IAM invoker binding (`SC-07`), `callNonce` & idempotency checks (`SC-12`) |
| `TB-04` | `Command API` / Workers → `Cloud Firestore`, `Firebase Auth`, `Secret Manager`, `FCM`, `Gmail SMTP` | Google internal RPC / HTTPS / SMTP over TLS (465/587) | Dedicated `dawr-cmd-sa` and `dawr-worker-sa` IAM bindings (`SC-07`); SMTP App Password from `Secret Manager` (`SC-08`) | Least-privilege IAM, resource-scoped secret binding, template escaping & daily org email cap (`SC-07`, `SC-08`, `SC-11`) |
| `TB-05` | Developer workstation → `Cloud Firestore` (`Backup CLI`), Firebase deploy, `GitHub Releases` / `App Distribution` | HTTPS / TLS | Short-lived developer ADC (`gcloud auth application-default login`) on 2FA Google accounts (`SC-08`, `SC-09`); separate `staging`/`prod` `.jks` keystores (`SC-14`) | Zero static SA JSON keys, `scrypt` + AES-256-GCM archives, `SHA256SUMS.txt` (`SC-09`, `SC-14`) |

### Assets and attacker capabilities

**Security-critical assets:**
1. **Authentication credentials & claims (`DB-16`):** User email addresses, password hashes, OAuth identities, refresh tokens, and immutable `role` Custom Claims.
2. **Customer PII & private feedback (`DB-01`, `DB-02`, `DB-10`, `DB-13`, `Backup CLI` archives):** Display names, Android `fcmToken`s, historical ticket records, private Admin-only review comments, and off-cloud encrypted backups.
3. **Queue & ticket operational integrity (`DB-03`, `DB-04`, `DB-07`, `DB-09`, `DB-10`, `DB-12`):** Sequential ticket numbering, single-active-slot exclusivity, capacity caps, Adaptive ETA rolling windows, and `Africa/Cairo` analytics aggregates.
4. **Access & discovery codes (`DB-05`, `DB-06`, `DB-08`):** Active 6-character `fallbackCode`s (`31^6`) and 8-character single-use `inviteCode`s (`32^8`).
5. **Infrastructure credentials & signing material:** `Secret Manager` `gmail-smtp-config` App Password (`AD-15`), GCP service account permissions (`SC-07`), and Android release `.jks` keystores (`AD-14`, `SC-14`).
6. **Zero-cost Blaze quota budget (`TR-20`):** Daily Firestore reads/writes/deletes, Cloud Run free compute credits, and shared ~500/day Gmail SMTP quota.

**Realistic attacker capabilities:**
- **Modified Customer APK / scriptable client:** Decompiles release APK, extracts Firebase config (`google-services.json`, which is public by design), registers Email+Password accounts, crafts direct Firestore read/write requests or raw Callable HTTPS payloads, and replays or races requests.
- **Disgruntled or removed Staff member:** Holds a previously issued Firebase Auth ID token (valid up to 1 hour) and knows `orgId`, `queueId`, `sessionId`, and past `fallbackCode`s.
- **Malicious self-registered Org Admin:** Creates a free Organization via `API-04` and attempts to abuse `API-07` (`Gmail SMTP` spam/phishing), inject untrusted strings into bilingual names, or probe other Organizations (`IDOR`).
- **External unauthenticated actor:** Scans printed door QR posters remotely (from shared photos), probes `/q/*` URLs, or invokes public Cloud Run HTTPS endpoints directly.
- **Stolen or lost developer device / leaked artifact:** Gains access to local disk or git history if backups, `.env` secrets, or `.jks` keystores were mishandled.

**Explicit non-capabilities (out of threat model):** Compromise of Google Cloud / Firebase managed infrastructure in `europe-west3`, forging Google Play Integrity or Firebase Auth RS256 JWT signatures without Google's private keys, or physical extraction from another user's locked Android handset.

### Prioritized threats

| ID | Threat / Abuse Path | Boundary & Impacted Assets | Likelihood | Impact | Priority | Mitigated by |
|---|---|---|---|---|---|---|
| `TH-01` | **Role escalation & direct Firestore tampering:** Modified APK attempts direct Firestore writes to forge Tickets, modify `assignedStaffUids`, bypass Org/Queue caps, or switch `customer` ↔ `service_provider` via `API-01`. | `TB-01` · `DB-01`, `DB-03`, `DB-04`, `DB-07`, `DB-10`, `DB-16` | High | Critical | **Critical** | `SC-02`, `SC-04`, `SC-05`, `SC-13` |
| `TH-02` | **Cross-tenant IDOR & PII / private Review exposure:** Customer, Staff, or Admin attempts to read another user's `users`/`userPrivate` (`fcmToken`), another Org's `queues`/`tickets`/`dailyQueueStats`, or Staff reads private `DB-13` `reviews` or prior-day `DB-12` stats. | `TB-01` · `DB-01`, `DB-02`, `DB-04`, `DB-05`, `DB-10`, `DB-12`, `DB-13` | High | High | **Critical** | `SC-04`, `SC-05`, `SC-06`, `SC-10` |
| `TH-03` | **Unauthorized internal worker invocation & over-privileged runtime SA:** External caller hits `Timer Worker` (`EV-01`) or `Maintenance Scheduler` (`EV-02`) URLs directly to skip Tickets or trigger midnight resets; or a compromised Function abuses default Compute SA `roles/editor`. | `TB-03`, `TB-04` · `DB-07`, `DB-10`, `Secret Manager`, GCP project | Medium | Critical | **Critical** | `SC-07`, `SC-08`, `SC-12` |
| `TH-04` | **Stale JWT access after Staff removal or Account Deletion:** Removed Staff keeps calling `API-20`/`API-21` or reading `API-27` with a <1h JWT; deleted user replays `API-01` before JWT expiry; or unlocked Admin phone deletes an Org (`API-06`) without re-auth. | `TB-01` · `DB-03`, `DB-04`, `DB-07`, `DB-10`, `DB-16` | Medium | High | **High** | `SC-03`, `SC-04`, `SC-05` |
| `TH-05` | **Brute-force guessing of `fallbackCode` & `inviteCode`:** Automated client enumerates 6-char `fallbackCode` (`API-15`/`API-16`) or 8-char `inviteCode` (`API-09`) to discover private queues or join an Organization as unauthorized Staff. | `TB-01` · `DB-05`, `DB-06`, `DB-07`, `DB-08` | Medium | High | **High** | `SC-01`, `SC-11`, `SC-13` |
| `TH-06` | **Leaked permanent QR codes, `Referer` leaks & remote queue-stuffing:** Photo-shared door QR posters, `/q/<fallbackCode>` leaked via HTTP `Referer` or search indexing, or Sybil Customer accounts stuffing a Queue to `capacityCap`. | `TB-01`, `TB-02` · `DB-07`, `DB-08`, `DB-10` | High | Medium | **High** | `SC-11`, `SC-12`, `SC-13`, `SC-15` |
| `TH-07` | **Concurrent race & double-tap replay corruption:** Simultaneous Customer joins across Queues bypassing the 3-ticket limit, `cancelTicket` vs `startServing`/`EV-01` races, or dropped-4G retries causing duplicate Walk-ins or double `callNext`. | `TB-01`, `TB-03` · `DB-01`, `DB-07`, `DB-09`, `DB-10`, `DB-15` | High | High | **High** | `SC-12` |
| `TH-08` | **Shared Gmail SMTP quota exhaustion & email template injection:** Malicious Admin loops `API-07` + `API-08` to burn DAWR's ~500/day Gmail quota or embeds malicious HTML/CRLF headers inside `Organization.nameEn`/`Queue.nameEn` to phish recipients. | `TB-01`, `TB-04` · `EXT-03` Gmail quota, recipient trust | Medium | High | **High** | `SC-01`, `SC-11` |
| `TH-09` | **Denial-of-wallet / Firebase Blaze free-tier exhaustion (`TR-20`):** Automated traffic floods Callables or Firestore reads, triggering Cloud Run autoscaling or exceeding 50K reads / 20K writes per day. | `TB-01`, `TB-04` · GCP billing budget (`$0/mo` target) | Medium | High | **High** | `SC-11`, `SC-12`, `SC-13`, `SC-16` |
| `TH-10` | **Secret, keystore, or off-cloud `Backup CLI` compromise:** Leaked `gmail-smtp-config` App Password, compromised `prod` Android `.jks` keystore (breaking Play Integrity trust), or stolen unencrypted local Firestore backup exposing Customer PII. | `TB-04`, `TB-05` · `Secret Manager`, `.jks`, `DB-01`–`DB-15` backups | Low | Critical | **High** | `SC-08`, `SC-09`, `SC-14`, `SC-16` |
| `TH-11` | **Repackaged sideloaded APK, cleartext MITM, or ADB backup extraction:** Attacker distributes trojanized APK outside Play Store, intercepts unencrypted traffic on local Wi-Fi, or pulls cached Firestore/Auth tokens via `adb backup`. | `TB-01`, `TB-05` · End-user sessions & cached state | Medium | High | **High** | `SC-13`, `SC-14` |
| `TH-12` | **PII leakage via logs, Crashlytics, or stale offline backups:** Customer `email`, `fcmToken`, `displayName`, `comment`, or `inviteCode` logged to Cloud Monitoring/Crashlytics; or deleted user data retained indefinitely in local archives past `R-02`. | `TB-04`, `TB-05` · Customer PII (`TR-12`, `TR-14`) | Medium | Medium | **Medium** | `SC-09`, `SC-10` |

## Security controls catalog

| ID | Control | Boundary | Enforced From | Mitigates | Serves |
|---|---|---|---|---|---|
| `SC-01` | Firebase Auth hardening: Email Enumeration Protection, server-side 8-char Password Policy, and `email_verified == true` gate on Service Provider Org actions (`API-04`, `API-09`) | `TB-01` | M1 (`G-01`) | `TH-05`, `TH-08` | `TR-01`, `R-01` |
| `SC-02` | Immutable `Firebase Auth` Custom Claim `role` (`customer` \| `service_provider`) set once in `API-01` (`AD-05`, `DR-01`) | `TB-01`, `TB-04` | M1 (`G-01`) | `TH-01` | `TR-01`, `R-01` |
| `SC-03` | Recent re-authentication (`auth_time <= 300s`) + `"DELETE"` phrase on `API-03` and `API-06`; `revokeRefreshTokens(uid)` on `API-03` + `checkRevoked: true` on `API-01`/`API-03` | `TB-01`, `TB-04` | M1 (`G-01`) | `TH-04` | `TR-12`, `R-02` |
| `SC-04` | Live Firestore Organization & Queue membership authorization (`DB-03`, `DB-04`, `DB-07.assignedStaffUids`) for instant Staff revocation (`AD-05`) | `TB-01`, `TB-04` | M1 (`G-01`) | `TH-01`, `TH-02`, `TH-04` | `TR-01`, `R-04` |
| `SC-05` | Read-only `Cloud Firestore` `Access Rules` denying all direct client writes and isolating `DB-01`–`DB-15` (including DST-safe `DB-12.staffReadableUntil` + `resource == null` handling) | `TB-01` | M1 (`G-01`) | `TH-01`, `TH-02`, `TH-04` | `TR-01`, `TR-10`, `TR-14` |
| `SC-06` | Structural PII & private Review isolation (`DB-16` email only in Auth, `DB-02` server-only `fcmToken`, zero-PII `DB-09` projections & `DB-13` Reviews) | `TB-01`, `TB-04` | M1 (`G-01`) | `TH-02` | `TR-12`, `TR-14` |
| `SC-07` | Least-privilege Cloud Functions 2nd Gen IAM (`dawr-cmd-sa`, `dawr-worker-sa`, `dawr-invoker-sa`) and OIDC-only ingress (`allUsers` denied on `EV-01`, `EV-02`) | `TB-03`, `TB-04` | M1 (`G-01`) | `TH-03` | `TR-04`, `TR-05`, `TR-20` |
| `SC-08` | `Secret Manager` single JSON secret (`gmail-smtp-config`, `europe-west3`, 180-day rotation + immediate old-version destroy) and 2FA GCP Console IAM separation | `TB-04`, `TB-05` | M1 (`G-01`) | `TH-03`, `TH-10` | `TR-08`, `TR-20`, `TR-23` |
| `SC-09` | `Backup CLI` off-cloud security: ADC-only auth (zero static SA JSON keys), Node `crypto` `scrypt` + AES-256-GCM encryption, max 3 snapshots / 30-day retention disclosed in Privacy Policy | `TB-05` | M1 (`G-01`) | `TH-10`, `TH-12` | `TR-12`, `TR-16`, `TR-20`, `TR-21`, `NFR-08` |
| `SC-10` | PII-free structured logging & Crashlytics scrubbing, synchronous `API-03` erasure/anonymization (`AD-13`), and `EV-02` automated retention purges (`TR-11`) | `TB-04`, `TB-05` | M1 (`G-01`) | `TH-02`, `TH-12` | `TR-11`, `TR-12`, `TR-14`, `TR-23` |
| `SC-11` | Server-side rate limiting (`DB-14`: `10/60s` `API-15`, `5/60s` `API-16`/`API-09`, `10/24h` per-Org `API-07` `inviteEmail`), CSPRNG code generation, and `API-07` HTML-escaping / CRLF stripping | `TB-01`, `TB-04` | M1 (`G-01`) | `TH-05`, `TH-06`, `TH-08`, `TH-09` | `TR-02`, `TR-08`, `TR-15` |
| `SC-12` | Atomic Firestore transactions, concurrency locks (`DB-01.lastJoinAt`, `DB-07`, `callNonce`), 24h `DB-15` idempotency keys, and Cloud Functions `maxInstances` caps (`10`/`2`/`1`) | `TB-01`, `TB-03`, `TB-04` | M1 (`G-01`) | `TH-03`, `TH-06`, `TH-07`, `TH-09` | `TR-03`, `TR-04`, `TR-20` |
| `SC-13` | `Firebase App Check` (Play Integrity outside-Play SHA-256) monitor in M1 → enforced on `Command API` + `Cloud Firestore` in M2 (`AD-14`), zero debug tokens in `prod` | `TB-01` | M1 monitor → **M2 enforce (`G-02`)** | `TH-01`, `TH-05`, `TH-06`, `TH-09`, `TH-11` | `TR-16` |
| `SC-14` | Android APK release governance: separate `staging`/`prod` `.jks` keystores, `SHA256SUMS.txt` digests, `allowBackup="false"`, `usesCleartextTraffic="false"`, R8 + `--obfuscate --split-debug-info` | `TB-01`, `TB-05` | M1 (`G-01`) | `TH-10`, `TH-11` | `TR-16`, `NFR-06` |
| `SC-15` | `Privacy Site` (`Firebase Hosting`) HTTP headers (`Referrer-Policy: no-referrer`, `X-Robots-Tag: noindex, nofollow` on `/q/**`, HSTS, `nosniff`, `DENY`, zero-script CSP) | `TB-02` | M1 (`G-01`) | `TH-06` | `TR-16`, `TR-02` |
| `SC-16` | Emergency kill-switch & forced-update gate (`API-31` `Firebase Remote Config`) + rapid backend/rules rollback (`TR-21`) and `TR-20` billing alerts (`$1`/`$5`) | `TB-01`, `TB-05` | M1 (`G-01`) | `TH-09`, `TH-10` | `TR-20`, `TR-21`, `TR-22`, `TR-23` |

## Authentication, session, and re-authentication policy

### Sign-in methods and password controls (`SC-01`)

- **Supported v1 providers (`EXT-01`, `TR-17`):** Email + Password and 1-tap Google Sign-In on Android (Sign in with Apple is deferred with iOS per [TRD.md](TRD.md) Constraints).
- **Email Enumeration Protection:** Enabled on both `dawr-staging` and `dawr-prod` in `Firebase Auth` so sign-in and password-reset endpoints never reveal whether an email address is registered.
- **Server-side Password Policy (`R-01`):** Enable `Firebase Auth` built-in Password Policy (Identity Platform free tier on Blaze remains **$0/mo up to 50,000 MAU**, verified within `TR-20`) enforcing a minimum length of **8 characters** server-side, paired with identical client-side validation in `Mobile App`.
- **Email verification (`email_verified`):**
  - Google Sign-In accounts automatically carry `email_verified: true`.
  - For Email + Password sign-ups, `Mobile App` triggers `sendEmailVerification()` upon account creation for **Service Providers** and guides them to verify before onboarding.
  - `Command API` **enforces `request.auth.token.email_verified === true`** inside `API-04` (`createOrganization`) and `API-09` (`redeemStaffInvite`), returning `email_not_verified` (`failed-precondition`) otherwise. This blocks unverified disposable accounts from creating spam Organizations or abusing `API-07` `Gmail SMTP`.
  - Email + Password **Customers** are not blocked from `API-01`, `API-15`, or `API-16` while unverified so walk-up visitors scanning a QR poster at a clinic or university door can join within `NFR-03` (`≤ 3s`); anti-Sybil protection relies on `TR-15` rate limits (`SC-11`), `R-08` active-ticket/cooldown limits, Admin QR rotation (`API-13`), and Milestone 2 Play Integrity App Check (`SC-13`).

### Immutable account role and token refresh (`SC-02`)

- `API-01` (`registerUser`) is the sole operation that writes `DB-16` `customClaims.role` (`"customer"` or `"service_provider"`).
- Inside `API-01`, `Command API` checks both `DB-16` (`getUser(uid).customClaims.role`) and `DB-01` (`users/{uid}.role`):
  - If unset: sets `customClaims: { role }` and creates `DB-01` + `DB-02`, returning `requiresTokenRefresh: true`.
  - If already set to the same `role`: returns the existing profile with `requiresTokenRefresh: false` (idempotent).
  - If already set to the opposite `role`: rejects with `role_immutable` (`failed-precondition`, `DR-01`).
- Immediately upon `requiresTokenRefresh == true`, `Mobile App` calls `currentUser.getIdToken(true)` before invoking any role-gated Callable or opening Firestore listeners (`API.md` Access).
- Organization membership (`orgId`, `memberRole`, `assignedQueueIds`) is **never** stored in Auth Custom Claims (`AD-05`).

### Sensitive action re-authentication and session revocation (`SC-03`, `SC-04`)

- **Recent re-authentication (`auth_time <= 300s`):** Both `API-03` (`deleteAccount`) and `API-06` (`deleteOrganization`) verify `(Date.now() / 1000) - request.auth.token.auth_time <= 300` server-side in addition to requiring `confirmPhrase === "DELETE"`. If stale, `Command API` rejects with `reauth_required` (`failed-precondition`), prompting `Mobile App` to re-authenticate via Password or Google Sign-In before retrying.
- **Instant Staff revocation (`SC-04`, `AD-05`):** Removing a Staff member (`API-10`), deleting an Organization (`API-06`), or deleting a Staff account (`API-03`) atomically deletes `DB-04` (`staffMembers/{orgId}_{uid}`) and strips `uid` from every affected `DB-07` (`queues.assignedStaffUids`). Every Provider Callable and `Access Rules` check reads live Firestore state, so revocation takes effect immediately on the next request and tears down active snapshot listeners without waiting for the 1-hour JWT TTL.
- **Deleted-user JWT revocation (`SC-03`):** Because `deleteUser(uid)` alone does not invalidate already-minted ID tokens until expiry (up to 1 hour), `API-03` calls `admin.auth().revokeRefreshTokens(uid)` immediately prior to `admin.auth().deleteUser(uid)` (after Phase 1 deletes `DB-01`/`DB-02` and Phase 2 anonymizes `DB-10`). `API-01` (`registerUser`) and `API-03` (`deleteAccount`) explicitly call `admin.auth().verifyIdToken(rawToken, true)` (`checkRevoked: true`) — or verify active Auth user existence via `getUser(uid)` — preventing a deleted user's cached JWT from re-registering an orphan `DB-01` profile.

## Authorization and `Cloud Firestore` `Access Rules` policy matrix

### Global `Access Rules` invariants (`SC-05`)

All client access to `Cloud Firestore` (`firebase/firestore.rules`) follows five non-negotiable invariants (specification-level policy; implementation code lives in `firebase/firestore.rules` and is verified by `G-01` Emulator tests):

1. **Default deny:** Any path not explicitly matched is denied for all operations.
2. **Zero direct client writes (`AD-01`, `DR-20`):** `allow create, update, delete: if false;` on every collection `DB-01`–`DB-15`. All mutations pass exclusively through `Command API`, `Timer Worker`, and `Maintenance Scheduler` using the Firebase Admin SDK.
3. **Authenticated baseline:** Every `allow get` or `allow list` requires `request.auth != null` and validates `request.auth.token.role` against the required immutable claim (`'customer'` or `'service_provider'`).
4. **Live tenancy & active-Organization gate:** Provider rules check `DB-03` (`organizations/{orgId}`) has `deletedAt == null` and verify either Admin ownership (`org.adminUid == request.auth.uid`) or live Staff assignment (`DB-04` existence / `request.auth.uid in queue.assignedStaffUids`).
5. **Query-shape alignment:** Every `allow list` rule is statically provable against the exact equality filters in `QR-01`–`QR-43` ([DATABASE.md](DATABASE.md) Queries) so Firestore evaluates at most one cached `get()` per query execution.

### Exact policy matrix (`DB-01`–`DB-16`)

| ID | Collection / Store | Direct Writes | `allow get` Policy | `allow list` Policy | Lookup Cost & Key Constraints | Enforces |
|---|---|---|---|---|---|---|
| `DB-01` | `users/{uid}` | Denied | `auth != null && auth.uid == uid` | Denied | 0 `get()` · Serves `API-22` (`QR-01`) | `TR-01`, `TR-14` |
| `DB-02` | `userPrivate/{uid}` | Denied | Denied | Denied | Server-only (`fcmToken` isolation, `QR-02`) | `TR-14`, `DR-20` |
| `DB-03` | `organizations/{orgId}` | Denied | `role == 'service_provider' && resource.data.deletedAt == null && (resource.data.adminUid == auth.uid \|\| exists(staffMembers/{orgId}_{auth.uid}))` | Denied | 0 `get()` (Admin) / 1 `exists()` (Staff) · Serves `API-25` (`QR-03`) | `TR-01`, `AD-05` |
| `DB-04` | `staffMembers/{docId}` | Denied | `role == 'service_provider' && (resource.data.uid == auth.uid \|\| isActiveOrgAdmin(resource.data.orgId))` | `role == 'service_provider' && isActiveOrgAdmin(resource.data.orgId)` | 1 `get(DB-03)` (Admin `API-26` `QR-06`, query filters `orgId == X`); 0 `get()` (Staff self-`get`) | `TR-01`, `AD-05` |
| `DB-05` | `staffInvites/{inviteId}` | Denied | `role == 'service_provider' && isActiveOrgAdmin(resource.data.orgId)` | `role == 'service_provider' && isActiveOrgAdmin(resource.data.orgId)` | 1 `get(DB-03)` · Admin-only (`API-26` `QR-08`, query filters `orgId == X`); isolates optional `email` | `TR-01`, `TR-14` |
| `DB-06` | `inviteCodes/{inviteCode}` | Denied | Denied | Denied | Server-only lookup & uniqueness lock (`QR-11`) | `TR-01`, `DR-07`, `DR-20` |
| `DB-07` | `queues/{queueId}` | Denied | `role == 'service_provider' && (isActiveOrgAdmin(resource.data.orgId) \|\| (resource.data.archived == false && auth.uid in resource.data.assignedStaffUids))` | Same predicate as `get` | **0 `get()` for Staff** (`QR-15` filters `orgId`, `archived == false`, `assignedStaffUids array-contains uid`); 1 `get(DB-03)` for Admin (`QR-13`/`QR-14`) | `TR-01`, `AD-05`, `DR-20` |
| `DB-08` | `queueCodes/{fallbackCode}` | Denied | Denied | Denied | Server-only lookup & revocation (`QR-18`) | `TR-02`, `DR-08`, `DR-20` |
| `DB-09` | `publicQueueProjections/{queueId}` | Denied | `auth != null` | Denied | 0 `get()` · Zero-PII doc (`AD-04`, `API-24` `QR-19`); `list` denied so queues cannot be enumerated | `TR-06`, `TR-14`, `AD-04` |
| `DB-10` | `tickets/{ticketId}` | Denied | **(a)** `role == 'customer' && resource.data.customerUid == auth.uid`; **OR (b)** `role == 'service_provider' && isActiveOrgAdmin(resource.data.orgId)`; **OR (c)** `role == 'service_provider' && isAssignedStaffForActiveSession(resource.data.orgId, resource.data.queueId, resource.data.sessionId)` | Same 3 branches as `get` | (a) 0 `get()` (`QR-21`, `QR-22` filter `customerUid == auth.uid`); (b) 1 `get(DB-03)`; (c) 1 `get(DB-07)` verifying `q.orgId == orgId && q.archived == false && auth.uid in q.assignedStaffUids && sessionId == q.currentSessionId` (`API-27` `QR-23` filters `orgId`, `queueId`, `sessionId`) | `TR-01`, `TR-06`, `TR-10`, `TR-14` |
| `DB-11` | `rejoinCooldowns/{uid}_{queueId}` | Denied | Denied | Denied | Server-only cooldown state (`QR-27`) | `TR-03`, `DR-20` |
| `DB-12` | `dailyQueueStats/{docId}` | Denied | **(a)** When `resource != null`: `role == 'service_provider' && (isActiveOrgAdmin(resource.data.orgId) \|\| (isAssignedStaff(resource.data.queueId) && request.time < resource.data.staffReadableUntil))`; **OR (b)** When `resource == null` *(empty day)*: `role == 'service_provider' && isAdminOrAssignedStaff(docId.split('_')[0])` | `role == 'service_provider' && isActiveOrgAdmin(resource.data.orgId)` *(Admin-only `list`)* | Staff uses direct `get` on `{queueId}_{todayCairo}` (`QR-29`); `docId.split('_')[0]` safely extracts `queueId` (20-char auto-IDs never contain `_`) so empty-day reads return clean non-existence instead of `permission-denied`; Admin `list` serves `QR-30`/`QR-31` | `TR-01`, `TR-10`, `DR-18` |
| `DB-13` | `reviews/{reviewId}` | Denied | `role == 'service_provider' && isActiveOrgAdmin(resource.data.orgId)` | `role == 'service_provider' && isActiveOrgAdmin(resource.data.orgId)` | 1 `get(DB-03)` · Strictly Admin-only (`API-30` `QR-35`–`QR-38`); Customers and Staff denied (`TR-14`) | `TR-10`, `TR-14`, `DR-20` |
| `DB-14` | `rateLimits/{key}` | Denied | Denied | Denied | Server-only rate-limit counters (`QR-40`) | `TR-15`, `DR-20` |
| `DB-15` | `idempotencyKeys/{uid}_{requestId}` | Denied | Denied | Denied | Server-only response cache & `API-07` delivery state (`QR-42`; caller-isolated by `{uid}`, accessed only after live auth/tenancy check) | `TR-03`, `DR-20` |
| `DB-16` | `Firebase Auth users` *(managed)* | Auth SDK / Admin SDK only | Self via Auth SDK; Admin SDK on server | Admin SDK only | `email` never mirrored to Firestore (`SC-06`); `customClaims.role` writable only by `API-01` (`SC-02`) | `TR-01`, `TR-12`, `TR-14` |

### Key policy nuances

- **Helper predicates (`isActiveOrgAdmin`, `isAssignedStaff`):** `isActiveOrgAdmin(orgId)` fetches `DB-03` (`organizations/{orgId}`) and asserts `exists` ∧ `data.deletedAt == null` ∧ `data.adminUid == request.auth.uid`. `isAssignedStaff(queueId)` fetches `DB-07` (`queues/{queueId}`) and asserts `exists` ∧ `data.archived == false` ∧ `request.auth.uid in data.assignedStaffUids`.
- **Why `DB-12` handles `resource == null`:** Because `dailyQueueStats/{queueId}_{dateCairo}` is created lazily on the first finalized Ticket of the Cairo day ([DATABASE.md](DATABASE.md) `DB-12`), a Staff member opening Today's summary before the first Ticket completes issues a `get` where `resource == null`. Branch `(b)` verifies the caller is Admin or assigned Staff of `docId.split('_')[0]` so Firestore returns a clean empty snapshot (`exists == false`) without exposing other Organizations' existence or throwing `permission-denied`.
- **Why `DB-10` Admin reads remain Org-wide:** Matches [DATABASE.md](DATABASE.md) `DB-10` and [PRD.md](PRD.md) Information Handled ("Admin: aggregated analytics & session logs") while still excluding all Customer email, auth provider ID, and `fcmToken` PII (`TR-14`). `callNonce` stored on `DB-10` is not a client capability token because `EV-01` (`Timer Worker`) rejects all non-OIDC callers (`SC-07`).

## Backend IAM, service-to-service, and secrets security

### Least-privilege Cloud Functions 2nd Gen service accounts (`SC-07`)

The default Compute Engine service account (`<project-number>-compute@developer.gserviceaccount.com`, carrying `roles/editor`) is **never** used by DAWR functions. Provision three dedicated custom service accounts per environment (`dawr-staging` and `dawr-prod`) during `MG-03`:

| Service Account | Attached To | Granted IAM Roles & Scope | Cloud Run Ingress (`roles/run.invoker`) | `maxInstances` Cap (`SC-12`) |
|---|---|---|---|---|
| `dawr-cmd-sa@<project>.iam.gserviceaccount.com` | `Command API` Callables (`API-01`–`API-21`) | `roles/datastore.user` (project), `roles/firebaseauth.admin` (project — Custom Claims & `API-03` deletion), `roles/cloudtasks.enqueuer` (queue `autoSkipGraceTimer`), `roles/firebasecloudmessaging.admin` (FCM send), `roles/logging.logWriter`, `roles/secretmanager.secretAccessor` (**resource-scoped strictly to `gmail-smtp-config` secret**, bound in code only to `API-07` `createStaffInvite`), `roles/iam.serviceAccountUser` (scoped strictly to `dawr-invoker-sa` so `API-21` can enqueue OIDC tasks) | `allUsers` *(Firebase Callable functions validate Auth JWT + App Check inside the function runtime)* | `10` per Callable |
| `dawr-worker-sa@<project>.iam.gserviceaccount.com` | `Timer Worker` (`EV-01`) & `Maintenance Scheduler` (`EV-02`) | `roles/datastore.user` (project), `roles/firebasecloudmessaging.admin` (FCM send), `roles/logging.logWriter`. **Explicitly excluded:** zero `firebaseauth.admin`, zero `secretmanager.secretAccessor`, zero `cloudtasks.enqueuer`. | **`allUsers` DENIED**; `dawr-invoker-sa` ONLY | `2` (`EV-01`), `1` (`EV-02` — prevents overlapping hourly sweeps) |
| `dawr-invoker-sa@<project>.iam.gserviceaccount.com` | `Cloud Tasks` (`autoSkipGraceTimer`) & `Cloud Scheduler` (`hourlyMaintenanceSweep`) OIDC identity | `roles/run.invoker` **scoped strictly to the `EV-01` and `EV-02` Cloud Run services** | N/A (caller identity only) | N/A |

### Service-to-service verification (`TB-03`)

- **`EV-01` (`autoSkipGraceTimer`):** `Command API` enqueues tasks via `firebase-admin/functions` `taskQueue("autoSkipGraceTimer")` configured with `dawr-invoker-sa` OIDC token signing. Cloud Run verifies the Google-signed OIDC JWT (`aud` matching the `EV-01` service URL and `email == dawr-invoker-sa`) before invoking `Timer Worker`. Any direct external HTTP request returns `403 Forbidden`.
- **`EV-02` (`hourlyMaintenanceSweep`):** The single hourly `Cloud Scheduler` job per environment (`AD-03`) authenticates with `dawr-invoker-sa` OIDC token against `Maintenance Scheduler`. Manual developer replay during incident recovery runs via `gcloud scheduler jobs run` (authenticated via 2FA developer IAM, never by making the URL public).

### `Secret Manager` and GCP Console governance (`SC-08`)

- **SMTP secret layout (`AD-15`):** Store Gmail username and Google App Password together in a single JSON secret named `gmail-smtp-config` per environment (`{ "user": "<dawr-project-gmail>", "pass": "<16-char-app-password>" }`), configured with **user-managed single-region replication in `europe-west3`** (`TR-20`). This consumes exactly **2 of 6** free billing-account active secret versions (`1` `staging` + `1` `prod`).
- **Rotation cadence & zero-cost version destruction:** Rotate the Gmail App Password every **180 days**, or immediately upon suspected leak or developer offboarding:
  1. Generate a new Google App Password on the dedicated project Gmail account.
  2. Add a new version to `gmail-smtp-config` (`gcloud secrets versions add`).
  3. Trigger a smoke test of `API-07` (`createStaffInvite`) on `staging`, then `prod`, confirming `emailSent: true`.
  4. Immediately **destroy** the previous secret version (`gcloud secrets versions destroy <old-version>`) and revoke the old Google App Password in Google Account settings so active versions never exceed 2 (`TR-20`).
- **Non-sensitive config:** Non-secret environment values (e.g., Hosting domain, environment name) live in gitignored `.env.<project>` files; `.gitignore` and pre-commit checks prohibit committing `.env*`, `*.jks`, `*.keystore`, `*service-account*.json`, or backup archives.
- **Human GCP / Firebase Console IAM:**
  - Both developers (Engineering Lead Ali and Co-developer) authenticate using **individual Google accounts with mandatory 2FA**; zero shared personal passwords.
  - **`dawr-prod`:** Ali holds `Owner`; Co-developer holds least-privilege deployer/viewer roles (`Firebase Admin` / `Cloud Functions Developer` / `Logs Viewer` / `Monitoring Viewer` / `Cloud Firestore Viewer` — without `Owner` or unilateral `Secret Manager Admin`), maintaining full `TR-23` incident visibility while minimizing accidental production deletion risk.
  - **`dawr-staging`:** Both Ali and Co-developer hold `Owner` for rapid pilot testing and `NFR-08` restore drills.

## Data protection, PII handling, and `Backup CLI` security

### Data classification

| Classification | Stores & Fields | Protection & Access Controls |
|---|---|---|
| **Secrets & Signing Material** | `Secret Manager` (`gmail-smtp-config`), Android `.jks` keystores, `Backup CLI` encryption passphrases | Never committed to Git or logged; resource-scoped IAM (`SC-08`), password manager storage (`SC-09`, `SC-14`) |
| **Restricted PII** | `DB-16` (`email`, password hash, OAuth ID), `DB-02` (`fcmToken`), `DB-05` (optional invite `email`), off-cloud `Backup CLI` archives | Isolated from all cross-user reads (`SC-05`, `SC-06`); `DB-02` server-only; `DB-16` never copied to Firestore; backups encrypted with `scrypt` + AES-256-GCM (`SC-09`) |
| **User / Operational PII** | `DB-01` (`displayName`), `DB-04` (`displayName`), `DB-10` (`customerUid`, `displayLabel`), `DB-13` (optional free-text `comment`) | Role-scoped `Access Rules` (`SC-05`); scrubbed/anonymized synchronously on `API-03` (`TR-12`); purged after `TR-11` window (`EV-02`) |
| **Zero-PII Operational & Aggregates** | `DB-03`, `DB-06`, `DB-07`, `DB-08`, `DB-09` (`publicQueueProjections`), `DB-12` (`dailyQueueStats`), `DB-11`, `DB-14`, `DB-15`, `Firebase Remote Config` | Zero contact info or names in `DB-09` (`AD-04`) or `DB-12` (`AD-06`); control collections deny all client reads (`SC-05`) |

### PII erasure, retention, and log scrubbing (`SC-10`)

- **Synchronous account erasure (`TR-12`, `AD-13`):** `API-03` cancels active `Waiting`/`Called` Tickets (`<= 3`), hard-deletes `DB-01` and `DB-02`, batch-anonymizes all historical `DB-10` Tickets (`customerUid = null`, `displayLabel = "Deleted User"`) in 400-doc batches (severing linkage to zero-PII `DB-13` Reviews without scanning `reviews`), calls `revokeRefreshTokens(uid)`, and deletes `DB-16` (`Firebase Auth` user) within seconds — well inside the `R-02` 24-hour ceiling.
- **Automated retention purges (`TR-11`, `AD-03`):** `EV-02` (`Maintenance Scheduler`) hard-deletes finalized `DB-10` Tickets and `DB-12` stats after **12 months** (`365 days`), expired/revoked/redeemed `DB-05` Staff invites after **30 days**, soft-deleted Organization children after **30 days**, and `DB-11`/`DB-14`/`DB-15` ephemeral control docs after expiry/24 hours.
- **Logging & Crashlytics scrubbing:** Structured logs (`Cloud Monitoring`) and `Firebase Crashlytics` crash reports/custom keys **may log only** opaque IDs (`uid`, `orgId`, `queueId`, `ticketId`, `sessionId`, `requestId`), `errorCode`, HTTP/gRPC status, latency, and counts. They **must never log** `email`, `fcmToken`, `displayName`, `displayLabel`, `comment`, `fallbackCode`, `inviteCode`, `Authorization` headers, `X-Firebase-AppCheck` tokens, or SMTP credentials.

### `Backup CLI` off-cloud encryption, auth, and retention (`SC-09`, `AD-10`)

- **Developer authentication (zero static keys):** `scripts/backup/` authenticates to `Cloud Firestore` exclusively via **Application Default Credentials (`gcloud auth application-default login`)** bound to the developer's 2FA Google account. Downloading long-lived Service Account JSON key files to workstations is **prohibited**.
- **Archive encryption standard:** `Backup CLI` encrypts exported JSON snapshots in memory before touching disk using built-in Node.js `crypto` (zero external binaries):
  - **Key derivation:** `crypto.scryptSync(passphrase, salt, 32, { N: 16384, r: 8, p: 1 })` with a fresh cryptographically random **32-byte salt** per archive.
  - **Authenticated cipher:** **`AES-256-GCM`** with a fresh random **12-byte IV** and **16-byte authentication tag** (detects tampering or wrong passphrase on restore before writing any document).
  - **Envelope format:** Binary or versioned JSON header `{ version: 1, alg: "scrypt-aes-256-gcm", salt, iv, tag, ciphertext }`, written outside the Git workspace (or inside a gitignored local folder verified by `.gitignore`).
  - **Passphrase hygiene:** Separate high-entropy passphrases (≥ 24 random characters) for `dawr-staging` and `dawr-prod`, stored in a password manager (never in `.env`, Git, shell history, or chat logs); read interactively via hidden stdin prompt or transient terminal session input.
- **Retention & Privacy Policy alignment (`TR-12`, `TR-16`):** Retain at most the **last 3 pre-release snapshots, capped at 30 days maximum**, restricted strictly to the two developers. Permanently delete superseded encrypted archives upon capturing a newer release snapshot (and when any snapshot reaches 30 days). The static `Privacy Site` Privacy Policy (`TR-16`) must explicitly disclose this bounded 30-day encrypted disaster-recovery backup window alongside the `R-02` 24-hour live PII erasure commitment.

## Rate limiting, anti-abuse, and input hardening

### Settled rate limits (`SC-11`, `TR-15`, `DB-14`)

All rate limits execute inside atomic Firestore transactions on `DB-14` (`rateLimits/{key}`) so enforcement is consistent across stateless Cloud Functions instances (`AD-08`):

| Operation | `DB-14` Key | Window | Settled Limit | On Exceed | Purpose |
|---|---|---|---|---|---|
| `API-15` (`lookupQueue`) | `{uid}_lookupQueue` | 60s fixed | **10** attempts / 60s | `rate_limited` (`resource-exhausted`, `retryAfterSeconds`) | Stops `fallbackCode` guessing & lookup flooding (`TH-05`, `TH-09`) |
| `API-16` (`joinQueue`) | `{uid}_joinQueue` | 60s fixed | **5** attempts / 60s | `rate_limited` (`resource-exhausted`, `retryAfterSeconds`) | Slows queue-stuffing & contention spam (`TH-05`, `TH-06`, `TH-09`) |
| `API-09` (`redeemStaffInvite`) | `{uid}_redeemStaffInvite` | 60s fixed | **5** attempts / 60s | `rate_limited` (`resource-exhausted`, `retryAfterSeconds`) | Stops `inviteCode` brute-forcing (`TH-05`) |
| `API-07` (`createStaffInvite` email) | `{orgId}_inviteEmail` | 24h fixed | **10** outbound emails / 24h | Skip `Email Dispatcher` and return `emailSent: false` with shareable `inviteCode` (`TR-08`); reserved at commit only when `email != null` and active-window `count < 10` (resetting when `windowStart + 24h <= now`), never re-charged on `requestId` replay | Protects shared ~500/day Gmail SMTP quota & blocks spam relay (`TH-08`) |

### Cryptographic randomness, input validation, and template escaping (`SC-11`, `SC-12`)

- **CSPRNG code generation:** `fallbackCode` (`6` chars from `A-HJKMNP-Z2-9`, which excludes `0`, `O`, `1`, `I` and `L` per `R-06`; `31^6 ≈ 8.88 × 10^8` keyspace) and `inviteCode` (`8` chars from `A-HJ-NP-Z2-9`, `32^8 ≈ 1.10 × 10^12` keyspace) must be generated using Node.js `crypto.randomInt(0, alphabet.length)` (never `Math.random()`). `callNonce` uses `crypto.randomUUID()`.
- **Strict input validation:** Every `Command API` Callable trims strings, uppercases `fallbackCode`/`inviteCode`/`prefix`, enforces exact schema types, enum allowlists, and character-length caps (`R-01`, `R-03`, `R-05`, `R-11`, `R-21`), and rejects unknown/malformed inputs with `invalid_input` (`invalid-argument`) before touching Firestore.
- **Email template injection prevention (`API-07`, `TH-08`):** `Email Dispatcher` (`EXT-03`) strictly HTML-escapes (`&`, `<`, `>`, `"`, `'`) all dynamic Organization and Queue names in the HTML body, strips `\r` and `\n` characters from subject lines and headers (preventing SMTP header injection), and validates recipient email syntax (max 254 chars) before calling `nodemailer`.
- **Anti-abuse & concurrency controls (`SC-12`):**
  - **Leaked QR mitigation (`TH-06`):** Admin taps **Regenerate QR Code** (`API-13`), atomically deleting the old `DB-08` document so old posters fail `API-15`/`API-16` immediately (`TR-02`). Combined with `R-08` (max 1 active Ticket/Queue, max 3 across Queues, 5-min self-cancel cooldown in `DB-11`) and `R-12` (server-side Auto-Skip Grace Timer).
  - **Concurrency fencing (`TH-07`):** `DB-01.lastJoinAt` serializes cross-queue simultaneous joins per Customer (`DR-09`); `DB-07` serializes sequential numbering, capacity caps, and single active slot (`DR-10`, `DR-11`); `DB-15` 24-hour idempotency keys (`{uid}_{requestId}`) isolate callers and deduplicate `API-04`, `API-07`, `API-11`, `API-19`, and `API-21` (`callNext`) after re-checking live caller authorization (`AD-05`); for `API-07`, `DB-15` guarantees at most one invite, one slot, one `DB-14` quota charge, and one post-commit `EXT-03` send without inferring `emailSent: true` when delivery is pending or interrupted; `callNonce` fences late/duplicate `EV-01` deliveries (`DR-12`).
  - **Denial-of-wallet circuit breakers (`TH-09`):** `maxInstances` caps (`10` Callables, `2` `EV-01`, `1` `EV-02`) paired with `TR-20` GCP Billing alerts at `$1` and `$5`.

## Client, App Check, and `Privacy Site` hardening

### `Firebase App Check` rollout (`SC-13`, `AD-14`, `TR-16`)

| Aspect | Milestone 1 (`G-01` Pilot) | Milestone 2 (`G-02` Public Android v1) |
|---|---|---|
| **Attestation provider** | Play Integrity (`EXT-04`) registered with outside-Play release `.jks` SHA-256 fingerprint (`AD-14`) | Same (`dawr-prod` release `.jks` SHA-256) |
| **`Command API` (`API-01`–`API-21`)** | `enforceAppCheck: false` (monitor mode; metrics observed in Console) | **`enforceAppCheck: true`** (`app_check_failed` on unattested calls) |
| **`Cloud Firestore` (`Access Rules`)** | Monitor mode (unenforced) | **Enforced** in Firebase Console App Check settings |
| **`Firebase Auth` & `Remote Config`** | Unenforced | **Unenforced** (guarantees `API-31` maintenance/update screens and clear GMS guidance always load) |
| **Token TTL & Debug tokens** | 1-hour default TTL; Debug Provider permitted **only** in local Emulator & `dawr-staging` | 1-hour default TTL; **zero debug tokens ever registered in `dawr-prod`** |
| **Cutover gate** | N/A | Before enabling M2 enforcement on `dawr-prod`: (1) monitor metrics show **≥ 95% verified requests** on pilot builds, and (2) `API-31` `min_supported_build_number` is bumped to block any pre-App-Check pilot APKs |
| **Non-GMS devices** | Works during M1 monitor mode | Blocked by Play Integrity; served via Staff one-tap Walk-in Tickets (`R-11`, `AD-14`) |

### Android APK signing, keystore governance, and build hardening (`SC-14`)

- **Separate keystores:** Maintain distinct upload/release `.jks` keystores for `dawr-staging` and `dawr-prod` (never reuse debug or staging keys in production). Both `.jks` files and `key.properties` are strictly gitignored.
- **Keystore custody:** Engineering Lead (Ali) stores the `prod` `.jks`, keystore password, and key alias/password encrypted inside a password manager, with an encrypted offline recovery copy held securely by Co-developer so keystore loss never bricks future upgrades or Play Integrity SHA-256 attestation.
- **Sideload integrity verification:** Every `GitHub Releases` APK release publishes a companion `SHA256SUMS.txt` digest (computed from the signed release APK) so venues and users installing outside Google Play can verify binary integrity (`TH-11`).
- **Release build hardening (enforced from Milestone 1 `G-01`):**
  - `android:allowBackup="false"` and `android:fullBackupContent="false"` in `AndroidManifest.xml` (prevents `adb backup` extraction of local Firestore cache, Auth tokens, and `Shared Preferences`).
  - `android:usesCleartextTraffic="false"` in the release `AndroidManifest.xml` (cleartext HTTP permitted solely in the local-emulator debug build flavor).
  - Enable Android R8/ProGuard code shrinking (`minifyEnabled true`, `shrinkResources true`) and Flutter release obfuscation (`flutter build apk --release --obfuscate --split-debug-info=build/symbols`), uploading debug symbols to `Firebase Crashlytics` (`NFR-06`) while keeping `build/symbols` out of Git.
  - **No custom client-side root/emulator detection in v1:** Avoids false-positive lockouts on older/budget Egyptian Android devices (`TR-17`); integrity relies on server-side enforcement (M1) and Google Play Integrity (M2, `AD-14`).
  - **Safe text rendering:** Render all user-entered text (`displayLabel`, `comment`, `nameAr`/`nameEn`) strictly via Flutter `Text` widgets (never WebViews or HTML renderers), eliminating XSS in `Mobile App`.

### `Privacy Site` (`Firebase Hosting`) security headers (`SC-15`)

Configure `hosting.headers` in `firebase.json` prior to `MG-04` (`G-01`) for `Privacy Site` (`AD-09`, `TR-16`):

| Route Pattern | Header | Value | Purpose |
|---|---|---|---|
| `/**` | `Referrer-Policy` | `no-referrer` | Prevents `/q/<fallbackCode>` from leaking into `Referer` headers when visitors tap external APK download links (`TH-06`) |
| `/q/**` | `X-Robots-Tag` | `noindex, nofollow, noarchive` | Prevents search engines from indexing active Queue URLs and `fallbackCode`s (`TH-06`) |
| `/**` | `Strict-Transport-Security` | `max-age=31536000; includeSubDomains` | Enforces HTTPS-only connections (`TB-02`) |
| `/**` | `X-Content-Type-Options` | `nosniff` | Prevents MIME-sniffing attacks |
| `/**` | `X-Frame-Options` | `DENY` | Prevents clickjacking of Privacy Policy or `/q/*` download links |
| `/**` | `Content-Security-Policy` | `default-src 'none'; style-src 'self'; img-src 'self'; base-uri 'none'; frame-ancestors 'none'; form-action 'none'` | Zero-script static posture matching `ARCHITECTURE.md` (`Privacy Site` must not execute scripts or collect telemetry) |

## Security verification and release gates

Aligns directly with [TRD.md](TRD.md) Release Gates (`G-01` and `G-02`):

### Gate `G-01` (Milestone 1 — Android P0 Pilot, blocking)

1. **Automated Firestore `Access Rules` test suite (`@firebase/rules-unit-testing`):**
   - Covers every collection `DB-01`–`DB-15` with positive and negative assertions across 6 caller personas: unauthenticated, Customer (own vs. other), Staff (assigned vs. unassigned vs. just-removed), and Admin (own Org vs. other Org vs. soft-deleted Org).
   - Verifies direct client `create`/`update`/`delete` is **denied on all 15 collections** (`DR-20`).
   - Verifies `DB-02`, `DB-06`, `DB-08`, `DB-11`, `DB-14`, `DB-15` deny all client reads.
   - Verifies `DB-09` allows `get` for authenticated users and denies `list`.
   - Verifies `DB-10` Staff read is blocked for prior `sessionId` and unassigned `queueId`, and `DB-13` Reviews deny Customers and Staff.
   - Verifies `DB-12` Staff Today `get` succeeds when `request.time < staffReadableUntil`, fails when `request.time >= staffReadableUntil`, and returns clean empty non-existence on `resource == null` for assigned Staff while denying unassigned Staff.
2. **Automated `Command API` security integration tests (Emulator Suite):**
   - Immutable role enforcement (`API-01` rejects role switch with `role_immutable`) and `checkRevoked` / deleted-JWT rejection after `API-03`.
   - `email_verified` gate on `API-04` and `API-09` (`email_not_verified`).
   - `auth_time <= 300s` (`reauth_required`) and `"DELETE"` check on `API-03` and `API-06`.
   - Instant Staff revocation on `API-10` (`remove` and `assignQueues`).
   - Rate-limit ceilings on `API-15` (`10/60s`), `API-16` (`5/60s`), `API-09` (`5/60s`), and `API-07` (`10 emails/24h` per Org gracefully returning `emailSent: false` with zero repeat charge on replay), plus HTML-escaping & CRLF stripping in `Email Dispatcher`.
   - Atomic concurrency & idempotency tests (`TR-03`, `DR-09`–`DR-12`), including `API-07` 24h replay across all delivery outcomes (no email, exhausted quota, in-progress retry, SMTP success, timeout, failure, lost reply, interrupted post-commit recording), caller isolation (`{uid}_{requestId}`), and live Admin authorization checks on replay.
3. **Infrastructure & build verification (`staging` & `prod`):**
   - Confirm `dawr-cmd-sa`, `dawr-worker-sa`, and `dawr-invoker-sa` are attached, default Compute SA is unused, and unauthenticated `curl` against `EV-01` and `EV-02` URLs returns `403`.
   - Confirm `gmail-smtp-config` has 1 active version per env (`<= 2` total), `maxInstances` caps are deployed, and `git status` / secret-scan confirms zero `.env*`, `.jks`, or SA JSON keys in Git.
   - Confirm release APK has `allowBackup="false"`, `usesCleartextTraffic="false"`, R8 + `--obfuscate`, valid `prod` `.jks` signature, and `Privacy Site` returns all `SC-15` headers (`curl -I`).

### Gate `G-02` (Milestone 2 — Full Android v1 Release, blocking)

All `G-01` checks plus:
1. **Play Integrity `App Check` enforcement verification (`TR-16`):**
   - Confirm `dawr-prod` has zero registered debug tokens, monitor metrics show ≥ 95% verified pilot traffic, and `API-31` `min_supported_build_number` blocks pre-App-Check builds.
   - Verify on real GMS Android hardware: official signed release APK succeeds on `Command API` and `Cloud Firestore`; re-signed / debug APK fails with `app_check_failed` / `permission-denied`, while `API-31` Remote Config still loads cleanly.
2. **Manual AppSec / abuse & APK static inspection checklist (executed on `staging`):**
   - Cross-tenant IDOR & privilege-escalation replay attempts against `API-05`–`API-21` with swapped `orgId`/`queueId`/`ticketId`.
   - Deleted-account JWT replay test (`API-03` → immediate replay of `API-01`/`API-16`).
   - Decompile release APK with `jadx` / `apktool` confirming obfuscated Dart/Java symbols, zero hardcoded SMTP/API secrets, zero cleartext URLs, and `allowBackup="false"`.
   - Live Privacy Policy URL verification (`TR-16`, HTTPS, bilingual Arabic/English, includes 30-day encrypted backup retention disclosure).
3. **`Backup CLI` encrypted export & restore drill (`NFR-08`, `SC-09`):**
   - Timed full export → verify ciphertext tamper rejection → restore onto `dawr-staging` via ADC (no static SA JSON keys) within `NFR-08` 4-hour RTO, confirming restored docs pass `Access Rules` and `Command API` smoke tests.

## Incident response playbooks

All incidents follow [TRD.md](TRD.md) `TR-23` developer response windows (**≤ 4 hours** during **08:00–22:00 `Africa/Cairo`**, **≤ 24 hours** overnight) and `TR-21` **≤ 15-minute** rollback target:

| Scenario | Immediate Containment (< 15 min) | Recovery & Post-Incident Action |
|---|---|---|
| **Broken or overly permissive `Access Rules` / Callable deployed** | Revert immediately via `firebase deploy --only firestore:rules` or roll back Cloud Run revision to prior Artifact Registry image (`TR-21`); if active data corruption occurred, flip `API-31` `maintenance_enabled: true` (`SC-16`). | Audit Cloud Monitoring logs for unauthorized access, restore from latest encrypted `Backup CLI` snapshot if needed (`NFR-08`), add regression test to `G-01` Emulator suite before redeploying. |
| **Suspected `gmail-smtp-config` App Password leak or SMTP spam abuse** | Revoke the App Password immediately in the dedicated project Gmail Account settings; add a fresh App Password version to `Secret Manager` and destroy the compromised version (`SC-08`). | Inspect `API-07` logs for the abusive `orgId` (`DB-14` `{orgId}_inviteEmail`), suspend/delete abusive accounts in Firebase Auth if needed; note `TR-08` ensures manual invite codes keep working during rotation. |
| **Abuse spike / denial-of-wallet threatening `$1` / `$5` billing alerts (`TR-20`)** | Confirm `maxInstances` caps (`SC-12`) are holding; if App Check is in M1 monitor mode, accelerate enforcement or temporarily set `API-31` `maintenance_enabled: true` (`SC-16`) while tightening `DB-14` limits / disabling abusive `uid`s in Firebase Auth. | Review Cloud Monitoring top callers by `uid` and error code, verify GCP Billing dashboard stays within free tier, document threshold adjustments. |
| **Suspected Android `prod` `.jks` keystore compromise or critical client bug** | Publish patched APK signed with rotated keystore (if compromised, register new SHA-256 in Play Integrity App Check and remove compromised SHA-256 fingerprint immediately) and bump `API-31` `min_supported_build_number` (`SC-16`) to force-block affected builds. | Update GitHub Releases `SHA256SUMS.txt` and Firebase App Distribution; notify pilot Organizations to update immediately. |
| **Lost developer workstation holding local encrypted `Backup CLI` archive** | Revoke the developer's Google account sessions/ADC tokens (`gcloud auth revoke` / Google Account Security) and rotate the `Backup CLI` archive passphrase and `gmail-smtp-config` secret (`SC-08`, `SC-09`). | Rely on `scrypt` + AES-256-GCM encryption (`SC-09`) to protect any residual archive on disk; audit GCP Cloud Audit Logs for any unauthorized `Backup CLI` export activity. |

## Coverage

Every security-relevant `TR` and `NFR` from [TRD.md](TRD.md):

| TR / NFR | Threats Addressed | Controls | Verified By | State |
|---|---|---|---|---|
| `TR-01` | `TH-01`, `TH-02`, `TH-04` | `SC-01`, `SC-02`, `SC-04`, `SC-05` | `G-01` | Met |
| `TR-02` | `TH-05`, `TH-06` | `SC-05`, `SC-11`, `SC-15` | `G-01` | Met |
| `TR-03` | `TH-07` | `SC-05`, `SC-12` | `G-01` | Met |
| `TR-04` | `TH-03`, `TH-07` | `SC-07`, `SC-12` | `G-01` | Met |
| `TR-05` | `TH-03` | `SC-07`, `SC-12` | `G-01` | Met |
| `TR-08` | `TH-08`, `TH-10` | `SC-01`, `SC-08`, `SC-11` | `G-01` | Met |
| `TR-10` | `TH-02` | `SC-05`, `SC-06` | `G-02` | Met |
| `TR-11` | `TH-12` | `SC-10` | `G-01`, `G-02` | Met |
| `TR-12` | `TH-04`, `TH-12` | `SC-03`, `SC-06`, `SC-09`, `SC-10` | `G-01`, `G-02` | Met |
| `TR-14` | `TH-02`, `TH-12` | `SC-05`, `SC-06`, `SC-10` | `G-01`, `G-02` | Met |
| `TR-15` | `TH-05`, `TH-06`, `TH-08`, `TH-09` | `SC-11`, `SC-12` | `G-01` | Met |
| `TR-16` | `TH-01`, `TH-05`, `TH-06`, `TH-09`, `TH-11` | `SC-09`, `SC-13`, `SC-14`, `SC-15` | `G-01`, `G-02` | Met |
| `TR-20` | `TH-03`, `TH-09`, `TH-10` | `SC-07`, `SC-08`, `SC-09`, `SC-12`, `SC-16` | `G-01`, `G-02` | Met |
| `TR-21` | `TH-10` | `SC-09`, `SC-16` | `G-01`, `G-02` | Met |
| `TR-22` | `TH-09`, `TH-11` | `SC-13`, `SC-16` | `G-01` | Met |
| `TR-23` | `TH-08`, `TH-12` | `SC-08`, `SC-10`, `SC-16` | `G-01` | Met |
| `NFR-08` | `TH-10` | `SC-09`, `SC-16` | `G-02` | Met |

Non-security `TR`s governed in other specification documents:

| TR | Governed in |
|---|---|
| `TR-06`, `TR-07`, `TR-17`, `TR-18`, `TR-19` | [ARCHITECTURE.md](ARCHITECTURE.md) (live sync/offline UX, Adaptive ETA math, Android compatibility, RTL localization, accessibility) |
| `TR-09` | [ARCHITECTURE.md](ARCHITECTURE.md), [API.md](API.md) (FCM push dispatch and in-app stream-diff alerts; token isolation covered here under `TR-14`) |
| `TR-13` | [DATABASE.md](DATABASE.md) (greenfield v1 launch with zero legacy migration) |

## Accepted residual risks and open questions

### Accepted residual risks

1. **Zero-PII `DB-09` projection visibility after QR rotation:** Any authenticated user who retained a 120-bit `queueId` from a prior visit may still `get` `publicQueueProjections/{queueId}` (status, Adaptive ETA, opaque waiting Ticket IDs — zero Customer PII) after `API-13` rotates the QR code, though they cannot join without the new `fallbackCode`. Accepted to preserve `AD-04` 1-read listener fan-out within `TR-20` quotas.
2. **Unverified Email + Password Customers:** Email + Password Customers may join queues without email verification to protect `NFR-03` door conversion (`SC-01`). Mitigated by `TR-15` rate limits (`SC-11`), `R-08` active-ticket/cooldown caps, Admin QR rotation, and M2 Play Integrity App Check (`SC-13`).
3. **No rejoin cooldown after `Missed` tickets:** The 5-minute rejoin cooldown (`DB-11`) applies solely to self-cancellation (`API-17`) per `R-08`/`R-10`, not `Missed` transitions (`EV-01`/`skip`). Mitigated by Grace Timer duration, `5/60s` `API-16` rate limit, and Admin QR rotation (`API-13`).
4. **Bounded offline encrypted backup window:** Off-cloud `Backup CLI` archives may retain a deleted user's PII for up to **30 days / 3 releases** (`SC-09`) before purging, despite 24-hour live erasure (`R-02`). Mitigated by `scrypt` + AES-256-GCM encryption, strict two-developer access, and explicit disclosure in `Privacy Site` Privacy Policy (`TR-16`).
5. **Non-GMS Android exclusion in Milestone 2:** Devices without Google Play Services fail Play Integrity attestation once `SC-13` enforces App Check in M2 (`AD-14`). Mitigated via Staff one-tap Walk-in Tickets (`R-11`).

### Open questions

None — all v1 security decisions are settled; nothing blocks `G-01` or `G-02`.

## Related documents

- [PRD.md](PRD.md)
- [TRD.md](TRD.md)
- [ARCHITECTURE.md](ARCHITECTURE.md)
- [API.md](API.md)
- [DATABASE.md](DATABASE.md)
- [GIT_WORKFLOW.md](GIT_WORKFLOW.md)

*(No `DOCKER.md` is planned: DAWR runs on serverless Firebase services and the local Firebase Emulator Suite.)*

## Change log

| Version | Date | Change |
|---|---|---|
| 1.0 | 2026-12-17 | Initial full security specification created from PRD.md, TRD.md v1.0, ARCHITECTURE.md v1.0, API.md v1.2, and DATABASE.md v1.1 following two-round security interview |
| 1.1 | 2026-12-19 | Aligned `DB-15`, `SC-11`, `SC-12`, and `Gate G-01` test requirements with `API.md` v1.3 (GitHub `#36` under `SPEC-2.1`) `API-07` caller-isolated replay and quota-reservation semantics |
