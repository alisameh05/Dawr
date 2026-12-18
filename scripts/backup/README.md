# DAWR Backup CLI (`scripts/backup/`)

Separately installable Node.js 22 LTS TypeScript Backup CLI scaffold (`backup-cli-ci`) for DAWR (`دور`).

## Prerequisites

- **Node.js:** `22` LTS (pinned in [`.nvmrc`](../../.nvmrc) and [`package.json`](./package.json) `engines.node`)
- **TypeScript:** Strict mode (`strict: true`, `noImplicitReturns: true`, `noUnusedLocals: true`, `noUnusedParameters: true`, `noUncheckedIndexedAccess: true`, `exactOptionalPropertyTypes: true`)
- **Not required:** Java, Android SDK/Gradle, Flutter, Firebase Emulators, Hosting, live Firebase credentials, or cloud resources.
- **Scope note:** `SPEC-1.1.3` (`#6`) delivers the standalone package, strict build, lint, tests, and harmless CLI argument handling (`--help`, `--version`, actionable unsupported-argument error). `scrypt` + `AES-256-GCM` encryption, 3-snapshot/30-day retention, and Firestore export/restore arrive in `SPEC-1.3`.

## Repeatable Verification Commands (`backup-cli-ci`)

Run independently from `scripts/backup/` (works with Hosting and all Firebase emulators stopped):

```bash
cd scripts/backup
npm ci
npm run lint
npm run build
npm run typecheck
npm run test:unit
```

Or run the entire sequence via:

```bash
cd scripts/backup
npm test
```

## Invoking the Compiled CLI

After `npm run build`:

```bash
node lib/cli.js --help
node lib/cli.js --version
```

Passing an unsupported argument (for example `node lib/cli.js --unsupported`) exits with status `2` and prints actionable guidance without reading live data, requesting credentials, or creating archives.
