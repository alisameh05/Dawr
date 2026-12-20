# R-06 · Queue codes (P0) — Screen prompts

Copy one complete block for the state you want. Each block stands alone.

## Queue codes — Empty

````
**What this screen is for:**
Design Dawr (دور) for Android · Admin · Queue codes. Display and manage the QR and fallback code.

**What's visible:**
Before creation, direct the Admin to Queue setup.

**What the user can do:**
- Primary: Go to Queue setup.

**Feel:**
Use a calm, orderly hierarchy with aligned values, warm charcoal lettering and generous separation between decisions. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Empty · Queue not created.

**Critical affordances:**
Show the path to creating a Queue without displaying an invented code. Respect reduced motion and keep important changes readable without animation.
````

## Queue codes — Loading

````
**What this screen is for:**
Design Dawr (دور) for Android · Admin · Queue codes. Display and manage the QR and fallback code.

**What's visible:**
Fetch the current pair together. Withhold export until ready.

**What the user can do:**
- Primary: Wait for the matching pair.

**Feel:**
Use a calm, orderly hierarchy with aligned values, warm charcoal lettering and generous separation between decisions. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Loading · Retrieving both codes.

**Critical affordances:**
Reserve space for both codes but show neither until the pair is verified. Keep save and replacement unavailable. Respect reduced motion and keep important changes readable without animation.
````

## Queue codes — Populated

````
**What this screen is for:**
Design Dawr (دور) for Android · Admin · Queue codes. Display and manage the QR and fallback code.

**What's visible:**
Keep the QR and K7DM3A together under the Queue name. Offer Save QR image. Show a readable six-character alternative excluding 0, O, 1, I and L.

**What the user can do:**
- Primary: Save the QR image or open poster export.

**Feel:**
Use a calm, orderly hierarchy with aligned values, warm charcoal lettering and generous separation between decisions. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Populated · Codes available.

**Critical affordances:**
Keep the code readable aloud. Confirm regeneration with a warning that both printed codes expire immediately while issued Tickets remain valid. Reserve rotation for the Admin. Respect reduced motion and keep important changes readable without animation.
````

## Queue codes — Error

````
**What this screen is for:**
Design Dawr (دور) for Android · Admin · Queue codes. Display and manage the QR and fallback code.

**What's visible:**
If saving fails, retry local export without rotating codes.

**What the user can do:**
- Primary: Retry the same image.

**Feel:**
Use a calm, orderly hierarchy with aligned values, warm charcoal lettering and generous separation between decisions. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Error · Image save failed.

**Critical affordances:**
Keep the code readable aloud. Confirm regeneration with a warning that both printed codes expire immediately while issued Tickets remain valid. Reserve rotation for the Admin. Never repeat a change automatically on reconnect. Respect reduced motion and keep important changes readable without animation.
````

## Queue codes — Permission-denied

````
**What this screen is for:**
Design Dawr (دور) for Android · Admin · Queue codes. Display and manage the QR and fallback code.

**What's visible:**
Explain the device access restriction. Offer another destination to the Admin. Assigned Staff may access poster export only for their assigned Queues.

**What the user can do:**
- Primary: Choose another permitted destination.

**Feel:**
Use a calm, orderly hierarchy with aligned values, warm charcoal lettering and generous separation between decisions. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Permission-denied · Restricted file destination.

**Critical affordances:**
Keep the code readable aloud. Confirm regeneration with a warning that both printed codes expire immediately while issued Tickets remain valid. Reserve rotation for the Admin. Respect reduced motion and keep important changes readable without animation.
````

## Queue codes — Edge cases

````
**What this screen is for:**
Design Dawr (دور) for Android · Admin · Queue codes. Display and manage the QR and fallback code.

**What's visible:**
Explain inactive archived codes. Do not present an unverified replacement after a network failure.

**What the user can do:**
- Primary: Verify current codes before printing.

**Feel:**
Use a calm, orderly hierarchy with aligned values, warm charcoal lettering and generous separation between decisions. Use coral for emphasis, warm neutrals, high contrast and subtle depth. Support Arabic RTL in Alexandria and English LTR in Plus Jakarta Sans. Keep codes in reading order, let enlarged text wrap and pair status symbols with words.

**State context:**
Edge cases · Old sign invalid.

**Critical affordances:**
Keep the code readable aloud. Confirm regeneration with a warning that both printed codes expire immediately while issued Tickets remain valid. Reserve rotation for the Admin. Respect reduced motion and keep important changes readable without animation.
````
