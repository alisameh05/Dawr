# R-09 · Live tracking (P0) — Screen prompts

Copy one complete block for the state you want. Each block stands alone.

## Customer Home — Empty

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Customer Home. Find any of up to three active Tickets.

**What's visible:**
Offer scan and code entry for a first visit.

**What the user can do:**
- Primary: Scan a sign or enter its code.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Empty · No active visits.

**Critical affordances:**
Keep the first scan and manual alternative prominent. Show Home, History and Profile without sample active visits. Respect reduced motion and keep important changes readable without animation.
````

## Customer Home — Loading

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Customer Home. Find any of up to three active Tickets.

**What's visible:**
Resolve active Tickets before declaring the list empty.

**What the user can do:**
- Primary: Wait for the Customer’s own Tickets.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Loading · Retrieving active visits.

**Critical affordances:**
Use quiet placeholders for unresolved visits with no sample numbers or false empty message. Respect reduced motion and keep important changes readable without animation.
````

## Customer Home — Populated

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Customer Home. Find any of up to three active Tickets.

**What's visible:**
Show Nile Clinic · A-014 · Waiting · 3 ahead · about 9 minutes and Student Affairs · B-005 · Called · go to the desk. Keep their venue labels and current states unmistakable.

**What the user can do:**
- Primary: Open a Ticket by venue and number.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Populated · Active Tickets available.

**Critical affordances:**
Stack up to three full-width passes. Keep Home, History and Profile labeled. Preserve all calls even when two venues issue the same number. Never hide manual entry after camera denial. Respect reduced motion and keep important changes readable without animation.
````

## Customer Home — Error

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Customer Home. Find any of up to three active Tickets.

**What's visible:**
Keep the last synced list labeled during retries.

**What the user can do:**
- Primary: Retry synchronization.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Error · Live list interrupted.

**Critical affordances:**
Stack up to three full-width passes. Keep Home, History and Profile labeled. Preserve all calls even when two venues issue the same number. Never hide manual entry after camera denial. Never repeat a change automatically on reconnect. Respect reduced motion and keep important changes readable without animation.
````

## Customer Home — Permission-denied

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Customer Home. Find any of up to three active Tickets.

**What's visible:**
Show only the current Customer’s Tickets.

**What the user can do:**
- Primary: Sign in with the owning account.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Permission-denied · Account mismatch.

**Critical affordances:**
Hide protected records and actions immediately. Explain which access is missing without exposing private details. Show only the permitted recovery path. Respect reduced motion and keep important changes readable without animation.
````

## Customer Home — Edge cases

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Customer Home. Find any of up to three active Tickets.

**What's visible:**
At three, explain the limit. Distinguish equal numbers at different venues and surface every call.

**What the user can do:**
- Primary: Open the relevant Ticket and review the limit.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Edge cases · Three active Tickets.

**Critical affordances:**
Stack up to three full-width passes. Keep Home, History and Profile labeled. Preserve all calls even when two venues issue the same number. Never hide manual entry after camera denial. Respect reduced motion and keep important changes readable without animation.
````

## Live Ticket — Empty

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Live Ticket. Show the current turn and what the Customer should do.

**What's visible:**
If no accessible Ticket remains, return to Home or History.

**What the user can do:**
- Primary: Return to Home or History.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Empty · Ticket unavailable.

**Critical affordances:**
Do not invent a Ticket number, position, countdown or outcome. A stale value must be explicitly labeled and unavailable actions must stay disabled. Respect reduced motion and keep important changes readable without animation.
````

## Live Ticket — Loading

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Live Ticket. Show the current turn and what the Customer should do.

**What's visible:**
Resolve the exact Ticket and Queue before showing a timer.

**What the user can do:**
- Primary: Wait for verified status.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Loading · Checking the live turn.

**Critical affordances:**
Do not invent a Ticket number, position, countdown or outcome. A stale value must be explicitly labeled and unavailable actions must stay disabled. Keep pending actions visibly unavailable until the result is known. Respect reduced motion and keep important changes readable without animation.
````

## Live Ticket — Populated

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Live Ticket. Show the current turn and what the Customer should do.

**What's visible:**
Show Student Affairs at Cairo University, Ticket A-014, Open and Waiting, position 4, 3 people ahead and about 9 minutes. On Called, prioritize “Go to the desk” and remaining grace. On Serving, remove the countdown and disable Leave.

**What the user can do:**
- Primary: Check position and estimated wait.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Populated · Waiting at Student Affairs.

**Critical affordances:**
Use a dark charcoal paper pass. Center the large coral Ticket number below the venue and Queue, with position beneath it. Separate the people ahead and estimated wait with a perforation line. The number stays still while counts update. Keep Leave secondary before service. On a confirmed call, show a readable circular grace countdown with “It’s your turn” or “حان دورك”. After completion draw a single check beside the outcome. Respect reduced motion and keep important changes readable without animation.
````

## Live Ticket — Error

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Live Ticket. Show the current turn and what the Customer should do.

**What's visible:**
If updates fail, mark stale information. At zero refresh before declaring a miss.

**What the user can do:**
- Primary: Refresh the current Ticket.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Error · Live update interrupted.

**Critical affordances:**
Show only last confirmed values, labeled with sync time. A timer reaching zero needs a live status check. Keep changes unavailable offline. Respect reduced motion and keep important changes readable without animation.
````

## Live Ticket — Permission-denied

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Live Ticket. Show the current turn and what the Customer should do.

**What's visible:**
Reject links to another Customer’s Ticket without revealing details.

**What the user can do:**
- Primary: Return to personal Tickets.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Permission-denied · Ticket belongs to someone else.

**Critical affordances:**
Do not invent a Ticket number, position, countdown or outcome. A stale value must be explicitly labeled and unavailable actions must stay disabled. Respect reduced motion and keep important changes readable without animation.
````

## Live Ticket — Edge cases

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Live Ticket. Show the current turn and what the Customer should do.

**What's visible:**
Show “Paused — wait time on hold” instead of minutes. Keep the current place. In a draining Queue retain the turn. Give Missed, Canceled and Completed distinct labels. Automatic closure reads Completed without a review action.

**What the user can do:**
- Primary: Keep the place and monitor the pause notice.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Edge cases · Queue paused.

**Critical affordances:**
Retain the dark paper pass and large coral number. Remove the numeric wait while paused. Keep the pause reason and the saved position readable. Respect reduced motion and keep important changes readable without animation.
````
