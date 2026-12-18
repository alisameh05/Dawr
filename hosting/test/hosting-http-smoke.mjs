import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  assertHostingCssHttpResponse,
  assertHostingHttpResponse,
  assertHostingResponseHeaders,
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

  const baseUrl = `http://${config.emulatorHost}:${config.emulatorPort}`;

  const indexBody = await assertHostingHttpResponse({
    url: `${baseUrl}/`,
    requireSecurityHeaders: true,
    robotsPolicy: 'forbid',
  });

  const privacyBody = await assertHostingHttpResponse({
    url: `${baseUrl}/privacy`,
    requireSecurityHeaders: true,
    robotsPolicy: 'forbid',
    validatePrivacy: true,
  });

  const cssBody = await assertHostingCssHttpResponse({
    url: `${baseUrl}/styles.css`,
    requireSecurityHeaders: true,
    robotsPolicy: 'forbid',
  });

  for (const qrPath of ['/q', '/q/', '/q/TEST99']) {
    const qrProbe = await fetch(`${baseUrl}${qrPath}`, { redirect: 'manual' });
    assertHostingResponseHeaders(qrProbe.headers, `HTTP response from ${baseUrl}${qrPath}`, {
      robotsPolicy: 'require',
    });
  }

  console.log(
    `hosting-http-smoke passed: / (${indexBody.length}B), /privacy (${privacyBody.length}B), /styles.css (${cssBody.length}B), and /q/* SC-15 headers verified for project=${config.projectId}.`,
  );
}

main().catch((error) => {
  console.error(`hosting-http-smoke failed: ${error instanceof Error ? error.message : String(error)}`);
  process.exit(1);
});
