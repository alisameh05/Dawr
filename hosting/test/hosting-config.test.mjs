import test from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import { mkdtempSync, mkdirSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  PROJECT_MARKER,
  assertHostingCssHttpResponse,
  assertHostingHttpResponse,
  assertHostingResponseHeaders,
  assertIsolatedHostingEmulatorEnv,
  assertLocalHostingProject,
  validateHostingConfig,
} from '../src/validate-hosting.mjs';

const __dirname = dirname(fileURLToPath(import.meta.url));
const repoRoot = resolve(__dirname, '..', '..');

const VALID_HOSTING_HEADERS = [
  {
    source: '/**',
    headers: [
      { key: 'Referrer-Policy', value: 'no-referrer' },
      { key: 'Strict-Transport-Security', value: 'max-age=31536000; includeSubDomains' },
      { key: 'X-Content-Type-Options', value: 'nosniff' },
      { key: 'X-Frame-Options', value: 'DENY' },
      {
        key: 'Content-Security-Policy',
        value:
          "default-src 'none'; style-src 'self'; img-src 'self'; base-uri 'none'; frame-ancestors 'none'; form-action 'none'",
      },
    ],
  },
  {
    source: '/q/**',
    headers: [{ key: 'X-Robots-Tag', value: 'noindex, nofollow, noarchive' }],
  },
];

const VALID_QR_REWRITES = [
  { source: '/q', destination: '/q/index.html' },
  { source: '/q/**', destination: '/q/index.html' },
];

const BASE_FIREBASE_JSON = JSON.stringify({
  hosting: {
    public: 'hosting/public',
    cleanUrls: true,
    rewrites: VALID_QR_REWRITES,
    headers: VALID_HOSTING_HEADERS,
  },
  emulators: { hosting: { host: '127.0.0.1', port: 5000 } },
});

const BASE_FIREBASERC = JSON.stringify({
  projects: { staging: 'dawr-staging' },
});

const VALID_PRIVACY_HTML = `<!doctype html>
<html lang="en">
  <head>
    <meta charset="utf-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1" />
    <title>DAWR Privacy Policy</title>
    <link rel="stylesheet" href="/styles.css" />
  </head>
  <body>
    <main>
      <h1>DAWR (دور)</h1>
      <section id="ar" lang="ar" dir="rtl">
        <h2>سياسة الخصوصية</h2>
        <p>يتم محو البيانات الشخصية من الأنظمة الحية خلال 24 ساعة من تأكيد الحذف.</p>
        <p>تُحفظ نسخ التعافي من الكوارث المشفرة والمقيدة لمدة تصل إلى 30 يوماً فقط.</p>
      </section>
      <section id="en" lang="en" dir="ltr">
        <h2>Privacy Policy</h2>
        <p>Personal data in live systems is permanently erased within 24 hours of deletion confirmation.</p>
        <p>Restricted encrypted disaster recovery copies are kept for up to 30 days.</p>
      </section>
    </main>
  </body>
</html>`;

const VALID_STYLES_CSS = `:root { color-scheme: light; }
body { margin: 0; font-family: system-ui, sans-serif; }
`;

const VALID_QR_HTML = `<!doctype html>
<html lang="ar" dir="rtl">
  <head>
    <meta charset="utf-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1" />
    <title>DAWR (دور) — QR Queue Fallback</title>
    <link rel="stylesheet" href="/styles.css" />
  </head>
  <body>
    <main>
      <h1>DAWR (دور)</h1>
      <section id="ar" lang="ar" dir="rtl">
        <h2>انضم إلى الطابور عبر تطبيق دور</h2>
        <p>ثبّت التطبيق ثم امسح رمز QR من داخل دور أو أدخل رمز الطابور المكوّن من 6 أحرف.</p>
        <a href="https://github.com/alisameh05/Dawr/releases/latest" rel="noopener noreferrer">تنزيل تطبيق دور (DAWR)</a>
      </section>
      <section id="en" lang="en" dir="ltr">
        <h2>Continue in the DAWR app</h2>
        <p>Install DAWR, then scan the QR code inside Dawr or enter the six-character fallback code.</p>
        <a href="https://github.com/alisameh05/Dawr/releases/latest" rel="noopener noreferrer">Install DAWR</a>
      </section>
    </main>
  </body>
</html>`;

function makeHostingFiles(overrides = {}) {
  return {
    'firebase.json': BASE_FIREBASE_JSON,
    '.firebaserc': BASE_FIREBASERC,
    'hosting/public/index.html': `<!doctype html><html><body><h1>${PROJECT_MARKER}</h1></body></html>`,
    'hosting/public/privacy.html': VALID_PRIVACY_HTML,
    'hosting/public/q/index.html': VALID_QR_HTML,
    'hosting/public/styles.css': VALID_STYLES_CSS,
    ...overrides,
  };
}

function withTempWorkspace(files, fn) {
  const dir = mkdtempSync(join(tmpdir(), 'dawr-hosting-test-'));
  try {
    for (const [relPath, content] of Object.entries(files)) {
      if (content === null) continue;
      const fullPath = join(dir, relPath);
      mkdirSync(dirname(fullPath), { recursive: true });
      writeFileSync(fullPath, content, 'utf8');
    }
    return fn(dir);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

async function withMockServer(handler, fn) {
  const server = http.createServer(handler);
  await new Promise((resolveListen) => server.listen(0, '127.0.0.1', resolveListen));
  const address = server.address();
  const url = `http://127.0.0.1:${address.port}/`;
  try {
    return await fn(url);
  } finally {
    await new Promise((resolveClose) => server.close(resolveClose));
  }
}

test('repository firebase.json, .firebaserc, and hosting/public/index.html pass validation', () => {
  const result = validateHostingConfig({ repoRoot, projectId: 'demo-dawr' });
  assert.equal(result.projectId, 'demo-dawr');
  assert.equal(result.hostingPublicRelative, 'hosting/public');
  assert.equal(result.emulatorHost, '127.0.0.1');
  assert.equal(result.emulatorPort, 5000);
});

test('refuses non-demo or live Firebase project IDs', () => {
  assert.throws(() => assertLocalHostingProject('dawr-prod'), /demo-\*/);
  assert.throws(() => assertLocalHostingProject('dawr-staging'), /demo-\*/);
  assert.throws(() => assertLocalHostingProject(''), /demo-\*/);
});

test('rejects non-loopback emulator environment endpoints', () => {
  assert.throws(
    () =>
      assertIsolatedHostingEmulatorEnv({
        FIREBASE_EMULATOR_HUB: '0.0.0.0:4400',
        GCLOUD_PROJECT: 'demo-dawr',
      }),
    /loopback/,
  );

  assert.throws(
    () =>
      assertIsolatedHostingEmulatorEnv({
        FIREBASE_HOSTING_EMULATOR_HOST: 'example.com:5000',
        GCLOUD_PROJECT: 'demo-dawr',
      }),
    /loopback/,
  );

  const valid = assertIsolatedHostingEmulatorEnv({
    FIREBASE_EMULATOR_HUB: '127.0.0.1:4400',
    GCLOUD_PROJECT: 'demo-dawr',
  });
  assert.equal(valid.projectId, 'demo-dawr');
});

test('fails on malformed firebase.json syntax or wrong-typed emulator port in a disposable fixture', () => {
  withTempWorkspace(
    makeHostingFiles({ 'firebase.json': '{ "hosting": { "public": "hosting/public", ' }),
    (dir) => {
      assert.throws(
        () => validateHostingConfig({ repoRoot: dir, projectId: 'demo-dawr' }),
        /Invalid JSON in firebase\.json/,
      );
    },
  );

  withTempWorkspace(
    makeHostingFiles({
      'firebase.json': JSON.stringify({
        hosting: {
          public: 'hosting/public',
          cleanUrls: true,
          rewrites: VALID_QR_REWRITES,
          headers: VALID_HOSTING_HEADERS,
        },
        emulators: { hosting: { host: '127.0.0.1', port: '5000' } },
      }),
    }),
    (dir) => {
      assert.throws(
        () => validateHostingConfig({ repoRoot: dir, projectId: 'demo-dawr' }),
        /emulators\.hosting\.port.*must be a number/,
      );
    },
  );
});

test('fails on missing hosting/public directory or missing index.html in a disposable fixture', () => {
  withTempWorkspace(
    makeHostingFiles({
      'hosting/public/index.html': null,
      'hosting/public/privacy.html': null,
      'hosting/public/q/index.html': null,
      'hosting/public/styles.css': null,
    }),
    (dir) => {
      assert.throws(
        () => validateHostingConfig({ repoRoot: dir, projectId: 'demo-dawr' }),
        /Hosting public directory does not exist/,
      );
    },
  );

  withTempWorkspace(
    makeHostingFiles({ 'hosting/public/index.html': null, 'hosting/public/.keep': '' }),
    (dir) => {
      assert.throws(
        () => validateHostingConfig({ repoRoot: dir, projectId: 'demo-dawr' }),
        /Missing landing page/,
      );
    },
  );
});

test('fails when privacy.html or styles.css is missing, lacks RTL/LTR, or omits 24h/30d disclosures', () => {
  withTempWorkspace(
    makeHostingFiles({ 'hosting/public/privacy.html': null }),
    (dir) => {
      assert.throws(
        () => validateHostingConfig({ repoRoot: dir, projectId: 'demo-dawr' }),
        /privacy\.html/i,
      );
    },
  );

  withTempWorkspace(
    makeHostingFiles({ 'hosting/public/styles.css': null }),
    (dir) => {
      assert.throws(
        () => validateHostingConfig({ repoRoot: dir, projectId: 'demo-dawr' }),
        /styles\.css/i,
      );
    },
  );

  const missingRtl = VALID_PRIVACY_HTML.replace('dir="rtl"', 'dir="ltr"');
  withTempWorkspace(
    makeHostingFiles({ 'hosting/public/privacy.html': missingRtl }),
    (dir) => {
      assert.throws(
        () => validateHostingConfig({ repoRoot: dir, projectId: 'demo-dawr' }),
        /rtl/i,
      );
    },
  );

  const missingArabicBackupWindow = VALID_PRIVACY_HTML.replace('30 يوماً', 'فترة محدودة');
  withTempWorkspace(
    makeHostingFiles({ 'hosting/public/privacy.html': missingArabicBackupWindow }),
    (dir) => {
      assert.throws(
        () => validateHostingConfig({ repoRoot: dir, projectId: 'demo-dawr' }),
        /30/,
      );
    },
  );

  const missingEnglishErasureWindow = VALID_PRIVACY_HTML.replace('24 hours', 'a short period');
  withTempWorkspace(
    makeHostingFiles({ 'hosting/public/privacy.html': missingEnglishErasureWindow }),
    (dir) => {
      assert.throws(
        () => validateHostingConfig({ repoRoot: dir, projectId: 'demo-dawr' }),
        /24/,
      );
    },
  );

  const inlineStyleHtml = VALID_PRIVACY_HTML.replace('<body>', '<body style="color:red">');
  withTempWorkspace(
    makeHostingFiles({ 'hosting/public/privacy.html': inlineStyleHtml }),
    (dir) => {
      assert.throws(
        () => validateHostingConfig({ repoRoot: dir, projectId: 'demo-dawr' }),
        /inline style|style-src/i,
      );
    },
  );

  const formHtml = VALID_PRIVACY_HTML.replace('</main>', '<form action="/x"></form></main>');
  withTempWorkspace(
    makeHostingFiles({ 'hosting/public/privacy.html': formHtml }),
    (dir) => {
      assert.throws(
        () => validateHostingConfig({ repoRoot: dir, projectId: 'demo-dawr' }),
        /form|base|iframe/i,
      );
    },
  );

  const scriptedPrivacy = VALID_PRIVACY_HTML.replace('</body>', '<script>alert(1)</script></body>');
  withTempWorkspace(
    makeHostingFiles({ 'hosting/public/privacy.html': scriptedPrivacy }),
    (dir) => {
      assert.throws(
        () => validateHostingConfig({ repoRoot: dir, projectId: 'demo-dawr' }),
        /script-free/i,
      );
    },
  );

  const slashHandlerHtml = VALID_PRIVACY_HTML.replace('</main>', '<svg/onload=alert(1)></svg></main>');
  withTempWorkspace(
    makeHostingFiles({ 'hosting/public/privacy.html': slashHandlerHtml }),
    (dir) => {
      assert.throws(
        () => validateHostingConfig({ repoRoot: dir, projectId: 'demo-dawr' }),
        /script-free/i,
      );
    },
  );

  const unquotedImgHtml = VALID_PRIVACY_HTML.replace('</main>', '<img src=https://evil.example/p.png></main>');
  withTempWorkspace(
    makeHostingFiles({ 'hosting/public/privacy.html': unquotedImgHtml }),
    (dir) => {
      assert.throws(
        () => validateHostingConfig({ repoRoot: dir, projectId: 'demo-dawr' }),
        /same-origin/i,
      );
    },
  );
});

test('fails if static HTML contains script tags or lacks the visible marker inside <body>', () => {
  withTempWorkspace(
    makeHostingFiles({
      'hosting/public/index.html': '<!doctype html><html><body><script>alert(1)</script>DAWR</body></html>',
    }),
    (dir) => {
      assert.throws(
        () => validateHostingConfig({ repoRoot: dir, projectId: 'demo-dawr' }),
        /script-free/i,
      );
    },
  );

  withTempWorkspace(
    makeHostingFiles({
      'hosting/public/index.html': '<!doctype html><html><head><title>DAWR</title></head><body><!-- DAWR -->Generic Placeholder</body></html>',
    }),
    (dir) => {
      assert.throws(
        () => validateHostingConfig({ repoRoot: dir, projectId: 'demo-dawr' }),
        /visible marker/i,
      );
    },
  );
});

test('HTTP verifier accepts a valid static response and rejects non-200, missing marker, or scripted responses', async () => {
  await withMockServer(
    (_req, res) => {
      res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
      res.end(`<!doctype html><html><body><h1>${PROJECT_MARKER}</h1></body></html>`);
    },
    async (url) => {
      const body = await assertHostingHttpResponse({ url });
      assert.ok(body.includes(PROJECT_MARKER));
    },
  );

  await withMockServer(
    (_req, res) => {
      res.writeHead(404, { 'Content-Type': 'text/html; charset=utf-8' });
      res.end('Not found');
    },
    async (url) => {
      await assert.rejects(() => assertHostingHttpResponse({ url }), /HTTP 200/);
    },
  );

  await withMockServer(
    (_req, res) => {
      res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
      res.end('<!doctype html><html><head><title>DAWR</title></head><body>Wrong page</body></html>');
    },
    async (url) => {
      await assert.rejects(() => assertHostingHttpResponse({ url }), /visible marker/i);
    },
  );

  await withMockServer(
    (_req, res) => {
      res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
      res.end(`<!doctype html><html><body>${PROJECT_MARKER}<script src="/x.js"></script></body></html>`);
    },
    async (url) => {
      await assert.rejects(() => assertHostingHttpResponse({ url }), /script-free/i);
    },
  );
});

const VALID_SC15_RESPONSE_HEADERS = {
  'Content-Type': 'text/html; charset=utf-8',
  'Referrer-Policy': 'no-referrer',
  'Strict-Transport-Security': 'max-age=31536000; includeSubDomains',
  'X-Content-Type-Options': 'nosniff',
  'X-Frame-Options': 'DENY',
  'Content-Security-Policy':
    "default-src 'none'; style-src 'self'; img-src 'self'; base-uri 'none'; frame-ancestors 'none'; form-action 'none'",
};

test('fails when firebase.json is missing cleanUrls or any SC-15 global or /q/** header', () => {
  withTempWorkspace(
    makeHostingFiles({
      'firebase.json': JSON.stringify({
        hosting: {
          public: 'hosting/public',
          rewrites: VALID_QR_REWRITES,
          headers: VALID_HOSTING_HEADERS,
        },
        emulators: { hosting: { host: '127.0.0.1', port: 5000 } },
      }),
    }),
    (dir) => {
      assert.throws(
        () => validateHostingConfig({ repoRoot: dir, projectId: 'demo-dawr' }),
        /cleanUrls/i,
      );
    },
  );

  const requiredGlobalKeys = [
    'Referrer-Policy',
    'Strict-Transport-Security',
    'X-Content-Type-Options',
    'X-Frame-Options',
    'Content-Security-Policy',
  ];

  for (const omittedKey of requiredGlobalKeys) {
    const filteredGlobal = VALID_HOSTING_HEADERS[0].headers.filter((h) => h.key !== omittedKey);
    withTempWorkspace(
      makeHostingFiles({
        'firebase.json': JSON.stringify({
          hosting: {
            public: 'hosting/public',
            cleanUrls: true,
            rewrites: VALID_QR_REWRITES,
            headers: [{ source: '/**', headers: filteredGlobal }, VALID_HOSTING_HEADERS[1]],
          },
          emulators: { hosting: { host: '127.0.0.1', port: 5000 } },
        }),
      }),
      (dir) => {
        assert.throws(
          () => validateHostingConfig({ repoRoot: dir, projectId: 'demo-dawr' }),
          new RegExp(omittedKey, 'i'),
        );
      },
    );
  }

  withTempWorkspace(
    makeHostingFiles({
      'firebase.json': JSON.stringify({
        hosting: {
          public: 'hosting/public',
          cleanUrls: true,
          rewrites: VALID_QR_REWRITES,
          headers: [VALID_HOSTING_HEADERS[0]],
        },
        emulators: { hosting: { host: '127.0.0.1', port: 5000 } },
      }),
    }),
    (dir) => {
      assert.throws(
        () => validateHostingConfig({ repoRoot: dir, projectId: 'demo-dawr' }),
        /X-Robots-Tag/i,
      );
    },
  );

  // Accepts POSIX regex header rules as well as globs
  withTempWorkspace(
    makeHostingFiles({
      'firebase.json': JSON.stringify({
        hosting: {
          public: 'hosting/public',
          cleanUrls: true,
          rewrites: VALID_QR_REWRITES,
          headers: [
            { regex: '.*', headers: VALID_HOSTING_HEADERS[0].headers },
            { regex: '^/q(/.*)?$', headers: VALID_HOSTING_HEADERS[1].headers },
          ],
        },
        emulators: { hosting: { host: '127.0.0.1', port: 5000 } },
      }),
    }),
    (dir) => {
      const ok = validateHostingConfig({ repoRoot: dir, projectId: 'demo-dawr' });
      assert.equal(ok.projectId, 'demo-dawr');
    },
  );

  // Rejects route-specific header overrides that weaken /privacy and global X-Robots-Tag leaks
  withTempWorkspace(
    makeHostingFiles({
      'firebase.json': JSON.stringify({
        hosting: {
          public: 'hosting/public',
          cleanUrls: true,
          headers: [
            ...VALID_HOSTING_HEADERS,
            {
              source: '/privacy',
              headers: [{ key: 'X-Frame-Options', value: 'SAMEORIGIN' }],
            },
          ],
        },
        emulators: { hosting: { host: '127.0.0.1', port: 5000 } },
      }),
    }),
    (dir) => {
      assert.throws(
        () => validateHostingConfig({ repoRoot: dir, projectId: 'demo-dawr' }),
        /X-Frame-Options/i,
      );
    },
  );

  withTempWorkspace(
    makeHostingFiles({
      'firebase.json': JSON.stringify({
        hosting: {
          public: 'hosting/public',
          cleanUrls: true,
          headers: [
            {
              source: '/**',
              headers: [...VALID_HOSTING_HEADERS[0].headers, ...VALID_HOSTING_HEADERS[1].headers],
            },
          ],
        },
        emulators: { hosting: { host: '127.0.0.1', port: 5000 } },
      }),
    }),
    (dir) => {
      assert.throws(
        () => validateHostingConfig({ repoRoot: dir, projectId: 'demo-dawr' }),
        /X-Robots-Tag/i,
      );
    },
  );
});

test('HTTP verifier enforces SC-15 global headers and rejects missing or weakened headers', async () => {
  await withMockServer(
    (_req, res) => {
      res.writeHead(200, VALID_SC15_RESPONSE_HEADERS);
      res.end(`<!doctype html><html><body><h1>${PROJECT_MARKER}</h1></body></html>`);
    },
    async (url) => {
      const body = await assertHostingHttpResponse({ url, requireSecurityHeaders: true });
      assert.ok(body.includes(PROJECT_MARKER));
    },
  );

  for (const missingHeader of [
    'Referrer-Policy',
    'Strict-Transport-Security',
    'X-Content-Type-Options',
    'X-Frame-Options',
    'Content-Security-Policy',
  ]) {
    const partialHeaders = { ...VALID_SC15_RESPONSE_HEADERS };
    delete partialHeaders[missingHeader];

    await withMockServer(
      (_req, res) => {
        res.writeHead(200, partialHeaders);
        res.end(`<!doctype html><html><body><h1>${PROJECT_MARKER}</h1></body></html>`);
      },
      async (url) => {
        await assert.rejects(
          () => assertHostingHttpResponse({ url, requireSecurityHeaders: true }),
          new RegExp(missingHeader, 'i'),
        );
      },
    );
  }

  await withMockServer(
    (_req, res) => {
      res.writeHead(200, {
        ...VALID_SC15_RESPONSE_HEADERS,
        'Set-Cookie': 'session=abc; Path=/',
      });
      res.end(`<!doctype html><html><body><h1>${PROJECT_MARKER}</h1></body></html>`);
    },
    async (url) => {
      await assert.rejects(
        () => assertHostingHttpResponse({ url, requireSecurityHeaders: true }),
        /Set-Cookie/i,
      );
    },
  );

  for (const [headerName, weakValue] of [
    ['X-Frame-Options', 'SAMEORIGIN'],
    ['Strict-Transport-Security', 'max-age=3600'],
    ['Content-Security-Policy', "default-src 'self'; style-src 'self' 'unsafe-inline'"],
  ]) {
    await withMockServer(
      (_req, res) => {
        res.writeHead(200, {
          ...VALID_SC15_RESPONSE_HEADERS,
          [headerName]: weakValue,
        });
        res.end(`<!doctype html><html><body><h1>${PROJECT_MARKER}</h1></body></html>`);
      },
      async (url) => {
        await assert.rejects(
          () => assertHostingHttpResponse({ url, requireSecurityHeaders: true }),
          new RegExp(headerName, 'i'),
        );
      },
    );
  }

  assert.throws(
    () =>
      assertHostingResponseHeaders(new Headers(VALID_SC15_RESPONSE_HEADERS), 'QR probe', {
        robotsPolicy: 'require',
      }),
    /X-Robots-Tag/i,
  );
});

test('HTTP verifier validates bilingual /privacy responses and rejects missing headers or scripts', async () => {
  await withMockServer(
    (_req, res) => {
      res.writeHead(200, VALID_SC15_RESPONSE_HEADERS);
      res.end(VALID_PRIVACY_HTML);
    },
    async (url) => {
      const body = await assertHostingHttpResponse({
        url,
        requireSecurityHeaders: true,
        pageType: 'privacy',
      });
      assert.ok(body.includes('dir="rtl"'));
      assert.ok(body.includes('dir="ltr"'));
    },
  );

  await withMockServer(
    (_req, res) => {
      res.writeHead(200, VALID_SC15_RESPONSE_HEADERS);
      res.end(VALID_PRIVACY_HTML.replace('</body>', '<script>alert(1)</script></body>'));
    },
    async (url) => {
      await assert.rejects(
        () => assertHostingHttpResponse({ url, requireSecurityHeaders: true, pageType: 'privacy' }),
        /script-free/i,
      );
    },
  );

  const withoutCsp = { ...VALID_SC15_RESPONSE_HEADERS };
  delete withoutCsp['Content-Security-Policy'];
  await withMockServer(
    (_req, res) => {
      res.writeHead(200, withoutCsp);
      res.end(VALID_PRIVACY_HTML);
    },
    async (url) => {
      await assert.rejects(
        () => assertHostingHttpResponse({ url, requireSecurityHeaders: true, pageType: 'privacy' }),
        /Content-Security-Policy/i,
      );
    },
  );

  await withMockServer(
    (_req, res) => {
      res.writeHead(200, {
        ...VALID_SC15_RESPONSE_HEADERS,
        'X-Robots-Tag': 'noindex, nofollow, noarchive',
      });
      res.end(VALID_PRIVACY_HTML);
    },
    async (url) => {
      await assert.rejects(
        () =>
          assertHostingHttpResponse({
            url,
            requireSecurityHeaders: true,
            robotsPolicy: 'forbid',
            pageType: 'privacy',
          }),
        /X-Robots-Tag/i,
      );
    },
  );
});

test('HTTP CSS verifier accepts safe same-origin CSS with SC-15 headers and rejects unsafe CSS or missing headers', async () => {
  const validCssHeaders = {
    ...VALID_SC15_RESPONSE_HEADERS,
    'Content-Type': 'text/css; charset=utf-8',
  };

  await withMockServer(
    (_req, res) => {
      res.writeHead(200, validCssHeaders);
      res.end(VALID_STYLES_CSS);
    },
    async (url) => {
      const css = await assertHostingCssHttpResponse({ url, requireSecurityHeaders: true });
      assert.ok(css.includes('color-scheme'));
    },
  );

  await withMockServer(
    (_req, res) => {
      res.writeHead(200, validCssHeaders);
      res.end('@import url("https://evil.example/x.css");');
    },
    async (url) => {
      await assert.rejects(
        () => assertHostingCssHttpResponse({ url, requireSecurityHeaders: true }),
        /@import|external/i,
      );
    },
  );

  await withMockServer(
    (_req, res) => {
      res.writeHead(200, { ...validCssHeaders, 'Content-Type': 'text/plain; charset=utf-8' });
      res.end(VALID_STYLES_CSS);
    },
    async (url) => {
      await assert.rejects(
        () => assertHostingCssHttpResponse({ url, requireSecurityHeaders: true }),
        /text\/css/i,
      );
    },
  );
});

test('validates /q/* rewrites, bilingual QR fallback page, and rejects missing QR protection or leaked codes', () => {
  withTempWorkspace(makeHostingFiles(), (dir) => {
    const ok = validateHostingConfig({ repoRoot: dir, projectId: 'demo-dawr' });
    assert.equal(ok.projectId, 'demo-dawr');
  });

  // Missing /q/** rewrite fails
  withTempWorkspace(
    makeHostingFiles({
      'firebase.json': JSON.stringify({
        hosting: {
          public: 'hosting/public',
          cleanUrls: true,
          headers: VALID_HOSTING_HEADERS,
        },
        emulators: { hosting: { host: '127.0.0.1', port: 5000 } },
      }),
    }),
    (dir) => {
      assert.throws(
        () => validateHostingConfig({ repoRoot: dir, projectId: 'demo-dawr' }),
        /rewrite|\/q/i,
      );
    },
  );

  // Missing /q exact rewrite fails
  withTempWorkspace(
    makeHostingFiles({
      'firebase.json': JSON.stringify({
        hosting: {
          public: 'hosting/public',
          cleanUrls: true,
          rewrites: [{ source: '/q/**', destination: '/q/index.html' }],
          headers: VALID_HOSTING_HEADERS,
        },
        emulators: { hosting: { host: '127.0.0.1', port: 5000 } },
      }),
    }),
    (dir) => {
      assert.throws(
        () => validateHostingConfig({ repoRoot: dir, projectId: 'demo-dawr' }),
        /rewrite|\/q/i,
      );
    },
  );

  // Missing hosting/public/q/index.html fails
  withTempWorkspace(
    makeHostingFiles({ 'hosting/public/q/index.html': null }),
    (dir) => {
      assert.throws(
        () => validateHostingConfig({ repoRoot: dir, projectId: 'demo-dawr' }),
        /q\/index\.html|qr fallback/i,
      );
    },
  );

  // Forwarding scanned code in install link fails
  const unapprovedLink = VALID_QR_HTML.replaceAll(
    'https://github.com/alisameh05/Dawr/releases/latest',
    'https://github.com/alisameh05/Dawr/releases/latest?code=K7M4P9',
  );
  withTempWorkspace(
    makeHostingFiles({ 'hosting/public/q/index.html': unapprovedLink }),
    (dir) => {
      assert.throws(
        () => validateHostingConfig({ repoRoot: dir, projectId: 'demo-dawr' }),
        /unapproved link|releases\/latest/i,
      );
    },
  );

  // Missing 6-character fallback code instructions fails
  const missingCodeHint = VALID_QR_HTML.replace('six-character fallback code', 'app screen');
  withTempWorkspace(
    makeHostingFiles({ 'hosting/public/q/index.html': missingCodeHint }),
    (dir) => {
      assert.throws(
        () => validateHostingConfig({ repoRoot: dir, projectId: 'demo-dawr' }),
        /fallback code|6-character|six-character/i,
      );
    },
  );

  // Missing Arabic RTL direction fails
  const missingQrRtl = VALID_QR_HTML.replace('id="ar" lang="ar" dir="rtl"', 'id="ar" lang="ar" dir="ltr"');
  withTempWorkspace(
    makeHostingFiles({ 'hosting/public/q/index.html': missingQrRtl }),
    (dir) => {
      assert.throws(
        () => validateHostingConfig({ repoRoot: dir, projectId: 'demo-dawr' }),
        /rtl/i,
      );
    },
  );

  // Higher-precedence non-destination rewrite fails instead of falling through
  withTempWorkspace(
    makeHostingFiles({
      'firebase.json': JSON.stringify({
        hosting: {
          public: 'hosting/public',
          cleanUrls: true,
          rewrites: [
            { source: '/q/**', function: 'dynamicQrLookup' },
            ...VALID_QR_REWRITES,
          ],
          headers: VALID_HOSTING_HEADERS,
        },
        emulators: { hosting: { host: '127.0.0.1', port: 5000 } },
      }),
    }),
    (dir) => {
      assert.throws(
        () => validateHostingConfig({ repoRoot: dir, projectId: 'demo-dawr' }),
        /rewrite|<function>/i,
      );
    },
  );

  // Script injection in q/index.html fails
  const scriptedQr = VALID_QR_HTML.replace('</body>', '<script>fetch("/api")</script></body>');
  withTempWorkspace(
    makeHostingFiles({ 'hosting/public/q/index.html': scriptedQr }),
    (dir) => {
      assert.throws(
        () => validateHostingConfig({ repoRoot: dir, projectId: 'demo-dawr' }),
        /script-free/i,
      );
    },
  );

  // Disallowed /q#frag link fails
  const qrFragLink = VALID_QR_HTML.replace(
    '</body>',
    '<a href="/q#leak">retry</a></body>',
  );
  withTempWorkspace(
    makeHostingFiles({ 'hosting/public/q/index.html': qrFragLink }),
    (dir) => {
      assert.throws(
        () => validateHostingConfig({ repoRoot: dir, projectId: 'demo-dawr' }),
        /disallowed QR/i,
      );
    },
  );
});

test('HTTP verifier validates bilingual /q/* responses and rejects missing QR protection, leaked codes, or scripts', async () => {
  const validQrHeaders = {
    ...VALID_SC15_RESPONSE_HEADERS,
    'X-Robots-Tag': 'noindex, nofollow, noarchive',
  };

  await withMockServer(
    (_req, res) => {
      res.writeHead(200, validQrHeaders);
      res.end(VALID_QR_HTML);
    },
    async (url) => {
      const body = await assertHostingHttpResponse({
        url,
        requireSecurityHeaders: true,
        robotsPolicy: 'require',
        pageType: 'qr',
        forbiddenCode: 'K7M4P9',
      });
      assert.ok(body.includes('https://github.com/alisameh05/Dawr/releases/latest'));
    },
  );

  // Does not false-positive when a code shares characters with HTML tag names (e.g. <header> vs HEADER)
  await withMockServer(
    (_req, res) => {
      res.writeHead(200, validQrHeaders);
      res.end(VALID_QR_HTML.replace('<main>', '<header class="site-header"></header><main>'));
    },
    async (url) => {
      await assertHostingHttpResponse({
        url,
        requireSecurityHeaders: true,
        robotsPolicy: 'require',
        pageType: 'qr',
        forbiddenCode: 'HEADER',
      });
    },
  );

  // Rejects when scanned code is echoed in body even if link is clean
  await withMockServer(
    (_req, res) => {
      res.writeHead(200, validQrHeaders);
      res.end(VALID_QR_HTML.replace('Continue in the DAWR app', 'Continue for K7M4P9'));
    },
    async (url) => {
      await assert.rejects(
        () =>
          assertHostingHttpResponse({
            url,
            requireSecurityHeaders: true,
            robotsPolicy: 'require',
            pageType: 'qr',
            forbiddenCode: 'K7M4P9',
          }),
        /disclose|forward|K7M4P9/i,
      );
    },
  );

  // Rejects when install link forwards code
  await withMockServer(
    (_req, res) => {
      res.writeHead(200, validQrHeaders);
      res.end(
        VALID_QR_HTML.replaceAll(
          'https://github.com/alisameh05/Dawr/releases/latest',
          'https://github.com/alisameh05/Dawr/releases/latest?code=N8T3Q6',
        ),
      );
    },
    async (url) => {
      await assert.rejects(
        () =>
          assertHostingHttpResponse({
            url,
            requireSecurityHeaders: true,
            robotsPolicy: 'require',
            pageType: 'qr',
            forbiddenCode: 'N8T3Q6',
          }),
        /disclose|forward|unapproved link|N8T3Q6/i,
      );
    },
  );

  // Rejects missing X-Robots-Tag on QR route
  await withMockServer(
    (_req, res) => {
      res.writeHead(200, VALID_SC15_RESPONSE_HEADERS);
      res.end(VALID_QR_HTML);
    },
    async (url) => {
      await assert.rejects(
        () =>
          assertHostingHttpResponse({
            url,
            requireSecurityHeaders: true,
            robotsPolicy: 'require',
            pageType: 'qr',
          }),
        /X-Robots-Tag/i,
      );
    },
  );

  // Rejects missing Referrer-Policy on QR route
  const withoutReferrerPolicy = { ...validQrHeaders };
  delete withoutReferrerPolicy['Referrer-Policy'];
  await withMockServer(
    (_req, res) => {
      res.writeHead(200, withoutReferrerPolicy);
      res.end(VALID_QR_HTML);
    },
    async (url) => {
      await assert.rejects(
        () =>
          assertHostingHttpResponse({
            url,
            requireSecurityHeaders: true,
            robotsPolicy: 'require',
            pageType: 'qr',
          }),
        /Referrer-Policy/i,
      );
    },
  );
});
