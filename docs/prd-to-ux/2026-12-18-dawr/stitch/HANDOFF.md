# Dawr · Stitch handoff

[Existing Android project](https://stitch.withgoogle.com/projects/1284549026810508285) · Project ID `1284549026810508285`

Initial read-only check found no screens or project design systems. Recheck at the start of work.

- Next: **Complete (all 20 Stitch sessions delivered).** See [DELIVERY.md](DELIVERY.md) for the final audit, complete 651-screen index grouped by role and language, visual QA, remaining prototype/Android checks, and Flutter implementation handoff (`SR-03`–`SR-06`, Session 18 runtime checks, and `R-19` missed-rate denominator confirmation).
- Final delivery: [DELIVERY.md](DELIVERY.md).
- Session 18 audit: [ACCESSIBILITY.md](ACCESSIBILITY.md).
- Session 19 journey & motion review: [FLOWS.md](FLOWS.md).
- Dawr · Android Paper Pass [DESIGN.md](DESIGN.md) has Stitch V2 `DESIGN_SYSTEM` canvas node `node_1575235497603977428` (`uploads/design-node_1575235497603977428.md`), synced byte-for-byte with local `stitch/DESIGN.md` in Session 20 (`etag` `"5b089c74bd5cbf02f9f594693bbc6de43e52212f28fa35e80ecf6bd8fe8fd2bc"`). Legacy `list_design_systems` remains separate/empty.
- English `node_4191811115442576577` and Arabic `node_5814591633340425261` are the R-09 Waiting references.
- Unique live Stitch screens: **651** `MOBILE` (`390 × 884`) = **639** coverage screens (`320` EN + `320` AR − `1` shared bilingual `node_17164131337273846533`) + **12** Session 18 DS reference screens (`6` EN + `6` AR).
- Verified coverage: 228/228 English and 228/228 Arabic (456/456 unique rows). Verified component studies: 186/186 (171 feature + 15 DS).
- Approved direction includes Logo B, Ticket 1, T1, all M1–M5 and C1–C8, and all Round 3 choices.

## Session history

Append one entry per work session with verified results and outstanding items. Update the next session above each time.

### 2026-12-18 · 01 · Project and design baseline

Confirmed private DESIGN_V2 project “Dawr  -Android Application” with owner access and empty initial inventories. Uploaded the adapted Markdown once. The upload returned the DESIGN_SYSTEM_INSTANCE above. MOBILE conversion with that instance, direct system creation and English MCP generation each returned “Precondition check failed.” Rechecked the empty inventories before switching to the signed-in Stitch composer in the same project. It used the uploaded guidelines to generate exactly two MOBILE screens. The canvas shows the system document and pair. MCP list_design_systems still returns no registered system. Do not duplicate the upload or assume a separate numeric asset ID.

Verified both IDs above with get_project, list_screens and get_screen. Compared the rendered canvas and inspected both HTML exports. Both 390 × 884 views show Cairo University, Student Affairs, Open and Waiting, position 4, three ahead and about nine minutes. Both use #FF385C on #181818 for A-014 (explicit LTR), the ticket د mark and a secondary Leave action. Arabic mirrors the arrow and metrics. Its pass is slightly taller. No visible clipping or provider controls. Both exports share the same Tailwind configuration and use Plus Jakarta Sans and Alexandria. D09.03 is verified early. D09.05 covers Open only so far.

M3 pass reveal and C1 count updates are design intent only. Playback, large type, TalkBack and live behavior remain untested. After review, reconcile the system listing and reuse the existing V2 document and pair for Session 02. If MCP still rejects generation, use the same Stitch canvas and verify new IDs via MCP.

### 2026-12-18 · 02 · Live Ticket and Home

Reviewed the two Waiting references in the private V2 project. MCP still listed no separate design system. Both generate_screen_from_text and edit_screens returned “Precondition check failed.” Used the existing signed-in Stitch composer and DESIGN.md for generation and targeted spacing work. Checked the rendered canvas and reconciled MOBILE IDs through MCP. The two-visit Home example is independent of the Cairo University A-014 detail journey.

| State | English | Arabic |
| --- | --- | --- |
| Home Active | node_369432689314438465 | node_14520944573501585135 |
| Home Limit | node_8453018291383060771 | node_10241910600634615869 |
| Called | node_2142791749922156733 | node_12586848495494339406 |
| Recalled | node_11541739999433037312 | node_8485459892278091045 |
| Serving | node_8799825785321872586 | node_2976595678160483382 |
| Paused | node_1016135417622783842 | node_7900995858443336517 |
| Draining | node_17406213221224415969 | node_2176643421255935067 |
| Offline Zero | node_16340331949145836060 | node_17144914645068481346 |
| Missed | node_2343545374552944812 | node_13700550503708031452 |
| Canceled | node_16504151386886734238 | node_9353993711878118393 |
| Completed Eligible | node_1865120268435167789 | node_13939943868746879068 |
| Completed Plain | node_2201815031636496393 | node_13464014564958299835 |
| Home Empty | node_1640517841571688098 | node_2220502439735518151 |
| Home Loading | node_17703187771651072274 | node_11004370766390945966 |
| Home Offline | node_14831145504739107453 | node_2235729801817667991 |
| Home Access | node_9564929281924718707 | node_4478164405122084227 |
| Ticket Unavailable | node_3402846700677997559 | node_2591098925551372432 |
| Ticket Loading | node_1722255548528111555 | node_6336530609842548483 |
| Ticket Access | node_3212465095204113840 | node_6063836850955478896 |

Verified 11/11 English and 11/11 Arabic Session 02 rows across 19 new pairs. The original Waiting pair remains in Session 01. D09.01–09 are verified, including the earlier D09.03. Final inventory is 40 MOBILE screens at 390 × 884. No pending generation requests.

Home Limit keeps both A-014 calls visible alongside C-007. Called shows the desk instruction and a partial 01:30 ring. Recalled restores the call with 02:00. Serving locks Leave and removes the timer. Paused holds the estimate at position 4. Draining keeps the turn. Offline Zero waits for refresh. Missed and Canceled have separate explanations. Use Completed Plain for automatic closure and Completed Eligible for optional private review. Neither displays internal closure reasons.

The first pass placed A-014 too high. Stitch updated 20 detail screens in place. Rechecked the canvas and sampled rendered LTR number boxes at x ≈ 195 and y ≈ 448–450 EN or 452–454 AR. Allow about 2 px variation across states. Called EN was compared visually because its nested frame blocked direct measurement. Preserve the number anchor in 03.

These are static designs. C1 count changes, C2 timer progression, C4 reconnect, M3 reveal, M4 bell and M5 check playback remain design intent. Navigation, two-second sync, large type, TalkBack and device contrast need implementation checks. For 03, pair the original Waiting view with the appropriate call endpoint and show M4 start and end explicitly.

### 2026-12-18 · 03 · Estimates and turn alerts

MCP found the original 40 MOBILE screens and no separate registered system. There was no join preview. Generation returned “Precondition check failed.” Used the same private V2 project's signed-in composer with DESIGN.md. After Brave closed, reconciled the 64 saved screens and empty queue before resuming missing requests. MCP provided IDs and dimensions but empty screenshot fields. Reviewed the rendered canvas.

| New state | English | Arabic |
| --- | --- | --- |
| Preview Open | node_17382311309014382559 | node_4226087532165673852 |
| Preview Cold | node_905457153124712319 | node_1383553144391198847 |
| Preview Zero | node_10031018736376600047 | node_731835288095454082 |
| Preview Paused | node_712380170218571045 | node_479957429135105414 |
| Preview Loading | node_14503160455436848016 | node_16490259836356467026 |
| Preview Error | node_17059104324214580618 | node_8171869006357454194 |
| Preview Access | node_13731148429960274249 | node_3585133858564619779 |
| Estimate Info | node_4221870705761404848 | node_8407723221802019914 |
| Approach | node_11549119925659151975 | node_9772140595028706257 |
| Next Up | node_16966688223353157223 | node_15783800550158994056 |
| Estimate Cold | node_319980874349336628 | node_10132464598394692354 |
| Estimate Offline | node_16589646113476953150 | node_15177870784622449349 |
| Alerts Intro | node_10822087514642517018 | node_6314879080191557405 |
| Alerts Pending | node_6163884553092156875 | node_15975699490841414601 |
| Alerts Enabled | node_8043989713093355822 | node_12677832280870373753 |
| Alerts Failed | node_15343757084434481009 | node_10293607066571769545 |
| Alerts Denied | node_2574006840902889508 | node_8638656303528511714 |
| Alerts Recheck | node_6558143907901599217 | node_3900329245978876394 |
| Call Start | node_9464504036040925364 | node_12615550577114793450 |
| Call End | node_7611018851904772614 | node_10855196709658225821 |
| Recall Start | node_2235075925142909094 | node_18431643775924699003 |
| Recall End | node_12515056696739549791 | node_10693319662741507260 |
| Delayed Call | node_17273439242184118054 | node_10092532219111602248 |
| Alert Stack | node_15584826494716567335 | node_11277339076127442002 |
| Alert Missed | node_17045693343410415519 | node_1467983311260773004 |
| Alert Paused | node_3725768086237122447 | node_17265747384666196377 |
| Alert Canceled | node_1586883856084004036 | node_17453997416013019422 |

Reuse the original Waiting pair for normal tracking without an alert and Session 02 Ticket Loading and Ticket Access for shared refresh and account checks. Reuse Paused for the estimate hold and Called and Recalled for ongoing grace. For Session 06 reuse Preview Open, Zero, Cold and Paused where the state matches. The projection of two waiting plus one at the desk becomes position 4 after joining. A-002 is a separate cold-start example.

C1 moves A-014 from three ahead to two to Next up. The count includes the active desk visitor. The estimate uses the configured duration until three valid samples, then up to 20 valid completions across sessions. Exclude automatic closures, durations outside 15 seconds through 120 minutes and durations over three times the established mean. Round the total up to whole minutes with a minimum of one for a positive count. These are implementation rules, not calculations tested in Stitch.

Verified 24/24 English and 24/24 Arabic Session 03 rows and all 13 D16–D17 studies. The inventory now contains 94 MOBILE designs at 390 × 884, including 27 new pairs. Rechecked Preview Zero after removing the premature desk instruction, Preview Cold after clarifying desk availability, Approach AR after lowering the pass, and the ten call frames after aligning the number and keeping A-014 together in Arabic banners.

M4 uses Next Up → Call Start → Call End → Called and Missed → Recall Start → Recall End → Recalled. Each new call rings the status bell once at 02:00 and settles upright at 01:59. The instruction appears immediately. Reduced motion skips the swing and retains actual remaining time. A delayed alert opens Ticket Loading before the latest confirmed result, illustrated by Delayed Call at 00:24. A different account gets Ticket Access. Missed, paused and canceled alerts carry no grace ring. Alert Stack separates two A-014 calls by venue and Queue.

Static review only. Test navigation, actual motion, enlarged text, contrast, TalkBack, OS permission changes, sound and vibration on device. Verify once-only approach, fresh recall grace, current-language dispatch within five seconds, no walk-in push, stale event handling and calculation boundaries during implementation. No backend or prototype was connected.

Stitch confirmed the final ten updates in place. No queued requests remain. Both trackers retain their original keys and all Session 03 screen IDs resolve in the final MCP inventory.

### 2026-12-18 · 04 · Welcome and sign-in · Generation complete

MCP confirmed owner access to the original V2 project, 94 prior screens, no R-01 views and no separately listed design system. generate_screen_from_text returned “Precondition check failed.” The signed-in composer accepted a Welcome request and showed three more requests queued. A saved browser permission then blocked observation of stitch.google.com. MCP returned HTML but no per-screen screenshot. The project thumbnail does not depict the screens.

MCP list_screens and get_screen confirmed 16 new MOBILE designs at 390 × 884. Reviewed their HTML with download_file. The 110-screen inventory includes these eight pairs.

| State | English | Arabic |
| --- | --- | --- |
| Role Customer | node_14498596062187997324 | node_1551471357967001389 |
| Role Open | node_3216734021811665479 | node_15680373753529340578 |
| Welcome | node_12188314714644620696 | node_14813883690817153462 |
| Launch Turn | node_16014733039510622171 | node_640911210968640223 |
| Session Check | node_15976832467162781892 | node_10249209763585854276 |
| Session Error | node_4481935440606847196 | node_5198851520775405160 |
| Invite Guard | node_5566729675135691339 | node_8423763360181294695 |
| Privacy | node_17333743938415468361 | node_5660973862511171345 |

Session 04 has 18/18 generated per locale, 0/18 visually verified per locale and 11/11 generated D01 studies with 0 verified. Verified totals above remain unchanged. Check both languages on canvas for legibility, cropping, direction, contrast and action locks before marking verified.

M1 shows Launch Turn at −24° then Welcome upright. Use one short turn without blocking entry and go straight to Welcome with reduced motion. Default to device language. Welcome → Role Open → Role Customer shows the required choice before registration. Returning users keep their saved role. Invite Guard blocks a Customer from using a Staff invite. Privacy is a summary with a full policy action intended for [the public policy](../../../../hosting/public/privacy.html) at `/privacy#en` or `/privacy#ar`. Confirm the link and back path during implementation. No motion, routing, live authentication, accessibility or prototype playback was tested.

Follow-up MCP reconciliation found all three queued groups saved. The inventory now contains 148 screens including 54 unique Session 04 MOBILE designs at 390 × 884. Retrieved all 38 remaining designs and checked their HTML. The 27 pairs have English LTR and Arabic RTL versions. No Apple sign-in controls were found. No missing generation requests remain.

| Remaining state | English | Arabic |
| --- | --- | --- |
| Register Ready | node_12486191493199800238 | node_15339235574797983290 |
| Register Invalid | node_18385659168106775916 | node_17936437801731544193 |
| Sign In | node_3790584953283985056 | node_9047128967215427778 |
| Sign Pending | node_10450263125925045038 | node_9550403971452214328 |
| Sign Failed | node_12025140072869974606 | node_3556475287990700470 |
| Verify Provider | node_12645526604321393738 | node_1925132126387408388 |
| Name Ready | node_6272616931703685690 | node_14035382483892891193 |
| Name Missing | node_17054850971924130447 | node_10490540652834974971 |
| Google Pending | node_15651340930362754259 | node_16439880595408244088 |
| Google Failed | node_3093850069001012828 | node_16552235820875189338 |
| Google Declined | node_4906536476502933524 | node_14491961147692977819 |
| Google Canceled | node_1253389592791723199 | node_640311497160357710 |
| Reset Inbox | node_13346462462826412924 | node_3405016594529528234 |
| Reset Ready | node_10120259051849865005 | node_14077929228967815056 |
| Reset Empty | node_10859055788901542903 | node_8347493251014305065 |
| Reset Pending | node_2829854921978147109 | node_16129651128390912505 |
| Reset Invalid | node_13250856372251394839 | node_12417369654401538296 |
| Reset Failed | node_16921637089755849902 | node_15525298103547284875 |
| Reset Offline | node_7976457640623360817 | node_13549132987626634835 |

- Register Ready, Register Invalid, Sign In, Sign Pending, Sign Failed, Verify Provider. Require verified provider email before creating or joining an Organization. Route by saved role and membership. Customers may proceed to Session 03 Alerts Intro without that gate.
- Name Ready, Name Missing, Google Pending, Google Failed, Google Declined, Google Canceled. Check retained role, 2–50 characters, email fallback and no active session on cancellation.
- Reset Inbox, Reset Ready, Reset Empty, Reset Pending, Reset Invalid, Reset Failed, Reset Offline. Check neutral acknowledgment, signed-out access, retained email and manual retry.

The owner authorized Session 05 ahead of the remaining visual review. Keep Session 04 generated until its full flows have been inspected.

### 2026-12-18 · 05 · Language and settings

MCP confirmed the private V2 project and 148 existing screens, including all 54 Session 04 IDs. No separately registered design system was listed. Generation and targeted editing returned “Precondition check failed.” Used the same signed-in Stitch composer with the existing design guide. MCP returned empty screenshot fields, so visual review uses local Chromium renders of the retrieved HTML at 390 × 884.

Reused Welcome EN and AR from 04 without edits. The public choice shows Arabic on Arabic devices and English otherwise. Both layouts keep A-014 intact. Only this pair was inspected from 04 for R-22. Leave all 18 R-01 rows per locale and all 11 D01 studies generated pending the wider review.

Settings Saved EN → Settings Applying AR → Settings Saved AR keeps the Cairo University Student Affairs visit at A-014 with two ahead. Reverse through Applying EN. Back and Privacy arrows mirror, 18 December 2026 at 2:15 PM changes format and the bell preview reads “أمامك شخصان”. The preview is a Customer example. Keep language available to every role without showing a Customer pass to providers. Default shows device choice before a preference exists. Retry keeps the local choice and offers a manual save. Locked removes private details and offers the public selector, Welcome and sign-in.

| State | English | Arabic |
| --- | --- | --- |
| Welcome | node_12188314714644620696 | node_14813883690817153462 |
| Settings Saved | node_9968741232073033938 | node_9054685805064123550 |
| Settings Default | node_4762518508735899484 | node_12205448847904642316 |
| Settings Applying | node_9061683542043352475 | node_13127284505170742229 |
| Settings Retry | node_6158943816714889732 | node_10025392341423595257 |
| Settings Locked | node_3183495701173723005 | node_1831148092780872823 |
| Language Resolving | node_14331601926997417082 | node_1667609544804239416 |
| Language Recovery | node_16838929712802268683 | node_10412474436651636323 |
| Large Visit | node_17717470723280972767 | node_4293554041704355469 |

Language Resolving keeps device text readable while Continue is locked. Language Recovery makes manual selection available after a read failure. The Retry controls were enlarged in place to a minimum height of 48 px and rechecked in both languages.

Large Visit is an independent example. The Arabic-only venue مركز خدمات الطلاب بجامعة الإسكندرية and English-only Queue Graduate Document Collection wrap on the charcoal pass in both layouts. B-027 and K7M4Q9 stay LTR above View ticket. The surrounding canvas is light.

Verified 12/12 English and 12/12 Arabic R-22 rows and 8/8 D22 studies across eight new pairs and the original Welcome pair. All 148 prior IDs remain in the final 164-screen inventory. Static review only. Test device defaults, live direction changes, retained registration and visit state, account persistence, offline recovery, subsequent push language, TalkBack, contrast, touch targets and OS scaling on Android. No prototype or backend was connected.

Proceed with the full [Session 06 prompt](SESSIONS.md#06). Reconcile Session 03 previews before generating missing join states. Keep the Session 04 review backlog separate.

### 2026-12-19 · 06 · Join by QR or code

Verified all 12 R-08 rows per locale and 9 D08 studies. The existing V2 project retained all 164 previous IDs. Added 21 pairs and one shared installation guide, bringing the inventory to 207 MOBILE screens. MCP generation returned “Precondition check failed.” Used the same signed-in Stitch composer and existing design guide. No separate design system was listed. MCP supplied screen IDs and HTML. Reviewed local Chromium renders of the 43 additions and ten reused screens at 390 × 884. All requested states are saved.

| New state | English | Arabic |
| --- | --- | --- |
| Camera Intro | node_11256968881102752690 | node_11890569619462247 |
| Camera Opening | node_17253442740004567826 | node_2149119019423362934 |
| Scan Active | node_1298547734791532960 | node_6998704763886374068 |
| Scan Found | node_10379399712381990886 | node_8382901092951875731 |
| Code Ready | node_13774374267207683799 | node_9937377763408773032 |
| Code Invalid | node_3102928402046943719 | node_7085680065837345346 |
| Camera Denied | node_13615649479580464324 | node_2247630551276713682 |
| Scan Invalid | node_13142855822357955333 | node_9767586688270125549 |
| Install Bilingual | node_17164131337273846533 | node_17164131337273846533 |
| Clinic Preview | node_17006059012863090214 | node_1135439978188018953 |
| Join Pending | node_15514729013837291267 | node_17300868991054655300 |
| Join Uncertain | node_2795899394069922520 | node_18073186424296177256 |
| Join Duplicate | node_1135439978188018085 | node_7795149789955515446 |
| Reveal Start | node_15830513411658185464 | node_14842288397227127348 |
| Join Draining | node_1292705892249485857 | node_10043183351099867153 |
| Join Closed | node_8047027674260658331 | node_17965602956716353413 |
| Join Full | node_17273698272749348434 | node_14103331854479327694 |
| Join Limit | node_15547374930012790470 | node_242858134142437566 |
| Join Cooldown | node_5934256381151335167 | node_15739584456756021601 |
| Join Offline | node_8479335475058842121 | node_11729438465599186325 |
| Join Access | node_2876974211417655834 | node_1583444239188271583 |
| Join Race | node_9552978726067856860 | node_15164284526316393278 |

Use Camera Intro when no queue is identified. M2 runs only during Scan Active and stops at recognition, failure or camera exit. The desk sign is illustrative. Manual entry stays available through startup and denial. C3 keeps one LTR field with Paste. Normalize either case, preserve input and focus on error and flag 0, O, 1, I and L. The external page gives venue installation instructions in both languages with no browser actions or scripts.

Reuse Session 03 Preview Loading, Open, Zero and Paused. Scan Found or Code Ready → Preview Loading → Preview Open → Join Pending → confirmed issuance → Reveal Start → Session 01 Waiting. Two waiting plus one being served gives position 4, three ahead and about nine minutes. M3 raises the pass 22 px with A-014 immediately readable (center y 469 → 447 EN, 472 → 450 AR). Reduced motion skips the sweep and goes directly to settled Waiting on confirmation. Nile Clinic Reception is a separate example with three waiting.

No Ticket appears during confirmation. On interruption check active Tickets before retry. Open an existing duplicate directly without replaying issuance. Recheck availability after a race. Never replay Join on reconnect. The cooldown shows 03:42 remaining of five minutes.

Static review only. Validate camera lifecycle, paste and focus, accessibility, reduced motion, installation route, timers, race handling and the three-second 4G target on Android. No prototype, deployed fallback or backend changes. Keep the Session 04 review separate. Continue with [Session 07](SESSIONS.md#07) using Waiting, Serving, Canceled, Missed, Recalled and Join Cooldown as references.

### 2026-12-19 · 07 · Leaving and history

Verified 12/12 rows per locale for R-10 and R-20 and all 11 D10/D20 studies. The 207 existing MOBILE screens plus 14 new pairs give 235 screens. MCP generation returned “Precondition check failed.” Used the existing private project's signed-in composer with DESIGN.md. Separate system listing remained empty. Retrieved IDs and HTML via MCP and inspected Chromium renders at 390 × 884, including revised Leave screens. All requested designs are saved.

| New state | English | Arabic |
| --- | --- | --- |
| Leave Waiting | node_12206599780792917652 | node_15507905418048738762 |
| Leave Called | node_1231806768710621136 | node_1624911067924908337 |
| Leave Pending | node_10971425299632260683 | node_16524528496383981900 |
| Leave Uncertain | node_4736665211777771860 | node_16772531610604432032 |
| Leave Receipt | node_6497505035943276813 | node_15280124672287577127 |
| History Visits | node_189925759429148514 | node_949624063529700251 |
| History Older | node_10856866721564374943 | node_6652352664324233576 |
| History Recall | node_7303816612988310196 | node_4411130662041910772 |
| History Detail | node_17489252332547324414 | node_9671921271461774329 |
| History Empty | node_286993517344873893 | node_15155352995350614112 |
| History Error | node_14062221600918374107 | node_12834713259683274080 |
| Leave Race | node_2031041932451182730 | node_9240632493411150337 |
| History Loading | node_2255456638367860890 | node_2031041932451184422 |
| History Access | node_6929429018999086215 | node_10971090521614308859 |

Keep or dismiss returns to the original Waiting or Called pass. Cancel ticket → Pending → Receipt only after confirmation. Check status before any retry after uncertainty. Never replay on reconnect. The receipt starts at 05:00 for Cairo University. Session 06 Join Cooldown shows an independent Nile Clinic example at 03:42. Session 02 Ticket Access hides non-owner details and Offline Zero locks Leave. If service starts, replace the decision with Leave Race → Serving. Route an already finalized Ticket to its actual outcome.

History Visits groups the last 12 months newest first. Cairo University A-014 moves from Missed to an active banner in History Recall → Session 02 Recalled with fresh 02:00 grace. Nile Clinic A-014 stays completed. For [Session 08](SESSIONS.md#08), use History Detail for the eight-minute wait and private review through 19 Dec at 11:40. C-002 was reviewed, D-021 expired and B-010 closed automatically with only Completed and its actual wait. Missed and Canceled show neither wait nor review.

Static evidence only. M5 draws one check on confirmed completion. Skip motion when reduced. Validate interaction, race ordering, cooldown enforcement, history cutoff, review expiry, recall synchronization, TalkBack, enlarged text and device contrast on Android. Session 04 still needs its wider visual review.

### 2026-12-19 · 08 · Reviews

Verified 12/12 R-21 rows per locale and 9/9 D21 studies. MCP confirmed 235 prior screens and 38 new MOBILE screens for 273 total. Generation and editing returned “Precondition check failed.” Used the same private V2 project's composer and retrieved the designs with MCP. Inspected local Chromium renders at 390 × 884. Separate system listing remains empty.

| State | English | Arabic |
| --- | --- | --- |
| Review Ready | node_11129904803889849471 | node_10218321127588693535 |
| Review Empty | node_10218321127588695459 | node_5861319703733410331 |
| Review Check | node_11955134934924870690 | node_14133549915491682138 |
| Review Saving | node_10453461694880929427 | node_3874481048687805169 |
| Review Invalid | node_10189106665238519995 | node_8739081785651189687 |
| Review Uncertain | node_2383942688848454638 | node_15406832348635697722 |
| Review Sent | node_7538099095877722527 | node_13394951768213281050 |
| Review Expired | node_4489388602592533982 | node_3748249051319390723 |
| Review Access | node_14977957021427550327 | node_11167602877074907727 |
| Feedback Inbox | node_8950962010371505871 | node_7682012926930352159 |
| Feedback Expanded | node_146570310249306100 | node_17068464413334839460 |
| Feedback Queue | node_12838199522001017261 | node_14095368604506511144 |
| Feedback Rating | node_913084175634494583 | node_5463390477269945575 |
| Feedback Filtered | node_10108290643804108702 | node_11059271347380625471 |
| Feedback Empty | node_8443507226022499970 | node_17556807253462751616 |
| Feedback None | node_2887033414134252934 | node_9797289794945271270 |
| Feedback Loading | node_7380209982842216911 | node_3641213825435063773 |
| Feedback Error | node_13646695086478809426 | node_9611481300855260261 |
| Feedback Access | node_7407201987108953174 | node_17113639986966348429 |

Reuse Session 02 Completed Eligible and Session 07 History Detail as entry points. The form follows Nile Clinic Reception A-014. The Cairo University pass is independent. Completed Plain and History Older B-010 suppress review after automatic closure. History Visits also excludes Missed and Canceled. Check ownership before showing details.

Review Check → Empty → Ready → Saving → Sent. C7 highlights the selected value immediately. Allow changes before submission and skip animation for reduced motion. Comment is optional up to 300 characters. Recheck the 24-hour deadline on return and send. After uncertainty read the owner's Ticket reviewed flag before offering manual retry. Never replay on reconnect. A duplicate resolves to Sent. Expired is an alternative outcome for an unreviewed visit.

Only current venue Admins see Feedback Inbox. Queue and exact rating combine. Reception and four stars isolate A-014. One star has no matches. Clear filters returns to Inbox. L-023 expands in Arabic with Room B in both locales. A-008 is rating only. Remove results on access loss.

Open polish item: Arabic dates in Review Ready, Empty, Check, Saving, Invalid, Uncertain, Sent, Expired and Feedback Inbox, Expanded, Queue, Rating, Filtered retain Dec. Replace with ديسمبر and recheck RTL time order. Computer Use stopped before correction. Static review only. Verify real expiry, access, duplicate protection, pagination, filtering, TalkBack, large text and motion on Android. Session 04 visual review remains separate. Continue with [Session 09](SESSIONS.md#09) and integrate the Admin Reviews destination into provider navigation.

### 2026-12-19 · 09 · Provider setup

Verified 12/12 R-03 rows per locale and all seven D03 studies. All 273 previous IDs remain in the 309-screen project. MCP generation and editing returned “Precondition check failed.” Used the same signed-in V2 composer with DESIGN.md. Retried one failed venue group after confirming no additions. MCP listed no separate system. Some list entries lacked titles, so matched by ID and exported HTML title. Retrieved all 36 new MOBILE designs and inspected local Chromium renders at 390 × 884 in both directions after correcting corner styles and lookup error copy. All requests are accounted for.

| State | English | Arabic |
| --- | --- | --- |
| Membership Check | node_16538569093466329759 | node_2578531301157677564 |
| Membership Error | node_8899377652241323801 | node_3664662977855584911 |
| Customer Redirect | node_16433176678621026918 | node_13334469459094031567 |
| Provider Entry | node_11784849925168899464 | node_15110428684197334942 |
| Membership Removed | node_18123024137951815412 | node_504373665808926757 |
| Venue Empty | node_5062875600817994191 | node_15231677462986052920 |
| Venue Category | node_12452799973964877801 | node_5509472620585965168 |
| Venue Invalid | node_8544507392897895028 | node_9997081027773686097 |
| Venue Ready | node_3051367602551469861 | node_16734834906439067427 |
| Venue Saving | node_7027456263935223454 | node_9292734589337171334 |
| Venue Uncertain | node_7805955932924036209 | node_4011975953676874776 |
| First Queue | node_8333103422198593969 | node_18238640946630084946 |
| Admin Overview | node_14077013753726778597 | node_4142601732616290013 |
| Staff Assigned | node_9298783534872535449 | node_8688730576315259598 |
| Venue Edit | node_6902879452128047162 | node_6257305975364043106 |
| Venue Summary | node_7758703045641796734 | node_15960234201514176808 |
| Venue Member | node_5435219659651072359 | node_7241230407440790847 |
| Venue Restricted | node_9648421085422782989 | node_17777842461533923406 |

After Session 04 provider email verification, check membership before showing setup. A failed read offers retry without claiming membership is unchanged. Redirect Customers home. After confirmed removal clear the old workspace and restore both setup paths. Provider Entry leads to Venue Empty or Staff invite redemption.

Require at least one trimmed name, 2–80 characters per filled language, and one of the five categories. Preserve the valid name on error. Venue Ready → Venue Saving → First Queue grants immediate Admin access on confirmation. If the response is lost, check membership before offering manual retry. Never replay on reconnect. Venue Edit → Venue Summary changes only the English name from Nile Clinic to New Nile Clinic. Existing members cannot create a second venue and Staff cannot edit.

Use Admin Overview and First Queue as the navigation references for DS.02 in Session 18. Overview, Team, Analytics and Reviews mirror in Arabic. Reviews opens Session 08 Feedback Inbox. Setup progresses through Queue, QR and code, bilingual poster and Staff invitation. Staff Assigned shows Reception only, with desk access and personal settings. Lab remains outside this assignment.

Static evidence only. Validate live role routing, access loss, concurrent creation, retry behavior, text scaling, TalkBack and device contrast during implementation. No prototype or backend was connected. Session 04 visual review and Session 08 Arabic month polish remain open. Continue with [Session 10](SESSIONS.md#10) from Team and Join with invite, reusing Staff Assigned and Membership Removed.

### 2026-12-19 · 10 · Staff and invitations

Verified 18/18 R-04 states per locale and 12/12 D04 studies. MCP confirmed the original 309 screens and 48 additions for 357 total. Generation returned “Precondition check failed.” Used the signed-in composer in the same V2 project. No separate system was listed. Reviewed local Chromium renders of MCP HTML at 390 × 884. Invite Guard from 04 and Staff Assigned and Membership Removed from 09 were reused unchanged.

| State | English | Arabic |
| --- | --- | --- |
| Invite Guard | node_5566729675135691339 | node_8423763360181294695 |
| Staff Assigned | node_9298783534872535449 | node_8688730576315259598 |
| Membership Removed | node_18123024137951815412 | node_504373665808926757 |
| Team Roster | node_14581974825779817078 | node_16455203278760262356 |
| Team Assign | node_8148482184199907483 | node_14653689831522690408 |
| Team Remove | node_6108334759876157019 | node_12113854518718318558 |
| Team Revoke | node_15057616323319646991 | node_5707705122329851850 |
| Team Full | node_7393921287704582817 | node_1427913556684669417 |
| Invite Issued | node_7315737565737226804 | node_4214482231907546985 |
| Invite Fallback | node_16703294847219710920 | node_3085748321276106966 |
| Invite Empty | node_12589377439676011367 | node_7856661069915203970 |
| Invite Invalid | node_6355496301453921576 | node_3971659468425208310 |
| Invite Pending | node_5450027873178849198 | node_14288256169421947912 |
| Team Empty | node_11826799848814676988 | node_3622056690096850530 |
| Team Loading | node_9770072802012531768 | node_18119311413036752887 |
| Team Changed | node_3976700934796612768 | node_2427287759417412319 |
| Team Access | node_18423775540154544602 | node_17016089348200605161 |
| Team Saving | node_4771674863452775702 | node_5387103014311917782 |
| Redeem Empty | node_16928235431289729317 | node_17689262937118829347 |
| Redeem Ready | node_5196937265540945526 | node_5168630192655486712 |
| Redeem Check | node_13098393494284356093 | node_2851482542756314073 |
| Redeem Invalid | node_15808513566675545648 | node_1257739236734672070 |
| Redeem Uncertain | node_2238615963527476358 | node_13040239460356897713 |
| Invite No Queue | node_16952100197980148776 | node_5282853450378969136 |
| Invite Limit | node_7528370139684289164 | node_10174849680518374823 |
| Redeem Member | node_9112699370539730487 | node_9790306674741775378 |
| Redeem Success | node_16020247765436879183 | node_10287469277430003859 |

Team Roster shows Mona Ali on Reception and one pending invitation. Team Assign adds Lab while retaining at least one unarchived Queue. Confirm removal by name and clear the removed Staff workspace immediately. Revoke only unused invitations. Team Saving prevents duplicate actions. If redemption races revocation, refresh before acting again. Team Full is an independent example with eight Staff and two valid reservations. Rechecked the corrected View all 8 staff action in both languages. Admins do not consume a slot.

Invite Empty requires a Queue. With none, use Invite No Queue → Session 11 first Queue. Code-only and email are alternatives. An invalid address blocks email submission. Delivery failure or quota exhaustion after creation preserves the same single-use W4K9R2NP until 26 December 2026, seven days from issue. Share privately. Never regenerate on email failure. Recheck Admin access before showing codes. Team Access replaces both protected views.

Verified Service Provider → Redeem Empty → Ready → Check → Success → Staff Assigned. Trim and uppercase the eight-character invitation. Keep six-character Customer entry separate. Invalid, expired, used and revoked codes share the API-09 error. After interruption check membership before manual retry. Never replay on reconnect. Existing members return to their own workspace. Customers must sign out to use a Provider account.

Static evidence only. No prototype or backend connected. Test actual email delivery, expiry, races, access enforcement, input normalization, TalkBack, scaling and contrast on Android. Session 04 broader review and Session 08 Arabic dates remain open. Continue with [Session 11](SESSIONS.md#11) using First Queue, Admin Overview and Invite No Queue.

### 2026-12-19 · 11 · Queue configuration

Verified 12/12 R-05 rows per locale and all 11 D05 studies. The private V2 project retained 357 prior screens and added 23 pairs for 403 MOBILE screens. MCP generation and editing returned “Precondition check failed.” Used the same signed-in Stitch composer with DESIGN.md. The separate system list remained empty. Retrieved each addition through MCP and inspected local Chromium renders at 390 × 884. A stray canvas prompt became the bilingual Queue settings heading.

| State | English | Arabic |
| --- | --- | --- |
| Queue Access | node_13170070757864513245 | node_14112429403197298922 |
| Queue Archive | node_9297973594218557264 | node_3480895213869736451 |
| Queue Archived | node_181998588495453619 | node_13994551894828229185 |
| Queue Create | node_17458521086854186725 | node_5376939235836984301 |
| Queue Directory | node_10558258722389095662 | node_3487333147263697389 |
| Queue Draining | node_12480682823513414382 | node_5926434125911369099 |
| Queue Empty | node_17487157011823406555 | node_10363941983536364586 |
| Queue Full | node_16498551466699291448 | node_17588031591045071770 |
| Queue Impact | node_17597891085335040936 | node_181998588495451288 |
| Queue Invalid | node_9548440885824984193 | node_15886990560150650806 |
| Queue Limit Race | node_10183569694304410593 | node_14819159142664466531 |
| Queue Loading | node_776269298554401566 | node_10664237776609413752 |
| Queue New | node_8023244223317228506 | node_13242051996086846665 |
| Queue Open | node_1836970197956981576 | node_1848808657576682628 |
| Queue Paused | node_7832854357448381725 | node_5027705873888882456 |
| Queue Race | node_14011598448434255271 | node_17385771058291791685 |
| Queue Review | node_13531590536455644308 | node_9344928130419475328 |
| Queue Rules | node_16823457214669455279 | node_14976118876529048213 |
| Queue Saving | node_8254567808058529370 | node_18426903597882031944 |
| Queue Updated | node_4459778746443582707 | node_4437558759980728538 |
| Rules Loading | node_17836710109072213254 | node_14284069517685686811 |
| Rules Offline | node_5778784116363347706 | node_14431724933868165914 |
| Rules Uncertain | node_18047881012136106779 | node_6542064992034672314 |

Session 09 First Queue and Session 10 Invite No Queue lead into Queue Empty at zero of five. Queue New → Queue Create identifies Nile Clinic Reception before creation. On confirmation open its generated codes while Closed. From Admin Overview use Queue Directory for settings and codes. Every unarchived Queue counts, including Closed. At five, review eligible Queues. Refresh after a competing creation.

Require one or both trimmed names, 2–60 characters each. Normalize a unique prefix of 1–3 uppercase English letters among unarchived Queues. The Closed Lab edit previews LAB-001 before changing L to LAB. Open, Paused and Draining lock prefix and archive. Service duration 1–120 minutes, alert 1–10 people ahead, grace 1–10 minutes and capacity 10–500 or Unlimited use whole numbers. Defaults are A, 5, 2, 3 and Unlimited.

Queue Impact names Reception before applying all four changes immediately. At 24 non-canceled session Tickets, a cap of 20 preserves every place and blocks joins and walk-ins until the count falls below the cap or the cap increases. Check saved rules after interruption. Never replay on reconnect.

Archive is an independent Lab L example. Confirm by name only when Closed with zero active Tickets. Reopening blocks the change. Success returns to one of five, disables both entry methods and retains historical analytics. Archived settings are read-only for Admins. Clear all protected data on access loss.

Rechecked corrected Arabic counts in Queue Empty and Queue Archive and the localized preview and two-line offline banner in Rules Offline. Static review only. Test validation boundaries, live preview, permissions, races, offline recovery, code invalidation, TalkBack, scaling and contrast on Android. No motion playback, prototype or backend tested. Session 04 visual review and Session 08 Arabic dates remain open. Continue with [Session 12](SESSIONS.md#12) from Reception after creation, Directory Codes and archived Lab. Use sample QR artwork only.

### 2026-12-19 · 12 · Codes and posters

Verified 12/12 R-06 and R-07 rows per locale and all 13 D06/D07 studies. MCP confirmed the 403 prior screens and no separately listed system. generate_screen_from_text again returned “Precondition check failed.” The in-app browser pane was not signed in, so the owner directed work to the Claude in Chrome browser profile. The first account was not the owner, so the owner's Alia account was selected through Switch Account (project path `/u/2/`). Typed prompts stalled on mixed Arabic text and froze the tab once before anything was sent. After a reload, each prompt was pasted from the clipboard and queued in the composer. MCP list_screens confirmed 44 new MOBILE screens at 390 × 884, for 447 total with every prior ID present. MCP returned no screenshots or download URLs. Reviewed every pair on the Stitch canvas at 37–51% zoom and checked Codes Ready AR and Poster Proof AR HTML for `dir="rtl"`, Alexandria, mirrored back arrow, LTR codes and generic non-scannable SVG QR modules.

| State | English | Arabic |
| --- | --- | --- |
| Codes Ready | node_9379118733280231858 | node_6186039012596661920 |
| Codes Empty | node_5432253091215716483 | node_3663904811067767969 |
| Codes Loading | node_18292205857382747238 | node_668474115107865816 |
| Codes Saved | node_1519459573848711744 | node_15707987513229140743 |
| Save Failed | node_3172516654945892509 | node_6491531065889492394 |
| Save Denied | node_1721495740595882556 | node_5883967385785618023 |
| Replace Warning | node_12907237675240935377 | node_5575553413088883039 |
| Codes Replaced | node_14680878641979383614 | node_14211377382352525771 |
| Replace Uncertain | node_17243418297110654444 | node_2827795546979853469 |
| Codes Archived | node_10564400706163785726 | node_7646722625908906514 |
| Poster Proof | node_17608434932436472128 | node_538406362924942493 |
| Poster Empty | node_3051452488974722338 | node_7137975741371568236 |
| Poster Loading | node_1749612538356973948 | node_3485015386906647275 |
| Poster Destination | node_6140465236740285666 | node_8861794185072261754 |
| Poster Saved | node_5882643728219975230 | node_2079104933321745033 |
| Share Canceled | node_1395294652739860585 | node_5583674481863683220 |
| Poster Error | node_911715143359377793 | node_11124392017861848606 |
| Poster Denied | node_681198698050380078 | node_16172711335395447763 |
| Poster Access | node_10850804431591444028 | node_17189994860873452262 |
| Poster Staff | node_16245287064451834221 | node_8135844815947368922 |
| Poster Long | node_10069975111316727231 | node_17189994860873451435 |
| Poster One Name | node_15111405493441711841 | node_12266451252662726175 |

Every QR is generic artwork with a grey “SAMPLE · not scannable” ribbon. No live invitation, payload or Hosting URL appears. Session 11 Queue Create and Directory Codes lead to Codes Ready for Nile Clinic Reception while Closed. The pair stays together as K7 DM 3A with a read-aloud aid and the excluded 0, O, 1, I and L. Only Admins see Save QR image and Replace codes. Codes Saved writes Reception-QR.png to Pictures › Dawr. Save Failed and Save Denied keep the same codes and offer retry, another location or sharing.

Replace Warning names K7DM3A, states printed signs stop immediately and issued Tickets stay valid, and separates the red action from Keep current codes. Codes Replaced shows N8T3Q6 only after confirmation and says K7DM3A no longer works. Replace Uncertain hides both codes, locks export and offers Check current codes. Never repeat a replacement on reconnect. Codes Archived is the independent Lab example with a greyed QR, struck H4W7QT and no export.

Share or save poster → Poster Loading → Poster Proof → Poster Destination → Poster Saved. The A4 proof carries دور · Dawr, both Organization and Queue names, the SAMPLE QR with a clear quiet zone, “امسح للانضمام” and “Scan to join”, both code instructions and K7DM3A. PNG and PDF (A4) match AD-15. Generation stays on device. Share Canceled keeps the proof and claims no save. Poster Error saves nothing and leaves codes unchanged. Poster Empty withholds printing without a verified pair. Poster Denied offers another folder or sharing. Poster Staff gives Mona Ali Reception export only. Poster Access locks the unassigned Lab. Poster Long wraps Alexandria University names clear of the QR with P7XR4C. Poster One Name shows only the Arabic Queue name with M3HT8V.

Two in-place composer edits were rechecked on canvas with the same IDs. The Codes Loading caption now wraps without truncation. Poster Destination and Poster Denied show the full proof and SAMPLE ribbon behind their sheets. Poster Saved AR was confirmed at 51% to read حُفظ, the LTR file name, then في التنزيلات.

Static evidence only. Headers truncate long venue subtitles, while the proof shows full names. Validate real QR rendering and quiet zone at print size, RepaintBoundary PNG/PDF output, Android storage and share intents, cancellation reporting, code rotation races, Staff assignment enforcement, TalkBack, scaling and contrast on device. No prototype, backend or deployed fallback was connected. Session 04 visual review and Session 08 Arabic dates remain open. Continue with [Session 13](SESSIONS.md#13) from Staff Assigned, Queue Open and the Session 03 call states.

### 2026-12-19 · 13 · Live service desk

Verified 18/18 R-11, R-12 and R-13 rows per locale and all 20 D11–D13 studies. MCP confirmed the 447 prior screens, an empty system list and no desk designs. generate_screen_from_text returned “Precondition check failed.” The in-app browser pane was signed out (Stitch 404). After the owner signed in there, prompts were typed directly into the same V2 project's composer and queued. Arabic text typed cleanly in this pane, so no clipboard workaround was needed. MCP list_screens confirmed 44 new MOBILE screens at 390 × 884, for 491 total with every prior ID present. Screenshot fields were empty. Reviewed every pair on the Stitch canvas at 38–44% and checked the Absent Confirm AR export for `dir="rtl"`, Alexandria, isolated LTR A-014 and timers, and a red rather than coral destructive action.

| State | English | Arabic |
| --- | --- | --- |
| Desk Called | node_5415087401859756276 | node_9948725596034011597 |
| Desk Serving | node_5393528009913072388 | node_613214110308566032 |
| Absent Confirm | node_4343809441495010538 | node_9728103677791427580 |
| Desk Ready | node_8050497790398384345 | node_16074598557847992605 |
| Desk Empty | node_9039110933373587669 | node_15082708242831148123 |
| Desk Loading | node_16394966561941514536 | node_8433003701516391309 |
| Desk Missed | node_8311916045293899340 | node_17478862275982547965 |
| Desk Access | node_9404085689156220838 | node_4633673326666831795 |
| Walk-in Empty | node_16086222311746885606 | node_8371470920508277847 |
| Walk-in Issuing | node_17535627111811309744 | node_9545146226057743008 |
| Walk-in Added | node_16880812757884346169 | node_178332962001149909 |
| Walk-in Long | node_2334500739940889026 | node_12286653757945833142 |
| Walk-in Full | node_9728103677791427233 | node_14868789172410524059 |
| Walk-in Uncertain | node_6995066478554345807 | node_6506621526969165065 |
| Walk-in Access | node_4256695813631521142 | node_10643126576235623239 |
| Desk Changed | node_15720125386782713854 | node_3834982144141238686 |
| Desk Left | node_11875351835073626467 | node_17812338002728852086 |
| Service Restoring | node_17956122232680447883 | node_7950552568308038243 |
| Service Reminder | node_659881130830790485 | node_6902276389262918419 |
| Closed Elsewhere | node_4884873814573136638 | node_4229446538526730463 |
| Auto Closed | node_2879745081772901161 | node_17828195954473024410 |
| Midnight Closed | node_8674966895690057906 | node_11940577165825707280 |

The desk follows Session 09 Staff Assigned → Open desk for Nile Clinic Reception, prefix A, three-minute grace. Every desk screen keeps the header, Reception ▾ switcher with status chip, Today counts (Waiting, Served, Missed, Walk-ins), active visitor card, fixed action dock, Add walk-in and the ordered Waiting line in the same positions, so A-014 and the dock never move. Rows show only number, Display Name or walk-in label and a Walk-in badge. No emails appear. The Called A-014 Ali visit is the desk side of the Session 02 Called pass and is independent of the Cairo University journey.

Desk Called → Desk Serving → Desk Ready shows Start Serving replacing the 02:47 grace ring with 04:12 elapsed and Complete, then 6 min 20 s completion, served 12 → 13 and an enabled Call Next. Nobody is called automatically. Desk Called → Absent Confirm uses a separate red-outline Mark absent with Keep waiting. Desk Missed is grace expiry: amber banner, Missed (3), slot cleared and Call Next deliberate. Desk Empty disables Call Next while Add walk-in stays available. Desk Loading locks every action until the session, active Ticket and order resolve. Desk Changed (another operator already started A-014) and Desk Left (Customer left before service) refresh the slot and drop the stale action. Desk Access hides records and actions after assignment loss and is reused for R-13 desk-access loss.

Walk-in Empty → Walk-in Issuing → Walk-in Added issues A-020 with optional label “Nour – certificate pickup” (25/40, Arabic 18/40) into the same A sequence. The pending state locks the field, Issue and Cancel. Walk-in Full blocks at 20 of 20 while keeping places. Walk-in Uncertain requires Check the line before another issue and never replays on reconnect. Walk-in Access blocks the unassigned Lab. Walk-in Long is an independent busy-day example with A-1000 unbroken, a read-aloud aid and the no-app-alert note.

R-13 reuses Desk Serving before the threshold and Desk Empty with nothing Serving. Service Restoring reloads the saved start time with Complete locked. Service Reminder at 31:04 shows a quiet amber banner while Complete stays in place, with no modal. Closed Elsewhere removes the obsolete Complete after the 4-hour closure. Auto Closed (9:12 AM → 1:12 PM Cairo) and Midnight Closed (A-087, next morning, 11:20 PM → 12:00 AM daily reset, Reception Closed, numbering restarts at A-001) are distinct receipts. Both exclude the duration from estimates and average service time. The Customer sees ordinary Completed: reuse Session 02 Completed Plain (node_2201815031636496393 / node_13464014564958299835).

One composer edit updated three screens in place, and the same IDs were rechecked on canvas. Walk-in Added EN and AR were compacted so all six rows fit with A-020 highlighted last and the Read it aloud pill beside the list heading. Walk-in Issuing EN changed its counter from 24/40 to 25/40.

Static evidence only. Validate single active slot enforcement, grace timer accuracy and server-side auto-skip, competing-operator and leave races, walk-in idempotency and capacity, 30-minute reminder timing, 4-hour and Cairo-midnight closure, metric exclusion, TalkBack, scaling and contrast on Android. Long Arabic walk-in labels truncate in rows; confirm wrapping or a details view during implementation. No prototype, motion playback or backend was connected. The CSV rewrite normalized redundant quoting on some untouched rows without changing values. Session 04 visual review and Session 08 Arabic dates remain open. Continue with [Session 14](SESSIONS.md#14) from Desk Empty, Desk Missed, Midnight Closed and Session 11 Queue Paused and Queue Draining.

### 2026-12-19 · 14 · Session controls and recall

Verified 18/18 R-14 and R-15 rows per locale and all 14 D14/D15 studies. MCP confirmed the 491 prior screens and an empty system list. generate_screen_from_text returned “Precondition check failed.” Queued 13 prompts in the signed-in V2 composer in the in-app browser pane. MCP list_screens confirmed 52 new MOBILE screens at 390 × 884, for 543 total with every prior ID present. Screenshot fields were empty. Reviewed every new screen on the canvas at 55%. Checked the Recall Busy AR export for `dir="rtl"`, Alexandria, the correct علي spelling, isolated LTR codes and disabled Recall buttons. Desk Access from Session 13 was reused unchanged for Live Queue access loss. Midnight Closed was reused as the Serving receipt for the Cairo reset.

| State | English | Arabic |
| --- | --- | --- |
| Session Closed | node_12629857322240052251 | node_7515021979405544353 |
| Start Confirm | node_1858467497867363298 | node_1111291177573034999 |
| Session Loading | node_433125924834951813 | node_10894372660709160631 |
| Session Open | node_13524814298293073968 | node_16604437232469967649 |
| Pause Confirm | node_5618690219701496711 | node_114021709866740684 |
| Session Paused | node_3455275709204151024 | node_5681300317378922573 |
| Session Conflict | node_6354384043425149790 | node_17265315823065503346 |
| Day Reset | node_7857496876814779690 | node_1865765925676330282 |
| Desk Access | node_9404085689156220838 | node_4633673326666831795 |
| Midnight Closed | node_8674966895690057906 | node_11940577165825707280 |
| Close Empty | node_4482993689822746298 | node_1046825435395586471 |
| Close Loading | node_4315496952656517195 | node_2030504113144780399 |
| Close Choice | node_6168667041664097468 | node_5691560016914436556 |
| Cancel Confirm | node_5866290180089515858 | node_16038082591637339482 |
| Cancel Receipt | node_5363313121085237951 | node_7584578409107710018 |
| Close Blocked | node_15551376111963344372 | node_119885496052386375 |
| Close Access | node_8846501134786728887 | node_16269704690680816068 |
| Close Offline | node_16733205287299769289 | node_8947657622528218114 |
| Drain Progress | node_10253261011078655443 | node_7524813578087227628 |
| Missed Empty | node_1768923356008947895 | node_5276768673458947405 |
| Missed Loading | node_10241882501695970760 | node_2687010760015696338 |
| Missed List | node_486214278008524600 | node_14804132257339444750 |
| Recall Done | node_4672312613260775637 | node_15857619576518951144 |
| Recall Conflict | node_15044055669723631987 | node_12870616645248069643 |
| Missed Access | node_8228737182380575728 | node_1641787639328274093 |
| Recall Paused | node_6021126815465134805 | node_13799915195700906712 |
| Recall Busy | node_4070427384298396995 | node_8160910441699394677 |
| Recall Expired | node_17445304380578269569 | node_14082073716565814171 |

All desk screens keep the Session 13 header, Reception ▾ status chip, Today counts and service dock. A separate Session card holds Pause intake, Resume intake and Close queue…, apart from Call Next, Complete and Add walk-in. Chips read Open (mint), Paused (cream), Draining تصريف (cream hourglass) and Closed (grey). The Reception morning sample matches Desk Missed: A-015 to A-019 waiting, 12 served, 3 missed, next ticket A-020.

Session Closed → Start Confirm → Session Open opens intake and restarts at A-001. Session Open → Pause Confirm (5 Waiting, 0 Called, 0 Serving, places kept, app customers updated) → Session Paused keeps the same five rows and A-020. Call Next stays available, walk-ins are paused, and Resume intake returns to Session Open. Session Loading locks every transition until the session is confirmed. Session Conflict reports an Admin pause at 11:42 AM from another device. The tap was not sent, the only action is Refresh session and nothing replays. Day Reset (Saturday 19 December, Cairo) summarizes A-087 Serving auto-closed, A-088 Called and A-089 to A-091 Waiting canceled with app alerts, Closed until started and numbering from A-001.

Close queue… → Close Choice for the afternoon sample shows 2 Waiting, 1 Called and 0 Serving. The two outcomes are separate cards: Finish remaining (drain, coral) and Cancel remaining… (red outline), plus Go back. Cancel Confirm lists A-031 Laila M. Called, A-032 Hassan R. and walk-in A-033 Youssef Waiting, says it cannot be undone and uses a red action. Cancel Receipt shows Closed at 4:40 PM, three canceled, two app alerts and an instruction to tell the walk-in at the desk. Close Empty shows zero affected visits. Close Loading shows skeleton counts with both outcomes locked. Close Blocked keeps cancellation locked while A-031 is Serving, makes Back to A-031 primary and offers Finish remaining instead. Close Access hides records and leaves the queue unchanged. Close Offline locks both outcomes with last sync 4:38 PM, and taps are never sent later. Drain Progress shows Draining since 4:30 PM with 2 left (1 Waiting, 0 Called, 1 Serving), Complete on A-032 and intake stopped. It never says Closed.

Missed is a separate Waiting | Missed tab, and missed rows carry an amber badge with the time missed. Missed List keeps the desk free with “Nobody is called until you act” and enables Recall on A-014, A-011 (walk-in) and A-009. Recall Done drops Missed from 3 to 2 with a highlight. A-014 shows Recalled and Called with a full 03:00 grace ring, Ali was alerted, and the actions are Start Serving and red Mark absent. The Customer side reuses Session 02 Recalled and Session 03 Recall Start and Recall End. Recall stays unavailable while Missed Loading checks eligibility. Recall Conflict (A-015 called first on another device, A-014 stays Missed, nothing sent), Recall Busy (finish A-016 first), Recall Paused (resume intake first) and Recall Expired (18 Dec session ended at the Cairo reset, read-only, no Recall control) each state the reason. Missed Empty has no recall control. Missed Access hides all Lab data.

The Stitch daily limit of 400 credits stopped one in-place correction on 2026-12-19. No credits were purchased. The three polish edits were applied in place on 2026-12-20; see the entry below. Session Closed has a large empty gap above its card. The fifth waiting row in Session Open AR and Session Paused falls below the 884 px fold and needs normal list scrolling.

Static evidence only. Validate pause, resume, drain auto-close, cancel-remaining with the Serving guard, Cairo midnight reset timing, numbering restarts, remote status conflicts, recall eligibility and single-slot enforcement, fresh grace timing, app alert delivery, offline locking with no replay, TalkBack, scaling and contrast on Android. No prototype, motion playback or backend was connected. The CSV writer kept every key and column. Session 04 visual review and Session 08 Arabic dates remain open. Continue with [Session 15](SESSIONS.md#15) from Admin Overview, Desk Ready Today counts and Day Reset.

### 2026-12-20 · 14 · Polish edits

MCP `edit_screens` still returned “Precondition check failed”, so the three edits ran in the signed-in Stitch composer. Each edit changed only the named text and kept every screen ID. Stitch reported the screens as updated, not added. The live HTML of all six screens was downloaded through MCP and checked.

| Edit | Screens | Result |
| --- | --- | --- |
| Button spacing | Close Blocked AR `node_119885496052386375` | The button reads العودة إلى A-031, and only A-031 is LTR-isolated. |
| Arabic time order | Missed List AR `node_14804132257339444750`, Recall Busy AR `node_8160910441699394677`, Recall Paused AR `node_13799915195700906712` | Only 10:52, 10:31 and 10:14 sit in LTR spans, and ص follows each time. |
| Waiting line sample | Recall Done EN `node_4672312613260775637`, Recall Done AR `node_15857619576518951144` | Rows match Session Open: A-015 Ahmed (walk-in, ID renewal), A-016 Mona S., A-017 Karim H., A-018 walk-in, A-019 Sara. Times are replaced by #1 to #5 pills, and the Arabic names match Session Open AR. |

Tracker totals are unchanged at 174/228 per locale and 136/186 component studies. Session Closed spacing and the below-fold fifth waiting row remain cosmetic notes. Continue with [Session 15](SESSIONS.md#15).

### 2026-12-20 · 15 · Admin and Staff reporting

Verified all 12 R-19 rows per locale and D19.01–10. MCP confirmed owner access, the reference pair, 543 existing screens and no separately listed system. Generation and targeted editing both returned “Precondition check failed.” Used the signed-in Brave composer in the same V2 project. MCP confirmed 579 screens including every original and 36 new MOBILE designs at 390 × 884. Matched missing inventory titles by HTML title and file ID. Screenshot fields were empty, so inspected rendered MCP HTML at the design dimensions in paired previews. Rechecked the comparison and Arabic text edits in place.

| State | English | Arabic |
| --- | --- | --- |
| Report Week | node_16336991828333435234 | node_6951191351818887843 |
| Report Compare | node_4799678306191187574 | node_9528297472997619068 |
| Report Hours | node_5383467771274410277 | node_5734541670841536447 |
| Report Math | node_6607335767421473724 | node_3486512005779155015 |
| Report Scope | node_11891501139533722491 | node_9407462558874247948 |
| Report Archive | node_13482069687360617007 | node_4590096497898891043 |
| Report Loading | node_9191054811141564204 | node_13533459223430259752 |
| Report Error | node_1496752697941325891 | node_9000427018229087692 |
| Report Empty | node_15502286254692472452 | node_12910588612042359161 |
| Report Access | node_383570932639610578 | node_17615644864372002071 |
| Daily Desk | node_5412793233548028648 | node_13244476694888082962 |
| Daily Guard | node_3825902998432133624 | node_3146868014270968828 |
| Daily Loading | node_10426272676030831490 | node_14462006327113464837 |
| Daily Stale | node_3659613320662434896 | node_1278818113112025982 |
| Daily Quiet | node_860541231878325473 | node_10804554869871713183 |
| Daily Reset | node_773953515024957702 | node_11325587855692124538 |
| Daily Missed | node_12299417466632150680 | node_8776196811920969190 |
| Daily Recalled | node_5053801628985072572 | node_8023213628964179789 |
| Desk Access | node_9404085689156220838 | node_4633673326666831795 |

Admin Overview → Analytics → Report Week shows all Queues over seven days. Report Scope switches between all, Reception, Lab and archived Pharmacy. Refresh the entire selection together. Report Loading and Report Error preserve Today and Reception without previous figures. Retry uses the same filters. Report Empty replaces charts and comparisons with localized guidance. Report Archive keeps 30-day Pharmacy history with two automatic closures, nine minutes of wait, no qualifying service durations or rate denominators and no operations. Report Access removes reports and Admin navigation.

Report Math counts 120 manual completions and six auto-closures as 126 served. Wait averages eight minutes from joining to service across all served. Service averages four minutes for valid manual durations only. Completion is 120 ÷ (120 + 3 missed + 2 canceled) = 96%. R-19 leaves the missed denominator implicit. The design uses the same 125 eligible outcomes for 3 missed (2.4%). Confirm before implementation. Report Compare weights wait by served (84 × 7 + 42 × 10) ÷ 126. Completion combines 80/84 at Reception and 40/41 at Lab. The denominators exclude automatic closures.

C8 uses Cairo service start time. Tap or focus should expose the hour and count. Report Hours shows all 24 text entries including zeros. Both tables sum to 126 and peak at 10:00 with 24. Keep zero hours navigable and allow single-column reflow at large text.

Daily Desk is the R-19 reference for the Session 13–14 Today strip. Replace the earlier Walk-ins total with Canceled while retaining row badges and Add walk-in. The independent A-044 example shows 12 Waiting, 38 Served, 3 Missed and 2 Canceled for assigned Reception only. Daily Guard retains those counts after a restricted link. Reuse Session 13 Desk Access for assignment loss. No Staff history, comparison or Admin tabs. Daily Loading withholds numbers. Daily Stale freezes 04:12 with last sync 11:42 Cairo and locks changes until refresh. Never replay a tap. Daily Quiet is Open with confirmed zeros. Daily Reset is Closed at the Cairo day change, next A-001. Daily Missed → Daily Recalled reduces Missed from 3 to 2 and restores A-014 with 03:00. Keep the action dock stable as C5 updates rows. Skip transitions for reduced motion.

Static review only. Test filter changes, C8 tap and focus, TalkBack, contrast, enlarged type, scrolling, actual recall and Cairo rollover, stale recovery and assignment enforcement on Android. No prototype, backend or motion playback tested. Session 04 visual review and Session 08 Arabic month polish remain separate. Continue with [Session 16](SESSIONS.md#16) using Daily Loading, Daily Stale and Desk Access alongside the Customer offline references.

### 2026-12-20 · 16 · Offline recovery

Verified 12/12 R-18 states per locale and D18.01–07. MCP confirmed the existing V2 project, owner access, both Waiting references and no separately listed system. Generation returned “Precondition check failed.” The signed-in Stitch composer created 22 MOBILE screens in the same project. MCP returned all 579 prior IDs plus these 22 (601 total). Inspected paired renders of MCP HTML at 390 × 884 because screenshot fields were empty. The last four pairs below are reused.

| State | English | Arabic |
| --- | --- | --- |
| Visit Offline | node_11110418348410677407 | node_7245485789974131374 |
| Visit Saved | node_13377144340791601424 | node_16978865252380180800 |
| Visit Checking | node_18339747732780687486 | node_7720987656955323054 |
| Visit Failed | node_16506173307544874122 | node_9116161941854866305 |
| Visit Expired | node_2313716916382851667 | node_2662608596517979491 |
| Offline Zero | node_16340331949145836060 | node_17144914645068481346 |
| Desk Offline | node_16468704560289247961 | node_3609823115885335240 |
| Desk Saved | node_5846878325129066495 | node_16506070612961499957 |
| Desk Checking | node_16512352615528057746 | node_12831582570228008859 |
| Desk Failed | node_12937069092372226691 | node_5088553814488702356 |
| Desk Revoked | node_16555137336135955687 | node_396576373895575659 |
| Desk Replaced | node_17314123499695605886 | node_9623410749575884076 |
| Home Offline | node_14831145504739107453 | node_2235729801817667991 |
| Desk Access | node_9404085689156220838 | node_4633673326666831795 |
| Daily Stale | node_3659613320662434896 | node_1278818113112025982 |

Visit Offline and Desk Offline withhold results before first sync. Visit Saved and Desk Saved are the C4 references for the earlier Home Offline and Daily Stale layouts. Keep the wrapping offline notice above the snapshot. Announce connectivity changes once, keep repeated attempts silent and use static progress for reduced motion. Last sync is 10:42 for the Customer and 11:42 Cairo at Reception. Preserve that timestamp during Checking and Failed in implementation, where the designs shorten the banner. Keep the desk gear disabled even though its icon remains dark.

A-014 was Waiting in fourth place with three ahead. A call may have occurred since sync. Offline Zero is a separate last-confirmed Called snapshot. Freeze estimates, C1 position and C2 grace. Never infer Missed at 00:00. Visit Expired hides all records until sign-in. Desk Revoked clears venue data and routes to provider home. Desk Access only illustrates loss of a single assignment while membership remains valid. Hide all revoked Queue details immediately and use the data-free recovery layout whenever access is uncertain.

Desk Saved freezes A-044 at 04:12 and keeps the first two waiting rows in order. Lock Join, Leave, walk-ins, Call Next, Start Serving, Complete, Mark absent, Recall, session and configuration changes, including open dialogs. Desk Checking verifies assignment, session, active Ticket and the previous completion. Desk Failed and Visit Failed retry reads only. **No action replays on reconnect.** Refresh automatically without restart. Keep the warning and locks until fresh authorized state arrives. Desk Replaced confirms the old completion, then requires review of newly Called A-001 and a fresh decision. Never apply the old tap to the new Ticket. Resume C5 row updates only against confirmed identities.

Static design evidence only. Test TR-06 and NFR-02 (95% within two seconds), offline enforcement, reconnect races, server Auto-Skip, session changes, access removal, TalkBack, contrast, enlarged text and motion on Android. No prototype or backend connected. Session 04 review and Session 08 Arabic month polish remain separate. Continue with [Session 17](SESSIONS.md#17) using Visit Expired, Desk Revoked and the uncertain-result patterns.

### 2026-12-20 · 17 · Account and venue deletion

Verified 12/12 R-02 states per locale and all seven D02 studies. MCP confirmed the private V2 project, both Waiting references and no separately registered system. Generation and editing returned “Precondition check failed.” Used the signed-in Stitch composer in the same project. MCP retained all 601 prior IDs and returned 38 new MOBILE screens, 639 total. The initial venue requests did not produce retrievable confirmation and unknown-result pairs. Use Closure Final and Closure Unknown below. Retrieved each screen and inspected rendered HTML at 390 × 884 because screenshot fields were empty. Rechecked both pending pairs after removing unsupported progress stages and three Arabic account views after localizing the 24-hour unit.

| State | English | Arabic |
| --- | --- | --- |
| Account Ready | node_14561678867183431518 | node_5260400132383184420 |
| Account Blank | node_15955775410654526738 | node_6450159696876583443 |
| Staff Exit | node_8735744425796800136 | node_5751100484186486778 |
| Account Checking | node_7472206633534669539 | node_15784792765177792805 |
| Account Pending | node_6056195687746634790 | node_9525713793612685582 |
| Account Owner | node_3476343844181952468 | node_18418203934037896450 |
| Venue Denied | node_12564642461740839345 | node_12970281951844096681 |
| Account Login | node_12745431026294107073 | node_1593480822289296112 |
| Account Uncertain | node_1975066225325774670 | node_15845755993601153946 |
| Venue Checking | node_588720247862592690 | node_13753332536694026458 |
| Venue Draining | node_12850724446344052275 | node_4905465046461865271 |
| Venue Reopened | node_8088911630220633132 | node_7639467645493381673 |
| Venue Login | node_15344639090987397352 | node_11571936902426608575 |
| Venue Pending | node_2692972120906434280 | node_10720605377168284303 |
| Venue Receipt | node_16157003782467228878 | node_421501927209919834 |
| Account Receipt | node_16449986809646960799 | node_998138765386467779 |
| Venue Canceled | node_8986413526686414251 | node_14883889602569098116 |
| Closure Final | node_14795978419648396657 | node_222511403440138505 |
| Closure Unknown | node_4150798037847103694 | node_1757969088382179922 |

Settings → Account Checking → Account Blank → Account Ready or Staff Exit. Cancel before submission returns to Settings unchanged. Waiting A-014 and Called C-007 cancel immediately on confirmed deletion. Service underway is excluded. Staff lose membership and Reception access while Nile Clinic stays active. Account Receipt shows signed-out Welcome, two canceled turns, anonymized history and the 24-hour erasure window. Use the ordinary Welcome after dismissing the receipt.

Account Owner is an independent zero-Staff example. Ownership alone blocks personal deletion. Follow TR-12 and API-03/06 over the PRD transfer assumption. No transfer in v1. Venue Denied withholds records. Venue Checking → Venue Draining waits for Reception’s two remaining visits. Venue Reopened clears confirmation and routes to Reception with three waiting. Require every Queue Closed or already Archived and no active visits. Closure Final names Nile Clinic, three Staff losing access, revoked invitations, two archived Queues and invalidated QR and join codes. Venue Canceled preserves access. Venue Receipt returns to Settings with no Organization owned and the personal account active. Require a separate personal decision.

Both flows require sign-in within five minutes and exact uppercase LTR DELETE. Clear confirmation after expiry. Pending locks actions. Account Uncertain and Closure Unknown offer a status read only. Never replay a submission. Keep the hourglass static for reduced motion and announce the result once.

Static review only. No deletion invoked, backend connected or prototype tested. Validate sign-in freshness, exact input, Android Back, identity and Queue races, status reconciliation, 24-hour erasure, RTL scaling, contrast and TalkBack in implementation. Session 04 visual review and Session 08 Arabic month polish remain open. Continue with [Session 18](SESSIONS.md#18). Use the pending, denied and receipt pairs for the shared pattern audit.

### Session 04 · Google button style revision

The user approved the Google mark specifically for Continue with Google. This overrides the general third-party mark exclusion for that button. Updated the English and Arabic Register Ready, Register Invalid, Sign In, Sign Pending, Sign Failed, Google Declined and Google Canceled designs in place. The 14 original IDs above remain valid. Verified the rendered black background, white text and leading multicolor G at 390 × 884 in both directions. Sign Pending remains disabled. Retry Google and Connecting retain their separate treatments. This button review leaves broader Session 04 verification and tracker totals unchanged.

### 2026-12-20 · 18 · Shared patterns and accessibility

Verified all 15 DS studies. Components now stand at 175/186; the remaining 11 D01 rows stay generated until the Session 04 review, with a reconciliation note on each. Coverage is unchanged at 210/228 per locale, since Session 18 owns no coverage rows. MCP confirmed the private V2 project, owner access, 639 screens all referenced in coverage and still no separately listed system. `generate_screen_from_text` returned “Precondition check failed”, so the signed-in Stitch composer in the in-app browser pane created 12 MOBILE screens and four in-place edits. The final inventory is 651 screens with every prior ID present. Screenshot fields stayed empty. Read 18 exports in full through MCP `download_file` and reviewed all 12 new screens rendered on the canvas at 30% after the fixes.

| Example | English | Arabic |
| --- | --- | --- |
| Dark Ticket | node_13814367630991281617 | node_4120688640140126550 |
| Dark Desk | node_2547888382215798231 | node_2848917753358758795 |
| Large Called | node_17269301642373852843 | node_14783440627738124284 |
| Large Desk | node_13602149790862506214 | node_1960927505936590104 |
| Focus Desk | node_138737086072333455 | node_9445167671744828659 |
| Focus Home | node_5853404889512732711 | node_9901263647025943832 |

These are DS evidence, not coverage rows. In-place fixes kept every ID:
- **Settings Saved EN/AR.** Unselected radio #DDDDDD (1.36:1) → #606060, and a 48 px back button with a focus outline. Both Settings Populated coverage rows note the change.
- **Dark Ticket.** The Waiting chip is now neutral.
- **Dark Desk.** Coral Called chip, 48 px controls and a separated Mark absent.
- **Focus Home.** Neutral Waiting chip, coral selected icon and a Dawr / دور header.

All checked in re-downloaded HTML or on the canvas.

Findings and DS evidence are in [ACCESSIBILITY.md](ACCESSIBILITY.md):
- Every light text pair passes AA.
- The Ticket د identity is consistent: an LTR SVG with a localized `role="img"` name, upright everywhere except the M1 frame.
- Customer and Admin navigation mark the selected tab without relying on color. Staff have one workspace with no Admin leak.
- Dark mode needs its own status pairs (#7FD8A8, #FFC266, #FF8A95). Light red and green fall to about 2.7:1 on #121212, and the #181818 pass would vanish on #121212 (1.06:1).
- At 200%, the Ticket number stays on one line, the grace ring becomes a labeled bar, counts reflow 2×2 and the dock pins with 16 dp clearance.
- C1–C8 and M1–M5 are mapped to screen IDs with reduced-motion end states.

Open risks:
- Only two dark pairs exist.
- Divider-gray control boundaries remain on other forms.
- Focus styling is inconsistent across provider exports.
- Visual controls of 32–44 px need padded hit areas.
- The grace ring lacks semantics, and the brand name may be announced twice.
- Exports have no reduced-motion variants.
- Desk rows and Admin lists truncate.
- Arabic count numerals are mixed.

Real-device checks are listed in ACCESSIBILITY.md. Static review only: no prototype, Flutter build, TalkBack, scaling, motion playback or backend was tested. The Session 04 visual review and Session 08 Arabic month polish remain open. Continue with [Session 19](SESSIONS.md#19). Use the motion table in ACCESSIBILITY.md for the M1–M5 and C1–C8 end states.

### 2026-12-20 · 19 · Journey and motion review

Reconciled the live Stitch project via MCP (`get_project`, `list_screens`, `list_design_systems`) and audited all six PRD flows in English and Arabic. Owner access to DESIGN_V2 project `1284549026810508285` is unchanged with **651** `MOBILE` screens at `390 × 884`, empty screenshot fields, and no separately listed design system (`node_1575235497603977428` remains the V2 document). All 639 coverage IDs and all 12 Session 18 DS screens resolve in `list_screens` (0 missing). Added `Focus Desk` (`node_138737086072333455` / `node_9445167671744828659`) to `DS.02` in `components.csv`, bringing CSV tracker coverage to 651/651 live IDs. Verified counts remain `210/228` EN and `210/228` AR in `coverage.csv` (36 Session 04 R-01 rows remain `generated`) and `175/186` in `components.csv` (11 D01 rows remain `generated`).

Tested Stitch MCP capabilities directly: `edit_screens` on `Feedback Inbox EN` (`node_8950962010371505871`) returned `Precondition check failed.` (matching Sessions 01–18 on V2 projects), and all 18 Stitch MCP tool schemas expose **no** interactive prototype-linking or playback API (`update_project` supports canvas layout only). No screens were added, modified, or deleted.

Downloaded and parsed 18 hub HTML exports across Customer, Staff, and Admin (`Admin Overview` EN/AR, `Staff Assigned` EN/AR, `Queue Directory` EN, `Desk Ready` EN, `Session Open` EN, `Daily Desk` EN, `Team Roster` EN, `Report Week` EN, `Feedback Inbox` EN/AR, `Poster Staff` EN, `Home Active` EN, `Completed Eligible` EN, `History Visits` EN, `Settings Saved` EN, `Account Owner` EN, `Role Open` EN, `Welcome` EN). Wrote [FLOWS.md](FLOWS.md) containing:
- End-to-end bilingual traces for all six PRD flows (happy paths, alternate outcomes, errors, races, offline/access guards, and back paths) with exact EN/AR screen IDs, clearly tagging Session 04 screens as `[S04-gen]`.
- Six shared-surface reconciliations (`SR-01`–`SR-06`):
  - `SR-01`: Session 08 `Feedback Inbox` (`node_8950962010371505871` / `node_7682012926930352159`) lacks the DS.02 4-tab Admin bottom bar and `Settings` gear present on `Admin Overview`, `Team Roster`, and `Report Week`.
  - `SR-02`: `Staff Assigned` (`node_9298783534872535449` / `node_8688730576315259598`) and Live Queue desks lack a visible trigger to open `Poster Staff` (`node_16245287064451834221` / `node_8135844815947368922`).
  - `SR-03`: Three-way `Live Queue` desk convergence across Session 13 (`Walk-ins` strip, no Session card/Missed tabs), Session 14 (`Walk-ins` strip + Session card), and Session 15 `Daily Desk` (`Canceled` strip per R-19 + `Waiting | Missed` tabs, no Session card).
  - `SR-04`: `Admin Overview` Queue rows need clear dispatch between `Open desk` and `Queue Directory` (`Settings` / `Codes` / `Archive`), and `Live Queue` needs an explicit Back path for Admins.
  - `SR-05`: `Settings Saved` (`node_9968741232073033938` / `node_9054685805064123550`) hides Customer bottom tabs and shows a Customer `A-014` pass that must be omitted for Providers; Admins also need a direct `Delete organization` entry alongside the `Account Owner` guard.
  - `SR-06`: Preserve `Last synced` timestamp across `Checking`/`Failed` C4 banners, wire `API-31` Remote Config startup gate on launch, and render `TR-15` `rate_limited` countdowns inline.
- Full `M1–M5` and `C1–C8` motion/interaction matrix with triggers, start/settled EN/AR screen IDs, reduced-motion alternatives (`MediaQuery.disableAnimationsOf`), and runtime checks.
- Exact manual prototype connection tables (`P-C01`–`P-C12`, `P-A01`–`P-A07`, `P-S01`–`P-S07`), explicitly marked **untested**.

Static design review only: no prototype playback, Flutter routing, Firebase Callables, Access Rules, FCM delivery, timers, offline locks, or reduced-motion runtime behavior was tested. Session 04 visual review, Session 08 Arabic month polish, Session 18 accessibility risks, and `SR-01`–`SR-06` repairs remain open. Continue with [Session 20](SESSIONS.md#20).

### 2026-12-20 · Pre-Session 20 remediation

MCP confirmed the DESIGN_V2 project, `OWNER` role, 651 `MOBILE` screens at 390 × 884 and no separately listed design system. All 651 IDs appear in the trackers, with none missing or orphaned. `get_project` reports `visibility: PUBLIC` and sharing `ANYONE` / `READER`, which differs from the “private” note above. Sharing was left unchanged; the owner should confirm it is intended. `edit_screens` again returned “Precondition check failed.” MCP `update_screen` (HTML only) accepted exact in-place edits, so no composer, generation or credits were used. The browser pane was not signed in to Stitch, so the canvas was not viewed. Evidence comes from MCP re-downloads rendered in local headless Chrome.

**Session 04 visual review.** Downloaded all 54 R-01 exports with `download_file` and rendered each at 390 × 884. Inspected all 27 EN/AR pairs, plus automated checks for overflow, clipped text, Apple controls and Google button styles. Results:
- No clipping and no horizontal overflow.
- Arabic is RTL with mirrored back arrows. Codes, emails and the `2–50` range are LTR-isolated.
- Copy is idiomatic Egyptian Arabic.
- Role Open, Register Invalid, Name Missing, Reset Empty/Invalid, Session Check and Reset Offline show locked actions.
- Reset Inbox wording stays neutral (“If an account matches…”).
- No Apple controls appear.
- Every Continue with Google button is black with white text and the multicolor G, leading in English and on the right in Arabic.

One defect: Sign Pending EN `node_10450263125925045038` / AR `node_9550403971452214328` marked the Google button `disabled`, but the inline black style made it look active. Added `opacity:.38` in place. The re-download matches and the render shows a visible lock. Upgraded 36 R-01 rows (18 EN, 18 AR) and D01.01–11 to verified.

**SR-01 · Feedback Inbox** EN `node_8950962010371505871` / AR `node_7682012926930352159`. Kept the private notice, filters, cards and styles. Replaced the top Back arrow with the Admin Overview header: د mark, Reviews / التقييمات with Nile Clinic / عيادة النيل, and a 48 px Settings gear. Added the 4-tab Admin bar copied from Admin Overview, made sticky. Reviews / التقييمات is selected with the coral top marker, filled icon, bold dark label and `aria-current="page"`. Arabic dates read ديسمبر.

**SR-02 · Staff Assigned** EN `node_9298783534872535449` / AR `node_8688730576315259598`. Kept the Staff header, the single Reception card and no Admin navigation. Added an outlined 48 px pill, “Share / save poster” / “مشاركة أو حفظ الملصق”, beneath Open desk to reach Poster Staff. Its #606060 border avoids the #DDDDDD boundary risk. No Save QR image or Replace codes.

**Session 08 Arabic months.** Replaced `Dec` with ديسمبر on Review Ready, Empty, Check, Saving, Invalid, Uncertain, Sent and Expired, and on Feedback Expanded, Queue, Rating and Filtered (IDs in the 08 table). Each date now runs RTL as `<bdi>18</bdi> ديسمبر <bdi>11:40</bdi>`, with the month in Alexandria.

**Verification.** Re-downloaded all 18 edited screens: each is byte-identical to its patch, and each was re-rendered at 390 × 884. The 13 Arabic Review/Feedback exports hold 0 `Dec` and 22 ديسمبر. `list_screens` afterwards: 651 screens, 0 missing, 0 added, 0 orphaned. Counts: coverage 228/228 EN and 228/228 AR, components 186/186.

**Still open.** These are Flutter handoff items, with no new screens:
- `SR-03`–`SR-06`.
- The Session 18 runtime checks: dark theme status pairs, global focus styling, input borders, 48 dp hit areas (language toggle and links on sign-in measure 18–31 px), TalkBack, reduced motion and large text.
- Prototype playback.

Feedback Expanded, Queue, Rating, Filtered, Empty, None, Loading, Error and Access keep the Session 08 back-arrow shell. Flutter should reuse the repaired Reviews tab scaffold. Continue with [Session 20](SESSIONS.md#20).

### 2026-12-20 · 20 · Final audit and delivery

Completed the final Stitch audit and produced [DELIVERY.md](DELIVERY.md).

- **Live Stitch reconciliation (`StitchMCP`):** Legacy `stitch` MCP returned `Unauthorized`; connected `StitchMCP` V2 endpoint confirmed `OWNER` access to `DESIGN_V2` project `1284549026810508285` (`Dawr  -Android Application`, `visibility: PUBLIC`, `sharingSettings: ANYONE / READER` — left unchanged per runbook; owner to confirm intended visibility). `canvas_list` (`nextPageToken: null`) returned **661** total canvas nodes: **651** `SCREEN` nodes (all `390 × 884` `MOBILE`), **1** `DESIGN_SYSTEM` node (`node_1575235497603977428`, `uploads/design-node_1575235497603977428.md`), and **9** non-screen `TEXT` prompt cards from earlier composer runs. `comment_list_threads(filter="ALL")` returned `0` threads.
- **Unique screens vs. coverage:** Reported separately in [DELIVERY.md](DELIVERY.md): **651** unique live screens (**639** coverage screens [`320` EN + `320` AR − `1` shared bilingual `node_17164131337273846533`] + **12** Session 18 DS reference screens [`6` EN + `6` AR]) across 4 role groups (`97` Shared/Onboarding/Account, `200` Customer, `152` Staff/Desk, `202` Organization Admin; `0` missing, `0` orphaned).
- **Source prompt & tracker verification:** All `22` files in `04-screen-prompts/*.md` contain `228` unique `screen — state` headings matching `coverage.csv` `1:1` (`456/456` verified: `228/228` EN, `228/228` AR, `0` duplicates, `0` missing IDs, `0` EN/AR swaps). All `186` Round 3 study IDs in `round-3-components.md` match `components.csv` `1:1` (`186/186` verified: `171` feature + `15` DS). All `node_*` IDs across `HANDOFF.md` (`652`), `FLOWS.md` (`642`), `ACCESSIBILITY.md` (`88`), and `DELIVERY.md` (`652`) resolve in live Stitch with `0` invalid IDs.
- **Live 64-screen HTML QA (`StitchMCP` `file_get`):** Verified direction (`dir="rtl"` AR / LTR EN), fonts (`Alexandria` / `Plus Jakarta Sans`), zero Apple/Airbnb leakage, `Install Bilingual` dual copy, and all `18` pre-Session 20 edits live: `Sign Pending` EN/AR (`disabled` + `0.38` opacity Google lock), `SR-01` `Feedback Inbox` EN/AR (4-tab Admin `<nav>`, `aria-current="page"`, `Settings` gear), `SR-02` `Staff Assigned` EN/AR (`Share / save poster` button, zero visible Admin controls), and all `13` AR Review/Feedback exports (`0` English `Dec`, `22` `ديسمبر`).
- **Resolved inconsistency (`DESIGN.md` sync):** Live `uploads/design-node_1575235497603977428.md` lacked the approved Google button rule from local `stitch/DESIGN.md`, and neither copy recorded the Session 18 verified dark status tokens (`#7FD8A8`/`#0F2E22`, `#FFC266`/`#33260A`, `#FF8A95`) or `#606060`/`#767676` interactive boundary rule. Updated local [DESIGN.md](DESIGN.md), synced it in place to `uploads/design-node_1575235497603977428.md` via `file_save` (`0` credits used, same node `node_1575235497603977428`, etag `"5b089c74bd5cbf02f9f594693bbc6de43e52212f28fa35e80ecf6bd8fe8fd2bc"`), and re-verified via `file_get` and `project_get` (`651` screens intact). Updated `DS.14` in `components.csv` to record the sync.
- **Untested / Flutter handoff items (not claimed complete):** Interactive prototype links (`FLOWS.md` `P-C01`–`P-C12`, `P-A01`–`P-A07`, `P-S01`–`P-S07`), Flutter/Firebase implementation (`SR-03`–`SR-06`, `R-19` missed-rate denominator confirmation), and all real Android device checks (TalkBack, Switch Access, `200%` scaling on `360 dp`, `MediaQuery.disableAnimationsOf`, `ThemeMode.system` dark mode, live RTL switching, `TR-06` offline locks with zero replay, `NFR-02` `≤2 s` sync, `EV-01`/`EV-02` timers, and print QR scanability). No screens were deleted, sharing was not changed, no credits were purchased, and no Flutter/Firebase files or Git commits were modified.
