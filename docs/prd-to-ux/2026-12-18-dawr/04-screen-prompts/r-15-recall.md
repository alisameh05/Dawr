# R-15 · Recall (P1) — Screen prompts

Copy one complete block for the state you want. Each block stands alone.

## Missed list — Empty

````
**What this screen is for:**
Design Dawr (دور) for Android · Assigned Staff or Admin · Missed list. Recall a visitor from the current session.

**What's visible:**
Explain that no Tickets were missed this session.

**What the user can do:**
- Primary: Return to the waiting line.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Empty · No misses in this session.

**Critical affordances:**
Keep Missed visibly empty for this session with no recall control. Respect reduced motion and keep important changes readable without animation.
````

## Missed list — Loading

````
**What this screen is for:**
Design Dawr (دور) for Android · Assigned Staff or Admin · Missed list. Recall a visitor from the current session.

**What's visible:**
Resolve session identity, status and active slot.

**What the user can do:**
- Primary: Wait for the current slot.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Loading · Checking recall eligibility.

**Critical affordances:**
Keep Waiting and Missed separate. Recall only in the same Open or Draining session with a free slot. On confirmation decrease Missed, start fresh grace, alert the app visitor and offer Start Serving. Keep pending actions visibly unavailable until the result is known. Respect reduced motion and keep important changes readable without animation.
````

## Missed list — Populated

````
**What this screen is for:**
Design Dawr (دور) for Android · Assigned Staff or Admin · Missed list. Recall a visitor from the current session.

**What's visible:**
Show missed numbers and labels. Enable Recall for the same Open or Draining session with an empty slot.

**What the user can do:**
- Primary: Recall the selected visitor.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Populated · Missed visitor present.

**Critical affordances:**
Keep Waiting and Missed separate. Recall only in the same Open or Draining session with a free slot. On confirmation decrease Missed, start fresh grace, alert the app visitor and offer Start Serving. Respect reduced motion and keep important changes readable without animation.
````

## Missed list — Error

````
**What this screen is for:**
Design Dawr (دور) for Android · Assigned Staff or Admin · Missed list. Recall a visitor from the current session.

**What's visible:**
If another visitor was called first, refresh and explain why Recall is unavailable.

**What the user can do:**
- Primary: Return to the active Ticket.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Error · Another visitor was called.

**Critical affordances:**
Keep Waiting and Missed separate. Recall only in the same Open or Draining session with a free slot. On confirmation decrease Missed, start fresh grace, alert the app visitor and offer Start Serving. Never repeat a change automatically on reconnect. Respect reduced motion and keep important changes readable without animation.
````

## Missed list — Permission-denied

````
**What this screen is for:**
Design Dawr (دور) for Android · Assigned Staff or Admin · Missed list. Recall a visitor from the current session.

**What's visible:**
Require operator access for this Queue.

**What the user can do:**
- Primary: Return to permitted work.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Permission-denied · Unassigned operator.

**Critical affordances:**
Hide protected records and actions immediately. Explain which access is missing without exposing private details. Show only the permitted recovery path. Respect reduced motion and keep important changes readable without animation.
````

## Missed list — Edge cases

````
**What this screen is for:**
Design Dawr (دور) for Android · Assigned Staff or Admin · Missed list. Recall a visitor from the current session.

**What's visible:**
Block while Paused, after closure or reset, or with another Called or Serving Ticket.

**What the user can do:**
- Primary: Read why this Ticket cannot be recalled.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Edge cases · Session closed or replaced.

**Critical affordances:**
State why recall is unavailable. Do not expose an active recall action for an expired session. Respect reduced motion and keep important changes readable without animation.
````
