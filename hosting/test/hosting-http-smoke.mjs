import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  assertHostingHttpResponse,
  assertIsolatedHostingEmulatorEnv,
  validateHostingConfig,
} from '../src/validate-hosting.mjs';

const __dirname = dirname(fileURLToPath(import.meta.url));
const repoRoot = resolve(__dirname, '..', '..');

async function main() {
  const emulatorEnv = assertIsolatedHostingEmulatorEnv(process.env);
  const config = validateHostingConfig({
    repoRoot,
    projectId: emulatorEnv.projectId,
  });

  const url = `http://${config.emulatorHost}:${config.emulatorPort}/`;
  const body = await assertHostingHttpResponse({ url });

  console.log(
    `hosting-http-smoke passed: GET ${url} returned HTTP 200 (${body.length} bytes, project=${config.projectId}, public=${config.hostingPublicRelative}).`,
  );
}

main().catch((error) => {
  console.error(`hosting-http-smoke failed: ${error instanceof Error ? error.message : String(error)}`);
  process.exit(1);
});
