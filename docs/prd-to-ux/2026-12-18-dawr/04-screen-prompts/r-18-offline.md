# R-18 · Connectivity loss (P0) — Screen prompts

Copy one complete block for the state you want. Each block stands alone.

## Customer Home and Live Ticket — Empty

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Customer Home and Live Ticket. Keep the last known turn readable during interruption.

**What's visible:**
Without a snapshot, explain that current status requires a connection.

**What the user can do:**
- Primary: Retry when connected.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Empty · Offline before first sync.

**Critical affordances:**
Show the connection requirement without sample visits, countdowns or a false empty result. Respect reduced motion and keep important changes readable without animation.
````

## Customer Home and Live Ticket — Loading

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Customer Home and Live Ticket. Keep the last known turn readable during interruption.

**What's visible:**
Show a persistent reconnecting notice during resync.

**What the user can do:**
- Primary: Wait for current Ticket status.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Loading · Reconnecting.

**Critical affordances:**
Do not invent a Ticket number, position, countdown or outcome. A stale value must be explicitly labeled and unavailable actions must stay disabled. Keep pending actions visibly unavailable until the result is known. Respect reduced motion and keep important changes readable without animation.
````

## Customer Home and Live Ticket — Populated

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Customer Home and Live Ticket. Keep the last known turn readable during interruption.

**What's visible:**
Label the last synced Ticket and disable Join and Leave.

**What the user can do:**
- Primary: Read the last known turn.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Populated · Offline with saved information.

**Critical affordances:**
Distinguish last sync time from remaining grace. Restore eligible actions only after fresh data arrives. Never infer a missed turn from a stale timer or replay a previous tap. Respect reduced motion and keep important changes readable without animation.
````

## Customer Home and Live Ticket — Error

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Customer Home and Live Ticket. Keep the last known turn readable during interruption.

**What's visible:**
Keep the warning until fresh data arrives. Offer retry without discarding the known state.

**What the user can do:**
- Primary: Retry the connection.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Error · Repeated connection failure.

**Critical affordances:**
Distinguish last sync time from remaining grace. Restore eligible actions only after fresh data arrives. Never infer a missed turn from a stale timer or replay a previous tap. Never repeat a change automatically on reconnect. Respect reduced motion and keep important changes readable without animation.
````

## Customer Home and Live Ticket — Permission-denied

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Customer Home and Live Ticket. Keep the last known turn readable during interruption.

**What's visible:**
If access expires, hide protected data and require sign-in.

**What the user can do:**
- Primary: Sign in before showing private data.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Permission-denied · Expired account access.

**Critical affordances:**
Do not invent a Ticket number, position, countdown or outcome. A stale value must be explicitly labeled and unavailable actions must stay disabled. Respect reduced motion and keep important changes readable without animation.
````

## Customer Home and Live Ticket — Edge cases

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Customer Home and Live Ticket. Keep the last known turn readable during interruption.

**What's visible:**
A stale countdown cannot establish Missed. A call may have occurred while offline.

**What the user can do:**
- Primary: Check the live result on reconnect.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Edge cases · Grace expired while disconnected.

**Critical affordances:**
Distinguish last sync time from remaining grace. Restore eligible actions only after fresh data arrives. Never infer a missed turn from a stale timer or replay a previous tap. Respect reduced motion and keep important changes readable without animation.
````

## Provider Home and Live Queue — Empty

````
**What this screen is for:**
Design Dawr (دور) for Android · Provider · Provider Home and Live Queue. Keep operators aware of interrupted synchronization.

**What's visible:**
With no saved session, explain why controls are unavailable.

**What the user can do:**
- Primary: Reconnect before operating.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Empty · No saved session.

**Critical affordances:**
Show why controls are locked without inventing a session, visitor or count. Respect reduced motion and keep important changes readable without animation.
````

## Provider Home and Live Queue — Loading

````
**What this screen is for:**
Design Dawr (دور) for Android · Provider · Provider Home and Live Queue. Keep operators aware of interrupted synchronization.

**What's visible:**
Recheck assignment, Queue and active Ticket before enabling controls.

**What the user can do:**
- Primary: Wait for current assignments and session.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Loading · Revalidating the workspace.

**Critical affordances:**
Make the read-only state unmistakable. Resolve any uncertain operation against the live session. Re-enable only permitted actions after verification and require a new decision. Keep pending actions visibly unavailable until the result is known. Respect reduced motion and keep important changes readable without animation.
````

## Provider Home and Live Queue — Populated

````
**What this screen is for:**
Design Dawr (دور) for Android · Provider · Provider Home and Live Queue. Keep operators aware of interrupted synchronization.

**What's visible:**
Keep last known counts and order labeled offline. Disable walk-ins, service actions, recall and all session or configuration changes.

**What the user can do:**
- Primary: Read last synced counts and order.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Populated · Offline desk.

**Critical affordances:**
Make the read-only state unmistakable. Resolve any uncertain operation against the live session. Re-enable only permitted actions after verification and require a new decision. Respect reduced motion and keep important changes readable without animation.
````

## Provider Home and Live Queue — Error

````
**What this screen is for:**
Design Dawr (دور) for Android · Provider · Provider Home and Live Queue. Keep operators aware of interrupted synchronization.

**What's visible:**
If resync fails, remain read-only with a reconnecting message.

**What the user can do:**
- Primary: Retry without sending a command.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Error · Resync unsuccessful.

**Critical affordances:**
Make the read-only state unmistakable. Resolve any uncertain operation against the live session. Re-enable only permitted actions after verification and require a new decision. Never repeat a change automatically on reconnect. Respect reduced motion and keep important changes readable without animation.
````

## Provider Home and Live Queue — Permission-denied

````
**What this screen is for:**
Design Dawr (دور) for Android · Provider · Provider Home and Live Queue. Keep operators aware of interrupted synchronization.

**What's visible:**
Remove venue data on revoked membership or assignment.

**What the user can do:**
- Primary: Return to the permitted provider destination.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Permission-denied · Membership revoked.

**Critical affordances:**
Hide protected records and actions immediately. Explain which access is missing without exposing private details. Show only the permitted recovery path. Respect reduced motion and keep important changes readable without animation.
````

## Provider Home and Live Queue — Edge cases

````
**What this screen is for:**
Design Dawr (دور) for Android · Provider · Provider Home and Live Queue. Keep operators aware of interrupted synchronization.

**What's visible:**
A new session or different current Ticket may replace the old one. Resolve uncertain outcomes before further action.

**What the user can do:**
- Primary: Inspect the new active Ticket before acting.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Edge cases · Session replaced.

**Critical affordances:**
Make the read-only state unmistakable. Resolve any uncertain operation against the live session. Re-enable only permitted actions after verification and require a new decision. Respect reduced motion and keep important changes readable without animation.
````
