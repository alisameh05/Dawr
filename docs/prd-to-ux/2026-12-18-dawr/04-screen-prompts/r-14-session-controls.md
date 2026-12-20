# R-14 · Session controls (P0) — Screen prompts

Copy one complete block for the state you want. Each block stands alone.

## Live Queue — Empty

````
**What this screen is for:**
Design Dawr (دور) for Android · Assigned Staff or Admin · Live Queue. Open, pause, resume or reset a session.

**What's visible:**
A Closed Queue offers Start New Session.

**What the user can do:**
- Primary: Start a new session.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Empty · Closed session.

**Critical affordances:**
Separate session changes from individual service actions. Pause keeps the line and numbering intact. Only a new session resets the next number to 001. Respect reduced motion and keep important changes readable without animation.
````

## Live Queue — Loading

````
**What this screen is for:**
Design Dawr (دور) for Android · Assigned Staff or Admin · Live Queue. Open, pause, resume or reset a session.

**What's visible:**
Check the current session before enabling transitions.

**What the user can do:**
- Primary: Wait for valid actions.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Loading · Checking session identity.

**Critical affordances:**
Separate session changes from individual service actions. Pause keeps the line and numbering intact. Only a new session resets the next number to 001. Keep pending actions visibly unavailable until the result is known. Respect reduced motion and keep important changes readable without animation.
````

## Live Queue — Populated

````
**What this screen is for:**
Design Dawr (دور) for Android · Assigned Staff or Admin · Live Queue. Open, pause, resume or reset a session.

**What's visible:**
Open permits intake. Pause preserves existing places and stops joins and walk-ins. Resume restores intake.

**What the user can do:**
- Primary: Pause intake or review closure options.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Populated · Open session.

**Critical affordances:**
Separate session changes from individual service actions. Pause keeps the line and numbering intact. Only a new session resets the next number to 001. Respect reduced motion and keep important changes readable without animation.
````

## Live Queue — Error

````
**What this screen is for:**
Design Dawr (دور) for Android · Assigned Staff or Admin · Live Queue. Open, pause, resume or reset a session.

**What's visible:**
If the status changed elsewhere, reload before offering a valid transition.

**What the user can do:**
- Primary: Review the latest session first.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Error · Status changed remotely.

**Critical affordances:**
Separate session changes from individual service actions. Pause keeps the line and numbering intact. Only a new session resets the next number to 001. Never repeat a change automatically on reconnect. Respect reduced motion and keep important changes readable without animation.
````

## Live Queue — Permission-denied

````
**What this screen is for:**
Design Dawr (دور) for Android · Assigned Staff or Admin · Live Queue. Open, pause, resume or reset a session.

**What's visible:**
Only assigned Staff and Admins operate sessions.

**What the user can do:**
- Primary: Return to the permitted Queue list.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Permission-denied · Operator access required.

**Critical affordances:**
Hide protected records and actions immediately. Explain which access is missing without exposing private details. Show only the permitted recovery path. Respect reduced motion and keep important changes readable without animation.
````

## Live Queue — Edge cases

````
**What this screen is for:**
Design Dawr (دور) for Android · Assigned Staff or Admin · Live Queue. Open, pause, resume or reset a session.

**What's visible:**
Cairo midnight cancels Waiting and Called, auto-closes Serving and closes the session. Next session starts at 001.

**What the user can do:**
- Primary: Review the closed session before starting another.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Edge cases · Cairo midnight reset.

**Critical affordances:**
Separate session changes from individual service actions. Pause keeps the line and numbering intact. Only a new session resets the next number to 001. Respect reduced motion and keep important changes readable without animation.
````

## Close Queue — Empty

````
**What this screen is for:**
Design Dawr (دور) for Android · Assigned Staff or Admin · Close Queue. Choose how remaining visits end.

**What's visible:**
With no active Tickets, explain that closure can finish immediately.

**What the user can do:**
- Primary: Confirm immediate closure or go back.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Empty · No active visits.

**Critical affordances:**
Show zero affected visits. Keep closing deliberate with a separate path back. Respect reduced motion and keep important changes readable without animation.
````

## Close Queue — Loading

````
**What this screen is for:**
Design Dawr (دور) for Android · Assigned Staff or Admin · Close Queue. Choose how remaining visits end.

**What's visible:**
Refresh active counts and await the chosen command.

**What the user can do:**
- Primary: Wait for current counts.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Loading · Checking affected visitors.

**Critical affordances:**
Separate the two outcomes in plain language. Show current Waiting, Called and Serving totals before a decision. Require explicit confirmation for cancellation and offer a safe way back. Keep pending actions visibly unavailable until the result is known. Respect reduced motion and keep important changes readable without animation.
````

## Close Queue — Populated

````
**What this screen is for:**
Design Dawr (دور) for Android · Assigned Staff or Admin · Close Queue. Choose how remaining visits end.

**What's visible:**
Show 2 Waiting, 1 Called and 0 Serving. Drain stops intake and finishes existing visits before closing automatically. Cancel remaining ends Waiting and Called visits and alerts affected app Customers.

**What the user can do:**
- Primary: Choose whether to finish or cancel remaining visits.
- Secondary: Go back with the Queue unchanged.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Populated · Visitors remain.

**Critical affordances:**
Separate the two outcomes in plain language. Show current Waiting, Called and Serving totals before a decision. Require explicit confirmation for cancellation and offer a safe way back. Respect reduced motion and keep important changes readable without animation.
````

## Close Queue — Error

````
**What this screen is for:**
Design Dawr (دور) for Android · Assigned Staff or Admin · Close Queue. Choose how remaining visits end.

**What's visible:**
If Serving blocks cancellation, direct the operator to Complete first.

**What the user can do:**
- Primary: Return to service before cancellation.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Error · Someone is being served.

**Critical affordances:**
Keep cancellation blocked. Make the current visitor and the way back to service easy to find. Respect reduced motion and keep important changes readable without animation.
````

## Close Queue — Permission-denied

````
**What this screen is for:**
Design Dawr (دور) for Android · Assigned Staff or Admin · Close Queue. Choose how remaining visits end.

**What's visible:**
Require current operator rights. Disable changes offline.

**What the user can do:**
- Primary: Dismiss without changing the Queue.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Permission-denied · Operator rights lost.

**Critical affordances:**
Hide protected records and actions immediately. Explain which access is missing without exposing private details. Show only the permitted recovery path. Respect reduced motion and keep important changes readable without animation.
````

## Close Queue — Edge cases

````
**What this screen is for:**
Design Dawr (دور) for Android · Assigned Staff or Admin · Close Queue. Choose how remaining visits end.

**What's visible:**
Draining may still have a current visitor. Never describe a draining Queue as already Closed.

**What the user can do:**
- Primary: Finish remaining visits and monitor the count.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Edge cases · Drain in progress.

**Critical affordances:**
Separate the two outcomes in plain language. Show current Waiting, Called and Serving totals before a decision. Require explicit confirmation for cancellation and offer a safe way back. Respect reduced motion and keep important changes readable without animation.
````
