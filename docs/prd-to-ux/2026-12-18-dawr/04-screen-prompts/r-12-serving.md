# R-12 · Serving lifecycle (P0) — Screen prompts

Copy one complete block for the state you want. Each block stands alone.

## Live Queue — Empty

````
**What this screen is for:**
Design Dawr (دور) for Android · Assigned Staff or Admin · Live Queue. Operate one active place and monitor the waiting line.

**What's visible:**
If nobody is waiting and the slot is free, disable Call Next. Keep eligible walk-in entry available.

**What the user can do:**
- Primary: Add a walk-in if intake is open.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Empty · Free desk and empty line.

**Critical affordances:**
Keep the active area empty and Call Next disabled. Show today’s counts and the separate walk-in action only if eligible. Respect reduced motion and keep important changes readable without animation.
````

## Live Queue — Loading

````
**What this screen is for:**
Design Dawr (دور) for Android · Assigned Staff or Admin · Live Queue. Operate one active place and monitor the waiting line.

**What's visible:**
Resolve the session, active Ticket and ordered list before enabling actions.

**What the user can do:**
- Primary: Wait for the current slot.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Loading · Checking the live session.

**Critical affordances:**
Keep the current number and action stable above the moving line. Calling starts a grace ring with readable time. Starting service replaces it with elapsed time and Complete. Keep Mark Absent separate. Hide emails and never call the next visitor automatically. Keep pending actions visibly unavailable until the result is known. Respect reduced motion and keep important changes readable without animation.
````

## Live Queue — Populated

````
**What this screen is for:**
Design Dawr (دور) for Android · Assigned Staff or Admin · Live Queue. Operate one active place and monitor the waiting line.

**What's visible:**
Lead with Called A-014, Ali, 02:47 remaining and Start Serving. Show today’s counts and an ordered waiting line with A-015 marked Walk-in and A-016 with a Display Name. Keep Call Next unavailable until the active slot clears.

**What the user can do:**
- Primary: Start Serving when the visitor arrives or mark absent.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Populated · One visitor called.

**Critical affordances:**
Keep the current number and action stable above the moving line. Calling starts a grace ring with readable time. Starting service replaces it with elapsed time and Complete. Keep Mark Absent separate. Hide emails and never call the next visitor automatically. Respect reduced motion and keep important changes readable without animation.
````

## Live Queue — Error

````
**What this screen is for:**
Design Dawr (دور) for Android · Assigned Staff or Admin · Live Queue. Operate one active place and monitor the waiting line.

**What's visible:**
If another operator acted or the Customer left, refresh the slot and explain the changed action.

**What the user can do:**
- Primary: Review the refreshed current visitor.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Error · Competing action.

**Critical affordances:**
Keep the current number and action stable above the moving line. Calling starts a grace ring with readable time. Starting service replaces it with elapsed time and Complete. Keep Mark Absent separate. Hide emails and never call the next visitor automatically. Never repeat a change automatically on reconnect. Respect reduced motion and keep important changes readable without animation.
````

## Live Queue — Permission-denied

````
**What this screen is for:**
Design Dawr (دور) for Android · Assigned Staff or Admin · Live Queue. Operate one active place and monitor the waiting line.

**What's visible:**
Require assignment or Admin access. Never show Customer email.

**What the user can do:**
- Primary: Return to permitted Queues.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Permission-denied · Assignment lost.

**Critical affordances:**
Hide protected records and actions immediately. Explain which access is missing without exposing private details. Show only the permitted recovery path. Respect reduced motion and keep important changes readable without animation.
````

## Live Queue — Edge cases

````
**What this screen is for:**
Design Dawr (دور) for Android · Assigned Staff or Admin · Live Queue. Operate one active place and monitor the waiting line.

**What's visible:**
Only one Called or Serving Ticket at once. Expired grace or manual skip produces Missed. Never advance automatically.

**What the user can do:**
- Primary: Check Missed before calling anyone else.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Edge cases · Grace expired.

**Critical affordances:**
Show Missed only after confirmation. Clear the active slot and keep Call Next a deliberate operator action. Respect reduced motion and keep important changes readable without animation.
````
