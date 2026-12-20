# DAWR (دور)

**Status:** Approved for build · **Date:** 2026-12-17

## Summary

**DAWR (دور)** is a free, non-profit, zero-hardware, bilingual (Arabic RTL and English LTR) virtual queue management mobile application for Android and iOS, built with Flutter and Firebase for the Egyptian market. Any organization — such as university offices, clinics, barbershops, customer service centers, and other service venues — can self-register, create digital queues with permanent printable QR codes and short fallback codes, manage both smartphone visitors and manual walk-ins in one unified line, and track operational performance through an analytics dashboard. Customers scan a QR code or enter the fallback code to receive a live digital ticket showing their position, people ahead, and an adaptive wait-time estimate, receiving push and in-app alerts when their turn approaches.

## Problem

Waiting in line at Egyptian university student affairs offices, clinics, barbershops, and customer service centers is typically managed through physical crowds, paper notebooks, verbal turn-tracking ("أنا بعد مين؟"), or expensive ticketing kiosks.

- **Who has the problem:**
  - **Visitors (students, patients, customers):** Lose productive time standing in crowded hallways or waiting rooms because they cannot leave without risking losing their turn, and have no reliable way to know how long the wait will take.
  - **Service providers (university office clerks, clinic receptionists, business owners):** Spend time resolving line disputes, calling out absent visitors, and operating blind without data on wait times, peak hours, service speed, or no-show rates.
- **Why existing alternatives fail in Egypt:** Global SaaS queue tools are priced in USD and depend on costly per-message SMS or iPad kiosks; local enterprise queue systems require dedicated ticketing hardware and TV displays out of reach for university offices and SMBs; clinic management apps bundle queuing inside heavy medical record suites.
- **Evidence:** Currently based on the owner's direct observation and personal experience at Egyptian universities and local service venues; not yet backed by a formal survey or dataset. Validating real-world adoption across self-registering organizations is the primary goal of the open v1 release.

## Goals and success metrics

Evaluated over the first **90 days** from v1 launch:

| Goal | Measure | Target |
| --- | --- | --- |
| Validate early adoption | Active Organizations running at least one Queue Session per week | ≥ 3 Organizations |
| Prove sustained real-world throughput | Total Tickets reaching `Completed` status across all Organizations | ≥ 500 Completed Tickets |
| Reduce missed turns and abandonment | Completion rate (`Completed` ÷ (`Completed` + `Missed` + `Canceled`), excluding `Completed (auto-closed)`) | ≥ 80% (< 20% `Missed` + `Canceled`) |
| Deliver trustworthy wait estimates | Median absolute error between Adaptive ETA at join time and actual wait time (for queues with ≥ 3 valid completed tickets) | Within ± 25% of actual wait time |
| Maintain operational reliability | Crash-free session rate during active Queue Sessions | 100% (zero crashes during peak queue sessions) |

**What must not get worse:**
- **Physical-to-digital parity:** Walk-in visitors without smartphones must not be excluded or skipped unfairly; Staff must always be able to keep Walk-in Tickets and app Tickets in one sequential queue.
- **Turn-calling speed:** Operating a queue in DAWR must not slow down clerks compared to calling the next person verbally; core actions (`Call Next`, `Start Serving`, `Complete`) must be reachable in a single tap from the live queue screen.

## Non-goals

- **Monetization, paid subscriptions, or payment gateways:** DAWR is a free, non-profit application; there are no paid plans, paywalls, billing flows, or payment gateways in v1 or planned for future versions.
- **Public business discovery directory or remote queue browsing:** Customers join via an on-site QR code or Fallback Queue Code. Public search and remote pre-joining require business moderation and anti-spam controls deferred to v2.
- **Multi-counter shared queues:** In v1, each Queue is operated by one active Staff member at a time. Simultaneous multi-window calling from a single shared queue (bank-style counters) is deferred to v2.
- **Browser/web customer join or guest (unauthenticated) queuing:** All customers use the Flutter mobile app with a registered account so ticket history, abuse limits, and post-service reviews are reliably tied to a user.
- **SMS or WhatsApp notifications:** Excluded to avoid recurring telecom costs and external messaging provider integrations. Push notifications and in-app alerts cover v1.
- **Physical hardware integrations:** No thermal ticket printers, touchscreen check-in kiosks, or waiting-room TV casting.
- **Analytics file exports (CSV/PDF):** Viewing KPIs in-app covers v1; downloadable management reports are deferred to v2.
- **Dual-role accounts:** A single account cannot switch between Customer and Service Provider modes; users needing both create separate accounts with different emails.

## Users

1. **Customer**
   - *Examples:* Students visiting university offices, clinic patients, barbershop clients, or customer service center visitors.
   - *Trying to get done:* Scan a QR code (or type a short code), see an accurate wait-time estimate, spend waiting time productively away from the crowded counter, get alerted before their turn arrives, review past visits, and give private feedback on completed service.
2. **Organization Admin (Owner)**
   - *Examples:* A university office supervisor, clinic owner, barbershop manager, or customer service center lead.
   - *Trying to get done:* Self-register the Organization in minutes with zero hardware, create and configure one or more Queues, print bilingual QR posters for office doors, invite and assign Staff members, monitor operational KPIs, and read customer reviews.
3. **Organization Staff**
   - *Examples:* A front-desk clerk, receptionist, or service counter employee operating an assigned Queue.
   - *Trying to get done:* Open a Queue Session, call the next person with one tap, log walk-in visitors without smartphones, handle no-shows cleanly without arguments, pause or drain the queue at breaks or closing time, and glance at today's service counts.

## User flows

### Flow 1: First-time Customer onboarding and joining a Queue (P0)
1. Customer installs and opens DAWR. The app matches the device language (Arabic RTL if Arabic, otherwise English LTR) and offers an immediate language switcher.
2. Customer taps **Get Started**, selects **Customer**, and signs up using Email + Password, Google Sign-In, or Sign in with Apple (on iOS), entering a Display Name (2–50 characters) if not provided by the sign-in provider.
3. App requests push notification permission with a clear explanation ("Allow alerts so we can notify you when your turn approaches"). If denied, the app proceeds and shows a non-blocking banner warning that alerts will only appear while the app is open.
4. Customer taps **Scan QR Code** (or **Enter Queue Code**) from the Customer Home screen and scans the printed QR poster at the service location (or types the 6-character Fallback Queue Code).
5. App displays a join confirmation sheet showing the Organization name, Queue name, current Queue Status (`Open`), number of people currently waiting, and current Adaptive ETA.
6. Customer taps **Join Queue**. Within 3 seconds on a standard 4G connection, the app creates a `Waiting` Ticket (e.g., `A-014`) and navigates to the **Live Ticket** screen.
7. On the Live Ticket screen, Customer sees their Ticket number, Organization and Queue name, live Queue Status, current position, exact number of people ahead, and Adaptive ETA — all updating automatically within 2 seconds whenever the queue moves.
8. When the number of people ahead reaches the Queue's approaching threshold (default `2`), Customer receives a push notification and (if in-app) an alert banner with sound.
9. When Staff taps **Call Next** for their Ticket, Ticket status changes to `Called`, Customer receives a "Your turn now!" push notification and in-app alert, and sees the live Grace Timer countdown (default `3:00`) instructing them to proceed to the desk.
10. Customer arrives at the desk; Staff taps **Start Serving** (`Serving`) and later **Complete** (`Completed`). Customer's Live Ticket screen updates to a completion summary with a prompt to rate the experience (P1).

### Flow 2: Customer leaving a Queue early (P0)
1. While a Ticket is in `Waiting` or `Called` status, Customer taps **Leave Queue** on the Live Ticket screen.
2. App displays a confirmation dialog warning that leaving forfeits their spot and triggers a 5-minute cooldown before rejoining the same Queue.
3. Customer confirms. Ticket transitions to `Canceled`, is removed from the active queue order, and all remaining customers behind them see their position and ETA update within 2 seconds.
4. If the Ticket is already `Serving`, the **Leave Queue** action is disabled.

### Flow 3: Organization Admin setup, Queue creation, QR poster, and Staff invite (P0 / P1)
1. User opens DAWR, selects **Service Provider**, signs up (Email + Password, Google, or Apple on iOS), and chooses **Create an Organization**.
2. Admin enters Organization details (Arabic name, English name — at least one required — and venue category, e.g., University Office, Clinic, Barbershop, Service Center). Organization goes live immediately.
3. Admin taps **Create Queue** and configures: Queue name (Arabic and/or English, at least one required), Ticket prefix (1–3 uppercase letters, default `A`), default average service duration (1–120 min, default `5 min`), approaching-turn alert threshold (1–10 people ahead, default `2`), Grace Timer (1–10 min, default `3 min`), and optional capacity cap (10–500, default unlimited).
4. App generates a permanent QR code and a 6-character Fallback Queue Code. Admin taps **Share / Save Poster** (P1) to export a bilingual printable image/PDF for the door, or displays/saves the raw QR code (P0).
5. To add a clerk, Admin opens **Team**, taps **Invite Staff**, enters the Staff member's email or generates a single-use invite code (valid for 7 days), and assigns them to one or more Queues.
6. The invited clerk signs up as a **Service Provider**, selects **Join an Organization**, enters the invite code (or accepts the email invite), and immediately sees their assigned Queues.

### Flow 4: Staff operating a Queue Session, Walk-ins, Auto-skip, and Recall (P0 / P1)
1. Staff opens an assigned Queue. If no active session exists today, Staff taps **Open Queue** (or **Start New Session**), setting Queue Status to `Open` and ticket numbering at `001`.
2. As app Customers scan the QR code, their Tickets (`Ticket Number` + `Display Name`) appear in real time in the `Waiting` list.
3. A visitor without a smartphone walks up to the desk. Staff taps **Add Walk-in**, optionally enters a short label/note (up to 40 characters, e.g., "Ahmed - ID renewal"), and confirms. App issues the next sequential Ticket number (e.g., `A-015`, badged as `Walk-in`) and places it at the back of the same `Waiting` list.
4. Staff taps **Call Next**. The earliest `Waiting` Ticket moves to `Called`, its Grace Timer countdown starts visibly on Staff's screen, and (for app Tickets) the Customer is notified.
5. **If the visitor arrives:** Staff taps **Start Serving** (`Serving`, service duration timer begins). When finished, Staff taps **Complete** (`Completed`), which records the service duration for Adaptive ETA and analytics.
6. **If the visitor does not arrive:** Either Staff taps **Skip / Mark Absent** early, or the Grace Timer reaches `0:00` and the Ticket automatically transitions to `Missed` (notifying app Customers). DAWR does **not** automatically call the next Ticket; Staff taps **Call Next** when ready.
7. **If a missed visitor shows up moments later (P1):** When no other Ticket is currently `Called` or `Serving` (assumed), Staff opens the session's `Missed` list and taps **Recall** on that Ticket, moving it back to `Called` with a fresh Grace Timer (and allowing immediate **Start Serving**).

### Flow 5: Pausing and Closing a Queue (P0)
1. **Pause:** Staff or Admin taps **Pause Queue**. Queue Status becomes `Paused`; new QR/code joins and walk-in additions are blocked, existing waiting Tickets remain intact, and waiting Customers see a "Queue Paused" banner plus a push notification. Staff can resume to `Open` at any time.
2. **Close:** Staff or Admin taps **Close Queue** while active Tickets remain. App prompts with two choices:
   - **Drain remaining:** Queue Status becomes `Draining` — new joins are blocked while Staff finishes serving existing `Waiting`/`Called`/`Serving` Tickets. Once the last active Ticket finishes, Queue Status automatically becomes `Closed`.
   - **Close & cancel remaining:** Queue Status immediately becomes `Closed`; all remaining `Waiting` and `Called` Tickets transition to `Canceled` and app Customers receive a push notification explaining the queue has closed. (If a Ticket is currently `Serving`, Staff must tap **Complete** on it before finalizing — assumed.)

### Flow 6: Admin reviewing Analytics and Customer Reviews (P1)
1. Organization Admin opens the **Analytics** tab, selects a date range (`Today`, `Last 7 Days`, or `Last 30 Days`), and optionally filters to a specific Queue or `All Queues`.
2. Dashboard displays: Average Wait Time, Average Service Duration, Total Customers Served, Peak Service Hours chart, Completion Rate (%), and Missed Appointments count/rate, plus a per-Queue comparison breakdown.
3. Admin opens the **Reviews** tab (filterable by Queue and star rating) to read private post-service ratings and comments submitted by Customers.

## Requirements

### Authentication and account roles

**R-01 (P0): Users register as strictly separate Customer or Service Provider accounts.**
- During first-time sign-up, the user must select either **Customer** or **Service Provider** before completing account creation.
- An existing account cannot switch between Customer and Service Provider modes; attempting to use a Staff invite code from a Customer account shows: `"Staff invites require a Service Provider account. Sign out and register as a Service Provider to join an organization."`
- Supported sign-in methods: Email + Password and Google Sign-In on Android and iOS, plus **Sign in with Apple** on iOS.
- Email + Password sign-up requires a valid email format, password of at least 8 characters (assumed), and supports a standard "Forgot Password" reset flow.
- Display Name is required (2–50 characters); if an OAuth provider does not supply one, the user is prompted to enter it before reaching the home screen.

**R-02 (P0): Users can permanently delete their own account from inside the app.**
- Both Customer and Service Provider settings include a **Delete Account** option requiring explicit re-confirmation (re-authentication or typed confirmation) before execution.
- If a Customer deletes their account while holding active `Waiting` or `Called` Tickets, those Tickets are immediately transitioned to `Canceled`.
- If an Organization Admin attempts to delete their account while owning an Organization with active Staff or open Queues, the app blocks deletion and explains they must first close all open Queues and either transfer/delete the Organization (assumed).
- Within 24 hours of deletion, all personal data (Display Name, email, authentication credentials, push tokens) is permanently erased; historical Tickets remain stored for Organization analytics with the customer label anonymized to `"Deleted User"`.

### Organization and staff management

**R-03 (P0): Service Providers can self-serve create an Organization and go live immediately.**
- A newly signed-up Service Provider with no Organization sees two options: **Create an Organization** or **Join an Organization with Invite**.
- Creating an Organization requires an Organization name in Arabic and/or English (2–80 characters per filled language; at least one language is required) and a venue category (`University Office`, `Clinic`, `Barbershop`, `Customer Service Center`, `Other`).
- Upon submission, the creator becomes the **Organization Admin** and can immediately create Queues without waiting for manual review.

**R-04 (P0): Organization Admins can invite, assign, and remove Staff within v1 fair-use caps.**
- Each Organization is capped at **5 active Queues** and **10 Staff members** (excluding the Admin — assumed; attempting to exceed either cap shows a clear limit message).
- Admin can generate single-use Staff invites (via email invite or shareable invite code) that expire automatically after **7 days** and can be revoked by the Admin before redemption.
- Admin can assign each Staff member to one or more Queues, reassign Queues, or remove a Staff member from the Organization (immediately revoking their access to all Organization screens and queues).
- Organization Admins also have full operator permissions on any Queue in their Organization.

### Queue configuration and QR codes

**R-05 (P0): Organization Admins can create, edit, and archive Queues with configurable rules.**
- Queue creation requires:
  - Queue name in Arabic and/or English (2–60 characters per filled language; at least one required).
  - Ticket prefix: 1–3 uppercase English letters (default `A`, unique per active Queue within the Organization — assumed).
  - Default average service duration: integer from 1 to 120 minutes (default `5` minutes).
  - Approaching-turn alert threshold: integer from 1 to 10 people ahead (default `2`).
  - Auto-skip Grace Timer: integer from 1 to 10 minutes (default `3` minutes).
  - Optional capacity cap: integer from 10 to 500 active/daily Tickets, or unlimited (default unlimited).
- Edits to alert threshold, Grace Timer, default service duration, or capacity cap take effect immediately without canceling already-waiting Tickets (lowering a capacity cap below current count simply blocks further new joins).
- Archiving a Queue is allowed only when Queue Status is `Closed` (zero active Tickets); archived Queues no longer count toward the 5-active-Queue cap, reject QR/Fallback Queue Code joins as inactive, and retain their historical data in Analytics (assumed).

**R-06 (P0): Each Queue has a permanent printable QR code and a 6-character Fallback Queue Code.**
- Creating a Queue automatically generates a unique QR payload and a unique 6-character uppercase alphanumeric Fallback Queue Code excluding ambiguous characters (`0`, `O`, `1`, `I`, `L`).
- Both remain permanent until the Organization Admin explicitly taps **Regenerate QR Code** (with confirmation warning that previously printed posters will stop working).
- Regenerating a QR code immediately invalidates the old QR payload and old Fallback Queue Code for new joins, while leaving already-issued Tickets in the Queue unaffected.
- Admins can view the QR code and Fallback Queue Code on screen and save the raw QR image to their device.

**R-07 (P1): Organization Admins can export a bilingual printable QR poster.**
- From any Queue's QR screen, Admin can tap **Share / Save Poster** to export a print-ready image or PDF containing the Organization name, Queue name (showing Arabic and English if both are configured), the scannable QR code, the 6-character Fallback Queue Code, and brief bilingual scan instructions.

### Customer joining, ticket limits, and live tracking

**R-08 (P0): Customers can join an open Queue by scanning its QR code or entering its Fallback Queue Code.**
- Scanning a valid QR code or submitting a valid 6-character Fallback Queue Code (case-insensitive input) displays a preview sheet with Organization name, Queue name, Queue Status, current waiting count, and current Adaptive ETA before confirming join.
- Invalid, revoked, or malformed codes display: `"This queue code is invalid or no longer active. Please check the code at the service desk."`
- Joining is blocked with a specific localized message when:
  - Queue Status is `Paused` (`"This queue is temporarily paused and not accepting new tickets."`).
  - Queue Status is `Draining` or `Closed` (`"This queue is currently closed."`).
  - Queue has reached its configured capacity cap (`"This queue has reached its capacity limit for this session."`).
  - Customer already holds an active (`Waiting`, `Called`, or `Serving`) Ticket in this Queue (instead of erroring silently, offer a button to open their existing active Ticket).
  - Customer already holds **3 active Tickets** across different Queues (`"You can hold up to 3 active tickets at a time. Leave another queue to join this one."`).
  - Customer self-canceled a Ticket in this same Queue within the last **5 minutes** (`"You recently left this queue. You can rejoin in [MM:SS]."`).
- Successful join assigns the next sequential Ticket number (`[PREFIX]-001` through `[PREFIX]-999`) and opens the Live Ticket screen within 3 seconds on a standard 4G connection.

**R-09 (P0): Customers monitor their active Ticket(s) with real-time synchronization.**
- The Customer Home screen lists all currently active Tickets (up to 3) and lets the Customer open any Ticket's Live Ticket screen.
- The Live Ticket screen displays: Ticket number, Organization and Queue name, Ticket status (`Waiting`, `Called`, `Serving`, `Completed`, `Missed`, `Canceled` — displaying `Completed (auto-closed)` simply as `Completed` to the Customer), Queue Status banner (e.g., `Paused` or `Draining`), current position in line, number of people ahead (0 when next in line), and Adaptive ETA (formatted in minutes, or `"Next up"` when 0 people ahead / `Called`).
- When Queue Status is `Paused`, Adaptive ETA is replaced by `"Paused — wait time on hold"` so customers are not misled by a ticking estimate.
- Any change in queue position, status, or ETA made by Staff or another Customer reflects on connected Customer devices within **2 seconds**.
- While a Ticket is `Called`, the screen highlights an unmistakable "It's your turn!" state showing the live remaining Grace Timer countdown.

**R-10 (P0): Customers can cancel their own Ticket before service begins.**
- While a Ticket is `Waiting` or `Called`, Customer can tap **Leave Queue**, confirm in a dialog noting the 5-minute rejoin cooldown, and immediately transition the Ticket to `Canceled`.
- Once a Ticket enters `Serving`, **Leave Queue** is disabled.

### Live queue operations, walk-ins, and serving lifecycle

**R-11 (P0): Staff can manually add Walk-in Tickets to the same Queue.**
- While a Queue is `Open` (and below its capacity cap, if configured), Staff or Admin can tap **Add Walk-in**, optionally enter a visitor label/note (up to 40 characters), and issue a Walk-in Ticket.
- Walk-in Tickets receive the next sequential Ticket number from the same counter as app Tickets, appear with a `Walk-in` badge in the queue list, and are included identically in position ordering, capacity caps, Adaptive ETA, and analytics.
- Walk-in Tickets do not trigger push notifications; Staff calls them verbally/physically at the desk using their Ticket number and optional label.

**R-12 (P0): Staff operate Tickets through the full serving lifecycle with automatic no-show skipping.**
- From the live Queue screen, Staff sees the currently active Ticket (`Called` or `Serving`), the ordered `Waiting` list (showing only Ticket Number and Display Name or Walk-in label — never Customer email), and today's quick counts.
- Only one Ticket may be in `Called` or `Serving` status at a time per Queue in v1 (assumed, matching one Staff operator per Queue).
- **Call Next:** Moves the earliest `Waiting` Ticket to `Called` and starts the Queue's configured Grace Timer countdown (1–10 min, default 3 min).
- **Start Serving:** Available while a Ticket is `Called`; stops the Grace Timer, moves the Ticket to `Serving`, and records `serving_started_at`.
- **Complete:** Available while a Ticket is `Serving`; moves the Ticket to `Completed`, records `completed_at` and actual service duration (`completed_at - serving_started_at`), and updates Adaptive ETA if the duration is valid.
- **Manual Skip:** Available while a Ticket is `Called`; moves the Ticket immediately to `Missed` and notifies the Customer (for app Tickets).
- **Auto-Skip:** If the Grace Timer expires (`0:00`) before Staff taps **Start Serving**, the system automatically transitions the Ticket to `Missed`, notifies the Customer (for app Tickets), and clears the active slot — **waiting for Staff to tap Call Next** rather than auto-calling the next visitor.

**R-13 (P0): Stuck Serving Tickets are surfaced to Staff and auto-closed safely.**
- If a Ticket remains in `Serving` status for **30 minutes**, the Staff queue screen displays a non-blocking reminder banner (`"Ticket [X] has been serving for over 30 min — tap Complete when finished"`).
- If a Ticket remains in `Serving` for **4 hours** or is still `Serving` when the daily midnight reset runs, the system automatically transitions it to `Completed (auto-closed)` and **excludes** its duration from Adaptive ETA and Average Service Duration metrics.

**R-14 (P0): Staff and Admins can Pause, Resume, Close (Drain or Cancel), and Reset Queue Sessions.**
- **Pause / Resume:** Toggling Pause changes Queue Status from `Open` to `Paused`, blocking new joins/walk-ins while keeping waiting Tickets intact and notifying waiting Customers. Resuming returns status to `Open`.
- **Close (Drain remaining):** Changes Queue Status to `Draining`, blocking new joins/walk-ins while allowing Staff to finish serving all existing Tickets. Automatically transitions to `Closed` when zero `Waiting`, `Called`, or `Serving` Tickets remain.
- **Close (Cancel remaining):** Immediately sets Queue Status to `Closed`, transitions all remaining `Waiting` and `Called` Tickets to `Canceled`, and sends a push notification to affected app Customers. If a Ticket is currently `Serving`, Staff must tap **Complete** on it before finalizing `Close (Cancel remaining)` (assumed).
- **Daily & Manual Session Reset:** At **00:00 `Africa/Cairo`** (Egypt time), every Queue resets automatically for the new day: any remaining `Waiting` or `Called` Tickets transition to `Canceled` (assumed), any stuck `Serving` Ticket transitions to `Completed (auto-closed)`, Queue Status sets to `Closed` until Staff opens it (assumed), and ticket numbering resets to `001`. Staff or Admin can also tap **Start New Session** when a Queue is `Closed` to reset numbering to `001` and set status to `Open`.
- If a Queue exceeds ticket `999` in a single session, numbering continues sequentially (`1000`, `1001`, ...) without truncating (assumed).

**R-15 (P1): Staff can Recall a Missed Ticket within the same Queue Session.**
- Staff can view the current session's `Missed` Tickets list and tap **Recall** on a Ticket when no other Ticket is currently `Called` or `Serving` (assumed).
- Recalling moves the Ticket from `Missed` to `Called`, starts a fresh Grace Timer, notifies the Customer (for app Tickets), and lets Staff immediately tap **Start Serving** if the visitor is already at the desk.
- A Ticket can be recalled only during the same Queue Session before the Queue closes or resets.

### Adaptive waiting-time estimation

**R-16 (P0): DAWR calculates Adaptive ETA from historical service durations without ML dependencies.**
- Each Queue maintains a rolling list of its **20 most recent valid `Completed` Tickets** (spanning across sessions so the queue retains learned speed, excluding `Completed (auto-closed)` Tickets).
- A completed Ticket's service duration is **valid** if and only if it is **≥ 15 seconds**, **≤ 120 minutes**, and (once a rolling average exists) **≤ 3× the current rolling average**. Invalid durations are still counted in total served analytics, but excluded from the Adaptive ETA rolling window.
- **Cold start:** While fewer than **3 valid completed Tickets** exist for the Queue, `effective_avg_duration` equals the Admin's configured default service duration (default `5 min`).
- **Adapted state:** Once **≥ 3 valid completed Tickets** exist, `effective_avg_duration` equals the arithmetic mean of the valid durations in the rolling window (up to 20 most recent).
- For a `Waiting` Ticket with `K` people ahead of them (counting all `Waiting` Tickets ahead plus `1` if another Ticket is currently `Called` or `Serving` — assumed), `Adaptive ETA = ceil(K × effective_avg_duration)` in minutes (minimum `1 min` while `K ≥ 1`; displays `"Next up"` when `K = 0` or while `Called`).

### Notifications and alerts

**R-17 (P0): Customers receive timely push notifications and in-app alerts for key queue events.**
- Push notifications (delivered even when the app is backgrounded or closed) and in-app alert banners with sound/vibration are triggered for:
  1. **Turn Approaching:** Once per Ticket when `people_ahead` drops to or below the Queue's configured threshold (default `2`) and the Ticket is still `Waiting`.
  2. **Turn Called:** Immediately when the Ticket transitions to `Called` (including after a P1 Recall), stating Ticket number, Queue name, and Grace Timer duration.
  3. **Ticket Missed:** When the Ticket transitions to `Missed` (auto-skip or manual skip).
  4. **Queue Paused / Queue Closed & Canceled:** When Staff pauses the Queue or cancels remaining Tickets on close.
- Push notifications are dispatched within **5 seconds** of the triggering state change and localized into the Customer's currently selected app language (Arabic or English).
- If the user has denied OS push permissions, in-app banners and sounds still fire while the app is open, and the Live Ticket screen displays a subtle prompt to enable notifications in device settings.

### Offline and degraded connectivity

**R-18 (P0): App clearly communicates offline state and blocks stale queue mutations.**
- When internet connectivity is lost, both Customer and Provider screens remain readable showing the **last synced state**, with a prominent persistent banner: `"Offline — showing last synced status. Reconnecting..."` (localized in Arabic/English).
- All queue-mutating actions (`Join Queue`, `Leave Queue`, `Add Walk-in`, `Call Next`, `Start Serving`, `Complete`, `Skip`, `Recall`, `Pause`, `Close`) are visibly disabled while offline to prevent conflicting or stale state changes.
- As soon as connectivity returns, the app automatically re-syncs live queue state within 2 seconds and clears the offline banner without requiring an app restart.

### Analytics dashboard

**R-19 (P1): Organization Admins view interactive operational KPIs; Staff see Today's basic queue counts.**
- **Admin Analytics Dashboard** supports date-range filters (`Today`, `Last 7 Days`, `Last 30 Days`) and Queue filter (`All Queues` or any single Queue), displaying:
  - **Total Customers Served:** Count of `Completed` + `Completed (auto-closed)` Tickets.
  - **Average Wait Time:** Mean of `(serving_started_at - joined_at)` across served Tickets in the selected range.
  - **Average Service Duration:** Mean of valid service durations across `Completed` Tickets (excluding `Completed (auto-closed)`).
  - **Completion Rate:** `Completed ÷ (Completed + Missed + Canceled) × 100%` (excluding `Completed (auto-closed)` Tickets so forgotten open sessions do not distort completion rate).
  - **Missed Appointments:** Total count and percentage of `Missed` Tickets.
  - **Peak Service Hours:** Hourly bar/line chart showing Ticket volume by hour of day (`Africa/Cairo` time).
  - **Per-Queue Breakdown:** Summary list comparing each Queue's served count, average wait time, and completion rate.
- **Staff Queue Summary:** Displays only Today's basic counts for their assigned Queue(s) (`Waiting`, `Served`, `Missed`, `Canceled`) without historical multi-day charts or cross-queue comparisons.
- When a selected date range has zero Tickets, charts display a clean localized empty state (`"No completed activity in this period yet."`) rather than broken axes or `NaN`.

### Customer ticket history and reviews

**R-20 (P1): Customers can view their past Ticket history for the last 12 months.**
- The **History** tab lists finalized Tickets (`Completed`, `Completed (auto-closed)`, `Missed`, `Canceled`) from the last **12 months**, sorted newest first, showing Organization name, Queue name, Ticket number, date/time, final status, actual wait time (when served), and review status.
- Empty state shows a clear message encouraging the Customer to scan a QR code at a participating location.

**R-21 (P1): Customers can submit a one-time private review for Completed Tickets.**
- Only Tickets with status `Completed` (not `Missed`, `Canceled`, or `Completed (auto-closed)`) are eligible for review.
- Customers may submit **one review** within **24 hours** of `completed_at`, consisting of a required **1–5 star rating** and an optional text comment (max **300 characters**).
- Once submitted, reviews are **non-editable** and **non-public**: only Organization Admins of that Organization can view them on the Admin Reviews screen (showing star rating, comment, Queue name, timestamp, and Ticket number; Customer email is never shown).
- After 24 hours without submission, the review prompt expires and is replaced by `"Review window closed"`.

### Bilingual Arabic and English experience

**R-22 (P0): Full Arabic (RTL) and English (LTR) localization across the entire app.**
- On first launch, the app defaults to Arabic (RTL) if the device OS language is Arabic, and English (LTR) otherwise.
- Users can switch between Arabic and English at any time from the onboarding screen or Settings without signing out; layout direction (RTL/LTR), navigation arrows, icons, date/time formatting, and notification templates update immediately.
- Every Organization and Queue supports optional dual-language names (Arabic and English). When displaying a name to a user, the app shows the name matching the user's selected app language and falls back gracefully to the other filled language if only one was provided.

### Appearance

**R-23 (P1): Light and dark appearance across the entire app.**
- On first launch, the app follows the device's light or dark setting.
- Users can choose System, Light or Dark from Settings at any time without signing out; every screen updates immediately.
- The choice is stored on the device and survives sign-out. Colors, contrast and status pairs for both appearances follow [DESIGN.md](DESIGN.md) §3.

## Rules and permissions

### Roles and permissions matrix

| Action | Customer | Staff | Organization Admin |
| --- | --- | --- | --- |
| Scan QR / enter Fallback Queue Code to join Queue | Yes | No | No |
| View own Live Ticket, position, and Adaptive ETA | Yes | No | No |
| Self-cancel own Ticket (`Waiting` / `Called`) | Yes | No | No |
| View own Ticket History (12 mo) & submit Review (P1) | Yes | No | No |
| Create Organization & manage Organization profile | No | No | Yes |
| Create / edit / archive Queues & regenerate QR codes | No | No | Yes |
| Invite, assign, and remove Staff members | No | No | Yes |
| Export bilingual QR Poster (P1) | No | Assigned Queues (assumed) | Yes |
| Operate Queue (`Open`, `Pause`, `Close`, `Call Next`, `Start Serving`, `Complete`, `Skip`, `Add Walk-in`, `Recall`) | No | Assigned Queues only | All Org Queues |
| View Today's basic counts for assigned Queue | No | Yes | Yes |
| View full Analytics Dashboard (Today / 7d / 30d) & Reviews (P1) | No | No | Yes |
| Delete own account | Yes | Yes | Yes (after closing active queues / org transfer or deletion) |

### Ticket state transitions

| From State | Trigger | To State | Side Effects |
| --- | --- | --- | --- |
| *(none)* | Customer QR/code join or Staff Add Walk-in | `Waiting` | Assign next sequential number; update queue counts & ETAs |
| `Waiting` | Customer taps Leave Queue | `Canceled` | Start 5-min rejoin cooldown for this Queue; update ETAs |
| `Waiting` | Staff taps Call Next | `Called` | Start Grace Timer (1–10 min, default 3 min); push/in-app alert (app Tickets) |
| `Waiting` | Staff selects Close & Cancel Remaining, or Midnight Reset | `Canceled` | Push alert (app Tickets) |
| `Called` | Staff taps Start Serving | `Serving` | Stop Grace Timer; record `serving_started_at` |
| `Called` | Grace Timer hits `0:00` (auto-skip) or Staff taps Skip | `Missed` | Clear active slot; push alert (app Tickets); do **not** auto-call next |
| `Called` | Customer taps Leave Queue | `Canceled` | Clear active slot; start 5-min rejoin cooldown |
| `Called` | Staff selects Close & Cancel Remaining, or Midnight Reset | `Canceled` | Clear active slot; push alert (app Tickets) |
| `Missed` | Staff taps Recall in same session (P1) | `Called` | Start fresh Grace Timer; push alert (app Tickets) |
| `Serving` | Staff taps Complete | `Completed` | Record `completed_at` & duration; update Adaptive ETA if valid; unlock 24h review (P1) |
| `Serving` | Open > 4 hours or Midnight Reset | `Completed (auto-closed)` | Exclude duration from Adaptive ETA & avg service duration |

### Numeric limits and guardrails summary

- **Active Tickets per Customer:** Max `1` per Queue, max `3` simultaneously across different Queues.
- **Self-cancel rejoin cooldown:** `5 minutes` for the same Queue.
- **Organization fair-use caps (anti-abuse):** Max `5` active Queues and `10` Staff members per Organization.
- **Per-Queue capacity cap:** Optional, `10–500` Tickets per session (default unlimited).
- **Staff invite validity:** Single-use, expires in `7 days`, revocable anytime by Admin.
- **Text length limits:** Display Name `2–50` chars; Organization Name `2–80` chars/lang; Queue Name `2–60` chars/lang; Walk-in label `≤ 40` chars; Review comment `≤ 300` chars.

## Information handled

| Data Category | What Is Stored | Who Can See It | Retention & Deletion |
| --- | --- | --- | --- |
| **User Account** | Account role (`Customer` or `Service Provider`), Display Name, email address, auth provider ID, preferred language, push notification token | The user themselves (never exposed to other Customers; Customer email is never shown to Staff/Admins) | Kept while account is active; permanently erased within **24 hours** of in-app account deletion |
| **Organization & Team** | Arabic/English Organization name, venue category, Admin & Staff membership, Queue assignments, pending invite records | Organization Admin (full); Staff (Org name & their assigned Queues); Customers (Org name only after scanning/entering a valid Queue code) | Kept while Organization is active; revoked/expired invites purged automatically after 30 days (assumed) |
| **Queue Configuration** | Arabic/English Queue name, Ticket prefix, QR/Fallback Queue Code, Queue Status, capacity cap, default service duration, alert threshold, Grace Timer, rolling 20-ticket duration window | Admin & assigned Staff (full); Customers joining that Queue (name, status, waiting count, Adaptive ETA only) | Kept while Queue exists |
| **Tickets** | Ticket number, Queue & Session ID, Customer user ID (or `Walk-in` flag + optional label), Ticket status, timestamps (`joined_at`, `called_at`, `serving_started_at`, `completed_at`), wait & service durations | Customer (own Tickets, last 12 months in-app); Staff (active session Tickets: Ticket Number + Display Name / Walk-in label only); Admin (aggregated analytics & session logs) | Kept for Organization analytics; upon Customer account deletion, Customer ID and Display Name are scrubbed and anonymized to `"Deleted User"` within 24 hours |
| **Customer Reviews (P1)** | Star rating (`1–5`), optional comment (`≤ 300` chars), Queue ID, Ticket number, submission timestamp | Organization Admins of that Organization only (plus Customer sees that they already reviewed on their History item) | Kept while Organization is active; anonymized if Customer deletes account |

## Quality expectations

- **Platforms:** Android (minimum Android 8.0 / API 26 — assumed) and iOS (minimum iOS 15.0 — assumed), built from a single Flutter codebase.
- **Languages & RTL:** 100% localized UI strings in Egyptian-friendly Modern Standard Arabic (RTL) and English (LTR), with mirrored layouts, proper Arabic typography, and clean numeral display.
- **Accessibility:** Readable contrast ratios (WCAG AA), scalable text supporting OS font-size preferences without clipping Ticket numbers or primary action buttons, and non-color-only indicators (icons + text labels) for Queue Status and Ticket Status.
- **Speed & real-time responsiveness:**
  - Live queue state, position, and status updates propagate to connected devices within **≤ 2 seconds**.
  - QR scan or Fallback Queue Code join completes within **≤ 3 seconds** on a standard 4G mobile network.
  - Push notifications are dispatched within **≤ 5 seconds** of the triggering event.
- **Privacy & App Store compliance:**
  - Must comply with Google Play Data Safety and Apple App Store Review Guidelines, specifically: **Sign in with Apple** on iOS alongside Google Sign-In, clear camera and notification permission prompts, accessible privacy policy link, and in-app account deletion with PII erasure within 24 hours.
  - Staff screens never display Customer email addresses or private contact details.

## Constraints and dependencies

- **Technical constraints (owner-stated):**
  - Built with **Flutter** (single cross-platform app with strict Customer / Service Provider interfaces) and **Firebase** backend services.
  - Zero-hardware architecture — no kiosks, ticket printers, or TV displays required.
  - No paid external SMS/WhatsApp providers or complex ML model infrastructure in v1.
- **External dependencies:**
  - Google Play Developer Account & Apple Developer Program enrollment (required for public store distribution and APNs push delivery).
  - Push notification delivery relies on Firebase Cloud Messaging (FCM) and Apple Push Notification service (APNs).
  - Camera permission on user devices for QR scanning (mitigated by the 6-character Fallback Queue Code when camera access is denied or lighting is poor).

## Release plan

1. **Phase 1 — Open v1 Launch (P0 complete, P1 rolling in):**
   - Publish openly via Google Play Store and Apple App Store (or public testing tracks) so any organization in Egypt can self-register, create queues, print QR codes, and test DAWR immediately with zero gatekeeping.
   - Validate real-world QR join conversion, unified walk-in workflow, auto-skip grace timer timing, offline resilience inside buildings, and Adaptive ETA accuracy against actual wait times.
2. **Phase 2 — Full v1 Feature Completion (P0 + P1 complete):**
   - Incorporate feedback from early-adopting organizations and complete all P1 features (Analytics Dashboard, Customer History & Reviews, Printable QR Poster export, Missed Ticket Recall) in the public Android and iOS release.
3. **Phase 3 — v2 Enhancements (Post-v1, continuing free and non-profit):**
   - Add multi-counter shared queues, optional public venue discovery directory, analytics CSV/PDF export, and optional browser-based guest join if one-time-visit venues report app-install drop-off.

## Risks

| Risk | Impact | Mitigation |
| --- | --- | --- |
| **App-download & signup friction** deters one-time visitors at clinics, barbershops, or service counters | Low QR scan-to-join conversion | Keep onboarding to 1-tap Google / Apple sign-in, provide clear bilingual instructions on printed QR posters, and evaluate a browser guest join fallback in v2 if adoption data shows install drop-off |
| **Physical vs. digital queue desync** when walk-in visitors skip the app | Distrust in live position & ETA; arguments at the desk | Make **Add Walk-in** a P0 one-tap action so every physical visitor shares the exact same numbered queue |
| **Staff forget to tap `Start Serving` or `Complete`** during rush hours | Auto-skip falsely marks present visitors `Missed`, or stuck `Serving` tickets corrupt Adaptive ETA | Make `Start Serving` / `Complete` prominent single-tap primary buttons; surface 30-min `Serving` reminder banner; auto-close stuck tickets at 4 hours and exclude `<15s` / `>3× avg` outliers from ETA |
| **Weak mobile signal inside buildings or clinics** | Missed alerts or conflicting double-taps by Staff | Show persistent offline banner with last synced state, disable mutating buttons while offline, and auto-resync on reconnect |
| **Remote photo-sharing of permanent QR posters** (visitors joining before arriving on site) | Inflated queues and high no-show rates | Auto-skip Grace Timer clears absent users quickly; Admins can tap **Regenerate QR Code** anytime to invalidate leaked codes; max 1 ticket per queue & 5-min cancel cooldown deter spamming |
| **iOS App Store rejection** for missing Sign in with Apple or account deletion | Blocks public iOS launch | Include Sign in with Apple on iOS (R-01) and verified in-app account deletion (R-02) as strict P0 requirements |

## Alternatives considered

- **Global SaaS Virtual Queue Platforms** — [Waitwhile](https://waitwhile.com) (free up to 50 visits/mo, $31–$55+/mo), [Skiplino](https://www.skiplino.com) (~$99–$349+/mo), and [Qminder](https://www.qminder.com) ($869+/mo): Feature-rich, but priced in USD, heavily dependent on SMS fees or iPad kiosks, and lacking Egyptian Arabic-first UX. Chosen instead to build a free, non-profit, zero-hardware Egypt-focused product.
- **Egypt / MENA Enterprise QMS** — [SISCOM Egypt](https://siscomegy.com) and [QBEST](https://queue.best): Strong local Arabic support, but built around costly kiosk hardware, TV signage, and enterprise contracts unsuited for individual offices or small service venues.
- **Egyptian Clinic Suites** — [Tabbaba](https://tabbaba.com) and [Helix by Doctors](https://helixbydoctors.com): Good local clinic workflows, but tightly coupled to medical EMR systems rather than serving general organizations across Egypt.
- **Browser-based guest customer join (no app install):** Considered to reduce first-visit friction, but deferred in favor of a single Flutter mobile app with required customer accounts so v1 stays focused, supports reliable push notifications without SMS fees, and ties ticket history and reviews to authenticated users.

## Open questions

None — all product decisions required to build and launch v1 are settled.
