# R-04 · Team and invitations (P0) — Screen prompts

Copy one complete block for the state you want. Each block stands alone.

## Team — Empty

````
**What this screen is for:**
Design Dawr (دور) for Android · Admin · Team. Manage members, assignments and pending invites.

**What's visible:**
Explain how to invite the first member.

**What the user can do:**
- Primary: Invite the first member.

**Feel:**
Use a calm, orderly hierarchy with aligned values, warm charcoal lettering and generous separation between decisions. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Empty · No Staff yet.

**Critical affordances:**
Make inviting a first member easy to find without displaying fictional names or invitations. Respect reduced motion and keep important changes readable without animation.
````

## Team — Loading

````
**What this screen is for:**
Design Dawr (دور) for Android · Admin · Team. Manage members, assignments and pending invites.

**What's visible:**
Load current Staff, invites and available Queues.

**What the user can do:**
- Primary: Wait for current assignments.

**Feel:**
Use a calm, orderly hierarchy with aligned values, warm charcoal lettering and generous separation between decisions. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Loading · Loading the roster.

**Critical affordances:**
Separate people from pending invites and show expiry. Require at least one assignment. Confirm removal by name and explain immediate access loss. Let an Admin revoke an unused invitation. Keep pending actions visibly unavailable until the result is known. Respect reduced motion and keep important changes readable without animation.
````

## Team — Populated

````
**What this screen is for:**
Design Dawr (دور) for Android · Admin · Team. Manage members, assignments and pending invites.

**What's visible:**
Group active Staff by name and assigned Queues. Show pending invitations separately with expiry, revocation and available slots. Allow reassignment and removal.

**What the user can do:**
- Primary: Choose a member to reassign or remove.
- Secondary: Invite a member or review pending invitations.

**Feel:**
Use a calm, orderly hierarchy with aligned values, warm charcoal lettering and generous separation between decisions. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Populated · Roster available.

**Critical affordances:**
Separate people from pending invites and show expiry. Require at least one assignment. Confirm removal by name and explain immediate access loss. Let an Admin revoke an unused invitation. Show the member’s current assignments and count pending invites toward ten Staff slots. Respect reduced motion and keep important changes readable without animation.
````

## Team — Error

````
**What this screen is for:**
Design Dawr (دور) for Android · Admin · Team. Manage members, assignments and pending invites.

**What's visible:**
Refresh on concurrent redemption or membership changes.

**What the user can do:**
- Primary: Refresh membership and pending codes.

**Feel:**
Use a calm, orderly hierarchy with aligned values, warm charcoal lettering and generous separation between decisions. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Error · Invite status changed.

**Critical affordances:**
Separate people from pending invites and show expiry. Require at least one assignment. Confirm removal by name and explain immediate access loss. Let an Admin revoke an unused invitation. Never repeat a change automatically on reconnect. Respect reduced motion and keep important changes readable without animation.
````

## Team — Permission-denied

````
**What this screen is for:**
Design Dawr (دور) for Android · Admin · Team. Manage members, assignments and pending invites.

**What's visible:**
Admin only. Remove restricted views immediately on lost access.

**What the user can do:**
- Primary: Return to permitted work.

**Feel:**
Use a calm, orderly hierarchy with aligned values, warm charcoal lettering and generous separation between decisions. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Permission-denied · Admin rights lost.

**Critical affordances:**
Hide protected records and actions immediately. Explain which access is missing without exposing private details. Show only the permitted recovery path. Respect reduced motion and keep important changes readable without animation.
````

## Team — Edge cases

````
**What this screen is for:**
Design Dawr (دور) for Android · Admin · Team. Manage members, assignments and pending invites.

**What's visible:**
Ten Staff slots exclude the Admin and include pending valid invitations. Explain the cap.

**What the user can do:**
- Primary: Review pending invitations before inviting again.

**Feel:**
Use a calm, orderly hierarchy with aligned values, warm charcoal lettering and generous separation between decisions. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Edge cases · All ten slots reserved.

**Critical affordances:**
Separate people from pending invites and show expiry. Require at least one assignment. Confirm removal by name and explain immediate access loss. Let an Admin revoke an unused invitation. Respect reduced motion and keep important changes readable without animation.
````

## Invite Staff — Empty

````
**What this screen is for:**
Design Dawr (دور) for Android · Admin · Invite Staff. Issue a single-use invitation.

**What's visible:**
Request one or more unarchived Queues and optional email. Offer Queue creation when none exist.

**What the user can do:**
- Primary: Select eligible Queues or create one.

**Feel:**
Use a calm, orderly hierarchy with aligned values, warm charcoal lettering and generous separation between decisions. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Empty · No assignment selected.

**Critical affordances:**
Require at least one unarchived Queue. Leave email optional and offer a code-only invitation. Respect reduced motion and keep important changes readable without animation.
````

## Invite Staff — Loading

````
**What this screen is for:**
Design Dawr (دور) for Android · Admin · Invite Staff. Issue a single-use invitation.

**What's visible:**
Prevent repeat generation during delivery.

**What the user can do:**
- Primary: Wait for the existing request.

**Feel:**
Use a calm, orderly hierarchy with aligned values, warm charcoal lettering and generous separation between decisions. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Loading · Creating a single invitation.

**Critical affordances:**
Distinguish code-only and optional email delivery. Keep email validation separate from delivery status. State that each invitation works once and expires after seven days. Keep pending actions visibly unavailable until the result is known. Respect reduced motion and keep important changes readable without animation.
````

## Invite Staff — Populated

````
**What this screen is for:**
Design Dawr (دور) for Android · Admin · Invite Staff. Issue a single-use invitation.

**What's visible:**
Show the eight-character code and seven-day expiry.

**What the user can do:**
- Primary: Share the invitation code.

**Feel:**
Use a calm, orderly hierarchy with aligned values, warm charcoal lettering and generous separation between decisions. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Populated · Code issued.

**Critical affordances:**
Distinguish code-only and optional email delivery. Keep email validation separate from delivery status. State that each invitation works once and expires after seven days. Respect reduced motion and keep important changes readable without animation.
````

## Invite Staff — Error

````
**What this screen is for:**
Design Dawr (دور) for Android · Admin · Invite Staff. Issue a single-use invitation.

**What's visible:**
Show that the invitation exists even though email delivery failed. Keep its original eight-character code and remaining validity visible. Highlight invalid email separately before sending.

**What the user can do:**
- Primary: Share the same code manually.

**Feel:**
Use a calm, orderly hierarchy with aligned values, warm charcoal lettering and generous separation between decisions. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Error · Email delivery failed.

**Critical affordances:**
Distinguish code-only and optional email delivery. Keep email validation separate from delivery status. State that each invitation works once and expires after seven days. Never repeat a change automatically on reconnect. Respect reduced motion and keep important changes readable without animation.
````

## Invite Staff — Permission-denied

````
**What this screen is for:**
Design Dawr (دور) for Android · Admin · Invite Staff. Issue a single-use invitation.

**What's visible:**
Admin only. Recheck membership before exposing a code.

**What the user can do:**
- Primary: Return without displaying any code.

**Feel:**
Use a calm, orderly hierarchy with aligned values, warm charcoal lettering and generous separation between decisions. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Permission-denied · Admin access removed.

**Critical affordances:**
Immediately conceal any previously displayed code or invitation details. Respect reduced motion and keep important changes readable without animation.
````

## Invite Staff — Edge cases

````
**What this screen is for:**
Design Dawr (دور) for Android · Admin · Invite Staff. Issue a single-use invitation.

**What's visible:**
If the last slot fills, return to Team. Never generate a replacement just because email failed.

**What the user can do:**
- Primary: Return to Team and check capacity.

**Feel:**
Use a calm, orderly hierarchy with aligned values, warm charcoal lettering and generous separation between decisions. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Edge cases · Last slot taken.

**Critical affordances:**
Distinguish code-only and optional email delivery. Keep email validation separate from delivery status. State that each invitation works once and expires after seven days. Respect reduced motion and keep important changes readable without animation.
````

## Join Organization — Empty

````
**What this screen is for:**
Design Dawr (دور) for Android · Service Provider · Join Organization. Redeem a Staff invitation.

**What's visible:**
Ask for the eight-character invite code.

**What the user can do:**
- Primary: Enter the Staff code.

**Feel:**
Use a friendly, direct voice, open spacing and soft corners. Keep guidance short. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Empty · Awaiting invitation.

**Critical affordances:**
Accept eight characters, ignoring surrounding spaces and letter case. This is a Staff invitation, distinct from Customer entry. Respect reduced motion and keep important changes readable without animation.
````

## Join Organization — Loading

````
**What this screen is for:**
Design Dawr (دور) for Android · Service Provider · Join Organization. Redeem a Staff invitation.

**What's visible:**
Validate code and membership together.

**What the user can do:**
- Primary: Wait for membership validation.

**Feel:**
Use a friendly, direct voice, open spacing and soft corners. Keep guidance short. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Loading · Checking invitation.

**Critical affordances:**
Keep Staff invitations distinct from six-character Customer codes. If already a member, return to the current Organization. Verify membership after an interrupted submission. Keep pending actions visibly unavailable until the result is known. Respect reduced motion and keep important changes readable without animation.
````

## Join Organization — Populated

````
**What this screen is for:**
Design Dawr (دور) for Android · Service Provider · Join Organization. Redeem a Staff invitation.

**What's visible:**
Open assigned Queues on success.

**What the user can do:**
- Primary: Open the assigned Queues.

**Feel:**
Use a friendly, direct voice, open spacing and soft corners. Keep guidance short. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Populated · Membership confirmed.

**Critical affordances:**
Keep Staff invitations distinct from six-character Customer codes. If already a member, return to the current Organization. Verify membership after an interrupted submission. Respect reduced motion and keep important changes readable without animation.
````

## Join Organization — Error

````
**What this screen is for:**
Design Dawr (دور) for Android · Service Provider · Join Organization. Redeem a Staff invitation.

**What's visible:**
For invalid, expired, revoked or used codes, request a fresh invitation from the Admin.

**What the user can do:**
- Primary: Ask the Admin for a new code.

**Feel:**
Use a friendly, direct voice, open spacing and soft corners. Keep guidance short. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Error · Invalid invitation.

**Critical affordances:**
Keep Staff invitations distinct from six-character Customer codes. If already a member, return to the current Organization. Verify membership after an interrupted submission. Never repeat a change automatically on reconnect. Respect reduced motion and keep important changes readable without animation.
````

## Join Organization — Permission-denied

````
**What this screen is for:**
Design Dawr (دور) for Android · Service Provider · Join Organization. Redeem a Staff invitation.

**What's visible:**
Explain that a Customer account cannot use a Staff invite. Existing Organization members keep their current membership.

**What the user can do:**
- Primary: Sign out and use the invited Provider account.

**Feel:**
Use a friendly, direct voice, open spacing and soft corners. Keep guidance short. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Permission-denied · Wrong account.

**Critical affordances:**
Keep Staff invitations distinct from six-character Customer codes. If already a member, return to the current Organization. Verify membership after an interrupted submission. Respect reduced motion and keep important changes readable without animation.
````

## Join Organization — Edge cases

````
**What this screen is for:**
Design Dawr (دور) for Android · Service Provider · Join Organization. Redeem a Staff invitation.

**What's visible:**
Ignore surrounding spaces and letter case. Distinguish this from a six-character Queue code.

**What the user can do:**
- Primary: Check the normalized eight-character code.

**Feel:**
Use a friendly, direct voice, open spacing and soft corners. Keep guidance short. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Edge cases · Mixed case or pasted spaces.

**Critical affordances:**
Keep Staff invitations distinct from six-character Customer codes. If already a member, return to the current Organization. Verify membership after an interrupted submission. Respect reduced motion and keep important changes readable without animation.
````
