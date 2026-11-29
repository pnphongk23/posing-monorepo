import assert from 'node:assert/strict';
import { existsSync, mkdtempSync, readFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';
import { loadState, markStopped } from '../x-lib/budget.mjs';
import { runReader } from '../x-lib/reader.mjs';
import { FakePage, fakeBrowser, fixtureHtml } from './support/fake-page.mjs';

const PROFILE = fixtureHtml('profile.html'); // pinned + 3 posts, plus an ad and a repost
const MORE = fixtureHtml('profile-more.html'); // 12 posts shown after scrolling
const url = (handle) => `https://x.com/${handle}`;
const NOW = new Date('2026-11-29T03:00:00Z');

function setup({ handles = ['devperson'], env = {}, clock = () => NOW, routes, scrolls } = {}) {
  const home = mkdtempSync(join(tmpdir(), 'xhome-'));
  const rawDir = join(home, 'raw');
  const sleeps = [];
  const opened = [];
  const sources = handles.map((handle) => ({ platform: 'x', handle: `@${handle}`, status: 'approved' }));
  const pages = [];
  const run = (extra = {}) => runReader({
    sources, home, rawDir, env, clock, rand: () => 0.5,
    sleep: async (ms) => { sleeps.push(ms); },
    openBrowser: async () => {
      const page = new FakePage(routes ?? Object.fromEntries(handles.map((h) => [url(h), { html: PROFILE.replaceAll('devperson', h) }])), { scrolls: scrolls ?? Array(20).fill(MORE) });
      pages.push(page);
      opened.push(page);
      return fakeBrowser(page);
    },
    ...extra,
  });
  const lines = () => (existsSync(join(rawDir, '2026-48', 'x.jsonl'))
    ? readFileSync(join(rawDir, '2026-48', 'x.jsonl'), 'utf8').split('\n').filter(Boolean).map((l) => JSON.parse(l))
    : []);
  return { home, run, sleeps, opened, pages, lines, state: (clock2 = clock) => loadState(join(home, 'x-state.json'), clock2()) };
}

test('reads exactly X_DAILY_LIMIT posts, saves each, and a second run the same day opens nothing', async () => {
  const t = setup({ env: { X_DAILY_LIMIT: '3' } });
  const first = await t.run();
  assert.equal(first.code, 0);
  assert.equal(t.lines().length, 3);
  assert.equal(t.state().read, 3);
  assert.deepEqual(t.lines().map((l) => l.kind), ['post', 'repost', 'post']); // pinned, the repost, post 1
  assert.ok(t.lines().every((l) => l.source === '@devperson'));
  assert.ok(!t.lines().some((l) => /status\/777$/.test(l.url)), 'the ad is never saved');

  const second = await t.run();
  assert.equal(second.code, 0);
  assert.match(second.message, /Hết budget/);
  assert.equal(t.opened.length, 1, 'no browser the second time');
  assert.equal(t.lines().length, 3);
});

test('with X_DAILY_LIMIT=100 repeated runs stop at 20 reads for the day', async () => {
  const t = setup({ env: { X_DAILY_LIMIT: '100' } });
  const counts = [];
  for (let i = 0; i < 4; i += 1) {
    await t.run();
    counts.push(t.state().read);
  }
  assert.deepEqual(counts, [10, 20, 20, 20]); // PER_RUN_CAP 10, then the hard cap
  assert.equal(t.opened.length, 2);
});

test('the day after, the budget is back', async () => {
  let now = NOW;
  const t = setup({ env: { X_DAILY_LIMIT: '2' }, clock: () => now });
  await t.run();
  assert.equal((await t.run()).code, 0);
  assert.equal(t.opened.length, 1);
  now = new Date('2026-11-29T17:00:00Z'); // 00:00 Vietnam, next day
  await t.run();
  assert.equal(t.opened.length, 2);
  assert.equal(t.state(() => now).read, 2);
});

test('budget is split across sources, with a human pause between them', async () => {
  const t = setup({ handles: ['alpha', 'beta'], env: { X_DAILY_LIMIT: '4' } });
  await t.run();
  const bySource = Object.groupBy(t.lines(), (l) => l.source);
  assert.equal(t.state().read, 4);
  assert.equal(Object.keys(bySource).length, 2, 'both sources visited');
  assert.ok(t.sleeps.includes(40000), 'pause between sources (20-60s)');
});

test('the source that goes first rotates from day to day', async () => {
  const firstVisited = async (iso) => {
    const t = setup({ handles: ['alpha', 'beta'], env: { X_DAILY_LIMIT: '1' }, clock: () => new Date(iso) });
    await t.run();
    return t.pages[0].visited[0];
  };
  const day1 = await firstVisited('2026-11-29T03:00:00Z');
  const day2 = await firstVisited('2026-11-30T03:00:00Z');
  assert.notEqual(day1, day2);
});

test('only approved X sources are ever opened', async () => {
  const t = setup({ handles: ['devperson'] });
  const sources = [
    { platform: 'x', handle: '@pendingguy', status: 'pending' },
    { platform: 'x', handle: '@rejectedguy', status: 'rejected' },
    { platform: 'tiktok', handle: '@tiktokguy', status: 'approved' },
    { platform: 'x', handle: '@devperson', status: 'approved' },
  ];
  await t.run({ sources });
  assert.deepEqual(t.pages[0].visited, [url('devperson')]);
});

test('no approved source means no browser at all', async () => {
  const t = setup();
  const result = await t.run({ sources: [{ platform: 'x', handle: '@x', status: 'pending' }] });
  assert.equal(result.code, 0);
  assert.match(result.message, /approved/);
  assert.equal(t.opened.length, 0);
});

test('an invalid handle in the sources file is refused instead of building a url from it', async () => {
  const t = setup();
  await assert.rejects(t.run({ sources: [{ platform: 'x', handle: '@a/../settings', status: 'approved' }] }), /handle X không hợp lệ/);
  assert.equal(t.opened.length, 0);
});

// ── STOP ────────────────────────────────────────────────────────────────────────────

test('captcha/rate-limit while scrolling stops: reads so far are kept, state says stopped, exit code is 2', async () => {
  const t = setup({ scrolls: [fixtureHtml('ratelimit.html')] });
  const result = await t.run();
  assert.equal(result.code, 2);
  assert.match(result.message, /STOP/);
  assert.match(result.message, /rate limit/);
  assert.equal(t.state().read, 5);
  assert.equal(t.state().stopped, true);
  assert.match(t.state().reason, /@devperson: rate limit/);
  assert.equal(t.pages[0].shots.length, 1, 'screenshot kept for the owner');
  assert.ok(t.pages[0].shots[0].startsWith(t.home));
});

test('after a STOP the next run exits straight away and never opens a browser', async () => {
  const t = setup({ scrolls: [fixtureHtml('ratelimit.html')] });
  await t.run();
  const again = await t.run();
  assert.equal(again.code, 2);
  assert.match(again.message, /Không chạy lại trong ngày/);
  assert.equal(t.opened.length, 1);
});

test('a STOP expires with the Vietnam day', async () => {
  let now = NOW;
  const t = setup({ scrolls: [], clock: () => now, env: { X_DAILY_LIMIT: '2' } });
  markStopped(join(t.home, 'x-state.json'), now, 'captcha');
  assert.equal((await t.run()).code, 2);
  now = new Date('2026-11-29T17:00:00Z');
  assert.equal((await t.run()).code, 0);
  assert.equal(t.opened.length, 1);
});

test('being sent to the login page on the first load stops before reading anything', async () => {
  const t = setup({ routes: { [url('devperson')]: { redirect: 'https://x.com/i/flow/login' }, 'https://x.com/i/flow/login': { html: fixtureHtml('login.html') } } });
  const result = await t.run();
  assert.equal(result.code, 2);
  assert.equal(t.state().read, 0);
  assert.equal(t.lines().length, 0);
  assert.match(t.state().reason, /\/i\/flow\/login/);
});

test('a profile that loads with zero posts is a STOP, never a silent empty file', async () => {
  const t = setup({ routes: { [url('devperson')]: { html: fixtureHtml('empty.html') } } });
  const result = await t.run();
  assert.equal(result.code, 2);
  assert.match(t.state().reason, /không đọc được bài nào/);
});

test('the browser is closed on every exit path', async () => {
  const stopped = setup({ routes: { [url('devperson')]: { html: fixtureHtml('captcha.html') } } });
  await stopped.run({ openBrowser: async () => {
    const browser = fakeBrowser(new FakePage({ [url('devperson')]: { html: fixtureHtml('captcha.html') } }));
    stopped.closeProbe = browser;
    return browser;
  } });
  assert.equal(stopped.closeProbe.closed, true);

  const crashing = setup();
  let probe;
  const result = await crashing.run({
    sleep: async () => { throw new Error('boom'); },
    openBrowser: async () => { probe = fakeBrowser(new FakePage({ [url('devperson')]: { html: PROFILE } }, { scrolls: [MORE] })); return probe; },
  });
  assert.equal(result.code, 2);
  assert.equal(probe.closed, true);
});

test('a crash mid-run loses no count: every post is on disk before the next one is read', async () => {
  const t = setup();
  let calls = 0;
  const result = await t.run({ sleep: async () => { calls += 1; if (calls >= 2) throw new Error('crash'); } });
  assert.equal(result.code, 2);
  assert.equal(t.state().read, 5);
});

// ── unexpected errors fail closed ───────────────────────────────────────────────────

class FailingPage extends FakePage {
  constructor(routes, failAt) {
    super(routes);
    this.failAt = failAt;
  }

  async goto(url) {
    if (this.failAt === 'goto') throw new Error('page.goto: Timeout 30000ms exceeded');
    return super.goto(url);
  }

  async evaluate(expression) {
    if (this.failAt === 'evaluate') throw new Error('Execution context was destroyed');
    return super.evaluate(expression);
  }
}

for (const failAt of ['goto', 'evaluate']) {
  test(`an unexpected error in ${failAt} stops the day: state stopped, exit 2, next run opens nothing`, async () => {
    const t = setup();
    const opens = [];
    const openBrowser = async () => {
      const browser = fakeBrowser(new FailingPage({ [url('devperson')]: { html: PROFILE } }, failAt));
      opens.push(browser);
      return browser;
    };
    const result = await t.run({ openBrowser });
    assert.equal(result.code, 2);
    assert.match(result.message, /STOP/);
    assert.equal(t.state().stopped, true);
    assert.match(t.state().reason, /^@devperson: lỗi bất ngờ: /);
    assert.equal(opens[0].page.shots.length, 1, 'screenshot attempted');
    assert.equal(opens[0].closed, true);

    const again = await t.run({ openBrowser });
    assert.equal(again.code, 2);
    assert.equal(opens.length, 1, 'no browser the second time');
  });
}

test('an error on the second source keeps what the first one read and still stops the day', async () => {
  const t = setup({ handles: ['alpha', 'beta'], env: { X_DAILY_LIMIT: '4' } });
  const routes = { [url('alpha')]: { html: PROFILE.replaceAll('devperson', 'alpha') } };
  const result = await t.run({
    openBrowser: async () => fakeBrowser(new FailingPage(routes, null)),
    sleep: async (ms) => { if (ms >= 20000) throw new Error('network down'); },
  });
  assert.equal(result.code, 2);
  assert.equal(t.state().read, 2);
  assert.match(t.state().reason, /@beta: lỗi bất ngờ: network down/);
  assert.match(result.message, /Đã đọc 2 bài/);
});

test('a post seen again on another day counts against that day but is not written twice', async () => {
  let now = new Date('2026-11-25T03:00:00Z');
  const t = setup({ env: { X_DAILY_LIMIT: '4' }, clock: () => now });
  await t.run();
  now = new Date('2026-11-26T03:00:00Z'); // same ISO week, next day
  await t.run();
  assert.equal(t.opened.length, 2);
  assert.equal(t.state(() => now).read, 4);
  assert.equal(t.lines().length, 4, 'same four posts, stored once');
});
