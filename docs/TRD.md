# TRD: DAWR (دور)

**Status:** Approved · **Version:** 1.0 · **Date:** 2026-12-17 · **Owner:** Engineering Lead (Ali) · **Reviewers:** Co-developer · **Source:** [PRD.md](PRD.md)

## Technical summary

DAWR is a bilingual (Arabic RTL / English LTR) virtual queue management mobile application built on Flutter with a Firebase backend in `europe-west3` (Frankfurt), operating on a strict zero-cost budget for v1. It connects Android mobile clients to real-time queue synchronization, server-side Cloud Functions for atomic ticket transitions and scheduled jobs, Firebase Cloud Messaging (FCM) for push alerts, Google Sign-In for OAuth, Gmail SMTP for Staff email invitations, and Firebase App Distribution / GitHub Releases for zero-cost APK delivery. The hardest technical requirements to meet within the tight Milestone 1 schedule are guaranteeing strictly atomic queue numbering and state transitions across app and walk-in tickets, executing offline-safe server-side auto-skip grace timers and `Africa/Cairo` midnight resets accurately, and keeping Firebase Blaze usage within the no-cost tier while honoring real-time latency targets on Egyptian 4G networks.

## Technical requirements

### Behaviour and state integrity

**TR-01 (R-01, R-03, R-04, R-05): Account roles, Organization caps, Queue rules, and Staff assignments must be enforced server-side.** Modified clients must not be able to switch account roles, exceed Organization caps, operate unassigned Queues, or bypass Queue configuration validation. Design: [SECURITY.md](SECURITY.md).

**TR-02 (R-06, R-08): QR payload and Fallback Queue Code lookups must be validated server-side.** Regenerating a Queue's QR code or archiving a Queue must immediately reject the previous QR payload and Fallback Queue Code for new joins while leaving already-issued active Tickets unaffected. Design: API.md (planned).

**TR-03 (R-08, R-10, R-11, R-12, R-15, Goals: Physical-to-digital parity): All Queue and Ticket state mutations must execute atomically and be safe to retry.** Concurrent joins, Walk-in additions, self-cancellations, calls, starts, completions, skips, and recalls must never issue duplicate Ticket numbers, exceed capacity caps, allow a Customer to breach active-Ticket or rejoin-cooldown limits, or place more than one Ticket per Queue in `Called` or `Serving` status simultaneously. Design: DATABASE.md (planned), API.md (planned).

**TR-04 (R-12): Auto-Skip Grace Timer expiry must execute server-side.** When a `Called` Ticket's Grace Timer reaches `0:00` before `Start Serving` is recorded, the backend must transition the Ticket to `Missed`, clear the active slot, and trigger the missed notification within NFR-05 even if the Staff device is offline or closed—without automatically calling the next Ticket. Design: ARCHITECTURE.md (planned).

**TR-05 (R-13, R-14): Stuck-ticket auto-close and daily session resets must run on an authoritative server schedule.** The backend must transition `Serving` Tickets exceeding the PRD stuck duration to `Completed (auto-closed)` and run the daily Queue Session reset at `00:00` in the `Africa/Cairo` IANA timezone, automatically honoring Egyptian Daylight Saving Time changes. Design: ARCHITECTURE.md (planned).

**TR-06 (R-09, R-18): Clients must maintain live synchronization and lock mutations while offline.** Connected clients must receive live Queue and Ticket updates within NFR-02, continue displaying the last synced read-only state with an offline banner when connectivity drops, disable all queue-mutating actions while offline, and automatically re-sync within NFR-02 upon reconnection without requiring an app restart. Design: ARCHITECTURE.md (planned).

**TR-07 (R-16, Goals: Deliver trustworthy wait estimates): Adaptive ETA must be computed deterministically from server-recorded timestamps.** Rolling-window updates, outlier filtering, cold-start fallback, exclusion of `Completed (auto-closed)` durations, and paused-state suppression must produce identical estimates across all connected devices and preserve raw timestamps so wait-time accuracy can be verified against the PRD median-error target. Design: ARCHITECTURE.md (planned).

**TR-08 (R-04, agreed in interview): Staff email invitations must degrade gracefully to shareable invite codes.** Outbound Staff invitation emails must be sent via Gmail SMTP using a dedicated free project Gmail account and App Password; if SMTP delivery fails or is throttled, invite creation must still succeed and return the single-use invite code so the Admin can share it manually. Design: API.md (planned).

**TR-09 (R-17): Push notifications must be dispatched server-side in the Customer's selected app language.** FCM push payloads for eligible Queue and Ticket transitions must be triggered server-side within NFR-04, sending the approaching-turn alert at most once per Ticket, while local in-app banners and sounds continue to trigger when OS push permission is denied. Design: API.md (planned).

**TR-10 (R-07, R-19, R-20, R-21): P1 reporting, history, reviews, and poster export must enforce role boundaries and empty-state safety.** Bilingual QR poster image/PDF generation must run on-device; Admin Analytics aggregations must group peak hours by `Africa/Cairo` time and render clean empty states on zero activity; Customer History queries must return finalized Tickets within the retention window (TR-11); and post-service Reviews must enforce single immutable submission within the R-21 eligibility window. Design: API.md (planned), DATABASE.md (planned).

### Data and retention

**TR-11 (R-02, R-20, agreed in interview): Historical Tickets and expired invites must follow automated retention limits.** Ticket records (including optional Walk-in labels) must be retained for **12 months** and automatically purged afterward; expired or revoked Staff invites must be purged automatically after **30 days**. Design: DATABASE.md (planned).

**TR-12 (R-02, agreed in interview): In-app account deletion must cancel active turns, enforce Organization closure, and erase PII automatically.** Deletion must require explicit re-confirmation, immediately transition a Customer's active `Waiting` or `Called` Tickets to `Canceled`, block an Organization Admin's deletion until all Queues are closed and the Organization is deleted (no Admin-transfer flow in v1), and trigger automated erasure of personal data completing within the R-02 erasure ceiling `(assumed: executes automatically upon confirmation)` while anonymizing retained Ticket and Review references to `"Deleted User"`. Design: [SECURITY.md](SECURITY.md), DATABASE.md (planned).

**TR-13 (agreed in interview): No legacy data migration is required for v1.** DAWR launches as a greenfield system with zero external datasets to import `(assumed)`. Design: DATABASE.md (planned).

### Security and privacy

**TR-14 (R-12, R-21, Quality expectations: Privacy & App Store compliance): Personal contact data and private Reviews must be isolated server-side.** Authorization rules must prevent Staff, Admins, or other Customers from reading a Customer's email address, authentication provider ID, or push token, and must restrict Review reads exclusively to Organization Admins of the reviewed Organization. Design: [SECURITY.md](SECURITY.md).

**TR-15 (agreed in interview): Queue discovery and join actions must be rate-limited server-side.** Fallback Queue Code lookups and Queue joins must enforce per-user/device rate limits `(assumed: baseline of 10 attempts per minute per user/device)` to prevent brute-force code guessing and queue spam. Design: [SECURITY.md](SECURITY.md).

**TR-16 (Quality expectations: Privacy & App Store compliance, agreed in interview): Public privacy disclosure and client attestation must precede public v1 distribution.** A static Privacy Policy page must be hosted at no cost (Firebase Hosting or GitHub Pages) and linked from onboarding and Settings, and Firebase App Check must be enforced before Milestone 2 public APK distribution. Design: [SECURITY.md](SECURITY.md).

### Compatibility and accessibility

**TR-17 (Quality expectations: Platforms, agreed in interview): v1 must target Android 8.0+ (API 26) phones and scale cleanly on tablets.** The single Flutter codebase must run cleanly on Android 8.0+ phones (primary form factor) and scale responsively on Android tablets without a separate tablet UI, while avoiding Android-only lock-in that would block future **iOS 15.0+** activation. Design: ARCHITECTURE.md (planned).

**TR-18 (R-22, Quality expectations: Languages & RTL): Bilingual RTL/LTR switching must apply live across the app.** Changing language between Arabic (RTL) and English (LTR) must immediately update layout mirroring, navigation icons, formatting, dual-language Organization/Queue name fallbacks, and subsequent notification language without signing out. Design: ARCHITECTURE.md (planned).

**TR-19 (Quality expectations: Accessibility): UI screens must meet baseline visual and scaling accessibility.** All views must satisfy WCAG AA contrast ratios, support OS font scaling without clipping Ticket numbers or primary single-tap operator buttons, and pair status colors with icons and localized text labels. Design: ARCHITECTURE.md (planned).

### Operations, rollback, and cost governance

**TR-20 (agreed in interview): Cloud hosting must remain co-located in `europe-west3` and governed to $0/month.** All Firebase database and Cloud Functions deployments must be co-located in **`europe-west3` (Frankfurt)**, enforce an automated Google Cloud Artifact Registry cleanup policy retaining at most **3** recent container image versions, and configure Google Cloud Billing alerts at **$1** and **$5** per month. Design: ARCHITECTURE.md (planned), [GIT_WORKFLOW.md](GIT_WORKFLOW.md).

**TR-21 (agreed in interview): Backend releases must support rapid rollback and pre-release backup snapshots.** A faulty Cloud Functions or security-rules deployment must be reversible within **15 minutes** without data loss, and a manual database export must be captured prior to each release. Design: [GIT_WORKFLOW.md](GIT_WORKFLOW.md).

**TR-22 (agreed in interview): The client must enforce remote maintenance and minimum-version checks on startup.** On launch, the app must read a lightweight remote configuration flag so developers can display a localized maintenance notice or block a broken APK build without waiting on app store controls. Design: ARCHITECTURE.md (planned).

**TR-23 (agreed in interview): Operational monitoring must alert both developers with defined response windows.** Alerts must fire on Crashlytics crash-free rate falling below NFR-06, Cloud Functions error rate exceeding **1%**, daily midnight reset job failures, Gmail SMTP delivery failures, and TR-20 billing thresholds; the two developers must respond within **4 hours** during **08:00–22:00 `Africa/Cairo`** and within **24 hours** overnight.

## Non-functional targets

| ID | Target | Conditions | How it is measured | Evidence kept |
|---|---|---|---|---|
| NFR-01 | System must sustain up to **10** active Organizations, **100** concurrent active Tickets, and burst joins of **20 Tickets/minute** (~**5,000** Tickets/year) without errors or exceeding Firebase Blaze free-tier quotas | Staging environment in `europe-west3` simulating concurrent joins, walk-ins, and active listeners | Automated load script against Emulator Suite / staging + Firebase usage dashboard check | Load test report with date, build ID, and quota screenshot |
| NFR-02 | 95% of live Queue position, status, Adaptive ETA updates, and post-offline resyncs must appear on connected Android devices within **2 seconds** | Standard 4G mobile network in Egypt on Android devices under NFR-01 load | Timed end-to-end tests between Staff and Customer physical Android devices | QA timing log with build ID and date |
| NFR-03 | 95% of QR scan and Fallback Queue Code joins must assign a Ticket and open the Live Ticket screen within **3 seconds** | Standard 4G mobile network in Egypt on supported Android devices (`TR-17`) under NFR-01 load | Instrumented end-to-end join timing test on real Android devices | QA test report with p95 latency and build ID |
| NFR-04 | 95% of FCM push notifications (`R-17`) must be dispatched by the backend within **5 seconds** of the triggering state change | Standard 4G network, Android app backgrounded or closed | Server dispatch timestamps vs. triggering state-write timestamps + real-device receipt check | Cloud Functions log excerpt and QA checklist |
| NFR-05 | Server-side Auto-Skip Grace Timer transitions (`TR-04`) must execute within **±15 seconds** of timer expiry (`0:00`) | Staff device offline or app closed while a Ticket is `Called` | Automated integration test and timed staging run comparing `called_at + grace_duration` vs. `missed_at` | Integration and staging run log with measured deltas |
| NFR-06 | Mobile client must achieve **0 crashes** in pre-release QA/pilot tests and maintain **≥ 99.5%** crash-free sessions in production | Active Android sessions across supported devices (`TR-17`) | Pre-release QA execution + continuous Firebase Crashlytics telemetry | Release QA sign-off and weekly Crashlytics report |
| NFR-07 | Core backend services must maintain **≥ 99.5%** availability, restricting planned maintenance windows to **02:00–05:00 `Africa/Cairo`** | Inheriting Firebase regional SLA in `europe-west3` | Firebase Status and Cloud Monitoring uptime tracking | Monthly availability summary |
| NFR-08 | Recovery from a severe deployment or data incident must complete within **4 hours** (RTO), relying on Firebase built-in replication and the latest pre-release export (`TR-21`) | Staging restore verification prior to Milestone 2 | Timed manual restore drill on staging Firebase project | Restore drill log with date and elapsed time |

## Constraints and dependencies

### Constraints

- **Required stack:** Single Flutter codebase and Firebase backend services (Authentication, database, Cloud Functions, Cloud Messaging, Hosting, Crashlytics, App Distribution, App Check), co-located in `europe-west3` (TR-20).
- **Budget:** Strict **$0** total cost for v1—Firebase Blaze plan operated strictly within its no-cost usage tier (governed by TR-20), zero paid SMS/WhatsApp providers, zero paid domains, and zero paid store developer fees.
- **Team and timeline:** **2 developers** delivering **Milestone 1** (Android-only P0 live pilot via Firebase App Distribution / GitHub Releases) within **3 days**, followed by **Milestone 2** (full P0 + P1 Android release with App Check and Privacy Policy).
- **PRD scope deferral (budget-driven):** Public Google Play Store listing ($25 one-time) and public iOS release—including Apple App Store distribution, APNs push notifications, and Sign in with Apple (`R-01`, `R-17`, `Quality expectations`)—require either $99/year Apple Developer Program enrollment or an accredited university Apple Developer Educational Fee Waiver plus macOS/Xcode, and are therefore deferred out of v1 without modifying [PRD.md](PRD.md).
- **Zero-hardware constraint:** No kiosks, thermal ticket printers, or waiting-room TV displays.

### Outside services and main dependencies

| Dependency | Used for | Version | Limits | Cost and licence | If it fails |
|---|---|---|---|---|---|
| Firebase (Auth, Database, Cloud Functions, Hosting, Crashlytics, App Check) | Core backend, auth, live sync, scheduled jobs, static privacy page, telemetry | Current stable FlutterFire / Firebase SDKs | Blaze no-cost usage tier (e.g., 50K reads/day, 20K writes/day, 2M function calls/mo) | $0/mo within free tier (Blaze billing card required; governed by TR-20) · Google ToS | Clients stay readable in offline mode (`TR-06`) with mutations disabled until service recovers |
| Firebase Cloud Messaging (FCM) | Android push notifications (`TR-09`) | Current stable FCM SDK | Subject to Google push throttling / device Doze policies | $0 · Google ToS | Live in-app position updates and in-app alert banners continue working while app is open |
| Google Sign-In | 1-tap Android OAuth (`R-01`) | Current stable Android SDK | Standard Google OAuth quotas | $0 · Google API ToS | Email + Password authentication remains fully operational |
| Gmail SMTP (App Password) | Outbound Staff invitation emails (`TR-08`) | SMTP over TLS (587/465) | ~500 emails/day on dedicated free Gmail account; anti-spam throttling risk | $0 forever · Google ToS | Invite creation still succeeds and returns the shareable invite code for manual sharing (`TR-08`) |
| Firebase App Distribution | Pilot Android APK delivery & tester update alerts | Current Firebase CLI / console | Up to 500 testers per project; uploaded builds expire after 150 days | $0 · Google ToS | Fall back to direct signed APK download via GitHub Releases |
| GitHub Releases | Public zero-cost Android APK download hosting | GitHub public/private releases | Standard GitHub release asset limits (2 GB/file) | $0 · GitHub ToS | Serve pilot APKs via Firebase App Distribution |

## Failure handling

| What fails | What the system must do | What the user sees |
|---|---|---|
| Device loses internet connectivity | Keep last synced Queue/Ticket state readable, block all queue-mutating actions, and auto-resync on reconnect (`TR-06`) | Persistent localized offline banner; mutating buttons disabled |
| Camera permission denied or poor lighting on QR scan | Allow seamless switch to manual Fallback Queue Code entry (`R-08`) | Clear permission explanation with direct button to enter Queue Code |
| Concurrent join hits capacity cap or duplicate join race | Resolve atomically server-side (`TR-03`), rejecting excess requests without issuing duplicate numbers | Localized capacity-reached message or button to open existing active Ticket |
| Customer taps `Leave Queue` while Staff taps `Call Next` / `Start Serving` | Serialize via atomic transaction (`TR-03`) so only one valid state transition commits | Both clients refresh to the winning state within NFR-02; losing action displays a clear status update |
| Staff device goes offline while a Ticket is `Called` | Execute Auto-Skip server-side within NFR-05 (`TR-04`) and re-sync Staff view on reconnect | Customer receives missed alert; Staff sees updated `Missed` status upon reconnecting |
| Daily midnight reset or stuck-ticket job errors | Log failure, trigger developer alert (`TR-23`), and allow idempotent manual/retry execution without duplicating cancellations | Any affected queue remains safely operable or displays maintenance notice (`TR-22`) if halted |
| Critical regression shipped in a pilot APK | Flip remote maintenance / minimum-version flag (`TR-22`) and roll back backend within TR-21 if backend-related | Localized maintenance or update-required screen directing user to install the patched APK |

## Test strategy and release gates

### Environments and test types

- **Environments:** Local **Firebase Emulator Suite** for fast automated tests; dedicated **`staging`** and **`prod`** Firebase projects (both in `europe-west3`) so verification never touches live venue data.
- **Automated tests (Emulator Suite):** Unit tests for Adaptive ETA (`TR-07`), localization/RTL formatting (`TR-18`), and validation rules; integration tests for atomic Queue/Ticket transitions (`TR-03`), server-side Auto-Skip (`TR-04`, `NFR-05`), midnight/stuck-ticket jobs (`TR-05`), Gmail SMTP fallback (`TR-08`), and account deletion erasure (`TR-12`); security-rules tests verifying role isolation, caps, and PII protection (`TR-01`, `TR-14`, `TR-15`).
- **Real-device and staging tests:** End-to-end physical-device verification on supported Android devices (`TR-17`) over 4G for Arabic RTL / English LTR mirroring (`TR-18`), WCAG AA & font scaling (`TR-19`), offline lock & reconnect (`TR-06`), latency targets (`NFR-02`–`NFR-04`), load validation (`NFR-01`), and a staging restore drill (`NFR-08`).

### Release gates

| Gate | Must pass | Evidence | Who signs off |
|---|---|---|---|
| G-01 (Milestone 1 — Android P0 Pilot) | All P0 automated unit, integration, and security-rules tests (`TR-01`–`TR-09`, `TR-11`–`TR-15`, `TR-17`–`TR-19`) pass on Emulator Suite; staging deploy verified; real Android device checks pass for `NFR-02`, `NFR-03`, `NFR-04`, `NFR-05`, and `NFR-06`; `TR-20`, `TR-21`, `TR-22`, and `TR-23` configured; signed APK uploaded to Firebase App Distribution | Emulator test logs, real-device QA checklist with build ID, staging billing/cleanup config screenshots | Engineering Lead (Ali) & Co-developer |
| G-02 (Milestone 2 — Full Android v1 Release, P0 + P1) | All G-01 checks plus P1 tests (`TR-10`) pass; `TR-16` (Firebase App Check and live Privacy Policy) active; `NFR-01` load test and `NFR-08` staging restore drill pass; `NFR-06` production pilot telemetry reviewed; signed release APK published on GitHub Releases and Firebase App Distribution | Full test report, load & restore drill logs, Privacy Policy URL verification, Crashlytics snapshot, release tag | Engineering Lead (Ali) & Co-developer |

## Requirement traceability

| PRD source | TR / NFR | Detailed in | Verified by |
|---|---|---|---|
| R-01 (P0) *(iOS Sign in with Apple deferred)* | TR-01, TR-17 | [SECURITY.md](SECURITY.md), ARCHITECTURE.md (planned) | G-01 |
| R-02 (P0) | TR-11, TR-12 | [SECURITY.md](SECURITY.md), DATABASE.md (planned) | G-01 |
| R-03 (P0) | TR-01 | API.md (planned), DATABASE.md (planned) | G-01 |
| R-04 (P0) | TR-01, TR-08, TR-11 | API.md (planned), [SECURITY.md](SECURITY.md) | G-01, G-02 |
| R-05 (P0) | TR-01, TR-03 | API.md (planned), DATABASE.md (planned) | G-01 |
| R-06 (P0) | TR-02 | API.md (planned), DATABASE.md (planned) | G-01 |
| R-07 (P1) | TR-10 | ARCHITECTURE.md (planned) | G-02 |
| R-08 (P0) | TR-02, TR-03, TR-15, NFR-03 | API.md (planned), [SECURITY.md](SECURITY.md) | G-01 |
| R-09 (P0) | TR-06, NFR-02 | ARCHITECTURE.md (planned) | G-01 |
| R-10 (P0) | TR-03 | API.md (planned), DATABASE.md (planned) | G-01 |
| R-11 (P0) | TR-03, TR-11 | API.md (planned), DATABASE.md (planned) | G-01 |
| R-12 (P0) | TR-03, TR-04, TR-14, NFR-05 | ARCHITECTURE.md (planned), DATABASE.md (planned) | G-01 |
| R-13 (P0) | TR-05 | ARCHITECTURE.md (planned), DATABASE.md (planned) | G-01 |
| R-14 (P0) | TR-05 | ARCHITECTURE.md (planned), DATABASE.md (planned) | G-01 |
| R-15 (P1) | TR-03, TR-04 | API.md (planned), DATABASE.md (planned) | G-02 |
| R-16 (P0) | TR-07 | ARCHITECTURE.md (planned), DATABASE.md (planned) | G-01 |
| R-17 (P0) *(iOS APNs deferred)* | TR-09, NFR-04 | API.md (planned), ARCHITECTURE.md (planned) | G-01 |
| R-18 (P0) | TR-06, NFR-02 | ARCHITECTURE.md (planned) | G-01 |
| R-19 (P1) | TR-10 | API.md (planned), DATABASE.md (planned) | G-02 |
| R-20 (P1) | TR-10, TR-11 | DATABASE.md (planned) | G-02 |
| R-21 (P1) | TR-10, TR-14 | [SECURITY.md](SECURITY.md), DATABASE.md (planned) | G-02 |
| R-22 (P0) | TR-18 | ARCHITECTURE.md (planned) | G-01 |
| Goals: Validate early adoption | TR-20, TR-23 | ARCHITECTURE.md (planned) | G-01, G-02 |
| Goals: Prove sustained real-world throughput | TR-03, NFR-01 | DATABASE.md (planned) | G-02 |
| Goals: Reduce missed turns and abandonment | TR-04, TR-09, NFR-02, NFR-04, NFR-05 | ARCHITECTURE.md (planned) | G-01 |
| Goals: Deliver trustworthy wait estimates | TR-07 | ARCHITECTURE.md (planned) | G-01, G-02 |
| Goals: Maintain operational reliability | TR-23, NFR-06, NFR-07 | ARCHITECTURE.md (planned) | G-01, G-02 |
| Goals: Physical-to-digital parity | TR-03 | DATABASE.md (planned) | G-01 |
| Goals: Turn-calling speed | TR-03, NFR-02 | ARCHITECTURE.md (planned) | G-01 |
| Quality expectations: Platforms *(iOS deferred)* | TR-17 | ARCHITECTURE.md (planned) | G-01 |
| Quality expectations: Languages & RTL | TR-18 | ARCHITECTURE.md (planned) | G-01 |
| Quality expectations: Accessibility | TR-19 | ARCHITECTURE.md (planned) | G-01, G-02 |
| Quality expectations: Speed & real-time responsiveness | NFR-02, NFR-03, NFR-04 | ARCHITECTURE.md (planned) | G-01 |
| Quality expectations: Privacy & App Store compliance *(App Store deferred)* | TR-12, TR-14, TR-16 | [SECURITY.md](SECURITY.md) | G-01, G-02 |

## Risks

| Risk | Impact | Mitigation | Owner |
|---|---|---|---|
| Milestone 1 schedule compression | Missed edge cases in atomic queue transitions, RTL mirroring, or offline recovery | Scope Milestone 1 strictly to Android P0 (`G-01`) and enforce Emulator integration tests on `TR-03`–`TR-06` before pilot release | Engineering Lead (Ali) |
| Gmail SMTP throttling or spam-folder filtering on automated invites | Staff members miss email invitations | Keep pilot email volume low, send from a dedicated project Gmail account, and always return the shareable invite code as immediate fallback (`TR-08`) | Co-developer |
| Unintended Firebase Blaze charges (Artifact Registry image stacking or noisy reads) | Breaks zero-cost constraint (`TR-20`) | Enforce Artifact Registry cleanup policy and billing alerts (`TR-20`), server-side rate limiting (`TR-15`), and load verification (`NFR-01`) | Engineering Lead (Ali) |
| Android sideloading friction ("Install from unknown sources") without Google Play Store | Lower first-time Customer install conversion at pilot venues | Use Firebase App Distribution for managed pilot venues and provide concise bilingual install instructions on the GitHub Releases page | Co-developer |
| Deferred iOS support excludes iPhone visitors at Egyptian pilot venues | iPhone visitors cannot join via app in v1 | Staff logs iPhone visitors using one-tap Walk-in Tickets (`R-11`); pursue university Apple Developer Educational Fee Waiver for post-v1 iOS release | Engineering Lead (Ali) |

## Open questions

None — all technical questions for the v1 Android build are settled. (Future iOS release and paid store listings are tracked as a budget-driven post-v1 deferral under Constraints.)

## Related documents

- [PRD.md](PRD.md)
- ARCHITECTURE.md (planned)
- API.md (planned)
- DATABASE.md (planned)
- [SECURITY.md](SECURITY.md)
- [GIT_WORKFLOW.md](GIT_WORKFLOW.md)

## Change log

| Version | Date | Change |
|---|---|---|
| 1.0 | 2026-12-17 | Initial TRD created from PRD.md following technical requirements interview (zero-cost Android-first v1 scope) |
