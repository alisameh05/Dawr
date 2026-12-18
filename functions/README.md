# DAWR Backend (`functions/`) & Local Emulator Suite

Cloud Functions 2nd Gen (`europe-west3`, `Africa/Cairo`) and Firebase Emulator Suite verification for DAWR (`دور`).

## Pinned Toolchain

- **Node.js:** `22` LTS (pinned in [`.nvmrc`](../.nvmrc) and [`package.json`](./package.json) `engines.node`)
- **Java:** `21` LTS (required by Firebase Auth & Firestore Emulators)
- **Firebase Tooling:** `firebase-tools` (`15.40.0`, pinned for Java 21 LTS compatibility because `firebase-tools@16+` requires Java 25+) in [`package.json`](./package.json) `devDependencies` + [`package-lock.json`](./package-lock.json)
- **TypeScript:** Strict mode (`strict: true`, `noImplicitReturns: true`, `noUnusedLocals: true`, `noUnusedParameters: true`, `noUncheckedIndexedAccess: true`, `exactOptionalPropertyTypes: true`)

## Firebase Project Configuration & Aliases

- [`.firebaserc`](../.firebaserc) defines two cloud environment aliases:
  - `staging` → `dawr-staging`
  - `prod` → `dawr-prod`
- No `"default"` project alias is set so local checks never target a cloud project implicitly.
- All local emulator checks explicitly pass `--project demo-dawr` and fail safely if emulator endpoints are missing, non-loopback, or if a non-`demo-*` project (such as `dawr-staging` or `dawr-prod`) is selected.
- [`firebase/firestore.rules`](../firebase/firestore.rules) keeps Cloud Firestore **closed to all clients by default** (`allow read, write: if false;`) until `SPEC-1.2`.

### Hosting Target for Dependent Ticket (`SPEC-1.1.3` / `#6`)

[`firebase.json`](../firebase.json) pre-wires Firebase Hosting and its local emulator for `SPEC-1.1.3`:

- **Static root (`hosting.public`):** `hosting/public`
- **Hosting emulator endpoint:** `http://127.0.0.1:5000`
- **Scope note:** `firebase.json` intentionally omits `hosting.headers` and `hosting/public/` content here; `SPEC-1.1.3` adds the static bilingual Privacy Policy, `/q/*` fallback HTML, and `SC-15` security headers.

## AD-11 Module Boundaries

Enforced automatically by [`eslint.config.mjs`](./eslint.config.mjs) (`no-restricted-imports`):

- `src/shared/`: Pure domain utilities only. Cannot import from `commands/`, `timers/`, `scheduled/`, `integrations/`, `nodemailer`, `firebase-functions/v2/tasks`, or `firebase-functions/v2/scheduler`.
- `src/integrations/`: Outbound delivery adapters only. May import `shared/` internally; cannot import from `commands/`, `timers/`, `scheduled/`, or write Firestore domain state (`firebase-admin/firestore`, `@google-cloud/firestore`).
- `src/commands/`, `src/timers/`, `src/scheduled/`: May consume `shared/` and `integrations/`, without cross-importing each other.

## Repeatable Verification Commands (`functions-emulator-ci`)

Run from `functions/` with Node.js 22 LTS and Java 21 on `PATH` (no cloud credentials or secrets required):

```bash
cd functions
npm ci
npm run lint
npm run build
npm run typecheck
npm run test:unit
npm run test:emulator
```

Or run the entire sequence via:

```bash
cd functions
npm test
```

`npm run test:emulator` executes:

```bash
firebase emulators:exec --config ../firebase.json --project demo-dawr --only auth,firestore,functions "npm run test:emulator:inner"
```

This starts Auth (`127.0.0.1:9099`), Firestore (`127.0.0.1:8080`), and Functions (`127.0.0.1:5001`) from a clean in-memory state, runs the emulator round-trip suite, and tears down all emulators on both success and failure.
