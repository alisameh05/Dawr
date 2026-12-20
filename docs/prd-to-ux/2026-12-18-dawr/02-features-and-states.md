# Features and states — Dawr (دور)

[Approved PRD](01-prd.md) · [Hybrid UX decision](01b-ux-philosophy.md) · Flutter Android v1

Each section follows one user goal. Repeated screen names describe different functions of the same screen. A dialog or sheet counts as a screen when it requires a separate decision. Counts cover six state categories per screen, with variations grouped under each.

Across signed-in screens, expired sessions require sign-in. Loss of membership or assignment immediately hides restricted data. Apply R-18 and R-22 throughout, including dialogs. Never present a pending change as confirmed or replay it on reconnect.

Where the PRD marks assumptions, [TR-12](../../TRD.md) and [API-03, 06–09 and 12](../../API.md) specify deletion, invites and Queue editing. The PRD permissions matrix includes poster export for assigned Staff. Android uses email and Google sign-in. Apple sign-in belongs to iOS.

## Feature: R-01 · Registration and sign-in (P0)

**User story** — As a new visitor, I want to choose the right account so I reach the right tools.

**Screens**

- Welcome — Choose language, sign in or begin registration.
- Sign-in and registration — Authenticate and collect a required Display Name.
- Password reset — Request a recovery email.

### Screen: Welcome

**States**

#### Empty

Offer Get Started and sign-in.

#### Loading

Check for an existing account before routing.

#### Populated

Get Started explains Customer and Service Provider. Require one choice before registration.

#### Error

If account lookup fails, offer retry without creating another account.

#### Permission-denied

Public entry needs no permission. Existing accounts retain their role.

#### Edge cases

Use device language initially. Explain why a Customer cannot redeem a Staff invite.

**Interaction notes** — Choose a role to open registration. Returning users go straight to sign-in.

### Screen: Sign-in and registration

**States**

#### Empty

Offer email and password or Google.

#### Loading

Disable repeat submission while credentials and profile resolve.

#### Populated

Accept valid email, password of at least eight characters for registration and a 2–50 character name.

#### Error

Mark invalid fields. Offer email sign-in after Google failure and password recovery after a failed login.

#### Permission-denied

If Google consent is declined, return to method selection.

#### Edge cases

Request a missing Google name before Home. A canceled sign-in leaves no active session.

**Interaction notes** — After authentication, route by saved role and membership. Explain Customer alerts per R-17.

### Screen: Password reset

**States**

#### Empty

Ask for the account email.

#### Loading

Show that the request is pending.

#### Populated

Give inbox instructions and a return to sign-in.

#### Error

Correct malformed addresses or retry a failed request.

#### Permission-denied

No prior sign-in required. Avoid revealing whether an address is registered.

#### Edge cases

Keep the email on a connection failure.

**Interaction notes** — Follow the email reset instructions, then sign in with the new password.

## Feature: R-02 · Account deletion (P0)

**User story** — As an account holder, I want to erase my account with a clear explanation of what happens to my data.

**Screens**

- Delete Account — Confirm permanent deletion from Settings.
- Delete Organization — Resolve the Admin prerequisite separately from personal deletion.

### Screen: Delete Account

**States**

#### Empty

Explain erasure within 24 hours and anonymized history. Leave confirmation blank.

#### Loading

Check eligibility, then lock submission during deletion.

#### Populated

Show consequences for Waiting and Called Tickets or Staff membership. Require DELETE and recent authentication.

#### Error

For a stale login, reauthenticate. If the result is uncertain, verify account status before another attempt.

#### Permission-denied

Only the account owner can proceed. Direct an Admin who owns an Organization to its closure flow.

#### Edge cases

Warn that Waiting and Called Tickets are canceled. Do not promise cancellation of service already underway.

**Interaction notes** — Back out safely before confirmation. After confirmed erasure return to signed-out Welcome.

### Screen: Delete Organization

**States**

#### Empty

With no owned Organization, omit this step.

#### Loading

Check all Queue statuses before enabling deletion.

#### Populated

Explain Staff removal and Queue archival. Require recent authentication and DELETE.

#### Error

If a Queue reopened, name the blocker and return to Queue operations.

#### Permission-denied

Restrict to the owning Admin.

#### Edge cases

Every Queue must be Closed, including those still draining. No ownership transfer in v1.

**Interaction notes** — After Organization deletion return to Settings. Require a separate account decision.

## Feature: R-03 · Organization setup (P0)

**User story** — As a Service Provider, I want to create or join my venue so I can work there.

**Screens**

- Provider Home — Route providers by membership.
- Organization profile — Collect or update venue identity.

### Screen: Provider Home

**States**

#### Empty

Offer Create Organization or Join with Invite.

#### Loading

Resolve current membership before showing setup.

#### Populated

Show the Admin overview or assigned Staff Queues.

#### Error

Retry lookup without assuming the user has no Organization.

#### Permission-denied

Redirect Customers to their Home.

#### Edge cases

If membership is removed, clear venue data and return to setup.

**Interaction notes** — Create opens the profile form. Join opens R-04 redemption.

### Screen: Organization profile

**States**

#### Empty

Request at least one Arabic or English name and a category.

#### Loading

Load existing details or indicate saving.

#### Populated

Accept 2–80 characters per filled name and University Office, Clinic, Barbershop, Customer Service Center or Other.

#### Error

Identify missing category or invalid names. Preserve valid entries.

#### Permission-denied

Only unaffiliated providers create. Only the Admin edits.

#### Edge cases

If the submission result is uncertain, recheck membership before creating again.

**Interaction notes** — Creation grants Admin access immediately. Offer first Queue setup without an approval wait.

## Feature: R-04 · Team and invitations (P0)

**User story** — As an Admin, I want to grant and withdraw access so Staff operate only their assigned Queues.

**Screens**

- Team — Manage members, assignments and pending invites.
- Invite Staff — Issue a single-use invitation.
- Join Organization — Redeem a Staff invitation.

### Screen: Team

**States**

#### Empty

Explain how to invite the first member.

#### Loading

Load current Staff, invites and available Queues.

#### Populated

Show assignments. Allow reassignment, removal and revocation of unused invitations.

#### Error

Refresh on concurrent redemption or membership changes.

#### Permission-denied

Admin only. Remove restricted views immediately on lost access.

#### Edge cases

Ten Staff slots exclude the Admin and include pending valid invitations. Explain the cap.

**Interaction notes** — Confirm removal with the member’s name. Keep at least one eligible Queue when reassigning.

### Screen: Invite Staff

**States**

#### Empty

Request one or more unarchived Queues and optional email. Offer Queue creation when none exist.

#### Loading

Prevent repeat generation during delivery.

#### Populated

Show the eight-character code and seven-day expiry.

#### Error

Correct malformed email. If delivery fails or is throttled, share the already-created code.

#### Permission-denied

Admin only. Recheck membership before exposing a code.

#### Edge cases

If the last slot fills, return to Team. Never generate a replacement just because email failed.

**Interaction notes** — Distinguish invite creation from email delivery. Allow sharing the code directly.

### Screen: Join Organization

**States**

#### Empty

Ask for the eight-character invite code.

#### Loading

Validate code and membership together.

#### Populated

Open assigned Queues on success.

#### Error

For invalid, expired, revoked or used codes, request a fresh invitation from the Admin.

#### Permission-denied

Customers must sign out and use a Service Provider account. Existing members cannot join again.

#### Edge cases

Ignore surrounding spaces and letter case. Distinguish this from a six-character Queue code.

**Interaction notes** — After a lost response, check membership before asking for another code.


## Feature: R-05 · Queue configuration (P0)

**User story** — As an Admin, I want to configure each service line so customers receive the right Ticket and alerts.

**Screens**

- Queue management — Find, create or archive Queues.
- Queue editor — Set identity and operating rules.

### Screen: Queue management

**States**

#### Empty

Offer creation of the first Queue.

#### Loading

Check live status and active Queue count.

#### Populated

Open settings or codes from each Queue. Explain the five active Queue limit.

#### Error

Refresh if another change fills the last slot or blocks archival.

#### Permission-denied

Only Admins manage configuration.

#### Edge cases

Archive only when Closed with zero active Tickets. Explain that historical analytics remain and old codes stop accepting joins.

**Interaction notes** — Confirm archival by Queue name. Return to the updated list and free the slot.

### Screen: Queue editor

**States**

#### Empty

Default prefix A, average five minutes, alert at two ahead, grace three minutes and unlimited capacity.

#### Loading

Load saved rules before editing. Block repeat saves.

#### Populated

Require one or both names of 2–60 characters, unique uppercase English prefix of 1–3 letters, integer minutes 1–120 for average and 1–10 for grace, alert 1–10 people ahead and optional cap 10–500.

#### Error

Identify duplicate prefixes and invalid ranges at the relevant field.

#### Permission-denied

Admin only. Archived Queues are read-only.

#### Edge cases

Change prefix only while Closed. A cap below the current non-canceled session count blocks additions and preserves existing Tickets.

**Interaction notes** — On creation open the generated codes. Explain immediate rule changes before saving edits.

## Feature: R-06 · Queue codes (P0)

**User story** — As an Admin, I want permanent entry codes so visitors can join from a printed sign.

**Screens**

- Queue codes — Display and manage the QR and fallback code.

### Screen: Queue codes

**States**

#### Empty

Before creation, direct the Admin to Queue setup.

#### Loading

Fetch the current pair together. Withhold export until ready.

#### Populated

Show scannable QR, six uppercase letters or digits excluding 0, O, 1, I and L, and Save QR image.

#### Error

If saving fails, retry local export without rotating codes.

#### Permission-denied

Admin manages codes. Assigned Staff can access poster data under R-07. Handle denied file access with a different destination.

#### Edge cases

Explain inactive archived codes. Do not present an unverified replacement after a network failure.

**Interaction notes** — Regenerate asks for confirmation that all old posters will stop working. Replace both codes together and preserve issued Tickets.

## Feature: R-07 · Bilingual poster (P1)

**User story** — As an Admin or assigned Staff member, I want a printable poster so people can join without instructions from the desk.

**Screens**

- Poster export — Save or share a bilingual sign from Queue codes.

### Screen: Poster export

**States**

#### Empty

If codes are unavailable, return to Queue codes.

#### Loading

Generate the poster on the device.

#### Populated

Include Organization and Queue names in both available languages, QR, fallback code and Arabic and English instructions. Offer image or PDF export.

#### Error

Retry failed generation or pick another save destination.

#### Permission-denied

Only Admin or assigned Staff. Respect denied device access.

#### Edge cases

Keep long names clear of the QR. Use the available name when only one is supplied. Canceling the share sheet leaves the poster intact.

**Interaction notes** — Open Share or Save Poster, check the current code, then export. Never report a canceled save as successful.

## Feature: R-08 · Join a Queue (P0)

**User story** — As a Customer, I want to check the venue and wait before taking a place.

**Screens**

- Scan or enter code — Identify a Queue from Customer Home.
- Join preview — Confirm the intended Queue and availability.

### Screen: Scan or enter code

**States**

#### Empty

Offer Scan QR and Enter Queue Code.

#### Loading

Wait for camera readiness or code lookup.

#### Populated

Accept a valid QR or six-character case-insensitive fallback code.

#### Error

For invalid, malformed or revoked codes, suggest checking the desk sign and trying again.

#### Permission-denied

Camera denial leaves manual entry available. Only Customers can join.

#### Edge cases

For an external scan without the app, the static bilingual page provides installation guidance only.

**Interaction notes** — Request camera access when scanning. A successful lookup opens preview without issuing a Ticket.

### Screen: Join preview

**States**

#### Empty

Without a recognized Queue, return to entry.

#### Loading

Fetch current details. Block repeat taps during Join.

#### Populated

Show Organization, Queue, Open status, waiting count and estimate. Enable Join when eligible.

#### Error

Explain Paused, Draining or Closed, full capacity, three active Tickets or remaining five-minute cooldown. Recheck after a race.

#### Permission-denied

Require the signed-in Customer. Disable joining offline.

#### Edge cases

Offer Open existing Ticket for a duplicate. An empty line is still joinable when Open.

**Interaction notes** — Confirm once to open the issued Live Ticket. Resolve ambiguous results against active Tickets before retrying.

## Feature: R-09 · Live tracking (P0)

**User story** — As a Customer, I want to see every active turn so I can reach the right desk.

**Screens**

- Customer Home — Find any of up to three active Tickets.
- Live Ticket — Show the current turn and what the Customer should do.

### Screen: Customer Home

**States**

#### Empty

Offer scan and code entry for a first visit.

#### Loading

Resolve active Tickets before declaring the list empty.

#### Populated

Show venue, Queue, number, status, people ahead and estimate for each active Ticket.

#### Error

Keep the last synced list labeled during retries.

#### Permission-denied

Show only the current Customer’s Tickets.

#### Edge cases

At three, explain the limit. Distinguish equal numbers at different venues and surface every call.

**Interaction notes** — Open the selected Ticket. Move finalized visits into History and restore a recalled Ticket to active status.

### Screen: Live Ticket

**States**

#### Empty

If no accessible Ticket remains, return to Home or History.

#### Loading

Resolve the exact Ticket and Queue before showing a timer.

#### Populated

Waiting shows number, venue, Queue, status, position, exact people ahead and ETA. Called prioritizes the desk instruction and remaining grace. Serving removes the countdown.

#### Error

If updates fail, mark stale information. At zero refresh before declaring a miss.

#### Permission-denied

Reject links to another Customer’s Ticket without revealing details.

#### Edge cases

Paused suspends ETA. Draining preserves turns. Distinguish Missed, Canceled and Completed. Auto-closed appears as Completed without review.

**Interaction notes** — Respond to live changes in place. A recall restores Called with a fresh timer. Offer review only on eligible completion.

## Feature: R-10 · Leaving a Queue (P0)

**User story** — As a Customer, I want to leave a line deliberately so I understand when I can rejoin.

**Screens**

- Leave confirmation — Confirm loss of the selected place.

### Screen: Leave confirmation

**States**

#### Empty

With no cancelable Ticket omit the dialog.

#### Loading

Await cancellation without allowing a second request.

#### Populated

For Waiting or Called, identify the Ticket and explain losing the spot and the five-minute same-Queue cooldown.

#### Error

On failure refresh the Ticket before offering another attempt.

#### Permission-denied

Only the owning Customer may leave. Disable while offline.

#### Edge cases

If service starts during confirmation, disable Leave and reveal Serving. If already finalized, show the actual result.

**Interaction notes** — Keep my place dismisses the dialog. Confirmed cancellation shows Canceled and updates Home.


## Feature: R-11 · Walk-ins (P0)

**User story** — As a desk operator, I want to add visitors without phones so everyone waits in the same order.

**Screens**

- Add Walk-in — Issue the next number in an Open Queue.

### Screen: Add Walk-in

**States**

#### Empty

Allow an empty label.

#### Loading

Prevent another issue while the request is pending.

#### Populated

Accept an optional label up to 40 characters. Show the assigned number and Walk-in marker in the shared list.

#### Error

Explain a full or no-longer-open Queue. Resolve an uncertain submission before adding again.

#### Permission-denied

Only assigned Staff or the Organization Admin.

#### Edge cases

Preserve the full number past 999. Walk-ins receive no push alert.

**Interaction notes** — Read the number aloud. The entry follows ordinary ordering, capacity, estimates and reporting.

## Feature: R-12 · Serving lifecycle (P0)

**User story** — As a desk operator, I want to call the earliest visitor and record the outcome so the line stays fair.

**Screens**

- Live Queue — Operate one active place and monitor the waiting line.

### Screen: Live Queue

**States**

#### Empty

If nobody is waiting and the slot is free, disable Call Next. Keep eligible walk-in entry available.

#### Loading

Resolve the session, active Ticket and ordered list before enabling actions.

#### Populated

Show today's counts, the current Ticket, and waiting numbers with Display Names or walk-in labels only. Call Next selects the earliest Waiting Ticket.

#### Error

If another operator acted or the Customer left, refresh the slot and explain the changed action.

#### Permission-denied

Require assignment or Admin access. Never show Customer email.

#### Edge cases

Only one Called or Serving Ticket at once. Expired grace or manual skip produces Missed. Never advance automatically.

**Interaction notes** — Called shows remaining grace, Start Serving and Mark Absent. Starting replaces grace with elapsed service. Complete records duration and restores Call Next when eligible.

## Feature: R-13 · Prolonged service (P0)

**User story** — As a desk operator, I want a reminder about unfinished service so a forgotten Ticket does not block the line.

**Screens**

- Live Queue — Surface a long-running service without interrupting it.

### Screen: Live Queue

**States**

#### Empty

No reminder before the threshold or when no Ticket is Serving.

#### Loading

Resolve the saved start time after returning to the screen.

#### Populated

After 30 minutes identify the Ticket and offer Complete when finished.

#### Error

If completion conflicts with automatic closure, refresh and remove the obsolete action.

#### Permission-denied

Only operators authorized for this Queue see service controls.

#### Edge cases

After four hours or at Cairo midnight, show automatic closure. Exclude the duration from estimates and average service time.

**Interaction notes** — Keep the reminder nonblocking. Clear it when service ends. Customers see ordinary Completed.

## Feature: R-14 · Session controls (P0)

**User story** — As a desk operator, I want to manage intake separately from service so visitors understand what happens to their places.

**Screens**

- Live Queue — Open, pause, resume or reset a session.
- Close Queue — Choose how remaining visits end.

### Screen: Live Queue

**States**

#### Empty

A Closed Queue offers Start New Session.

#### Loading

Check the current session before enabling transitions.

#### Populated

Open permits intake. Pause preserves existing places and stops joins and walk-ins. Resume restores intake.

#### Error

If the status changed elsewhere, reload before offering a valid transition.

#### Permission-denied

Only assigned Staff and Admins operate sessions.

#### Edge cases

Cairo midnight cancels Waiting and Called, auto-closes Serving and closes the session. Next session starts at 001.

**Interaction notes** — Opening starts a new session. Resuming preserves numbering. Close opens a separate decision.

### Screen: Close Queue

**States**

#### Empty

With no active Tickets, explain that closure can finish immediately.

#### Loading

Refresh active counts and await the chosen command.

#### Populated

Drain blocks intake and serves remaining visitors until automatically Closed. Cancel remaining cancels Waiting and Called and alerts affected app Customers.

#### Error

If Serving blocks cancellation, direct the operator to Complete first.

#### Permission-denied

Require current operator rights. Disable changes offline.

#### Edge cases

Draining may still have a current visitor. Never describe a draining Queue as already Closed.

**Interaction notes** — Show affected counts and consequences before confirmation. Back preserves the session.

## Feature: R-15 · Recall (P1)

**User story** — As a desk operator, I want to call a missed visitor again while their session remains eligible.

**Screens**

- Missed list — Recall a visitor from the current session.

### Screen: Missed list

**States**

#### Empty

Explain that no Tickets were missed this session.

#### Loading

Resolve session identity, status and active slot.

#### Populated

Show missed numbers and labels. Enable Recall for the same Open or Draining session with an empty slot.

#### Error

If another visitor was called first, refresh and explain why Recall is unavailable.

#### Permission-denied

Require operator access for this Queue.

#### Edge cases

Block while Paused, after closure or reset, or with another Called or Serving Ticket.

**Interaction notes** — Recall removes the entry from Missed, alerts an app Customer and returns to Live Queue with fresh grace and immediate Start Serving.

## Feature: R-16 · Adaptive wait (P0)

**User story** — As a Customer, I want a useful estimate so I can plan my return.

**Screens**

- Join preview — Estimate the wait before commitment.
- Live Ticket — Explain the changing wait for a specific place.

### Screen: Join preview

**States**

#### Empty

With no service history use the configured default. Distinguish zero waiting from unavailable data.

#### Loading

Wait for a current projection before showing minutes.

#### Populated

Show the projected wait alongside current waiting count.

#### Error

Retry failed lookup without inventing a zero-minute wait.

#### Permission-denied

Use only the authorized Customer preview. Never reveal the waiting list.

#### Edge cases

A paused Queue replaces the estimate with a hold notice.

**Interaction notes** — Read the estimate before joining. After joining, use the actual Ticket position.

### Screen: Live Ticket

**States**

#### Empty

With fewer than three valid samples use the configured duration, initially five minutes.

#### Loading

Resolve position and Queue status together.

#### Populated

Count earlier Waiting Tickets plus another Called or Serving visitor. Multiply by average duration and round up to whole minutes, minimum one with people ahead.

#### Error

Label stale estimates on connection loss. Do not keep counting down an unverified estimate.

#### Permission-denied

Only the Ticket owner sees this position.

#### Edge cases

Use up to 20 recent valid completions across sessions. Exclude auto-closures, durations outside 15 seconds to 120 minutes and samples above three times an established rolling mean.

**Interaction notes** — Update on movement. At zero ahead or Called show Next up. Paused replaces ETA with a hold message. Grace remains distinct.

## Feature: R-17 · Turn alerts (P0)

**User story** — As a Customer, I want timely updates so I know when to approach the desk.

**Screens**

- Notification permission — Explain the benefit before asking for device permission.
- Live Ticket — Connect alerts to the correct current turn.

### Screen: Notification permission

**States**

#### Empty

First use explains approaching and called alerts.

#### Loading

Wait for the system choice without repeating the request.

#### Populated

With permission, enable localized background alerts.

#### Error

If registration fails, preserve in-app alerts without claiming push delivery.

#### Permission-denied

Denial allows onboarding to continue with a foreground-only warning.

#### Edge cases

Recheck permission on return from device settings.

**Interaction notes** — Continue to Home either way. Offer device settings from Live Ticket when denied.

### Screen: Live Ticket

**States**

#### Empty

No event leaves the normal Ticket visible.

#### Loading

Refresh the relevant Ticket when opening an alert.

#### Populated

Announce approach once while Waiting at or below threshold. Called and recalled alerts include number, Queue and grace duration. Use in-app sound and vibration as allowed.

#### Error

For delayed alerts show the latest confirmed status and remaining grace.

#### Permission-denied

Denied push still permits foreground alerts. Reject access to another account’s Ticket.

#### Edge cases

Distinguish Missed, Queue paused and closure with cancellation. Never notify a walk-in by push.

**Interaction notes** — Identify the affected Queue even with multiple Tickets. Use the selected language and keep desk instructions prominent when Called.


## Feature: R-18 · Connectivity loss (P0)

**User story** — As a Customer or operator, I want to distinguish saved information from live information so I avoid acting on stale data.

**Screens**

- Customer Home and Live Ticket — Keep the last known turn readable during interruption.
- Provider Home and Live Queue — Keep operators aware of interrupted synchronization.

### Screen: Customer Home and Live Ticket

**States**

#### Empty

Without a snapshot, explain that current status requires a connection.

#### Loading

Show a persistent reconnecting notice during resync.

#### Populated

Label the last synced Ticket and disable Join and Leave.

#### Error

Keep the warning until fresh data arrives. Offer retry without discarding the known state.

#### Permission-denied

If access expires, hide protected data and require sign-in.

#### Edge cases

A stale countdown cannot establish Missed. A call may have occurred while offline.

**Interaction notes** — Refresh on return, show the confirmed state and restore only eligible actions. Never replay a tap.

### Screen: Provider Home and Live Queue

**States**

#### Empty

With no saved session, explain why controls are unavailable.

#### Loading

Recheck assignment, Queue and active Ticket before enabling controls.

#### Populated

Keep last known counts and order labeled offline. Disable walk-ins, service actions, recall and all session or configuration changes.

#### Error

If resync fails, remain read-only with a reconnecting message.

#### Permission-denied

Remove venue data on revoked membership or assignment.

#### Edge cases

A new session or different current Ticket may replace the old one. Resolve uncertain outcomes before further action.

**Interaction notes** — Clear the notice only after resync. Require a fresh operator decision for any new action.

## Feature: R-19 · Analytics and counts (P1)

**User story** — As an Admin, I want to compare Queues over time so I can identify busy periods. As Staff, I want today’s counts for my assigned desk so I can track the shift.

**Screens**

- Analytics — Compare operational outcomes for one Queue or the Organization.
- Live Queue — Summarize the assigned Queue for today.

### Screen: Analytics

**States**

#### Empty

For zero Tickets show “No completed activity in this period yet.” Omit empty axes.

#### Loading

Indicate the pending date and Queue selection. Avoid attributing old figures to new filters.

#### Populated

Offer Today, Last 7 Days or Last 30 Days and one or all Queues. Show served, average wait, average valid service, completion rate, missed count and share, Cairo hourly peaks and per-Queue comparisons.

#### Error

Retry with filters preserved. Never present a failed read as zero activity.

#### Permission-denied

Only Organization Admins see full analytics.

#### Edge cases

Count auto-closed as served but exclude from average service and completion rate. Show unavailable for undefined ratios. Retain archived history.

**Interaction notes** — Changing a filter updates all metrics together. Compare served count, average wait and completion rate by Queue.

### Screen: Live Queue

**States**

#### Empty

Show confirmed zero counts on a quiet day.

#### Loading

Wait for today’s data before showing totals.

#### Populated

Show Waiting, Served, Missed and Canceled.

#### Error

Mark stale counts on failure and refresh with the session.

#### Permission-denied

Staff see assigned Queues only, without historical charts or cross-Queue comparisons.

#### Edge cases

Refresh at the Cairo date change. Recall reduces Missed.

**Interaction notes** — Update counts alongside the live list without moving the operator away from service.

## Feature: R-20 · Ticket history (P1)

**User story** — As a Customer, I want to find a past visit so I can check its outcome and review eligibility.

**Screens**

- History — Browse finalized visits from the past 12 months.

### Screen: History

**States**

#### Empty

Encourage scanning a venue QR when there are no visits.

#### Loading

Load the signed-in Customer’s history before showing the empty message.

#### Populated

Newest first, show Organization, Queue, number, date and time, final status, actual wait when served and review status.

#### Error

Retry in place. Distinguish unavailable history from an empty year.

#### Permission-denied

Only the owner can read personal history.

#### Edge cases

Include Missed and Canceled. Auto-closed appears as Completed without a review action. Recalled Tickets return to active tracking.

**Interaction notes** — Open an eligible review from the visit. Refresh its status after submission or expiry.

## Feature: R-21 · Private reviews (P1)

**User story** — As a Customer, I want to give private feedback once. As an Admin, I want to read feedback for my Organization so I can improve service.

**Screens**

- Review form — Rate an eligible completed visit from completion or History.
- Admin Reviews — Read private feedback for this Organization.

### Screen: Review form

**States**

#### Empty

Require one to five stars. Leave the comment optional.

#### Loading

Verify eligibility and prevent repeat submission while saving.

#### Populated

Identify the visit. Allow up to 300 comment characters. Explain Admin-only visibility and that submission is final.

#### Error

Preserve input after validation failure. For uncertain submission check existing review status first.

#### Permission-denied

Only the owning Customer on ordinary Completed Tickets. Exclude Missed, Canceled and automatic closure.

#### Edge cases

After 24 hours show “Review window closed”. If already submitted, show the recorded status without editing.

**Interaction notes** — Submit once, then update completion and History. Recheck the window if the form was left open.

### Screen: Admin Reviews

**States**

#### Empty

Distinguish no reviews from no matches and offer to clear filters.

#### Loading

Load results for the chosen Queue and rating.

#### Populated

Show stars, optional comment, Queue name, timestamp and Ticket number. Never show Customer email.

#### Error

Retry without losing filters.

#### Permission-denied

Admin only within the current Organization. Remove results after access loss.

#### Edge cases

Allow rating-only submissions and long mixed-language comments.

**Interaction notes** — Change Queue or star rating to narrow results. Clearing filters restores the full authorized list.

## Feature: R-22 · Arabic and English (P0)

**User story** — As a user, I want to switch languages without losing my place so I can understand actions and alerts.

**Screens**

- Welcome — Choose the first language before account setup.
- Settings — Change the language across the signed-in experience.

### Screen: Welcome

**States**

#### Empty

Without a preference use Arabic for Arabic devices and English otherwise.

#### Loading

Use the device choice while resolving the saved preference.

#### Populated

Offer Arabic and English before registration.

#### Error

If a saved choice cannot load, keep the language switch reachable.

#### Permission-denied

Public language selection requires no account or OS permission.

#### Edge cases

Keep identifiers readable alongside mixed-direction text.

**Interaction notes** — Switch immediately and retain the current registration step.

### Screen: Settings

**States**

#### Empty

Without a saved choice show the effective device default.

#### Loading

Keep the current selection understandable while applying a change.

#### Populated

Switch Arabic RTL and English LTR across navigation, directional icons, dates, times and notification wording.

#### Error

If saving fails, explain that the choice could not be persisted and offer retry.

#### Permission-denied

All roles can change language. Require the current account for private Settings.

#### Edge cases

Use the matching Organization or Queue name, falling back to the supplied language. Keep long names, large text, numbers and codes readable.

**Interaction notes** — Apply the new direction without signing out. Preserve the current Ticket or Queue and verify translated errors and offline notices.
