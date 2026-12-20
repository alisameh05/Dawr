# R-21 · Private reviews (P1) — Screen prompts

Copy one complete block for the state you want. Each block stands alone.

## Review form — Empty

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Review form. Rate an eligible completed visit from completion or History.

**What's visible:**
Require one to five stars. Leave the comment optional.

**What the user can do:**
- Primary: Choose one to five stars or leave without submitting.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Empty · No rating selected.

**Critical affordances:**
Let the Customer revise stars before sending, with brief feedback on selection. Count the optional comment against 300 characters. Explain the 24-hour limit, finality and visibility to the venue’s Admin only. Respect reduced motion and keep important changes readable without animation.
````

## Review form — Loading

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Review form. Rate an eligible completed visit from completion or History.

**What's visible:**
Verify eligibility and prevent repeat submission while saving.

**What the user can do:**
- Primary: Wait for confirmation without resending.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Loading · Checking submission.

**Critical affordances:**
Let the Customer revise stars before sending, with brief feedback on selection. Count the optional comment against 300 characters. Explain the 24-hour limit, finality and visibility to the venue’s Admin only. Keep pending actions visibly unavailable until the result is known. Respect reduced motion and keep important changes readable without animation.
````

## Review form — Populated

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Review form. Rate an eligible completed visit from completion or History.

**What's visible:**
Identify the completed visit. Show four of five stars selected, an optional comment and its character count, and a clear final submission action. Explain that only the Organization Admin can read the review.

**What the user can do:**
- Primary: Review the rating and send once.
- Secondary: Leave without submitting.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Populated · Eligible visit.

**Critical affordances:**
Let the Customer revise stars before sending, with brief feedback on selection. Count the optional comment against 300 characters. Explain the 24-hour limit, finality and visibility to the venue’s Admin only. Respect reduced motion and keep important changes readable without animation.
````

## Review form — Error

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Review form. Rate an eligible completed visit from completion or History.

**What's visible:**
Preserve input after validation failure. For uncertain submission check existing review status first.

**What the user can do:**
- Primary: Check submission status before retrying.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Error · Review not confirmed.

**Critical affordances:**
Let the Customer revise stars before sending, with brief feedback on selection. Count the optional comment against 300 characters. Explain the 24-hour limit, finality and visibility to the venue’s Admin only. Never repeat a change automatically on reconnect. Respect reduced motion and keep important changes readable without animation.
````

## Review form — Permission-denied

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Review form. Rate an eligible completed visit from completion or History.

**What's visible:**
Only the owning Customer on ordinary Completed Tickets. Exclude Missed, Canceled and automatic closure.

**What the user can do:**
- Primary: Return to History.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Permission-denied · Visit ineligible.

**Critical affordances:**
Do not show the rating or submission action for ineligible visits. Keep other people’s visits private. Respect reduced motion and keep important changes readable without animation.
````

## Review form — Edge cases

````
**What this screen is for:**
Design Dawr (دور) for Android · Customer · Review form. Rate an eligible completed visit from completion or History.

**What's visible:**
After 24 hours show “Review window closed”. If already submitted, show the recorded status without editing.

**What the user can do:**
- Primary: Read the closed status.

**Feel:**
Use a welcoming, unhurried rhythm with generous space and one obvious next step. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Edge cases · Review window expired.

**Critical affordances:**
Display the expired or submitted outcome without any editing controls. Respect reduced motion and keep important changes readable without animation.
````

## Admin Reviews — Empty

````
**What this screen is for:**
Design Dawr (دور) for Android · Admin · Admin Reviews. Read private feedback for this Organization.

**What's visible:**
Distinguish no reviews from no matches and offer to clear filters.

**What the user can do:**
- Primary: Clear filters to see all feedback.

**Feel:**
Use a calm, orderly hierarchy with aligned values, warm charcoal lettering and generous separation between decisions. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Empty · No matching reviews.

**Critical affordances:**
Keep filters visible. Show different guidance for an empty inbox and a filter that matched nothing. Respect reduced motion and keep important changes readable without animation.
````

## Admin Reviews — Loading

````
**What this screen is for:**
Design Dawr (دور) for Android · Admin · Admin Reviews. Read private feedback for this Organization.

**What's visible:**
Load results for the chosen Queue and rating.

**What the user can do:**
- Primary: Wait for the selected results.

**Feel:**
Use a calm, orderly hierarchy with aligned values, warm charcoal lettering and generous separation between decisions. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Loading · Retrieving feedback.

**Critical affordances:**
Use gold for review details and include a readable numeric rating. Keep rating-only submissions valid. Show only feedback belonging to the current Organization. Keep pending actions visibly unavailable until the result is known. Respect reduced motion and keep important changes readable without animation.
````

## Admin Reviews — Populated

````
**What this screen is for:**
Design Dawr (دور) for Android · Admin · Admin Reviews. Read private feedback for this Organization.

**What's visible:**
Show stars, optional comment, Queue name, timestamp and Ticket number. Never show Customer email.

**What the user can do:**
- Primary: Filter by Queue and star rating.

**Feel:**
Use a calm, orderly hierarchy with aligned values, warm charcoal lettering and generous separation between decisions. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Populated · Private feedback available.

**Critical affordances:**
Use gold for review details and include a readable numeric rating. Keep rating-only submissions valid. Show only feedback belonging to the current Organization. Respect reduced motion and keep important changes readable without animation.
````

## Admin Reviews — Error

````
**What this screen is for:**
Design Dawr (دور) for Android · Admin · Admin Reviews. Read private feedback for this Organization.

**What's visible:**
Retry without losing filters.

**What the user can do:**
- Primary: Retry with the same filters.

**Feel:**
Use a calm, orderly hierarchy with aligned values, warm charcoal lettering and generous separation between decisions. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Error · Feedback unavailable.

**Critical affordances:**
Use gold for review details and include a readable numeric rating. Keep rating-only submissions valid. Show only feedback belonging to the current Organization. Never repeat a change automatically on reconnect. Respect reduced motion and keep important changes readable without animation.
````

## Admin Reviews — Permission-denied

````
**What this screen is for:**
Design Dawr (دور) for Android · Admin · Admin Reviews. Read private feedback for this Organization.

**What's visible:**
Admin only within the current Organization. Remove results after access loss.

**What the user can do:**
- Primary: Return to authorized work.

**Feel:**
Use a calm, orderly hierarchy with aligned values, warm charcoal lettering and generous separation between decisions. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Permission-denied · Organization access lost.

**Critical affordances:**
Hide protected records and actions immediately. Explain which access is missing without exposing private details. Show only the permitted recovery path. Respect reduced motion and keep important changes readable without animation.
````

## Admin Reviews — Edge cases

````
**What this screen is for:**
Design Dawr (دور) for Android · Admin · Admin Reviews. Read private feedback for this Organization.

**What's visible:**
Allow rating-only submissions and long mixed-language comments.

**What the user can do:**
- Primary: Expand the complete comment.

**Feel:**
Use a calm, orderly hierarchy with aligned values, warm charcoal lettering and generous separation between decisions. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Edge cases · Long mixed-language feedback.

**Critical affordances:**
Use gold for review details and include a readable numeric rating. Keep rating-only submissions valid. Show only feedback belonging to the current Organization. Respect reduced motion and keep important changes readable without animation.
````
