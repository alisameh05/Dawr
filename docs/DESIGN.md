# Dawr Design System: Android Paper Pass

This document owns Dawr's visual decisions for the Flutter Android app. Behavior lives in the [PRD](PRD.md) flows. Platform constraints live in the [TRD](TRD.md), especially TR-17 (responsive layout), TR-18 (bilingual RTL/LTR) and TR-19 (accessibility).

The values below come from the approved Stitch project **"Dawr -Android Application"** (651 screens; ID `1284549026810508285`). They match its shared Tailwind config. The Stitch handoff pack in [`prd-to-ux/2026-12-18-dawr/stitch/`](prd-to-ux/2026-12-18-dawr/stitch/) holds the evidence:

- [`coverage.csv`](prd-to-ux/2026-12-18-dawr/stitch/coverage.csv) maps each requirement, screen, state and locale to Stitch screen IDs.
- [`components.csv`](prd-to-ux/2026-12-18-dawr/stitch/components.csv) lists the 186 approved component studies (D01–D22, DS.01–DS.15).
- [`ACCESSIBILITY.md`](prd-to-ux/2026-12-18-dawr/stitch/ACCESSIBILITY.md) records the contrast measurements, shared patterns and open risks.

If this document and a Stitch screen disagree, this document wins. Raise the difference rather than copying the screen.

## 1. Character

Dawr feels like a welcoming, well-run service desk. A Customer glancing at a phone in a crowded hallway recognizes their number and knows whether to wait or move. Staff glance back after speaking to a visitor and find the next action in the same place.

- **One hero per role.** Customers get the Ticket number on the Paper Pass. Staff get one stable next action above compact waiting rows. Admins get aligned Queue names, counts and statuses beside visible filters.
- **Coral is rare.** Use it for the Ticket number, the primary action and the selected marker only.
- **Space before shadow.** Separate groups with whitespace, `#F7F7F7` fills and fine dividers. Shadows belong to overlays.
- **Warm, direct language.** Waiting leads with "3 people ahead" and "About 9 minutes". Called leads with "It's your turn. Go to the desk." Pause explains why the estimate is on hold. Offline says what was last synced and what is locked.
- **Both scripts are equal.** Arabic is never a translated afterthought. Every screen ships in both directions.

## 2. Brand mark: Ticket د

The mark is **Logo B** from the design review board: a hand-drawn **د** folded inside the outline of a paper ticket with a half-circle notch on each side. It is line art, not a filled shape. It replaces the filled coral ticket with a typed د that appears in the Stitch screens.

```svg
<svg viewBox="0 0 100 100" fill="none" stroke="currentColor" stroke-width="8"
     stroke-linecap="round" stroke-linejoin="round">
<path stroke-width="5" d="M16 25H84V42a8 8 0 0 0 0 16V75H16V58a8 8 0 0 0 0-16Z"/>
<path d="M49 37Q65 47 62 58Q60 63 37 61"/>
</svg>
```

- **Geometry:** 100 × 100 viewBox. The ticket outline uses a 5-unit stroke and the د an 8-unit stroke, both with round caps and joins. Ship it as a vector asset; it needs no font.
- The mark **never mirrors** in RTL and is never rotated once settled. Only the M1 launch motion turns it, then it settles upright.
- Expose one semantic label ("Dawr logo" / "شعار دور"). Use none where the screen title already says Dawr.

| Where | Treatment |
| --- | --- |
| **Launcher icon** (adaptive) | Coral tile: `#FF385C` background layer with the art in `#222222` on the foreground layer. Keep the art inside the 66 dp safe zone of the 108 dp canvas so every Android mask leaves it whole. |
| **Themed icon** (Android 13+) | The line art alone, single color, so the system can tint it. |
| **Notification small icon** | The line art alone in white on transparent, as Android requires. |
| **Launch screen** (Android 12+ splash API) | The coral tile centered on `#FFFFFF`, with a `#121212` night variant so a phone in dark mode does not flash white (§3). The M1 turn plays in the app after the splash, not in it. |
| **Inside the app** (headers, Welcome, empty states) | The line art alone in coral `#FF385C`, no tile, on light and dark surfaces (3.52:1 on white and 5.33:1 on `#121212`, above the 3:1 needed for graphics). Render it at least 32 dp wide so the outline stays visible. |

## 3. Color

### Light (default)

| Token | Hex | Role |
| --- | --- | --- |
| `surface` | `#FFFFFF` | Canvas, sheets, cards |
| `surfaceGroup` | `#F7F7F7` | Grouping fills, skeleton background |
| `onSurface` | `#222222` | Headings and body text |
| `onSurfaceMuted` | `#606060` | Secondary text |
| `divider` | `#DDDDDD` | Decorative dividers and skeleton blocks **only** |
| `controlOutline` | `#767676` | Boundaries of inputs, radios, checkboxes and outlined toggles (WCAG 1.4.11) |
| `primary` | `#FF385C` | Ticket number, primary action, selected marker |
| `onPrimary` | `#121212` | Label on coral |
| `primaryPressed` | `#E31C5F` | Pressed primary |
| `onPrimaryPressed` | `#FFFFFF` | Label on pressed coral |
| `pass` | `#181818` | Paper Pass surface |
| `onPass` | `#FFFFFF` | Pass text |
| `passMuted` | `#BDBDBD` | Pass secondary text |
| `passDivider` | `#3A3A3A` | Perforation and pass outlines |
| `success` / `onSuccess` | `#E8F7EF` / `#116747` | Open, confirmed (mint) |
| `warning` / `onWarning` | `#FFF4DB` / `#854600` | Warnings (cream) |
| `destructive` | `#AC2334` | Destructive text and outlines on white; fill with `#FFFFFF` label |
| `star` | `#C27803` | Rating stars, always with an "N/5" label |

**Never** put white text on bright coral (3.52:1). Use `#121212` on `#FF385C` (5.33:1), or white on pressed `#E31C5F` (4.57:1).

The **Continue with Google** button is black `#000000` with white text and the multicolor G. The G sits on the left in English and on the right in Arabic, with a 10 dp gap. "Google" always reads LTR.

### Dark

v1 ships dark mode on every screen. The app follows Android's light or dark setting by default, and Settings offers **Appearance: System / Light / Dark** (§10, PRD R-23). The choice is stored on the device and survives sign-out.

Build dark tokens from this table. **Do not invert light screens.** Stitch only drew two dark pairs (Dark Ticket, Dark Desk); every other screen takes its dark look from these tokens and is checked in dark as well as light (§12).

| Token | Hex | Notes |
| --- | --- | --- |
| `surface` | `#121212` | Canvas |
| `surfaceGroup` | `#222222` | Layers |
| `onSurface` / `onSurfaceMuted` | `#F5F5F5` / `#B3B3B3` | Text |
| `controlOutline` | `#6E6E6E` | 3.67:1 on canvas |
| `primary` / `onPrimary` | `#FF385C` / `#121212` | Coral is unchanged (5.33:1 on canvas, 4.52:1 on layers) |
| `pass` | `#222222` with a `#3A3A3A` outline | The light `#181818` pass would vanish on `#121212` (1.06:1) |
| `success` / `onSuccess` | `#0F2E22` / `#7FD8A8` | 8.57:1 |
| `warning` / `onWarning` | `#33260A` / `#FFC266` | 9.25:1 |
| `destructive` | `#FF8A95` on `#121212` | 8.32:1 |

The light status colors fail on dark (about 2.7:1). Never reuse them there.

### Flutter mapping

Map the core tokens onto a Material 3 `ColorScheme`. Carry the rest in a `ThemeExtension`, and keep surface tint off.

| `ColorScheme` | Light | Dark |
| --- | --- | --- |
| `primary` / `onPrimary` | `#FF385C` / `#121212` | `#FF385C` / `#121212` |
| `surface` / `onSurface` | `#FFFFFF` / `#222222` | `#121212` / `#F5F5F5` |
| `onSurfaceVariant` | `#606060` | `#B3B3B3` |
| `surfaceContainer` | `#F7F7F7` | `#222222` |
| `outline` / `outlineVariant` | `#767676` / `#DDDDDD` | `#6E6E6E` / `#3A3A3A` |
| `error` / `onError` | `#AC2334` / `#FFFFFF` | `#FF8A95` / `#121212` |

The extension holds `primaryPressed`, the pass tokens, the success/warning pairs and `star`.

## 4. Typography

- **English:** Plus Jakarta Sans. **Arabic:** Alexandria. Match their apparent size and weight.
- **Ticket identifiers, codes and timers** are Latin and LTR in both locales. Set them in Plus Jakarta Sans with tabular figures so digits stay still as they change.
- **Counts, durations and dates in Arabic** use Arabic-Indic digits in Alexandria (§11).
- Weights: 400 (body), 600 (labels), 700 (titles and headlines), 800 (Ticket number).
- Bundle the font files in the app. Do not fetch fonts at runtime, because the app must render offline.

| Style | Size (sp) | Weight | Line height EN | Line height AR | Use |
| --- | --- | --- | --- | --- | --- |
| `displayTicket` | 76 | 800 | 80 (−1.5 tracking) | Same; identifier is Latin | Ticket number on the Paper Pass |
| `displayTicketCompact` | 32 | 800 | 36 (−0.5 tracking) | Same | Ticket number in rows and Home cards |
| `headlineLg` | 24 | 700 | 32 | 36 | Screen and pass headlines |
| `titleMd` | 18 | 700 | 26 | 28 | App bar titles, section titles |
| `labelLg` | 16 | 600 | 23 | 26 | Buttons, primary labels |
| `bodyMd` | 16 | 400 | 23 | 26 | Body |
| `bodySm` | 14 | 400 | 20 | 22 | Supporting text |
| `labelSm` | 13 | 600 | 18 | 21 | Chips, status badges, tab labels |

Arabic needs the taller line heights (about 1.6, against English 1.45). Switch the whole `TextTheme` by locale rather than per widget.

## 5. Spacing and layout

| Token | dp | Use |
| --- | --- | --- |
| `xs` | 4 | Icon-to-label gaps |
| `sm` | 8 | Rhythm unit, tight stacks |
| `md` | 16 | Default gap, card padding |
| `pageMargin` | 20 | Phone side margins |
| `lg` | 24 | Section gaps, pass padding |
| `xl` | 32 | Hero spacing |

- Design at 390 × 884 dp. Respect Android safe insets and the system navigation bar.
- Minimum touch target **48 × 48 dp**, including visually smaller tabs, filters and links (`MaterialTapTargetSize.padded`).
- **Do not copy fixed pixel offsets from Stitch HTML** (such as `pt-[140px]`). Use scrollable, intrinsic layouts that survive 200% text.
- Phones and tablets share one responsive layout (TR-17). There is no separate tablet UI.

## 6. Shape

| Token | dp | Use |
| --- | --- | --- |
| `sm` | 4 | Small inner elements |
| `md` (default) | 8 | Inner panels, thumbnails |
| `mdPlus` | 12 | Nested containers |
| `lg` | 16 | Cards, buttons, inputs, status ribbons |
| `pass` | 24 | Paper Pass, bottom sheets |
| `full` | 999 | Pills, chips, avatars, the pass side notches |

## 7. Elevation

Surfaces are flat. Use whitespace, `surfaceGroup` fills and dividers to separate content. Shadows are reserved for overlapping layers: bottom sheets, dialogs, menus and snackbars. Use Material 3 default elevation for those, with surface tint off.

## 8. Motion

| Token | Duration | Curve | Use |
| --- | --- | --- | --- |
| `stateChange` | 120 ms | ease-out | Press, selection, toggles |
| `surfaceEnter` | 240 ms | cubic-bezier(0.2, 0, 0, 1) | Sheets, pass reveal, banners |

| Study | Trigger | Behavior |
| --- | --- | --- |
| M1 Launch | App opens | The mark turns briefly and settles upright without delaying entry |
| M2 Scan | QR camera is live | A line sweeps inside the frame and stops on capture, failure or exit |
| M3 Ticket reveal | Join is confirmed | The pass lifts once (about 22 dp). The number never animates and stays readable |
| M4 Call | A call or recall arrives | The bell rings once per call, never per tick |
| M5 Completion | The server confirms completion | A check draws once |
| C1 People ahead | Position changes | The count updates in place |
| C5 Waiting list | Rows change | Rows update while the action dock stays fixed under the finger |

**Reduced motion:** when `MediaQuery.disableAnimations` is set, render each study's settled end state immediately. Turn off skeleton pulsing too. The information, timing and actions must stay the same.

## 9. Components

Build these once as shared primitives in `core/` and reuse them across features. The full catalogue is in [`components.csv`](prd-to-ux/2026-12-18-dawr/stitch/components.csv).

| Primitive | Spec |
| --- | --- |
| **Paper Pass** | A full-width `pass` card with 24 dp corners. Venue (`bodySm`, muted) and Queue (`headlineLg`) sit above a Ticket-status chip, then the 76 sp coral identifier, then the position (`labelLg`). Half-circle cutouts on both sides meet a dashed `passDivider` perforation. Below it, "people ahead" and "approximate minutes" sit in two equal columns with icons. Queue status stays outside the pass. When Called, keep the number anchored and lead with the desk instruction and the grace ring. Pause replaces the estimate. |
| **Status badge / ribbon** | Always an icon plus a localized word: Open, Paused, Draining, Closed, Waiting, Called, Missed. Use the success/warning/destructive pairs, a neutral style for Waiting and coral with `onPrimary` for Called. Never rely on color alone. |
| **Buttons** | Primary: coral fill, `onPrimary` label, pressed `#E31C5F` with a white label. Secondary: white fill with an outline and `onSurface` label. Destructive: `destructive` outline or text, kept apart from the primary action. All at least 48 dp tall, 16 dp radius, `labelLg`. |
| **Code entry (C3)** | One LTR field for the six-character code, with Paste and inline validation. |
| **Grace ring (C2)** | A ring plus the remaining time as text (e.g. 01:30). At large text it becomes a labeled progress bar. Wrap it in `Semantics(label, value, liveRegion)` and announce the call once, not every second. |
| **Offline banner (C4)** | Persistent while offline. Shows last-synced information. Mutating actions are disabled and never replayed on reconnect. |
| **Action dock** | The Staff primary action (Call Next, Start Serving, Complete) stays fixed above the waiting rows. Mark Absent and Close Queue sit apart. Leave scroll room so the last row clears the dock and system navigation. |
| **Confirm sheet (C6)** | A bottom sheet stating the consequences before confirmation. Drain and cancel are two separate outcome cards, with cancel in red. |
| **Star rating (C7)** | A radiogroup of 48 dp stars in `star` gold with "N/5" text. Editable until submission. Private to Admins. |
| **Hourly bars (C8)** | 24 Cairo-time hours, zeros included. Tap and focus expose the hour and its count. |
| **States** | Skeleton: `aria-busy`-style semantics plus a text label, never placeholder numbers. Inline retry: the error stays in place, filters stay visible, no stale figures. Empty state: guidance plus the one valid next action. No activity is distinct from a failed read. |

## 10. Navigation

- **Customer** (DS.01): a bottom `NavigationBar` with Home / الرئيسية, History / السجل and Account / حسابي. The selected tab has a coral top marker, a filled icon and a dark label, so it is recognizable without color. Detail screens hide the bar.
- **Admin** (DS.02): four tabs: Overview / نظرة عامة, Team, Analytics and Reviews. Stitch labels the Admin Arabic tab الرئيسية and the Customer English tab Profile; use the labels here.
- **Staff**: no tab bar. A Queue switcher and a labeled Settings button instead. Admin tabs never appear for Staff.
- **Settings** (DS.03): Language and Appearance (System / النظام, Light / فاتح, Dark / داكن) as radiogroups, Privacy, Sign out, and a separated destructive Delete account. Changing either applies immediately without signing out.
- Back arrows mirror in RTL. Large headings may condense on scroll but keep the current screen or Queue name.

## 11. Bilingual and RTL

- Arabic RTL and English LTR. Use the OS locale on first launch. Language is switchable on Welcome and in Settings without signing out.
- Mirror layout, alignment, reading order, navigation and directional icons. Keep the brand mark and Latin identifiers unmirrored.
- Isolate identifiers (A-014, six-character codes, timers) in LTR inside Arabic text. They always use Latin digits.
- **Every other number in Arabic uses Arabic-Indic digits**, for all roles: positions, people ahead, minutes, desk and report totals, star counts and dates. For example ترتيبك ٤, حوالي ٩ دقائق and ٤ نجوم. Format every number through one shared locale-aware formatter, and cover it with a test that expects Arabic-Indic output, because default `ar` digit settings differ between packages. Stitch's Staff and Admin Arabic screens show Latin counts; follow this rule instead.
- Arabic dates use Arabic month names and Arabic-Indic digits in RTL order, e.g. "١٨ ديسمبر".
- Long venue, Queue, walk-in and comment text wraps rather than truncates, and the full text reaches TalkBack.

## 12. Accessibility

- **Contrast:** WCAG AA for text. Non-text 3:1 for icons, markers and control boundaries. Every value above has been measured; see the [contrast table](prd-to-ux/2026-12-18-dawr/stitch/ACCESSIBILITY.md#contrast-table).
- **Control boundaries** use `controlOutline`, never `divider` (`#DDDDDD` measures 1.36:1).
- **Focus:** one treatment for every role, set in the theme: a 3 dp `#222222` ring, offset 2 dp with a white gap, inverted on charcoal or coral. Focus and selection stay visually distinct.
- **Large text:** at 200% the Ticket number stays on one line, titles and instructions wrap, counts reflow into a 2 × 2 grid and content scrolls under a pinned dock.
- **Live regions:** status changes announce once with text. Errors use alert semantics.
- **Both themes:** check every screen in light and dark, in Arabic RTL and English LTR, and at large text. Widget tests cover each combination the screen's ticket touches: they pump the screen and assert the key widgets, semantics and the absence of overflow, not pixel images.

## 13. Open decisions

None. Record new ones here and settle each before the ticket that depends on it.

Decided on 2026-12-20:

- **Arabic numerals:** Arabic-Indic digits for every count, duration and date in all roles; Latin only for identifiers, codes and timers (§11).
- **Tab labels:** Account / حسابي for Customers and Overview / نظرة عامة for Admins (§10).
- **Dark mode:** every screen in v1, following the phone by default with a System / Light / Dark switch in Settings (§3, §10).
- **Logo:** Logo B line art. Coral tile with charcoal art for the launcher and launch screen (on white, or `#121212` in dark); coral line art without a tile inside the app (§2).

## 14. Using Stitch screens during implementation

- Find a screen's IDs in [`coverage.csv`](prd-to-ux/2026-12-18-dawr/stitch/coverage.csv) by requirement (R-xx), state and locale.
- The full export is committed under [`stitch/html/`](prd-to-ux/2026-12-18-dawr/stitch/html/), one `<screen>_<en|ar|bi>.html` file per screen. [`html-index.csv`](prd-to-ux/2026-12-18-dawr/stitch/html-index.csv) maps each file to its Stitch node ID, R-IDs and coverage screen and state. The 12 `DS / S18` rows are dark, focus and large-text references with no coverage row.
- Each screen's HTML costs about 5k tokens. Read only the files your ticket needs. Open one in a browser to see it rendered. The page loads Tailwind from a CDN, so it needs a network connection.
- Treat the HTML as a visual reference. Build from the tokens and primitives here, never from its Tailwind classes or pixel offsets.
- Verify every screen in Arabic RTL, English LTR and large text (TR-18, TR-19).
