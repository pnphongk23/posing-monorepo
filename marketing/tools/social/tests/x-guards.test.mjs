import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, readFileSync, readdirSync, writeFileSync, existsSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import { vnDate } from '../x-lib/week.mjs';

const social = fileURLToPath(new URL('..', import.meta.url));
const codeFiles = [
  'x-login.mjs',
  'x-read.mjs',
  ...readdirSync(join(social, 'x-lib')).map((f) => `x-lib/${f}`),
];

const withoutComments = (src) => src.replace(/\/\*[\s\S]*?\*\//g, '').replace(/(^|[^:'"`\\])\/\/.*$/gm, '$1');

// What the X code must never contain: anything that acts on the page, a write button, a login field,
// or a disguise. Reading is scrolling plus evaluate.
const FORBIDDEN = [
  [/\.(?:click|dblclick|tap|fill|type|press|check|uncheck|hover|dragTo|setInputFiles|selectOption|dispatchEvent)\s*\(/, 'DOM action'],
  [/\bkeyboard\b/, 'keyboard'],
  [/data-testid\s*=\s*['"]?\s*(?:un)?(?:like|retweet|reply|tweetButton\w*|[\w-]*follow\w*)\b/i, 'like/repost/reply/follow/post selector'],
  [/getByTestId\s*\(/, 'getByTestId'],
  [/input\s*\[[^\]]*password/i, 'password field'],
  [/autocomplete\s*=\s*['"]?(?:current|new)-password/i, 'password field'],
  [/\bproxy\b|userAgent|user-agent|fingerprint|stealth|addInitScript|setExtraHTTPHeaders|\.route\s*\(/i, 'disguise or request rewriting'],
];

function violations(src) {
  const code = withoutComments(src);
  return FORBIDDEN.filter(([pattern]) => pattern.test(code)).map(([, why]) => why);
}

test('the X code has no selector or call that likes, reposts, replies, follows, posts or types a password', () => {
  for (const must of ['x-login.mjs', 'x-read.mjs', 'x-lib/reader.mjs', 'x-lib/parse-post.mjs']) assert.ok(codeFiles.includes(must), `not scanned: ${must}`);
  for (const file of codeFiles) {
    assert.deepEqual(violations(readFileSync(join(social, file), 'utf8')), [], file);
  }
});

test('the guard itself bites: each forbidden pattern is caught in a sample', () => {
  const samples = {
    'DOM action': "await page.click('a')",
    keyboard: 'await page.keyboard.press("Enter")',
    'like/repost/reply/follow/post selector': 'page.locator(\'[data-testid="like"]\')',
    'password field': "page.locator('input[name=\"password\"]')",
    'disguise or request rewriting': "chromium.launch({ proxy: { server: 'x' } })",
  };
  for (const [why, code] of Object.entries(samples)) assert.ok(violations(code).includes(why), why);
  assert.ok(violations("await page.fill('input[name=\"password\"]', secret)").includes('DOM action'));
  for (const bad of ['unlike', 'retweet', 'unretweet', 'reply', 'tweetButtonInline', 'follow', 'UserCell-Follow']) {
    assert.ok(violations(`$('[data-testid="${bad}"]')`).includes('like/repost/reply/follow/post selector'), bad);
  }
  assert.deepEqual(violations('// page.click()\nconst a = "https://x.com/devperson"; page.mouse.wheel(0, 300)'), []);
});

test('the browser is a real, visible Chrome with no launch tricks', () => {
  for (const file of ['x-login.mjs', 'x-read.mjs']) {
    const code = readFileSync(join(social, file), 'utf8');
    assert.match(code, /channel: 'chrome', headless: false/, file);
    assert.doesNotMatch(code, /\bargs\s*:|ignoreDefaultArgs|executablePath/, file);
  }
});

// ── the CLI: stop and refusal happen before any browser exists ──────────────────────

function runCli(home) {
  const result = spawnSync(process.execPath, [join(social, 'x-read.mjs')], {
    env: { ...process.env, AI_POSE_HOME: home, X_DAILY_LIMIT: '100' },
    encoding: 'utf8',
    timeout: 20000,
  });
  return { code: result.status, out: result.stdout, err: result.stderr, signal: result.signal };
}

test('CLI: a stop written today makes x:read exit 2 at once, without creating a profile or opening Chrome', () => {
  const home = mkdtempSync(join(tmpdir(), 'xcli-'));
  writeFileSync(join(home, 'x-state.json'), JSON.stringify({ date: vnDate(new Date()), read: 3, stopped: true, reason: '@a: captcha' }));
  const result = runCli(home);
  assert.equal(result.code, 2, result.err);
  assert.match(result.out, /STOP hôm nay.*captcha/);
  assert.equal(existsSync(join(home, 'x-profile')), false);
});

test('CLI: with an approved source but no login profile x:read refuses before any browser exists', () => {
  const home = mkdtempSync(join(tmpdir(), 'xcli-'));
  const result = runCli(home);
  assert.equal(result.code, 2, result.err);
  assert.match(result.err, /Chưa có profile.*x:login/);
  assert.equal(existsSync(join(home, 'x-profile')), false);
});

test('CLI: a damaged state file is reported and refused', () => {
  const home = mkdtempSync(join(tmpdir(), 'xcli-'));
  mkdirSync(home, { recursive: true });
  writeFileSync(join(home, 'x-state.json'), '{oops');
  const result = runCli(home);
  assert.equal(result.code, 2);
  assert.match(result.err, /LỖI state/);
});
