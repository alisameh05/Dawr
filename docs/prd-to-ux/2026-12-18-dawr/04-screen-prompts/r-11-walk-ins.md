# R-11 · Walk-ins (P0) — Screen prompts

Copy one complete block for the state you want. Each block stands alone.

## Add Walk-in — Empty

````
**What this screen is for:**
Design Dawr (دور) for Android · Assigned Staff or Admin · Add Walk-in. Issue the next number in an Open Queue.

**What's visible:**
Allow an empty label.

**What the user can do:**
- Primary: Issue a Walk-in without a label.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Empty · No visitor label.

**Critical affordances:**
Let the operator issue a Ticket without typing. If a label is entered, show its 40-character limit. Respect reduced motion and keep important changes readable without animation.
````

## Add Walk-in — Loading

````
**What this screen is for:**
Design Dawr (دور) for Android · Assigned Staff or Admin · Add Walk-in. Issue the next number in an Open Queue.

**What's visible:**
Prevent another issue while the request is pending.

**What the user can do:**
- Primary: Wait for the confirmed result.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Loading · Issuing one number.

**Critical affordances:**
Allow a short optional label with a 40-character count. Use one sequence for app and walk-in visitors. Let a confirmed row settle into place without moving the operator’s controls. Keep pending actions visibly unavailable until the result is known. Respect reduced motion and keep important changes readable without animation.
````

## Add Walk-in — Populated

````
**What this screen is for:**
Design Dawr (دور) for Android · Assigned Staff or Admin · Add Walk-in. Issue the next number in an Open Queue.

**What's visible:**
Accept an optional label up to 40 characters. Show the assigned number and Walk-in marker in the shared list.

**What the user can do:**
- Primary: Read the number aloud.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Populated · Walk-in added.

**Critical affordances:**
Allow a short optional label with a 40-character count. Use one sequence for app and walk-in visitors. Let a confirmed row settle into place without moving the operator’s controls. Respect reduced motion and keep important changes readable without animation.
````

## Add Walk-in — Error

````
**What this screen is for:**
Design Dawr (دور) for Android · Assigned Staff or Admin · Add Walk-in. Issue the next number in an Open Queue.

**What's visible:**
Explain a full or no-longer-open Queue. Resolve an uncertain submission before adding again.

**What the user can do:**
- Primary: Check Queue status and available capacity.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Error · Intake blocked.

**Critical affordances:**
If the earlier issue request is uncertain, check the current line before permitting another issue. Never repeat a change automatically on reconnect. Respect reduced motion and keep important changes readable without animation.
````

## Add Walk-in — Permission-denied

````
**What this screen is for:**
Design Dawr (دور) for Android · Assigned Staff or Admin · Add Walk-in. Issue the next number in an Open Queue.

**What's visible:**
Only assigned Staff or the Organization Admin.

**What the user can do:**
- Primary: Return to assigned Queues.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Permission-denied · No desk assignment.

**Critical affordances:**
Hide protected records and actions immediately. Explain which access is missing without exposing private details. Show only the permitted recovery path. Respect reduced motion and keep important changes readable without animation.
````

## Add Walk-in — Edge cases

````
**What this screen is for:**
Design Dawr (دور) for Android · Assigned Staff or Admin · Add Walk-in. Issue the next number in an Open Queue.

**What's visible:**
Preserve the full number past 999. Walk-ins receive no push alert.

**What the user can do:**
- Primary: Read the complete number aloud.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Edge cases · Numbering beyond 999.

**Critical affordances:**
Allow a short optional label with a 40-character count. Use one sequence for app and walk-in visitors. Let a confirmed row settle into place without moving the operator’s controls. Respect reduced motion and keep important changes readable without animation.
````
