# R-17 · Turn alerts (P0) — Screen prompts

Copy one complete block for the state you want. Each block stands alone.

## Notification permission — Empty

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Notification permission. Explain the benefit before asking for device permission.

**What's visible:**
First use explains approaching and called alerts.

**What the user can do:**
- Primary: Choose whether to receive alerts.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Empty · Permission undecided.

**Critical affordances:**
Explain approaching and called alerts before requesting access. Keep refusal nonblocking. Do not show a second prompt while Android is waiting for a choice. Respect reduced motion and keep important changes readable without animation.
````

## Notification permission — Loading

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Notification permission. Explain the benefit before asking for device permission.

**What's visible:**
Wait for the system choice without repeating the request.

**What the user can do:**
- Primary: Respond to the current system request.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Loading · Waiting for Android.

**Critical affordances:**
Explain approaching and called alerts before requesting access. Keep refusal nonblocking. Do not show a second prompt while Android is waiting for a choice. Keep pending actions visibly unavailable until the result is known. Respect reduced motion and keep important changes readable without animation.
````

## Notification permission — Populated

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Notification permission. Explain the benefit before asking for device permission.

**What's visible:**
With permission, enable localized background alerts.

**What the user can do:**
- Primary: Continue to Customer Home.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Populated · Alerts enabled.

**Critical affordances:**
Explain approaching and called alerts before requesting access. Keep refusal nonblocking. Do not show a second prompt while Android is waiting for a choice. Respect reduced motion and keep important changes readable without animation.
````

## Notification permission — Error

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Notification permission. Explain the benefit before asking for device permission.

**What's visible:**
If registration fails, preserve in-app alerts without claiming push delivery.

**What the user can do:**
- Primary: Continue with foreground alerts.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Error · Push registration unsuccessful.

**Critical affordances:**
Explain approaching and called alerts before requesting access. Keep refusal nonblocking. Do not show a second prompt while Android is waiting for a choice. Respect reduced motion and keep important changes readable without animation.
````

## Notification permission — Permission-denied

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Notification permission. Explain the benefit before asking for device permission.

**What's visible:**
Denial allows onboarding to continue with a foreground-only warning.

**What the user can do:**
- Primary: Continue without push or open device settings.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Permission-denied · Permission declined.

**Critical affordances:**
Keep device settings optional, explain foreground-only alerts and allow the Customer to continue. Respect reduced motion and keep important changes readable without animation.
````

## Notification permission — Edge cases

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Notification permission. Explain the benefit before asking for device permission.

**What's visible:**
Recheck permission on return from device settings.

**What the user can do:**
- Primary: Check the refreshed permission state.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Edge cases · Returning from device settings.

**Critical affordances:**
Explain approaching and called alerts before requesting access. Keep refusal nonblocking. Do not show a second prompt while Android is waiting for a choice. Respect reduced motion and keep important changes readable without animation.
````

## Live Ticket — Empty

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Live Ticket. Connect alerts to the correct current turn.

**What's visible:**
No event leaves the normal Ticket visible.

**What the user can do:**
- Primary: Check the normal Live Ticket.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Empty · No current alerts.

**Critical affordances:**
Keep the dark paper pass and its venue visible. Show no bell motion or extra message until a relevant event occurs. Respect reduced motion and keep important changes readable without animation.
````

## Live Ticket — Loading

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Live Ticket. Connect alerts to the correct current turn.

**What's visible:**
Refresh the relevant Ticket when opening an alert.

**What the user can do:**
- Primary: Wait for the latest Ticket status.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Loading · Opening a notification.

**Critical affordances:**
Do not invent a Ticket number, position, countdown or outcome. A stale value must be explicitly labeled and unavailable actions must stay disabled. Keep pending actions visibly unavailable until the result is known. Respect reduced motion and keep important changes readable without animation.
````

## Live Ticket — Populated

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Live Ticket. Connect alerts to the correct current turn.

**What's visible:**
Show “2 ahead · Get ready” for Student Affairs A-014 once at the configured threshold. When called, replace it with the Queue, number, desk instruction and grace duration. Allow sound and vibration according to device preferences.

**What the user can do:**
- Primary: Read the alert and prepare to move.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Populated · Approaching the desk.

**Critical affordances:**
Keep alerts tied to venue and number. Ring once on each new call or recall with immediate desk instructions and a fresh grace ring. Use the selected language. Keep simultaneous calls distinguishable. Respect reduced motion and keep important changes readable without animation.
````

## Live Ticket — Error

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Live Ticket. Connect alerts to the correct current turn.

**What's visible:**
For delayed alerts show the latest confirmed status and remaining grace.

**What the user can do:**
- Primary: Check current status before acting.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Error · Outdated notification.

**Critical affordances:**
Keep alerts tied to venue and number. Ring once on each new call or recall with immediate desk instructions and a fresh grace ring. Use the selected language. Keep simultaneous calls distinguishable. Never repeat a change automatically on reconnect. Respect reduced motion and keep important changes readable without animation.
````

## Live Ticket — Permission-denied

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Live Ticket. Connect alerts to the correct current turn.

**What's visible:**
Denied push still permits foreground alerts. Reject access to another account’s Ticket.

**What the user can do:**
- Primary: Read the foreground alert.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Permission-denied · Push permission denied.

**Critical affordances:**
Keep in-app alerts active for the signed-in owner. A mismatched account gets no Ticket details. Respect reduced motion and keep important changes readable without animation.
````

## Live Ticket — Edge cases

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Live Ticket. Connect alerts to the correct current turn.

**What's visible:**
Distinguish Missed, Queue paused and closure with cancellation. Never notify a walk-in by push.

**What the user can do:**
- Primary: Review the cancellation and return Home.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Edge cases · Queue closed and Ticket canceled.

**Critical affordances:**
Lead with the cancellation reason and affected venue. Do not show a grace ring or ring the call bell. Respect reduced motion and keep important changes readable without animation.
````
