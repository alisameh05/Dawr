# DAWR Backup CLI (`scripts/backup/`)

Separately installable Node.js 22 LTS TypeScript Backup CLI (`backup-cli-ci`) for DAWR (`دور`). Exports all 15 Cloud Firestore collections (`DB-01`–`DB-15`) into timestamped `scrypt` + `AES-256-GCM` encrypted JSON archives and verifies archives before restoring documents in bounded 400-document batches without exposing plaintext records or passphrases (`AD-10`, `SC-09`, `TR-20`, `TR-21`, `NFR-08`).

## Prerequisites

- **Node.js:** `22` LTS (pinned in [`.nvmrc`](../../.nvmrc) and [`package.json`](./package.json) `engines.node`)
- **Java:** `21` LTS (required for the isolated Firestore Emulator test suite `npm run test:emulator`)
- **TypeScript:** Strict mode (`strict: true`, `noImplicitReturns: true`, `noUnusedLocals: true`, `noUnusedParameters: true`, `noUncheckedIndexedAccess: true`, `exactOptionalPropertyTypes: true`)
- **Live Cloud Authentication:** Short-lived Application Default Credentials (`gcloud auth application-default login`) on a 2FA developer Google account. Static service-account JSON keys (`--service-account` or `type: "service_account"` in `GOOGLE_APPLICATION_CREDENTIALS`) are prohibited and rejected.

## Passphrase & Archive Hygiene (`SC-09`)

- **Separate High-Entropy Passphrases:** Generate and store two distinct random passphrases of **at least 24 random characters** — one for `dawr-staging` (`staging`) and one for `dawr-prod` (`prod`) — inside the developers' password manager.
- **Hidden Interactive Input Only:** Passphrases are entered via hidden interactive stdin prompts (`--passphrase` / `--password` CLI flags are rejected). Never place passphrases in shell arguments, shell history, `.env*` files, logs, or Git.
- **Outside-Checkout Storage & Access Restriction:** Archives default to `~/dawr-backups/<target>/dawr-<target>-<YYYYMMDD-HHMMSSZ>.bak.enc` outside the Git working tree. Writing inside the repository checkout is rejected. Restrict backup directory/archive access exclusively to the two developers (`0700` directory / `0600` file permissions on POSIX; user-restricted NTFS ACLs on Windows).

## Repeatable Verification Commands (`backup-cli-ci`)

Run independently from `scripts/backup/` with zero cloud credentials (`GOOGLE_APPLICATION_CREDENTIALS` and `FIREBASE_TOKEN` unset):

```bash
cd scripts/backup
npm ci
npm run lint
npm run build
npm run typecheck
npm run test:unit
npm run test:emulator
```

Or run the entire sequence via:

```bash
cd scripts/backup
npm test
```

`npm run test:emulator` runs:

```bash
firebase emulators:exec --config ../../firebase.json --project demo-dawr-backup --only firestore "npm run test:emulator:inner"
```

## Invoking the Compiled CLI

After `npm run build`:

```bash
node lib/cli.js --help
node lib/cli.js --version
node lib/cli.js export --target staging
node lib/cli.js export --target prod
node lib/cli.js restore --target staging --in ~/dawr-backups/staging/<archive>.bak.enc
```

- Passing an unsupported argument or omitting `--target` on `export` or `restore` (or `--in` on `restore`) exits non-zero with actionable guidance without reading live data or writing files.
- `restore` validates the envelope, authenticates the AES-256-GCM tag, and decodes every document across all 15 collections in memory before committing writes in batches of at most 400 documents, leaving Firebase Auth accounts and claims untouched.
- Live targets (`staging` -> `dawr-staging`, `prod` -> `dawr-prod`) refuse to run if `FIRESTORE_EMULATOR_HOST` is set.
- `emulator` target requires loopback `FIRESTORE_EMULATOR_HOST`, a `demo-*` project ID, and zero cloud credentials.
