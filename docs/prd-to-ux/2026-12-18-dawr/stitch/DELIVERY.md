# Dawr (دور) · Stitch Final Audit & Delivery

> **Project link:** [Dawr — Android Application](https://stitch.withgoogle.com/projects/1284549026810508285) (`projects/1284549026810508285`, canonical V2 URL `https://stitch.google.com/projects/1284549026810508285`)
> **Audit date:** 2026-12-20 · **Session:** 20 (Final audit and delivery)
> **Scope honesty:** Every screen in this project is a static `390 × 884` `MOBILE` HTML/CSS design. **Nothing in this delivery proves implemented Flutter code, Riverpod state, GoRouter navigation, Firebase Callable transactions, Firestore Access Rules, FCM push delivery, interactive prototype playback, live timers, offline locks, TalkBack, or Android device performance.** Those remain untested until built and verified on Android.

---

## 1. Executive Inventory & Coverage Summary

Unique Stitch screen counts are reported separately from requirement coverage rows and component studies because one verified screen may satisfy multiple expectations (reuse), and complex states split across multiple screens.

| Metric | Verified | Total | Notes |
| --- | ---: | ---: | --- |
| **Live Stitch `MOBILE` screens (`390 × 884`)** | **651** | **651** | `639` coverage screens + `12` Session 18 DS accessibility/dark reference screens (`0` missing, `0` orphaned) |
| **Unique screens by language** | **326 EN / 326 AR** | **651 unique** | `326 EN + 326 AR − 1 shared bilingual` (`Install Bilingual`, `node_17164131337273846533`) = `651` |
| **Coverage rows (`coverage.csv`)** | **456** | **456** | `228/228` English + `228/228` Arabic across `22` features (`R-01`–`R-22`), `38` briefs, `228` source prompt headings |
| **Component studies (`components.csv`)** | **186** | **186** | `171/171` feature studies (`D01`–`D22`) + `15/15` shared patterns (`DS.01`–`DS.15`), exact match to `round-3-components.md` |
| **Motion & interaction specs** | **13** | **13** | `M1`–`M5` and `C1`–`C8` mapped to static start/settled EN & AR IDs + reduced-motion end states (**playback untested**) |
| **Bilingual PRD user journeys (`FLOWS.md`)** | **6** | **6** | Flows 1–6 traced end-to-end in EN & AR with happy paths, guards, races, errors, and back paths (**prototype untested**) |
| **Stitch `DESIGN_SYSTEM` document** | **1** | **1** | `node_1575235497603977428` (`uploads/design-node_1575235497603977428.md`), synced byte-for-byte with local [DESIGN.md](DESIGN.md) in Session 20 |
| **Other live canvas nodes** | — | **9 `TEXT`** | Prompt note cards left from earlier composer runs (non-screen; preserved per no-delete rule) |
| **Open Stitch canvas comments** | **0** | **0** | `comment_list_threads(filter="ALL")` returned `0` active and `0` resolved threads |

### Role & Language Distribution (651 Unique Screens)

| Role group | State rows | English IDs | Arabic IDs | Shared bilingual | Unique screens |
| --- | ---: | ---: | ---: | ---: | ---: |
| Shared, Onboarding & Account | 49 | 49 | 49 | 1 | **97** |
| Customer | 100 | 100 | 100 | 0 | **200** |
| Staff & Live Service Desk | 76 | 76 | 76 | 0 | **152** |
| Organization Admin | 101 | 101 | 101 | 0 | **202** |
| **Total** | **326** | **326** | **326** | **1** | **651** |

### Live Stitch Project Metadata (Verified via `StitchMCP` on 2026-12-20)

- **Project ID / Name:** `projects/1284549026810508285` (`Dawr  -Android Application`, `DESIGN_V2`)
- **Account Role:** `OWNER` (verified via `StitchMCP` `project_get`; note that the legacy `stitch` MCP endpoint returned `Unauthorized`, while the connected `StitchMCP` V2 endpoint succeeded for `project_get`, `canvas_list`, `file_get`, `file_save`, and `comment_list_threads`)
- **Canvas Node Totals (`canvas_list`, `nextPageToken: null`):** `661` total nodes (`651` `SCREEN` at `390 × 884`, `1` `DESIGN_SYSTEM`, `9` `TEXT`)
- **Visibility / Sharing Notice:** Live `project_get` reports `visibility: PUBLIC` and `sharingSettings: {"accessType": "ANYONE", "generalAccessRole": "READER"}` (whereas Session 01 originally recorded the project as private). Sharing settings were **not** modified per [RUNBOOK.md](RUNBOOK.md); the owner should confirm in the Stitch web UI whether public read-only access is intended.
- **Separate Legacy System Registry:** Legacy `list_design_systems` remained empty throughout Sessions 01–19; the canonical design system on the V2 project is canvas node `node_1575235497603977428` backed by `uploads/design-node_1575235497603977428.md`.

---

## 2. Design System & Source References

### Approved Visual Direction & Tokens

- **Identity:** **Logo B — Ticket د** (`36 × 24` coral `#FF385C` rounded ticket with 3.5-unit side notches and upright `#121212` Alexandria `700` `د`, `dir="ltr"` in both locales; ship as a vector path in Flutter so it does not rely on live font rendering; final lettering artwork remains open per [03-design-direction.md](../03-design-direction.md)).
- **Hero Surface:** **Ticket 1 — Paper Pass** (`#181818` light-mode charcoal pass with `24 dp` corners, `#FF385C` `76 sp` LTR coral Ticket number anchored across states, dashed perforation + side cutouts, equal paired columns for people ahead and approximate wait; `#222222` pass with `#3A3A3A` outline in dark mode).
- **Typography:** **Type T1** — `Plus Jakarta Sans` (English LTR, line height `1.45`) and `Alexandria` (Arabic RTL, line height `1.6`), tabular numerals for timers, explicit LTR isolation for Ticket numbers (`A-014`), 6-char Queue codes (`K7DM3A`), 8-char Staff invite codes (`W4K9R2NP`), and emails.
- **Google Sign-In Button (User-Approved Override):** Black (`#000000`) button, white (`#FFFFFF`) text, multicolor Google `G` (`10 px` gap, leading left in EN and right in AR, `Google` kept LTR, `0.38` opacity when disabled during `Sign Pending`). Apple Sign-In is excluded from v1 Android.
- **Light & Dark AA Contrast Tokens (Verified in [ACCESSIBILITY.md](ACCESSIBILITY.md)):**
  - Light canvas `#FFFFFF`, grouping `#F7F7F7`, headings/body `#222222` (`15.91:1`), secondary `#606060` (`6.29:1` on white / `5.87:1` on `#F7F7F7`), decorative dividers `#DDDDDD` (`1.36:1` — **never** use as the sole boundary of inputs, radios, checkboxes, or outlined buttons; use `#606060` or `#767676`).
  - Coral `#FF385C` with `#121212` ink (`5.33:1` AA; **never** `#FFFFFF` on `#FF385C` which is `3.52:1`); pressed `#E31C5F` with `#FFFFFF` (`4.57:1` AA); `#FF385C` on `#181818` Paper Pass (`5.05:1` AA).
  - Light statuses (icon + localized word): Open/Confirmed `#116747` on `#E8F7EF` (`6.21:1`), Warning `#854600` on `#FFF4DB` (`6.69:1`), Destructive `#AC2334` on `#FFFFFF` (`6.90:1`), Rating stars `#C27803` on `#FFFFFF` (`3.51:1` non-text, always paired with `N/5`).
  - Dark mode (`ThemeMode.system`): Canvas `#121212`, layers/Paper Pass `#222222` (`#3A3A3A` pass outline), text `#F5F5F5` (`17.18:1`) / `#B3B3B3` (`8.93:1` on `#121212`, `7.59:1` on `#222222`), dark control outlines `#6E6E6E` (`3.67:1`), dark status pairs `#7FD8A8` on `#0F2E22` (`8.57:1`), `#FFC266` on `#33260A` (`9.25:1`), `#FF8A95` on `#121212` (`8.32:1`). **Never reuse light-mode status colors on dark** (`~2.7:1` fail).

### Canonical Project Artifacts

| Artifact | Purpose |
| --- | --- |
| [stitch/DESIGN.md](DESIGN.md) | Final Android Paper Pass design system (synced byte-for-byte to live Stitch `node_1575235497603977428` in Session 20) |
| [stitch/coverage.csv](coverage.csv) | 456/456 verified requirement × screen × state × locale rows (`639` unique coverage screens) |
| [stitch/components.csv](components.csv) | 186/186 verified Round 3 studies (`D01`–`D22` + `DS.01`–`DS.15`, including `12` Session 18 DS screens) |
| [stitch/ACCESSIBILITY.md](ACCESSIBILITY.md) | Session 18 audit: `DS.01`–`DS.15`, WCAG 2.2 contrast table, Ticket `د` audit, open risks, Android device checks |
| [stitch/FLOWS.md](FLOWS.md) | Session 19 audit: 6 bilingual PRD journeys, `SR-01`–`SR-06` reconciliations, `M1`–`M5` & `C1`–`C8` specs, manual prototype map |
| [stitch/HANDOFF.md](HANDOFF.md) | Chronological audit log of Sessions 01–20 + pre-Session 20 remediation |
| [01-prd.md](../01-prd.md) & [docs/PRD.md](../../../PRD.md) | Product requirements (`R-01`–`R-22`, `NFR-01`–`NFR-12`) and six PRD flows |
| [01b-ux-philosophy.md](../01b-ux-philosophy.md) | Approved Hybrid UX philosophy (Ticket First + Live Dashboard + Guided Onboarding) |
| [02-features-and-states.md](../02-features-and-states.md) | 38 screen briefs across 22 features |
| [03-design-direction.md](../03-design-direction.md) | Selected direction (Logo B, Ticket 1, T1, `M1`–`M5`, `C1`–`C8`, Round 3) |
| [round-2-sources.md](../round-2-sources.md) | Flutter widget & interaction specifications for `C1`–`C8` |
| [round-3-components.md](../round-3-components.md) | Approved 186 component study definitions (`171` feature + `15` `DS`) |
| [04-screen-prompts.md](../04-screen-prompts.md) | Index to all 22 source prompt files (`228` self-contained `screen — state` prompts) |
| [docs/DESIGN.md](../../../DESIGN.md) | Original visual inspiration guide (preserved untouched; Dawr excludes travel copy, third-party marks except Google button, and iOS chrome) |
| [docs/ARCHITECTURE.md](../../../ARCHITECTURE.md), [docs/API.md](../../../API.md), [docs/DATABASE.md](../../../DATABASE.md), [docs/SECURITY.md](../../../SECURITY.md), [docs/TRD.md](../../../TRD.md) | Authoritative engineering contracts (`AD-05`, `AD-11`, `AD-15`, `API-01`–`API-31`, `DB-01`–`DB-12`, `SC-*`, `TR-06`, `TR-12`, `TR-15`, `TR-18`, `TR-19`) |

---

## 3. Session 20 Final Audit & Visual QA

### Automated & Live Verification Run on 2026-12-20

1. **Source Prompt Parity:** Parsed all `22` files under `04-screen-prompts/*.md` → found exactly `228` unique `screen — state` headings. Verified `1:1` exact match against `coverage.csv` (`456` rows = `228` EN + `228` AR, `0` duplicates, `0` missing headings, `0` empty IDs/evidence, `456/456` `verified`).
2. **Component Study Parity:** Parsed `round-3-components.md` → found exactly `186` unique study IDs (`D01.01`–`D22.08` + `DS.01`–`DS.15`). Verified `1:1` exact match against `components.csv` (`186/186` `verified`, `0` missing, `0` duplicates).
3. **Live Inventory & Cross-Document Parity:** Reconciled live `canvas_list` (`651` `SCREEN` nodes, all `390 × 884`) against `coverage.csv` (`639` unique IDs), `components.csv` (`12` DS-only IDs), `HANDOFF.md` (`651` screens + `1` `DESIGN_SYSTEM` = `652` node IDs), `FLOWS.md` (`641` screens + `1` `DESIGN_SYSTEM` = `642` node IDs; the `10` remaining screens are Session 18 dark/focus/large-desk DS references indexed in `ACCESSIBILITY.md`), and `ACCESSIBILITY.md` (`88` node IDs). Result: **`0` missing, `0` orphaned, `0` invalid IDs, `0` EN/AR locale swaps**.
4. **Live HTML Spot-Audit (`64` Screens Fetched via `StitchMCP` `file_get`):** Verified live HTML across all `18` pre-Session 20 remediated screens, all `12` Session 18 DS screens, the `R-09` Waiting reference pair, `Install Bilingual`, and representative `M1`–`M5`, `C1`–`C8`, and role hub screens (`64` total):
   - **Direction & Fonts (`64/64` pass):** All AR exports declare `dir="rtl"` and load `Alexandria`; all EN exports declare LTR and load `Plus Jakarta Sans`.
   - **Pre-Session 20 Fixes Confirmed Live (`18/18` pass):**
     - `Sign Pending` EN/AR (`node_10450263125925045038` / `node_9550403971452214328`): `disabled` Google button renders with `0.38` opacity lock.
     - `SR-01` `Feedback Inbox` EN/AR (`node_8950962010371505871` / `node_7682012926930352159`): 4-tab Admin `<nav>` with `aria-current="page"` and `Settings` gear present; Arabic dates use `ديسمبر`.
     - `SR-02` `Staff Assigned` EN/AR (`node_9298783534872535449` / `node_8688730576315259598`): `Share / save poster` / `مشاركة أو حفظ الملصق` button present; zero visible Admin-only `Save QR image` or `Replace codes` controls.
     - Session 08 Arabic months (`13` AR Review/Feedback screens): `0` occurrences of English `Dec`; `22` occurrences of `ديسمبر`.
   - **Content Hygiene (`64/64` pass):** Zero Apple Sign-In controls and zero Airbnb/travel copy in visible HTML.
5. **Inconsistency Resolved in Session 20 (`DESIGN.md` Live Sync):** Live `uploads/design-node_1575235497603977428.md` was missing the approved Google button specification from local `stitch/DESIGN.md`, and neither copy explicitly documented the Session 18 dark-mode status pairs (`#7FD8A8`/`#0F2E22`, `#FFC266`/`#33260A`, `#FF8A95`) or `#606060`/`#767676` interactive boundary rule. Updated local [DESIGN.md](DESIGN.md) and synced it in place to `uploads/design-node_1575235497603977428.md` via `StitchMCP` `file_save` (`0` credits used, `node_1575235497603977428` preserved, etag `"5b089c74bd5cbf02f9f594693bbc6de43e52212f28fa35e80ecf6bd8fe8fd2bc"`). Re-fetched via `file_get` and `project_get` to confirm byte-for-byte parity and `651` screens unchanged.

### Known Static-Design Caveats (Documented — No Further Stitch Generation Required)

- **Only 2 dark-mode screen pairs exist** (`Dark Ticket`, `Dark Desk`); the remaining `324` state rows are light-only. Derive all dark Flutter screens from the verified dark token table in `DESIGN.md` / `ACCESSIBILITY.md`.
- **Interactive border contrast (`#DDDDDD`):** Fixed to `#606060` on `Settings Saved` and `Staff Assigned`; older sign-in, venue, Queue, and invite exports still show `#DDDDDD` borders. Enforce `#606060`–`#767676` globally in Flutter `InputDecorationTheme` / `RadioTheme` / `OutlinedButtonTheme`.
- **Undersized visual targets (`18–44 px`)** on sign-in links/language pills and Analytics filter chips (`32–36 px`). Enforce `48 × 48 dp` minimum hit targets via `MaterialTapTargetSize.padded` in Flutter.
- **Provider focus rings:** Standardized in `Focus Desk` and `Focus Home` (`3 dp` `#222222` ring, `2 dp` offset); apply globally via Flutter `ThemeData` rather than copying older provider exports that omit `focus-visible`.
- **Session 08 Reviews sub-views** (`Expanded`, `Queue`, `Rating`, `Filtered`, `Empty`, `None`, `Loading`, `Error`, `Access`) retain the pre-DS.02 back-arrow shell; reuse the repaired `Feedback Inbox` (`SR-01`) 4-tab Admin scaffold for top-level Reviews in Flutter.
- **Copy / typography alignment notes:** Align Customer `Profile` / `حسابي` and Admin `Overview` / `الرئيسية` (or `نظرة عامة`) in Flutter ARB localization files; pick one consistent Arabic numeral policy for operational counts (Customer screens use Arabic-Indic digits `٤`, while standard desk/report AR screens use Latin digits `5, 13`; identifiers and timers stay Latin LTR everywhere).
- **Layout / canvas notes:** `Session Closed` has extra vertical whitespace above its card; the 5th waiting row in `Session Open AR` and `Session Paused` falls below `884 px` (requires normal scrolling); standard desk rows and Admin Queue names truncate long labels (wrap to 2 lines in Flutter per `DS.12`); `54` canvas cards have empty Stitch UI titles (all have clean `sourceUri` filenames); `9` non-screen `TEXT` prompt cards remain on the canvas.

---

## 4. Remaining Prototype & Real Android Checks (Untested)

### Interactive Prototype Status — Untested

Stitch MCP (`StitchMCP` and legacy `stitch`) exposes **no** API to create, inspect, or play interactive prototype links. All `26` manual prototype connection blocks in [FLOWS.md](FLOWS.md#manual-prototype-connections-untested) (`P-C01`–`P-C12` Customer, `P-A01`–`P-A07` Admin, `P-S01`–`P-S07` Staff) remain **untested**. If an interactive click-through demo is desired before engineering, wire those exact EN and AR pairs manually in Stitch or Figma.

### Real Android Build & Device Verification Checklist

Complete every check below on an Android 8.0+ (`minSdk 26`) debug/release APK (360 dp-wide phone + emulator):

1. **TalkBack (Arabic RTL & English LTR):** Reading order right-to-left in Arabic; Ticket number spelled cleanly (`A-014` as “A zero one four”); single brand announcement (avoid double SVG + wrapper announcement); `Semantics(label:, value:, liveRegion:)` on the `C2` grace ring announcing calls **once** (not every second); `C1` single-phrase count announcements; `C5` focus stability when rows insert/remove; `C8` `CustomPainter.semanticsBuilder` traversing all 24 Cairo hours including zeros.
2. **Switch Access & Hardware Keyboard:** Consistent `3 dp` focus ring (`Focus Desk` / `Focus Home`) across every role; focus trap and Back restoration on confirmation sheets (`C6`, Leave, Archive, Delete).
3. **Typography & Scaling (`TR-19`):** Test OS font scale `100%`, `130%`, `200%` and Display Size Large on `360 dp` width. Replace static HTML offsets (e.g. `pt-[140px]`) with intrinsic scrollable layouts. Confirm Ticket number stays single-line, `C2` swaps to a labeled progress bar at `200%`, counts reflow `2×2`, primary operator dock pins with `16 dp` clearance, and walk-in/venue names wrap without clipping.
4. **Live Bilingual Switch (`TR-18`):** Toggle Arabic ↔ English on Welcome and Settings without losing auth, draft forms, or active Tickets; verify mirrored `GoRouter` transitions, system Back gestures, and subsequent FCM notification language (`≤5 s` target).
5. **Reduced Motion (`MediaQuery.disableAnimationsOf`):** Verify `M1`–`M5`, `C1`, `C2`, `C5`, and `DS.04` skeletons render immediate settled frames (no bell swing, no scan sweep, no pass lift, no checkmark stroke, no pulse/spin).
6. **Dark Mode (`ThemeMode.system`):** Verify all screens render using the dark token set (no inverted light status colors) and inspect outdoor legibility of the `#222222` Paper Pass (`#3A3A3A` outline).
7. **System Insets & IME:** Gesture vs. 3-button navigation bars, display cutouts, and soft-keyboard clearance for `C3` 6-char code, 8-char Staff invite, walk-in label, review comment, and `DELETE` confirmation inputs.
8. **Touch Targets & Color Vision:** Run Android Accessibility Scanner on a debug APK (`≥48 × 48 dp` on all controls); verify deuteranopia/protanopia distinguishability of status chips and destructive actions.
9. **QR Camera, Poster Print & Storage:** Validate `M2` camera lifecycle stop on capture/error/background/Back; verify `C3` clipboard paste, case normalization, and `0/O/1/I/L` rejection; test `RepaintBoundary` PNG/PDF (A4) export (`AD-15`), physical print scanability & quiet zone, and Android scoped-storage / share-intent cancellation reporting.
10. **Live Backend, Offline & Timing Contracts (`TR-06`, `NFR-02`, `EV-01`, `EV-02`):** Verify `≤2 s` Firestore snapshot updates (`95%`), `≤3 s` 4G Join, server-driven `EV-01` Auto-Skip & 4-hour auto-closure, `EV-02` `00:00 Africa/Cairo` daily reset, `TR-06` offline mutation locks across open dialogs with **zero Callable replay on reconnect**, race guards (`active_slot_occupied`, `ticket_already_serving`, `serving_ticket_active`, `queues_not_closed`, `org_must_be_deleted`), and `API-31` startup maintenance/min-APK gate.

---

## 5. Flutter Implementation Handoff

Build `app/` against Riverpod repository interfaces and stateful in-memory fakes first (Tracks `3.1`–`3.3` in [docs/IMPLEMENTATION_GUIDE.md](../../../IMPLEMENTATION_GUIDE.md)), keeping domain logic free of Flutter UI and Firebase imports (`AD-11`), then bind FlutterFire behind those interfaces in Track `4.1` with offline Firestore writes disabled (`TR-06`).

### Required Cross-Surface Convergence (`SR-01`–`SR-06`)

| ID | Status | Implementation directive for Flutter |
| --- | --- | --- |
| **SR-01** | Fixed on `Feedback Inbox` EN/AR in Stitch | Use one 4-tab Admin `NavigationBar` (`Overview \| Team \| Analytics \| Reviews`) + `Settings` gear scaffold across **all** top-level Reviews states (`Inbox`, `Filtered`, `Empty`, `None`, `Loading`, `Error`, `Access`). |
| **SR-02** | Fixed on `Staff Assigned` EN/AR in Stitch | Keep the outlined `48 dp` `Share / save poster` button on each assigned Queue card in `Staff Assigned` (optional secondary entry in desk header overflow). Never expose Admin-only `Save QR image` or `Replace codes` to Staff. |
| **SR-03** | **Flutter convergence required** | Build **one** unified `Live Queue` desk widget combining: (1) Header switcher + status chip + `Settings` gear (+ Back for Admin); (2) Session 15 `Today` strip (`Waiting \| Served \| Missed \| Canceled` per `R-19`, keeping `Walk-in` row badges); (3) Session 14 `Session` card (`Start` / `Pause` / `Resume` / `Close queue…`); (4) Session 13 fixed active-visitor card + primary dock + `Add walk-in`; (5) Session 14/15 `Waiting \| Missed` tabs. |
| **SR-04** | **Flutter navigation required** | On `Admin Overview`, distinguish `Open desk` from Queue management (`Queue Directory`: `Settings`, `Codes & Poster`, `Archive`) via per-row actions or a Queue hub sheet. Add an explicit leading Back arrow on `Live Queue` returning Admins to `Admin Overview` (and Staff to `Staff Assigned`). |
| **SR-05** | **Flutter role separation required** | Keep the 3-tab Customer `NavigationBar` (`Home \| History \| Profile`) on Customer top-level Settings; **never** render the Customer `A-014` pass preview for Staff or Admins; expose a direct `Delete organization` entry for Admins in `Settings` / `Edit venue` in addition to the `Account Owner` guard on `Delete account`. |
| **SR-06** | **Flutter contract states required** | (a) Preserve `Last synced` timestamp across `C4` `Saved → Checking → Failed` banners until fresh authorized data arrives. (b) Gate app launch on `API-31` (`fetchStartupConfig`: maintenance banner / minimum APK build). (c) Render inline `TR-15` `rate_limited` (`retryAfterSeconds`) countdown + disabled submit on `Code Ready`, `Join Preview`, and `Redeem Ready`. |

### Open Product-Math Confirmation Before Implementing Analytics (`R-19`)

- In Session 15 (`Report Math`), `Completion Rate` uses `120 ÷ (120 + 3 missed + 2 canceled) = 96%` (excluding `6` automatic closures), and `Missed Rate` uses the same `125` eligible outcomes (`3 ÷ 125 = 2.4%`). Because `R-19` leaves the missed-rate denominator implicit, confirm that denominator against `docs/API.md` / `docs/DATABASE.md` before coding Analytics aggregation.

### Flutter Implementation Mapping

- **Theme & Brand (`core/theme/`):** Encode `stitch/DESIGN.md` light + dark `ColorScheme` and `ThemeExtension` tokens, `Plus Jakarta Sans` + `Alexandria` typography, `48 dp` `MaterialTapTargetSize.padded`, `#606060`/`#767676` control borders, global `3 dp` focus indicator, and vector `Ticket د` widget.
- **Routing & Guards (`core/router/`):** `GoRouter` enforcing `API-31` startup gate, immutable Auth custom-claim `role` (`AD-05`), verified provider email gate (`SC-01`), live Organization membership & Staff assignment checks, and zero-leak fallback screens (`Home Access`, `Ticket Access`, `Desk Access`, `Desk Revoked`, `Report Access`, `Feedback Access`, `Visit Expired`).
- **Shared Widgets (`core/widgets/`):** Implement `PaperPass`, `StatusChip` (`DS.09`), `OfflineBanner` (`C4`), `GraceCountdown` (`C2` ring → `200%` linear bar), `AnimatedCountText` (`C1`), `SixCharCodeField` (`C3`), `CloseQueueSheet` (`C6`), `StarRatingGroup` (`C7`), `CairoHourlyChart` (`C8`), and reduced-motion-aware `ContentSkeleton` (`DS.04`).
- **Public Static Fallback (`hosting/`):** Match `Install Bilingual` (`node_17164131337273846533`) as a pure static HTML/CSS `/q/*` page with zero scripts, zero tracking, and zero browser-side Queue actions.

---

## 6. Complete Screen ID Index (Grouped by Role & Language)

Every live Stitch screen in project `1284549026810508285` (`651/651`, all `390 × 884` `MOBILE`) is indexed below using durable Stitch node IDs (no temporary download URLs).

### Shared, Onboarding & Account

Pre-role authentication (`R-01`), shared language & account settings (`R-22`), shared provider routing (`R-03`), personal account deletion (`R-02`), and the static bilingual `/q/*` installation fallback (`R-08`).

| Screen state | Scope (Session) | English (LTR) | Arabic (RTL) |
| --- | --- | --- | --- |
| Role Customer | R-01 (S04) | `node_14498596062187997324` | `node_1551471357967001389` |
| Role Open | R-01 (S04) | `node_3216734021811665479` | `node_15680373753529340578` |
| Welcome | R-01, R-22 (S04) | `node_12188314714644620696` | `node_14813883690817153462` |
| Launch Turn | R-01 (S04) | `node_16014733039510622171` | `node_640911210968640223` |
| Session Check | R-01 (S04) | `node_15976832467162781892` | `node_10249209763585854276` |
| Session Error | R-01 (S04) | `node_4481935440606847196` | `node_5198851520775405160` |
| Invite Guard | R-01, R-04 (S04) | `node_5566729675135691339` | `node_8423763360181294695` |
| Privacy | R-01 (S04) | `node_17333743938415468361` | `node_5660973862511171345` |
| Register Ready | R-01 (S04) | `node_12486191493199800238` | `node_15339235574797983290` |
| Register Invalid | R-01 (S04) | `node_18385659168106775916` | `node_17936437801731544193` |
| Sign In | R-01 (S04) | `node_3790584953283985056` | `node_9047128967215427778` |
| Sign Pending | R-01 (S04) | `node_10450263125925045038` | `node_9550403971452214328` |
| Sign Failed | R-01 (S04) | `node_12025140072869974606` | `node_3556475287990700470` |
| Verify Provider | R-01 (S04) | `node_12645526604321393738` | `node_1925132126387408388` |
| Name Ready | R-01 (S04) | `node_6272616931703685690` | `node_14035382483892891193` |
| Name Missing | R-01 (S04) | `node_17054850971924130447` | `node_10490540652834974971` |
| Google Pending | R-01 (S04) | `node_15651340930362754259` | `node_16439880595408244088` |
| Google Failed | R-01 (S04) | `node_3093850069001012828` | `node_16552235820875189338` |
| Google Declined | R-01 (S04) | `node_4906536476502933524` | `node_14491961147692977819` |
| Google Canceled | R-01 (S04) | `node_1253389592791723199` | `node_640311497160357710` |
| Reset Inbox | R-01 (S04) | `node_13346462462826412924` | `node_3405016594529528234` |
| Reset Ready | R-01 (S04) | `node_10120259051849865005` | `node_14077929228967815056` |
| Reset Empty | R-01 (S04) | `node_10859055788901542903` | `node_8347493251014305065` |
| Reset Pending | R-01 (S04) | `node_2829854921978147109` | `node_16129651128390912505` |
| Reset Invalid | R-01 (S04) | `node_13250856372251394839` | `node_12417369654401538296` |
| Reset Failed | R-01 (S04) | `node_16921637089755849902` | `node_15525298103547284875` |
| Reset Offline | R-01 (S04) | `node_7976457640623360817` | `node_13549132987626634835` |
| Settings Saved | R-22 (S05) | `node_9968741232073033938` | `node_9054685805064123550` |
| Settings Default | R-22 (S05) | `node_4762518508735899484` | `node_12205448847904642316` |
| Settings Applying | R-22 (S05) | `node_9061683542043352475` | `node_13127284505170742229` |
| Settings Retry | R-22 (S05) | `node_6158943816714889732` | `node_10025392341423595257` |
| Settings Locked | R-22 (S05) | `node_3183495701173723005` | `node_1831148092780872823` |
| Language Resolving | R-22 (S05) | `node_14331601926997417082` | `node_1667609544804239416` |
| Language Recovery | R-22 (S05) | `node_16838929712802268683` | `node_10412474436651636323` |
| Install Bilingual *(bilingual shared)* | R-08 (S06) | `node_17164131337273846533` | `node_17164131337273846533` *(same screen)* |
| Membership Check | R-03 (S09) | `node_16538569093466329759` | `node_2578531301157677564` |
| Membership Error | R-03 (S09) | `node_8899377652241323801` | `node_3664662977855584911` |
| Customer Redirect | R-03 (S09) | `node_16433176678621026918` | `node_13334469459094031567` |
| Provider Entry | R-03 (S09) | `node_11784849925168899464` | `node_15110428684197334942` |
| Membership Removed | R-03, R-04 (S09) | `node_18123024137951815412` | `node_504373665808926757` |
| Account Ready | R-02 (S17) | `node_14561678867183431518` | `node_5260400132383184420` |
| Account Blank | R-02 (S17) | `node_15955775410654526738` | `node_6450159696876583443` |
| Staff Exit | R-02 (S17) | `node_8735744425796800136` | `node_5751100484186486778` |
| Account Checking | R-02 (S17) | `node_7472206633534669539` | `node_15784792765177792805` |
| Account Pending | R-02 (S17) | `node_6056195687746634790` | `node_9525713793612685582` |
| Account Owner | R-02 (S17) | `node_3476343844181952468` | `node_18418203934037896450` |
| Account Login | R-02 (S17) | `node_12745431026294107073` | `node_1593480822289296112` |
| Account Uncertain | R-02 (S17) | `node_1975066225325774670` | `node_15845755993601153946` |
| Account Receipt | R-02 (S17) | `node_16449986809646960799` | `node_998138765386467779` |

*Subtotal: 49 state rows · 49 EN IDs · 49 AR IDs (1 shared bilingual) · **97 unique Stitch screens**.*
### Customer

Customer Home & Live Ticket (`R-09`), adaptive wait & turn alerts (`R-16`, `R-17`), QR/code joining (`R-08`), leaving & 12-month history (`R-10`, `R-20`), private review submission (`R-21`), offline recovery (`R-18`), mixed-script wrapping (`R-22`), and Customer DS references (`DS.01`, `DS.14`).

| Screen state | Scope (Session) | English (LTR) | Arabic (RTL) |
| --- | --- | --- | --- |
| Live Ticket Waiting | R-08, R-09, R-10, R-16, R-17 (S01) | `node_4191811115442576577` | `node_5814591633340425261` |
| Home Active | R-09 (S02) | `node_369432689314438465` | `node_14520944573501585135` |
| Home Limit | R-09 (S02) | `node_8453018291383060771` | `node_10241910600634615869` |
| Called | R-09, R-10, R-16, R-17 (S02) | `node_2142791749922156733` | `node_12586848495494339406` |
| Recalled | R-09, R-17, R-20 (S02) | `node_11541739999433037312` | `node_8485459892278091045` |
| Serving | R-09, R-10 (S02) | `node_8799825785321872586` | `node_2976595678160483382` |
| Paused | R-09, R-16 (S02) | `node_1016135417622783842` | `node_7900995858443336517` |
| Draining | R-09 (S02) | `node_17406213221224415969` | `node_2176643421255935067` |
| Offline Zero | R-09, R-10, R-18 (S02) | `node_16340331949145836060` | `node_17144914645068481346` |
| Missed | R-09, R-10 (S02) | `node_2343545374552944812` | `node_13700550503708031452` |
| Canceled | R-09 (S02) | `node_16504151386886734238` | `node_9353993711878118393` |
| Completed Eligible | R-09, R-10, R-21 (S02) | `node_1865120268435167789` | `node_13939943868746879068` |
| Completed Plain | R-09, R-10, R-21 (S02) | `node_2201815031636496393` | `node_13464014564958299835` |
| Home Empty | R-09 (S02) | `node_1640517841571688098` | `node_2220502439735518151` |
| Home Loading | R-09 (S02) | `node_17703187771651072274` | `node_11004370766390945966` |
| Home Offline | R-09, R-18 (S02) | `node_14831145504739107453` | `node_2235729801817667991` |
| Home Access | R-09 (S02) | `node_9564929281924718707` | `node_4478164405122084227` |
| Ticket Unavailable | R-09 (S02) | `node_3402846700677997559` | `node_2591098925551372432` |
| Ticket Loading | R-09, R-16, R-17 (S02) | `node_1722255548528111555` | `node_6336530609842548483` |
| Ticket Access | R-09, R-10, R-16, R-17 (S02) | `node_3212465095204113840` | `node_6063836850955478896` |
| Preview Open | R-08, R-16 (S03) | `node_17382311309014382559` | `node_4226087532165673852` |
| Preview Cold | R-16 (S03) | `node_905457153124712319` | `node_1383553144391198847` |
| Preview Zero | R-08, R-16 (S03) | `node_10031018736376600047` | `node_731835288095454082` |
| Preview Paused | R-08, R-16 (S03) | `node_712380170218571045` | `node_479957429135105414` |
| Preview Loading | R-08, R-16 (S03) | `node_14503160455436848016` | `node_16490259836356467026` |
| Preview Error | R-16 (S03) | `node_17059104324214580618` | `node_8171869006357454194` |
| Preview Access | R-16 (S03) | `node_13731148429960274249` | `node_3585133858564619779` |
| Estimate Info | R-16 (S03) | `node_4221870705761404848` | `node_8407723221802019914` |
| Approach | R-16, R-17 (S03) | `node_11549119925659151975` | `node_9772140595028706257` |
| Next Up | R-16 (S03) | `node_16966688223353157223` | `node_15783800550158994056` |
| Estimate Cold | R-16 (S03) | `node_319980874349336628` | `node_10132464598394692354` |
| Estimate Offline | R-16 (S03) | `node_16589646113476953150` | `node_15177870784622449349` |
| Alerts Intro | R-17 (S03) | `node_10822087514642517018` | `node_6314879080191557405` |
| Alerts Pending | R-17 (S03) | `node_6163884553092156875` | `node_15975699490841414601` |
| Alerts Enabled | R-17 (S03) | `node_8043989713093355822` | `node_12677832280870373753` |
| Alerts Failed | R-17 (S03) | `node_15343757084434481009` | `node_10293607066571769545` |
| Alerts Denied | R-17 (S03) | `node_2574006840902889508` | `node_8638656303528511714` |
| Alerts Recheck | R-17 (S03) | `node_6558143907901599217` | `node_3900329245978876394` |
| Call Start | R-17 (S03) | `node_9464504036040925364` | `node_12615550577114793450` |
| Call End | R-17 (S03) | `node_7611018851904772614` | `node_10855196709658225821` |
| Recall Start | R-17 (S03) | `node_2235075925142909094` | `node_18431643775924699003` |
| Recall End | R-17 (S03) | `node_12515056696739549791` | `node_10693319662741507260` |
| Delayed Call | R-17 (S03) | `node_17273439242184118054` | `node_10092532219111602248` |
| Alert Stack | R-17 (S03) | `node_15584826494716567335` | `node_11277339076127442002` |
| Alert Missed | R-17 (S03) | `node_17045693343410415519` | `node_1467983311260773004` |
| Alert Paused | R-17 (S03) | `node_3725768086237122447` | `node_17265747384666196377` |
| Alert Canceled | R-17 (S03) | `node_1586883856084004036` | `node_17453997416013019422` |
| Large Visit | R-22 (S05) | `node_17717470723280972767` | `node_4293554041704355469` |
| Camera Intro | R-08 (S06) | `node_11256968881102752690` | `node_11890569619462247` |
| Camera Opening | R-08 (S06) | `node_17253442740004567826` | `node_2149119019423362934` |
| Scan Active | R-08 (S06) | `node_1298547734791532960` | `node_6998704763886374068` |
| Scan Found | R-08 (S06) | `node_10379399712381990886` | `node_8382901092951875731` |
| Code Ready | R-08 (S06) | `node_13774374267207683799` | `node_9937377763408773032` |
| Code Invalid | R-08 (S06) | `node_3102928402046943719` | `node_7085680065837345346` |
| Camera Denied | R-08 (S06) | `node_13615649479580464324` | `node_2247630551276713682` |
| Scan Invalid | R-08 (S06) | `node_13142855822357955333` | `node_9767586688270125549` |
| Clinic Preview | R-08 (S06) | `node_17006059012863090214` | `node_1135439978188018953` |
| Join Pending | R-08 (S06) | `node_15514729013837291267` | `node_17300868991054655300` |
| Join Uncertain | R-08 (S06) | `node_2795899394069922520` | `node_18073186424296177256` |
| Join Duplicate | R-08 (S06) | `node_1135439978188018085` | `node_7795149789955515446` |
| Reveal Start | R-08 (S06) | `node_15830513411658185464` | `node_14842288397227127348` |
| Join Draining | R-08 (S06) | `node_1292705892249485857` | `node_10043183351099867153` |
| Join Closed | R-08 (S06) | `node_8047027674260658331` | `node_17965602956716353413` |
| Join Full | R-08 (S06) | `node_17273698272749348434` | `node_14103331854479327694` |
| Join Limit | R-08 (S06) | `node_15547374930012790470` | `node_242858134142437566` |
| Join Cooldown | R-08 (S06) | `node_5934256381151335167` | `node_15739584456756021601` |
| Join Offline | R-08 (S06) | `node_8479335475058842121` | `node_11729438465599186325` |
| Join Access | R-08 (S06) | `node_2876974211417655834` | `node_1583444239188271583` |
| Join Race | R-08 (S06) | `node_9552978726067856860` | `node_15164284526316393278` |
| Leave Waiting | R-10 (S07) | `node_12206599780792917652` | `node_15507905418048738762` |
| Leave Called | R-10 (S07) | `node_1231806768710621136` | `node_1624911067924908337` |
| Leave Pending | R-10 (S07) | `node_10971425299632260683` | `node_16524528496383981900` |
| Leave Uncertain | R-10 (S07) | `node_4736665211777771860` | `node_16772531610604432032` |
| Leave Receipt | R-10 (S07) | `node_6497505035943276813` | `node_15280124672287577127` |
| History Visits | R-20, R-21 (S07) | `node_189925759429148514` | `node_949624063529700251` |
| History Older | R-20, R-21 (S07) | `node_10856866721564374943` | `node_6652352664324233576` |
| History Recall | R-20 (S07) | `node_7303816612988310196` | `node_4411130662041910772` |
| History Detail | R-20, R-21 (S07) | `node_17489252332547324414` | `node_9671921271461774329` |
| History Empty | R-20 (S07) | `node_286993517344873893` | `node_15155352995350614112` |
| History Error | R-20 (S07) | `node_14062221600918374107` | `node_12834713259683274080` |
| Leave Race | R-10 (S07) | `node_2031041932451182730` | `node_9240632493411150337` |
| History Loading | R-20 (S07) | `node_2255456638367860890` | `node_2031041932451184422` |
| History Access | R-20 (S07) | `node_6929429018999086215` | `node_10971090521614308859` |
| Review Ready | R-21 (S08) | `node_11129904803889849471` | `node_10218321127588693535` |
| Review Empty | R-21 (S08) | `node_10218321127588695459` | `node_5861319703733410331` |
| Review Check | R-21 (S08) | `node_11955134934924870690` | `node_14133549915491682138` |
| Review Saving | R-21 (S08) | `node_10453461694880929427` | `node_3874481048687805169` |
| Review Invalid | R-21 (S08) | `node_10189106665238519995` | `node_8739081785651189687` |
| Review Uncertain | R-21 (S08) | `node_2383942688848454638` | `node_15406832348635697722` |
| Review Sent | R-21 (S08) | `node_7538099095877722527` | `node_13394951768213281050` |
| Review Expired | R-21 (S08) | `node_4489388602592533982` | `node_3748249051319390723` |
| Review Access | R-21 (S08) | `node_14977957021427550327` | `node_11167602877074907727` |
| Visit Offline | R-18 (S16) | `node_11110418348410677407` | `node_7245485789974131374` |
| Visit Saved | R-18 (S16) | `node_13377144340791601424` | `node_16978865252380180800` |
| Visit Checking | R-18 (S16) | `node_18339747732780687486` | `node_7720987656955323054` |
| Visit Failed | R-18 (S16) | `node_16506173307544874122` | `node_9116161941854866305` |
| Visit Expired | R-18 (S16) | `node_2313716916382851667` | `node_2662608596517979491` |
| Dark Ticket | DS / S18 | `node_13814367630991281617` | `node_4120688640140126550` |
| Large Called | DS / S18 | `node_17269301642373852843` | `node_14783440627738124284` |
| Focus Home | DS / S18 | `node_5853404889512732711` | `node_9901263647025943832` |

*Subtotal: 100 state rows · 100 EN IDs · 100 AR IDs · **200 unique Stitch screens**.*
### Staff & Live Service Desk

Staff workspace & invite redemption (`R-03`, `R-04`), Staff poster export (`R-07`), walk-ins, serving & prolonged service (`R-11`–`R-13`), session controls & same-session recall (`R-14`, `R-15`), Staff daily counts (`R-19`), desk offline recovery (`R-18`), and Desk DS references (`DS.10`, `DS.14`). Organization Admins also operate this Live Service Desk for any Queue in their venue.

| Screen state | Scope (Session) | English (LTR) | Arabic (RTL) |
| --- | --- | --- | --- |
| Staff Assigned | R-03, R-04 (S09) | `node_9298783534872535449` | `node_8688730576315259598` |
| Venue Restricted | R-03 (S09) | `node_9648421085422782989` | `node_17777842461533923406` |
| Redeem Empty | R-04 (S10) | `node_16928235431289729317` | `node_17689262937118829347` |
| Redeem Ready | R-04 (S10) | `node_5196937265540945526` | `node_5168630192655486712` |
| Redeem Check | R-04 (S10) | `node_13098393494284356093` | `node_2851482542756314073` |
| Redeem Invalid | R-04 (S10) | `node_15808513566675545648` | `node_1257739236734672070` |
| Redeem Uncertain | R-04 (S10) | `node_2238615963527476358` | `node_13040239460356897713` |
| Redeem Member | R-04 (S10) | `node_9112699370539730487` | `node_9790306674741775378` |
| Redeem Success | R-04 (S10) | `node_16020247765436879183` | `node_10287469277430003859` |
| Poster Access | R-06, R-07 (S12) | `node_10850804431591444028` | `node_17189994860873452262` |
| Poster Staff | R-06, R-07 (S12) | `node_16245287064451834221` | `node_8135844815947368922` |
| Desk Called | R-12 (S13) | `node_5415087401859756276` | `node_9948725596034011597` |
| Desk Serving | R-12, R-13 (S13) | `node_5393528009913072388` | `node_613214110308566032` |
| Absent Confirm | R-12 (S13) | `node_4343809441495010538` | `node_9728103677791427580` |
| Desk Ready | R-12 (S13) | `node_8050497790398384345` | `node_16074598557847992605` |
| Desk Empty | R-12, R-13 (S13) | `node_9039110933373587669` | `node_15082708242831148123` |
| Desk Loading | R-12 (S13) | `node_16394966561941514536` | `node_8433003701516391309` |
| Desk Missed | R-12 (S13) | `node_8311916045293899340` | `node_17478862275982547965` |
| Desk Access | R-12, R-13, R-14, R-18, R-19 (S13) | `node_9404085689156220838` | `node_4633673326666831795` |
| Walk-in Empty | R-11 (S13) | `node_16086222311746885606` | `node_8371470920508277847` |
| Walk-in Issuing | R-11 (S13) | `node_17535627111811309744` | `node_9545146226057743008` |
| Walk-in Added | R-11 (S13) | `node_16880812757884346169` | `node_178332962001149909` |
| Walk-in Long | R-11 (S13) | `node_2334500739940889026` | `node_12286653757945833142` |
| Walk-in Full | R-11 (S13) | `node_9728103677791427233` | `node_14868789172410524059` |
| Walk-in Uncertain | R-11 (S13) | `node_6995066478554345807` | `node_6506621526969165065` |
| Walk-in Access | R-11 (S13) | `node_4256695813631521142` | `node_10643126576235623239` |
| Desk Changed | R-12 (S13) | `node_15720125386782713854` | `node_3834982144141238686` |
| Desk Left | R-12 (S13) | `node_11875351835073626467` | `node_17812338002728852086` |
| Service Restoring | R-13 (S13) | `node_17956122232680447883` | `node_7950552568308038243` |
| Service Reminder | R-13 (S13) | `node_659881130830790485` | `node_6902276389262918419` |
| Closed Elsewhere | R-13 (S13) | `node_4884873814573136638` | `node_4229446538526730463` |
| Auto Closed | R-13 (S13) | `node_2879745081772901161` | `node_17828195954473024410` |
| Midnight Closed | R-13, R-14 (S13) | `node_8674966895690057906` | `node_11940577165825707280` |
| Session Closed | R-14 (S14) | `node_12629857322240052251` | `node_7515021979405544353` |
| Start Confirm | R-14 (S14) | `node_1858467497867363298` | `node_1111291177573034999` |
| Session Loading | R-14 (S14) | `node_433125924834951813` | `node_10894372660709160631` |
| Session Open | R-14 (S14) | `node_13524814298293073968` | `node_16604437232469967649` |
| Pause Confirm | R-14 (S14) | `node_5618690219701496711` | `node_114021709866740684` |
| Session Paused | R-14 (S14) | `node_3455275709204151024` | `node_5681300317378922573` |
| Session Conflict | R-14 (S14) | `node_6354384043425149790` | `node_17265315823065503346` |
| Day Reset | R-14 (S14) | `node_7857496876814779690` | `node_1865765925676330282` |
| Close Empty | R-14 (S14) | `node_4482993689822746298` | `node_1046825435395586471` |
| Close Loading | R-14 (S14) | `node_4315496952656517195` | `node_2030504113144780399` |
| Close Choice | R-14 (S14) | `node_6168667041664097468` | `node_5691560016914436556` |
| Cancel Confirm | R-14 (S14) | `node_5866290180089515858` | `node_16038082591637339482` |
| Cancel Receipt | R-14 (S14) | `node_5363313121085237951` | `node_7584578409107710018` |
| Close Blocked | R-14 (S14) | `node_15551376111963344372` | `node_119885496052386375` |
| Close Access | R-14 (S14) | `node_8846501134786728887` | `node_16269704690680816068` |
| Close Offline | R-14 (S14) | `node_16733205287299769289` | `node_8947657622528218114` |
| Drain Progress | R-14 (S14) | `node_10253261011078655443` | `node_7524813578087227628` |
| Missed Empty | R-15 (S14) | `node_1768923356008947895` | `node_5276768673458947405` |
| Missed Loading | R-15 (S14) | `node_10241882501695970760` | `node_2687010760015696338` |
| Missed List | R-15 (S14) | `node_486214278008524600` | `node_14804132257339444750` |
| Recall Done | R-15 (S14) | `node_4672312613260775637` | `node_15857619576518951144` |
| Recall Conflict | R-15 (S14) | `node_15044055669723631987` | `node_12870616645248069643` |
| Missed Access | R-15 (S14) | `node_8228737182380575728` | `node_1641787639328274093` |
| Recall Paused | R-15 (S14) | `node_6021126815465134805` | `node_13799915195700906712` |
| Recall Busy | R-15 (S14) | `node_4070427384298396995` | `node_8160910441699394677` |
| Recall Expired | R-15 (S14) | `node_17445304380578269569` | `node_14082073716565814171` |
| Daily Desk | R-19 (S15) | `node_5412793233548028648` | `node_13244476694888082962` |
| Daily Guard | R-19 (S15) | `node_3825902998432133624` | `node_3146868014270968828` |
| Daily Loading | R-19 (S15) | `node_10426272676030831490` | `node_14462006327113464837` |
| Daily Stale | R-18, R-19 (S15) | `node_3659613320662434896` | `node_1278818113112025982` |
| Daily Quiet | R-19 (S15) | `node_860541231878325473` | `node_10804554869871713183` |
| Daily Reset | R-19 (S15) | `node_773953515024957702` | `node_11325587855692124538` |
| Daily Missed | R-19 (S15) | `node_12299417466632150680` | `node_8776196811920969190` |
| Daily Recalled | R-19 (S15) | `node_5053801628985072572` | `node_8023213628964179789` |
| Desk Offline | R-18 (S16) | `node_16468704560289247961` | `node_3609823115885335240` |
| Desk Saved | R-18 (S16) | `node_5846878325129066495` | `node_16506070612961499957` |
| Desk Checking | R-18 (S16) | `node_16512352615528057746` | `node_12831582570228008859` |
| Desk Failed | R-18 (S16) | `node_12937069092372226691` | `node_5088553814488702356` |
| Desk Revoked | R-18 (S16) | `node_16555137336135955687` | `node_396576373895575659` |
| Desk Replaced | R-18 (S16) | `node_17314123499695605886` | `node_9623410749575884076` |
| Dark Desk | DS / S18 | `node_2547888382215798231` | `node_2848917753358758795` |
| Large Desk | DS / S18 | `node_13602149790862506214` | `node_1960927505936590104` |
| Focus Desk | DS / S18 | `node_138737086072333455` | `node_9445167671744828659` |

*Subtotal: 76 state rows · 76 EN IDs · 76 AR IDs · **152 unique Stitch screens**.*
### Organization Admin

Organization setup & profile (`R-03`), Team & invitations (`R-04`), Queue configuration (`R-05`), Queue codes & Admin poster export (`R-06`, `R-07`), Analytics (`R-19`), private Reviews inbox (`R-21`), and Organization closure (`R-02`).

| Screen state | Scope (Session) | English (LTR) | Arabic (RTL) |
| --- | --- | --- | --- |
| Feedback Inbox | R-21 (S08) | `node_8950962010371505871` | `node_7682012926930352159` |
| Feedback Expanded | R-21 (S08) | `node_146570310249306100` | `node_17068464413334839460` |
| Feedback Queue | R-21 (S08) | `node_12838199522001017261` | `node_14095368604506511144` |
| Feedback Rating | R-21 (S08) | `node_913084175634494583` | `node_5463390477269945575` |
| Feedback Filtered | R-21 (S08) | `node_10108290643804108702` | `node_11059271347380625471` |
| Feedback Empty | R-21 (S08) | `node_8443507226022499970` | `node_17556807253462751616` |
| Feedback None | R-21 (S08) | `node_2887033414134252934` | `node_9797289794945271270` |
| Feedback Loading | R-21 (S08) | `node_7380209982842216911` | `node_3641213825435063773` |
| Feedback Error | R-21 (S08) | `node_13646695086478809426` | `node_9611481300855260261` |
| Feedback Access | R-21 (S08) | `node_7407201987108953174` | `node_17113639986966348429` |
| Venue Empty | R-03 (S09) | `node_5062875600817994191` | `node_15231677462986052920` |
| Venue Category | R-03 (S09) | `node_12452799973964877801` | `node_5509472620585965168` |
| Venue Invalid | R-03 (S09) | `node_8544507392897895028` | `node_9997081027773686097` |
| Venue Ready | R-03 (S09) | `node_3051367602551469861` | `node_16734834906439067427` |
| Venue Saving | R-03 (S09) | `node_7027456263935223454` | `node_9292734589337171334` |
| Venue Uncertain | R-03 (S09) | `node_7805955932924036209` | `node_4011975953676874776` |
| First Queue | R-03 (S09) | `node_8333103422198593969` | `node_18238640946630084946` |
| Admin Overview | R-03 (S09) | `node_14077013753726778597` | `node_4142601732616290013` |
| Venue Edit | R-03 (S09) | `node_6902879452128047162` | `node_6257305975364043106` |
| Venue Summary | R-03 (S09) | `node_7758703045641796734` | `node_15960234201514176808` |
| Venue Member | R-03 (S09) | `node_5435219659651072359` | `node_7241230407440790847` |
| Team Roster | R-04 (S10) | `node_14581974825779817078` | `node_16455203278760262356` |
| Team Assign | R-04 (S10) | `node_8148482184199907483` | `node_14653689831522690408` |
| Team Remove | R-04 (S10) | `node_6108334759876157019` | `node_12113854518718318558` |
| Team Revoke | R-04 (S10) | `node_15057616323319646991` | `node_5707705122329851850` |
| Team Full | R-04 (S10) | `node_7393921287704582817` | `node_1427913556684669417` |
| Invite Issued | R-04 (S10) | `node_7315737565737226804` | `node_4214482231907546985` |
| Invite Fallback | R-04 (S10) | `node_16703294847219710920` | `node_3085748321276106966` |
| Invite Empty | R-04 (S10) | `node_12589377439676011367` | `node_7856661069915203970` |
| Invite Invalid | R-04 (S10) | `node_6355496301453921576` | `node_3971659468425208310` |
| Invite Pending | R-04 (S10) | `node_5450027873178849198` | `node_14288256169421947912` |
| Team Empty | R-04 (S10) | `node_11826799848814676988` | `node_3622056690096850530` |
| Team Loading | R-04 (S10) | `node_9770072802012531768` | `node_18119311413036752887` |
| Team Changed | R-04 (S10) | `node_3976700934796612768` | `node_2427287759417412319` |
| Team Access | R-04 (S10) | `node_18423775540154544602` | `node_17016089348200605161` |
| Team Saving | R-04 (S10) | `node_4771674863452775702` | `node_5387103014311917782` |
| Invite No Queue | R-04 (S10) | `node_16952100197980148776` | `node_5282853450378969136` |
| Invite Limit | R-04 (S10) | `node_7528370139684289164` | `node_10174849680518374823` |
| Queue Access | R-05 (S11) | `node_13170070757864513245` | `node_14112429403197298922` |
| Queue Archive | R-05 (S11) | `node_9297973594218557264` | `node_3480895213869736451` |
| Queue Archived | R-05 (S11) | `node_181998588495453619` | `node_13994551894828229185` |
| Queue Create | R-05 (S11) | `node_17458521086854186725` | `node_5376939235836984301` |
| Queue Directory | R-05 (S11) | `node_10558258722389095662` | `node_3487333147263697389` |
| Queue Draining | R-05 (S11) | `node_12480682823513414382` | `node_5926434125911369099` |
| Queue Empty | R-05 (S11) | `node_17487157011823406555` | `node_10363941983536364586` |
| Queue Full | R-05 (S11) | `node_16498551466699291448` | `node_17588031591045071770` |
| Queue Impact | R-05 (S11) | `node_17597891085335040936` | `node_181998588495451288` |
| Queue Invalid | R-05 (S11) | `node_9548440885824984193` | `node_15886990560150650806` |
| Queue Limit Race | R-05 (S11) | `node_10183569694304410593` | `node_14819159142664466531` |
| Queue Loading | R-05 (S11) | `node_776269298554401566` | `node_10664237776609413752` |
| Queue New | R-05 (S11) | `node_8023244223317228506` | `node_13242051996086846665` |
| Queue Open | R-05 (S11) | `node_1836970197956981576` | `node_1848808657576682628` |
| Queue Paused | R-05 (S11) | `node_7832854357448381725` | `node_5027705873888882456` |
| Queue Race | R-05 (S11) | `node_14011598448434255271` | `node_17385771058291791685` |
| Queue Review | R-05 (S11) | `node_13531590536455644308` | `node_9344928130419475328` |
| Queue Rules | R-05 (S11) | `node_16823457214669455279` | `node_14976118876529048213` |
| Queue Saving | R-05 (S11) | `node_8254567808058529370` | `node_18426903597882031944` |
| Queue Updated | R-05 (S11) | `node_4459778746443582707` | `node_4437558759980728538` |
| Rules Loading | R-05 (S11) | `node_17836710109072213254` | `node_14284069517685686811` |
| Rules Offline | R-05 (S11) | `node_5778784116363347706` | `node_14431724933868165914` |
| Rules Uncertain | R-05 (S11) | `node_18047881012136106779` | `node_6542064992034672314` |
| Codes Ready | R-06 (S12) | `node_9379118733280231858` | `node_6186039012596661920` |
| Codes Empty | R-06 (S12) | `node_5432253091215716483` | `node_3663904811067767969` |
| Codes Loading | R-06 (S12) | `node_18292205857382747238` | `node_668474115107865816` |
| Codes Saved | R-06 (S12) | `node_1519459573848711744` | `node_15707987513229140743` |
| Save Failed | R-06 (S12) | `node_3172516654945892509` | `node_6491531065889492394` |
| Save Denied | R-06 (S12) | `node_1721495740595882556` | `node_5883967385785618023` |
| Replace Warning | R-06 (S12) | `node_12907237675240935377` | `node_5575553413088883039` |
| Codes Replaced | R-06 (S12) | `node_14680878641979383614` | `node_14211377382352525771` |
| Replace Uncertain | R-06 (S12) | `node_17243418297110654444` | `node_2827795546979853469` |
| Codes Archived | R-06 (S12) | `node_10564400706163785726` | `node_7646722625908906514` |
| Poster Proof | R-07 (S12) | `node_17608434932436472128` | `node_538406362924942493` |
| Poster Empty | R-07 (S12) | `node_3051452488974722338` | `node_7137975741371568236` |
| Poster Loading | R-07 (S12) | `node_1749612538356973948` | `node_3485015386906647275` |
| Poster Destination | R-07 (S12) | `node_6140465236740285666` | `node_8861794185072261754` |
| Poster Saved | R-07 (S12) | `node_5882643728219975230` | `node_2079104933321745033` |
| Share Canceled | R-07 (S12) | `node_1395294652739860585` | `node_5583674481863683220` |
| Poster Error | R-07 (S12) | `node_911715143359377793` | `node_11124392017861848606` |
| Poster Denied | R-07 (S12) | `node_681198698050380078` | `node_16172711335395447763` |
| Poster Long | R-07 (S12) | `node_10069975111316727231` | `node_17189994860873451435` |
| Poster One Name | R-07 (S12) | `node_15111405493441711841` | `node_12266451252662726175` |
| Report Week | R-19 (S15) | `node_16336991828333435234` | `node_6951191351818887843` |
| Report Compare | R-19 (S15) | `node_4799678306191187574` | `node_9528297472997619068` |
| Report Hours | R-19 (S15) | `node_5383467771274410277` | `node_5734541670841536447` |
| Report Math | R-19 (S15) | `node_6607335767421473724` | `node_3486512005779155015` |
| Report Scope | R-19 (S15) | `node_11891501139533722491` | `node_9407462558874247948` |
| Report Archive | R-19 (S15) | `node_13482069687360617007` | `node_4590096497898891043` |
| Report Loading | R-19 (S15) | `node_9191054811141564204` | `node_13533459223430259752` |
| Report Error | R-19 (S15) | `node_1496752697941325891` | `node_9000427018229087692` |
| Report Empty | R-19 (S15) | `node_15502286254692472452` | `node_12910588612042359161` |
| Report Access | R-19 (S15) | `node_383570932639610578` | `node_17615644864372002071` |
| Venue Denied | R-02 (S17) | `node_12564642461740839345` | `node_12970281951844096681` |
| Venue Checking | R-02 (S17) | `node_588720247862592690` | `node_13753332536694026458` |
| Venue Draining | R-02 (S17) | `node_12850724446344052275` | `node_4905465046461865271` |
| Venue Reopened | R-02 (S17) | `node_8088911630220633132` | `node_7639467645493381673` |
| Venue Login | R-02 (S17) | `node_15344639090987397352` | `node_11571936902426608575` |
| Venue Pending | R-02 (S17) | `node_2692972120906434280` | `node_10720605377168284303` |
| Venue Receipt | R-02 (S17) | `node_16157003782467228878` | `node_421501927209919834` |
| Venue Canceled | R-02 (S17) | `node_8986413526686414251` | `node_14883889602569098116` |
| Closure Final | R-02 (S17) | `node_14795978419648396657` | `node_222511403440138505` |
| Closure Unknown | R-02 (S17) | `node_4150798037847103694` | `node_1757969088382179922` |

*Subtotal: 101 state rows · 101 EN IDs · 101 AR IDs · **202 unique Stitch screens**.*
