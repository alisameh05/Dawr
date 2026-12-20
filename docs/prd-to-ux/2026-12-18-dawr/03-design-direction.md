# Design direction — Dawr (دور)

Use the [existing design guide](../../DESIGN.md) for visual character, the [hybrid UX decision](01b-ux-philosophy.md) for emphasis and the [feature briefs](02-features-and-states.md) for behavior. Apply [TR-18 and TR-19](../../TRD.md) to every Android screen.

## Selected direction

- **Logo B — Ticket د.** Frame the Arabic letter د inside a coral ticket with a small notch on either side. Keep the letter recognizable at launcher size and in both languages. The sketch establishes the concept. Final lettering and artwork remain open.
- **Ticket 1 — Paper Pass.** On the waiting screen, center a large coral Ticket number on a deep charcoal pass. Place the venue and Queue above it, the position below it, and the people ahead and estimated wait together beneath a perforation line. Keep the surrounding screen light in the default theme. When called, retain the number and prioritize the desk instruction and grace countdown.
- **Type T1 — Alexandria and Plus Jakarta Sans.** Use Alexandria for Arabic and Plus Jakarta Sans for English. Match their apparent size and weight. Preserve the reading order of Ticket identifiers in both layouts.

### Selected motion

| Study | Trigger | Behavior |
| --- | --- | --- |
| M1 · Launch | App opens | Give the Ticket د mark a brief turn and settle it upright without delaying entry. |
| M2 · Scan | QR camera is active | Sweep a line within the frame. Stop when a code is captured or the camera closes. |
| M3 · Ticket reveal | Join is confirmed | Bring the Paper Pass into view with a short upward movement. Keep the number readable immediately. |
| M4 · Call | A new call or recall arrives | Ring the bell once per call. Display the instruction and countdown immediately. |
| M5 · Completion | Service completion is confirmed | Draw a checkmark once beside the completion message. |

With reduced motion, show the settled state immediately. Keep the same instructions, timing information and available actions.

### Approved Round 2 components

Keep all eight [Round 2 interactions](round-2-sources.md) alongside M1–M5.

| Component | Where it belongs |
| --- | --- |
| C1 · Animated people-ahead count | R-09 and R-16, after confirmed position changes |
| C2 · Grace countdown ring | R-09 and R-12, alongside the remaining time when Called |
| C3 · Six-character code entry | R-08, with paste and inline validation |
| C4 · Offline banner | R-18, with last synced information and disabled changes |
| C5 · Animated waiting list | R-11 and R-12, with a stable active Ticket and action |
| C6 · Drain or cancel sheet | R-14, with explicit consequences and confirmation |
| C7 · Private star rating | R-21, editable until submission |
| C8 · Interactive hourly bars | R-19, with Cairo time and accessible counts |

### Approved Round 3 components

All [186 Round 3 studies](round-3-components.md) are approved. Use the 171 feature-specific studies in their relevant flows and the 15 shared patterns across roles. Each state shows the actions that are valid at that moment. Preserve the earlier identity, typography, Paper Pass and motion decisions. Sample data and review-board controls stay outside the product.

## Mood & Personality

Dawr should feel like a welcoming, well-run service desk. A Customer glancing at a phone in a crowded hallway should recognize their number and know whether to wait or move. Staff should be able to glance back at the same spot after speaking to a visitor and immediately find the next action.

## Tone

Use warm, direct language. While waiting, lead with “3 people ahead” and “About 9 minutes.” When called, lead with “It’s your turn. Go to the desk.” Keep the Ticket number visible through both states. If the Queue pauses, explain why the estimate is on hold. If connectivity drops, say which information was last synced and which actions are unavailable.

## Inspirations

The guide draws on Airbnb’s iOS design. Carry over its generous margins, rounded forms, strong editorial headings, quiet navigation and restrained use of coral. In the space a travel listing gives its photograph, Dawr gives the visitor’s Ticket number, the operator’s current action or the Admin’s Queue overview. Keep Dawr’s own identity and Android navigation conventions.

## Key Principles

- **Give each role a clear starting point.** On Customer Home, stack up to three full-width Tickets with enough space to distinguish venues. In Live Queue, keep the active Ticket and its action together above compact waiting rows. In the Admin overview, align Queue names, counts and statuses for comparison. Use the same status words and symbols in all three views.
- **Use coral deliberately.** Reserve bright pink coral for the main action and selected navigation, with a deeper coral on press. Use warm charcoal for headings and body text, softer gray for supporting details, white for the canvas and pale gray for grouping. In dark appearances, use warm near-black surfaces, lighter layers and soft white text.
- **Keep actions distinct from outcomes.** Pair green confirmations, amber warnings and red errors with an icon and a localized label. Keep destructive actions separate from the main coral action. Use gold stars for private review details only.
- **Preserve contrast.** The guide’s white label on bright coral measures 3.52:1, below the AA requirement for ordinary text. Use the guide’s deep ink on bright coral and white on its deeper pressed coral. For selected tabs on white, pair a coral marker with a dark readable label. Check each foreground against its actual surface.
- **Give both scripts equal prominence.** Use a warm, rounded sans serif for English and a compatible Arabic face with open counters and room for marks. Use bold titles, medium-weight labels and regular body text. Keep digits stable as timers change. Allow long names and enlarged labels to wrap without hiding the Ticket number or action.
- **Use space before shadow.** Separate groups with whitespace, light fills and fine dividers. Reserve soft shadows for overlapping controls and sheets. Keep rounded cards spacious for Customers and use compact rows for repeated desk work. Reserve gentle, original illustrations for onboarding and empty states.
- **Keep live updates steady.** Use brief press feedback, subtle selection movement and optional haptics. Update counts in place without moving a button under someone’s finger. Respect reduced motion and keep urgent instructions readable without sound or animation.

## Must-Have Affordances

- Keep language selection available on Welcome and in Settings. Mirror navigation, directional icons and alignment in Arabic. Preserve the reading order of identifiers such as A-014 and six-character codes.
- Label role-specific navigation destinations. Keep the selected destination recognizable without color. Allow large headings to condense on scroll while retaining the current Queue or screen name.
- Make Scan QR easy to find and keep Enter Code visible when camera access is denied. Show the venue, Queue, waiting count and estimate before Join. Use a clear confirmation sheet for decisions with consequences.
- On Live Ticket, distinguish estimated wait from the remaining grace countdown. Keep Leave secondary and explain the cooldown before confirmation.
- At the desk, keep Call Next, Start Serving or Complete within easy reach as the Ticket changes. Keep Mark Absent, Close Queue and other consequential actions separate. Leave enough scrolling room above persistent controls and Android system navigation.
- Keep Admin date and Queue filters visible alongside their results. Use labeled, rounded filters and a clear selected state. Distinguish no activity from a failed read.
- Keep offline status visible alongside the last synced information. Disable unavailable actions, preserve readable labels and restore actions only after resync. Never replay a previous tap.
