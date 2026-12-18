# DAWR Static Hosting Verification (`hosting/`)

Static Firebase Hosting scaffold and local Hosting emulator verification (`hosting-ci`) for DAWR (`دور`).

## Prerequisites

- **Node.js:** `22` LTS (pinned in [`.nvmrc`](../.nvmrc) and [`package.json`](./package.json) `engines.node`)
- **Firebase CLI:** `firebase-tools` (`15.40.0`, pinned in [`package.json`](./package.json) + [`package-lock.json`](./package-lock.json))
- **Not required:** Java, Android SDK/Gradle, Flutter, live Firebase credentials, or cloud resources (`hosting-ci` runs the pure-Node Hosting emulator locally).

## Shared Configuration Consumed (`#5`)

- [`firebase.json`](../firebase.json): `hosting.public` resolves to `hosting/public`, and `emulators.hosting` binds to `127.0.0.1:5000`.
- [`.firebaserc`](../.firebaserc): Defines `staging` (`dawr-staging`) and `prod` (`dawr-prod`) without a `default` alias; local checks explicitly pass `--project demo-dawr`.
- **Scope note:** `SPEC-1.1.3` (`#6`) serves a minimal script-free placeholder at `hosting/public/index.html`. Bilingual Privacy Policy pages, `/q/*` fallback routes, and `SC-15` response headers arrive in `SPEC-1.3`.

## Repeatable Verification Commands (`hosting-ci`)

Run independently from `hosting/` (does not require `functions/`, `scripts/backup/`, or `app/`):

```bash
cd hosting
npm ci
npm run validate
npm run test:unit
npm run test:emulator
```

Or run the entire sequence via:

```bash
cd hosting
npm test
```

`npm run test:emulator` executes:

```bash
firebase emulators:exec --config ../firebase.json --project demo-dawr --only hosting "npm run test:emulator:inner"
```

This starts the Hosting emulator on `http://127.0.0.1:5000`, requests `/` over HTTP, asserts HTTP 200, `text/html`, the visible `DAWR` marker, and zero `<script>` tags, and shuts down the emulator on both success and failure.
