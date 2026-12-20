# R-13 · Prolonged service (P0) — Screen prompts

Copy one complete block for the state you want. Each block stands alone.

## Live Queue — Empty

````
**What this screen is for:**
Design Dawr (دور) for Android · Assigned Staff or Admin · Live Queue. Surface a long-running service without interrupting it.

**What's visible:**
No reminder before the threshold or when no Ticket is Serving.

**What the user can do:**
- Primary: Continue normal desk work.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Empty · No overdue service.

**Critical affordances:**
Keep today’s line and ordinary service action visible. Do not show an early warning. Respect reduced motion and keep important changes readable without animation.
````

## Live Queue — Loading

````
**What this screen is for:**
Design Dawr (دور) for Android · Assigned Staff or Admin · Live Queue. Surface a long-running service without interrupting it.

**What's visible:**
Resolve the saved start time after returning to the screen.

**What the user can do:**
- Primary: Wait for the original start time.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Loading · Reopening an active service.

**Critical affordances:**
Keep reminders nonblocking and preserve the operator’s current action. Distinguish the four-hour limit from Cairo midnight. Customers see Completed without an internal reason. Keep pending actions visibly unavailable until the result is known. Respect reduced motion and keep important changes readable without animation.
````

## Live Queue — Populated

````
**What this screen is for:**
Design Dawr (دور) for Android · Assigned Staff or Admin · Live Queue. Surface a long-running service without interrupting it.

**What's visible:**
Show A-014 with 31 minutes of elapsed service and a quiet reminder to complete when finished. Leave the waiting order visible.

**What the user can do:**
- Primary: Complete only when service has ended.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Populated · Thirty minutes elapsed.

**Critical affordances:**
Keep reminders nonblocking and preserve the operator’s current action. Distinguish the four-hour limit from Cairo midnight. Customers see Completed without an internal reason. Respect reduced motion and keep important changes readable without animation.
````

## Live Queue — Error

````
**What this screen is for:**
Design Dawr (دور) for Android · Assigned Staff or Admin · Live Queue. Surface a long-running service without interrupting it.

**What's visible:**
If completion conflicts with automatic closure, refresh and remove the obsolete action.

**What the user can do:**
- Primary: Refresh the slot.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Error · Service closed elsewhere.

**Critical affordances:**
Keep reminders nonblocking and preserve the operator’s current action. Distinguish the four-hour limit from Cairo midnight. Customers see Completed without an internal reason. Never repeat a change automatically on reconnect. Respect reduced motion and keep important changes readable without animation.
````

## Live Queue — Permission-denied

````
**What this screen is for:**
Design Dawr (دور) for Android · Assigned Staff or Admin · Live Queue. Surface a long-running service without interrupting it.

**What's visible:**
Only operators authorized for this Queue see service controls.

**What the user can do:**
- Primary: Return to assigned work.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Permission-denied · Desk access lost.

**Critical affordances:**
Hide protected records and actions immediately. Explain which access is missing without exposing private details. Show only the permitted recovery path. Respect reduced motion and keep important changes readable without animation.
````

## Live Queue — Edge cases

````
**What this screen is for:**
Design Dawr (دور) for Android · Assigned Staff or Admin · Live Queue. Surface a long-running service without interrupting it.

**What's visible:**
After four hours or at Cairo midnight, show automatic closure. Exclude the duration from estimates and average service time.

**What the user can do:**
- Primary: Review the closure reason and current slot.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Edge cases · Automatic closure.

**Critical affordances:**
Keep reminders nonblocking and preserve the operator’s current action. Distinguish the four-hour limit from Cairo midnight. Customers see Completed without an internal reason. Respect reduced motion and keep important changes readable without animation.
````
