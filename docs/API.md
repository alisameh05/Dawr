# API: DAWR (دور)

**Status:** Approved · **Version:** 1.3 · **Date:** 2026-12-19 · **Owner:** Engineering Lead (Ali) · **Source:** [PRD.md](PRD.md), [TRD.md](TRD.md) version 1.0, [ARCHITECTURE.md](ARCHITECTURE.md) version 1.1

## API summary

DAWR uses a **CQRS-lite** interface style (`AD-01`):

- **Mutations and code lookup (`Command API`):** Firebase Callable Cloud Functions (2nd Gen, `onCall`) over HTTPS in `europe-west3` (`TR-20`), invoked by `Mobile App` via the FlutterFire `cloud_functions` SDK.
- **Live subscriptions and read queries (`Access Rules`):** Direct read-only `Cloud Firestore` real-time snapshots and cursor-paginated queries from `Mobile App`; all direct client writes are denied (`AD-01`).
- **Startup configuration (`Firebase Remote Config`):** Lightweight launch-time parameter fetch by `Mobile App` (`AD-09`, `TR-22`).
- **Asynchronous backend callbacks and outbound delivery:** `Cloud Tasks` → `Timer Worker` (`AD-02`), `Cloud Scheduler` → `Maintenance Scheduler` (`AD-03`), `Notification Dispatcher` → `FCM` (`AD-07`), and `Email Dispatcher` → `Gmail SMTP` (`AD-07`).

**Callers:** `Mobile App` (Android clients in `Customer`, `Organization Staff`, or `Organization Admin` roles), plus internal Google Cloud infrastructure (`Cloud Tasks` and `Cloud Scheduler`).

| Environment | Base URL |
|---|---|
| Local Emulator | Callable: `http://127.0.0.1:5001/dawr-staging/europe-west3` · Firestore: `127.0.0.1:8080` · QR Hosting: `http://127.0.0.1:5000/q/{fallbackCode}` |
| `staging` | Callable: `https://europe-west3-dawr-staging.cloudfunctions.net` · Firestore: `dawr-staging` (`europe-west3`) · QR Hosting: `https://dawr-staging.web.app/q/{fallbackCode}` |
| `prod` | Callable: `https://europe-west3-dawr-prod.cloudfunctions.net` · Firestore: `dawr-prod` (`europe-west3`) · QR Hosting: `https://dawr-prod.web.app/q/{fallbackCode}` |

> **Static QR fallback route:** `Privacy Site` (`Firebase Hosting`) serves a static bilingual app-download page at `/q/*` so visitors scanning a printed poster with a native phone camera before installing DAWR receive installation guidance without backend logic or cookies.

## Conventions

| Subject | Rule |
|---|---|
| **Callable & field naming** | Verb-noun `camelCase` Callable names (e.g., `joinQueue`, `advanceTicket`) and `camelCase` JSON fields. **Reason:** Idiomatic for TypeScript Cloud Functions, Dart/Flutter models, and Firestore documents. *Rejected:* Domain-prefixed or `v1_` `snake_case` names requiring client/server field mapping. |
| **Granularity** | Moderately grouped Callables (`transitionQueueStatus`, `advanceTicket`, `manageStaffMember`) alongside dedicated Callables for core flows. **Reason:** Shares warm Cloud Run containers across consecutive Staff taps (`Goals: Turn-calling speed`) and lowers Artifact Registry image count (`TR-20`). *Rejected:* 1:1 flat functions (more cold starts between taps) and coarse domain routers (weaker per-operation schemas and metrics). |
| **Wire format & encoding** | UTF-8 JSON for all Callables, Cloud Tasks, and FCM payloads. Server trims leading and trailing whitespace on all user-entered strings and uppercases `fallbackCode`, `inviteCode`, and `prefix` before validation. |
| **Dates & time zones** | ISO 8601 UTC strings (`YYYY-MM-DDTHH:mm:ssZ`, e.g., `"2026-12-17T14:30:00Z"`) in Callable JSON, Cloud Tasks, and FCM payloads; `"YYYY-MM-DD"` calendar strings in `Africa/Cairo` for daily analytics keys (`AD-06`); native Firestore `Timestamp` fields on Firestore read views (`API-22`–`API-30`). **Reason:** Unambiguous timezone representation and readable logs. *Rejected:* Unix epoch milliseconds everywhere. |
| **IDs & codes** | Opaque Firestore auto-IDs (20-char alphanumeric) for `orgId`, `queueId`, `ticketId`, `sessionId`, `reviewId`, `inviteId`; Firebase Auth `uid` for users; UUID v4 (36-char lowercase) for `requestId` and `callNonce`; Staff `inviteCode` is **8** uppercase characters from `A–Z` without `I` and `O`, plus `2–9` (`A-HJ-NP-Z2-9`, 32 chars); Queue `fallbackCode` is **6** uppercase characters from the same alphabet, except it also excludes `L` (`A-HJKMNP-Z2-9`, 31 chars, per `R-06`), keeping the two lengths visually distinct. |
| **QR code payload** | Permanent HTTPS Hosting URL embedding the Queue's `fallbackCode`: `https://<host>/q/<fallbackCode>` (`R-06`). **Reason:** One unified lookup/rotation key and native-camera download fallback. *Rejected:* Separate 16-char opaque `qrToken` (dual lookup keys) and custom `dawr://` URI (dead end for native cameras). |
| **Pagination** | Firestore cursor-based pagination (`startAfterDocument`, **20** items per page, sorted newest first) on unbounded historical lists (`API-28`, `API-30`). Active bounded views (`API-23`, `API-25`, `API-26`, `API-27`, `API-29`) are unpaginated. **Reason:** Avoids offset read waste under `TR-20`. *Rejected:* Hard-capped unpaginated lists. |
| **Filtering & sorting** | Filtering and sorting are explicit named query parameters on read operations (`API-28`, `API-29`, `API-30`); arbitrary ad-hoc query fields are not supported in v1. |
| **Empty & null values** | Response payloads always include nullable fields explicitly set to `null` (never omitted inconsistently); empty collections return `[]`. On partial-update Callables (`API-02`, `API-05`, `API-12`), omitting an optional field leaves it unchanged, whereas passing explicit `null` clears nullable fields (`fcmToken`, `capacityCap`, `nameAr`, `nameEn`). |
| **Bilingual names** | `Organization` and `QueueConfig` accept `nameAr` and `nameEn`; at least one must be non-null (`R-03`, `R-05`). Clients display the name matching the user's selected language and fall back to the other filled language (`R-22`, `TR-18`). |

## Access

`Mobile App` authenticates via `Firebase Auth` (`EXT-01`). The FlutterFire SDK automatically attaches the signed Firebase Auth ID token (`Authorization: Bearer <idToken>`) and, once enabled, the Play Integrity `Firebase App Check` token (`X-Firebase-AppCheck`, `EXT-04`) to every Callable and Firestore request.

- **Immutable role claim (`AD-05`):** `API-01` (`registerUser`) sets `{ "role": "customer" | "service_provider" }` in Firebase Auth Custom Claims. Immediately after `API-01` succeeds, `Mobile App` **must** call `currentUser.getIdToken(true)` to refresh the ID token before invoking role-gated operations or opening Firestore listeners.
- **Instant Staff revocation (`AD-05`):** Organization membership, `Admin`/`Staff` sub-role, and `assignedQueueIds` are checked live in `Cloud Firestore` on every Provider Callable and `Access Rules` read—never cached in Auth Custom Claims.
- **App Check rollout (`TR-16`, `AD-14`):** Callables run with `enforceAppCheck: false` (monitor mode) in Milestone 1 and `enforceAppCheck: true` in Milestone 2.
- **Refused callers:** Missing/expired Auth tokens receive `unauthenticated`; failed App Check receives `app_check_failed` (`permission-denied`); wrong role or revoked Org/Queue access receives `forbidden_role` or `forbidden_org_access` (`permission-denied`). Security threat analysis and role-enforcement rules live in [SECURITY.md](SECURITY.md).

| Caller | May call | Limits |
|---|---|---|
| **Unauthenticated client** | `API-31` (`fetchStartupConfig` via Remote Config) only | Remote Config fetch interval (15 min `prod`, 5 min `staging`) |
| **Signed-in user (pre-role)** | `API-01`, `API-31` | Standard Firebase Auth quotas |
| **Customer** (`role == "customer"`) | `API-02`, `API-03`, `API-15`, `API-16`, `API-17`, `API-18`, `API-22`, `API-23`, `API-24`, `API-28`, `API-31` | Rate limit on `API-15`, `API-16` (see `TR-15`); active Ticket limits and rejoin cooldown (see `R-08`, `R-10`) |
| **Organization Staff** (`role == "service_provider"`, member role `staff`) | `API-02`, `API-03`, `API-09` *(pre-Org only)*, `API-19`, `API-20`, `API-21`, `API-22`, `API-24`, `API-25`, `API-27`, `API-29` *(Today, assigned Queues only)*, `API-31` | Assigned Queues only (`R-04`); rate limit on `API-09` (5 / 60s per `uid`); verified email required for `API-09`; single Organization in v1 |
| **Organization Admin** (`role == "service_provider"`, member role `admin`) | All Staff operations (across all Org Queues) plus `API-04` *(pre-Org only)*, `API-05`, `API-06`, `API-07`, `API-08`, `API-10`, `API-11`, `API-12`, `API-13`, `API-14`, `API-26`, `API-29` *(full ranges)*, `API-30` | Organization Queue and Staff caps (see `R-04`); verified email required for `API-04`; max 10 outbound invite emails / 24h per Org (`API-07`); single Organization in v1 |
| **Cloud Tasks / Cloud Scheduler (IAM)** | `EV-01` (`Timer Worker`), `EV-02` (`Maintenance Scheduler`) | Google Cloud IAM service-account OIDC token only; public unauthenticated HTTP access denied |

## Errors

All `Command API` Callables report failures by throwing a Firebase `HttpsError` with a canonical gRPC status code (`FirebaseFunctionsException.code` in Flutter), a short developer-facing English `message` for logs, and a structured `details` object ([ErrorDetails](#errordetails)). **Reason:** Keeps success payloads clean and integrates natively with FlutterFire exceptions and Cloud Monitoring. *Rejected:* `200 OK` `{ ok: false }` envelopes and server-localized user strings.

`Mobile App` **must** map `details.errorCode` (interpolating `details.params`) to localized Arabic/English UI copy (`R-22`), never displaying raw `message` strings to end users.

Example `HttpsError` payload (received via `FirebaseFunctionsException` on `API-16`):

```json
{
  "code": "failed-precondition",
  "message": "Customer is within the self-cancel rejoin cooldown window.",
  "details": {
    "errorCode": "rejoin_cooldown_active",
    "params": {
      "retryAfterSeconds": 240
    }
  }
}
```

| Code (`details.errorCode`) | gRPC status (`HttpsError.code`) | Meaning | Retry? |
|---|---|---|---|
| `unauthenticated` *(shared)* | `unauthenticated` | Missing, expired, or invalid Firebase Auth ID token | After token refresh / sign-in |
| `app_check_failed` *(shared)* | `permission-denied` | Play Integrity App Check attestation missing or invalid (`TR-16`, `AD-14`) | No (supported GMS build required) |
| `forbidden_role` *(shared)* | `permission-denied` | Account's immutable role claim is not permitted for this operation (`TR-01`) | No |
| `forbidden_org_access` *(shared)* | `permission-denied` | Caller is not an Admin or assigned Staff for the target Org/Queue (`AD-05`) | No |
| `invalid_input` *(shared)* | `invalid-argument` | Request field missing, wrong type, or violates field limits (`params.field`) | No |
| `not_found` *(shared)* | `not-found` | Target resource ID does not exist | No |
| `conflict_retry` *(shared)* | `aborted` | Firestore transaction aborted due to concurrent contention | Yes (exponential backoff) |
| `internal_error` *(shared)* | `internal` | Unexpected server error | Yes (safe only if idempotent) |
| `service_unavailable` *(shared)* | `unavailable` | Transient backend or network unavailability | Yes (backoff once online) |
| `rate_limited` | `resource-exhausted` | Per-`uid` fixed-window limit exceeded (`params.retryAfterSeconds`) (`TR-15`) | After `retryAfterSeconds` |
| `role_immutable` | `failed-precondition` | Account already registered with a different role (`R-01`) | No |
| `reauth_required` | `failed-precondition` | Firebase Auth `auth_time` is older than 300 seconds (`R-02`, `TR-12`, `API-03`, `API-06`) | After client re-authentication |
| `email_not_verified` | `failed-precondition` | Service Provider Email + Password account has not verified its email address (`API-04`, `API-09`, `SECURITY.md` `SC-01`) | After email verification & token refresh |
| `org_must_be_deleted` | `failed-precondition` | Org Admin must delete their Organization before deleting their account (`TR-12`) | After `API-06` |
| `already_in_organization` | `failed-precondition` | Service Provider already belongs to an Organization (single-Org v1 rule) | No |
| `queues_not_closed` | `failed-precondition` | One or more target Queues are not `Closed` with zero active Tickets (`R-05`, `TR-12`) | After closing Queues |
| `staff_cap_reached` | `failed-precondition` | Organization has reached its maximum Staff count (`R-04`) | No |
| `invite_invalid_or_expired` | `not-found` | Staff invite code does not exist, was already used, was revoked, or expired (`R-04`) | No |
| `customer_cannot_redeem_invite` | `permission-denied` | Customer account attempted to redeem a Staff invite (`R-01`) | No |
| `queue_cap_reached` | `failed-precondition` | Organization has reached its maximum active Queue count (`R-04`) | No |
| `prefix_already_used` | `already-exists` | Ticket prefix is already assigned to another active Queue in the Organization (`R-05`) | No |
| `prefix_locked_while_open` | `failed-precondition` | Queue `prefix` may only be changed while Queue status is `Closed` | After closing Queue |
| `queue_code_invalid` | `not-found` | Queue code is invalid, rotated, or Queue is archived/deleted (`TR-02`, `R-08`) | No |
| `queue_paused` | `failed-precondition` | Queue is `Paused` and rejecting new Tickets (`R-08`, `R-11`) | When Queue resumes |
| `queue_closed` | `failed-precondition` | Queue is `Draining`, `Closed`, or `Archived` (`R-08`, `R-11`) | When Queue opens |
| `queue_capacity_reached` | `failed-precondition` | Queue reached its `capacityCap` for non-canceled session Tickets (`R-08`, `R-11`) | No |
| `already_in_queue` | `already-exists` | Customer already holds an active Ticket in this Queue (`params.existingTicketId`) (`R-08`) | No (open `existingTicketId`) |
| `active_ticket_limit_reached` | `failed-precondition` | Customer already holds the maximum concurrent active Tickets (`R-08`) | After leaving another Queue |
| `rejoin_cooldown_active` | `failed-precondition` | Customer recently self-canceled in this Queue (`params.retryAfterSeconds`) (`R-08`) | After `retryAfterSeconds` |
| `ticket_already_serving` | `failed-precondition` | Customer cannot leave Queue once Ticket status is `Serving` (`R-10`) | No |
| `invalid_ticket_state` | `failed-precondition` | Ticket is not in a valid state for the requested action (`TR-03`) | No (refresh snapshot) |
| `review_already_submitted` | `already-exists` | Ticket already has a submitted Review (`R-21`) | No |
| `review_window_expired` | `failed-precondition` | Post-completion review eligibility window has elapsed (`R-21`) | No |
| `invalid_queue_transition` | `failed-precondition` | Requested Queue status transition is not valid from current status (`R-14`) | No (refresh snapshot) |
| `serving_ticket_active` | `failed-precondition` | Cannot `closeCancel` while a Ticket is `Serving`; complete it first (`R-14`) | After completing Ticket |
| `queue_empty` | `failed-precondition` | No `Waiting` Tickets exist to call (`R-12`) | No |
| `active_slot_occupied` | `failed-precondition` | Another Ticket is currently `Called` or `Serving` in this Queue (`R-12`, `R-15`) | After resolving active Ticket |
| `recall_session_closed` | `failed-precondition` | Missed Ticket is from a prior session or Queue is no longer `Open`/`Draining` (`R-15`) | No |

## Reliability

- **Repeated requests & idempotency (`TR-03`):**
  - *State-based idempotency:* `registerUser` (same role returns existing profile), `updateUserProfile`, `updateOrganization`, `updateQueueConfig`, `archiveQueue`, `revokeStaffInvite`, `joinQueue` (returns `already_in_queue` with `existingTicketId`), `cancelTicket`, `submitReview` (returns `review_already_submitted`), and targeted ticket transitions (`startServing`, `complete`, `skip`, `recall`) enforce current state inside atomic Firestore transactions.
  - *Client `requestId` deduplication:* Non-idempotent creation and advance commands (`API-04`, `API-07`, `API-11`, `API-19`, `API-21` with `action: "callNext"`) require a client-generated UUID v4 `requestId`. The server records `idempotencyKeys/{uid}_{requestId}` (`DB-15`) and the committed `responseSnapshot` inside the same Firestore transaction (`expiresAt = createdAt + 24 hours`, purged nightly by `EV-02` once `expiresAt <= now`); retrying with the same `requestId` after a dropped 4G response returns the persisted `responseSnapshot` without duplicating domain writes. Prefixing the key with `uid` enforces caller isolation, and replays still re-check live caller authorization (`AD-05`). For `API-07`, retries also verify `operation == "createStaffInvite"` and matching `orgId`, rejecting mismatched reuse with `invalid_input`.
  - *Two-phase post-commit email outcome (`API-07` `createStaffInvite`):* Because external `Gmail SMTP` (`EXT-03`) must run strictly outside Firestore transactions (so transaction contention retries never send duplicate emails and external timeouts never roll back committed invites per `TR-08` and `AD-07`), `API-07` commits `DB-05`, `DB-06`, optional `DB-14` email quota reservation, and `DB-15` with `responseSnapshot: { invite, emailSent: false }` and initial `emailDeliveryStatus` (`"not_requested"`, `"quota_exhausted"`, or `"pending"`). Only the single winning invocation whose transaction set `"pending"` invokes `EXT-03` once post-commit and best-effort updates `DB-15` (`emailDeliveryStatus` → `"sent"`, `"timed_out"`, or `"failed"`, setting `responseSnapshot.emailSent = true` only on confirmed SMTP `250 OK`). Retries never call `EXT-03`, never charge `DB-14` again, and never infer `emailSent: true` from an in-progress, failed, timed-out, or interrupted state.
  - *Client rule:* Generate one UUID v4 `requestId` per user tap and reuse it across automatic/manual retries of that same tap; generate a fresh `requestId` for a new user action.
- **Concurrent changes (`TR-03`, `AD-01`):** Every mutation runs inside a single `Cloud Firestore` ACID transaction. `API-21` (`action: "callNext"`) atomically pops the earliest `Waiting` Ticket; all other ticket mutations target an explicit `ticketId` and reject with `invalid_ticket_state` if a competing action (e.g., Customer cancel vs. Staff `startServing`, or Auto-Skip vs. `startServing`) committed first. Both clients converge via live snapshots (see `NFR-02`).
- **Rate limits (`TR-15`, `AD-08`, [SECURITY.md](SECURITY.md) `SC-11`):** Fixed windows keyed in Firestore (`DB-14`):
  - `API-15` (`lookupQueue`): **10 attempts per 60 seconds** per `uid`
  - `API-16` (`joinQueue`): **5 attempts per 60 seconds** per `uid`
  - `API-09` (`redeemStaffInvite`): **5 attempts per 60 seconds** per `uid`
  - `API-07` (`createStaffInvite` outbound email): **10 emails per 24 hours** per `orgId` (fixed window `windowStart` resets to `now` when `windowStart + 24h <= now`). Reserved atomically inside the `API-07` creation transaction only on first execution when `email != null` and active-window `count < 10`; never charged again on `requestId` replay. When already exhausted within the active 24h window (`count >= 10`), invite creation still succeeds and returns the shareable `inviteCode` with `emailSent: false` (`TR-08`) without calling `EXT-03`.
  - Exceeding `API-15`, `API-16`, or `API-09` throws `rate_limited` (`resource-exhausted`) with `details.params.retryAfterSeconds`. Clients must disable submit and display a countdown until `retryAfterSeconds` elapses.
- **Timeouts:**
  - `Mobile App` Callable SDK timeouts: **15 seconds** default; **30 seconds** for `API-03` (`deleteAccount`) and `API-07` (`createStaffInvite`).
  - `Email Dispatcher` (`EXT-03`): **10 seconds** SMTP connection/send timeout; failure never rolls back `API-07` (`TR-08`).
  - `Timer Worker` (`EV-01`): **60 seconds** Cloud Tasks dispatch deadline; **5** max attempts; **5s–30s** exponential backoff (`maxDoublings: 2`).
  - `Firebase Remote Config` (`API-31`): **10 seconds** fetch timeout; falls back to cached/default values if offline (`TR-22`).
- **Offline behavior (`TR-06`, `AD-12`):** `Mobile App` disables all `Command API` mutations while offline and must never queue offline Callable writes for background replay; read subscriptions continue serving cached snapshots and auto-resync on reconnect (see `NFR-02`).

## Operations

| ID | Method and path | Purpose | Component | Callers | Serves |
|---|---|---|---|---|---|
| API-01 | `callable registerUser` | Set immutable Auth role claim and create UserAccount | `Command API` | Signed-in user (pre-role) | TR-01, TR-18 |
| API-02 | `callable updateUserProfile` | Update display name, language, and/or FCM token | `Command API` | Customer, Staff, Admin | TR-09, TR-18 |
| API-03 | `callable deleteAccount` | Synchronously cancel active turns, anonymize history, erase PII & Auth user | `Command API` | Customer, Staff, Admin | TR-12, TR-14 |
| API-04 | `callable createOrganization` | Create Organization and assign caller as Admin | `Command API` | Service Provider (pre-Org) | TR-01, TR-18 |
| API-05 | `callable updateOrganization` | Edit Organization bilingual names and category | `Command API` | Admin | TR-01, TR-18 |
| API-06 | `callable deleteOrganization` | Soft-delete Organization when all Queues are Closed/Archived | `Command API` | Admin | TR-12 |
| API-07 | `callable createStaffInvite` | Create single-use expiring Staff invite and send best-effort email | `Command API` | Admin | TR-01, TR-08 |
| API-08 | `callable revokeStaffInvite` | Revoke an unredeemed Staff invite | `Command API` | Admin | TR-01 |
| API-09 | `callable redeemStaffInvite` | Redeem Staff invite code to join Organization and assigned Queues | `Command API` | Service Provider (pre-Org) | TR-01, TR-15 |
| API-10 | `callable manageStaffMember` | Reassign Staff Queues or remove Staff from Organization | `Command API` | Admin | TR-01 |
| API-11 | `callable createQueue` | Create Queue, initial projection, Fallback Queue Code, and QR URL | `Command API` | Admin | TR-01, TR-02, TR-18 |
| API-12 | `callable updateQueueConfig` | Update Queue configuration rules | `Command API` | Admin | TR-01, TR-03, TR-18 |
| API-13 | `callable regenerateQueueCode` | Rotate Fallback Queue Code and QR URL immediately | `Command API` | Admin | TR-02 |
| API-14 | `callable archiveQueue` | Archive a Closed Queue and invalidate its code | `Command API` | Admin | TR-01, TR-02 |
| API-15 | `callable lookupQueue` | Validate QR URL or Fallback Queue Code and return join preview | `Command API` | Customer | TR-02, TR-15, TR-18 |
| API-16 | `callable joinQueue` | Atomically issue next sequential Waiting Ticket for Customer | `Command API` | Customer | TR-02, TR-03, TR-15 |
| API-17 | `callable cancelTicket` | Customer self-cancels own Waiting or Called Ticket | `Command API` | Customer | TR-03, TR-09 |
| API-18 | `callable submitReview` | Submit one-time immutable private review for Completed Ticket (P1) | `Command API` | Customer | TR-10, TR-14 |
| API-19 | `callable addWalkInTicket` | Staff/Admin issues Walk-in Ticket in the same sequential Queue | `Command API` | Staff, Admin | TR-03 |
| API-20 | `callable transitionQueueStatus` | Open, pause, resume, close-drain, or close-cancel a Queue | `Command API` | Staff, Admin | TR-01, TR-03, TR-09 |
| API-21 | `callable advanceTicket` | Call next, start serving, complete, skip, or recall (P1) a Ticket | `Command API` | Staff, Admin | TR-01, TR-03, TR-04, TR-07, TR-09, TR-10 |
| API-22 | `snapshot watchUserProfile` | Subscribe to caller's own UserAccount document | `Access Rules` | Customer, Staff, Admin | TR-01, TR-14, TR-18 |
| API-23 | `snapshot watchCustomerActiveTickets` | Subscribe to Customer's active Tickets | `Access Rules` | Customer | TR-06 |
| API-24 | `snapshot watchPublicQueueProjection` | Subscribe to zero-PII live Queue status, order, and Adaptive ETA | `Access Rules` | Customer, Staff, Admin | TR-06, TR-07, TR-14, TR-18 |
| API-25 | `snapshot watchOrganizationAndQueues` | Subscribe to own Organization and accessible QueueConfig list | `Access Rules` | Staff, Admin | TR-01, TR-06, TR-14 |
| API-26 | `snapshot watchOrganizationTeam` | Subscribe to Organization StaffMembers and pending StaffInvites | `Access Rules` | Admin | TR-01, TR-06, TR-14 |
| API-27 | `snapshot watchActiveSessionTickets` | Subscribe to current session Tickets for an assigned Queue (no email PII) | `Access Rules` | Staff, Admin | TR-06, TR-14 |
| API-28 | `query listCustomerTicketHistory` | Cursor-paginated finalized Tickets for Customer within retention window (P1) | `Access Rules` | Customer | TR-10, TR-11 |
| API-29 | `query queryDailyQueueStats` | Read pre-aggregated daily Queue stats by date range and Queue (P1) | `Access Rules` | Staff (Today), Admin | TR-10 |
| API-30 | `query listOrganizationReviews` | Cursor-paginated private Organization Reviews (P1) | `Access Rules` | Admin | TR-10, TR-14 |
| API-31 | `remoteConfig fetchStartupConfig` | Fetch maintenance banner and minimum APK build gate on launch | `Mobile App` | All clients | TR-22 |

## Operation details

### Command API

All `Command API` operations accept an authenticated Firebase Callable JSON object (`request.data`) and return a JSON object. Shared error codes (`unauthenticated`, `app_check_failed`, `forbidden_role`, `forbidden_org_access`, `invalid_input`, `not_found`, `conflict_retry`, `internal_error`, `service_unavailable`) apply to every Callable unless narrowed below.

---

#### API-01: Register user account and immutable role

`callable registerUser`

| Field | In | Type | Required | Limits and meaning |
|---|---|---|---|---|
| `role` | data | string | yes | `"customer"` or `"service_provider"` (`R-01`); immutable once set |
| `displayName` | data | string | yes | Trimmed length per `R-01` |
| `language` | data | string | yes | `"ar"` or `"en"` (`R-22`) |
| `fcmToken` | data | string or null | no | Current Android FCM registration token (max 4096 chars), or `null` |

- **Returns:** `{ "user": UserAccount, "requiresTokenRefresh": boolean }` ([UserAccount](#useraccount); `requiresTokenRefresh` is `true` when claims were newly written, `false` on idempotent repeat with same `role`).
- **Errors:** `role_immutable`, and the shared ones (`unauthenticated`, `app_check_failed`, `invalid_input`, `conflict_retry`, `internal_error`, `service_unavailable`).
- **Side effects:** Sets `Firebase Auth` Custom Claim `{ "role": role }` (`AD-05`) and creates `UserAccount` in `Cloud Firestore`. Client must immediately call `getIdToken(true)`.

Request `data`:

```json
{
  "role": "customer",
  "displayName": "Nour Hassan",
  "language": "ar",
  "fcmToken": "fcm_tok_example_9a8b7c"
}
```

Response:

```json
{
  "user": {
    "uid": "usr_01a2b3c4d5e6f7g8h9i0",
    "role": "customer",
    "displayName": "Nour Hassan",
    "language": "ar",
    "orgId": null,
    "memberRole": null,
    "assignedQueueIds": [],
    "hasFcmToken": true,
    "createdAt": "2026-12-17T08:00:00Z",
    "updatedAt": "2026-12-17T08:00:00Z"
  },
  "requiresTokenRefresh": true
}
```

---

#### API-02: Update user profile

`callable updateUserProfile`

| Field | In | Type | Required | Limits and meaning |
|---|---|---|---|---|
| `displayName` | data | string | no | Trimmed length per `R-01`; omit to leave unchanged |
| `language` | data | string | no | `"ar"` or `"en"` (`TR-18`); omit to leave unchanged |
| `fcmToken` | data | string or null | no | New FCM token (max 4096 chars), `null` to clear on sign-out, or omit to leave unchanged |

- **Returns:** `{ "user": UserAccount }` ([UserAccount](#useraccount)). At least one field must be provided, else `invalid_input`.
- **Errors:** Shared ones.
- **Side effects:** Updates `UserAccount` in `Cloud Firestore`; subsequent `Notification Dispatcher` pushes immediately use the updated `language` and `fcmToken` (`TR-09`, `TR-18`).

Request `data`:

```json
{
  "language": "en",
  "fcmToken": "fcm_tok_refreshed_1234"
}
```

Response:

```json
{
  "user": {
    "uid": "usr_01a2b3c4d5e6f7g8h9i0",
    "role": "customer",
    "displayName": "Nour Hassan",
    "language": "en",
    "orgId": null,
    "memberRole": null,
    "assignedQueueIds": [],
    "hasFcmToken": true,
    "createdAt": "2026-12-17T08:00:00Z",
    "updatedAt": "2026-12-17T09:15:00Z"
  }
}
```

---

#### API-03: Delete own account

`callable deleteAccount`

| Field | In | Type | Required | Limits and meaning |
|---|---|---|---|---|
| `confirmPhrase` | data | string | yes | Must equal `"DELETE"` to confirm irreversible erasure (`R-02`) |

- **Returns:** `{ "deleted": true, "canceledTicketIds": string[] }`.
- **Errors:** `reauth_required`, `org_must_be_deleted`, and the shared ones.
- **Side effects:** Verifies `auth_time` is within 300 seconds. For Customers: atomically cancels all active `Waiting`/`Called` Tickets (updating `PublicQueueProjection` and `DailyQueueStats`, and checking `EV-03`), anonymizes retained historical Tickets to `"Deleted User"` (severing linkage to zero-PII Reviews without scanning `reviews`, per `TR-12`), deletes private `UserAccount` and `fcmToken`, and deletes the `Firebase Auth` user (`AD-13`). For Staff: removes Organization membership before erasing `UserAccount` and Auth user. For Admins: rejects with `org_must_be_deleted` until `API-06` completes.

Request `data`:

```json
{
  "confirmPhrase": "DELETE"
}
```

Response:

```json
{
  "deleted": true,
  "canceledTicketIds": ["tkt_9012a3b4c5d6e7f8g9h0"]
}
```

---

#### API-04: Create Organization

`callable createOrganization`

| Field | In | Type | Required | Limits and meaning |
|---|---|---|---|---|
| `requestId` | data | string | yes | UUID v4 idempotency key; repeat returns original Organization |
| `nameAr` | data | string or null | no | Trimmed length per `R-03`; at least one of `nameAr` or `nameEn` required |
| `nameEn` | data | string or null | no | Trimmed length per `R-03`; at least one of `nameAr` or `nameEn` required |
| `category` | data | string | yes | One of `"university_office"`, `"clinic"`, `"barbershop"`, `"service_center"`, `"other"` (`R-03`) |

- **Returns:** `{ "organization": Organization }` ([Organization](#organization)).
- **Errors:** `email_not_verified`, `already_in_organization`, and the shared ones.
- **Side effects:** Verifies `request.auth.token.email_verified == true` (`SECURITY.md` `SC-01`). Creates `Organization` and caller's `admin` membership in `Cloud Firestore` (`R-03`, `AD-05`); updates caller's `UserAccount.orgId` and `memberRole`. Organization goes live immediately.

Request `data`:

```json
{
  "requestId": "550e8400-e29b-41d4-a716-446655440001",
  "nameAr": "شؤون الطلاب - كلية الهندسة",
  "nameEn": "Student Affairs - Faculty of Engineering",
  "category": "university_office"
}
```

Response:

```json
{
  "organization": {
    "orgId": "org_11223344556677889900",
    "nameAr": "شؤون الطلاب - كلية الهندسة",
    "nameEn": "Student Affairs - Faculty of Engineering",
    "category": "university_office",
    "adminUid": "usr_admin_0011223344",
    "activeQueueCount": 0,
    "staffCount": 0,
    "createdAt": "2026-12-17T08:10:00Z",
    "updatedAt": "2026-12-17T08:10:00Z"
  }
}
```

---

#### API-05: Update Organization profile

`callable updateOrganization`

| Field | In | Type | Required | Limits and meaning |
|---|---|---|---|---|
| `orgId` | data | string | yes | Caller's Organization ID |
| `nameAr` | data | string or null | no | Trimmed length per `R-03`, `null` to clear (if `nameEn` remains filled), or omit |
| `nameEn` | data | string or null | no | Trimmed length per `R-03`, `null` to clear (if `nameAr` remains filled), or omit |
| `category` | data | string | no | Same enum as `API-04`; omit to leave unchanged |

- **Returns:** `{ "organization": Organization }` ([Organization](#organization)).
- **Errors:** Shared ones.
- **Side effects:** Updates `Organization` and mirrors updated `orgNameAr`/`orgNameEn` onto all active `PublicQueueProjection` documents for the Organization.

Request `data`:

```json
{
  "orgId": "org_11223344556677889900",
  "nameEn": "Engineering Student Affairs Office"
}
```

Response:

```json
{
  "organization": {
    "orgId": "org_11223344556677889900",
    "nameAr": "شؤون الطلاب - كلية الهندسة",
    "nameEn": "Engineering Student Affairs Office",
    "category": "university_office",
    "adminUid": "usr_admin_0011223344",
    "activeQueueCount": 1,
    "staffCount": 2,
    "createdAt": "2026-12-17T08:10:00Z",
    "updatedAt": "2026-12-17T09:00:00Z"
  }
}
```

---

#### API-06: Delete Organization

`callable deleteOrganization`

| Field | In | Type | Required | Limits and meaning |
|---|---|---|---|---|
| `orgId` | data | string | yes | Caller's Organization ID |
| `confirmPhrase` | data | string | yes | Must equal `"DELETE"` |

- **Returns:** `{ "deleted": true, "removedStaffCount": integer, "archivedQueueCount": integer }`.
- **Errors:** `reauth_required`, `queues_not_closed`, and the shared ones.
- **Side effects:** Verifies `auth_time` is within 300 seconds (`SECURITY.md` `SC-03`) and every Queue in the Organization is `Closed` or `Archived` with zero active Tickets. Atomically removes all Staff memberships, revokes pending invites, archives all active Queues (invalidating QR and Fallback Queue Codes per `TR-02`), clears `orgId`/`memberRole` on affected `UserAccount`s, and soft-deletes the Organization so historical Customer Tickets retain denormalized Org/Queue names (`R-20`, `TR-12`).

Request `data`:

```json
{
  "orgId": "org_11223344556677889900",
  "confirmPhrase": "DELETE"
}
```

Response:

```json
{
  "deleted": true,
  "removedStaffCount": 2,
  "archivedQueueCount": 1
}
```

---

#### API-07: Create Staff invite

`callable createStaffInvite`

| Field | In | Type | Required | Limits and meaning |
|---|---|---|---|---|
| `requestId` | data | string | yes | Lowercase UUID v4 idempotency key; repeat within the 24-hour `DB-15` window returns the original `StaffInvite` without duplicating the slot, charging quota, or resending email |
| `orgId` | data | string | yes | Caller's Organization ID |
| `assignedQueueIds` | data | string[] | yes | 1 or more non-archived `queueId`s belonging to `orgId` |
| `email` | data | string or null | no | Optional valid email address (max 254 chars); if non-null and Org daily quota remains, triggers one post-commit `Email Dispatcher` attempt (`TR-08`) |

- **Returns:** `{ "invite": StaffInvite, "emailSent": boolean }` ([StaffInvite](#staffinvite)). `emailSent` is `true` **only** when `Email Dispatcher` (`EXT-03`) confirmed SMTP acceptance (`250 OK`) to the initial invocation (and, for replays, when that confirmation was persisted onto `DB-15`). It is `false` when `email` is omitted/`null`, daily Org email quota is exhausted, SMTP fails or times out, delivery is still in progress on an overlapping retry, or a replay follows an interruption before `DB-15` recorded confirmation.
- **Errors:** `staff_cap_reached`, and the shared ones (`invalid_input` if `requestId` is reused for a different operation or `orgId`).
- **Side effects:**
  - *Transaction phase (committed atomically):* Re-checks live caller Admin membership (`AD-05`) and reads `DB-15` (`idempotencyKeys/{uid}_{requestId}`). On a `DB-15` hit, verifies `operation == "createStaffInvite"` and `responseSnapshot.invite.orgId == orgId` (else rejects with `invalid_input`), then returns the persisted `responseSnapshot` immediately without checking `staff_cap_reached`, creating `DB-05`/`DB-06`, mutating `DB-14`, or invoking `EXT-03`. On a miss, verifies non-archived `assignedQueueIds` in `orgId` and Staff cap (`staffCount + activePendingInvites <= 10` on `DB-03` + `QR-08`), reserves a globally unique 8-character `inviteCode` in `DB-06`, writes `DB-05` (`expiresAt = createdAt + 7 days`), atomically increments `DB-14` `{orgId}_inviteEmail` (resetting the 24h window if `windowStart + 24h <= now`) iff `email != null` and active-window `count < 10`, and writes `DB-15` with `responseSnapshot: { invite, emailSent: false }`, `emailDeliveryStatus` (`"not_requested"` | `"quota_exhausted"` | `"pending"`), `updatedAt: null`, and `expiresAt: createdAt + 24 hours`.
  - *Post-commit phase (`EXT-03` outside retried transactions):* Runs **at most once** and **only** on the winning invocation whose transaction set `emailDeliveryStatus == "pending"`. `Command API` invokes `Email Dispatcher` inline (`AD-07`, 10s SMTP timeout, HTML-escaping Org/Queue names and stripping CR/LF headers) and never promises exactly-once external delivery. On `250 OK`, `Command API` performs a best-effort update on `DB-15` setting `emailDeliveryStatus = "sent"`, `responseSnapshot.emailSent = true`, `updatedAt = Timestamp.now()`; on timeout or error, logs a structured `TR-23` alert, best-effort updates `DB-15` to `"timed_out"` or `"failed"` (`emailSent` stays `false`), and returns `{ invite, emailSent: false }` so the Admin shares `inviteCode` manually (`TR-08`).

#### API-07 commit, post-commit delivery, and replay semantics

Because `Cloud Firestore` transactions may retry automatically on contention and `Gmail SMTP` (`EXT-03`) has no two-phase commit with Firestore, invite creation and email delivery are strictly separated:

- **Committed at transaction time (source of truth):** The `StaffInvite` (`DB-05`), single-use `inviteCode` reservation (`DB-06`), Staff-cap reservation on `DB-03`, daily Org email quota consumption (`DB-14` `{orgId}_inviteEmail`, only when `email != null` and active-window `count < 10` after 24h window reset check), and `DB-15` record (`responseSnapshot.invite`, `responseSnapshot.emailSent: false`, and initial `emailDeliveryStatus`). Failures before commit (`invalid_input`, `forbidden_org_access`, `staff_cap_reached`, or pre-commit abort) write nothing, charge no quota, and leave `EXT-03` uninvoked.
- **Known only after commit:** Whether `EXT-03` accepted the email (`250 OK`), timed out (`10s`), or failed, and whether the post-commit `DB-15` update succeeded before any process interruption.
- **What retries return during the 24-hour window:** Every retry with the same `(uid, requestId)` re-verifies live caller authorization (`AD-05`) and `operation`/`orgId` match, reads `DB-15.responseSnapshot`, and returns the exact original `invite` with `emailSent: true` **only if** `emailDeliveryStatus == "sent"` was persisted; otherwise it returns `emailSent: false` (never inferring `true` from an unknown outcome). This holds even if `DB-05` was later revoked (`API-08`), redeemed (`API-09`), or expired.

| Case | Committed in transaction | `EXT-03` calls | Post-commit `DB-15` update | Initial response | Retry response (within 24h) | Rationale & manual sharing |
|---|---|---|---|---|---|---|
| **No recipient** (`email == null`) | `DB-05`, `DB-06`, `DB-15` (`"not_requested"`, `emailSent: false`); `DB-14` untouched | `0` | None | `{ invite, emailSent: false }` | `{ invite, emailSent: false }` | Outcome known at commit; no email quota charged; Admin shares `inviteCode` directly (`TR-08`) |
| **Exhausted quota** (`email != null`, active-window `DB-14` count `>= 10`) | `DB-05`, `DB-06`, `DB-15` (`"quota_exhausted"`, `emailSent: false`); `DB-14` stays at `10` | `0` | None | `{ invite, emailSent: false }` | `{ invite, emailSent: false }` | Protects shared ~500/day Gmail quota (`SC-11`); `TR-23` log emitted; Admin shares `inviteCode` manually (`TR-08`) |
| **Delivery in progress** (overlapping retry before `EXT-03` finishes) | Original tx committed `DB-05`, `DB-06`, `DB-14` (`+1`), `DB-15` (`"pending"`, `emailSent: false`); retry reads `DB-15` | `1` total (original only) | None by retry (original updates when `EXT-03` returns) | *(Original still awaiting `EXT-03`)* | `{ invite, emailSent: false }` | Retry sees `DB-15` and skips `EXT-03`; unknown in-flight status never guesses `true`; Admin can share `inviteCode` manually immediately |
| **Success** (`EXT-03` returns `250 OK`) | `DB-05`, `DB-06`, `DB-14` (`+1`), `DB-15` (`"pending"`, `emailSent: false`) | `1` | `emailDeliveryStatus: "sent"`, `responseSnapshot.emailSent: true`, `updatedAt` | `{ invite, emailSent: true }` | `{ invite, emailSent: true }` | Confirmed acceptance persisted on `DB-15`; future 24h replays report `true` without resending |
| **Timeout** (`EXT-03` hits `10s` SMTP timeout) | `DB-05`, `DB-06`, `DB-14` (`+1`), `DB-15` (`"pending"`, `emailSent: false`) | `1` | `emailDeliveryStatus: "timed_out"`, `responseSnapshot.emailSent: false`, `updatedAt` | `{ invite, emailSent: false }` | `{ invite, emailSent: false }` | SMTP outcome unconfirmed (`TR-23` alert logged); quota unit was consumed by the attempt; Admin shares `inviteCode` manually (`TR-08`) |
| **Failure** (`EXT-03` SMTP/TLS/auth/secret error) | `DB-05`, `DB-06`, `DB-14` (`+1`), `DB-15` (`"pending"`, `emailSent: false`) | `1` | `emailDeliveryStatus: "failed"`, `responseSnapshot.emailSent: false`, `updatedAt` | `{ invite, emailSent: false }` | `{ invite, emailSent: false }` | Invite remains valid; `TR-23` alert logged; no automatic resend; Admin shares `inviteCode` manually (`TR-08`) |
| **Lost reply** (response dropped on 4G after commit & post-commit step) | Committed per outcome above | `0` or `1` (from original only) | Already finished before drop | *(Dropped in transit)* | Matches persisted `DB-15.responseSnapshot` (`true` for **Success**; `false` for all others) | Replay returns original `invite` and persisted delivery status with `0` extra invites, slots, quota charges, or emails |
| **Interruption between send and result recording** (crash or `DB-15` write error after `EXT-03` call) | `DB-05`, `DB-06`, `DB-14` (`+1`), `DB-15` (`"pending"`, `emailSent: false`) | `<= 1` (original only) | Failed or never ran (`DB-15` remains `"pending"`, `emailSent: false`) | *(Lost/failed, or `emailSent: true` if only `DB-15` write failed after `250 OK`)* | `{ invite, emailSent: false }` | `DB-15` prevents a second `EXT-03` send; replay refuses to infer `true` from unrecorded `"pending"` state; manual sharing remains safe (`inviteCode` is single-use) |

**Simultaneous requests, caller isolation, and downstream effects:**

- **Same `(uid, requestId)` concurrent race:** Firestore serializes on `DB-15` (`idempotencyKeys/{uid}_{requestId}`) and `DB-03`. Exactly one invocation creates `DB-05`/`DB-06`, consumes at most one Staff slot, increments `DB-14` at most once, and invokes `EXT-03` at most once; competing invocations wait/retry the transaction, observe `DB-15`, and return `DB-15.responseSnapshot` immediately (`emailSent: false` while `"pending"`).
- **Different `requestId`s racing on caps:** Concurrent calls with distinct `requestId`s serialize on `DB-03` and `DB-14`: on the 10th Staff slot, the winner creates the invite and the loser rejects with `staff_cap_reached` (no `DB-14` charge, no `EXT-03` send); on the 10th daily email (with Staff room left), the winner charges `DB-14` and sends via `EXT-03`, while the loser commits its invite with `emailDeliveryStatus: "quota_exhausted"` and `emailSent: false`.
- **Caller isolation:** `DB-15` is keyed `{uid}_{requestId}`; two Admins submitting identical UUIDs never share or leak invites, and retries verify `operation == "createStaffInvite"` plus `invite.orgId == orgId`.
- **Effects on clients, fakes, retention, and access:**
  - *Clients (`Mobile App`):* Wire schema `{ invite, emailSent }` is unchanged. Clients keep one UUID v4 `requestId` per tap (30s SDK timeout on `API-07`) and treat every `emailSent: false` result (including in-progress or interrupted replays) identically by showing the valid `inviteCode` with the `TR-08` manual-sharing fallback notice.
  - *Fakes (`SPEC-3.1` / `SPEC-3.3`):* In-memory `OrganizationRepository` fakes must deduplicate `createStaffInvite` by `(uid, requestId)`, return the original `StaffInvite` without consuming another slot or email quota, and support testing `emailSent: true` and `emailSent: false` (including in-progress/interrupted replay behavior).
  - *Retention:* `DB-15.expiresAt` remains anchored to `createdAt + 24 hours` and is never extended by post-commit `updatedAt`; `EV-02` purges expired `DB-15` records nightly (`QR-43`) while `DB-05` keeps its 7-day expiry / 30-day retention (`TR-11`).
  - *Access:* `DB-15` continues to deny all client reads and writes (`DR-20`, [SECURITY.md](SECURITY.md) `SC-05`), and `API-07` always verifies live Org Admin status before replaying `DB-15` (`AD-05`).

Request `data`:

```json
{
  "requestId": "550e8400-e29b-41d4-a716-446655440002",
  "orgId": "org_11223344556677889900",
  "assignedQueueIds": ["que_aa11bb22cc33dd44ee55"],
  "email": "clerk.example@gmail.com"
}
```

Response:

```json
{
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
}
```

---

#### API-08: Revoke Staff invite

`callable revokeStaffInvite`

| Field | In | Type | Required | Limits and meaning |
|---|---|---|---|---|
| `orgId` | data | string | yes | Caller's Organization ID |
| `inviteId` | data | string | yes | Target pending invite ID |

- **Returns:** `{ "inviteId": string, "status": "revoked" }`.
- **Errors:** `invite_invalid_or_expired`, and the shared ones.
- **Side effects:** Marks invite `revoked` (idempotent if already `revoked`), freeing its pending slot against the Staff cap; purged later by `EV-02` (`TR-11`).

Request `data`:

```json
{
  "orgId": "org_11223344556677889900",
  "inviteId": "inv_77889900aabbccddeeff"
}
```

Response:

```json
{
  "inviteId": "inv_77889900aabbccddeeff",
  "status": "revoked"
}
```

---

#### API-09: Redeem Staff invite

`callable redeemStaffInvite`

| Field | In | Type | Required | Limits and meaning |
|---|---|---|---|---|
| `inviteCode` | data | string | yes | 8-character invite code (case-insensitive, trimmed) |

- **Returns:** `{ "organization": Organization, "assignedQueueIds": string[] }` ([Organization](#organization)).
- **Errors:** `customer_cannot_redeem_invite`, `email_not_verified`, `already_in_organization`, `invite_invalid_or_expired`, `staff_cap_reached`, `rate_limited`, and the shared ones.
- **Side effects:** Checks and increments per-`uid` rate limit (5 / 60s). If caller is a `customer`, rejects with `customer_cannot_redeem_invite` (`R-01`). Verifies `request.auth.token.email_verified == true` (`SECURITY.md` `SC-01`). Atomically marks invite `redeemed`, creates `StaffMember` record with the invite's non-archived `assignedQueueIds`, and updates caller's `UserAccount`. Any valid verified `service_provider` with the code may redeem it regardless of optional `email`.

Request `data`:

```json
{
  "inviteCode": "W4K9R2NP"
}
```

Response:

```json
{
  "organization": {
    "orgId": "org_11223344556677889900",
    "nameAr": "شؤون الطلاب - كلية الهندسة",
    "nameEn": "Engineering Student Affairs Office",
    "category": "university_office",
    "adminUid": "usr_admin_0011223344",
    "activeQueueCount": 1,
    "staffCount": 1,
    "createdAt": "2026-12-17T08:10:00Z",
    "updatedAt": "2026-12-17T08:25:00Z"
  },
  "assignedQueueIds": ["que_aa11bb22cc33dd44ee55"]
}
```

---

#### API-10: Manage Staff member

`callable manageStaffMember`

| Field | In | Type | Required | Limits and meaning |
|---|---|---|---|---|
| `orgId` | data | string | yes | Caller's Organization ID |
| `staffUid` | data | string | yes | Target Staff user ID (cannot be the Admin's own `uid`) |
| `action` | data | string | yes | `"assignQueues"` or `"remove"` (`R-04`) |
| `assignedQueueIds` | data | string[] | conditional | Required when `action == "assignQueues"`; 0 or more non-archived `queueId`s in `orgId` |

- **Returns:** When `action == "assignQueues"`: `{ "staffMember": StaffMember }` ([StaffMember](#staffmember)). When `action == "remove"`: `{ "staffUid": string, "removed": true }`.
- **Errors:** Shared ones.
- **Side effects:** Updates or deletes `StaffMember` and mirrors changes to the target user's `UserAccount`. Access revocation or Queue reassignment takes effect immediately on the Staff member's next read or Callable (`AD-05`).

Request `data`:

```json
{
  "orgId": "org_11223344556677889900",
  "staffUid": "usr_staff_5566778899",
  "action": "assignQueues",
  "assignedQueueIds": ["que_aa11bb22cc33dd44ee55"]
}
```

Response:

```json
{
  "staffMember": {
    "uid": "usr_staff_5566778899",
    "displayName": "Tarek Mansour",
    "memberRole": "staff",
    "assignedQueueIds": ["que_aa11bb22cc33dd44ee55"],
    "joinedAt": "2026-12-17T08:25:00Z"
  }
}
```

---

#### API-11: Create Queue

`callable createQueue`

| Field | In | Type | Required | Limits and meaning |
|---|---|---|---|---|
| `requestId` | data | string | yes | UUID v4 idempotency key; repeat returns original Queue |
| `orgId` | data | string | yes | Caller's Organization ID |
| `nameAr` | data | string or null | no | Trimmed length per `R-05`; at least one of `nameAr` or `nameEn` required |
| `nameEn` | data | string or null | no | Trimmed length per `R-05`; at least one of `nameAr` or `nameEn` required |
| `prefix` | data | string | no | Uppercase English letters per `R-05`; defaults per `R-05` |
| `defaultServiceMinutes` | data | integer | no | Range and default per `R-05` |
| `alertThreshold` | data | integer | no | Range and default per `R-05` |
| `graceTimerMinutes` | data | integer | no | Range and default per `R-05` |
| `capacityCap` | data | integer or null | no | Range per `R-05`, or `null` for unlimited (default `null`) |

- **Returns:** `{ "queue": QueueConfig }` ([QueueConfig](#queueconfig)).
- **Errors:** `queue_cap_reached`, `prefix_already_used`, and the shared ones.
- **Side effects:** Enforces active Queue cap (`R-04`) and unique `prefix` among active Queues (`R-05`); generates unique `fallbackCode` (`R-06`) and `qrUrl`; creates `QueueConfig` in `Closed` status and its initial zero-PII `PublicQueueProjection` with mirrored `alertThreshold` (`AD-04`, `R-17`).

Request `data`:

```json
{
  "requestId": "550e8400-e29b-41d4-a716-446655440003",
  "orgId": "org_11223344556677889900",
  "nameAr": "شباك الشهادات",
  "nameEn": "Certificates Window",
  "prefix": "A",
  "defaultServiceMinutes": 5,
  "alertThreshold": 2,
  "graceTimerMinutes": 3,
  "capacityCap": 100
}
```

Response:

```json
{
  "queue": {
    "queueId": "que_aa11bb22cc33dd44ee55",
    "orgId": "org_11223344556677889900",
    "nameAr": "شباك الشهادات",
    "nameEn": "Certificates Window",
    "prefix": "A",
    "fallbackCode": "K7M4P9",
    "qrUrl": "https://dawr-prod.web.app/q/K7M4P9",
    "status": "closed",
    "archived": false,
    "defaultServiceMinutes": 5,
    "alertThreshold": 2,
    "graceTimerMinutes": 3,
    "capacityCap": 100,
    "effectiveAvgServiceMinutes": 5,
    "currentSessionId": null,
    "createdAt": "2026-12-17T08:15:00Z",
    "updatedAt": "2026-12-17T08:15:00Z"
  }
}
```

---

#### API-12: Update Queue configuration

`callable updateQueueConfig`

| Field | In | Type | Required | Limits and meaning |
|---|---|---|---|---|
| `orgId` | data | string | yes | Caller's Organization ID |
| `queueId` | data | string | yes | Target non-archived Queue ID |
| `nameAr` | data | string or null | no | Trimmed length per `R-05`, `null` to clear (if `nameEn` remains filled), or omit |
| `nameEn` | data | string or null | no | Trimmed length per `R-05`, `null` to clear (if `nameAr` remains filled), or omit |
| `prefix` | data | string | no | Editable only when `status == "closed"`; unique per active Org Queue (`R-05`) |
| `defaultServiceMinutes` | data | integer | no | Range per `R-05`; omit to leave unchanged |
| `alertThreshold` | data | integer | no | Range per `R-05`; omit to leave unchanged |
| `graceTimerMinutes` | data | integer | no | Range per `R-05`; omit to leave unchanged |
| `capacityCap` | data | integer or null | no | Range per `R-05`, `null` for unlimited, or omit to leave unchanged |

- **Returns:** `{ "queue": QueueConfig }` ([QueueConfig](#queueconfig)).
- **Errors:** `prefix_locked_while_open`, `prefix_already_used`, and the shared ones.
- **Side effects:** Updates `QueueConfig` immediately without canceling active Tickets (`R-05`); updates `PublicQueueProjection` fields (`queueNameAr`, `queueNameEn`, `alertThreshold`, `capacityCap`, and `effectiveAvgServiceMinutes` if still in cold start per `R-16`).

Request `data`:

```json
{
  "orgId": "org_11223344556677889900",
  "queueId": "que_aa11bb22cc33dd44ee55",
  "graceTimerMinutes": 4,
  "capacityCap": null
}
```

Response:

```json
{
  "queue": {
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
    "graceTimerMinutes": 4,
    "capacityCap": null,
    "effectiveAvgServiceMinutes": 5,
    "currentSessionId": "ses_20261217_01",
    "createdAt": "2026-12-17T08:15:00Z",
    "updatedAt": "2026-12-17T09:20:00Z"
  }
}
```

---

#### API-13: Regenerate Queue QR and Fallback Queue Code

`callable regenerateQueueCode`

| Field | In | Type | Required | Limits and meaning |
|---|---|---|---|---|
| `orgId` | data | string | yes | Caller's Organization ID |
| `queueId` | data | string | yes | Target non-archived Queue ID |

- **Returns:** `{ "queueId": string, "fallbackCode": string, "qrUrl": string, "updatedAt": string }`.
- **Errors:** Shared ones.
- **Side effects:** Atomically replaces `fallbackCode` and `qrUrl` with a fresh unique code (`R-06`). Previous QR payload and Fallback Queue Code immediately fail `API-15`/`API-16` with `queue_code_invalid` (`TR-02`); existing Tickets are unaffected.

Request `data`:

```json
{
  "orgId": "org_11223344556677889900",
  "queueId": "que_aa11bb22cc33dd44ee55"
}
```

Response:

```json
{
  "queueId": "que_aa11bb22cc33dd44ee55",
  "fallbackCode": "N8T3Q6",
  "qrUrl": "https://dawr-prod.web.app/q/N8T3Q6",
  "updatedAt": "2026-12-17T09:30:00Z"
}
```

---

#### API-14: Archive Queue

`callable archiveQueue`

| Field | In | Type | Required | Limits and meaning |
|---|---|---|---|---|
| `orgId` | data | string | yes | Caller's Organization ID |
| `queueId` | data | string | yes | Target Queue ID; must be `Closed` with zero active Tickets (`R-05`) |

- **Returns:** `{ "queueId": string, "archived": true, "updatedAt": string }`.
- **Errors:** `queues_not_closed`, and the shared ones.
- **Side effects:** Marks Queue `archived: true` (idempotent if already archived), invalidates its `fallbackCode` and `qrUrl` (`TR-02`), decrements `Organization.activeQueueCount` (`R-05`), and preserves historical Tickets and `DailyQueueStats` for Analytics (`R-19`).

Request `data`:

```json
{
  "orgId": "org_11223344556677889900",
  "queueId": "que_aa11bb22cc33dd44ee55"
}
```

Response:

```json
{
  "queueId": "que_aa11bb22cc33dd44ee55",
  "archived": true,
  "updatedAt": "2026-12-17T16:00:00Z"
}
```

---

#### API-15: Lookup Queue by QR URL or Fallback Queue Code

`callable lookupQueue`

| Field | In | Type | Required | Limits and meaning |
|---|---|---|---|---|
| `codeOrUrl` | data | string | yes | Either full Hosting QR URL (`https://<host>/q/<CODE>`) or raw Fallback Queue Code (`R-06`, case-insensitive, trimmed, max 256 chars) |

- **Returns:** `{ "preview": QueuePreview }` ([QueuePreview](#queuepreview)), including `existingTicketId` if caller already holds an active Ticket in this Queue (`R-08`).
- **Errors:** `queue_code_invalid`, `rate_limited`, and the shared ones.
- **Side effects:** Atomically checks and increments per-`uid` `lookupQueue` rate-limit counter (`TR-15`, `AD-08`). Makes no domain state changes.

Request `data`:

```json
{
  "codeOrUrl": "https://dawr-prod.web.app/q/K7M4P9"
}
```

Response:

```json
{
  "preview": {
    "queueId": "que_aa11bb22cc33dd44ee55",
    "orgId": "org_11223344556677889900",
    "orgNameAr": "شؤون الطلاب - كلية الهندسة",
    "orgNameEn": "Engineering Student Affairs Office",
    "queueNameAr": "شباك الشهادات",
    "queueNameEn": "Certificates Window",
    "status": "open",
    "waitingCount": 4,
    "hasActiveTicket": true,
    "effectiveAvgServiceMinutes": 5,
    "capacityCap": 100,
    "countedSessionTickets": 18,
    "existingTicketId": null
  }
}
```

---

#### API-16: Join Queue

`callable joinQueue`

| Field | In | Type | Required | Limits and meaning |
|---|---|---|---|---|
| `codeOrUrl` | data | string | yes | Same valid QR URL or Fallback Queue Code validated in `API-15` (max 256 chars) |

- **Returns:** `{ "ticket": Ticket }` ([Ticket](#ticket)).
- **Errors:** `queue_code_invalid`, `queue_paused`, `queue_closed`, `queue_capacity_reached`, `already_in_queue`, `active_ticket_limit_reached`, `rejoin_cooldown_active`, `rate_limited`, and the shared ones.
- **Side effects:** Atomically checks/increments per-`uid` `joinQueue` rate limit (`TR-15`), validates code active (`TR-02`), verifies Queue `open`, non-canceled session count `< capacityCap` (if set), caller has no active Ticket in this Queue (else returns `already_in_queue` with `params.existingTicketId`), caller's active Tickets across all Queues are below `R-08` cap, and caller is outside `R-08` rejoin cooldown. Issues next sequential `ticketNumber` (`R-08`, `R-14`), creates `Waiting` Ticket, increments `countedSessionTickets`, and appends `ticketId` to `PublicQueueProjection.waitingTicketIds`. Does **not** send `EV-03` immediately on join.

Request `data`:

```json
{
  "codeOrUrl": "K7M4P9"
}
```

Response:

```json
{
  "ticket": {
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
    "reviewed": false
  }
}
```

---

#### API-17: Cancel own Ticket

`callable cancelTicket`

| Field | In | Type | Required | Limits and meaning |
|---|---|---|---|---|
| `ticketId` | data | string | yes | Caller's own active `Waiting` or `Called` Ticket ID |

- **Returns:** `{ "ticket": Ticket, "cooldownUntil": string }` ([Ticket](#ticket); `cooldownUntil` is ISO 8601 UTC timestamp per `R-10`).
- **Errors:** `ticket_already_serving`, `invalid_ticket_state`, and the shared ones.
- **Side effects:** Atomically transitions Ticket to `canceled`, removes `ticketId` from `PublicQueueProjection.waitingTicketIds` (or clears `nowServingNumber`/`activeTicketStatus` and `callNonce` if `Called`), decrements `countedSessionTickets`, records Customer's rejoin cooldown timestamp (`R-10`), updates `DailyQueueStats` (`AD-06`), and transitions a `Draining` Queue to `Closed` if zero active Tickets remain (`R-14`). Dispatches `EV-03` inline for any waiting Ticket whose `peopleAhead` newly drops to or below `alertThreshold` (`R-17`).

Request `data`:

```json
{
  "ticketId": "tkt_9012a3b4c5d6e7f8g9h0"
}
```

Response:

```json
{
  "ticket": {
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
    "status": "canceled",
    "joinedAt": "2026-12-17T09:35:00Z",
    "calledAt": null,
    "graceExpiresAt": null,
    "servingStartedAt": null,
    "completedAt": null,
    "finalizedAt": "2026-12-17T09:38:00Z",
    "waitDurationSeconds": null,
    "serviceDurationSeconds": null,
    "reviewed": false
  },
  "cooldownUntil": "2026-12-17T09:43:00Z"
}
```

---

#### API-18: Submit post-service Review (P1)

`callable submitReview`

| Field | In | Type | Required | Limits and meaning |
|---|---|---|---|---|
| `ticketId` | data | string | yes | Caller's own `Completed` Ticket ID (not `completed_auto_closed`, `missed`, or `canceled` per `R-21`) |
| `rating` | data | integer | yes | Range per `R-21` |
| `comment` | data | string or null | no | Trimmed length per `R-21`, or `null` |

- **Returns:** `{ "reviewId": string, "ticketId": string, "createdAt": string }`.
- **Errors:** `invalid_ticket_state`, `review_already_submitted`, `review_window_expired`, and the shared ones.
- **Side effects:** Verifies ownership, `status == "completed"`, `reviewed == false`, and current server time within `R-21` eligibility window. Atomically writes immutable private [Review](#review) (readable only by Organization Admins per `TR-14`) and sets `Ticket.reviewed = true`.

Request `data`:

```json
{
  "ticketId": "tkt_9012a3b4c5d6e7f8g9h0",
  "rating": 5,
  "comment": "Fast and organized counter service."
}
```

Response:

```json
{
  "reviewId": "rev_1234567890abcdef1234",
  "ticketId": "tkt_9012a3b4c5d6e7f8g9h0",
  "createdAt": "2026-12-17T10:15:00Z"
}
```

---

#### API-19: Add Walk-in Ticket

`callable addWalkInTicket`

| Field | In | Type | Required | Limits and meaning |
|---|---|---|---|---|
| `requestId` | data | string | yes | UUID v4 idempotency key; repeat returns original Walk-in Ticket |
| `orgId` | data | string | yes | Organization ID |
| `queueId` | data | string | yes | Assigned Queue ID (or any Org Queue for Admin) |
| `walkInLabel` | data | string or null | no | Optional visitor label/note, trimmed length per `R-11`, or `null` |

- **Returns:** `{ "ticket": Ticket }` ([Ticket](#ticket) with `isWalkIn: true` and `customerUid: null`).
- **Errors:** `queue_paused`, `queue_closed`, `queue_capacity_reached`, and the shared ones.
- **Side effects:** Atomically verifies Queue `open` and `countedSessionTickets < capacityCap` (if set), issues next sequential `ticketNumber` from the same counter as app Tickets (`R-11`), increments `countedSessionTickets`, and appends `ticketId` to `PublicQueueProjection.waitingTicketIds`. Triggers no push notifications (`R-11`).

Request `data`:

```json
{
  "requestId": "550e8400-e29b-41d4-a716-446655440004",
  "orgId": "org_11223344556677889900",
  "queueId": "que_aa11bb22cc33dd44ee55",
  "walkInLabel": "Karim - Transcript"
}
```

Response:

```json
{
  "ticket": {
    "ticketId": "tkt_walkin_1122334455",
    "queueId": "que_aa11bb22cc33dd44ee55",
    "orgId": "org_11223344556677889900",
    "sessionId": "ses_20261217_01",
    "orgNameAr": "شؤون الطلاب - كلية الهندسة",
    "orgNameEn": "Engineering Student Affairs Office",
    "queueNameAr": "شباك الشهادات",
    "queueNameEn": "Certificates Window",
    "ticketNumber": "A-020",
    "sequenceNumber": 20,
    "isWalkIn": true,
    "customerUid": null,
    "displayLabel": "Karim - Transcript",
    "status": "waiting",
    "joinedAt": "2026-12-17T09:40:00Z",
    "calledAt": null,
    "graceExpiresAt": null,
    "servingStartedAt": null,
    "completedAt": null,
    "finalizedAt": null,
    "waitDurationSeconds": null,
    "serviceDurationSeconds": null,
    "reviewed": false
  }
}
```

---

#### API-20: Transition Queue status

`callable transitionQueueStatus`

| Field | In | Type | Required | Limits and meaning |
|---|---|---|---|---|
| `orgId` | data | string | yes | Organization ID |
| `queueId` | data | string | yes | Assigned non-archived Queue ID |
| `action` | data | string | yes | One of `"open"`, `"pause"`, `"resume"`, `"closeDrain"`, `"closeCancel"` (`R-14`) |

- **Returns:** `{ "queueId": string, "status": string, "sessionId": string or null, "canceledTicketCount": integer, "updatedAt": string }`.
- **Errors:** `invalid_queue_transition`, `serving_ticket_active`, and the shared ones.
- **Side effects:**
  - `open` (`closed` → `open`): Generates new `sessionId`, resets ticket sequence counter and `countedSessionTickets` to `0`, updates `QueueConfig` and `PublicQueueProjection`.
  - `pause` (`open` → `paused`): Blocks new joins/walk-ins; dispatches `EV-06` to waiting app Customers (`R-14`, `R-17`).
  - `resume` (`paused` → `open`): Re-opens Queue for joins/walk-ins.
  - `closeDrain` (`open`/`paused` → `draining`, or immediately `closed` if zero active Tickets): Blocks new joins/walk-ins while remaining Tickets finish (`R-14`).
  - `closeCancel` (`open`/`paused`/`draining` → `closed`): Rejects with `serving_ticket_active` if a Ticket is currently `Serving` (`R-14`); otherwise cancels all `Waiting`/`Called` Tickets, clears `PublicQueueProjection`, updates `DailyQueueStats`, and dispatches `EV-07` to affected app Customers (`R-17`).

Request `data`:

```json
{
  "orgId": "org_11223344556677889900",
  "queueId": "que_aa11bb22cc33dd44ee55",
  "action": "open"
}
```

Response:

```json
{
  "queueId": "que_aa11bb22cc33dd44ee55",
  "status": "open",
  "sessionId": "ses_20261217_01",
  "canceledTicketCount": 0,
  "updatedAt": "2026-12-17T08:30:00Z"
}
```

---

#### API-21: Advance Ticket serving lifecycle

`callable advanceTicket`

| Field | In | Type | Required | Limits and meaning |
|---|---|---|---|---|
| `orgId` | data | string | yes | Organization ID |
| `queueId` | data | string | yes | Assigned non-archived Queue ID |
| `action` | data | string | yes | One of `"callNext"`, `"startServing"`, `"complete"`, `"skip"`, `"recall"` (`R-12`, `R-15`) |
| `requestId` | data | string | conditional | Required UUID v4 when `action == "callNext"`; repeat returns same called Ticket |
| `ticketId` | data | string | conditional | Required when `action` is `"startServing"`, `"complete"`, `"skip"`, or `"recall"`; omitted for `"callNext"` |

- **Returns:** `{ "ticket": Ticket, "queueStatus": string, "effectiveAvgServiceMinutes": number }` ([Ticket](#ticket)).
- **Errors:** `queue_empty`, `active_slot_occupied`, `invalid_ticket_state`, `recall_session_closed`, and the shared ones.
- **Side effects:**
  - `callNext`: Verifies no Ticket is currently `Called`/`Serving`, pops earliest `Waiting` Ticket atomically, sets `status = "called"`, `calledAt`, `graceExpiresAt` (`calledAt + graceTimerMinutes`), and fresh UUID `callNonce`, updates `PublicQueueProjection`, enqueues `EV-01` (`Cloud Tasks`) scheduled at `graceExpiresAt` (`AD-02`), and dispatches `EV-04` (app Tickets) + `EV-03` for newly eligible approaching Ticket (`AD-07`).
  - `startServing`: Verifies `ticketId` is `called`, sets `status = "serving"`, `servingStartedAt`, clears `callNonce` (so pending `EV-01` becomes a no-op), and updates `PublicQueueProjection`.
  - `complete`: Verifies `ticketId` is `serving`, sets `status = "completed"`, `completedAt`, `finalizedAt`, `waitDurationSeconds`, `serviceDurationSeconds`, clears active slot, updates Adaptive ETA rolling window and `effectiveAvgServiceMinutes` if duration passes `R-16` validity rules (`TR-07`), increments `DailyQueueStats` (`AD-06`), and transitions a `Draining` Queue to `Closed` if zero active Tickets remain (`R-14`).
  - `skip`: Verifies `ticketId` is `called`, sets `status = "missed"`, `finalizedAt`, clears `callNonce` and active slot (does **not** auto-call next per `R-12`), increments `DailyQueueStats`, transitions `Draining` Queue to `Closed` if last active, and dispatches `EV-05` (app Tickets).
  - `recall` *(P1)*: Verifies Queue is `open`/`draining`, active slot is empty, and `ticketId` is `missed` in `currentSessionId` (`R-15`); moves Ticket to `called` with fresh `calledAt`, `graceExpiresAt`, and `callNonce`, decrements `missed` count in `DailyQueueStats`, updates `PublicQueueProjection`, enqueues `EV-01`, and dispatches `EV-04` (app Tickets).

Request `data`:

```json
{
  "orgId": "org_11223344556677889900",
  "queueId": "que_aa11bb22cc33dd44ee55",
  "action": "callNext",
  "requestId": "550e8400-e29b-41d4-a716-446655440005"
}
```

Response:

```json
{
  "ticket": {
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
    "status": "called",
    "joinedAt": "2026-12-17T09:35:00Z",
    "calledAt": "2026-12-17T09:42:00Z",
    "graceExpiresAt": "2026-12-17T09:45:00Z",
    "servingStartedAt": null,
    "completedAt": null,
    "finalizedAt": null,
    "waitDurationSeconds": null,
    "serviceDurationSeconds": null,
    "reviewed": false
  },
  "queueStatus": "open",
  "effectiveAvgServiceMinutes": 5
}
```

---

### Access Rules (Cloud Firestore read surfaces)

Physical collection paths, document IDs, and composite indexes belong in DATABASE.md (planned). Every operation below is read-only via the FlutterFire `cloud_firestore` SDK; any client write attempt is rejected by `Access Rules` with Firestore `permission-denied`. Unlike `Command API` Callables, Firestore read failures raise standard `cloud_firestore` `FirebaseException` codes (`unauthenticated`, `permission-denied`, `not-found`, `unavailable`) without an `ErrorDetails` payload. Timestamp fields in snapshot documents use native Firestore `Timestamp` (shown below as ISO 8601 UTC strings for readability).

---

#### API-22: Watch own UserAccount profile

`snapshot watchUserProfile`

| Field | In | Type | Required | Limits and meaning |
|---|---|---|---|---|
| `uid` | filter | string | yes | Must equal authenticated caller's `uid` |

- **Returns:** Live stream of [UserAccount](#useraccount) (exposing `hasFcmToken` and `language` while keeping raw `fcmToken` private to server dispatch).
- **Errors:** Firestore `unauthenticated`, `permission-denied` (if reading another user's profile), `unavailable`.
- **Side effects:** None (read-only snapshot; cached offline per `TR-06`).

Snapshot payload example:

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
  "createdAt": "2026-12-17T08:00:00Z",
  "updatedAt": "2026-12-17T09:15:00Z"
}
```

---

#### API-23: Watch Customer's active Tickets

`snapshot watchCustomerActiveTickets`

| Field | In | Type | Required | Limits and meaning |
|---|---|---|---|---|
| `customerUid` | filter | string | yes | Must equal authenticated Customer's `uid` |
| `statuses` | filter | string[] | yes | `["waiting", "called", "serving"]` (bounded by `R-08` active limit) |

- **Returns:** Live stream of [Ticket](#ticket)[] sorted ascending by `joinedAt`.
- **Errors:** Firestore `unauthenticated`, `permission-denied`, `unavailable`.
- **Side effects:** None. `Mobile App` runs its stream-diff in-app alert watcher (`AD-12`) on status changes.

Snapshot item example:

```json
[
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
    "reviewed": false
  }
]
```

---

#### API-24: Watch Public Queue Projection

`snapshot watchPublicQueueProjection`

| Field | In | Type | Required | Limits and meaning |
|---|---|---|---|---|
| `queueId` | filter | string | yes | Target Queue ID obtained from `API-15`, `API-16`, or `API-25` |

- **Returns:** Live stream of zero-PII [PublicQueueProjection](#publicqueueprojection) (`AD-04`, `TR-14`). `Mobile App` computes `waitingAhead = waitingTicketIds.indexOf(myTicketId)`, `peopleAhead = waitingAhead + (activeTicketStatus != null ? 1 : 0)`, deterministic Adaptive ETA per `R-16` (`TR-07`), and local approaching-turn alerts from `alertThreshold` (defaulting to `2` when absent on older docs per `R-17`, `AD-12`).
- **Errors:** Firestore `unauthenticated`, `not-found`, `unavailable`.
- **Side effects:** None (propagates updates within `NFR-02`).

Snapshot payload example:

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

#### API-25: Watch Organization and accessible Queues

`snapshot watchOrganizationAndQueues`

| Field | In | Type | Required | Limits and meaning |
|---|---|---|---|---|
| `orgId` | filter | string | yes | Caller's Organization ID |
| `includeArchived` | filter | boolean | no | Admin-only filter for Analytics Queue selection; defaults to `false` |

- **Returns:** Composed live stream `{ "organization": Organization, "queues": QueueConfig[] }` ([Organization](#organization), [QueueConfig](#queueconfig) — all Org Queues for Admin; assigned non-archived Queues only for Staff per `AD-05`).
- **Errors:** Firestore `unauthenticated`, `permission-denied`, `unavailable`.
- **Side effects:** None. Admin and assigned Staff read `fallbackCode` and `qrUrl` here for on-device QR poster export (`R-07`, `AD-15`).

Snapshot payload example:

```json
{
  "organization": {
    "orgId": "org_11223344556677889900",
    "nameAr": "شؤون الطلاب - كلية الهندسة",
    "nameEn": "Engineering Student Affairs Office",
    "category": "university_office",
    "adminUid": "usr_admin_0011223344",
    "activeQueueCount": 1,
    "staffCount": 1,
    "createdAt": "2026-12-17T08:10:00Z",
    "updatedAt": "2026-12-17T08:25:00Z"
  },
  "queues": [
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
      "createdAt": "2026-12-17T08:15:00Z",
      "updatedAt": "2026-12-17T09:36:00Z"
    }
  ]
}
```

---

#### API-26: Watch Organization team and pending invites

`snapshot watchOrganizationTeam`

| Field | In | Type | Required | Limits and meaning |
|---|---|---|---|---|
| `orgId` | filter | string | yes | Admin's Organization ID |

- **Returns:** Composed live stream `{ "staffMembers": StaffMember[], "pendingInvites": StaffInvite[] }` ([StaffMember](#staffmember), [StaffInvite](#staffinvite), sorted newest first). Admin-only (`TR-01`, `TR-14`).
- **Errors:** Firestore `unauthenticated`, `permission-denied`, `unavailable`.
- **Side effects:** None.

Snapshot payload example:

```json
{
  "staffMembers": [
    {
      "uid": "usr_staff_5566778899",
      "displayName": "Tarek Mansour",
      "memberRole": "staff",
      "assignedQueueIds": ["que_aa11bb22cc33dd44ee55"],
      "joinedAt": "2026-12-17T08:25:00Z"
    }
  ],
  "pendingInvites": [
    {
      "inviteId": "inv_77889900aabbccddeeff",
      "orgId": "org_11223344556677889900",
      "inviteCode": "W4K9R2NP",
      "email": "clerk.example@gmail.com",
      "assignedQueueIds": ["que_aa11bb22cc33dd44ee55"],
      "status": "pending",
      "expiresAt": "2026-12-24T08:20:00Z",
      "createdAt": "2026-12-17T08:20:00Z"
    }
  ]
}
```

---

#### API-27: Watch active session Tickets for a Queue

`snapshot watchActiveSessionTickets`

| Field | In | Type | Required | Limits and meaning |
|---|---|---|---|---|
| `orgId` | filter | string | yes | Organization ID |
| `queueId` | filter | string | yes | Assigned Queue ID (or any Org Queue for Admin) |
| `sessionId` | filter | string | yes | Queue's `currentSessionId` |
| `statuses` | filter | string[] | yes | `["waiting", "called", "serving", "missed"]` (`missed` enables P1 Recall list per `R-15`) |

- **Returns:** Live stream of [Ticket](#ticket)[] ordered ascending by `sequenceNumber`. Strictly excludes Customer email, auth provider ID, and push token (`TR-14`); shows only `ticketNumber`, `displayLabel`, `isWalkIn`, `status`, and timestamps (`R-12`).
- **Errors:** Firestore `unauthenticated`, `permission-denied`, `unavailable`.
- **Side effects:** None.

Snapshot payload example:

```json
[
  {
    "ticketId": "tkt_walkin_1122334455",
    "queueId": "que_aa11bb22cc33dd44ee55",
    "orgId": "org_11223344556677889900",
    "sessionId": "ses_20261217_01",
    "orgNameAr": "شؤون الطلاب - كلية الهندسة",
    "orgNameEn": "Engineering Student Affairs Office",
    "queueNameAr": "شباك الشهادات",
    "queueNameEn": "Certificates Window",
    "ticketNumber": "A-020",
    "sequenceNumber": 20,
    "isWalkIn": true,
    "customerUid": null,
    "displayLabel": "Karim - Transcript",
    "status": "waiting",
    "joinedAt": "2026-12-17T09:40:00Z",
    "calledAt": null,
    "graceExpiresAt": null,
    "servingStartedAt": null,
    "completedAt": null,
    "finalizedAt": null,
    "waitDurationSeconds": null,
    "serviceDurationSeconds": null,
    "reviewed": false
  }
]
```

---

#### API-28: List Customer Ticket history (P1)

`query listCustomerTicketHistory`

| Field | In | Type | Required | Limits and meaning |
|---|---|---|---|---|
| `customerUid` | filter | string | yes | Must equal authenticated Customer's `uid` |
| `pageSize` | query | integer | no | Default **20** (range 1–20) |
| `startAfterCursor` | query | documentSnapshot or null | no | Firestore cursor from last item of prior page, or `null` for first page |

- **Returns:** `{ "items": Ticket[], "hasMore": boolean }` ([Ticket](#ticket) — finalized statuses `completed`, `completed_auto_closed`, `missed`, `canceled`) within the `TR-11` retention window, sorted descending by `finalizedAt`. `Mobile App` displays `completed_auto_closed` as `Completed` without a review prompt (`R-09`, `R-21`).
- **Errors:** Firestore `unauthenticated`, `permission-denied`, `unavailable`.
- **Side effects:** None.

Query page example:

```json
{
  "items": [
    {
      "ticketId": "tkt_554433221100aabbccdd",
      "queueId": "que_aa11bb22cc33dd44ee55",
      "orgId": "org_11223344556677889900",
      "sessionId": "ses_20261216_01",
      "orgNameAr": "شؤون الطلاب - كلية الهندسة",
      "orgNameEn": "Engineering Student Affairs Office",
      "queueNameAr": "شباك الشهادات",
      "queueNameEn": "Certificates Window",
      "ticketNumber": "A-012",
      "sequenceNumber": 12,
      "isWalkIn": false,
      "customerUid": "usr_01a2b3c4d5e6f7g8h9i0",
      "displayLabel": "Nour Hassan",
      "status": "completed",
      "joinedAt": "2026-12-16T10:00:00Z",
      "calledAt": "2026-12-16T10:12:00Z",
      "graceExpiresAt": "2026-12-16T10:15:00Z",
      "servingStartedAt": "2026-12-16T10:13:00Z",
      "completedAt": "2026-12-16T10:18:00Z",
      "finalizedAt": "2026-12-16T10:18:00Z",
      "waitDurationSeconds": 780,
      "serviceDurationSeconds": 300,
      "reviewed": true
    }
  ],
  "hasMore": false
}
```

---

#### API-29: Query Daily Queue Statistics (P1)

`query queryDailyQueueStats`

| Field | In | Type | Required | Limits and meaning |
|---|---|---|---|---|
| `orgId` | filter | string | yes | Caller's Organization ID |
| `queueId` | filter | string or null | no | Specific Queue ID, or `null` for all Org Queues (Admin only; Staff must query assigned Queues only) |
| `startDateCairo` | filter | string | yes | `"YYYY-MM-DD"` in `Africa/Cairo` (`R-19` ranges for Admin; today's date only for Staff) |
| `endDateCairo` | filter | string | yes | `"YYYY-MM-DD"` in `Africa/Cairo`, `>= startDateCairo` |

- **Returns:** [DailyQueueStats](#dailyqueuestats)[] ordered ascending by `dateCairo` (`AD-06`). Missing dates represent zero activity; `Mobile App` sums buckets across the range and renders localized empty states when totals are zero (`R-19`, `TR-10`).
- **Errors:** Firestore `unauthenticated`, `permission-denied`, `unavailable`.
- **Side effects:** None.

Query result example:

```json
[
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
    "updatedAt": "2026-12-17T12:00:00Z"
  }
]
```

---

#### API-30: List Organization Reviews (P1)

`query listOrganizationReviews`

| Field | In | Type | Required | Limits and meaning |
|---|---|---|---|---|
| `orgId` | filter | string | yes | Admin's Organization ID (Admin-only per `TR-14`) |
| `queueId` | filter | string or null | no | Optional Queue filter, or `null` for all Queues (`R-21`) |
| `rating` | filter | integer or null | no | Optional exact star rating filter per `R-21`, or `null` for all ratings |
| `pageSize` | query | integer | no | Default **20** (range 1–20) |
| `startAfterCursor` | query | documentSnapshot or null | no | Firestore cursor from prior page, or `null` for first page |

- **Returns:** `{ "items": Review[], "hasMore": boolean }` ([Review](#review), private, sorted descending by `createdAt`). Never includes Customer email (`R-21`, `TR-14`).
- **Errors:** Firestore `unauthenticated`, `permission-denied`, `unavailable`.
- **Side effects:** None.

Query page example:

```json
{
  "items": [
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
  ],
  "hasMore": false
}
```

---

### Mobile App (Firebase Remote Config read)

#### API-31: Fetch startup maintenance and version gate

`remoteConfig fetchStartupConfig`

| Field | In | Type | Required | Limits and meaning |
|---|---|---|---|---|
| `minimumFetchInterval` | sdkOption | duration | yes | **15 minutes** (`prod`) or **5 minutes** (`staging`); `fetchTimeout`: **10 seconds** (`AD-09`) |

- **Returns:** [StartupConfig](#startupconfig) activated from `Firebase Remote Config` (`EXT-05`), falling back to last cached values or bundled in-app defaults (`maintenance_enabled: false`, `min_supported_build_number: 1`) if offline or fetch fails.
- **Errors:** SDK fetch errors are caught silently so offline launch degrades gracefully to cached config.
- **Side effects:** None (`TR-22`). If `maintenance_enabled == true`, `Mobile App` displays the localized maintenance screen; if the installed Android `versionCode < min_supported_build_number`, `Mobile App` blocks entry and links to `update_download_url`.

Activated parameter example:

```json
{
  "maintenance_enabled": false,
  "maintenance_message_ar": "التطبيق تحت الصيانة حالياً، سنعود قريباً.",
  "maintenance_message_en": "DAWR is currently under maintenance. Please check back shortly.",
  "min_supported_build_number": 1,
  "update_download_url": "https://github.com/alisameh05/Dawr/releases/latest"
}
```

## Shared objects

### ErrorDetails

| Field | Type | Required | Limits and meaning |
|---|---|---|---|
| `errorCode` | string | yes | Machine-readable `snake_case` code from [Errors](#errors) |
| `params` | object | no | Structured interpolation parameters (e.g., `retryAfterSeconds`, `existingTicketId`, `field`) |

### UserAccount

| Field | Type | Required | Limits and meaning |
|---|---|---|---|
| `uid` | string | yes | Firebase Auth user ID |
| `role` | string | yes | `"customer"` or `"service_provider"` (immutable per `R-01`) |
| `displayName` | string | yes | Trimmed length per `R-01` |
| `language` | string | yes | `"ar"` or `"en"` (`R-22`) |
| `orgId` | string or null | yes | Organization ID if Service Provider has joined/created one, else `null` |
| `memberRole` | string or null | yes | `"admin"`, `"staff"`, or `null` |
| `assignedQueueIds` | string[] | yes | Assigned Queue IDs for `staff`; `[]` for Customers or before assignment |
| `hasFcmToken` | boolean | yes | Whether an active FCM push token is stored server-side |
| `createdAt` | string | yes | ISO 8601 UTC timestamp (Firestore `Timestamp` in `API-22`) |
| `updatedAt` | string | yes | ISO 8601 UTC timestamp (Firestore `Timestamp` in `API-22`) |

### Organization

| Field | Type | Required | Limits and meaning |
|---|---|---|---|
| `orgId` | string | yes | Opaque Organization ID |
| `nameAr` | string or null | yes | Arabic Organization name (`R-03`), or `null` if English-only |
| `nameEn` | string or null | yes | English Organization name (`R-03`), or `null` if Arabic-only |
| `category` | string | yes | `"university_office"`, `"clinic"`, `"barbershop"`, `"service_center"`, or `"other"` |
| `adminUid` | string | yes | Owning Organization Admin `uid` |
| `activeQueueCount` | integer | yes | Count of non-archived Queues (capped per `R-04`) |
| `staffCount` | integer | yes | Count of active Staff members excluding Admin (capped per `R-04`) |
| `createdAt` | string | yes | ISO 8601 UTC timestamp (Firestore `Timestamp` in `API-25`) |
| `updatedAt` | string | yes | ISO 8601 UTC timestamp (Firestore `Timestamp` in `API-25`) |

### StaffMember

| Field | Type | Required | Limits and meaning |
|---|---|---|---|
| `uid` | string | yes | Staff member's Firebase Auth `uid` |
| `displayName` | string | yes | Staff display name (`R-01`) |
| `memberRole` | string | yes | `"staff"` |
| `assignedQueueIds` | string[] | yes | Queue IDs this Staff member is permitted to operate (`R-04`) |
| `joinedAt` | string | yes | ISO 8601 UTC timestamp (Firestore `Timestamp` in `API-26`) |

### StaffInvite

| Field | Type | Required | Limits and meaning |
|---|---|---|---|
| `inviteId` | string | yes | Opaque invite ID |
| `orgId` | string | yes | Owning Organization ID |
| `inviteCode` | string | yes | 8-character single-use uppercase alphanumeric code |
| `email` | string or null | yes | Optional invite recipient email address (`null` if omitted); when non-null, `Email Dispatcher` attempts delivery unless the Org's daily email quota is exhausted |
| `assignedQueueIds` | string[] | yes | Queue IDs granted on redemption |
| `status` | string | yes | `"pending"`, `"redeemed"`, `"revoked"`, or `"expired"` |
| `expiresAt` | string | yes | ISO 8601 UTC expiry timestamp (see `R-04`) |
| `createdAt` | string | yes | ISO 8601 UTC timestamp |

### QueueConfig

| Field | Type | Required | Limits and meaning |
|---|---|---|---|
| `queueId` | string | yes | Opaque Queue ID |
| `orgId` | string | yes | Owning Organization ID |
| `nameAr` | string or null | yes | Arabic Queue name (`R-05`), or `null` |
| `nameEn` | string or null | yes | English Queue name (`R-05`), or `null` |
| `prefix` | string | yes | Ticket prefix (`R-05`) |
| `fallbackCode` | string | yes | Active Fallback Queue Code (`R-06`) |
| `qrUrl` | string | yes | Active Hosting QR URL (`https://<host>/q/<fallbackCode>`) |
| `status` | string | yes | `"open"`, `"paused"`, `"draining"`, or `"closed"` |
| `archived` | boolean | yes | `true` once archived (`R-05`) |
| `defaultServiceMinutes` | integer | yes | Cold-start default duration (`R-05`, `R-16`) |
| `alertThreshold` | integer | yes | Approaching-turn people-ahead threshold (`R-05`, `R-17`) |
| `graceTimerMinutes` | integer | yes | Auto-skip Grace Timer duration (`R-05`, `R-12`) |
| `capacityCap` | integer or null | yes | Optional max non-canceled session Tickets (`R-05`), or `null` for unlimited |
| `effectiveAvgServiceMinutes` | number | yes | Server-computed Adaptive ETA average (`R-16`, `TR-07`) |
| `currentSessionId` | string or null | yes | Active session ID, or `null` when `Closed` before first open |
| `createdAt` | string | yes | ISO 8601 UTC timestamp (Firestore `Timestamp` in `API-25`) |
| `updatedAt` | string | yes | ISO 8601 UTC timestamp (Firestore `Timestamp` in `API-25`) |

### QueuePreview

| Field | Type | Required | Limits and meaning |
|---|---|---|---|
| `queueId` | string | yes | Matched active Queue ID |
| `orgId` | string | yes | Owning Organization ID |
| `orgNameAr` | string or null | yes | Arabic Organization name, or `null` |
| `orgNameEn` | string or null | yes | English Organization name, or `null` |
| `queueNameAr` | string or null | yes | Arabic Queue name, or `null` |
| `queueNameEn` | string or null | yes | English Queue name, or `null` |
| `status` | string | yes | `"open"`, `"paused"`, `"draining"`, or `"closed"` |
| `waitingCount` | integer | yes | Current count of `Waiting` Tickets (`>= 0`) |
| `hasActiveTicket` | boolean | yes | `true` if a Ticket is currently `Called` or `Serving` (used for preview ETA per `R-16`) |
| `effectiveAvgServiceMinutes` | number | yes | Current server-owned Adaptive ETA average (`R-16`) |
| `capacityCap` | integer or null | yes | Configured session cap (`R-05`), or `null` |
| `countedSessionTickets` | integer | yes | Current non-canceled Tickets issued in this session (`>= 0`) |
| `existingTicketId` | string or null | yes | Caller's existing active Ticket ID in this Queue (`R-08`), or `null` |

### PublicQueueProjection

| Field | Type | Required | Limits and meaning |
|---|---|---|---|
| `queueId` | string | yes | Queue ID |
| `orgId` | string | yes | Owning Organization ID |
| `orgNameAr` | string or null | yes | Arabic Organization name, or `null` |
| `orgNameEn` | string or null | yes | English Organization name, or `null` |
| `queueNameAr` | string or null | yes | Arabic Queue name, or `null` |
| `queueNameEn` | string or null | yes | English Queue name, or `null` |
| `status` | string | yes | `"open"`, `"paused"`, `"draining"`, or `"closed"` |
| `sessionId` | string or null | yes | Current Queue session ID, or `null` |
| `effectiveAvgServiceMinutes` | number | yes | Server-computed Adaptive ETA average (`R-16`, `TR-07`) |
| `alertThreshold` | integer | yes | Approaching-turn people-ahead threshold mirrored from `QueueConfig` (`1`–`10`, zero PII; clients default absent values on older docs to `2` per `R-05`, `R-17`, `AD-12`) |
| `capacityCap` | integer or null | yes | Configured session cap, or `null` |
| `countedSessionTickets` | integer | yes | Current non-canceled Tickets in this session (`>= 0`) |
| `waitingTicketIds` | string[] | yes | Ordered opaque `Waiting` Ticket IDs (zero Customer PII per `AD-04`, `TR-14`) |
| `nowServingNumber` | string or null | yes | Ticket number of currently `Called`/`Serving` Ticket (e.g., `"A-017"`), or `null` |
| `activeTicketStatus` | string or null | yes | `"called"`, `"serving"`, or `null` |
| `updatedAt` | string | yes | Firestore `Timestamp` of last projection mutation |

### Ticket

| Field | Type | Required | Limits and meaning |
|---|---|---|---|
| `ticketId` | string | yes | Opaque Ticket ID |
| `queueId` | string | yes | Parent Queue ID |
| `orgId` | string | yes | Parent Organization ID |
| `sessionId` | string | yes | Queue session ID in which Ticket was issued |
| `orgNameAr` | string or null | yes | Denormalized Arabic Organization name for History (`R-20`), or `null` |
| `orgNameEn` | string or null | yes | Denormalized English Organization name for History (`R-20`), or `null` |
| `queueNameAr` | string or null | yes | Denormalized Arabic Queue name, or `null` |
| `queueNameEn` | string or null | yes | Denormalized English Queue name, or `null` |
| `ticketNumber` | string | yes | Formatted number (`[PREFIX]-001`, continuing past `999` per `R-14`) |
| `sequenceNumber` | integer | yes | Positive integer ordering sequence within `sessionId` (`>= 1`) |
| `isWalkIn` | boolean | yes | `true` for Staff-added Walk-in Tickets (`R-11`), `false` for app Tickets |
| `customerUid` | string or null | yes | Owning Customer `uid` (scrubbed to `null` on account deletion per `TR-12`), or `null` for Walk-in |
| `displayLabel` | string or null | yes | Customer Display Name (anonymized to `"Deleted User"` per `TR-12`), optional Walk-in label (`R-11`), or `null` |
| `status` | string | yes | `"waiting"`, `"called"`, `"serving"`, `"completed"`, `"completed_auto_closed"`, `"missed"`, or `"canceled"` |
| `joinedAt` | string | yes | ISO 8601 UTC timestamp (Firestore `Timestamp` in reads) |
| `calledAt` | string or null | yes | Server timestamp of latest call/recall, or `null` |
| `graceExpiresAt` | string or null | yes | Server timestamp when current Grace Timer expires, or `null` |
| `servingStartedAt` | string or null | yes | Server timestamp when `Serving` began, or `null` |
| `completedAt` | string or null | yes | Server timestamp when `Completed` or `Completed (auto-closed)`, or `null` |
| `finalizedAt` | string or null | yes | Server timestamp when Ticket reached any terminal status, or `null` |
| `waitDurationSeconds` | integer or null | yes | `servingStartedAt - joinedAt` in seconds once served, or `null` |
| `serviceDurationSeconds` | integer or null | yes | `completedAt - servingStartedAt` in seconds on manual `Completed` (`null` on `completed_auto_closed` per `R-13`) |
| `reviewed` | boolean | yes | `true` once Customer submitted `API-18` (`TR-14` mirror flag) |

### DailyQueueStats

| Field | Type | Required | Limits and meaning |
|---|---|---|---|
| `orgId` | string | yes | Owning Organization ID |
| `queueId` | string | yes | Queue ID |
| `dateCairo` | string | yes | `"YYYY-MM-DD"` calendar key in `Africa/Cairo` (`AD-06`) |
| `completedCount` | integer | yes | Count of manually `Completed` Tickets (`>= 0`) |
| `autoClosedCount` | integer | yes | Count of `Completed (auto-closed)` Tickets (`>= 0`, excluded from completion rate and avg service duration per `R-19`) |
| `missedCount` | integer | yes | Count of `Missed` Tickets (`>= 0`) |
| `canceledCount` | integer | yes | Count of `Canceled` Tickets (`>= 0`) |
| `totalWaitSeconds` | integer | yes | Sum of `waitDurationSeconds` across served Tickets (`>= 0`) |
| `waitSampleCount` | integer | yes | Denominator for Average Wait Time (`>= 0`) |
| `totalValidServiceSeconds` | integer | yes | Sum of valid `serviceDurationSeconds` (`R-16`, `R-19`) (`>= 0`) |
| `validServiceSampleCount` | integer | yes | Denominator for Average Service Duration (`>= 0`) |
| `hourlyCounts` | object | yes | Map of zero-padded `Africa/Cairo` hour (`"00"`–`"23"`) to Ticket volume integer (`R-19`) |
| `updatedAt` | string | yes | Firestore `Timestamp` of latest aggregate update |

### Review

| Field | Type | Required | Limits and meaning |
|---|---|---|---|
| `reviewId` | string | yes | Opaque Review ID |
| `orgId` | string | yes | Reviewed Organization ID |
| `queueId` | string | yes | Reviewed Queue ID |
| `ticketId` | string | yes | Associated `Completed` Ticket ID |
| `ticketNumber` | string | yes | Associated Ticket number (never exposes Customer email per `R-21`) |
| `rating` | integer | yes | Star rating (`R-21`) |
| `comment` | string or null | yes | Optional Customer comment (`R-21`), or `null` |
| `createdAt` | string | yes | Firestore `Timestamp` of submission |

### StartupConfig

| Field | Type | Required | Limits and meaning |
|---|---|---|---|
| `maintenance_enabled` | boolean | yes | `true` displays blocking localized maintenance screen (`TR-22`); default `false` |
| `maintenance_message_ar` | string | yes | Arabic maintenance notice |
| `maintenance_message_en` | string | yes | English maintenance notice |
| `min_supported_build_number` | integer | yes | Minimum Android `versionCode` allowed to run (`>= 1`); default `1` |
| `update_download_url` | string | yes | HTTPS URL for downloading patched APK (GitHub Releases / App Distribution) |

## Webhooks and events

| ID | Name | Sent by | Received by | When | Serves |
|---|---|---|---|---|---|
| EV-01 | `autoSkipGraceTimer` | `Command API` (via `Cloud Tasks`) | `Timer Worker` | Scheduled at `graceExpiresAt` on `API-21` (`callNext` or `recall`) | TR-04, NFR-05 |
| EV-02 | `hourlyMaintenanceSweep` | `Cloud Scheduler` (`Africa/Cairo`) | `Maintenance Scheduler` | Every hour on the hour (`0 * * * *`) in `Africa/Cairo` | TR-05, TR-11, TR-15 |
| EV-03 | `turn_approaching` | `Notification Dispatcher` (via `FCM`) | Customer `Mobile App` | Once per Ticket when queue movement drops `peopleAhead <= alertThreshold` while `Waiting` | TR-09, TR-18, NFR-04 |
| EV-04 | `turn_called` | `Notification Dispatcher` (via `FCM`) | Customer `Mobile App` | Immediately when Ticket transitions to `Called` (`callNext` or `recall`) | TR-09, TR-18, NFR-04 |
| EV-05 | `ticket_missed` | `Notification Dispatcher` (via `FCM`) | Customer `Mobile App` | Immediately when Ticket transitions to `Missed` (manual skip or `EV-01` auto-skip) | TR-09, TR-18, NFR-04 |
| EV-06 | `queue_paused` | `Notification Dispatcher` (via `FCM`) | Customer `Mobile App` | When Staff/Admin pauses a Queue (`API-20`) with `Waiting` app Tickets | TR-09, TR-18, NFR-04 |
| EV-07 | `queue_closed_canceled` | `Notification Dispatcher` (via `FCM`) | Customer `Mobile App` | When Staff/Admin runs `closeCancel` (`API-20`) or midnight reset (`EV-02`) cancels active app Tickets | TR-05, TR-09, TR-18, NFR-04 |

---

### EV-01: `autoSkipGraceTimer`

- **Channel:** Firebase Cloud Functions 2nd Gen `onTaskDispatched` (`europe-west3`), enqueued via `firebase-admin/functions` `taskQueue("autoSkipGraceTimer")` with `scheduleTime = graceExpiresAt`.
- **Verification:** Google Cloud IAM OIDC service-account token enforced automatically by Cloud Functions 2nd Gen; unauthenticated HTTP invocations are rejected.
- **Payload fields:**

| Field | Type | Required | Limits and meaning |
|---|---|---|---|
| `orgId` | string | yes | Organization ID |
| `queueId` | string | yes | Queue ID |
| `ticketId` | string | yes | Target `Called` Ticket ID |
| `callNonce` | string | yes | UUID v4 matching the Ticket's current `callNonce` (`AD-02`) |
| `graceExpiresAt` | string | yes | ISO 8601 UTC scheduled expiry timestamp |

Example payload (`request.data`):

```json
{
  "orgId": "org_11223344556677889900",
  "queueId": "que_aa11bb22cc33dd44ee55",
  "ticketId": "tkt_9012a3b4c5d6e7f8g9h0",
  "callNonce": "7f3c9b10-4e2a-4c8d-9b1f-2a3b4c5d6e7f",
  "graceExpiresAt": "2026-12-17T09:45:00Z"
}
```

- **Order, retries, duplicates & catching up:** Executed within `NFR-05`. Cloud Tasks retries non-2xx responses up to **5** max attempts (`minBackoffSeconds: 5`, `maxBackoffSeconds: 30`, `maxDoublings: 2`, `dispatchDeadlineSeconds: 60`). Duplicate or late deliveries are safely ignored inside the Firestore transaction: if the Ticket is no longer `called` or `Ticket.callNonce != callNonce`, `Timer Worker` returns `200` no-op (`AD-02`). On valid expiry, marks Ticket `missed`, clears active slot without calling next (`R-12`), updates `PublicQueueProjection` and `DailyQueueStats`, auto-closes `Draining` Queue if last active, and dispatches `EV-05`.

---

### EV-02: `hourlyMaintenanceSweep`

- **Channel:** Firebase Cloud Functions 2nd Gen `onSchedule` (`schedule: "0 * * * *"`, `timeZone: "Africa/Cairo"`, `region: "europe-west3"`). Exactly 1 job per environment (`staging` and `prod` = 2 of 3 free billing-account jobs per `AD-03`).
- **Verification:** Google Cloud Scheduler OIDC service-account token.
- **Payload fields:** None (triggered by scheduler tick; reads authoritative server UTC time converted to `Africa/Cairo`).
- **Behavior, order, retries, duplicates & catching up:**
  - Every hour: queries `Serving` Tickets exceeding the `R-13` stuck threshold, atomically marks each `completed_auto_closed`, updates `DailyQueueStats.autoClosedCount` (excluding duration from Adaptive ETA and avg service duration per `R-13`, `TR-05`), and clears the Queue's active slot.
  - When `Africa/Cairo` hour equals `00` (`TR-05`): runs idempotent midnight reset across all non-`Closed` Queues (cancels `Waiting`/`Called` Tickets, auto-closes `Serving` Tickets, sets Queue `closed`, clears `PublicQueueProjection`, dispatches `EV-07`), then standard-deletes in batches expired Tickets (`TR-11`), expired/revoked Staff invites (`TR-11`), and stale Rate-Limit Counters (`AD-03`, `AD-08`).
  - Retries/recovery: Every transition and delete is idempotent; unhandled errors emit structured logs triggering developer alerts (`TR-23`), and developers can safely re-trigger the sweep manually without duplicate cancellations.

---

### EV-03 – EV-07: Customer FCM Push Events

- **Channel:** `FCM` HTTP v1 API via `firebase-admin` `messaging().send()` (`EXT-02`), targeting `UserAccount.fcmToken` on Android notification channel `dawr_queue_alerts` (`priority: "high"`).
- **Verification:** Authenticated server-to-FCM call via Firebase Admin SDK; Android clients verify message origin via Google Play Services.
- **Shared payload structure** (strictly under FCM's 4096-byte single-device limit; `notification.title` and `notification.body` localized server-side into `UserAccount.language` per `TR-09`, `TR-18`; all `data` values are strings per FCM HTTP v1 rules):

| Field | Type | Required | Limits and meaning |
|---|---|---|---|
| `notification.title` | string | yes | Localized Arabic or English alert title |
| `notification.body` | string | yes | Localized Arabic or English alert body (includes `ticketNumber`, Queue name, and Grace Timer for `EV-04`) |
| `android.priority` | string | yes | `"high"` |
| `android.notification.channelId` | string | yes | `"dawr_queue_alerts"` |
| `data.eventType` | string | yes | One of `"turn_approaching"` (`EV-03`), `"turn_called"` (`EV-04`), `"ticket_missed"` (`EV-05`), `"queue_paused"` (`EV-06`), `"queue_closed_canceled"` (`EV-07`) |
| `data.eventId` | string | yes | UUID v4 for client-side foreground deduplication against stream-diff alerts (`AD-12`) |
| `data.ticketId` | string | yes | Target Customer Ticket ID for tap deep-linking |
| `data.queueId` | string | yes | Parent Queue ID |
| `data.ticketNumber` | string | yes | Formatted Ticket number (e.g., `"A-019"`) |
| `data.graceExpiresAt` | string | no | Present on `EV-04` (`turn_called`): ISO 8601 UTC Grace Timer expiry; empty string otherwise |
| `data.reason` | string | no | Present on `EV-07` (`queue_closed_canceled`): `"manual_close"` or `"midnight_reset"` |

Example FCM payload (`EV-04` `turn_called` in Arabic):

```json
{
  "token": "fcm_tok_example_9a8b7c",
  "notification": {
    "title": "حان دورك الآن! — A-019",
    "body": "يرجى التوجه إلى شباك الشهادات خلال 3 دقائق."
  },
  "android": {
    "priority": "high",
    "notification": {
      "channelId": "dawr_queue_alerts"
    }
  },
  "data": {
    "eventType": "turn_called",
    "eventId": "9a1b2c3d-4e5f-6a7b-8c9d-0e1f2a3b4c5d",
    "ticketId": "tkt_9012a3b4c5d6e7f8g9h0",
    "queueId": "que_aa11bb22cc33dd44ee55",
    "ticketNumber": "A-019",
    "graceExpiresAt": "2026-12-17T09:45:00Z"
  }
}
```

- **Order, retries, duplicates & catching up:** Dispatched inline best-effort right after Firestore transaction commit (`AD-07`, `NFR-04`). No server-side retry queue on FCM failure: if a push is delayed or dropped (or OS permission denied), `Mobile App` catches up immediately via live Firestore snapshots (`API-23`, `API-24`) and fires local stream-diff in-app alerts/chimes (`AD-12`). `EV-03` (`turn_approaching`) sets `approachingAlertSent = true` atomically before dispatch so it fires at most once per Ticket (`TR-09`). If FCM returns `messaging/registration-token-not-registered`, `Notification Dispatcher` logs the stale token without throwing.

## Outside APIs

| ID | Service and what is used | Version | Called by | Limits | If it fails | Official docs, date checked |
|---|---|---|---|---|---|---|
| EXT-01 | **Firebase Auth & Google Sign-In:** Email+Password, Google OAuth, ID token verification, Custom Claims (`setCustomUserClaims`), user deletion | FlutterFire Auth 7.x / `firebase-admin` 14.x / `google_sign_in` 7.x | `Mobile App`, `Command API` | Custom Claims max 1000 bytes; ID token TTL 1 hour | Google Sign-In failure falls back to Email+Password; Auth outage blocks sign-in and new mutations while offline views remain readable (`TR-06`) | [Firebase Auth Custom Claims](https://firebase.google.com/docs/auth/admin/custom-claims), 2026-12-17 |
| EXT-02 | **Firebase Cloud Messaging (FCM):** HTTP v1 single-device Android push delivery (`messaging().send()`) | HTTP v1 via `firebase-admin` 14.x / `firebase_messaging` 17.x | `Notification Dispatcher` | 4096 bytes max payload per device token; subject to Android Doze throttling | Error logged without rolling back state (`AD-07`); live Firestore snapshots and in-app stream-diff banners/chimes continue working (`AD-12`) | [FCM HTTP v1 Messages](https://firebase.google.com/docs/cloud-messaging/concept-options), 2026-12-17 |
| EXT-03 | **Gmail SMTP:** Outbound TLS Staff invitation emails (`smtp.gmail.com:465` SSL/TLS or `587` STARTTLS with Google App Password from `Secret Manager`) | SMTP over TLS via `nodemailer` 10.x | `Email Dispatcher` | Daily cap per [TRD.md](TRD.md) Outside services; 10s connection/send timeout; invoked at most once per `DB-15` invite record strictly outside retried Firestore transactions | `API-07` still succeeds, logs structured alert (`TR-23`), and returns `inviteCode` with `emailSent: false` for manual sharing (`TR-08`); retries never resend email or infer `emailSent: true` on timeout, failure, in-progress delivery, or unrecorded interruption | [Gmail SMTP Settings](https://support.google.com/mail/answer/7126229), 2026-12-17 |
| EXT-04 | **Google Play Integrity (via Firebase App Check):** Outside-Play APK attestation using release keystore SHA-256 fingerprint | `firebase_app_check` 0.5.x / `firebase-functions` 7.x (`enforceAppCheck`) | `Mobile App`, `Command API`, `Access Rules` | GMS Android devices only (`AD-14`); monitor mode in M1, enforced in M2 (`TR-16`) | Unattested or non-GMS devices receive `app_check_failed` in M2; visitors served via Staff Walk-in flow (`R-11`, `AD-14`) | [Firebase App Check Play Integrity](https://firebase.google.com/docs/app-check/android/play-integrity-provider), 2026-12-17 |
| EXT-05 | **Firebase Remote Config:** Launch-time maintenance banner and minimum Android build gate (`API-31`) | `firebase_remote_config` 7.x | `Mobile App` | Free fetch quota per [ARCHITECTURE.md](ARCHITECTURE.md) (`AD-09`); 15 min fetch interval `prod` / 5 min `staging` (lower than Firebase's 12h default, safe at `NFR-01` load) | Falls back silently to last cached config or bundled defaults so offline app startup is not blocked (`TR-22`) | [Firebase Remote Config Loading](https://firebase.google.com/docs/remote-config/loading), 2026-12-17 |

## Versioning and compatibility

- **Breaking changes:** Removing or renaming a Callable, removing or renaming a response/snapshot field, narrowing an input limit, changing a field's type, or changing an `errorCode` meaning for existing callers.
- **Non-breaking changes (what clients must tolerate):** Adding new optional request fields, adding new response or Firestore document fields (clients must ignore unknown JSON keys), adding new enum values or new `details.errorCode` values (clients must map unknown error codes to a localized generic error fallback).
- **Retirement policy:** Existing Callables evolve additively only. Any breaking replacement deploys under a new function name (`<name>V2`) running side-by-side with the old Callable for at least **30 days** — or until `min_supported_build_number` in `Firebase Remote Config` (`API-31`) blocks all older APK builds that still call the deprecated operation. Once zero supported builds depend on it, the old Callable is removed and recorded in `Removed operations`. Release mechanics belong in [GIT_WORKFLOW.md](GIT_WORKFLOW.md).

## Coverage

Every P0 and P1 `TR` from [TRD.md](TRD.md) requiring a cross-process interface:

| TR | Served by | State |
|---|---|---|
| TR-01 | API-01, API-04, API-05, API-07, API-08, API-09, API-10, API-11, API-12, API-14, API-20, API-21, API-22, API-25, API-26 | Met |
| TR-02 | API-11, API-13, API-14, API-15, API-16 | Met |
| TR-03 | API-12, API-16, API-17, API-19, API-20, API-21 | Met |
| TR-04 | API-21, EV-01, EV-05 | Met |
| TR-05 | EV-02, EV-07 | Met |
| TR-06 | API-23, API-24, API-25, API-26, API-27 | Met |
| TR-07 | API-21, API-24 | Met |
| TR-08 | API-07, EXT-03 | Met |
| TR-09 | API-02, EV-03, EV-04, EV-05, EV-06, EV-07, EXT-02 | Met |
| TR-10 | API-18, API-21 (`recall`), API-25 (QR data for on-device poster), API-28, API-29, API-30 | Met |
| TR-11 | EV-02, API-28 | Met |
| TR-12 | API-03, API-06 | Met |
| TR-14 | API-03, API-18, API-22, API-24, API-25, API-26, API-27, API-30 | Met |
| TR-15 | API-09, API-15, API-16, EV-02 | Met |
| TR-16 | EXT-04 | Met |
| TR-18 | API-01, API-02, API-04, API-05, API-11, API-12, API-15, API-22, API-24, EV-03, EV-04, EV-05, EV-06, EV-07 | Met |
| TR-22 | API-31, EXT-05 | Met |

Requirements needing no interface:

| TR | Why it needs no interface |
|---|---|
| TR-13 | Greenfield v1 launch with zero legacy data migration (`DATABASE.md (planned)`) |
| TR-17 | On-device Flutter Android compatibility and responsive phone/tablet layout (`ARCHITECTURE.md`) |
| TR-19 | On-device WCAG AA contrast, font scaling, and icon/label accessibility (`ARCHITECTURE.md`) |
| TR-20 | Cloud infrastructure co-location, Artifact Registry cleanup, and billing governance (`ARCHITECTURE.md`, [GIT_WORKFLOW.md](GIT_WORKFLOW.md)) |
| TR-21 | Release rollback workflow and local `Backup CLI` export/restore scripts ([GIT_WORKFLOW.md](GIT_WORKFLOW.md)) |
| TR-23 | Internal Cloud Monitoring and Crashlytics developer alerting (`ARCHITECTURE.md`) |

## Open questions

None — all v1 interface decisions are settled (rate limits finalized in [SECURITY.md](SECURITY.md)); nothing blocks the build.

## Related documents

- [PRD.md](PRD.md)
- [TRD.md](TRD.md)
- [ARCHITECTURE.md](ARCHITECTURE.md)
- [DATABASE.md](DATABASE.md)
- [SECURITY.md](SECURITY.md)
- [GIT_WORKFLOW.md](GIT_WORKFLOW.md)

## Change log

| Version | Date | Change |
|---|---|---|
| 1.0 | 2026-12-17 | Initial API specification created from PRD.md, TRD.md v1.0, and ARCHITECTURE.md v1.0 following three-round interface design interview |
| 1.1 | 2026-12-17 | Clarified `requestId` deduplication uses a dedicated 24-hour idempotency record (`DB-15`) and `API-03` severs zero-PII Review linkage via Ticket anonymization; linked `DATABASE.md` |
| 1.2 | 2026-12-17 | Aligned with `SECURITY.md` v1.0: added `email_not_verified` gate on `API-04`/`API-09`, `auth_time <= 300s` re-auth on `API-06`, settled rate limits (`5/60s` on `API-16`/`API-09`, `10/24h` per-Org email cap + escaping on `API-07`), and linked `SECURITY.md` |
| 1.3 | 2026-12-19 | Reconciled `API-07` (`createStaffInvite`) two-phase commit and post-commit `EXT-03` delivery replay semantics (GitHub `#36` under `SPEC-2.1`): separated committed `DB-05`/`DB-06`/`DB-14`/`DB-15` state from post-commit SMTP recording, added the 8-case replay decision table, and documented caller isolation, simultaneous/repeated 24h behavior, and client/fake/retention/access impacts |
