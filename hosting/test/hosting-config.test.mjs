import test from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import { mkdtempSync, mkdirSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  PROJECT_MARKER,
  assertHostingHttpResponse,
  assertIsolatedHostingEmulatorEnv,
  assertLocalHostingProject,
  validateHostingConfig,
} from '../src/validate-hosting.mjs';

const __dirname = dirname(fileURLToPath(import.meta.url));
const repoRoot = resolve(__dirname, '..', '..');

const BASE_FIREBASE_JSON = JSON.stringify({
  hosting: { public: 'hosting/public' },
  emulators: { hosting: { host: '127.0.0.1', port: 5000 } },
});

const BASE_FIREBASERC = JSON.stringify({
  projects: { staging: 'dawr-staging' },
});

function makeHostingFiles(overrides = {}) {
  return {
    'firebase.json': BASE_FIREBASE_JSON,
    '.firebaserc': BASE_FIREBASERC,
    'hosting/public/index.html': `<!doctype html><html><body><h1>${PROJECT_MARKER}</h1></body></html>`,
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
        hosting: { public: 'hosting/public' },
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
    makeHostingFiles({ 'hosting/public/index.html': null }),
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
