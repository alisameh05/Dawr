# Stitch session runbook

## Scope and sources

Work in the existing [Dawr Android project](https://stitch.withgoogle.com/projects/1284549026810508285) with Stitch MCP. This is the rendering phase after the completed prd-to-ux export. Do not restart the skill. Keep one session active at a time. Make project design changes and local handoff updates only. Preserve existing user work. Do not delete projects or screens, publish, change sharing, buy credits, edit Flutter or Firebase, commit, push or store credentials. Use synthetic data. Send only the necessary design instructions and synthetic examples to Stitch.

Paths below are relative to this runbook. Read [the design direction](../03-design-direction.md), [hybrid philosophy](../01b-ux-philosophy.md), [approved components](../round-3-components.md) and [Round 2 guidance](../round-2-sources.md). Consult the assigned sections of [the PRD](../01-prd.md), [briefs](../02-features-and-states.md) and [prompt index](../04-screen-prompts.md). Follow the approved Android scope and relevant contracts in docs. Keep the existing visual guide as inspiration. Exclude travel content, third-party marks and iOS navigation.

## Start each session

1. Read [HANDOFF.md](HANDOFF.md) and locate the current session in [SESSIONS.md](SESSIONS.md). Check Git status and actual input files. Preserve unrelated changes. Apply any new user feedback to affected designs and record the decision.
2. Use get_project, list_screens and list_design_systems to verify the project, baseline and prior results. Never create a second project. If access fails, preserve progress and explain the exact blocker. Never request a key in chat.
3. Filter [coverage.csv](coverage.csv) by session as a two-digit string. Each row maps to the exact heading “screen — state” inside its source file in ../04-screen-prompts/. Sessions 18–20 review earlier rows. R-09 Live Ticket Populated belongs to 01 and is reused in 02. Check [components.csv](components.csv) by session and apply shared DS patterns wherever relevant. Check the role, language and actual existing screen before spending generation capacity.

## Design and verify

- Use MOBILE for Android. Start with populated states, then transitions, recovery and restrictions. Read each source block in full. Focus each generation on one coherent state and language. Preserve the chosen system, role navigation, ticket-shaped د, charcoal pass, coral emphasis, Alexandria for Arabic and Plus Jakarta Sans for English. Use M1–M5 and C1–C8 where relevant. Keep the illustrative A-014 visit consistent across screens and use plausible independent samples for edge cases.
- Match the English and Arabic content. Use idiomatic Arabic for Egyptian venues, RTL reading and mirrored directional navigation. Keep codes and Ticket numbers readable in original order. Inspect actual visuals for clipping, contrast, missing labels, role leaks and misleading disabled actions. Use the same ID for both languages only when the artifact explicitly displays both, such as a bilingual poster. For suppressed or unavailable states, show the correct fallback rather than exposing a forbidden action.
- Reuse a verified screen across requirements when it covers the same visible state. Split materially different outcomes within a block, including Called, Serving, Missed and canceled visits. Record all relevant IDs and explain reuse. Never inflate coverage by attaching a generic screen to distinct states.
- Use generate_screen_from_text for missing views. Use edit_screens only for targeted corrections. Keep the original reference and unrelated work intact. Retrieve the returned screens and inspect their visuals using available previews. Metadata alone cannot establish visual quality. If a screen cannot be inspected, mark it generated and explain the gap. Do not claim a working prototype from screenshots.
- Follow the live MCP tool instructions. After a generation timeout, avoid repeat submissions. Reconcile via list_screens and get_screen, checking a known screen ID every 30 seconds up to ten times per tool guidance. Record unresolved requests before continuing elsewhere. Respect quota and cost limits. Complete independent work if blocked.

## Record progress as you go

Update the CSV files after each verified group. Preserve keys, UTF-8, column order and valid CSV quoting. Use pending, generated, verified or blocked. For each verified coverage row include the screen ID or pipe-separated IDs and a short observation. For component rows cite the screen or flow that demonstrates it. Record motion intent separately from tested playback.

Update HANDOFF.md with the session number, completed scope, actual IDs, verified counts by locale, unresolved work and precise next action. Keep durable IDs instead of temporary download URLs. Preserve earlier entries. Only advance after the assigned scope is verified, or clearly identify the unfinished work in the prompt to resume. End with a concise user summary and the complete next prompt from SESSIONS.md. Session 20 ends with DELIVERY.md.

The current MCP inventory provides design generation, editing and retrieval. Verify live capabilities before claiming interactive prototype wiring. Do not connect a live backend.
