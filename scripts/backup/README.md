# DAWR Backup CLI (`scripts/backup/`)

Separately installable Node.js 22 LTS TypeScript Backup CLI (`backup-cli-ci`) for DAWR (`دور`). Exports all 15 Cloud Firestore collections (`DB-01`–`DB-15`) into timestamped `scrypt` + `AES-256-GCM` encrypted JSON archives, verifies archives before restoring documents in bounded 400-document batches, and enforces per-environment retention without exposing plaintext records or passphrases (`AD-10`, `SC-09`, `R-02`, `TR-20`, `TR-21`, `NFR-08`).

## Prerequisites

- **Node.js:** `22` LTS (pinned in [`.nvmrc`](../../.nvmrc) and [`package.json`](./package.json) `engines.node`)
- **Java:** `21` LTS (required for the isolated Firestore Emulator test suite `npm run test:emulator`)
- **TypeScript:** Strict mode (`strict: true`, `noImplicitReturns: true`, `noUnusedLocals: true`, `noUnusedParameters: true`, `noUncheckedIndexedAccess: true`, `exactOptionalPropertyTypes: true`)
- **Live Cloud Authentication:** Short-lived Application Default Credentials (`gcloud auth application-default login`) on a 2FA developer Google account. Static service-account JSON keys (`--service-account` or `type: "service_account"` in `GOOGLE_APPLICATION_CREDENTIALS`) are prohibited and rejected.

## Passphrase, Storage & Access Hygiene (`SC-09`)

- **Separate Staging and Production Storage:** Archives are stored **outside the Git checkout** in separate per-environment subdirectories (writing inside the repository checkout is rejected):
  - Staging (`dawr-staging`): `~/dawr-backups/staging/dawr-staging-<YYYYMMDD-HHMMSS-mmm-SEQZ>.bak.enc`
  - Production (`dawr-prod`): `~/dawr-backups/prod/dawr-prod-<YYYYMMDD-HHMMSS-mmm-SEQZ>.bak.enc`
- **Separate High-Entropy Passphrases:** Generate and store two distinct random passphrases of **at least 24 random characters** — one for `dawr-staging` (`staging`) and one for `dawr-prod` (`prod`) — inside the two developers' password manager.
- **Hidden Interactive Input Only:** Passphrases are entered via hidden interactive stdin prompts (`--passphrase` / `--password` CLI flags are rejected). Never place passphrases in shell arguments, shell history, `.env*` files, logs, or Git.
- **Restricted Access for the Two Developers:** Keep backup directories and archives off cloud/public buckets (`TR-20`) and accessible strictly to the two DAWR developers:
  - **POSIX (macOS/Linux):** `0700` directory permissions and `0600` file permissions (applied automatically by `export`).
  - **Windows:** Store archives under the developer's user profile (`%USERPROFILE%\dawr-backups\<target>`) with NTFS ACLs restricted to the developer account and administrators only.

## Retention Policy & Operator Procedures (`SC-09`, `R-02`, `TR-21`, `NFR-08`)

To honor the disclosed privacy window (`R-02` 24-hour live PII erasure and `SC-09` bounded 30-day disaster-recovery copies), each environment retains **at most 3 managed snapshots**, and any managed snapshot whose age reaches **30 days** (`>= 30 * 24h`) is permanently deleted. Rotation applies strictly to managed archives matching `dawr-<target>-<YYYYMMDD-HHMMSS-mmm-SEQZ>.bak.enc` for the explicitly selected `--target`, leaving other environments and unrelated files untouched. (Explicit `--out <file>` exports write only that file and do not sweep other files in the parent directory.)

### 1. Capture & Automatic Rotation (`export`)

1. Authenticate with short-lived 2FA ADC (never static JSON keys):
   ```bash
   gcloud auth application-default login
   ```
2. Build and run `export` for the explicit target environment, entering that environment's passphrase from the password manager when prompted:
   ```bash
   cd scripts/backup
   npm run build
   node lib/cli.js export --target staging
   # or for production pre-release gate (GW-09):
   node lib/cli.js export --target prod
   ```
3. Record **only** the archive filename and printed `SHA-256` receipt in the Release PR / Gate checklist (never commit archives or passphrases).
4. `export` automatically rotates the selected environment's target directory right after writing the new archive, keeping the 3 newest non-expired snapshots for that environment.

### 2. Standalone Expiry Without a New Snapshot (`rotate`)

When no new release snapshot is being taken (for example, on a regular schedule or after 30 days have elapsed since the previous snapshot), run `rotate` independently for each environment. Standalone rotation requires **no** cloud credentials or passphrase and never decrypts archive contents:

```bash
cd scripts/backup
node lib/cli.js rotate --target staging
node lib/cli.js rotate --target prod
```

- Pass `--out-dir <baseDir>` to target `<baseDir>/<target>` (matching `export --out-dir <baseDir>`), or `--dir <targetDir>` to target a specific directory directly outside the Git checkout.
- Confirm the printed summary shows expired (`>= 30 days`) or excess (`> 3`) snapshots removed for that environment only.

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
node lib/cli.js rotate --target staging
node lib/cli.js rotate --target prod
```

- Passing an unsupported argument or omitting `--target` on `export`, `restore`, or `rotate` (or `--in` on `restore`) exits non-zero with actionable guidance without reading live data or modifying files.
- `restore` validates the envelope, authenticates the AES-256-GCM tag, and decodes every document across all 15 collections in memory before committing writes in batches of at most 400 documents, leaving Firebase Auth accounts and claims untouched.
- Live targets (`staging` -> `dawr-staging`, `prod` -> `dawr-prod`) refuse to run `export` or `restore` if `FIRESTORE_EMULATOR_HOST` is set.
- `emulator` target requires loopback `FIRESTORE_EMULATOR_HOST`, a `demo-*` project ID, and zero cloud credentials during `export` and `restore`.
