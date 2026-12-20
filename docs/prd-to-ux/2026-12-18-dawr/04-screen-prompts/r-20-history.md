# R-20 · Ticket history (P1) — Screen prompts

Copy one complete block for the state you want. Each block stands alone.

## History — Empty

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · History. Browse finalized visits from the past 12 months.

**What's visible:**
Encourage scanning a venue QR when there are no visits.

**What the user can do:**
- Primary: Scan at a participating venue.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Empty · No past visits.

**Critical affordances:**
Offer a first scan without showing invented visits. Keep History and Home identifiable. Respect reduced motion and keep important changes readable without animation.
````

## History — Loading

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · History. Browse finalized visits from the past 12 months.

**What's visible:**
Load the signed-in Customer’s history before showing the empty message.

**What the user can do:**
- Primary: Wait for verified results.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Loading · Loading past visits.

**Critical affordances:**
Group the most recent 12 months by date. Keep equal Ticket numbers distinguishable by venue and date. Show actual wait only when served. Suppress reviews for automatic closure. Keep pending actions visibly unavailable until the result is known. Respect reduced motion and keep important changes readable without animation.
````

## History — Populated

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · History. Browse finalized visits from the past 12 months.

**What's visible:**
Newest first, show Organization, Queue, number, date and time, final status, actual wait when served and review status.

**What the user can do:**
- Primary: Open a visit and check review eligibility.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Populated · Finalized visits available.

**Critical affordances:**
Show only finalized visits within 12 months. Use date groups. Open private feedback only for eligible visits. On confirmed completion draw a single check beside the outcome. Respect reduced motion and keep important changes readable without animation.
````

## History — Error

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · History. Browse finalized visits from the past 12 months.

**What's visible:**
Retry in place. Distinguish unavailable history from an empty year.

**What the user can do:**
- Primary: Retry without leaving History.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Error · History lookup failed.

**Critical affordances:**
Group the most recent 12 months by date. Keep equal Ticket numbers distinguishable by venue and date. Show actual wait only when served. Suppress reviews for automatic closure. Never repeat a change automatically on reconnect. Respect reduced motion and keep important changes readable without animation.
````

## History — Permission-denied

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · History. Browse finalized visits from the past 12 months.

**What's visible:**
Only the owner can read personal history.

**What the user can do:**
- Primary: Sign in to access personal visits.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Permission-denied · Wrong account.

**Critical affordances:**
Hide protected records and actions immediately. Explain which access is missing without exposing private details. Show only the permitted recovery path. Respect reduced motion and keep important changes readable without animation.
````

## History — Edge cases

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · History. Browse finalized visits from the past 12 months.

**What's visible:**
Include Missed and Canceled. Auto-closed appears as Completed without a review action. Recalled Tickets return to active tracking.

**What the user can do:**
- Primary: Open the restored active Ticket.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Edge cases · Previously missed visitor recalled.

**Critical affordances:**
Group the most recent 12 months by date. Keep equal Ticket numbers distinguishable by venue and date. Show actual wait only when served. Suppress reviews for automatic closure. Respect reduced motion and keep important changes readable without animation.
````
