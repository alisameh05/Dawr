# Dawr · Shared patterns and accessibility

This is the Session 18 audit of the [Dawr Android project](https://stitch.withgoogle.com/projects/1284549026810508285) (project `1284549026810508285`). It checks the designs against [DESIGN.md](DESIGN.md), the [design direction](../03-design-direction.md), TR-18, TR-19 and the PRD accessibility expectation. All evidence is static. It comes from Stitch HTML exports retrieved through MCP `download_file` and from the rendered Stitch canvas. Every screen's screenshot field is empty. No prototype, Flutter build, emulator or device was used. **Nothing in this file proves runtime behavior.**

## Method

- **Inventory.** At the start, MCP `get_project` and `list_screens` returned 639 MOBILE screens at 390 × 884 in the private DESIGN_V2 project. Every ID is referenced in [coverage.csv](coverage.csv), and none is orphaned. `list_design_systems` is still empty, so the uploaded V2 document remains the only system.
- **Code review.** The HTML of 12 representative existing screens across Customer, Staff and Admin and both languages was downloaded and read in full: Live Ticket Waiting AR, Home Active AR, Admin Overview EN, Desk Ready AR, Settings Saved EN and AR, Home Loading EN, Report Error AR, Visit Expired EN, Called AR, Review Ready AR and Feedback Expanded EN. The review covered direction, language, landmarks, ARIA roles and labels, focus-visible classes, touch-target sizes, color tokens, truncation and animation classes. Six of the new screens were read the same way: Dark Ticket AR, Dark Desk EN and AR, Large Called AR, Large Desk AR and Focus Home AR. Settings Saved and Dark Desk AR were re-read after their fixes.
- **Contrast.** WCAG 2.2 relative-luminance ratios were calculated for every token pair the exports use, in light and dark.
- **Visual check.** All 12 new screens were reviewed rendered on the Stitch canvas at 30% after the fixes, in one view per row: dark, large text and focus. Earlier sessions' canvas reviews are cited, not repeated. Screenshots of the canvas are not stored in the repository.
- **Generation.** MCP `generate_screen_from_text` still returns “Precondition check failed”, so new examples and in-place fixes went through the signed-in Stitch composer in the same project.

## Screens added or changed in Session 18

| Example | English | Arabic | Purpose |
| --- | --- | --- | --- |
| Dark Ticket | node_13814367630991281617 | node_4120688640140126550 | DS.14 Customer Paper Pass on the dark canvas |
| Dark Desk | node_2547888382215798231 | node_2848917753358758795 | DS.14 Staff desk Called on dark, with dark status pairs |
| Large Called | node_17269301642373852843 | node_14783440627738124284 | 200% font scale on Live Ticket Called, Ticket number on one line |
| Large Desk | node_13602149790862506214 | node_1960927505936590104 | 200% desk, pinned dock, long walk-in label wraps |
| Focus Desk | node_138737086072333455 | node_9445167671744828659 | Keyboard, D-pad and Switch Access focus on Call next |
| Focus Home | node_5853404889512732711 | node_9901263647025943832 | Focus on History while Home stays selected |

All 12 are 390 × 884 MOBILE and stand alone. They are references for DS.10–DS.14, not new coverage rows, so [coverage.csv](coverage.csv) still accounts for the original 639 screens. The final inventory is 651 screens, and all 639 prior IDs are still present.

In-place fixes, made in the composer and confirmed through the downloaded HTML with IDs unchanged:

| Screens | Change |
| --- | --- |
| Settings Saved EN / AR | The unselected language radio changed from #DDDDDD to #606060. The back button grew from 44 to 48 px and gained a focus-visible outline. |
| Dark Ticket EN / AR | The Waiting chip changed from an amber warning to neutral #B3B3B3 with a #6E6E6E outline, matching light mode. |
| Dark Desk EN / AR | Called changed to the coral and ink chip. The switcher and all buttons are 48 px. Mark absent is now its own row under Start serving, with Add walk-in 16 px below. |
| Focus Home EN / AR | The Waiting chip is neutral, the selected Home icon is coral filled and the header reads Dawr / دور, matching Home Active. |

## Identity: Ticket د

All 18 exports read in Session 18, and the 12 new screens on the canvas, use the same 36 × 24 SVG: a coral #FF385C rounded ticket with a 3.5-unit notch on each side and an upright د in #121212 Alexandria 700. Every copy has `dir="ltr"` so the mark never mirrors, `role="img"` and a localized name (“Dawr logo” or “شعار دور”). The mark is never rotated in a settled state. M1 Launch Turn (node_16014733039510622171 / node_640911210968640223) is the only tilted frame, and it settles upright on Welcome. The dark screens keep the identical mark, and coral on #121212 measures 5.33:1.

Risks for Flutter:
- The د is a live `<text>` glyph that depends on Alexandria being loaded. Ship the final mark as a vector path. The final lettering is still open per the design direction.
- Several headers wrap the SVG in a `div aria-label="دور"` as well, so TalkBack may announce the name twice. Expose one semantic label, or none where the screen title already says Dawr.

## Shared patterns DS.01–DS.15

| ID | Pattern | Verdict | Evidence (EN / AR) | Notes and residual risk |
| --- | --- | --- | --- | --- |
| DS.01 | Role navigation | Verified | Home Active node_369432689314438465 / node_14520944573501585135; Home Loading node_17703187771651072274; Focus Home (below) | Three labeled destinations: Home / الرئيسية, History / السجل, Profile / حسابي. The selected tab adds a coral top marker, a filled icon and `aria-current="page"`, so it is recognizable without color. The labels stay dark, and the order mirrors in RTL. English “Profile” and Arabic “حسابي” (“My account”) differ slightly; align the strings. |
| DS.02 | Provider navigation | Verified | Admin Overview node_14077013753726778597 / node_4142601732616290013; Report Error AR node_9000427018229087692; Desk Ready node_8050497790398384345 / node_16074598557847992605 | Admins have four labeled tabs: Overview, Team, Analytics, Reviews. Staff have no tab bar because they have one destination; they get the Queue switcher and a labeled Settings button, and no Admin tabs leak. English “Overview” is الرئيسية in Arabic; نظرة عامة would match. The Admin tabs use `button` with `aria-current`, while Customer tabs use links. Use one semantic in Flutter (`NavigationBar`). |
| DS.03 | Account settings menu | Verified with fix | Settings Saved node_9968741232073033938 / node_9054685805064123550 | The menu holds Language as a labeled radiogroup, Privacy, Sign out and a separated red-outline Delete account. The fix in this session raised the unselected radio from #DDDDDD (1.36:1) to #606060 (6.29:1) and enlarged the 44 px back button to 48 px. Providers reach the same menu from the gear. |
| DS.04 | Content skeleton | Verified | Home Loading node_17703187771651072274 / node_11004370766390945966; Codes Loading node_18292205857382747238 / node_668474115107865816; Close Loading node_4315496952656517195 / node_2030504113144780399 | The main region is `aria-busy`, a text label says what is loading, and no placeholder numbers appear. Skeleton blocks are #DDDDDD on #F7F7F7 (1.27:1), which is decorative and acceptable. They use `animate-pulse` / `animate-spin` with no reduced-motion variant; see DS.13. |
| DS.05 | Inline retry | Verified | Report Error node_1496752697941325891 / node_9000427018229087692; Provider Home Error node_8899377652241323801 / node_3664662977855584911; Settings Retry node_6158943816714889732 / node_10025392341423595257 | The error sits in place with `role="alert"`, filters stay visible, Retry reuses them and no stale figures are shown. The Analytics period tabs are 32 px tall and the Queue filter 36 px. The touch area must be padded to 48 dp in Flutter (`MaterialTapTargetSize.padded`), which the static design cannot show. |
| DS.06 | Signed-out recovery | Verified | Visit Expired node_2313716916382851667 / node_2662608596517979491; Account Receipt node_16449986809646960799 / node_998138765386467779 | No navigation, no records, a single Sign in action and a cream lock icon with text. |
| DS.07 | Permission boundary | Verified | Desk Access node_9404085689156220838 / node_4633673326666831795; Report Access node_383570932639610578 / node_17615644864372002071; Venue Denied node_12564642461740839345 / node_12970281951844096681 | Records and actions are withheld, and the explanation plus one route out remain. Session 13–17 canvas reviews are reused. |
| DS.08 | Pending action lock | Verified | Walk-in Issuing node_17535627111811309744 / node_9545146226057743008; Account Pending node_6056195687746634790 / node_9525713793612685582; Sign Pending node_10450263125925045038 / node_9550403971452214328 | The field, submit and cancel lock together with a visible progress label. Nothing replays on reconnect. Sign Pending was verified on 2026-12-20; its disabled Google button now renders at 38% opacity so both sign-in paths visibly lock. |
| DS.09 | Status with icon and text | Verified | Live Ticket Waiting node_4191811115442576577 / node_5814591633340425261; Admin Overview; Desk Ready; Dark Desk | Every status pairs an icon with a localized word: Open, Paused, Draining, Closed, Waiting, Called, Missed. In light mode, green #116747 on mint is 6.21:1, amber #854600 on cream 6.69:1 and red #AC2334 on white 6.90:1. On dark the screens switch to #7FD8A8/#0F2E22 (8.57:1), #FFC266/#33260A (9.25:1) and #FF8A95 on #121212 (8.32:1). |
| DS.10 | Gesture-safe action footer | Verified | Desk Ready (dock above list); Live Ticket footers; Large Desk node_13602149790862506214 / node_1960927505936590104 | The Large Desk pins Start serving and a separate Mark absent with 16 dp clearance. 220 px of bottom padding lets the last row scroll clear. At normal size the dock sits inline above the list, which keeps actions fixed as rows change (C5). Real insets differ by device; check in a build. |
| DS.11 | Empty state guidance | Verified | Home Empty node_1640517841571688098 / node_2220502439735518151; Report Empty node_15502286254692472452 / node_12910588612042359161; Missed Empty node_1768923356008947895 / node_5276768673458947405 | Each has guidance text and the one valid next action, with no sample records. No activity is kept distinct from a failed read (DS.05). |
| DS.12 | Long content expansion | Verified with fix | Feedback Expanded node_146570310249306100 / node_17068464413334839460; Large Visit node_17717470723280972767 / node_4293554041704355469; Poster Long node_10069975111316727231 / node_17189994860873451435; Large Desk | Show less expands a 300-character Arabic comment with `lang="ar" dir="rtl"` inside the English screen. Long venue names wrap on the pass. Session 13 found that long Arabic walk-in labels truncate in desk rows. Large Desk now shows the label wrapping on the active card, but the standard rows still truncate. Flutter should wrap to two lines and expose the full label to TalkBack. |
| DS.13 | Reduced motion | Verified as static end states | Settled frames: Welcome after Launch Turn (M1), Scan Found (M2), Live Ticket Waiting after Reveal Start (M3), Called / Call End (M4), Completed Plain and Desk Ready (M5) | Every motion study has a designed final state that carries the same information, which is what reduced motion shows. Exports declare 120 ms and 240 ms transitions but no `prefers-reduced-motion` / `motion-reduce:` variants, and the skeletons pulse. Flutter must read `MediaQuery.disableAnimations` and render the settled frame, with the bell, sweep, lift, ring progression, check and list movement all off. **Playback is untested.** |
| DS.14 | Dark surface preview | Verified with fix | Dark Ticket node_13814367630991281617 / node_4120688640140126550; Dark Desk node_2547888382215798231 / node_2848917753358758795 | The canvas is #121212, layers #222222 and text #F5F5F5 / #B3B3B3. The Paper Pass becomes #222222 with a #3A3A3A outline. That edge measures 1.65:1, acceptable because the pass is decorative and its content carries meaning. The light #181818 pass on a #121212 canvas would measure 1.06:1 and disappear. Light-mode red and green fail on dark (about 2.7:1), so the dark pairs above replace them. The fix in this session made the Waiting chip neutral and the Called chip coral, separated Mark absent and enlarged the desk controls to 48 dp. Only these two pairs exist in dark; every other state remains light-only. |
| DS.15 | Accessible status text | Verified with risk | Live Ticket ribbon `role="status"`; Report Error `role="alert"`; Home Loading `aria-live="polite"`; Large Called progress bar with `role="progressbar"` and a label | Status changes are in live regions with text. On the standard Called pass the grace ring's `aria-label` sits on a plain `div` with no role, so TalkBack may skip it, although the visible “01:30” text is readable. In Flutter, wrap the ring in `Semantics(label:, value:, liveRegion:)` and announce the call once, not every second. |

## Motion and interaction studies

| Study | Representative screens (EN / AR) | Static evidence | Reduced-motion end state | Runtime check |
| --- | --- | --- | --- | --- |
| M1 Launch | Launch Turn node_16014733039510622171 / node_640911210968640223 → Welcome | −24° then upright | Upright Welcome immediately | Entry not delayed |
| M2 Scan | Scan Active node_1298547734791532960 / node_6998704763886374068 → Scan Found | Sweep inside the frame only while the camera is live | Static frame plus “Point at the code” text | Sweep stops on capture, failure or exit |
| M3 Ticket reveal | Reveal Start node_15830513411658185464 / node_14842288397227127348 → Waiting | Pass raised 22 px with A-014 readable throughout | Settled Waiting | Number never animates |
| M4 Call | Call Start node_9464504036040925364 / node_12615550577114793450 → Call End → Called | One bell swing per call | Called with the instruction and remaining time | Rings once per call and recall, never per tick |
| M5 Completion | Completed Plain node_2201815031636496393 / node_13464014564958299835; Desk Ready | One check on confirmed completion | Check already drawn | Only after the server confirms |
| C1 People-ahead | Approach node_11549119925659151975 / node_9772140595028706257, Next Up | Count changes in place | Number swaps without movement | Announce position only on change |
| C2 Grace ring | Called node_2142791749922156733 / node_12586848495494339406; Large Called | Ring plus text; large text swaps to a labeled bar | Text and bar update without smoothing | Timer accuracy, semantics |
| C3 Code entry | Code Ready node_13774374267207683799 / node_9937377763408773032 | One LTR field with Paste and inline errors | — | Paste, focus on error, TalkBack spelling |
| C4 Offline banner | Visit Saved node_13377144340791601424 / node_16978865252380180800 | Banner with last sync; actions locked | Static progress | Announce once, no replay |
| C5 Waiting list | Desk Ready; Missed List node_486214278008524600 / node_14804132257339444750 | Dock fixed above rows | Rows swap instantly | Focus must not jump when rows update |
| C6 Drain or cancel | Close Choice node_6168667041664097468 / node_5691560016914436556 | Two separate outcome cards, red cancel | — | Sheet focus trap and Back |
| C7 Private stars | Review Ready node_11129904803889849471 / node_10218321127588693535 | Radiogroup, 48 px stars, labels like “٤ نجوم”, 4/5 text; gold #C27803 on white 3.51:1 | Highlight without scale | Arrow-key and swipe adjustment |
| C8 Hourly bars | Report Hours node_5383467771274410277 / node_5734541670841536447 | All 24 Cairo hours listed as text, zeros included | — | Tap and focus expose hour and count; single-column reflow |

## Navigation, focus, large text and long names

- **Customer navigation.** Covered by DS.01. Live Ticket, Settings and Review detail screens use a mirrored back arrow: `arrow_forward` in RTL, labeled رجوع. Detail screens hide the tab bar.
- **Provider navigation.** Covered by DS.02. Staff never see Admin tabs. The Settings gear on desk and Admin screens lacks focus-visible styling in the exports, while Customer screens have it. See Focus below.
- **Focus.** Customer exports carry `focus-visible:outline-2` on most controls. Desk and Admin exports often do not. The Focus Desk and Focus Home pairs define one treatment for every role: a 3 dp #222222 ring offset 2 dp with a white gap (15.91:1), inverted on charcoal or coral. Focus and selection remain distinct on the tab bar. Reading order follows the visual order: right to left in Arabic, with identifiers kept LTR.
- **Large Arabic text.** The Large Called and Large Desk pairs show 200% scale. The Ticket number stays on one line, titles and the Called instruction wrap, counts become a 2×2 grid, buttons grow taller, and the content scrolls under a pinned dock. The standard 390 × 884 screens use fixed paddings, such as `pt-[140px]` to anchor A-014. Flutter must replace these with scrollable, intrinsic layouts rather than copy the offsets.
- **Long names.** Large Visit, Poster Long, Feedback Expanded and Large Desk cover long venue, Queue, comment and walk-in text. Remaining truncation risk: walk-in labels in standard desk rows, Admin Queue names (`truncate`) and the Review summary venue line.
- **Numerals.** Customer Arabic screens use Arabic-Indic digits for counts (ترتيبك ٤). The standard Arabic desk and report screens use Latin digits (Desk Ready AR shows 5, 13, 2, 3), while Dark Desk AR and Large Desk AR use Arabic-Indic. Identifiers and timers are always Latin and LTR. Choose one policy per locale for counts in Flutter.

## Contrast table

| Pair | Ratio | Use | Result |
| --- | --- | --- | --- |
| #222222 on #FFFFFF | 15.91 | Headings, body | AA |
| #606060 on #FFFFFF / #F7F7F7 | 6.29 / 5.87 | Secondary text | AA |
| #121212 on #FF385C | 5.33 | Primary button label, Called chip | AA |
| #FFFFFF on #FF385C | 3.52 | Rejected | Fails for body text; not used |
| #FFFFFF on #E31C5F | 4.57 | Pressed primary | AA |
| #FF385C on #181818 | 5.05 | 76sp Ticket number | AA (large text needs only 3:1) |
| #FFFFFF / #BDBDBD on #181818 | 17.76 / 9.45 | Pass text | AA |
| #116747 on #E8F7EF | 6.21 | Open, confirmed | AA |
| #854600 on #FFF4DB | 6.69 | Warning | AA |
| #AC2334 on #FFFFFF | 6.90 | Destructive | AA |
| #FF385C on #FFFFFF | 3.52 | Selected marker, icons | Non-text 3:1 met |
| #C27803 on #FFFFFF | 3.51 | Rating stars | Non-text 3:1 met, always with an N/5 label |
| #DDDDDD on #FFFFFF | 1.36 | Dividers, button outlines, formerly the unselected radio | Fine for dividers. **Fails** as the only boundary of an input or toggle; fixed on Settings Saved |
| #F5F5F5 / #B3B3B3 on #121212 | 17.18 / 8.93 | Dark text | AA |
| #B3B3B3 on #222222 / #2A2A2A | 7.59 / 6.85 | Dark secondary on layers | AA |
| #FF385C on #222222 | 4.52 | Coral on dark layer | AA, just |
| #7FD8A8 on #0F2E22, #FFC266 on #33260A, #FF8A95 on #121212 | 8.57 / 9.25 / 8.32 | Dark status pairs | AA |
| #AC2334 / #116747 on #121212 | 2.72 / 2.73 | Light status colors on dark | **Fails**; never reuse them in dark |
| #6E6E6E on #121212 | 3.67 | Dark outlines | Non-text 3:1 met |

## Unresolved risks

1. **Dark mode covers only two pairs.** The remaining ~320 pairs are light-only. Generate dark tokens from the table above. Do not invert light screens.
2. **Divider-colored control boundaries.** Text fields, unselected checkboxes and outlined toggles that rely on #DDDDDD fail 1.4.11. Settings Saved is fixed. Other forms (sign-in, Organization profile, Queue settings, invite) need a #767676-or-darker boundary in Flutter.
3. **Inconsistent focus styling** across provider screens. Apply the Focus Desk treatment globally through the Flutter theme.
4. **Undersized visual controls** at 32–44 px: Analytics tabs, the Queue filter, Settings back (fixed) and dark desk controls (fixed). Pad all hit areas to 48 dp.
5. **Grace ring semantics** and possible double announcement of the brand mark.
6. **No reduced-motion variants** in exports. The runtime switch is required.
7. **Truncation** in standard desk rows and Admin lists at large text.
8. **Mixed Arabic numerals** for counts.
9. **Session 04 screens — resolved 2026-12-20.** All 54 sign-in screens (D01.01–11, 36 coverage rows) were rendered at 390 × 884 and verified. Sign Pending EN/AR got a visible Google-button lock in place. The language toggle and text links on those screens are 18–31 px tall, which is covered by item 4.
10. **Session 08 Arabic month names — resolved 2026-12-20.** All 13 Arabic Review and Feedback screens now read “18 ديسمبر” in RTL order with only digits LTR-isolated.

## Checks that require a real Android build

- TalkBack in Arabic and English. Check reading order, Ticket number spelling (A-014 read as “A zero one four”), live-region announcements for call, position change, offline and reconnect, and that grace countdown updates do not spam.
- Switch Access and hardware-keyboard focus order and visibility on every role, including focus retention when C5 rows update and after dialogs close.
- OS font scale at 100%, 130%, 200% and display-size Large on a 360 dp-wide device. Check Ticket number and primary operator buttons for clipping (TR-19), and scrolling under pinned docks.
- Live language switch between Arabic and English (TR-18): mirroring, back gestures, notification language and preserved state.
- Remove animations and battery saver. Confirm M1–M5, C1, C2, C5 and skeletons render settled frames.
- Dark theme with `ThemeMode.system`. Measure contrast on real panels, check the Paper Pass edge and status colors outdoors at low brightness.
- Gesture versus 3-button navigation insets, display cutouts and keyboard overlap for code and walk-in fields.
- Color-vision simulation (deuteranopia, protanopia) for Open, Paused and Missed chips and red destructive actions.
- Haptics and sound for M4 with silent mode. The instruction must stay readable without sound or motion.
- Touch-target audit with Accessibility Scanner on a debug APK.
