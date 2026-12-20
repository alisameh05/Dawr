# R-03 · Organization setup (P0) — Screen prompts

Copy one complete block for the state you want. Each block stands alone.

## Provider Home — Empty

````
**What this screen is for:**
Design Dawr (دور) for Android · Service Provider · Provider Home. Route providers by membership.

**What's visible:**
Offer Create Organization or Join with Invite.

**What the user can do:**
- Primary: Create a venue or redeem an invite.

**Feel:**
Use a friendly, direct voice, open spacing and soft corners. Keep guidance short. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Empty · No membership.

**Critical affordances:**
Separate creation and invitation paths. For an Admin show overview, Team, Analytics and Reviews. For Staff show assigned Queues only. Respect reduced motion and keep important changes readable without animation.
````

## Provider Home — Loading

````
**What this screen is for:**
Design Dawr (دور) for Android · Service Provider · Provider Home. Route providers by membership.

**What's visible:**
Resolve current membership before showing setup.

**What the user can do:**
- Primary: Wait for the correct role destination.

**Feel:**
Use a friendly, direct voice, open spacing and soft corners. Keep guidance short. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Loading · Checking membership.

**Critical affordances:**
Separate creation and invitation paths. For an Admin show overview, Team, Analytics and Reviews. For Staff show assigned Queues only. Keep pending actions visibly unavailable until the result is known. Respect reduced motion and keep important changes readable without animation.
````

## Provider Home — Populated

````
**What this screen is for:**
Design Dawr (دور) for Android · Service Provider · Provider Home. Route providers by membership.

**What's visible:**
Show the Admin overview or assigned Staff Queues.

**What the user can do:**
- Primary: Open the role-authorized workspace.

**Feel:**
Use a friendly, direct voice, open spacing and soft corners. Keep guidance short. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Populated · Active membership.

**Critical affordances:**
Separate creation and invitation paths. For an Admin show overview, Team, Analytics and Reviews. For Staff show assigned Queues only. Respect reduced motion and keep important changes readable without animation.
````

## Provider Home — Error

````
**What this screen is for:**
Design Dawr (دور) for Android · Service Provider · Provider Home. Route providers by membership.

**What's visible:**
Retry lookup without assuming the user has no Organization.

**What the user can do:**
- Primary: Retry the membership check.

**Feel:**
Use a friendly, direct voice, open spacing and soft corners. Keep guidance short. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Error · Lookup failed.

**Critical affordances:**
Separate creation and invitation paths. For an Admin show overview, Team, Analytics and Reviews. For Staff show assigned Queues only. Never repeat a change automatically on reconnect. Respect reduced motion and keep important changes readable without animation.
````

## Provider Home — Permission-denied

````
**What this screen is for:**
Design Dawr (دور) for Android · Service Provider · Provider Home. Route providers by membership.

**What's visible:**
Redirect Customers to their Home.

**What the user can do:**
- Primary: Return to Customer Home.

**Feel:**
Use a friendly, direct voice, open spacing and soft corners. Keep guidance short. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Permission-denied · Customer account.

**Critical affordances:**
Remove provider destinations. Explain the role boundary and offer Customer Home. Respect reduced motion and keep important changes readable without animation.
````

## Provider Home — Edge cases

````
**What this screen is for:**
Design Dawr (دور) for Android · Service Provider · Provider Home. Route providers by membership.

**What's visible:**
If membership is removed, clear venue data and return to setup.

**What the user can do:**
- Primary: Start fresh from provider setup.

**Feel:**
Use a friendly, direct voice, open spacing and soft corners. Keep guidance short. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Edge cases · Membership removed.

**Critical affordances:**
Remove all previous venue details immediately. Offer creation or invitation redemption. Respect reduced motion and keep important changes readable without animation.
````

## Organization profile — Empty

````
**What this screen is for:**
Design Dawr (دور) for Android · Service Provider · Organization profile. Collect or update venue identity.

**What's visible:**
Request at least one Arabic or English name and a category.

**What the user can do:**
- Primary: Enter a venue name and category.

**Feel:**
Use a friendly, direct voice, open spacing and soft corners. Keep guidance short. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Empty · No profile.

**Critical affordances:**
Pair Arabic and English name entries with independent character counts. Show the selected category and summarize edits before saving. Guide the creator through Queue, poster and Staff setup. Respect reduced motion and keep important changes readable without animation.
````

## Organization profile — Loading

````
**What this screen is for:**
Design Dawr (دور) for Android · Service Provider · Organization profile. Collect or update venue identity.

**What's visible:**
Load existing details or indicate saving.

**What the user can do:**
- Primary: Wait for confirmation.

**Feel:**
Use a friendly, direct voice, open spacing and soft corners. Keep guidance short. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Loading · Saving venue details.

**Critical affordances:**
Pair Arabic and English name entries with independent character counts. Show the selected category and summarize edits before saving. Guide the creator through Queue, poster and Staff setup. Keep pending actions visibly unavailable until the result is known. Respect reduced motion and keep important changes readable without animation.
````

## Organization profile — Populated

````
**What this screen is for:**
Design Dawr (دور) for Android · Service Provider · Organization profile. Collect or update venue identity.

**What's visible:**
Accept 2–80 characters per filled name and University Office, Clinic, Barbershop, Customer Service Center or Other.

**What the user can do:**
- Primary: Save the Organization and continue to Queue setup.

**Feel:**
Use a friendly, direct voice, open spacing and soft corners. Keep guidance short. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Populated · Valid profile.

**Critical affordances:**
Pair Arabic and English name entries with independent character counts. Show the selected category and summarize edits before saving. Guide the creator through Queue, poster and Staff setup. Respect reduced motion and keep important changes readable without animation.
````

## Organization profile — Error

````
**What this screen is for:**
Design Dawr (دور) for Android · Service Provider · Organization profile. Collect or update venue identity.

**What's visible:**
Identify missing category or invalid names. Preserve valid entries.

**What the user can do:**
- Primary: Correct the highlighted value.

**Feel:**
Use a friendly, direct voice, open spacing and soft corners. Keep guidance short. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Error · Incomplete details.

**Critical affordances:**
Show a count for each supplied name, require 2–80 characters and a venue category, and retain valid edits. Respect reduced motion and keep important changes readable without animation.
````

## Organization profile — Permission-denied

````
**What this screen is for:**
Design Dawr (دور) for Android · Service Provider · Organization profile. Collect or update venue identity.

**What's visible:**
Only unaffiliated providers create. Only the Admin edits.

**What the user can do:**
- Primary: Return to the permitted workspace.

**Feel:**
Use a friendly, direct voice, open spacing and soft corners. Keep guidance short. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Permission-denied · Provider lacks profile rights.

**Critical affordances:**
Hide protected records and actions immediately. Explain which access is missing without exposing private details. Show only the permitted recovery path. Respect reduced motion and keep important changes readable without animation.
````

## Organization profile — Edge cases

````
**What this screen is for:**
Design Dawr (دور) for Android · Service Provider · Organization profile. Collect or update venue identity.

**What's visible:**
If the submission result is uncertain, recheck membership before creating again.

**What the user can do:**
- Primary: Check whether the Organization already exists.

**Feel:**
Use a friendly, direct voice, open spacing and soft corners. Keep guidance short. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Edge cases · Creation response lost.

**Critical affordances:**
Pair Arabic and English name entries with independent character counts. Show the selected category and summarize edits before saving. Guide the creator through Queue, poster and Staff setup. Respect reduced motion and keep important changes readable without animation.
````
