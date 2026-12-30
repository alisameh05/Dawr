# Database: DAWR (دور)

**Status:** Approved · **Version:** 1.2 · **Date:** 2026-12-19 · **Owner:** Engineering Lead (Ali) · **Source:** [PRD.md](PRD.md), [TRD.md](TRD.md) version 1.0, [ARCHITECTURE.md](ARCHITECTURE.md) version 1.1, [API.md](API.md) version 1.3

## Database summary

DAWR stores all operational, team, ticket, analytics, review, and control state in a single `Cloud Firestore` database in `europe-west3`, using a flat top-level collection layout so cross-organization Customer queries, scheduled sweeps, and local `Backup CLI` exports require zero collection-group indexes. `Firebase Auth` is the sole store for user email addresses, sign-in credentials, and immutable account-role Custom Claims (`AD-05`), while `Mobile App` caches the user's chosen language locally in `Shared Preferences` (`TR-18`). All direct client writes to `Cloud Firestore` are denied by `Access Rules`; every state mutation executes in server-side atomic transactions or bounded idempotent batches (`AD-01`, `TR-03`).

| Store | Version | Holds | Chosen in |
|---|---|---|---|
| `Cloud Firestore` (`europe-west3`) | Managed (Native mode) | User profiles, private FCM tokens, Organizations, Staff memberships & invites, Queues, QR/invite lookup codes, Public Queue Projections, Tickets, Rejoin Cooldowns, Daily Queue Stats, Reviews, Rate Limits, Idempotency Keys | `AD-01` |
| `Firebase Auth` | Managed | User `uid`, email address, password hash / Google OAuth provider ID, immutable `role` Custom Claim | `AD-05`, `EXT-01` |
| `Shared Preferences` (on-device Android) | `shared_preferences` 2.x | Cached app language (`"ar"` or `"en"`) for instant RTL/LTR startup | `AD-11`, `TR-18` |

## Conventions

| Subject | Rule |
|---|---|
| **Naming** | Flat top-level `camelCase` plural collection names (e.g., `publicQueueProjections`, `dailyQueueStats`) and `camelCase` field names matching [API.md](API.md) verbatim. **Reason:** Eliminates client/server field translation, avoids collection-group indexes on `tickets`/`staffInvites`, and keeps `Backup CLI` exports flat (`AD-10`). *Rejected:* Deeply nested subcollections under `organizations/{orgId}` (forces collection-group indexes and breaks direct `ticketId` lookup in `API-17`/`API-18`). |
| **Document IDs (primary keys)** | Auth `uid` for `users`/`userPrivate`; Firestore 20-char alphanumeric auto-IDs for `organizations`, `queues`, `tickets`, `staffInvites`, `reviews`; deterministic keys for 1:1, lookup, and composite docs (`{queueId}`, `{orgId}_{uid}`, `{fallbackCode}`, `{inviteCode}`, `{uid}_{queueId}`, `{queueId}_{dateCairo}`, `{scopeId}_{action}`, `{uid}_{requestId}`). **Reason:** Firestore enforces native uniqueness only on document IDs; deterministic keys give atomic uniqueness and O(1) transactional reads without extra indexes. *Rejected:* Query-based uniqueness checks (vulnerable to race conditions under concurrent writes). |
| **Types** | Native Firestore types: `string`, `integer` (64-bit signed integer), `double` (IEEE 754 float for `effectiveAvgServiceMinutes`), `boolean`, `timestamp`, `array`, `map`, `null`. |
| **Dates & time zones** | All instants stored as UTC Firestore `timestamp` written by the server (`Timestamp.now()`). Analytics day keys use `"YYYY-MM-DD"` strings (`dateCairo`) and `"00"`–`"23"` hour map keys (`hourlyCounts`) in `Africa/Cairo` (`AD-06`). JSON examples below display `timestamp` values as ISO 8601 UTC strings for readability. |
| **Money** | None — DAWR is a free, non-profit application with no billing or monetary fields (`PRD Non-goals`). |
| **Fixed value lists** | Lowercase `snake_case` `string` values matching [API.md](API.md), validated in `Command API` before every write (Firestore has no native enum constraint). |
| **Null values** | Nullable fields are always written explicitly as `null` rather than omitted, matching [API.md](API.md) Conventions. |
| **Created & updated times** | Mutable collections store server-written `createdAt` and `updatedAt` UTC `timestamp`s; strictly immutable collections (`inviteCodes`, `queueCodes`, `reviews`) store `createdAt` only. `idempotencyKeys` (`DB-15`) stores `createdAt` at commit and `updatedAt: null` for single-phase commands, allowing at most one server-side post-commit delivery-status update (`updatedAt`, `emailDeliveryStatus`, `responseSnapshot.emailSent`) for `API-07` (`createStaffInvite`) without extending `expiresAt`. Batch writes use explicit `Timestamp.now()` rather than `serverTimestamp()` transforms so each document consumes 1 write toward Firestore's 500-write batch limit. |
| **Deletion** | Soft-delete/archive for `organizations` (`deletedAt`) and `queues` (`archived: true`) so historical Tickets retain denormalized venue names (`API-06`) and Analytics retain archived Queues (`R-05`). Hard-delete for personal account data (`users`, `userPrivate`, `Firebase Auth`), active lookup codes (`queueCodes`, `inviteCodes`), `staffMembers`, ephemeral controls, and retention-expired records (`EV-02`). |
| **Tenant & user isolation** | Multi-tenant shared collections enforce strict isolation via `Access Rules` (`AD-01`, `AD-05`, `TR-14`): Customers read only their own `users/{uid}` and `tickets` (`customerUid == auth.uid`) plus zero-PII `publicQueueProjections`; Staff read only their Organization, assigned Queues (via denormalized `assignedStaffUids`), current session Tickets, and Today's `dailyQueueStats` (`request.time < staffReadableUntil`); Admins read their own `orgId` data only; private/control collections (`userPrivate`, `queueCodes`, `inviteCodes`, `rejoinCooldowns`, `rateLimits`, `idempotencyKeys`) deny all client reads. |

## Diagram

Split into two diagrams because the schema contains 16 collections/stores (> 15):

### Identity, Organizations & Team (`DB-01`–`DB-06`, `DB-16`)

```mermaid
erDiagram
    firebase_auth_users {
        string uid PK
        string email
        string role_claim
    }
    users {
        string uid PK,FK
        string role
        string orgId FK
    }
    userPrivate {
        string uid PK,FK
        string fcmToken
    }
    organizations {
        string orgId PK
        string adminUid FK
    }
    staffMembers {
        string id PK
        string orgId FK
        string uid FK
    }
    staffInvites {
        string inviteId PK
        string orgId FK
        string inviteCode
        string redeemedByUid FK
    }
    inviteCodes {
        string inviteCode PK
        string inviteId FK
        string orgId FK
    }

    firebase_auth_users ||--|| users : "1:1 profile"
    firebase_auth_users ||--|| userPrivate : "1:1 push token"
    firebase_auth_users ||--o| organizations : "admin owns"
    organizations ||--o{ staffMembers : "employs"
    users ||--o| staffMembers : "membership"
    organizations ||--o{ staffInvites : "issues"
    staffInvites ||--o| inviteCodes : "active lookup"
    users ||--o{ staffInvites : "redeems"
```

### Queues, Live Operations, Analytics & Controls (`DB-07`–`DB-15`)

```mermaid
erDiagram
    users {
        string uid PK
    }
    organizations {
        string orgId PK
    }
    queues {
        string queueId PK
        string orgId FK
        string fallbackCode
        string activeTicketId FK
    }
    queueCodes {
        string fallbackCode PK
        string queueId FK
        string orgId FK
    }
    publicQueueProjections {
        string queueId PK,FK
        string orgId FK
    }
    tickets {
        string ticketId PK
        string orgId FK
        string queueId FK
        string customerUid FK
    }
    rejoinCooldowns {
        string id PK
        string uid FK
        string queueId FK
    }
    dailyQueueStats {
        string id PK
        string orgId FK
        string queueId FK
        string dateCairo
    }
    reviews {
        string reviewId PK
        string orgId FK
        string queueId FK
        string ticketId FK
    }
    rateLimits {
        string id PK
        string scopeId
        string action
    }
    idempotencyKeys {
        string id PK
        string uid FK
        string requestId
    }

    organizations ||--o{ queues : "owns"
    queues ||--o| queueCodes : "active code"
    queues ||--|| publicQueueProjections : "1:1 projection"
    queues ||--o{ tickets : "issues"
    organizations ||--o{ tickets : "scoped to"
    users ||--o{ tickets : "holds"
    users ||--o{ rejoinCooldowns : "cooldown"
    queues ||--o{ rejoinCooldowns : "per queue"
    queues ||--o{ dailyQueueStats : "aggregates"
    organizations ||--o{ dailyQueueStats : "scoped to"
    tickets ||--o| reviews : "at most one"
    queues ||--o{ reviews : "reviewed for"
    organizations ||--o{ reviews : "scoped to"
    users ||--o{ rateLimits : "throttled by"
    organizations ||--o{ rateLimits : "email cap"
    users ||--o{ idempotencyKeys : "deduplicates"
```

## Collections

### Cloud Firestore (`europe-west3`)

| ID | Collection | Purpose | Component | Expected size | Personal data | Serves |
|---|---|---|---|---|---|---|
| `DB-01` | `users` | Account profile, language, org mirror, and concurrent-join lock | `Command API` | ~1,000–5,000 docs (`NFR-01`) | Yes (`displayName`) | TR-01, TR-03, TR-06, TR-12, TR-18 |
| `DB-02` | `userPrivate` | Server-only Android FCM push registration token | `Command API` | 1:1 with `users` (~1,000–5,000 docs) | Yes (`fcmToken`) | TR-09, TR-12, TR-14 |
| `DB-03` | `organizations` | Organization bilingual profile, fair-use caps, prefix registry, soft-delete state | `Command API` | ≤ 50 docs (≤ 10 active per `NFR-01`) | No | TR-01, TR-06, TR-12, TR-18 |
| `DB-04` | `staffMembers` | Live Org-Staff membership and assigned Queue IDs for instant revocation | `Command API` | ≤ 100 docs (≤ 10/org per `R-04`) | Yes (`displayName`) | TR-01, TR-06, TR-12, TR-14 |
| `DB-05` | `staffInvites` | Single-use expiring Staff invites and optional target email | `Command API`, `Maintenance Scheduler` | ≤ 200 active/recent docs (30d purge) | Yes (optional `email`) | TR-01, TR-08, TR-11 |
| `DB-06` | `inviteCodes` | Atomic global uniqueness lock and O(1) lookup for 8-char Staff invite codes | `Command API`, `Maintenance Scheduler` | ≤ 100 active docs | No | TR-01, TR-08, TR-15 |
| `DB-07` | `queues` | Queue rules, `assignedStaffUids`, rolling 20-ticket ETA window, active slot & session counter | `Command API`, `Timer Worker`, `Maintenance Scheduler` | ≤ 100 docs (≤ 5 active/org per `R-04`) | No | TR-01, TR-02, TR-03, TR-04, TR-05, TR-06, TR-07, TR-10, TR-18 |
| `DB-08` | `queueCodes` | Atomic global uniqueness lock, O(1) lookup, and instant revocation for 6-char `fallbackCode` | `Command API` | ≤ 50 active docs (1:1 with active queues) | No | TR-02, TR-15 |
| `DB-09` | `publicQueueProjections` | Zero-PII live Queue status, ordered waiting Ticket IDs, and Adaptive ETA average (`AD-04`) | `Command API`, `Timer Worker`, `Maintenance Scheduler` | ≤ 50 docs (1:1 with active queues) | No | TR-03, TR-04, TR-05, TR-06, TR-07, TR-14, TR-18 |
| `DB-10` | `tickets` | Active and historical app & Walk-in Tickets, timestamps, call nonce, and alert dedup flag | `Command API`, `Timer Worker`, `Maintenance Scheduler` | ~5,000 docs/yr (`NFR-01`, 12-mo retention) | Yes (`customerUid`, `displayLabel`) | TR-03, TR-04, TR-05, TR-06, TR-07, TR-09, TR-10, TR-11, TR-12, TR-14 |
| `DB-11` | `rejoinCooldowns` | Per-Customer, per-Queue 5-minute self-cancel rejoin cooldown (`R-08`, `R-10`) | `Command API`, `Maintenance Scheduler` | ≤ 200 ephemeral docs (purged daily) | Yes (`uid`) | TR-03 |
| `DB-12` | `dailyQueueStats` | Pre-aggregated `Africa/Cairo` daily KPIs and hourly counts (`AD-06`) | `Command API`, `Maintenance Scheduler` | ≤ 18,250 docs/yr (≤ 50 queues × 365d) | No | TR-04, TR-05, TR-10, TR-11 |
| `DB-13` | `reviews` | Private immutable post-service ratings and comments (zero Customer identity fields) | `Command API`, `Maintenance Scheduler` | ~1,000–3,000 docs/yr | Yes (optional free-text `comment`) | TR-10, TR-12, TR-14 |
| `DB-14` | `rateLimits` | Fixed-window counters for `lookupQueue`, `joinQueue`, `redeemStaffInvite` (per-`uid`) and `inviteEmail` (per-`orgId`) | `Command API`, `Maintenance Scheduler` | ≤ 300 active docs (24h purge) | Yes (`uid` on user keys) | TR-15 |
| `DB-15` | `idempotencyKeys` | Cached Callable response snapshots keyed by `{uid}_{requestId}` (`API.md` Reliability) | `Command API`, `Maintenance Scheduler` | ≤ 500 ephemeral docs (24h purge) | Yes (`uid`) | TR-03 |

### Firebase Auth

| ID | Store / Collection | Purpose | Component | Expected size | Personal data | Serves |
|---|---|---|---|---|---|---|
| `DB-16` | `Firebase Auth users` *(managed by Firebase Auth)* | Sole store for user email, password hash / Google OAuth identity, and immutable `role` Custom Claim | `Command API` | ~1,000–5,000 accounts (`NFR-01`) | Yes (`email`, auth provider ID) | TR-01, TR-12, TR-14 |

## Collection details

### Command API (Identity, Organizations & Team)

---

#### DB-01: users

One document per registered user at `users/{uid}`. Matches `API.md` `UserAccount` plus an internal concurrency lock field (`lastJoinAt`, ignored by clients per `API.md` Versioning).

| Field | Type | Null | Default | Limits and meaning |
|---|---|---|---|---|
| `uid` | string | no | | Document ID; matches `DB-16` `Firebase Auth users.uid` |
| `role` | string | no | | `role in ('customer', 'service_provider')`; immutable once set (`R-01`, `DR-01`) |
| `displayName` | string | no | | Personal: user's chosen display name. `char_length(trim(displayName)) between 2 and 50` (`R-01`) |
| `language` | string | no | | `language in ('ar', 'en')` (`R-22`, `TR-18`) |
| `orgId` | string | yes | `null` | Owning or joined Organization ID for `service_provider`; always `null` for `customer` (`DR-02`) |
| `memberRole` | string | yes | `null` | `memberRole in ('admin', 'staff')` when `orgId != null`, else `null` (`DR-02`) |
| `assignedQueueIds` | array<string> | no | `[]` | Mirror of `DB-04` `assignedQueueIds` for `staff`; `[]` otherwise (`<= 5` items per `R-04`) |
| `hasFcmToken` | boolean | no | `false` | `true` iff `DB-02` `userPrivate/{uid}.fcmToken != null` (`API-22`) |
| `lastJoinAt` | timestamp | yes | `null` | Internal lock field touched by `API-16` to serialize concurrent `joinQueue` transactions (`DR-09`) |
| `createdAt` | timestamp | no | | Server UTC time at `API-01` registration |
| `updatedAt` | timestamp | no | | Server UTC time of latest profile/membership update |

- **Document ID:** `{uid}` (Firebase Auth UID).
- **Relations:** `uid` → `DB-16` `Firebase Auth users.uid` (hard-deleted together in `API-03`). `orgId` → `DB-03` `organizations.orgId` (cleared to `null` with `memberRole = null`, `assignedQueueIds = []` on `API-06` or `API-10` removal).
- **Uniqueness:** Document ID `{uid}`, for `DR-01`.
- **Indexes:** Primary key only (serves `QR-01`).
- **Access Rules:** `allow get` iff `request.auth.uid == uid`; all list queries and client writes denied.

```json
{
  "uid": "usr_01a2b3c4d5e6f7g8h9i0",
  "role": "customer",
  "displayName": "Nour Hassan",
  "language": "ar",
  "orgId": null,
  "memberRole": null,
  "assignedQueueIds": [],
  "hasFcmToken": true,
  "lastJoinAt": "2026-12-17T09:35:00Z",
  "createdAt": "2026-12-17T08:00:00Z",
  "updatedAt": "2026-12-17T09:35:00Z"
}
```

---

#### DB-02: userPrivate

One server-only document per user at `userPrivate/{uid}` isolating raw push tokens from `API-22` client snapshots (`TR-14`).

| Field | Type | Null | Default | Limits and meaning |
|---|---|---|---|---|
| `uid` | string | no | | Document ID; matches `DB-01` `users.uid` |
| `fcmToken` | string | yes | `null` | Personal: Android FCM registration token. `fcmToken == null || char_length(fcmToken) between 1 and 4096` (`API-01`, `API-02`) |
| `updatedAt` | timestamp | no | | Server UTC time of latest token write or clear |

- **Document ID:** `{uid}`.
- **Relations:** `uid` → `DB-01` `users.uid` (hard-deleted together in `API-03`).
- **Uniqueness:** Document ID `{uid}`.
- **Indexes:** Primary key only (serves `QR-02`).
- **Access Rules:** Deny all client reads and writes (`DR-20`).

```json
{
  "uid": "usr_01a2b3c4d5e6f7g8h9i0",
  "fcmToken": "fcm_tok_example_9a8b7c",
  "updatedAt": "2026-12-17T08:00:00Z"
}
```

---

#### DB-03: organizations

One document per Organization at `organizations/{orgId}`. Soft-deleted via `deletedAt` in `API-06`.

| Field | Type | Null | Default | Limits and meaning |
|---|---|---|---|---|
| `orgId` | string | no | | Document ID (20-char Firestore auto-ID) |
| `nameAr` | string | yes | `null` | `nameAr == null || char_length(trim(nameAr)) between 2 and 80`; at least one of `nameAr` or `nameEn` non-null (`R-03`, `DR-03`) |
| `nameEn` | string | yes | `null` | `nameEn == null || char_length(trim(nameEn)) between 2 and 80`; at least one of `nameAr` or `nameEn` non-null (`R-03`, `DR-03`) |
| `category` | string | no | | `category in ('university_office', 'clinic', 'barbershop', 'service_center', 'other')` (`R-03`) |
| `adminUid` | string | no | | Owning Admin `uid`; immutable in v1 (`TR-12`) |
| `activeQueueCount` | integer | no | `0` | `activeQueueCount between 0 and 5` (`R-04`, `DR-04`) |
| `staffCount` | integer | no | `0` | `staffCount between 0 and 10` (`R-04`, `DR-05`, excludes Admin) |
| `activePrefixes` | map<string, string> | no | `{}` | Internal map `{ "<PREFIX>": "<queueId>" }` for non-archived Queues (`<= 5` keys); enforces unique prefix per active Queue (`R-05`, `DR-06`) |
| `deletedAt` | timestamp | yes | `null` | `null` while active; server UTC time when soft-deleted by `API-06` (`TR-12`) |
| `purgeChildrenAt` | timestamp | yes | `null` | Set to `deletedAt + 30 days` on `API-06`; cleared to `null` by `EV-02` once deleted Org's `reviews`, `dailyQueueStats`, and archived `queues` are purged |
| `createdAt` | timestamp | no | | Server UTC time at `API-04` |
| `updatedAt` | timestamp | no | | Server UTC time of latest update |

- **Document ID:** `{orgId}` (20-char auto-ID).
- **Relations:** `adminUid` → `DB-16` `Firebase Auth users.uid` (on Admin account deletion: blocked until `API-06` soft-deletes Org per `DR-19`).
- **Uniqueness:** Document ID `{orgId}`; `activePrefixes` map keys enforce per-Org unique active Queue prefixes (`DR-06`).
- **Indexes:** Primary key (serves `QR-03`); automatic single-field index on `purgeChildrenAt` (serves `QR-04`).
- **Access Rules:** `allow get` iff `deletedAt == null` and caller is Admin (`adminUid == auth.uid`) or has `DB-04` `staffMembers/{orgId}_{auth.uid}`; all list queries and client writes denied.

```json
{
  "orgId": "org_11223344556677889900",
  "nameAr": "شؤون الطلاب - كلية الهندسة",
  "nameEn": "Engineering Student Affairs Office",
  "category": "university_office",
  "adminUid": "usr_admin_0011223344",
  "activeQueueCount": 1,
  "staffCount": 1,
  "activePrefixes": {
    "A": "que_aa11bb22cc33dd44ee55"
  },
  "deletedAt": null,
  "purgeChildrenAt": null,
  "createdAt": "2026-12-17T08:10:00Z",
  "updatedAt": "2026-12-17T08:25:00Z"
}
```

---

#### DB-04: staffMembers

One document per active Staff member in an Organization at `staffMembers/{orgId}_{uid}`. Hard-deleted immediately on removal (`API-10`), Org deletion (`API-06`), or Staff account deletion (`API-03`) for instant revocation (`AD-05`).

| Field | Type | Null | Default | Limits and meaning |
|---|---|---|---|---|
| `orgId` | string | no | | Owning Organization ID |
| `uid` | string | no | | Staff user's Firebase Auth `uid` |
| `displayName` | string | no | | Personal: mirrored from `DB-01` `users.displayName` on `API-09` and `API-02`. `char_length(trim(displayName)) between 2 and 50` |
| `memberRole` | string | no | `"staff"` | Always `"staff"` (`API.md` `StaffMember`; Admin is tracked on `DB-03.adminUid`) |
| `assignedQueueIds` | array<string> | no | `[]` | Non-archived `queueId`s in `orgId` this Staff member may operate (`<= 5` items per `R-04`, `DR-07`) |
| `joinedAt` | timestamp | no | | Server UTC time when `API-09` redeemed the invite |
| `updatedAt` | timestamp | no | | Server UTC time of latest queue reassignment or displayName sync |

- **Document ID:** `{orgId}_{uid}` (deterministic composite key).
- **Relations:** `orgId` → `DB-03` `organizations.orgId` (hard-deleted in `API-06`). `uid` → `DB-01` `users.uid` (hard-deleted in `API-03` / `API-10`). Each element of `assignedQueueIds` → `DB-07` `queues.queueId` (removed from array when a Queue is archived in `API-14`).
- **Uniqueness:** Document ID `{orgId}_{uid}`, enforcing at most one Staff membership per user per Organization.
- **Indexes:**
  - Primary key (serves `QR-05`).
  - Composite `(orgId ASC, joinedAt DESC)`, for `QR-06` (`API-26` team list & `API-06`).
- **Access Rules:** `allow get, list` iff caller is Admin of `orgId` (`DB-03.adminUid == auth.uid`) or `allow get` iff `uid == auth.uid`; all client writes denied.

```json
{
  "orgId": "org_11223344556677889900",
  "uid": "usr_staff_5566778899",
  "displayName": "Tarek Mansour",
  "memberRole": "staff",
  "assignedQueueIds": ["que_aa11bb22cc33dd44ee55"],
  "joinedAt": "2026-12-17T08:25:00Z",
  "updatedAt": "2026-12-17T08:25:00Z"
}
```

---

#### DB-05: staffInvites

One document per Staff invitation at `staffInvites/{inviteId}` (`R-04`, `TR-08`).

| Field | Type | Null | Default | Limits and meaning |
|---|---|---|---|---|
| `inviteId` | string | no | | Document ID (20-char Firestore auto-ID) |
| `orgId` | string | no | | Owning Organization ID |
| `inviteCode` | string | no | | 8-char uppercase unambiguous alphanumeric code (`^[A-HJ-NP-Z2-9]{8}$`, `API.md` Conventions) |
| `email` | string | yes | `null` | Personal: optional invite recipient email for `EXT-03`. `email == null || char_length(email) <= 254` (`API-07`) |
| `assignedQueueIds` | array<string> | no | | `size(assignedQueueIds) between 1 and 5`; non-archived `queueId`s in `orgId` at creation (`API-07`) |
| `status` | string | no | `"pending"` | `status in ('pending', 'redeemed', 'revoked', 'expired')` (`API.md` `StaffInvite`) |
| `expiresAt` | timestamp | no | | `createdAt + 7 days` (`R-04`) |
| `redeemedByUid` | string | yes | `null` | Internal: redeeming Staff `uid` set on `API-09`, else `null` |
| `purgeAt` | timestamp | no | | `expiresAt + 30 days` on creation; updated to `now + 30 days` on `API-08` revoke or `API-09` redeem (`TR-11`, `EV-02`) |
| `createdAt` | timestamp | no | | Server UTC time at `API-07` |
| `updatedAt` | timestamp | no | | Server UTC time of latest status change |

- **Document ID:** `{inviteId}` (20-char auto-ID).
- **Relations:** `orgId` → `DB-03` `organizations.orgId` (all pending invites marked `revoked` with `purgeAt = now + 30 days` on `API-06`). `redeemedByUid` → `DB-01` `users.uid` (no cascade needed; purged within 30 days).
- **Uniqueness:** Active `inviteCode` uniqueness enforced via `DB-06` `inviteCodes/{inviteCode}` (`DR-07`).
- **Indexes:**
  - Primary key (serves `QR-07`).
  - Composite `(orgId ASC, status ASC, createdAt DESC)`, for `QR-08` (`API-26`, `API-07`, `API-06`).
  - Composite `(status ASC, expiresAt ASC)`, for `QR-09` (`EV-02` midnight expiry flip).
  - Automatic single-field index on `purgeAt`, for `QR-10` (`EV-02` 30-day purge).
- **Access Rules:** `allow get, list` iff caller is Admin of `orgId` (`DB-03.adminUid == auth.uid`); all client writes denied.

```json
{
  "inviteId": "inv_77889900aabbccddeeff",
  "orgId": "org_11223344556677889900",
  "inviteCode": "W4K9R2NP",
  "email": "clerk.example@gmail.com",
  "assignedQueueIds": ["que_aa11bb22cc33dd44ee55"],
  "status": "pending",
  "expiresAt": "2026-12-24T08:20:00Z",
  "redeemedByUid": null,
  "purgeAt": "2027-01-23T08:20:00Z",
  "createdAt": "2026-12-17T08:20:00Z",
  "updatedAt": "2026-12-17T08:20:00Z"
}
```

---

#### DB-06: inviteCodes

One lookup and uniqueness-reservation document per active pending invite code at `inviteCodes/{inviteCode}`. Hard-deleted atomically when the invite is redeemed (`API-09`), revoked (`API-08`, `API-06`), or expired (`EV-02`).

| Field | Type | Null | Default | Limits and meaning |
|---|---|---|---|---|
| `inviteCode` | string | no | | Document ID (`^[A-HJ-NP-Z2-9]{8}$`) |
| `inviteId` | string | no | | Target `DB-05` `staffInvites.inviteId` |
| `orgId` | string | no | | Owning Organization ID |
| `createdAt` | timestamp | no | | Server UTC time at `API-07` |

- **Document ID:** `{inviteCode}`.
- **Relations:** `inviteId` → `DB-05` `staffInvites.inviteId` (hard-deleted on redeem, revoke, expiry, or Org delete). `orgId` → `DB-03` `organizations.orgId`.
- **Uniqueness:** Document ID `{inviteCode}` guarantees global uniqueness across active invites (`DR-07`).
- **Indexes:** Primary key only (serves `QR-11`).
- **Access Rules:** Deny all client reads and writes (`DR-20`).

```json
{
  "inviteCode": "W4K9R2NP",
  "inviteId": "inv_77889900aabbccddeeff",
  "orgId": "org_11223344556677889900",
  "createdAt": "2026-12-17T08:20:00Z"
}
```

---

### Command API, Timer Worker & Maintenance Scheduler (Queues & Live Operations)

---

#### DB-07: queues

One document per Queue at `queues/{queueId}`. Holds `API.md` `QueueConfig` fields plus server-managed operational state (`assignedStaffUids`, rolling ETA window, sequence counters, and active slot pointer).

| Field | Type | Null | Default | Limits and meaning |
|---|---|---|---|---|
| `queueId` | string | no | | Document ID (20-char Firestore auto-ID) |
| `orgId` | string | no | | Owning Organization ID |
| `nameAr` | string | yes | `null` | `nameAr == null || char_length(trim(nameAr)) between 2 and 60`; at least one of `nameAr` or `nameEn` non-null (`R-05`, `DR-03`) |
| `nameEn` | string | yes | `null` | `nameEn == null || char_length(trim(nameEn)) between 2 and 60`; at least one of `nameAr` or `nameEn` non-null (`R-05`, `DR-03`) |
| `prefix` | string | no | `"A"` | `prefix matches '^[A-Z]{1,3}$'`; editable only when `status == 'closed'`; unique per active Org Queue (`R-05`, `DR-06`) |
| `fallbackCode` | string | no | | Active 6-char code `^[A-HJKMNP-Z2-9]{6}$` (`R-06`, `DR-08`); last code retained when `archived == true` after `DB-08` deletion |
| `qrUrl` | string | no | | Hosting URL `https://<host>/q/<fallbackCode>` (`API.md` Conventions) |
| `status` | string | no | `"closed"` | `status in ('open', 'paused', 'draining', 'closed')` (`R-14`, `DR-13`) |
| `archived` | boolean | no | `false` | `true` only from `status == 'closed'` with zero active Tickets (`R-05`, `DR-13`) |
| `defaultServiceMinutes` | integer | no | `5` | `defaultServiceMinutes between 1 and 120` (`R-05`) |
| `alertThreshold` | integer | no | `2` | `alertThreshold between 1 and 10` (`R-05`) |
| `graceTimerMinutes` | integer | no | `3` | `graceTimerMinutes between 1 and 10` (`R-05`) |
| `capacityCap` | integer | yes | `null` | `capacityCap == null || capacityCap between 10 and 500` (`R-05`) |
| `effectiveAvgServiceMinutes` | double | no | `5.0` | `> 0`; equals `defaultServiceMinutes` while `size(rollingValidServiceSeconds) < 3`, else mean(window) / 60 (`R-16`, `DR-15`) |
| `currentSessionId` | string | yes | `null` | Current session ID (e.g., `ses_20261217_01`), or `null` before first `open` |
| `assignedStaffUids` | array<string> | no | `[]` | Denormalized Staff UIDs assigned to this Queue (`<= 10` items per `R-04`), maintained atomically by `API-09`, `API-10`, `API-06` for zero-`get()` `Access Rules` (`API-25`) |
| `rollingValidServiceSeconds` | array<integer> | no | `[]` | Rolling window of up to 20 most recent valid `Completed` service durations in seconds (`15 <= x <= 7200`, `R-16`, `DR-15`) |
| `lastSequenceNumber` | integer | no | `0` | `>= 0`; monotonic counter within `currentSessionId`, reset to `0` on `open` (`API-20`) and midnight reset (`EV-02`) |
| `countedSessionTickets` | integer | no | `0` | `>= 0`; count of non-canceled Tickets issued in `currentSessionId` (checked against `capacityCap` per `DR-10`) |
| `activeTicketId` | string | yes | `null` | The single Ticket currently `called` or `serving`, or `null` (`R-12`, `DR-11`) |
| `activeTicketNumber` | string | yes | `null` | Formatted `ticketNumber` of `activeTicketId`, or `null` |
| `activeTicketStatus` | string | yes | `null` | `'called'` or `'serving'` when `activeTicketId != null`, else `null` (`DR-11`) |
| `createdAt` | timestamp | no | | Server UTC time at `API-11` |
| `updatedAt` | timestamp | no | | Server UTC time of latest config or session update |

- **Document ID:** `{queueId}` (20-char auto-ID).
- **Relations:** `orgId` → `DB-03` `organizations.orgId` (all active Queues archived on `API-06`; purged by `EV-02` 30 days after `organizations.deletedAt`). `activeTicketId` → `DB-10` `tickets.ticketId` (cleared when Ticket completes, skips, cancels, or auto-closes).
- **Uniqueness:** Document ID `{queueId}`; `prefix` unique per active Org Queue via `DB-03.activePrefixes` (`DR-06`); `fallbackCode` globally unique via `DB-08` (`DR-08`).
- **Indexes:**
  - Primary key (serves `QR-12`).
  - Composite `(orgId ASC, archived ASC, createdAt ASC)`, for `QR-13` (`API-25` Admin active, `API-05`, `API-06`).
  - Composite `(orgId ASC, createdAt ASC)`, for `QR-14` (`API-25` Admin `includeArchived == true`).
  - Composite `(orgId ASC, archived ASC, assignedStaffUids CONTAINS, createdAt ASC)`, for `QR-15` (`API-25` Staff).
  - Automatic single-field indexes on `status` (serves `QR-16`, `EV-02` midnight reset) and `orgId` (serves `QR-17`, `EV-02` deleted-Org cleanup).
- **Access Rules:** `allow get, list` iff Admin of `orgId` OR (`archived == false` and `request.auth.uid in resource.data.assignedStaffUids`); all client writes denied.

```json
{
  "queueId": "que_aa11bb22cc33dd44ee55",
  "orgId": "org_11223344556677889900",
  "nameAr": "شباك الشهادات",
  "nameEn": "Certificates Window",
  "prefix": "A",
  "fallbackCode": "K7M4P9",
  "qrUrl": "https://dawr-prod.web.app/q/K7M4P9",
  "status": "open",
  "archived": false,
  "defaultServiceMinutes": 5,
  "alertThreshold": 2,
  "graceTimerMinutes": 3,
  "capacityCap": 100,
  "effectiveAvgServiceMinutes": 5.5,
  "currentSessionId": "ses_20261217_01",
  "assignedStaffUids": ["usr_staff_5566778899"],
  "rollingValidServiceSeconds": [300, 360, 330],
  "lastSequenceNumber": 19,
  "countedSessionTickets": 19,
  "activeTicketId": "tkt_7700a3b4c5d6e7f8g9h0",
  "activeTicketNumber": "A-017",
  "activeTicketStatus": "serving",
  "createdAt": "2026-12-17T08:15:00Z",
  "updatedAt": "2026-12-17T09:36:00Z"
}
```

---

#### DB-08: queueCodes

One lookup and global uniqueness-reservation document per active Queue code at `queueCodes/{fallbackCode}`. Hard-deleted atomically on `API-13` (code rotation), `API-14` (archive), and `API-06` (Org delete), guaranteeing immediate invalidation (`TR-02`).

| Field | Type | Null | Default | Limits and meaning |
|---|---|---|---|---|
| `fallbackCode` | string | no | | Document ID (`^[A-HJKMNP-Z2-9]{6}$`, `R-06`) |
| `queueId` | string | no | | Active `DB-07` `queues.queueId` |
| `orgId` | string | no | | Owning Organization ID |
| `createdAt` | timestamp | no | | Server UTC time when code was generated/rotated |

- **Document ID:** `{fallbackCode}`.
- **Relations:** `queueId` → `DB-07` `queues.queueId` (hard-deleted on rotate/archive/org-delete). `orgId` → `DB-03` `organizations.orgId`.
- **Uniqueness:** Document ID `{fallbackCode}`, for `DR-08`.
- **Indexes:** Primary key only (serves `QR-18`).
- **Access Rules:** Deny all client reads and writes (`DR-20`).

```json
{
  "fallbackCode": "K7M4P9",
  "queueId": "que_aa11bb22cc33dd44ee55",
  "orgId": "org_11223344556677889900",
  "createdAt": "2026-12-17T08:15:00Z"
}
```

---

#### DB-09: publicQueueProjections

One zero-PII read projection per active Queue at `publicQueueProjections/{queueId}` (`AD-04`, `API-24`). Updated atomically inside every Queue or Ticket transition so waiting Customers read 1 projection doc + 1 own Ticket doc.

| Field | Type | Null | Default | Limits and meaning |
|---|---|---|---|---|
| `queueId` | string | no | | Document ID; 1:1 with `DB-07` `queues.queueId` |
| `orgId` | string | no | | Owning Organization ID |
| `orgNameAr` | string | yes | `null` | Mirrored from `DB-03.nameAr` (`API-05`, `API-11`) |
| `orgNameEn` | string | yes | `null` | Mirrored from `DB-03.nameEn` (`API-05`, `API-11`) |
| `queueNameAr` | string | yes | `null` | Mirrored from `DB-07.nameAr` (`API-11`, `API-12`) |
| `queueNameEn` | string | yes | `null` | Mirrored from `DB-07.nameEn` (`API-11`, `API-12`) |
| `status` | string | no | `"closed"` | `status in ('open', 'paused', 'draining', 'closed')` |
| `sessionId` | string | yes | `null` | Mirrors `DB-07.currentSessionId` |
| `effectiveAvgServiceMinutes` | double | no | `5.0` | Mirrors `DB-07.effectiveAvgServiceMinutes` (`TR-07`) |
| `alertThreshold` | integer | no | `2` | Mirrors `DB-07.alertThreshold` (`alertThreshold between 1 and 10`, zero PII; `R-05`, `R-17`, `AD-12`); absent values on older docs default to `2` on clients |
| `capacityCap` | integer | yes | `null` | Mirrors `DB-07.capacityCap` |
| `countedSessionTickets` | integer | no | `0` | Mirrors `DB-07.countedSessionTickets` (`>= 0`) |
| `waitingTicketIds` | array<string> | no | `[]` | Ordered opaque `Waiting` Ticket IDs (zero Customer PII per `AD-04`, `TR-14`; `<= 500` when capped, bounded well below Firestore's 1 MiB doc limit) |
| `nowServingNumber` | string | yes | `null` | Mirrors `DB-07.activeTicketNumber` (`"A-017"`), or `null` |
| `activeTicketStatus` | string | yes | `null` | Mirrors `DB-07.activeTicketStatus` (`'called'`, `'serving'`, or `null`) |
| `updatedAt` | timestamp | no | | Server UTC time of last projection write |

- **Document ID:** `{queueId}`.
- **Relations:** `queueId` → `DB-07` `queues.queueId` (hard-deleted immediately on `API-06` Org deletion; kept closed on `API-14` archive until Org delete). `orgId` → `DB-03` `organizations.orgId`.
- **Uniqueness:** Document ID `{queueId}`.
- **Indexes:** Primary key only (serves `QR-19`).
- **Access Rules:** `allow get` for any authenticated user (`request.auth != null`); all list queries and client writes denied (`AD-04`, `TR-14`).

```json
{
  "queueId": "que_aa11bb22cc33dd44ee55",
  "orgId": "org_11223344556677889900",
  "orgNameAr": "شؤون الطلاب - كلية الهندسة",
  "orgNameEn": "Engineering Student Affairs Office",
  "queueNameAr": "شباك الشهادات",
  "queueNameEn": "Certificates Window",
  "status": "open",
  "sessionId": "ses_20261217_01",
  "effectiveAvgServiceMinutes": 5.5,
  "alertThreshold": 2,
  "capacityCap": 100,
  "countedSessionTickets": 19,
  "waitingTicketIds": [
    "tkt_8811a3b4c5d6e7f8g9h0",
    "tkt_9012a3b4c5d6e7f8g9h0"
  ],
  "nowServingNumber": "A-017",
  "activeTicketStatus": "serving",
  "updatedAt": "2026-12-17T09:36:00Z"
}
```

---

#### DB-10: tickets

One document per issued Ticket (app Customer or Staff Walk-in) at `tickets/{ticketId}`. Contains all `API.md` `Ticket` fields plus server control fields (`callNonce`, `approachingAlertSent`, `statsDateCairo`, `purgeAt`).

| Field | Type | Null | Default | Limits and meaning |
|---|---|---|---|---|
| `ticketId` | string | no | | Document ID (20-char Firestore auto-ID) |
| `queueId` | string | no | | Parent Queue ID |
| `orgId` | string | no | | Parent Organization ID |
| `sessionId` | string | no | | Queue session ID in which Ticket was issued |
| `orgNameAr` | string | yes | `null` | Denormalized Arabic Org name at join time for History (`R-20`, `API-06`) |
| `orgNameEn` | string | yes | `null` | Denormalized English Org name at join time (`R-20`, `API-06`) |
| `queueNameAr` | string | yes | `null` | Denormalized Arabic Queue name at join time |
| `queueNameEn` | string | yes | `null` | Denormalized English Queue name at join time |
| `ticketNumber` | string | no | | Formatted `[PREFIX]-001` (continues `1000`, `1001`, ... per `R-14`) |
| `sequenceNumber` | integer | no | | `sequenceNumber >= 1`; strictly monotonic within `(queueId, sessionId)` (`DR-10`) |
| `isWalkIn` | boolean | no | | `true` for Walk-in (`API-19`), `false` for app Customer (`API-16`) |
| `customerUid` | string | yes | `null` | Personal: owning Customer `uid` when `isWalkIn == false`; scrubbed to `null` on `API-03` (`TR-12`); always `null` when `isWalkIn == true` |
| `displayLabel` | string | yes | `null` | Personal: Customer `displayName` (anonymized to `"Deleted User"` on `API-03`), or optional Walk-in label `char_length(trim(displayLabel)) <= 40` (`R-11`), or `null` |
| `status` | string | no | `"waiting"` | `status in ('waiting', 'called', 'serving', 'completed', 'completed_auto_closed', 'missed', 'canceled')` (`DR-14`) |
| `joinedAt` | timestamp | no | | Server UTC time when issued |
| `calledAt` | timestamp | yes | `null` | Server UTC time of latest `callNext`/`recall`, or `null` |
| `graceExpiresAt` | timestamp | yes | `null` | `calledAt + graceTimerMinutes` while `called`, or `null` |
| `servingStartedAt` | timestamp | yes | `null` | Server UTC time when `startServing` ran, or `null` |
| `completedAt` | timestamp | yes | `null` | Server UTC time when `completed` or `completed_auto_closed`, or `null` |
| `finalizedAt` | timestamp | yes | `null` | Server UTC time when Ticket reached any terminal status (`completed`, `completed_auto_closed`, `missed`, `canceled`), cleared to `null` if recalled (`API-21`) |
| `waitDurationSeconds` | integer | yes | `null` | `>= 0`; `floor(servingStartedAt - joinedAt)` once `servingStartedAt != null`, else `null` (`R-19`) |
| `serviceDurationSeconds` | integer | yes | `null` | `>= 0`; `floor(completedAt - servingStartedAt)` on manual `completed` only (`null` on `completed_auto_closed` per `R-13`) |
| `reviewed` | boolean | no | `false` | `true` once `API-18` created `DB-13` Review; enforces max 1 review per Ticket (`DR-17`) |
| `callNonce` | string | yes | `null` | Internal UUID v4 set on `callNext`/`recall` and cleared on `startServing`/terminal transition; verified by `EV-01` (`AD-02`, `DR-12`) |
| `approachingAlertSent` | boolean | no | `false` | Internal flag set to `true` atomically before `EV-03` dispatch so approaching alert fires at most once (`TR-09`, `DR-16`) |
| `statsDateCairo` | string | no | | `"YYYY-MM-DD"` derived from `joinedAt` in `Africa/Cairo`; pins `DB-12` aggregate bucket and `recall` decrements (`AD-06`) |
| `purgeAt` | timestamp | yes | `null` | `null` while active; set to `finalizedAt + 365 days` on finalization (cleared to `null` on `recall`) for `EV-02` 12-month retention purge (`TR-11`) |

- **Document ID:** `{ticketId}` (20-char auto-ID).
- **Relations:** `orgId` → `DB-03` `organizations.orgId` (retained with denormalized names after `API-06`). `queueId` → `DB-07` `queues.queueId` (retained after `API-14`). `customerUid` → `DB-01` `users.uid` (on `API-03` account deletion: active `waiting`/`called` Tickets canceled; all user Tickets scrubbed to `customerUid = null`, `displayLabel = "Deleted User"` per `TR-12`).
- **Uniqueness:** Document ID `{ticketId}`; `(queueId, sessionId, sequenceNumber)` unique via atomic `DB-07.lastSequenceNumber` increment (`DR-10`); max 1 active Ticket per `(customerUid, queueId)` and max 3 active Tickets per `customerUid` enforced via `DB-01.lastJoinAt` lock + `QR-21` (`DR-09`).
- **Indexes:**
  - Primary key (serves `QR-20`).
  - Composite `(customerUid ASC, status ASC, joinedAt ASC)`, for `QR-21` (`API-23`, `API-15`, `API-16`, `API-02`, `API-03`).
  - Composite `(customerUid ASC, status ASC, finalizedAt DESC)`, for `QR-22` (`API-28` paginated Customer History).
  - Composite `(orgId ASC, queueId ASC, sessionId ASC, status ASC, sequenceNumber ASC)`, for `QR-23` (`API-27` Staff live list, `API-20` `closeCancel`, `EV-02` midnight reset).
  - Composite `(status ASC, servingStartedAt ASC)`, for `QR-25` (`EV-02` hourly stuck-`Serving` sweep).
  - Automatic single-field indexes on `customerUid` (serves `QR-24`, `API-03` batch anonymization) and `purgeAt` (serves `QR-26`, `EV-02` 12-month purge).
- **Access Rules:** `allow get, list` iff: (a) Customer reading own Tickets (`customerUid == auth.uid`), OR (b) Org Admin reading Org Tickets, OR (c) assigned Staff reading active session Tickets (`queueId` assigned and `sessionId == currentSessionId`); never contains Customer email (`TR-14`). All client writes denied.

```json
{
  "ticketId": "tkt_9012a3b4c5d6e7f8g9h0",
  "queueId": "que_aa11bb22cc33dd44ee55",
  "orgId": "org_11223344556677889900",
  "sessionId": "ses_20261217_01",
  "orgNameAr": "شؤون الطلاب - كلية الهندسة",
  "orgNameEn": "Engineering Student Affairs Office",
  "queueNameAr": "شباك الشهادات",
  "queueNameEn": "Certificates Window",
  "ticketNumber": "A-019",
  "sequenceNumber": 19,
  "isWalkIn": false,
  "customerUid": "usr_01a2b3c4d5e6f7g8h9i0",
  "displayLabel": "Nour Hassan",
  "status": "waiting",
  "joinedAt": "2026-12-17T09:35:00Z",
  "calledAt": null,
  "graceExpiresAt": null,
  "servingStartedAt": null,
  "completedAt": null,
  "finalizedAt": null,
  "waitDurationSeconds": null,
  "serviceDurationSeconds": null,
  "reviewed": false,
  "callNonce": null,
  "approachingAlertSent": false,
  "statsDateCairo": "2026-12-17",
  "purgeAt": null
}
```

---

#### DB-11: rejoinCooldowns

One ephemeral document per Customer self-cancellation in a Queue at `rejoinCooldowns/{uid}_{queueId}` (`R-08`, `R-10`). Written only by `API-17` (not by Staff `closeCancel` or midnight reset).

| Field | Type | Null | Default | Limits and meaning |
|---|---|---|---|---|
| `uid` | string | no | | Personal: Customer `uid` who self-canceled |
| `queueId` | string | no | | Queue ID where cooldown applies |
| `expiresAt` | timestamp | no | | `canceledAt + 5 minutes` (`R-08`, `R-10`, `DR-09`) |
| `createdAt` | timestamp | no | | Server UTC time of self-cancellation |

- **Document ID:** `{uid}_{queueId}`.
- **Relations:** `uid` → `DB-01` `users.uid` (no cascade needed; expires in 5 min and purged nightly by `EV-02`). `queueId` → `DB-07` `queues.queueId`.
- **Uniqueness:** Document ID `{uid}_{queueId}` (overwritten cleanly if user self-cancels again later).
- **Indexes:** Primary key (serves `QR-27`); automatic single-field index on `expiresAt` (serves `QR-28`, `EV-02` nightly purge).
- **Access Rules:** Deny all client reads and writes (`DR-20`).

```json
{
  "uid": "usr_01a2b3c4d5e6f7g8h9i0",
  "queueId": "que_aa11bb22cc33dd44ee55",
  "expiresAt": "2026-12-17T09:43:00Z",
  "createdAt": "2026-12-17T09:38:00Z"
}
```

---

### Command API & Maintenance Scheduler (Analytics, Reviews & Controls)

---

#### DB-12: dailyQueueStats

One pre-aggregated KPI document per Queue per `Africa/Cairo` calendar day at `dailyQueueStats/{queueId}_{dateCairo}` (`AD-06`, `R-19`, `API-29`). Created lazily on the first Ticket finalization of that Cairo day.

| Field | Type | Null | Default | Limits and meaning |
|---|---|---|---|---|
| `orgId` | string | no | | Owning Organization ID |
| `queueId` | string | no | | Target Queue ID |
| `dateCairo` | string | no | | `"YYYY-MM-DD"` in `Africa/Cairo` derived from `Ticket.joinedAt` (`statsDateCairo`) |
| `completedCount` | integer | no | `0` | `>= 0`; count of manually `completed` Tickets (`R-19`) |
| `autoClosedCount` | integer | no | `0` | `>= 0`; count of `completed_auto_closed` Tickets (excluded from completion rate & avg service duration per `R-19`) |
| `missedCount` | integer | no | `0` | `>= 0`; count of `missed` Tickets (decremented by 1 on same-session `recall` per `API-21`) |
| `canceledCount` | integer | no | `0` | `>= 0`; count of `canceled` Tickets |
| `totalWaitSeconds` | integer | no | `0` | `>= 0`; sum of `waitDurationSeconds` across `completed` + `completed_auto_closed` Tickets |
| `waitSampleCount` | integer | no | `0` | `>= 0`; denominator for Average Wait Time (`completedCount + autoClosedCount`) |
| `totalValidServiceSeconds` | integer | no | `0` | `>= 0`; sum of valid `serviceDurationSeconds` (`R-16`, `R-19`) |
| `validServiceSampleCount` | integer | no | `0` | `>= 0`; denominator for Average Service Duration |
| `hourlyCounts` | map<string, integer> | no | `{}` | Map of zero-padded `Africa/Cairo` hour (`"00"`–`"23"`) from `servingStartedAt` to count of served Tickets (`completed` + `completed_auto_closed`); values `>= 0` (`R-19`) |
| `staffReadableUntil` | timestamp | no | | Internal UTC timestamp of next `00:00 Africa/Cairo` (DST-aware); enforces Today-only Staff read boundary in `Access Rules` (`DR-18`, `API-29`) |
| `purgeAt` | timestamp | no | | End of `dateCairo` + 365 days (`EV-02` 12-month purge alongside Tickets) |
| `updatedAt` | timestamp | no | | Server UTC time of latest aggregate update |

- **Document ID:** `{queueId}_{dateCairo}`.
- **Relations:** `orgId` → `DB-03` `organizations.orgId` (purged by `EV-02` 30 days after `organizations.deletedAt`). `queueId` → `DB-07` `queues.queueId` (retained on `API-14` archive for Analytics).
- **Uniqueness:** Document ID `{queueId}_{dateCairo}`.
- **Indexes:**
  - Primary key (serves `QR-29`, including Staff Today `get`).
  - Composite `(orgId ASC, dateCairo ASC)`, for `QR-30` (`API-29` Admin all Queues).
  - Composite `(orgId ASC, queueId ASC, dateCairo ASC)`, for `QR-31` (`API-29` Admin single Queue).
  - Automatic single-field indexes on `purgeAt` (serves `QR-32`, `EV-02` 12-mo purge) and `orgId` (serves `QR-33`, `EV-02` deleted-Org cleanup).
- **Access Rules:** `allow get, list` iff Admin of `orgId`; `allow get` iff assigned Staff for `queueId` AND `request.time < resource.data.staffReadableUntil` (`DR-18`), or when `resource == null` *(empty day)* iff Admin or assigned Staff of `docId.split('_')[0]` (`SECURITY.md` `SC-05`); all client writes denied.

```json
{
  "orgId": "org_11223344556677889900",
  "queueId": "que_aa11bb22cc33dd44ee55",
  "dateCairo": "2026-12-17",
  "completedCount": 34,
  "autoClosedCount": 1,
  "missedCount": 4,
  "canceledCount": 3,
  "totalWaitSeconds": 18360,
  "waitSampleCount": 35,
  "totalValidServiceSeconds": 9860,
  "validServiceSampleCount": 32,
  "hourlyCounts": {
    "09": 12,
    "10": 15,
    "11": 8
  },
  "staffReadableUntil": "2026-12-17T22:00:00Z",
  "purgeAt": "2027-12-17T22:00:00Z",
  "updatedAt": "2026-12-17T12:00:00Z"
}
```

---

#### DB-13: reviews

One immutable, private post-service review per reviewed Ticket at `reviews/{reviewId}` (`R-21`, `API-18`, `API-30`). Omits `customerUid` and `displayName` so Admins cannot correlate Customers across visits and account deletion (`API-03`) severs review linkage purely via Ticket anonymization (`TR-12`, `TR-14`).

| Field | Type | Null | Default | Limits and meaning |
|---|---|---|---|---|
| `reviewId` | string | no | | Document ID (20-char Firestore auto-ID) |
| `orgId` | string | no | | Reviewed Organization ID |
| `queueId` | string | no | | Reviewed Queue ID |
| `ticketId` | string | no | | Associated `Completed` `DB-10` `tickets.ticketId` |
| `ticketNumber` | string | no | | Associated `ticketNumber` (`R-21`) |
| `rating` | integer | no | | `rating between 1 and 5` (`R-21`) |
| `comment` | string | yes | `null` | Personal: Customer's optional free-text feedback. `comment == null || char_length(trim(comment)) between 1 and 300` (`R-21`) |
| `createdAt` | timestamp | no | | Server UTC time of `API-18` submission (immutable) |

- **Document ID:** `{reviewId}` (20-char auto-ID).
- **Relations:** `orgId` → `DB-03` `organizations.orgId` (purged by `EV-02` 30 days after `organizations.deletedAt`). `queueId` → `DB-07` `queues.queueId`. `ticketId` → `DB-10` `tickets.ticketId` (retained even after Ticket 12-mo purge while Org is active per `PRD Information handled`).
- **Uniqueness:** Document ID `{reviewId}`; at most 1 Review per `ticketId` enforced atomically via `DB-10.reviewed == false` inside `API-18` (`DR-17`).
- **Indexes:**
  - Primary key (serves `QR-34`).
  - Composite `(orgId ASC, createdAt DESC)`, for `QR-35` (`API-30` all Org reviews).
  - Composite `(orgId ASC, queueId ASC, createdAt DESC)`, for `QR-36` (`API-30` by Queue).
  - Composite `(orgId ASC, rating ASC, createdAt DESC)`, for `QR-37` (`API-30` by rating).
  - Composite `(orgId ASC, queueId ASC, rating ASC, createdAt DESC)`, for `QR-38` (`API-30` by Queue + rating).
  - Automatic single-field index on `orgId`, for `QR-39` (`EV-02` deleted-Org cleanup).
- **Access Rules:** `allow get, list` iff caller is Admin of `orgId` (`DB-03.adminUid == auth.uid`); Staff and Customers denied (`TR-14`, `DR-20`); all client writes denied.

```json
{
  "reviewId": "rev_1234567890abcdef1234",
  "orgId": "org_11223344556677889900",
  "queueId": "que_aa11bb22cc33dd44ee55",
  "ticketId": "tkt_554433221100aabbccdd",
  "ticketNumber": "A-012",
  "rating": 5,
  "comment": "Fast and organized counter service.",
  "createdAt": "2026-12-16T10:25:00Z"
}
```

---

#### DB-14: rateLimits

One fixed-window counter document per `(scopeId, action)` at `rateLimits/{uid}_{action}` (for `lookupQueue`, `joinQueue`, `redeemStaffInvite`) or `rateLimits/{orgId}_inviteEmail` (for `API-07` daily outbound email cap) (`AD-08`, `TR-15`, [SECURITY.md](SECURITY.md) `SC-11`). Reuses a single document per action instead of creating a new document every window.

| Field | Type | Null | Default | Limits and meaning |
|---|---|---|---|---|
| `scopeId` | string | no | | Authenticated caller `uid` (personal, for user actions) or `orgId` (for `'inviteEmail'`) |
| `action` | string | no | | `action in ('lookupQueue', 'joinQueue', 'redeemStaffInvite', 'inviteEmail')` (`API.md` Reliability) |
| `windowStart` | timestamp | no | | Start of active fixed window (60s for user actions, 24h for `'inviteEmail'`); reset to `now` once elapsed |
| `count` | integer | no | `1` | Settled ceilings per `SECURITY.md` `SC-11`: `<= 10` (`lookupQueue` / 60s), `<= 5` (`joinQueue` & `redeemStaffInvite` / 60s), `<= 10` (`inviteEmail` / 24h, incremented atomically inside `API-07` commit only when `email != null` and active-window `count < 10` after resetting when `windowStart + 24h <= now`; never re-charged on `requestId` replay) (`DR-21`) |
| `updatedAt` | timestamp | no | | Server UTC time of latest attempt (used for 24h purge by `EV-02`) |

- **Document ID:** `{scopeId}_{action}` (`{uid}_{action}` or `{orgId}_inviteEmail`).
- **Relations:** `scopeId` → `DB-01` `users.uid` or `DB-03` `organizations.orgId` (no cascade needed; purged by `EV-02` after 24h inactivity).
- **Uniqueness:** Document ID `{scopeId}_{action}`.
- **Indexes:** Primary key (serves `QR-40`); automatic single-field index on `updatedAt` (serves `QR-41`, `EV-02` 24h purge).
- **Access Rules:** Deny all client reads and writes (`DR-20`).

```json
{
  "scopeId": "usr_01a2b3c4d5e6f7g8h9i0",
  "action": "lookupQueue",
  "windowStart": "2026-12-17T09:34:30Z",
  "count": 2,
  "updatedAt": "2026-12-17T09:34:48Z"
}
```

---

#### DB-15: idempotencyKeys

One deduplication and cached-response document per client-generated `requestId` at `idempotencyKeys/{uid}_{requestId}` for `API-04`, `API-07`, `API-11`, `API-19`, and `API-21` (`action == "callNext"`). Written inside the same transaction as the domain mutation so dropped-4G or concurrent retries return `responseSnapshot` without duplicating work (`TR-03`, `API.md` Reliability). For single-phase operations, `responseSnapshot` is final at commit; for `API-07` (`createStaffInvite`), `responseSnapshot` commits with `emailSent: false` and `emailDeliveryStatus` (`"not_requested"`, `"quota_exhausted"`, or `"pending"`), and only a `"pending"` invocation performs a single best-effort post-commit update after `EXT-03` completes (`"sent"` with `responseSnapshot.emailSent = true`, `"timed_out"`, or `"failed"`).

| Field | Type | Null | Default | Limits and meaning |
|---|---|---|---|---|
| `uid` | string | no | | Personal: authenticated caller `uid` (isolates `requestId` namespaces across callers) |
| `requestId` | string | no | | Client UUID v4 (`^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$`) |
| `operation` | string | no | | `operation in ('createOrganization', 'createStaffInvite', 'createQueue', 'addWalkInTicket', 'callNext')` |
| `responseSnapshot` | map | no | | JSON response object returned by the Callable ([API.md](API.md)). Immutable once committed for single-phase commands; for `createStaffInvite`, `invite` is immutable at commit while `emailSent` starts `false` and becomes `true` only if post-commit `EXT-03` acceptance is recorded |
| `emailDeliveryStatus` | string | yes | `null` | `null` for single-phase commands. For `createStaffInvite`: `'not_requested'`, `'quota_exhausted'`, or `'pending'` at commit; transitions at most once post-commit from `'pending'` to `'sent'`, `'timed_out'`, or `'failed'` |
| `expiresAt` | timestamp | no | | `createdAt + 24 hours` (never extended by `updatedAt`; purged nightly by `EV-02`) |
| `createdAt` | timestamp | no | | Server UTC time when original transaction committed |
| `updatedAt` | timestamp | yes | `null` | `null` at creation (and always `null` for single-phase commands); set to `Timestamp.now()` if `createStaffInvite` records a post-commit `EXT-03` outcome |

- **Document ID:** `{uid}_{requestId}`.
- **Relations:** `uid` → `DB-01` `users.uid` (no cascade needed; expires in 24h and purged by `EV-02`).
- **Uniqueness:** Document ID `{uid}_{requestId}` guarantees caller-isolated, at-most-once domain execution per client tap and at-most-once `EXT-03` invocation for `API-07`.
- **Indexes:** Primary key (serves `QR-42`); automatic single-field index on `expiresAt` (serves `QR-43`, `EV-02` 24h purge).
- **Access Rules:** Deny all client reads and writes (`DR-20`).

Single-phase example (`addWalkInTicket`):

```json
{
  "uid": "usr_staff_5566778899",
  "requestId": "550e8400-e29b-41d4-a716-446655440004",
  "operation": "addWalkInTicket",
  "responseSnapshot": {
    "ticket": {
      "ticketId": "tkt_walkin_1122334455",
      "ticketNumber": "A-020"
    }
  },
  "emailDeliveryStatus": null,
  "expiresAt": "2026-12-18T09:40:00Z",
  "createdAt": "2026-12-17T09:40:00Z",
  "updatedAt": null
}
```

Two-phase example (`createStaffInvite`, after confirmed `EXT-03` delivery):

```json
{
  "uid": "usr_admin_0011223344",
  "requestId": "550e8400-e29b-41d4-a716-446655440002",
  "operation": "createStaffInvite",
  "responseSnapshot": {
    "invite": {
      "inviteId": "inv_77889900aabbccddeeff",
      "orgId": "org_11223344556677889900",
      "inviteCode": "W4K9R2NP",
      "email": "clerk.example@gmail.com",
      "assignedQueueIds": ["que_aa11bb22cc33dd44ee55"],
      "status": "pending",
      "expiresAt": "2026-12-24T08:20:00Z",
      "createdAt": "2026-12-17T08:20:00Z"
    },
    "emailSent": true
  },
  "emailDeliveryStatus": "sent",
  "expiresAt": "2026-12-18T08:20:00Z",
  "createdAt": "2026-12-17T08:20:00Z",
  "updatedAt": "2026-12-17T08:20:02Z"
}
```

---

### Firebase Auth (Managed Store)

---

#### DB-16: Firebase Auth users *(managed by Firebase Auth)*

Managed identity records in `Firebase Auth` (`EXT-01`). Only linked fields are listed below.

| Field | Type | Null | Default | Limits and meaning |
|---|---|---|---|---|
| `uid` | string | no | | Primary key generated by `Firebase Auth`; referenced by `DB-01`, `DB-02`, `DB-03`, `DB-04`, `DB-05`, `DB-10`, `DB-11`, `DB-14`, `DB-15` |
| `email` | string | yes | | Personal: user email address; never copied into `Cloud Firestore` (`TR-14`) |
| `customClaims.role` | string | yes | `null` | Immutable `"customer"` or `"service_provider"` set once by `Command API` (`API-01`, `AD-05`) |

- **Lifecycle:** Created via Android Email+Password or Google Sign-In (`EXT-01`); permanently deleted synchronously inside `API-03` (`AD-13`, `TR-12`).

## Data rules

| ID | Rule | Enforced by | Why there | Serves |
|---|---|---|---|---|
| `DR-01` | Every user registers once with an immutable `role` (`customer` or `service_provider`) and cannot switch roles | `DB-01` doc ID `{uid}` + `Command API` (`API-01` check + `DB-16` Custom Claim) | Firestore lacks column immutability; `Command API` checks existing `DB-01`/`DB-16` before setting claims | TR-01, R-01 |
| `DR-02` | Only a `service_provider` without an existing `orgId` may create or join an Organization (single-Org v1 rule) | `Command API` (`API-04`, `API-09` reading `DB-01`) | Cross-collection invariant checked atomically inside creation/redemption transactions | TR-01, R-01, R-03 |
| `DR-03` | Every Organization and Queue must have at least one non-null bilingual name (`nameAr` or `nameEn`) within PRD length limits | `Command API` (`API-04`, `API-05`, `API-11`, `API-12`) | Firestore has no native `CHECK` constraints; all writes pass through `Command API` | TR-01, TR-18, R-03, R-05 |
| `DR-04` | An Organization may have at most 5 non-archived Queues (`activeQueueCount <= 5`) | `Command API` transaction locking `DB-03` (`API-11`, `API-14`) | Atomic counter on `DB-03` prevents concurrent `createQueue` calls from exceeding cap | TR-01, R-04 |
| `DR-05` | An Organization may have at most 10 Staff members (`staffCount + activePendingInvites <= 10`, excluding Admin) | `Command API` transaction locking `DB-03` + `QR-08` (`API-07`, `API-09`, `API-10`) | Locking `DB-03` serializes concurrent invites and redemptions against the cap | TR-01, R-04 |
| `DR-06` | Active Queue `prefix` is unique within an Organization and editable only while `status == 'closed'` | `DB-03.activePrefixes` map inside `Command API` transaction (`API-11`, `API-12`, `API-14`) | Firestore has no scoped `UNIQUE` constraint; locking `DB-03` guarantees atomic prefix uniqueness | TR-01, R-05 |
| `DR-07` | Staff `inviteCode` is globally unique while pending; only non-expired, unrevoked, unredeemed invites can be redeemed; `assignedQueueIds` must belong to `orgId` and be non-archived | `DB-06` doc ID `{inviteCode}` + `Command API` transaction (`API-07`–`API-10`) | Doc ID gives native global uniqueness; deleting `DB-06` guarantees single-use redemption | TR-01, TR-08, R-04 |
| `DR-08` | Queue `fallbackCode` is globally unique while active and invalidated immediately on rotation, archive, or Org deletion | `DB-08` doc ID `{fallbackCode}` + `Command API` transaction (`API-11`, `API-13`, `API-14`, `API-06`) | Doc ID gives native global uniqueness and O(1) lookup; deleting `DB-08` instantly breaks old codes | TR-02, R-06 |
| `DR-09` | A Customer may hold at most 1 active Ticket per Queue, at most 3 active Tickets across all Queues, and cannot rejoin a Queue within 5 minutes of self-canceling | `Command API` transaction locking `DB-01` (`lastJoinAt`) + `QR-21` + `DB-11` (`API-16`, `API-17`) | Locking `DB-01` serializes simultaneous joins on different Queues while `DB-10` stays single source of truth | TR-03, R-08, R-10 |
| `DR-10` | Ticket `sequenceNumber` is strictly monotonic with zero duplicates per `(queueId, sessionId)` across app & Walk-in Tickets, and `countedSessionTickets` never exceeds `capacityCap` | `Command API` transaction locking `DB-07` (`API-16`, `API-19`, `API-17`) | Single Queue doc lock serializes app joins and Walk-ins atomically | TR-03, R-08, R-11 |
| `DR-11` | At most one Ticket per Queue may be in `called` or `serving` status at any moment | `DB-07.activeTicketId` check inside `Command API` / `Timer Worker` transactions (`API-21`, `EV-01`) | Enforces single-operator v1 invariant (`R-12`) across concurrent `callNext` and `recall` calls | TR-03, R-12, R-15 |
| `DR-12` | Auto-Skip Grace Timer transitions a Ticket to `missed` if and only if `status == 'called'` and `callNonce` still matches; never auto-calls the next Ticket | `Timer Worker` transaction on `DB-07`, `DB-09`, `DB-10` (`EV-01`) | Prevents late/duplicate `Cloud Tasks` deliveries from skipping a `serving` or recalled Ticket (`AD-02`) | TR-04, R-12 |
| `DR-13` | Queue status follows only valid transitions (`closed`→`open`, `open`↔`paused`, `open`/`paused`→`draining`→`closed`, `open`/`paused`/`draining`→`closed` via `closeCancel` only when no Ticket is `serving`); archiving requires `closed` with zero active Tickets | `Command API` / `Maintenance Scheduler` transactions locking `DB-07` (`API-14`, `API-20`, `API-21`, `EV-02`) | Centralizes Queue state machine and auto-close-on-drain completion | TR-01, TR-03, TR-05, R-05, R-14 |
| `DR-14` | Ticket status follows only the PRD Ticket state transition table; `Serving` Tickets cannot be self-canceled; `recall` is allowed only in `currentSessionId` while Queue is `open`/`draining` | `Command API` / `Timer Worker` / `Maintenance Scheduler` transactions on `DB-10` + `DB-07` | Prevents illegal state jumps under concurrent Customer/Staff actions | TR-03, R-10, R-12, R-15 |
| `DR-15` | Adaptive ETA rolling window holds at most 20 valid `completed` durations (`15s <= d <= 7200s` and `d <= 3 * currentAvg` once adapted), excludes `completed_auto_closed`, and falls back to `defaultServiceMinutes` when `< 3` valid samples exist | `Command API` (`API-21` `complete`, `API-12`) + `shared/` pure function | Deterministic server-side update written atomically to `DB-07` and `DB-09` (`TR-07`) | TR-05, TR-07, R-13, R-16 |
| `DR-16` | Turn-approaching push (`EV-03`) fires at most once per Ticket | `DB-10.approachingAlertSent` flipped `false` → `true` atomically before dispatch (`API-17`, `API-21`, `API-03`, `EV-01`) | Prevents duplicate approaching alerts across concurrent cancellations and calls | TR-09, R-17 |
| `DR-17` | At most one immutable Review may be submitted per `completed` Ticket within 24 hours of `completedAt` (`completed_auto_closed`, `missed`, and `canceled` ineligible) | `Command API` transaction checking `DB-10.status == 'completed'`, `reviewed == false`, and `now <= completedAt + 24h` (`API-18`) | Atomic check-and-flip of `DB-10.reviewed` eliminates duplicate submissions | TR-10, R-21 |
| `DR-18` | Staff may read `dailyQueueStats` only for assigned Queues and only for Today in `Africa/Cairo` | `Access Rules` checking `DB-12.staffReadableUntil > request.time` + `DB-07.assignedStaffUids` | Firestore CEL lacks IANA DST conversion; server-stamped `staffReadableUntil` makes Today-only enforcement exact | TR-01, TR-10, R-19 |
| `DR-19` | Org Admin account deletion is blocked until the Organization is soft-deleted (`API-06`, which requires all Queues `closed`/`archived`); Customer deletion cancels active turns and scrubs PII immediately | `Command API` (`API-03`, `API-06`) | Prevents orphaned live Organizations and guarantees erasure well within `R-02` (`AD-13`) | TR-12, R-02 |
| `DR-20` | Direct client writes are denied everywhere; `fcmToken`, `email`, `reviews`, and internal control docs are strictly isolated by role | `Access Rules` (`firebase/firestore.rules`) | Enforces zero-PII boundaries even against modified Android clients (`AD-01`, `TR-14`) | TR-01, TR-14 |
| `DR-21` | Rate limits enforce `10/60s` per `uid` (`lookupQueue`), `5/60s` per `uid` (`joinQueue`, `redeemStaffInvite`), and `10/24h` per `orgId` (`inviteEmail`) per [SECURITY.md](SECURITY.md) `SC-11` | `Command API` transaction on `DB-14` (`API-07`, `API-09`, `API-15`, `API-16`) | Cross-instance rate limit without external Redis (`AD-08`) | TR-15, TR-08 |

## Queries

### Operations and jobs

| ID | Used by | Reads or writes | Collections | Index |
|---|---|---|---|---|
| `QR-01` | `API-01`, `API-02`, `API-03`, `API-04`, `API-09`, `API-10`, `API-16`, `API-22`, `EV-01`, `EV-02` | Read & write (read-only on `API-22`, `EV-01`, `EV-02`) | `DB-01` `users` | Primary key (`uid`) |
| `QR-02` | `API-01`, `API-02`, `API-03`, `Command API` / `Timer Worker` / `Maintenance Scheduler` push dispatch | Read & write | `DB-02` `userPrivate` | Primary key (`uid`) |
| `QR-03` | `API-04`, `API-05`, `API-06`, `API-07`, `API-09`, `API-11`, `API-12`, `API-14`, `API-25` | Read & write (read-only on `API-25`) | `DB-03` `organizations` | Primary key (`orgId`) |
| `QR-04` | `EV-02` (30-day soft-deleted Org cleanup) | Read & write | `DB-03` `organizations` | Single-field (`purgeChildrenAt`) |
| `QR-05` | `API-02`, `API-03`, `API-09`, `API-10`, `Command API` & `Access Rules` Staff auth checks | Read & write | `DB-04` `staffMembers` | Primary key (`{orgId}_{uid}`) |
| `QR-06` | `API-26` (`watchOrganizationTeam`), `API-06` (`deleteOrganization`) | Read (and delete in `API-06`) | `DB-04` `staffMembers` | Composite `(orgId ASC, joinedAt DESC)` |
| `QR-07` | `API-07`, `API-08`, `API-09` | Read & write | `DB-05` `staffInvites` | Primary key (`inviteId`) |
| `QR-08` | `API-26` (`watchOrganizationTeam`), `API-07` (pending cap), `API-06` (revoke all pending) | Read (and update in `API-06`) | `DB-05` `staffInvites` | Composite `(orgId ASC, status ASC, createdAt DESC)` |
| `QR-09` | `EV-02` (midnight sweep: mark expired invites) | Read & write | `DB-05` `staffInvites` | Composite `(status ASC, expiresAt ASC)` |
| `QR-10` | `EV-02` (midnight sweep: 30-day invite purge) | Read & delete | `DB-05` `staffInvites` | Single-field (`purgeAt`) |
| `QR-11` | `API-07`, `API-08`, `API-09`, `API-06`, `EV-02` | Read, create & delete | `DB-06` `inviteCodes` | Primary key (`inviteCode`) |
| `QR-12` | `API-11`–`API-16`, `API-19`–`API-21`, `EV-01` | Read & write | `DB-07` `queues` | Primary key (`queueId`) |
| `QR-13` | `API-25` (Admin active queues), `API-05` (mirror org names), `API-06` (verify closed & archive) | Read (and update in `API-05`, `API-06`) | `DB-07` `queues` | Composite `(orgId ASC, archived ASC, createdAt ASC)` |
| `QR-14` | `API-25` (Admin with `includeArchived == true`) | Read | `DB-07` `queues` | Composite `(orgId ASC, createdAt ASC)` |
| `QR-15` | `API-25` (Staff assigned active queues) | Read | `DB-07` `queues` | Composite `(orgId ASC, archived ASC, assignedStaffUids CONTAINS, createdAt ASC)` |
| `QR-16` | `EV-02` (midnight reset: find all non-closed queues) | Read & write | `DB-07` `queues` | Single-field (`status`) |
| `QR-17` | `EV-02` (30-day deleted-Org archived queue cleanup) | Read & delete | `DB-07` `queues` | Single-field (`orgId`) |
| `QR-18` | `API-11`, `API-13`, `API-14`, `API-15`, `API-16`, `API-06` | Read, create & delete | `DB-08` `queueCodes` | Primary key (`fallbackCode`) |
| `QR-19` | `API-05`, `API-06`, `API-11`, `API-12`, `API-14`–`API-17`, `API-19`–`API-21`, `API-24`, `EV-01`, `EV-02` | Read & write (read-only on `API-15`, `API-24`) | `DB-09` `publicQueueProjections` | Primary key (`queueId`) |
| `QR-20` | `API-16`, `API-17`, `API-18`, `API-19`, `API-21`, `EV-01` | Read & write | `DB-10` `tickets` | Primary key (`ticketId`) |
| `QR-21` | `API-23` (`watchCustomerActiveTickets`), `API-15`, `API-16`, `API-02`, `API-03` | Read (and update in `API-02`, `API-03`) | `DB-10` `tickets` | Composite `(customerUid ASC, status ASC, joinedAt ASC)` |
| `QR-22` | `API-28` (`listCustomerTicketHistory`, cursor-paginated 20/page) | Read | `DB-10` `tickets` | Composite `(customerUid ASC, status ASC, finalizedAt DESC)` |
| `QR-23` | `API-27` (`watchActiveSessionTickets`), `API-20` (`closeCancel`), `EV-02` (midnight reset) | Read (and batch update in `API-20`, `EV-02`) | `DB-10` `tickets` | Composite `(orgId ASC, queueId ASC, sessionId ASC, status ASC, sequenceNumber ASC)` |
| `QR-24` | `API-03` (`deleteAccount` 400-doc historical anonymization batches) | Read & write | `DB-10` `tickets` | Single-field (`customerUid`) |
| `QR-25` | `EV-02` (hourly stuck-`Serving` auto-close) | Read & write | `DB-10` `tickets` | Composite `(status ASC, servingStartedAt ASC)` |
| `QR-26` | `EV-02` (midnight 12-month Ticket retention purge) | Read & delete | `DB-10` `tickets` | Single-field (`purgeAt`) |
| `QR-27` | `API-16` (cooldown check), `API-17` (write cooldown) | Read & write | `DB-11` `rejoinCooldowns` | Primary key (`{uid}_{queueId}`) |
| `QR-28` | `EV-02` (midnight expired cooldown purge) | Read & delete | `DB-11` `rejoinCooldowns` | Single-field (`expiresAt`) |
| `QR-29` | `API-03`, `API-17`, `API-20`, `API-21`, `EV-01`, `EV-02`, `API-29` (Staff Today per-queue `get`) | Read & write (read-only on `API-29`) | `DB-12` `dailyQueueStats` | Primary key (`{queueId}_{dateCairo}`) |
| `QR-30` | `API-29` (Admin All Queues over date range) | Read | `DB-12` `dailyQueueStats` | Composite `(orgId ASC, dateCairo ASC)` |
| `QR-31` | `API-29` (Admin single Queue over date range) | Read | `DB-12` `dailyQueueStats` | Composite `(orgId ASC, queueId ASC, dateCairo ASC)` |
| `QR-32` | `EV-02` (midnight 12-month stats retention purge) | Read & delete | `DB-12` `dailyQueueStats` | Single-field (`purgeAt`) |
| `QR-33` | `EV-02` (30-day deleted-Org stats cleanup) | Read & delete | `DB-12` `dailyQueueStats` | Single-field (`orgId`) |
| `QR-34` | `API-18` (`submitReview`) | Create | `DB-13` `reviews` | Primary key (`reviewId`) |
| `QR-35` | `API-30` (Admin all Org reviews, cursor-paginated 20/page) | Read | `DB-13` `reviews` | Composite `(orgId ASC, createdAt DESC)` |
| `QR-36` | `API-30` (Admin reviews filtered by `queueId`) | Read | `DB-13` `reviews` | Composite `(orgId ASC, queueId ASC, createdAt DESC)` |
| `QR-37` | `API-30` (Admin reviews filtered by `rating`) | Read | `DB-13` `reviews` | Composite `(orgId ASC, rating ASC, createdAt DESC)` |
| `QR-38` | `API-30` (Admin reviews filtered by `queueId` + `rating`) | Read | `DB-13` `reviews` | Composite `(orgId ASC, queueId ASC, rating ASC, createdAt DESC)` |
| `QR-39` | `EV-02` (30-day deleted-Org review cleanup) | Read & delete | `DB-13` `reviews` | Single-field (`orgId`) |
| `QR-40` | `API-07`, `API-09`, `API-15`, `API-16` (rate-limit check & increment) | Read & write | `DB-14` `rateLimits` | Primary key (`{scopeId}_{action}`) |
| `QR-41` | `EV-02` (midnight stale rate-limit purge) | Read & delete | `DB-14` `rateLimits` | Single-field (`updatedAt`) |
| `QR-42` | `API-04`, `API-07`, `API-11`, `API-19`, `API-21` (`callNext`) | Read, create & post-commit update (`API-07`) | `DB-15` `idempotencyKeys` | Primary key (`{uid}_{requestId}`) |
| `QR-43` | `EV-02` (midnight expired idempotency-key purge) | Read & delete | `DB-15` `idempotencyKeys` | Single-field (`expiresAt`) |
| `QR-44` | `API-01` (`setCustomUserClaims`), `API-03` (`deleteUser`), Auth ID token verification | Read & write | `DB-16` `Firebase Auth users` | Managed Auth UID index |

### Derived API fields

| API field | Comes from |
|---|---|
| `API-01` `requiresTokenRefresh` | Computed in `Command API`: `true` when `DB-16` Custom Claim `role` was newly written, `false` on idempotent repeat |
| `API-03` `canceledTicketIds` | Array of `DB-10.ticketId` values transitioned to `"canceled"` during `API-03` |
| `API-06` `removedStaffCount`, `archivedQueueCount` | Count of `DB-04` docs deleted and `DB-07` docs archived during the `API-06` transaction |
| `API-07` `emailSent` | Initialized to `false` in `DB-15.responseSnapshot` at commit; updated post-commit on `DB-15` to `true` (`emailDeliveryStatus = "sent"`) only when `Email Dispatcher` (`EXT-03`) confirms SMTP `250 OK`. Never stored on `DB-05`; replays read `DB-15.responseSnapshot.emailSent` (`false` if no email, quota exhausted, pending, timed out, failed, or interrupted) |
| `API-15` `QueuePreview.waitingCount` | `size(DB-09.waitingTicketIds)` computed in `Command API` |
| `API-15` `QueuePreview.hasActiveTicket` | `DB-09.activeTicketStatus != null` computed in `Command API` |
| `API-15` `QueuePreview.existingTicketId` | First matching `DB-10.ticketId` from `QR-21` for `(callerUid, queueId)`, or `null` |
| `API-17` `cooldownUntil` | `DB-11.expiresAt` formatted as ISO 8601 UTC string |
| `API-20` `canceledTicketCount` | Count of `DB-10` Tickets transitioned to `"canceled"` in `closeCancel` (`0` for other actions) |
| `API-24` Live position, `peopleAhead`, Adaptive ETA | Computed on `Mobile App` from `DB-09.waitingTicketIds.indexOf(ticketId)`, `activeTicketStatus != null`, and `effectiveAvgServiceMinutes` (`AD-04`, `R-16`) |
| `API-28`, `API-30` `hasMore` | Querying `pageSize + 1` documents and checking whether an extra document exists |
| `API-29` Dashboard KPIs (Total Served, Avg Wait, Avg Service, Completion Rate, Missed %, Per-Queue Breakdown) | Aggregated on `Mobile App` by summing `DB-12` counters/totals across the requested date range (`AD-06`, `R-19`) |
| `API-31` `StartupConfig.*` | Fetched from `Firebase Remote Config` (`EXT-05`); not stored in `Cloud Firestore` |

## Transactions and concurrent changes

Firestore enforces a hard limit of **500 writes per transaction or batch**. Every single-ticket, queue-config, and organization transaction below touches fewer than 50 documents. Bulk operations that could touch more than 400 Tickets use a **two-phase atomic gate + 400-doc idempotent batches** with explicit server `Timestamp.now()`.

| Change | Must succeed together | When two happen at once |
|---|---|---|
| **Register / Update User Profile** (`API-01`, `API-02`) | Create/update `DB-01` and `DB-02` together so `hasFcmToken` always matches `fcmToken != null`; on `displayName` change mirror atomically onto `DB-04.displayName` (Staff) or active `DB-10.displayLabel` (`<= 3` docs for Customer) | Serializes on `DB-01`; last write wins cleanly on profile fields, while `API-01` with same `role` is idempotent and different `role` rejects with `role_immutable` |
| **Customer Join Queue** (`API-16`) | Increment `DB-14` rate limit; verify `DB-08` code active, `DB-11` cooldown expired, `DB-07` `open` & `< capacityCap`, and `QR-21` active limits; lock `DB-01.lastJoinAt`; increment `DB-07.lastSequenceNumber` & `countedSessionTickets`; create `DB-10` Ticket; append `ticketId` to `DB-09.waitingTicketIds` | Two joins on the same Queue serialize on `DB-07` (strictly sequential numbers, cap never breached); two simultaneous joins by the same Customer on different Queues serialize on `DB-01` (`lastJoinAt` lock) so the 2nd transaction observes the 1st Ticket in `QR-21`; duplicate join on same Queue returns `already_in_queue` with `existingTicketId` |
| **Add Walk-in Ticket** (`API-19`) | Verify `DB-15` `requestId` unused; verify `DB-07` `open` & `< capacityCap`; increment `DB-07.lastSequenceNumber` & `countedSessionTickets`; create `DB-10` Walk-in Ticket; append `ticketId` to `DB-09.waitingTicketIds`; write `DB-15` response snapshot | Serializes on `DB-07` alongside `API-16` joins; retry with same `requestId` returns cached `DB-15.responseSnapshot` |
| **Call Next / Recall** (`API-21`) | Verify `DB-15` `requestId` (for `callNext`); verify `DB-07.activeTicketId == null`; pop `DB-09.waitingTicketIds[0]` (or verify `DB-10` is `missed` in `currentSessionId` for `recall`); update `DB-10` (`called`, `calledAt`, `graceExpiresAt`, fresh `callNonce`); update `DB-07` & `DB-09` active slot; flip `approachingAlertSent` on newly eligible waiting Ticket (if any); decrement `DB-12.missedCount` on `recall`; write `DB-15` (for `callNext`); enqueue `EV-01` & dispatch `EV-04`/`EV-03` after commit | Two Staff taps serialize on `DB-07`; 1st wins, 2nd receives `active_slot_occupied` (or cached `DB-15` payload if same `requestId`). If `EV-01` enqueue fails after commit, `Command API` logs a `TR-23` alert; Staff manual `skip` and `EV-02` midnight reset remain safe fallbacks |
| **Start Serving vs. Customer Cancel vs. Auto-Skip** (`API-21`, `API-17`, `EV-01`) | Verify `DB-10.status == 'called'` (and matching `callNonce` in `EV-01`); update `DB-10` (`serving` / `canceled` / `missed`, clear `callNonce`); update `DB-07` & `DB-09`; on `canceled`/`missed` update `DB-12` (+ `DB-11` cooldown on `API-17`, + auto-close if `draining` queue hits 0 active) | Firestore serializes on `DB-10` & `DB-07`; whichever commits first wins. Losing `API-21`/`API-17` gets `invalid_ticket_state` (or `ticket_already_serving`); losing `EV-01` observes changed status/`callNonce` and returns `200` no-op (`AD-02`) |
| **Complete Serving Ticket** (`API-21`) vs. **Hourly Auto-Close** (`EV-02`) | Verify `DB-10.status == 'serving'`; set `completed` (or `completed_auto_closed`), timestamps, durations, `purgeAt`; clear `DB-07`/`DB-09` active slot; on manual `complete` update `DB-07.rollingValidServiceSeconds` & `effectiveAvgServiceMinutes` (and `DB-09`); increment `DB-12`; close `draining` Queue if last active | Serializes on `DB-10` & `DB-07`; first commit wins, losing caller observes terminal status (`invalid_ticket_state` or `EV-02` no-op) |
| **Create / Update / Rotate / Archive Queue** (`API-11`–`API-14`) | Lock `DB-03` (`activeQueueCount`, `activePrefixes`); verify caps & prefix uniqueness; create/swap/delete `DB-08` `queueCodes`; write `DB-07` & `DB-09`; on `API-14` remove `queueId` from `DB-04` & `DB-01` `assignedQueueIds`; write `DB-15` on `API-11` | Serializes on `DB-03` (caps/prefixes) and `DB-08` (global code uniqueness); code rotation atomically deletes old `DB-08` and creates new `DB-08` |
| **Staff Invite Create / Redeem / Revoke / Manage** (`API-07`–`API-10`) | On `API-07`: verify `DB-15` (`{uid}_{requestId}`), lock `DB-03` (`staffCount`) + `QR-08`, verify non-archived `DB-07`, create `DB-05` & `DB-06`, increment `DB-14` `{orgId}_inviteEmail` (resetting the 24h window if elapsed) iff `email != null` and active-window `count < 10`, and write `DB-15` (`emailSent: false`); run `EXT-03` strictly outside the transaction only when `emailDeliveryStatus == "pending"` and best-effort update `DB-15`. On `API-08`–`API-10`: update `DB-03`/`DB-05`/`DB-06`/`DB-04`/`DB-01` and mirror `assignedStaffUids` onto affected `DB-07` Queues (`<= 5`) | Serializes on `DB-03`, `DB-06`, `DB-14`, and `DB-15`; concurrent same-`requestId` `API-07` calls replay `DB-15` with zero extra invite, slot, quota charge, or send; concurrent redemptions of the same code see `DB-06` deleted and reject the 2nd caller with `invite_invalid_or_expired` |
| **Delete Organization** (`API-06`) | Verify all Org `DB-07` Queues are `closed`/`archived` with zero active Tickets; delete all `DB-04` (`<= 10`), revoke pending `DB-05` + delete `DB-06`, archive `DB-07` (`<= 5`) + delete `DB-08` & `DB-09`, clear `orgId`/`memberRole`/`assignedQueueIds` on affected `DB-01` (`<= 11`), set `DB-03.deletedAt` & `purgeChildrenAt` (~50 writes max, single transaction) | Serializes on `DB-03` and all Org `DB-07` Queues; any concurrent `open` or `joinQueue` aborts and retries against archived/deleted state |
| **Close & Cancel Remaining (`API-20`) & Midnight Reset (`EV-02`)** | *Phase 1 (atomic gate):* Lock `DB-07` (verify no `serving` Ticket on `API-20`; auto-close `serving` Ticket on `EV-02`), set `DB-07.status = 'closed'`, clear `DB-09.waitingTicketIds` & active slot (and cancel up to 400 Tickets inline if `<= 400`). *Phase 2 (if `> 400` Tickets):* Cancel remaining session Tickets from `QR-23` in 400-doc idempotent batches, incrementing `DB-12` per chunk | Phase 1 atomically closes `DB-07`, preventing any new joins; Phase 2 is idempotent on retries (`status != 'canceled'`) and safe if `EV-02` overlaps `API-20` |
| **Delete Account** (`API-03`) | *Phase 1 (atomic gate):* Verify `auth_time <= 300s`; for Admin reject if `DB-03.deletedAt == null`; for Staff delete `DB-04`, decrement `DB-03.staffCount`, remove `uid` from `DB-07.assignedStaffUids`; for Customer cancel active `DB-10` Tickets (`<= 3`), update `DB-07`/`DB-09`/`DB-12`; delete `DB-01` & `DB-02`. *Phase 2:* Anonymize historical `DB-10` Tickets via `QR-24` in 400-doc batches (`customerUid = null`, `displayLabel = "Deleted User"`). *Phase 3:* Delete `DB-16` Auth user | Phase 1 atomically removes active turns and profile; Phase 2 idempotently scrubs every remaining Ticket matching `customerUid == uid` before deleting Auth (`AD-13`) |
| **Submit Review** (`API-18`) | Verify `DB-10` ownership, `status == 'completed'`, `reviewed == false`, and `now <= completedAt + 24h`; set `DB-10.reviewed = true` and create `DB-13` Review | Serializes on `DB-10`; duplicate tap receives `review_already_submitted` |

## Data lifecycle

| Data | Kept for | Then | Linked rows |
|---|---|---|---|
| **User Account & Auth (`DB-01`, `DB-02`, `DB-16`)** | While account is active | Hard-deleted immediately on `API-03` (`TR-12`, within the `R-02` erasure ceiling) | Active Customer Tickets (`<= 3`) canceled; historical `DB-10` Tickets scrubbed to `customerUid = null`, `displayLabel = "Deleted User"`; Staff `DB-04` deleted & removed from `DB-07.assignedStaffUids`; Admin blocked until `API-06` |
| **Tickets (`DB-10`)** | 12 months (`365 days`) after `finalizedAt` (`TR-11`, `R-20`) | Hard-deleted in 400-doc batches by `EV-02` (`QR-26`) | `DB-13` Reviews remain intact (already zero-PII); `DB-12` aggregates remain intact until their own 12-month expiry |
| **Daily Queue Stats (`DB-12`)** | 12 months (`365 days`) after `dateCairo`, or 30 days after Org deletion | Hard-deleted in 400-doc batches by `EV-02` (`QR-32`, `QR-33`) | None |
| **Staff Invites (`DB-05`, `DB-06`)** | `DB-06` kept while `pending` & unexpired (≤ 7 days); `DB-05` kept 30 days after expiry, revocation, or redemption (`TR-11`) | `DB-06` hard-deleted on redeem/revoke/expiry; `DB-05` hard-deleted by `EV-02` (`QR-10`) | Active `DB-04` `staffMembers` unaffected |
| **Reviews (`DB-13`)** | While Organization is active (`PRD Information handled`) | Hard-deleted by `EV-02` (`QR-39`) 30 days after `DB-03.deletedAt` | Zero Customer PII stored; Customer deletion severs linkage via `DB-10` scrubbing without touching `DB-13` |
| **Organizations & Queues (`DB-03`, `DB-07`, `DB-08`, `DB-09`)** | While Organization is active | On `API-06`: `DB-08` & `DB-09` hard-deleted immediately; `DB-03` soft-deleted (`deletedAt` set); `DB-07` archived and purged by `EV-02` (`QR-17`) 30 days later; minimal `DB-03` stub retained for audit integrity | Historical `DB-10` Tickets keep denormalized `orgNameAr`/`orgNameEn`/`queueNameAr`/`queueNameEn` for 12 months (`R-20`) |
| **Rejoin Cooldowns (`DB-11`)** | Cooldown window (see `R-08`) | Hard-deleted nightly by `EV-02` once `expiresAt <= now` (`QR-28`) | None |
| **Rate Limits (`DB-14`) & Idempotency Keys (`DB-15`)** | 24 hours after last update (`DB-14`) or `createdAt` (`DB-15`, never extended by post-commit `updatedAt`) | Hard-deleted nightly by `EV-02` (`QR-41`, `QR-43`) | None |

## Other stores

| Store | Holds | Component | If lost |
|---|---|---|---|
| `Shared Preferences` (Android device) | Cached app language (`"ar"` or `"en"`) | `Mobile App` | Falls back to device OS locale (`R-22`) and re-syncs from `DB-01.language` once signed in |
| `Cloud Firestore` client offline cache | Read-only snapshot cache of subscribed docs | `Mobile App` | Re-populated automatically from `Cloud Firestore` upon reconnect (`TR-06`, `NFR-02`) |
| `Firebase Remote Config` | Startup maintenance banner and minimum Android `versionCode` (`API-31`) | `Mobile App` | Degrades to cached values or bundled safe defaults (`maintenance_enabled: false`, `min_supported_build_number: 1`) |
| `Google Cloud Tasks` (`europe-west3`) | Pending delayed `EV-01` Grace Timer callbacks (`AD-02`) | `Timer Worker` | `Called` Ticket stays `Called` until Staff manually taps `Start Serving`/`Skip` or `EV-02` midnight reset cancels it |
| `Google Cloud Secret Manager` | Single JSON secret per environment holding `Gmail SMTP` username & App Password (`AD-15`) | `Email Dispatcher` | Invite creation still commits to `DB-05`/`DB-06` and returns shareable `inviteCode` (`TR-08`) |
| `Firebase Hosting` (`Privacy Site`) | Static bilingual Privacy Policy HTML/CSS and `/q/*` app-download landing page (`AD-09`) | `Privacy Site` | Redeployed from `hosting/public/` in Git within minutes (`TR-21`) |

## Migrations

Greenfield v1 launch (`TR-13`): no existing database or legacy dataset exists. Collections in `Cloud Firestore` are created implicitly on first write; the initial deployment establishes the regional database, composite indexes, and `Access Rules` in the following order (executed identically on `dawr-staging` then `dawr-prod`):

| ID | Step | Existing data | Locks and risks | Undo | Deploy before or after |
|---|---|---|---|---|---|
| `MG-01` | Provision `Cloud Firestore` (Native mode) in `europe-west3` (`TR-20`) | None (greenfield) | Region cannot be changed after creation — double-check `europe-west3` before confirming | Delete and recreate empty Firebase project if wrong region | Before `MG-02` and first backend deploy |
| `MG-02` | Deploy `firebase/firestore.rules` (`Access Rules`, read-only isolation, write denial) and `firebase/firestore.indexes.json` (16 composite indexes: `QR-06`, `QR-08`, `QR-09`, `QR-13`–`QR-15`, `QR-21`–`QR-23`, `QR-25`, `QR-30`, `QR-31`, `QR-35`–`QR-38`) | None | Composite indexes build in seconds on an empty database; deploying rules before functions guarantees zero open write window | Revert rules/indexes via `firebase deploy --only firestore` (`TR-21`) | Before deploying Cloud Functions (`MG-03`) |
| `MG-03` | Deploy Cloud Functions 2nd Gen (`Command API`, `Timer Worker`, `Maintenance Scheduler`), enable `Cloud Tasks` queue `autoSkipGraceTimer`, and deploy 1 hourly `Cloud Scheduler` job (`Africa/Cairo`, `AD-03`) | None | Verify `Timer Worker` IAM invoker permissions on `staging` (`AD-02`) and Artifact Registry cleanup policy (`TR-20`) | Roll back previous function revision via Firebase CLI within `TR-21` | After `MG-02`, before distributing `Mobile App` APKs |
| `MG-04` | Publish initial `Firebase Remote Config` defaults (`API-31`) and `Firebase Hosting` `Privacy Site` (`/q/*` + Privacy Policy) | None | None | Roll back Hosting/Remote Config release in Firebase Console | Before `Mobile App` pilot APK distribution (`G-01`) |

**Future additive schema changes:** Add new fields with safe defaults in `Command API` before `Mobile App` reads them; never remove or rename a field until `min_supported_build_number` (`API-31`) blocks every APK build that reads it (`API.md` Versioning).

## Starting data

None — DAWR requires zero seed rows in `Cloud Firestore` before first use (`TR-13`). Organizations, Queues, and Users self-register live via `API-01`, `API-04`, and `API-11`. (`Firebase Remote Config` defaults are published in `MG-04` outside Firestore.)

## Backup and restore

Meets `TR-21` (pre-release backup snapshots and rollback target) and `NFR-08` (recovery time objective verified by a staging restore drill prior to Milestone 2) within the `TR-20` zero-cost constraint (`AD-10`):

- **Pre-release export (`Backup CLI`):** Before every production release (`TR-21`), a developer runs `scripts/backup/` using `firebase-admin` to export all 15 `Cloud Firestore` collections (`DB-01`–`DB-15`) into a single timestamped, password-encrypted off-cloud JSON archive (strictly gitignored, restricted to the two developers, and rotated/purged so deleted-user PII is not retained indefinitely).
- **Restore procedure (`NFR-08`):** `Backup CLI` restores collections from the encrypted JSON archive in 400-doc batches preserving exact document IDs and native `Timestamp` types; `Firebase Auth` (`DB-16`) accounts and Custom Claims are not overwritten unless explicitly targeted during a full disaster drill.
- **Verification:** Timed full export-and-restore drill executed on `dawr-staging` before `G-02` (`NFR-08`), confirming restored data passes `Access Rules` and `Command API` smoke tests within the `NFR-08` RTO.

## Coverage

Every P0 and P1 `TR` from [TRD.md](TRD.md) requiring stored data:

| TR | Served by | State |
|---|---|---|
| `TR-01` | `DB-01`, `DB-03`, `DB-04`, `DB-05`, `DB-06`, `DB-07`, `DB-16`, `DR-01`–`DR-07`, `DR-13`, `DR-20` | Met |
| `TR-02` | `DB-07`, `DB-08`, `DR-08`, `QR-18` | Met |
| `TR-03` | `DB-01`, `DB-07`, `DB-09`, `DB-10`, `DB-11`, `DB-15`, `DR-09`–`DR-14`, Transactions | Met |
| `TR-04` | `DB-07`, `DB-09`, `DB-10`, `DB-12`, `DR-12`, `QR-19`, `QR-20`, `QR-29` | Met |
| `TR-05` | `DB-07`, `DB-09`, `DB-10`, `DB-12`, `DR-13`, `DR-15`, `QR-16`, `QR-23`, `QR-25`, `QR-29` | Met |
| `TR-06` | `DB-01`, `DB-03`, `DB-04`, `DB-05`, `DB-07`, `DB-09`, `DB-10`, `QR-01`, `QR-03`, `QR-06`, `QR-08`, `QR-13`–`QR-15`, `QR-19`, `QR-21`, `QR-23` | Met |
| `TR-07` | `DB-07` (`rollingValidServiceSeconds`, `effectiveAvgServiceMinutes`), `DB-09`, `DB-10` (raw timestamps), `DR-15` | Met |
| `TR-08` | `DB-05`, `DB-06` (persisted independently of SMTP delivery outcome) | Met |
| `TR-09` | `DB-01` (`language`, `hasFcmToken`), `DB-02` (`fcmToken`), `DB-10` (`approachingAlertSent`), `DR-16`, `QR-02` | Met |
| `TR-10` | `DB-07` (`qrUrl`), `DB-10`, `DB-12`, `DB-13`, `DR-17`, `DR-18`, `QR-22`, `QR-29`–`QR-31`, `QR-34`–`QR-38` | Met |
| `TR-11` | `DB-05` (`purgeAt`), `DB-10` (`purgeAt`), `DB-12` (`purgeAt`), `QR-09`, `QR-10`, `QR-26`, `QR-32`, Data lifecycle | Met |
| `TR-12` | `DB-01`, `DB-02`, `DB-03`, `DB-04`, `DB-07`, `DB-08`, `DB-09`, `DB-10`, `DB-13`, `DB-16`, `DR-19`, Data lifecycle | Met |
| `TR-13` | `MG-01`–`MG-04`, Starting data (greenfield v1, zero legacy import) | Met |
| `TR-14` | `DB-02`, `DB-09`, `DB-10`, `DB-13`, `DB-16`, `DR-20` | Met |
| `TR-15` | `DB-14`, `DR-21`, `QR-40`, `QR-41` | Met |
| `TR-18` | `DB-01` (`language`), `DB-03`, `DB-07`, `DB-09`, `DB-10` (bilingual `nameAr`/`nameEn`), `Shared Preferences` | Met |

Requirements needing no stored database schema:

| TR | Why it needs no stored data |
|---|---|
| `TR-16` | Static Privacy Policy on `Firebase Hosting` and Play Integrity `App Check` attestation ([ARCHITECTURE.md](ARCHITECTURE.md), [SECURITY.md](SECURITY.md)) |
| `TR-17` | Flutter Android compatibility and responsive phone/tablet layout (`ARCHITECTURE.md`) |
| `TR-19` | On-device WCAG AA contrast, font scaling, and accessible status indicators (`ARCHITECTURE.md`) |
| `TR-20` | Region co-location, Artifact Registry cleanup policy, and GCP billing alerts (`ARCHITECTURE.md`, [GIT_WORKFLOW.md](GIT_WORKFLOW.md)) |
| `TR-21` | Release rollback workflow and pre-release `Backup CLI` operational procedure ([GIT_WORKFLOW.md](GIT_WORKFLOW.md), Backup and restore) |
| `TR-22` | Startup maintenance and minimum-version parameters stored in `Firebase Remote Config` (`Other stores`, `AD-09`) |
| `TR-23` | Cloud Monitoring and Crashlytics developer alerting (`ARCHITECTURE.md`) |

## Open questions

None — all v1 database decisions are settled (rate-limit ceilings finalized in [SECURITY.md](SECURITY.md)); nothing blocks the build.

## Removed tables and columns

None — initial version 1.0.

## Related documents

- [PRD.md](PRD.md)
- [TRD.md](TRD.md)
- [ARCHITECTURE.md](ARCHITECTURE.md)
- [API.md](API.md)
- [SECURITY.md](SECURITY.md)
- [GIT_WORKFLOW.md](GIT_WORKFLOW.md)

*(No `DOCKER.md` is planned: DAWR runs on serverless Firebase services and the local Firebase Emulator Suite.)*

## Change log

| Version | Date | Change |
|---|---|---|
| 1.0 | 2026-12-17 | Initial full database design created from PRD.md, TRD.md v1.0, ARCHITECTURE.md v1.0, and API.md v1.1 following two-round database interview |
| 1.1 | 2026-12-17 | Aligned with `SECURITY.md` v1.0 & `API.md` v1.2: generalized `DB-14` (`scopeId`, added `'inviteEmail'` 10/24h per-Org cap, settled `DR-21` limits), noted `DB-12` empty-day `resource == null` rule, and linked `SECURITY.md` |
| 1.2 | 2026-12-19 | Aligned `DB-15` (`idempotencyKeys`), `DB-14`, `QR-42`, `Derived API fields` (`emailSent`), and `Transactions and concurrent changes` with `API.md` v1.3 (GitHub `#36` under `SPEC-2.1`) two-phase `API-07` invite creation and post-commit email delivery replay semantics |
