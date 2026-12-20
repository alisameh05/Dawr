# R-02 · Account deletion (P0) — Screen prompts

Copy one complete block for the state you want. Each block stands alone.

## Delete Account — Empty

````
**What this screen is for:**
Design Dawr (دور) for Android · Account holder · Delete Account. Confirm permanent deletion from Settings.

**What's visible:**
Explain erasure within 24 hours and anonymized history. Leave confirmation blank.

**What the user can do:**
- Primary: Review the consequences or go back.

**Feel:**
Use a friendly, direct voice, open spacing and soft corners. Keep guidance short. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Empty · Confirmation blank.

**Critical affordances:**
Keep backing out easy before submission. Mention Staff access loss, anonymized history and the erasure window. After confirmed deletion, return to signed-out Welcome. Respect reduced motion and keep important changes readable without animation.
````

## Delete Account — Loading

````
**What this screen is for:**
Design Dawr (دور) for Android · Account holder · Delete Account. Confirm permanent deletion from Settings.

**What's visible:**
Check eligibility, then lock submission during deletion.

**What the user can do:**
- Primary: Wait for a definitive result.

**Feel:**
Use a friendly, direct voice, open spacing and soft corners. Keep guidance short. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Loading · Deletion pending.

**Critical affordances:**
Keep the decision locked during the request. Do not show success or start a second deletion until confirmed. Respect reduced motion and keep important changes readable without animation.
````

## Delete Account — Populated

````
**What this screen is for:**
Design Dawr (دور) for Android · Account holder · Delete Account. Confirm permanent deletion from Settings.

**What's visible:**
Show which Waiting and Called Tickets will be canceled or which Staff access will end. Require recent sign-in and the exact word DELETE. Explain anonymized history and erasure within 24 hours.

**What the user can do:**
- Primary: Type DELETE and confirm once.
- Secondary: Return to Settings without deleting anything.

**Feel:**
Use a friendly, direct voice, open spacing and soft corners. Keep guidance short. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Populated · Identity verified.

**Critical affordances:**
Keep backing out easy before submission. Mention Staff access loss, anonymized history and the erasure window. After confirmed deletion, return to signed-out Welcome. Respect reduced motion and keep important changes readable without animation.
````

## Delete Account — Error

````
**What this screen is for:**
Design Dawr (دور) for Android · Account holder · Delete Account. Confirm permanent deletion from Settings.

**What's visible:**
For a stale login, reauthenticate. If the result is uncertain, verify account status before another attempt.

**What the user can do:**
- Primary: Sign in again before confirming.

**Feel:**
Use a friendly, direct voice, open spacing and soft corners. Keep guidance short. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Error · Authentication expired.

**Critical affordances:**
Keep backing out easy before submission. Mention Staff access loss, anonymized history and the erasure window. After confirmed deletion, return to signed-out Welcome. Never repeat a change automatically on reconnect. Respect reduced motion and keep important changes readable without animation.
````

## Delete Account — Permission-denied

````
**What this screen is for:**
Design Dawr (دور) for Android · Account holder · Delete Account. Confirm permanent deletion from Settings.

**What's visible:**
Only the account owner can proceed. Direct an Admin who owns an Organization to its closure flow.

**What the user can do:**
- Primary: Review the Organization closure prerequisites.

**Feel:**
Use a friendly, direct voice, open spacing and soft corners. Keep guidance short. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Permission-denied · Organization still owned.

**Critical affordances:**
Keep personal deletion blocked. Explain that all Queues must close and the Organization must be deleted first. Respect reduced motion and keep important changes readable without animation.
````

## Delete Account — Edge cases

````
**What this screen is for:**
Design Dawr (دور) for Android · Account holder · Delete Account. Confirm permanent deletion from Settings.

**What's visible:**
Warn that Waiting and Called Tickets are canceled. Do not promise cancellation of service already underway.

**What the user can do:**
- Primary: Check affected Tickets before deciding.

**Feel:**
Use a friendly, direct voice, open spacing and soft corners. Keep guidance short. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Edge cases · Active turns at risk.

**Critical affordances:**
Keep backing out easy before submission. Mention Staff access loss, anonymized history and the erasure window. After confirmed deletion, return to signed-out Welcome. Respect reduced motion and keep important changes readable without animation.
````

## Delete Organization — Empty

````
**What this screen is for:**
Design Dawr (دور) for Android · Organization Admin · Delete Organization. Resolve the Admin prerequisite separately from personal deletion.

**What's visible:**
Show personal Settings with the account deletion path available. The Organization prerequisite is already satisfied.

**What the user can do:**
- Primary: Continue to personal account settings.

**Feel:**
Use a friendly, direct voice, open spacing and soft corners. Keep guidance short. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Empty · No Organization owned.

**Critical affordances:**
Keep account deletion a separate, explicitly confirmed action. Respect reduced motion and keep important changes readable without animation.
````

## Delete Organization — Loading

````
**What this screen is for:**
Design Dawr (دور) for Android · Organization Admin · Delete Organization. Resolve the Admin prerequisite separately from personal deletion.

**What's visible:**
Check all Queue statuses before enabling deletion.

**What the user can do:**
- Primary: Wait for every Queue status.

**Feel:**
Use a friendly, direct voice, open spacing and soft corners. Keep guidance short. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Loading · Checking closure.

**Critical affordances:**
Name the Organization before any irreversible action. Explain removal of Staff and archival of Queues. Keep personal account deletion a separate decision. Keep pending actions visibly unavailable until the result is known. Respect reduced motion and keep important changes readable without animation.
````

## Delete Organization — Populated

````
**What this screen is for:**
Design Dawr (دور) for Android · Organization Admin · Delete Organization. Resolve the Admin prerequisite separately from personal deletion.

**What's visible:**
Explain Staff removal and Queue archival. Require recent authentication and DELETE.

**What the user can do:**
- Primary: Type DELETE and confirm Organization deletion.
- Secondary: Go back without removing the Organization.

**Feel:**
Use a friendly, direct voice, open spacing and soft corners. Keep guidance short. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Populated · All Queues closed.

**Critical affordances:**
Name the Organization before any irreversible action. Explain removal of Staff and archival of Queues. Keep personal account deletion a separate decision. Respect reduced motion and keep important changes readable without animation.
````

## Delete Organization — Error

````
**What this screen is for:**
Design Dawr (دور) for Android · Organization Admin · Delete Organization. Resolve the Admin prerequisite separately from personal deletion.

**What's visible:**
If a Queue reopened, name the blocker and return to Queue operations.

**What the user can do:**
- Primary: Open the named Queue.

**Feel:**
Use a friendly, direct voice, open spacing and soft corners. Keep guidance short. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Error · Queue reopened.

**Critical affordances:**
Identify the reopened Queue. Keep Organization deletion unavailable until every Queue has closed. Respect reduced motion and keep important changes readable without animation.
````

## Delete Organization — Permission-denied

````
**What this screen is for:**
Design Dawr (دور) for Android · Organization Admin · Delete Organization. Resolve the Admin prerequisite separately from personal deletion.

**What's visible:**
Restrict to the owning Admin.

**What the user can do:**
- Primary: Return to permitted settings.

**Feel:**
Use a friendly, direct voice, open spacing and soft corners. Keep guidance short. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Permission-denied · Non-owner.

**Critical affordances:**
Hide protected records and actions immediately. Explain which access is missing without exposing private details. Show only the permitted recovery path. Respect reduced motion and keep important changes readable without animation.
````

## Delete Organization — Edge cases

````
**What this screen is for:**
Design Dawr (دور) for Android · Organization Admin · Delete Organization. Resolve the Admin prerequisite separately from personal deletion.

**What's visible:**
Every Queue must be Closed, including those still draining. No ownership transfer in v1.

**What the user can do:**
- Primary: Review remaining visits and wait for closure.

**Feel:**
Use a friendly, direct voice, open spacing and soft corners. Keep guidance short. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Edge cases · One Queue still draining.

**Critical affordances:**
Name the Organization before any irreversible action. Explain removal of Staff and archival of Queues. Keep personal account deletion a separate decision. Respect reduced motion and keep important changes readable without animation.
````
