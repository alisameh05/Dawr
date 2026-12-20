# R-16 · Adaptive wait (P0) — Screen prompts

Copy one complete block for the state you want. Each block stands alone.

## Join preview — Empty

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Join preview. Estimate the wait before commitment.

**What's visible:**
With no service history use the configured default. Distinguish zero waiting from unavailable data.

**What the user can do:**
- Primary: Review the initial estimate.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Empty · No service samples.

**Critical affordances:**
Show only aggregate information. Distinguish a projection before joining from the Customer’s actual position after confirmation. Never infer a zero wait from missing information. Respect reduced motion and keep important changes readable without animation.
````

## Join preview — Loading

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Join preview. Estimate the wait before commitment.

**What's visible:**
Wait for a current projection before showing minutes.

**What the user can do:**
- Primary: Wait for a verified estimate.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Loading · Calculating the preview.

**Critical affordances:**
Show only aggregate information. Distinguish a projection before joining from the Customer’s actual position after confirmation. Never infer a zero wait from missing information. Keep pending actions visibly unavailable until the result is known. Respect reduced motion and keep important changes readable without animation.
````

## Join preview — Populated

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Join preview. Estimate the wait before commitment.

**What's visible:**
Show the projected wait alongside current waiting count.

**What the user can do:**
- Primary: Review the wait before deciding to join.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Populated · Estimated wait available.

**Critical affordances:**
Show only aggregate information. Distinguish a projection before joining from the Customer’s actual position after confirmation. Never infer a zero wait from missing information. Respect reduced motion and keep important changes readable without animation.
````

## Join preview — Error

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Join preview. Estimate the wait before commitment.

**What's visible:**
Retry failed lookup without inventing a zero-minute wait.

**What the user can do:**
- Primary: Retry preview lookup.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Error · Estimate unavailable.

**Critical affordances:**
Show only aggregate information. Distinguish a projection before joining from the Customer’s actual position after confirmation. Never infer a zero wait from missing information. Never repeat a change automatically on reconnect. Respect reduced motion and keep important changes readable without animation.
````

## Join preview — Permission-denied

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Join preview. Estimate the wait before commitment.

**What's visible:**
Use only the authorized Customer preview. Never reveal the waiting list.

**What the user can do:**
- Primary: Return to Customer sign-in.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Permission-denied · Unauthorized preview.

**Critical affordances:**
Hide protected records and actions immediately. Explain which access is missing without exposing private details. Show only the permitted recovery path. Respect reduced motion and keep important changes readable without animation.
````

## Join preview — Edge cases

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Join preview. Estimate the wait before commitment.

**What's visible:**
A paused Queue replaces the estimate with a hold notice.

**What the user can do:**
- Primary: Read the hold message and return later.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Edge cases · Queue paused.

**Critical affordances:**
Show the venue and the pause reason. Withhold both minutes and the Join action until intake resumes. Respect reduced motion and keep important changes readable without animation.
````

## Live Ticket — Empty

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Live Ticket. Explain the changing wait for a specific place.

**What's visible:**
With fewer than three valid samples use the configured duration, initially five minutes.

**What the user can do:**
- Primary: Check the initial estimate.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Empty · Limited service history.

**Critical affordances:**
Keep the Ticket number still as the confirmed count changes. Explain that the person at the desk counts. Use “Next up” at zero ahead, suspend estimates when paused and keep grace distinct from wait time. Respect reduced motion and keep important changes readable without animation.
````

## Live Ticket — Loading

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Live Ticket. Explain the changing wait for a specific place.

**What's visible:**
Resolve position and Queue status together.

**What the user can do:**
- Primary: Wait for current Queue information.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Loading · Resolving position.

**Critical affordances:**
Do not invent a Ticket number, position, countdown or outcome. A stale value must be explicitly labeled and unavailable actions must stay disabled. Keep pending actions visibly unavailable until the result is known. Respect reduced motion and keep important changes readable without animation.
````

## Live Ticket — Populated

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Live Ticket. Explain the changing wait for a specific place.

**What's visible:**
For A-014 show position 4, 3 ahead and about 9 minutes using a three-minute average. Count two waiting plus one at the desk. Round estimates up to whole minutes, at least one when people are ahead.

**What the user can do:**
- Primary: Read the updated people-ahead count and wait.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Populated · Moving forward.

**Critical affordances:**
Keep the Ticket number still as the confirmed count changes. Explain that the person at the desk counts. Use “Next up” at zero ahead, suspend estimates when paused and keep grace distinct from wait time. Respect reduced motion and keep important changes readable without animation.
````

## Live Ticket — Error

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Live Ticket. Explain the changing wait for a specific place.

**What's visible:**
Label stale estimates on connection loss. Do not keep counting down an unverified estimate.

**What the user can do:**
- Primary: Reconnect before relying on it.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Error · Estimate out of date.

**Critical affordances:**
Label the last confirmed wait with its sync time. Never imply the line is still moving while disconnected. Respect reduced motion and keep important changes readable without animation.
````

## Live Ticket — Permission-denied

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Live Ticket. Explain the changing wait for a specific place.

**What's visible:**
Only the Ticket owner sees this position.

**What the user can do:**
- Primary: Return to the owning account.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Permission-denied · Ticket access denied.

**Critical affordances:**
Do not invent a Ticket number, position, countdown or outcome. A stale value must be explicitly labeled and unavailable actions must stay disabled. Respect reduced motion and keep important changes readable without animation.
````

## Live Ticket — Edge cases

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Live Ticket. Explain the changing wait for a specific place.

**What's visible:**
Keep the estimate prominent. Reveal only a short explanation about recent visits on request. Base the result on up to 20 valid completions across sessions. Exclude automatic closures, samples under 15 seconds or over 120 minutes, and durations over three times the established rolling mean.

**What the user can do:**
- Primary: Review how the estimate is derived.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Edge cases · Unusual service duration.

**Critical affordances:**
Keep the Ticket number still as the confirmed count changes. Explain that the person at the desk counts. Use “Next up” at zero ahead, suspend estimates when paused and keep grace distinct from wait time. Respect reduced motion and keep important changes readable without animation.
````
