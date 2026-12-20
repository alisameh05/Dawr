# R-10 · Leaving a Queue (P0) — Screen prompts

Copy one complete block for the state you want. Each block stands alone.

## Leave confirmation — Empty

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Leave confirmation. Confirm loss of the selected place.

**What's visible:**
Show the current Ticket status without asking the Customer to leave.

**What the user can do:**
- Primary: Return to the current status.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Empty · No eligible Ticket.

**Critical affordances:**
Keep the verified service status visible and omit the cancellation decision entirely. Respect reduced motion and keep important changes readable without animation.
````

## Leave confirmation — Loading

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Leave confirmation. Confirm loss of the selected place.

**What's visible:**
Await cancellation without allowing a second request.

**What the user can do:**
- Primary: Wait for the outcome.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Loading · Cancellation pending.

**Critical affordances:**
Do not invent a Ticket number, position, countdown or outcome. A stale value must be explicitly labeled and unavailable actions must stay disabled. Keep pending actions visibly unavailable until the result is known. Respect reduced motion and keep important changes readable without animation.
````

## Leave confirmation — Populated

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Leave confirmation. Confirm loss of the selected place.

**What's visible:**
For Waiting or Called, identify the Ticket and explain losing the spot and the five-minute same-Queue cooldown.

**What the user can do:**
- Primary: Confirm loss of this place or keep it.
- Secondary: Dismiss without changing the Ticket.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Populated · Leaving before service.

**Critical affordances:**
Identify the exact venue and number whenever authorized. Make keeping the place easy. Only after confirmed cancellation show Canceled and the remaining same-Queue cooldown. Respect reduced motion and keep important changes readable without animation.
````

## Leave confirmation — Error

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Leave confirmation. Confirm loss of the selected place.

**What's visible:**
On failure refresh the Ticket before offering another attempt.

**What the user can do:**
- Primary: Check the current Ticket before retrying.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Error · Cancellation uncertain.

**Critical affordances:**
Identify the exact venue and number whenever authorized. Make keeping the place easy. Only after confirmed cancellation show Canceled and the remaining same-Queue cooldown. Never repeat a change automatically on reconnect. Respect reduced motion and keep important changes readable without animation.
````

## Leave confirmation — Permission-denied

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Leave confirmation. Confirm loss of the selected place.

**What's visible:**
Only the owning Customer may leave. Disable while offline.

**What the user can do:**
- Primary: Return to the permitted view.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Permission-denied · Leave unavailable.

**Critical affordances:**
Only the owning Customer can leave a Queue. Withhold another person’s Ticket details and disable changes offline. Respect reduced motion and keep important changes readable without animation.
````

## Leave confirmation — Edge cases

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Leave confirmation. Confirm loss of the selected place.

**What's visible:**
If service starts during confirmation, disable Leave and reveal Serving. If already finalized, show the actual result.

**What the user can do:**
- Primary: Return to the Serving Ticket.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Edge cases · Service just started.

**Critical affordances:**
Remove the cancellation action as soon as service starts. Show the authoritative result and never start a cooldown without confirmed cancellation. Respect reduced motion and keep important changes readable without animation.
````
