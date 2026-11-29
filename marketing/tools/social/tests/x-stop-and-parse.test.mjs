import assert from 'node:assert/strict';
import test from 'node:test';
import { parseArticle, extractPosts } from '../x-lib/parse-post.mjs';
import { detectStop, snapshotPage } from '../x-lib/stop-detector.mjs';
import { FakePage, fixtureHtml } from './support/fake-page.mjs';

const PROFILE = 'https://x.com/devperson';

async function snapshotOf(url, html, redirectTo) {
  const page = new FakePage({ [url]: redirectTo ? { redirect: redirectTo } : { html }, ...(redirectTo ? { [redirectTo]: { html } } : {}) });
  await page.goto(url);
  return snapshotPage(page);
}

test('a normal profile page does not stop the run', async () => {
  const snapshot = await snapshotOf(PROFILE, fixtureHtml('profile.html'));
  assert.equal(snapshot.articleCount, 6);
  assert.equal(detectStop(snapshot, { expectPosts: true }), null);
  assert.equal(detectStop(snapshot), null);
});

test('a handle that merely starts with "login" is not the login page', () => {
  const snapshot = { url: 'https://x.com/login_fan', text: 'posts', frameUrls: [], articleCount: 3 };
  assert.equal(detectStop(snapshot, { expectPosts: true }), null);
});

const STOP_CASES = [
  ['redirect to the login flow', 'https://x.com/devperson', 'login.html', 'https://x.com/i/flow/login', 'url'],
  ['redirect to /login', 'https://x.com/devperson', 'login.html', 'https://x.com/login', 'url'],
  ['access challenge', 'https://x.com/devperson', 'login.html', 'https://x.com/account/access', 'url'],
  ['locked account', 'https://x.com/devperson', 'locked.html', 'https://x.com/account/locked', 'url'],
  ['captcha iframe', PROFILE, 'captcha.html', undefined, 'captcha'],
  ['rate limit text', PROFILE, 'ratelimit.html', undefined, 'text'],
  ['something went wrong', PROFILE, 'wentwrong.html', undefined, 'text'],
  ['account locked text', PROFILE, 'locked.html', undefined, 'text'],
];
for (const [name, url, fixture, redirect, signal] of STOP_CASES) {
  test(`stops on ${name}`, async () => {
    const stop = detectStop(await snapshotOf(url, fixtureHtml(fixture), redirect));
    assert.equal(stop?.signal, signal);
    assert.ok(stop.reason.length > 5);
  });
}

test('zero posts after load stops, but only when posts were expected', async () => {
  const snapshot = await snapshotOf(PROFILE, fixtureHtml('empty.html'));
  assert.equal(detectStop(snapshot, { expectPosts: true })?.signal, 'empty');
  assert.equal(detectStop(snapshot, { expectPosts: false }), null);
});

test('a page with only ads still counts as loaded, not as zero posts', async () => {
  const snapshot = await snapshotOf(PROFILE, fixtureHtml('profile-only-ads.html'));
  assert.equal(detectStop(snapshot, { expectPosts: true }), null);
});

// ── parser on a hand-built DOM shaped like article[data-testid="tweet"] ────────────

async function parsedProfile(name = 'profile.html') {
  const page = new FakePage({ [PROFILE]: { html: fixtureHtml(name) } });
  await page.goto(PROFILE);
  return extractPosts(page);
}

test('every article is classified; an ad is the only thing that is not read', async () => {
  const kinds = (await parsedProfile()).map((p) => p.kind);
  assert.deepEqual(kinds, ['post', 'ad', 'repost', 'post', 'post', 'post']);
});

test('a post yields its canonical url, author, time, text and metrics', async () => {
  const [pinned, , , first] = await parsedProfile();
  assert.deepEqual(pinned, {
    kind: 'post',
    url: 'https://x.com/devperson/status/1999',
    author: 'devperson',
    time: '2026-10-01T01:00:00.000Z',
    text: 'Pinned: how we grew with photo slides',
    metrics: { replies: 1, reposts: 2, likes: 3, bookmarks: 4, views: 1200 },
    links: [],
    has_video: false,
  });
  assert.equal(first.url, 'https://x.com/devperson/status/1001');
  assert.deepEqual(first.metrics, { replies: 1, reposts: 2, likes: 30, bookmarks: 1, views: 1000 });
  assert.match(first.text, /^Post number 1: slideshow carousel saves/);
});

test('metrics are optional: an article without an engagement row still parses', () => {
  const html = fixtureHtml('profile.html').replace(/<div role="group"[^>]*>.*?<\/div>/g, '');
  const page = new FakePage({ [PROFILE]: { html } });
  return page.goto(PROFILE).then(async () => {
    const posts = (await extractPosts(page)).filter((p) => p.kind === 'post');
    assert.equal(posts.length, 4);
    assert.ok(posts.every((p) => Object.keys(p.metrics).length === 0));
  });
});

test('an article without a status link is reported as unparsed, not invented', () => {
  const article = { querySelector: () => null, querySelectorAll: () => [] };
  assert.deepEqual(parseArticle(article), { kind: 'unparsed' });
});

test('abbreviated counts (1.2K, 3M) become integers', async () => {
  const html = fixtureHtml('profile.html').replace('1.2K views', '3M views, 1.5K likes');
  const page = new FakePage({ [PROFILE]: { html } });
  await page.goto(PROFILE);
  const [pinned] = await extractPosts(page);
  assert.equal(pinned.metrics.views, 3000000);
});
