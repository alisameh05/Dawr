# R-08 · Join a Queue (P0) — Screen prompts

Copy one complete block for the state you want. Each block stands alone.

## Scan or enter code — Empty

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Scan or enter code. Identify a Queue from Customer Home.

**What's visible:**
Offer Scan QR and Enter Queue Code.

**What the user can do:**
- Primary: Choose scanning or manual entry.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Empty · No code supplied.

**Critical affordances:**
When scanning, sweep a line only while the camera is active. Keep manual entry easy to find. Accept paste into one six-character entry, normalize case and flag 0, O, 1, I and L. Never join from a scan alone. Respect reduced motion and keep important changes readable without animation.
````

## Scan or enter code — Loading

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Scan or enter code. Identify a Queue from Customer Home.

**What's visible:**
Wait for camera readiness or code lookup.

**What the user can do:**
- Primary: Wait for readiness or use manual entry.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Loading · Opening the camera.

**Critical affordances:**
When scanning, sweep a line only while the camera is active. Keep manual entry easy to find. Accept paste into one six-character entry, normalize case and flag 0, O, 1, I and L. Never join from a scan alone. Keep pending actions visibly unavailable until the result is known. Respect reduced motion and keep important changes readable without animation.
````

## Scan or enter code — Populated

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Scan or enter code. Identify a Queue from Customer Home.

**What's visible:**
Accept a valid QR or six-character case-insensitive fallback code.

**What the user can do:**
- Primary: Continue to preview.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Populated · Queue identified.

**Critical affordances:**
Keep the recognized venue clear and stop the scan sweep immediately. A second explicit decision is required to join. Respect reduced motion and keep important changes readable without animation.
````

## Scan or enter code — Error

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Scan or enter code. Identify a Queue from Customer Home.

**What's visible:**
For invalid, malformed or revoked codes, suggest checking the desk sign and trying again.

**What the user can do:**
- Primary: Check the venue sign and try again.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Error · Invalid or revoked code.

**Critical affordances:**
When scanning, sweep a line only while the camera is active. Keep manual entry easy to find. Accept paste into one six-character entry, normalize case and flag 0, O, 1, I and L. Never join from a scan alone. Respect reduced motion and keep important changes readable without animation.
````

## Scan or enter code — Permission-denied

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Scan or enter code. Identify a Queue from Customer Home.

**What's visible:**
Camera denial leaves manual entry available. Only Customers can join.

**What the user can do:**
- Primary: Enter the six-character code.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Permission-denied · Camera unavailable.

**Critical affordances:**
Keep manual entry usable without camera access. Only signed-in Customers may proceed to joining. Respect reduced motion and keep important changes readable without animation.
````

## Scan or enter code — Edge cases

````
**What this screen is for:**
Design Dawr’s bilingual installation page for an Android visitor. Identify a Queue from Customer Home.

**What's visible:**
Show a static bilingual Android installation page for a visitor who scanned outside Dawr. Keep the purpose and installation path obvious in both languages. No live data or browser joining.

**What the user can do:**
- Primary: Follow the Android installation guidance.

**Feel:**
Use a simple bilingual installation explanation with generous space and clear reading order. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Edge cases · External scan before installation.

**Critical affordances:**
Keep both language versions readable and the installation action easy to identify. No scripts, tracking, sign-in, scanner or Queue controls. Respect reduced motion and keep important changes readable without animation.
````

## Join preview — Empty

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Join preview. Confirm the intended Queue and availability.

**What's visible:**
Without a recognized Queue, return to entry.

**What the user can do:**
- Primary: Return to scan or code entry.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Empty · Queue unidentified.

**Critical affordances:**
Do not display fabricated Queue details or a Join action. Respect reduced motion and keep important changes readable without animation.
````

## Join preview — Loading

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Join preview. Confirm the intended Queue and availability.

**What's visible:**
Fetch current details. Block repeat taps during Join.

**What the user can do:**
- Primary: Wait for confirmation before acting.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Loading · Checking live availability.

**Critical affordances:**
Keep verification separate from joining. Distinguish a pause from a closed Queue, the three-Ticket limit and a timed cooldown. Resolve uncertain results against active Tickets. Reveal the pass only after confirmed issuance. Keep pending actions visibly unavailable until the result is known. Respect reduced motion and keep important changes readable without animation.
````

## Join preview — Populated

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Join preview. Confirm the intended Queue and availability.

**What's visible:**
Lead with Nile Clinic and Reception, an Open label, 3 waiting and an estimated 9 minutes. Offer Join Queue and a way to back out. An open, empty line still accepts visits.

**What the user can do:**
- Primary: Confirm Join Queue once.
- Secondary: Return to scanning or manual entry.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Populated · Open and eligible.

**Critical affordances:**
Keep verification separate from joining. Distinguish a pause from a closed Queue, the three-Ticket limit and a timed cooldown. Resolve uncertain results against active Tickets. Reveal the pass only after confirmed issuance. Respect reduced motion and keep important changes readable without animation.
````

## Join preview — Error

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Join preview. Confirm the intended Queue and availability.

**What's visible:**
Explain Paused, Draining or Closed, full capacity, three active Tickets or remaining five-minute cooldown. Recheck after a race.

**What the user can do:**
- Primary: Read the explanation and check again later.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Error · Capacity reached.

**Critical affordances:**
Keep verification separate from joining. Distinguish a pause from a closed Queue, the three-Ticket limit and a timed cooldown. Resolve uncertain results against active Tickets. Reveal the pass only after confirmed issuance. Never repeat a change automatically on reconnect. Respect reduced motion and keep important changes readable without animation.
````

## Join preview — Permission-denied

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Join preview. Confirm the intended Queue and availability.

**What's visible:**
Require the signed-in Customer. Disable joining offline.

**What the user can do:**
- Primary: Sign in as a Customer.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Permission-denied · Not signed in.

**Critical affordances:**
Offer only sign-in or a way back. Withhold private Ticket data and all changes until authorized and online. Respect reduced motion and keep important changes readable without animation.
````

## Join preview — Edge cases

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Join preview. Confirm the intended Queue and availability.

**What's visible:**
Offer Open existing Ticket for a duplicate. An empty line is still joinable when Open.

**What the user can do:**
- Primary: Open the existing Ticket.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Edge cases · Duplicate join.

**Critical affordances:**
Keep verification separate from joining. Distinguish a pause from a closed Queue, the three-Ticket limit and a timed cooldown. Resolve uncertain results against active Tickets. Reveal the pass only after confirmed issuance. Respect reduced motion and keep important changes readable without animation.
````
