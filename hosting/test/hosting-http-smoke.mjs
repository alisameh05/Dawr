import assert from 'node:assert/strict';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  assertHostingCssHttpResponse,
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

  const qrRoutes = [
    { path: '/q', code: undefined },
    { path: '/q/', code: undefined },
    { path: '/q/K7M4P9', code: 'K7M4P9' },
    { path: '/q/N8T3Q6', code: 'N8T3Q6' },
    { path: '/q/TEST99', code: 'TEST99' },
  ];

  let baselineQrBody = null;
  for (const { path, code } of qrRoutes) {
    const qrBody = await assertHostingHttpResponse({
      url: `${baseUrl}${path}`,
      requireSecurityHeaders: true,
      robotsPolicy: 'require',
      validateQr: true,
      forbiddenCode: code,
    });
    if (baselineQrBody === null) {
      baselineQrBody = qrBody;
    } else {
      assert.equal(
        qrBody,
        baselineQrBody,
        `Expected ${path} to serve the identical static QR fallback HTML without code disclosure.`,
      );
    }
  }

  console.log(
    `hosting-http-smoke passed: / (${indexBody.length}B), /privacy (${privacyBody.length}B), /styles.css (${cssBody.length}B), and ${qrRoutes.length} /q/* routes (${baselineQrBody.length}B) verified for project=${config.projectId}.`,
  );
}

main().catch((error) => {
  console.error(`hosting-http-smoke failed: ${error instanceof Error ? error.message : String(error)}`);
  process.exit(1);
});
