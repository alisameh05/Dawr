# Dawr (دور) — UX philosophy

## Chosen philosophy — Hybrid

Customers follow their Ticket, Staff serve the person at the desk, and Admins oversee the Organization. Guided onboarding helps each role get started.

The user selected this combination after reviewing the role-specific wireframes. Those sketches illustrate information hierarchy. The [approved PRD](01-prd.md) governs behavior and permissions.

## How the features fit together

### Guided onboarding

- **Accounts (R-01, R-02)** — Offer a language switch immediately. Explain Customer and Service Provider with the tasks each can perform before registration. Keep account deletion accessible in account settings.
- **Organization setup (R-03–R-07)** — Guide a new Admin through creating the Organization, configuring a Queue, finding its QR and six-character code, exporting a bilingual poster and inviting Staff. Returning users can open each task directly. Invited Staff enter through their invitation.

### Customer — Ticket First

- **Join (R-08)** — Home offers QR scanning and code entry alongside up to three active Tickets. Preview the venue, Queue, status, waiting count and estimate before joining. If the Customer already has a Ticket there, offer to open it.
- **Wait and respond (R-09, R-16, R-17)** — Keep the Ticket number and venue recognizable as the status changes. While waiting, show position, people ahead and estimated wait. When paused, replace the estimate with a pause message. When called, give the desk instruction and grace countdown priority. Pair push alerts with in-app feedback.
- **Leave (R-10)** — Keep Leave secondary while Waiting or Called. Explain the lost place and five-minute cooldown before confirmation. Disable it during service.
- **History and feedback (R-20, R-21)** — Keep past visits separate from active Tickets. Offer a one-time private review for eligible completed visits.

### Staff — Live Dashboard with a prominent current Ticket

- **Run the desk (R-11–R-13, R-19)** — Keep the current Ticket, timer and primary action above the ordered waiting list and today's counts. Add walk-ins to that same list. Show only the Ticket number and display name or walk-in label in the list. Flag prolonged service and surface automatic closure.
- **Advance the line (R-12, R-15)** — Present Call Next, Start Serving or Complete as appropriate. Keep Mark Absent separate. After a no-show, Staff decide when to call again. Put eligible recalls in the session's Missed list.
- **Manage the session (R-14)** — Keep Queue status visible to Staff and Admins. Separate pause, resume, close and new-session controls from routine Ticket actions. Explain how draining and canceling affect people still waiting.

### Admin — Live Dashboard

- **Manage operations (R-03–R-07)** — Start with the Organization's Queues and their current status. Open a Queue for settings, codes, poster export and archiving. Keep Staff invitations, assignments and removal together under Team.
- **Understand performance (R-19, R-21)** — Give Analytics its own view with date and Queue filters, wait and service times, throughput, peak hours, completion, missed turns and Queue comparisons. Keep private Reviews in a separate view filterable by Queue and rating.

### Across all roles

- **Connectivity (R-18)** — Show a persistent offline notice, retain the last synced view and disable Queue changes. Refresh on reconnect without replaying actions.
- **Language (R-22)** — Mirror layout and directional controls for Arabic RTL and English LTR. Preserve the reading order of identifiers such as A-014. Use consistent status wording and icons across roles.

## Trade-offs

Customers can spot a call quickly, Staff can serve without losing sight of the line, and Admins can compare Queues. The cost is maintaining three layouts in both languages. Keep the same Ticket identity, status cues and action labels wherever the same event appears.

## Alternatives considered

The user chose the hybrid as a whole. The following trade-offs explain which parts of each standalone approach it retains.

| Approach | Strength | Limitation as a single approach |
| --- | --- | --- |
| Ticket First | One prominent Ticket makes a turn easy to follow. | Admins need to compare several Queues together. |
| Live Dashboard | Lists and metrics help Staff and Admins monitor activity. | A Customer checking one turn has more information to scan. |
| Guided Journey | Step-by-step instructions help first-time users complete setup. | Repeating instructions between calls would slow an experienced operator. |
