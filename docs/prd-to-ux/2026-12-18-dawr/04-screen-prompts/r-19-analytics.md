# R-19 · Analytics and counts (P1) — Screen prompts

Copy one complete block for the state you want. Each block stands alone.

## Analytics — Empty

````
**What this screen is for:**
Design Dawr (دور) for Android · Admin · Analytics. Compare operational outcomes for one Queue or the Organization.

**What's visible:**
For zero Tickets show “No completed activity in this period yet.” Omit empty axes.

**What the user can do:**
- Primary: Change the period or Queue.

**Feel:**
Use a calm, orderly hierarchy with aligned values, warm charcoal lettering and generous separation between decisions. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Empty · No activity in the chosen period.

**Critical affordances:**
Keep the date and Queue choices visible. Distinguish an empty period from a read failure and omit comparative results. Respect reduced motion and keep important changes readable without animation.
````

## Analytics — Loading

````
**What this screen is for:**
Design Dawr (دور) for Android · Admin · Analytics. Compare operational outcomes for one Queue or the Organization.

**What's visible:**
Indicate the pending date and Queue selection. Avoid attributing old figures to new filters.

**What the user can do:**
- Primary: Review the requested scope while waiting.

**Feel:**
Use a calm, orderly hierarchy with aligned values, warm charcoal lettering and generous separation between decisions. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Loading · Refreshing the report.

**Critical affordances:**
Keep date and Queue choices visible together. Let the Admin inspect each Cairo hour by touch or text. Compare served count, average wait and completion rate. Explain unavailable values and preserve archived history. Keep pending actions visibly unavailable until the result is known. Respect reduced motion and keep important changes readable without animation.
````

## Analytics — Populated

````
**What this screen is for:**
Design Dawr (دور) for Android · Admin · Analytics. Compare operational outcomes for one Queue or the Organization.

**What's visible:**
Show Today, Last 7 Days and Last 30 Days with All Queues or one Queue. Lead with 126 served, average wait of 8 minutes and average valid service of 4 minutes. Include completion rate, missed count and share, peak hours in Cairo and per-Queue comparisons.

**What the user can do:**
- Primary: Compare Queues and inspect the busiest hour.

**Feel:**
Use a calm, orderly hierarchy with aligned values, warm charcoal lettering and generous separation between decisions. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Populated · Operational results ready.

**Critical affordances:**
Keep filters visible. Show served totals including auto-closures, average wait, valid average service and the completion rate excluding auto-closures. Offer an accessible text equivalent for every Cairo hour. Compare served count, wait and completion by Queue. Respect reduced motion and keep important changes readable without animation.
````

## Analytics — Error

````
**What this screen is for:**
Design Dawr (دور) for Android · Admin · Analytics. Compare operational outcomes for one Queue or the Organization.

**What's visible:**
Retry with filters preserved. Never present a failed read as zero activity.

**What the user can do:**
- Primary: Retry with the same filters.

**Feel:**
Use a calm, orderly hierarchy with aligned values, warm charcoal lettering and generous separation between decisions. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Error · Report unavailable.

**Critical affordances:**
Keep date and Queue choices visible together. Let the Admin inspect each Cairo hour by touch or text. Compare served count, average wait and completion rate. Explain unavailable values and preserve archived history. Never repeat a change automatically on reconnect. Respect reduced motion and keep important changes readable without animation.
````

## Analytics — Permission-denied

````
**What this screen is for:**
Design Dawr (دور) for Android · Admin · Analytics. Compare operational outcomes for one Queue or the Organization.

**What's visible:**
Only Organization Admins see full analytics.

**What the user can do:**
- Primary: Return to permitted work.

**Feel:**
Use a calm, orderly hierarchy with aligned values, warm charcoal lettering and generous separation between decisions. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Permission-denied · Admin access required.

**Critical affordances:**
Hide protected records and actions immediately. Explain which access is missing without exposing private details. Show only the permitted recovery path. Respect reduced motion and keep important changes readable without animation.
````

## Analytics — Edge cases

````
**What this screen is for:**
Design Dawr (دور) for Android · Admin · Analytics. Compare operational outcomes for one Queue or the Organization.

**What's visible:**
Count automatically closed visits as served. Exclude them from average service duration and completion rate. Show “Unavailable” when a rate has no qualifying visits. Retain archived Queue history.

**What the user can do:**
- Primary: Inspect count and rate definitions.

**Feel:**
Use a calm, orderly hierarchy with aligned values, warm charcoal lettering and generous separation between decisions. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Edge cases · Historical data with auto-closures.

**Critical affordances:**
Keep date and Queue choices visible together. Let the Admin inspect each Cairo hour by touch or text. Compare served count, average wait and completion rate. Explain unavailable values and preserve archived history. Respect reduced motion and keep important changes readable without animation.
````

## Live Queue — Empty

````
**What this screen is for:**
Design Dawr (دور) for Android · Staff · Live Queue. Summarize the assigned Queue for today.

**What's visible:**
Show confirmed zero counts on a quiet day.

**What the user can do:**
- Primary: Check the assigned Queue.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Empty · No activity today.

**Critical affordances:**
Keep Waiting, Served, Missed and Canceled beside live operations. A recall reduces Missed. Keep historical comparisons exclusive to Admins. Respect reduced motion and keep important changes readable without animation.
````

## Live Queue — Loading

````
**What this screen is for:**
Design Dawr (دور) for Android · Staff · Live Queue. Summarize the assigned Queue for today.

**What's visible:**
Wait for today’s data before showing totals.

**What the user can do:**
- Primary: Wait for verified totals.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Loading · Retrieving today’s counts.

**Critical affordances:**
Keep Waiting, Served, Missed and Canceled beside live operations. A recall reduces Missed. Keep historical comparisons exclusive to Admins. Keep pending actions visibly unavailable until the result is known. Respect reduced motion and keep important changes readable without animation.
````

## Live Queue — Populated

````
**What this screen is for:**
Design Dawr (دور) for Android · Staff · Live Queue. Summarize the assigned Queue for today.

**What's visible:**
For the assigned desk show today’s four counts together. Use Waiting 12, Served 38, Missed 3 and Canceled 2. Keep the current visitor and service action visible.

**What the user can do:**
- Primary: Inspect today’s assigned desk activity.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Populated · Daily counts available.

**Critical affordances:**
Keep Waiting, Served, Missed and Canceled beside live operations. A recall reduces Missed. Keep historical comparisons exclusive to Admins. Respect reduced motion and keep important changes readable without animation.
````

## Live Queue — Error

````
**What this screen is for:**
Design Dawr (دور) for Android · Staff · Live Queue. Summarize the assigned Queue for today.

**What's visible:**
Mark stale counts on failure and refresh with the session.

**What the user can do:**
- Primary: Refresh the current session.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Error · Counts may be stale.

**Critical affordances:**
Keep Waiting, Served, Missed and Canceled beside live operations. A recall reduces Missed. Keep historical comparisons exclusive to Admins. Never repeat a change automatically on reconnect. Respect reduced motion and keep important changes readable without animation.
````

## Live Queue — Permission-denied

````
**What this screen is for:**
Design Dawr (دور) for Android · Staff · Live Queue. Summarize the assigned Queue for today.

**What's visible:**
Staff see assigned Queues only, without historical charts or cross-Queue comparisons.

**What the user can do:**
- Primary: Return to the authorized daily view.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Permission-denied · Historical report restricted.

**Critical affordances:**
Keep authorized daily counts. Remove historical trends and comparisons. Hide all desk data if assignment has ended. Respect reduced motion and keep important changes readable without animation.
````

## Live Queue — Edge cases

````
**What this screen is for:**
Design Dawr (دور) for Android · Staff · Live Queue. Summarize the assigned Queue for today.

**What's visible:**
Refresh at the Cairo date change. Recall reduces Missed.

**What the user can do:**
- Primary: Review today’s refreshed totals.

**Feel:**
Keep the desk compact and calm, with aligned numbers, steady actions and clear separation between visitors. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Edge cases · New Cairo day.

**Critical affordances:**
Keep Waiting, Served, Missed and Canceled beside live operations. A recall reduces Missed. Keep historical comparisons exclusive to Admins. Respect reduced motion and keep important changes readable without animation.
````
