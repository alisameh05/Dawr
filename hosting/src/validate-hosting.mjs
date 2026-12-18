import { existsSync, readFileSync, statSync } from 'node:fs';
import { dirname, isAbsolute, join, relative, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

export const PROJECT_MARKER = 'DAWR';
const LOOPBACK_HOSTS = new Set(['127.0.0.1', 'localhost', '[::1]']);
const LIVE_PROJECTS = new Set(['dawr-staging', 'dawr-prod']);

export const REQUIRED_GLOBAL_HEADERS = Object.freeze({
  'referrer-policy': 'no-referrer',
  'strict-transport-security': 'max-age=31536000; includeSubDomains',
  'x-content-type-options': 'nosniff',
  'x-frame-options': 'DENY',
  'content-security-policy':
    "default-src 'none'; style-src 'self'; img-src 'self'; base-uri 'none'; frame-ancestors 'none'; form-action 'none'",
});

export const REQUIRED_QR_HEADERS = Object.freeze({
  'x-robots-tag': 'noindex, nofollow, noarchive',
});

export const APPROVED_INSTALL_URL = 'https://github.com/alisameh05/Dawr/releases/latest';
export const QR_FALLBACK_DESTINATION = '/q/index.html';

/**
 * Parses a JSON file and throws an actionable error naming the file on failure.
 */
function readJsonFile(filePath, label) {
  if (!existsSync(filePath)) {
    throw new Error(`Missing ${label} at ${filePath}.`);
  }
  const raw = readFileSync(filePath, 'utf8');
  try {
    return JSON.parse(raw);
  } catch (err) {
    const detail = err instanceof Error ? err.message : String(err);
    throw new Error(`Invalid JSON in ${label}: ${detail}`);
  }
}

/**
 * Ensures local Hosting verification targets an isolated demo-* project only.
 */
export function assertLocalHostingProject(projectId) {
  const trimmed = typeof projectId === 'string' ? projectId.trim() : '';
  if (!trimmed || LIVE_PROJECTS.has(trimmed) || !trimmed.startsWith('demo-')) {
    throw new Error(
      `Refusing to run Hosting check against non-demo project "${trimmed}". Use an isolated demo-* project (e.g., demo-dawr).`,
    );
  }
  return trimmed;
}

/**
 * Parses a host:port endpoint string and verifies it targets a loopback address.
 */
function assertLoopbackEndpoint(rawValue, envName) {
  const trimmed = rawValue.trim();
  const lastColon = trimmed.lastIndexOf(':');
  if (lastColon <= 0 || lastColon === trimmed.length - 1) {
    throw new Error(`${envName} must be in host:port format (got "${rawValue}").`);
  }
  const host = trimmed.slice(0, lastColon);
  const port = Number(trimmed.slice(lastColon + 1));
  if (!LOOPBACK_HOSTS.has(host)) {
    throw new Error(
      `${envName} must target a local loopback host (127.0.0.1, localhost, or [::1]), got "${host}".`,
    );
  }
  if (!Number.isInteger(port) || port <= 0 || port > 65535) {
    throw new Error(`${envName} has invalid port in "${rawValue}".`);
  }
}

/**
 * Strips HTML comments and tags to return normalized visible text.
 */
function stripHtmlToText(html) {
  return html.replace(/<!--[\s\S]*?-->/g, ' ').replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' ').trim();
}

/**
 * Extracts visible text inside <body> after stripping HTML comments and tags.
 */
function extractVisibleBodyText(html) {
  const withoutComments = html.replace(/<!--[\s\S]*?-->/g, ' ');
  const bodyMatch = /<body\b[^>]*>([\s\S]*?)<\/body>/i.exec(withoutComments);
  const target = bodyMatch ? bodyMatch[1] : '';
  return stripHtmlToText(target);
}

/**
 * Enforces static zero-script and SC-15 CSP-compatible HTML posture.
 */
export function assertStaticHtmlPosture(html, sourceLabel) {
  if (/<script\b/i.test(html) || /(?:^|[\s/])on[a-z]+\s*=/i.test(html) || /javascript\s*:/i.test(html)) {
    throw new Error(`${sourceLabel} must remain script-free (found script tag or inline handler).`);
  }
  if (/<style\b/i.test(html) || /(?:^|[\s/])style\s*=/i.test(html)) {
    throw new Error(
      `${sourceLabel} must not contain inline styles (<style> or style=) under style-src 'self'.`,
    );
  }
  if (/<(base|form|iframe|frame|object|embed)\b/i.test(html)) {
    throw new Error(
      `${sourceLabel} must not contain base, form, iframe, or embedded object elements.`,
    );
  }
  if (/http-equiv\s*=\s*["']?refresh/i.test(html)) {
    throw new Error(`${sourceLabel} must not use meta refresh redirects.`);
  }

  const externalAssetPattern =
    /<(?:link|img|source|video|audio)\b[^>]*\b(?:href|src)\s*=\s*(?:["']\s*)?(?:(?:https?:)?\/\/|data:|blob:)/i;
  if (externalAssetPattern.test(html)) {
    throw new Error(`${sourceLabel} must only load same-origin styles and images.`);
  }
}

/**
 * Verifies static HTML is script-free, CSP-safe, and carries the expected visible marker in <body>.
 */
export function assertScriptFreeProjectHtml(html, sourceLabel, marker = PROJECT_MARKER) {
  assertStaticHtmlPosture(html, sourceLabel);
  const visibleBodyText = extractVisibleBodyText(html);
  if (!visibleBodyText.includes(marker)) {
    throw new Error(`${sourceLabel} is missing the expected visible marker "${marker}" inside <body>.`);
  }
}

/**
 * Verifies static CSS avoids external network fetches and script expressions.
 */
export function assertSafeStaticCss(cssText, sourceLabel) {
  if (/@import\b/i.test(cssText) || /javascript\s*:/i.test(cssText) || /expression\s*\(/i.test(cssText)) {
    throw new Error(`${sourceLabel} must not use @import, javascript:, or expression().`);
  }
  if (/url\(\s*["']?\s*(?:https?:)?\/\//i.test(cssText)) {
    throw new Error(`${sourceLabel} must not reference external URLs.`);
  }
}

/**
 * Extracts text from a <section> matching the given lang and dir attributes.
 */
function extractSectionTextByLangDir(html, lang, dir) {
  const withoutComments = html.replace(/<!--[\s\S]*?-->/g, ' ');
  const sectionPattern = /<section\b([^>]*)>([\s\S]*?)<\/section>/gi;
  const langRegex = new RegExp(`\\blang\\s*=\\s*["']${lang}["']`, 'i');
  const dirRegex = new RegExp(`\\bdir\\s*=\\s*["']${dir}["']`, 'i');

  const matches = [];
  for (const match of withoutComments.matchAll(sectionPattern)) {
    const attrs = match[1];
    if (langRegex.test(attrs) && dirRegex.test(attrs)) {
      matches.push(stripHtmlToText(match[2]));
    }
  }
  return matches.join(' ').trim();
}

function hasMatchingTag(html, tagName, attributePredicates) {
  const tagPattern = new RegExp(`<${tagName}\\b([^>]*)>`, 'gi');
  for (const match of html.matchAll(tagPattern)) {
    const attrs = match[1];
    if (attributePredicates.every((re) => re.test(attrs))) {
      return true;
    }
  }
  return false;
}

/**
 * Verifies responsive viewport meta tag and same-origin /styles.css link.
 */
function assertViewportAndStylesheet(html, sourceLabel) {
  const hasViewport = hasMatchingTag(html, 'meta', [
    /\bname\s*=\s*["']?viewport["']?/i,
    /\bcontent\s*=\s*["'][^"']*width\s*=\s*device-width/i,
  ]);
  if (!hasViewport) {
    throw new Error(`${sourceLabel} must include a responsive viewport meta tag.`);
  }

  const hasStylesheet = hasMatchingTag(html, 'link', [
    /\brel\s*=\s*["']?stylesheet["']?/i,
    /\bhref\s*=\s*["']?\/?styles\.css["']?/i,
  ]);
  if (!hasStylesheet) {
    throw new Error(`${sourceLabel} must reference the same-origin /styles.css stylesheet.`);
  }
}

/**
 * Extracts required Arabic RTL and English LTR sections from bilingual static Hosting HTML.
 */
function extractBilingualSections(html, sourceLabel) {
  const arabicText = extractSectionTextByLangDir(html, 'ar', 'rtl');
  if (!arabicText || !/[\u0600-\u06FF]/.test(arabicText)) {
    throw new Error(`${sourceLabel} is missing an Arabic RTL section (lang="ar" dir="rtl").`);
  }
  const englishText = extractSectionTextByLangDir(html, 'en', 'ltr');
  if (!englishText) {
    throw new Error(`${sourceLabel} is missing an English LTR section (lang="en" dir="ltr").`);
  }
  return { arabicText, englishText };
}

/**
 * Verifies /privacy HTML serves Arabic RTL and English LTR disclosures distinguishing 24h erasure vs 30d backups.
 */
export function assertPrivacyPolicyHtml(html, sourceLabel) {
  assertScriptFreeProjectHtml(html, sourceLabel, PROJECT_MARKER);
  assertViewportAndStylesheet(html, sourceLabel);

  const { arabicText, englishText } = extractBilingualSections(html, sourceLabel);
  if (!/\b24\b/.test(arabicText) || !/ساعة/.test(arabicText) || !/(محو|حذف)/.test(arabicText)) {
    throw new Error(
      `${sourceLabel} Arabic RTL section must disclose live PII erasure within 24 hours.`,
    );
  }
  if (!/\b30\b/.test(arabicText) || !/يوم/.test(arabicText) || !/مشفرة/.test(arabicText) || !/الكوارث/.test(arabicText)) {
    throw new Error(
      `${sourceLabel} Arabic RTL section must disclose restricted encrypted disaster recovery copies kept up to 30 days.`,
    );
  }

  if (!/\b24\s*hours?\b/i.test(englishText) || !/(erased|erasure|deleted)/i.test(englishText)) {
    throw new Error(
      `${sourceLabel} English LTR section must disclose live PII erasure within 24 hours.`,
    );
  }
  if (
    !/\b30\s*days?\b/i.test(englishText) ||
    !/encrypted/i.test(englishText) ||
    !/(disaster\s+recovery|backup)/i.test(englishText)
  ) {
    throw new Error(
      `${sourceLabel} English LTR section must disclose restricted encrypted disaster recovery copies kept up to 30 days.`,
    );
  }
}

/**
 * Extracts href attribute values from all <a> tags outside HTML comments.
 */
function extractAnchorHrefs(html) {
  const withoutComments = html.replace(/<!--[\s\S]*?-->/g, ' ');
  const hrefs = [];
  for (const match of withoutComments.matchAll(/<a\b([^>]*)>/gi)) {
    const attrs = match[1];
    const hrefMatch = /\bhref\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))/i.exec(attrs);
    if (hrefMatch) {
      hrefs.push((hrefMatch[1] ?? hrefMatch[2] ?? hrefMatch[3] ?? '').trim());
    }
  }
  return hrefs;
}

/**
 * Verifies /q/* HTML serves static bilingual RTL/LTR app guidance and links to the approved install destination without forwarding codes.
 */
export function assertQrFallbackHtml(html, sourceLabel, { forbiddenCode } = {}) {
  assertScriptFreeProjectHtml(html, sourceLabel, PROJECT_MARKER);
  assertViewportAndStylesheet(html, sourceLabel);

  const { arabicText, englishText } = extractBilingualSections(html, sourceLabel);
  if (!/(امسح|مسح)/.test(arabicText) || !/QR/i.test(arabicText) || !/دور/.test(arabicText)) {
    throw new Error(
      `${sourceLabel} Arabic RTL section must instruct visitors to scan the QR code inside Dawr.`,
    );
  }
  if (!/(?:\b6\b|ستة)/.test(arabicText) || !/(أحرف|حرف)/.test(arabicText) || !/(الرمز|رمز)/.test(arabicText)) {
    throw new Error(
      `${sourceLabel} Arabic RTL section must explain entering the 6-character fallback code inside Dawr.`,
    );
  }

  if (!/\bscan\b/i.test(englishText) || !/\bqr\b/i.test(englishText) || !/\bdawr\b/i.test(englishText)) {
    throw new Error(
      `${sourceLabel} English LTR section must instruct visitors to scan the QR code inside Dawr.`,
    );
  }
  if (
    !/\b(?:6|six)[-\s]+character\b/i.test(englishText) ||
    !/\bfallback\s+code\b/i.test(englishText)
  ) {
    throw new Error(
      `${sourceLabel} English LTR section must explain entering the six-character fallback code inside Dawr.`,
    );
  }

  const hrefs = extractAnchorHrefs(html);
  if (forbiddenCode) {
    const normalizedCode = String(forbiddenCode).trim().toLowerCase();
    const visibleBodyLower = extractVisibleBodyText(html).toLowerCase();
    const leakedInBody = Boolean(normalizedCode) && visibleBodyLower.includes(normalizedCode);
    const leakedInHref =
      Boolean(normalizedCode) && hrefs.some((href) => href.toLowerCase().includes(normalizedCode));
    if (leakedInBody || leakedInHref) {
      throw new Error(
        `${sourceLabel} must not disclose or forward the scanned code "${forbiddenCode}".`,
      );
    }
  }

  let hasApprovedInstallLink = false;
  for (const href of hrefs) {
    if (href === APPROVED_INSTALL_URL) {
      hasApprovedInstallLink = true;
      continue;
    }
    const isSafeRelative =
      href.startsWith('#') || (href.startsWith('/') && !href.startsWith('//') && !href.includes('\\'));
    if (isSafeRelative) {
      if (href.includes('?') || /^\/q(?:$|[/?#])/i.test(href)) {
        throw new Error(
          `${sourceLabel} contains disallowed QR or query link destination "${href}".`,
        );
      }
      continue;
    }
    throw new Error(
      `${sourceLabel} contains unapproved link destination "${href}"; only ${APPROVED_INSTALL_URL} or safe same-origin links are allowed.`,
    );
  }

  if (!hasApprovedInstallLink) {
    throw new Error(
      `${sourceLabel} must link directly to the approved installation destination "${APPROVED_INSTALL_URL}".`,
    );
  }
}

/**
 * Resolves and validates local Hosting emulator environment variables.
 */
export function assertIsolatedHostingEmulatorEnv(env = process.env) {
  const hubHost = env.FIREBASE_EMULATOR_HUB?.trim();
  const hostingHost = env.FIREBASE_HOSTING_EMULATOR_HOST?.trim();
  if (!hubHost && !hostingHost) {
    throw new Error(
      'Hosting emulator environment is not active (missing FIREBASE_EMULATOR_HUB). Run via `firebase emulators:exec --only hosting`.',
    );
  }
  if (hubHost) {
    assertLoopbackEndpoint(hubHost, 'FIREBASE_EMULATOR_HUB');
  }
  if (hostingHost) {
    assertLoopbackEndpoint(hostingHost, 'FIREBASE_HOSTING_EMULATOR_HOST');
  }

  let projectId = env.GCLOUD_PROJECT ?? env.GOOGLE_CLOUD_PROJECT ?? env.DAWR_PROJECT_ID;
  if (!projectId && env.FIREBASE_CONFIG?.trim().startsWith('{')) {
    try {
      const parsed = JSON.parse(env.FIREBASE_CONFIG);
      if (typeof parsed.projectId === 'string') {
        projectId = parsed.projectId;
      }
    } catch {
      // Fall through to assertLocalHostingProject which rejects empty project IDs.
    }
  }

  return {
    projectId: assertLocalHostingProject(projectId ?? ''),
  };
}

/**
 * Normalizes header values for case-insensitive / whitespace-tolerant SC-15 comparison.
 */
function normalizeHeaderValue(value) {
  return String(value ?? '').trim().replace(/\s+/g, ' ').toLowerCase();
}

/**
 * Converts a Firebase Hosting source glob (e.g., "/**", "/q/**", "**") into a POSIX-path RegExp.
 */
function globToRegExp(globPattern) {
  const normalized = globPattern.startsWith('/') ? globPattern : `/${globPattern}`;
  const regexBody = normalized
    .replace(/[.+^${}()|[\]\\]/g, '\\$&')
    .replace(/\*\*/g, '__GLOBSTAR__')
    .replace(/\*/g, '[^/]*')
    .replace(/__GLOBSTAR__/g, '.*');
  return new RegExp(`^${regexBody}$`, 'u');
}

/**
 * Matches a firebase.json source/regex rule against a normalized POSIX route path (e.g., "/", "/privacy", "/q/TEST99").
 */
function ruleMatchesPath(
  rule,
  posixPath,
  { allowQrWildcardAlias = false, contextLabel = 'firebase.json rule' } = {},
) {
  if (!rule || typeof rule !== 'object') {
    return false;
  }
  const hasSource = typeof rule.source === 'string' && rule.source.trim().length > 0;
  const hasRegex = typeof rule.regex === 'string' && rule.regex.trim().length > 0;
  if (hasSource === hasRegex) {
    return false;
  }
  if (hasSource) {
    const src = rule.source.trim();
    if (allowQrWildcardAlias && src === '/q/**') {
      return posixPath === '/q' || posixPath.startsWith('/q/');
    }
    return globToRegExp(src).test(posixPath);
  }
  const pattern = rule.regex.trim();
  try {
    return new RegExp(pattern, 'u').test(posixPath);
  } catch (err) {
    const detail = err instanceof Error ? err.message : String(err);
    throw new Error(`Invalid regex "${pattern}" in ${contextLabel}: ${detail}`);
  }
}

/**
 * Verifies a header reader (Map or Headers) has exact normalized matches for every expected entry.
 */
function assertHeaderEntriesMatch(headerSource, expectedHeaders, contextLabel) {
  for (const [key, expectedValue] of Object.entries(expectedHeaders)) {
    const actual = headerSource.get(key);
    if (!actual) {
      throw new Error(`${contextLabel} is missing required header "${key}".`);
    }
    if (normalizeHeaderValue(actual) !== normalizeHeaderValue(expectedValue)) {
      throw new Error(
        `${contextLabel} header "${key}" must equal "${expectedValue}", got "${actual}".`,
      );
    }
  }
}

/**
 * Reads a required file inside hosting.public, rejecting missing paths and non-files.
 */
function readRequiredPublicFile(resolvedPublicDir, fileName, description) {
  const filePath = join(resolvedPublicDir, fileName);
  if (!existsSync(filePath) || !statSync(filePath).isFile()) {
    throw new Error(`Missing ${description} at ${filePath}.`);
  }
  return {
    filePath,
    content: readFileSync(filePath, 'utf8'),
  };
}

/**
 * Validates firebase.json hosting.headers entries against SC-15 requirements across public and /q/** routes.
 */
export function assertHostingHeadersConfig(headersConfig) {
  if (!Array.isArray(headersConfig)) {
    throw new Error('firebase.json must define "hosting.headers" as an array enforcing SC-15 headers.');
  }

  const normalizedRules = [];
  for (const rule of headersConfig) {
    if (!rule || typeof rule !== 'object' || !Array.isArray(rule.headers)) {
      throw new Error('Each entry in firebase.json "hosting.headers" must specify a pattern and array "headers".');
    }
    const hasSource = typeof rule.source === 'string' && rule.source.trim().length > 0;
    const hasRegex = typeof rule.regex === 'string' && rule.regex.trim().length > 0;
    if (hasSource === hasRegex) {
      throw new Error('Each entry in firebase.json "hosting.headers" must specify either "source" or "regex".');
    }

    const headerMap = new Map();
    for (const h of rule.headers) {
      if (!h || typeof h.key !== 'string' || typeof h.value !== 'string') {
        throw new Error(`Invalid header entry under hosting.headers pattern "${rule.source ?? rule.regex}".`);
      }
      headerMap.set(h.key.trim().toLowerCase(), h.value.trim());
    }
    normalizedRules.push({ rule, headerMap });
  }

  const resolveEffectiveHeaders = (routePath) => {
    const merged = new Map();
    for (const entry of normalizedRules) {
      if (
        ruleMatchesPath(entry.rule, routePath, {
          allowQrWildcardAlias: true,
          contextLabel: 'firebase.json hosting.headers',
        })
      ) {
        for (const [k, v] of entry.headerMap.entries()) {
          merged.set(k, v);
        }
      }
    }
    return merged;
  };

  for (const publicPath of ['/', '/privacy', '/styles.css', '/queue']) {
    const effective = resolveEffectiveHeaders(publicPath);
    assertHeaderEntriesMatch(
      effective,
      REQUIRED_GLOBAL_HEADERS,
      `firebase.json hosting.headers for "${publicPath}"`,
    );
    if (effective.has('x-robots-tag')) {
      throw new Error(
        `firebase.json hosting.headers must not apply QR-only X-Robots-Tag to "${publicPath}".`,
      );
    }
  }

  for (const qrPath of ['/q', '/q/', '/q/TEST99', '/q/K7M4P9', '/q/index.html']) {
    const effective = resolveEffectiveHeaders(qrPath);
    assertHeaderEntriesMatch(
      effective,
      REQUIRED_GLOBAL_HEADERS,
      `firebase.json hosting.headers for "${qrPath}"`,
    );
    assertHeaderEntriesMatch(
      effective,
      REQUIRED_QR_HEADERS,
      `firebase.json hosting.headers for "${qrPath}"`,
    );
  }
}

/**
 * Validates firebase.json hosting.rewrites routes /q and /q/* to the static QR fallback page under /q/.
 */
export function assertHostingRewritesConfig(rewritesConfig) {
  if (!Array.isArray(rewritesConfig) || rewritesConfig.length === 0) {
    throw new Error(
      'firebase.json must define "hosting.rewrites" routing /q and /q/* to /q/index.html.',
    );
  }

  const resolveDestination = (routePath) => {
    for (const rule of rewritesConfig) {
      if (
        !ruleMatchesPath(rule, routePath, {
          allowQrWildcardAlias: false,
          contextLabel: 'firebase.json hosting.rewrites',
        })
      ) {
        continue;
      }
      if (typeof rule.destination !== 'string' || rule.destination.trim().length === 0) {
        return rule.function ? '<function>' : rule.run ? '<run>' : '<non-destination>';
      }
      return rule.destination.trim();
    }
    return null;
  };

  for (const qrPath of ['/q', '/q/', '/q/K7M4P9', '/q/N8T3Q6']) {
    const destination = resolveDestination(qrPath);
    if (destination !== QR_FALLBACK_DESTINATION) {
      throw new Error(
        `firebase.json hosting.rewrites must route "${qrPath}" to "${QR_FALLBACK_DESTINATION}", got "${destination ?? 'none'}".`,
      );
    }
  }
}

/**
 * Validates firebase.json, .firebaserc, Hosting public root, SC-15 headers, and static HTML.
 */
export function validateHostingConfig({
  repoRoot,
  projectId = 'demo-dawr',
  marker = PROJECT_MARKER,
}) {
  const safeProjectId = assertLocalHostingProject(projectId);
  const resolvedRoot = resolve(repoRoot);

  const firebaseJson = readJsonFile(join(resolvedRoot, 'firebase.json'), 'firebase.json');
  const firebasercPath = join(resolvedRoot, '.firebaserc');
  if (existsSync(firebasercPath)) {
    const firebaserc = readJsonFile(firebasercPath, '.firebaserc');
    if (firebaserc?.projects?.default) {
      throw new Error('.firebaserc must not define an implicit "default" project alias.');
    }
  }

  const hostingPublic = firebaseJson?.hosting?.public;
  if (typeof hostingPublic !== 'string' || hostingPublic.trim().length === 0) {
    throw new Error('firebase.json is missing a valid "hosting.public" path.');
  }
  if (firebaseJson?.hosting?.cleanUrls !== true) {
    throw new Error('firebase.json must set "hosting.cleanUrls" to true so /privacy resolves cleanly.');
  }
  assertHostingHeadersConfig(firebaseJson?.hosting?.headers);
  assertHostingRewritesConfig(firebaseJson?.hosting?.rewrites);

  const resolvedPublicDir = resolve(resolvedRoot, hostingPublic);
  const rel = relative(resolvedRoot, resolvedPublicDir);
  if (rel.startsWith('..') || isAbsolute(rel)) {
    throw new Error(`hosting.public ("${hostingPublic}") must resolve inside the repository root.`);
  }
  if (!existsSync(resolvedPublicDir) || !statSync(resolvedPublicDir).isDirectory()) {
    throw new Error(`Hosting public directory does not exist at ${resolvedPublicDir}.`);
  }

  const { filePath: indexPath, content: indexHtml } = readRequiredPublicFile(
    resolvedPublicDir,
    'index.html',
    'landing page',
  );
  assertScriptFreeProjectHtml(indexHtml, 'hosting/public/index.html', marker);

  const { filePath: stylesPath, content: stylesCss } = readRequiredPublicFile(
    resolvedPublicDir,
    'styles.css',
    'stylesheet',
  );
  assertSafeStaticCss(stylesCss, 'hosting/public/styles.css');

  const { filePath: privacyPath, content: privacyHtml } = readRequiredPublicFile(
    resolvedPublicDir,
    'privacy.html',
    'bilingual privacy page',
  );
  assertPrivacyPolicyHtml(privacyHtml, 'hosting/public/privacy.html');

  const { filePath: qrFallbackPath, content: qrFallbackHtml } = readRequiredPublicFile(
    resolvedPublicDir,
    'q/index.html',
    'bilingual QR fallback page',
  );
  assertQrFallbackHtml(qrFallbackHtml, 'hosting/public/q/index.html');

  const hostingEmulator = firebaseJson?.emulators?.hosting;
  if (hostingEmulator !== undefined && (typeof hostingEmulator !== 'object' || hostingEmulator === null || Array.isArray(hostingEmulator))) {
    throw new Error('emulators.hosting in firebase.json must be an object.');
  }
  if (hostingEmulator?.host !== undefined && typeof hostingEmulator.host !== 'string') {
    throw new Error('emulators.hosting.host in firebase.json must be a string.');
  }
  if (hostingEmulator?.port !== undefined && typeof hostingEmulator.port !== 'number') {
    throw new Error('emulators.hosting.port in firebase.json must be a number.');
  }

  const emulatorHost = hostingEmulator?.host !== undefined ? hostingEmulator.host.trim() : '127.0.0.1';
  const emulatorPort = hostingEmulator?.port !== undefined ? hostingEmulator.port : 5000;

  if (!LOOPBACK_HOSTS.has(emulatorHost)) {
    throw new Error(`emulators.hosting.host must be a loopback address, got "${emulatorHost}".`);
  }
  if (!Number.isInteger(emulatorPort) || emulatorPort <= 0 || emulatorPort > 65535) {
    throw new Error(`emulators.hosting.port must be a valid TCP port, got "${emulatorPort}".`);
  }

  return {
    projectId: safeProjectId,
    hostingPublicRelative: hostingPublic,
    resolvedPublicDir,
    indexPath,
    privacyPath,
    qrFallbackPath,
    stylesPath,
    emulatorHost,
    emulatorPort,
  };
}

/**
 * Verifies SC-15 security headers and absence of cookies on an HTTP Response.
 */
export function assertHostingResponseHeaders(
  headers,
  sourceLabel,
  { robotsPolicy = 'ignore' } = {},
) {
  const setCookie = typeof headers.getSetCookie === 'function' ? headers.getSetCookie() : [];
  if (setCookie.length > 0 || headers.get('set-cookie')) {
    throw new Error(`${sourceLabel} must not set cookies (found Set-Cookie header).`);
  }

  assertHeaderEntriesMatch(headers, REQUIRED_GLOBAL_HEADERS, sourceLabel);

  if (robotsPolicy === 'require') {
    assertHeaderEntriesMatch(headers, REQUIRED_QR_HEADERS, sourceLabel);
  } else if (robotsPolicy === 'forbid') {
    if (headers.get('x-robots-tag')) {
      throw new Error(`${sourceLabel} must not set QR-only X-Robots-Tag header.`);
    }
  } else if (robotsPolicy !== 'ignore') {
    throw new Error(`Unsupported robotsPolicy "${robotsPolicy}". Expected "ignore", "require", or "forbid".`);
  }
}

/**
 * Fetches a local Hosting URL and verifies HTTP 200, expected Content-Type prefix, and optional SC-15 headers.
 */
async function fetchVerifiedHostingResource({
  url,
  expectedContentType,
  fetchImpl = fetch,
  requireSecurityHeaders = false,
  robotsPolicy = 'ignore',
}) {
  if (!requireSecurityHeaders && robotsPolicy !== 'ignore') {
    throw new Error('robotsPolicy requires requireSecurityHeaders: true.');
  }

  const response = await fetchImpl(url, { redirect: 'manual' });
  if (response.status !== 200) {
    throw new Error(`Expected HTTP 200 from ${url}, received HTTP ${response.status}.`);
  }

  const contentType = response.headers.get('content-type') ?? '';
  if (!contentType.toLowerCase().includes(expectedContentType)) {
    throw new Error(`Expected ${expectedContentType} Content-Type from ${url}, received "${contentType}".`);
  }

  if (requireSecurityHeaders) {
    assertHostingResponseHeaders(response.headers, `HTTP response from ${url}`, { robotsPolicy });
  }

  return {
    headers: response.headers,
    body: await response.text(),
  };
}

/**
 * Fetches a local Hosting route and verifies HTTP 200, HTML type, SC-15 headers, marker, and script-free body.
 */
export async function assertHostingHttpResponse({
  url,
  marker = PROJECT_MARKER,
  fetchImpl = fetch,
  requireSecurityHeaders = false,
  robotsPolicy = 'ignore',
  pageType = 'default',
  forbiddenCode = undefined,
}) {
  if (!['default', 'privacy', 'qr'].includes(pageType)) {
    throw new Error(
      `Unsupported pageType "${pageType}". Expected "default", "privacy", or "qr".`,
    );
  }

  const { body } = await fetchVerifiedHostingResource({
    url,
    expectedContentType: 'text/html',
    fetchImpl,
    requireSecurityHeaders,
    robotsPolicy,
  });

  if (pageType === 'privacy') {
    assertPrivacyPolicyHtml(body, `HTTP response from ${url}`);
  } else if (pageType === 'qr') {
    assertQrFallbackHtml(body, `HTTP response from ${url}`, { forbiddenCode });
  } else {
    assertScriptFreeProjectHtml(body, `HTTP response from ${url}`, marker);
  }
  return body;
}

/**
 * Fetches a local Hosting CSS asset and verifies HTTP 200, text/css type, SC-15 headers, and static CSS safety.
 */
export async function assertHostingCssHttpResponse({
  url,
  fetchImpl = fetch,
  requireSecurityHeaders = false,
  robotsPolicy = 'ignore',
}) {
  const { body } = await fetchVerifiedHostingResource({
    url,
    expectedContentType: 'text/css',
    fetchImpl,
    requireSecurityHeaders,
    robotsPolicy,
  });
  assertSafeStaticCss(body, `HTTP response from ${url}`);
  return body;
}

function parseCliOptions(argv) {
  let repoRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..', '..');
  let projectId = 'demo-dawr';

  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    if (arg === '--root' && argv[i + 1]) {
      repoRoot = resolve(argv[i + 1]);
      i += 1;
    } else if (arg === '--project' && argv[i + 1]) {
      projectId = argv[i + 1];
      i += 1;
    } else {
      throw new Error(`Unsupported argument "${arg}". Supported options: --root <dir> --project <demo-id>.`);
    }
  }

  return { repoRoot, projectId };
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  try {
    const options = parseCliOptions(process.argv.slice(2));
    const result = validateHostingConfig(options);
    console.log(
      `hosting-validate passed: target="${result.hostingPublicRelative}", emulator="http://${result.emulatorHost}:${result.emulatorPort}", project="${result.projectId}".`,
    );
  } catch (err) {
    console.error(`hosting-validate failed: ${err instanceof Error ? err.message : String(err)}`);
    process.exit(1);
  }
}
