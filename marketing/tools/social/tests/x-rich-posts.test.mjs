import assert from 'node:assert/strict';
import { mkdtempSync, readFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';
import { extractPosts } from '../x-lib/parse-post.mjs';
import { runReader } from '../x-lib/reader.mjs';
import { loadState } from '../x-lib/budget.mjs';
import { FakePage, fakeBrowser, fixtureHtml } from './support/fake-page.mjs';

const PROFILE = 'https://x.com/alexdev';

async function parsedRich() {
  const page = new FakePage({ [PROFILE]: { html: fixtureHtml('profile-rich.html') } });
  await page.goto(PROFILE);
  return extractPosts(page);
}

test('a repost keeps the original post (author, url, text, time) and says who reposted it', async () => {
  const [repost] = await parsedRich();
  assert.equal(repost.kind, 'repost');
  assert.equal(repost.reposted_by, 'Alex Dev');
  assert.equal(repost.author, 'otherdev');
  assert.equal(repost.url, 'https://x.com/otherdev/status/5001');
  assert.equal(repost.time, '2026-11-26T01:00:00.000Z');
  assert.match(repost.text, /^How I got 1M views with one slideshow/);
  assert.deepEqual(repost.metrics, { replies: 5, reposts: 6, likes: 70, bookmarks: 8, views: 9000 });
  assert.deepEqual(repost.links, [], 'mentions and hashtags are not external links');
});

test('a quote keeps the quoted post url, author and text apart from the quoting text', async () => {
  const quoting = (await parsedRich())[1];
  assert.equal(quoting.kind, 'post');
  assert.equal(quoting.url, 'https://x.com/alexdev/status/6001');
  assert.equal(quoting.text, 'This breakdown is gold', 'the quoted text is not mixed into the post text');
  assert.equal(quoting.quoted.url, 'https://x.com/bobmaker/status/4242');
  assert.equal(quoting.quoted.author, 'bobmaker');
  assert.match(quoting.quoted.text, /^Quoted: my 5 step onboarding/);
  assert.deepEqual(quoting.quoted.links, ['https://youtu.be/quoteVid01']);
  assert.equal(quoting.quoted.has_video, true);
  assert.deepEqual(quoting.links, [], 'links of the quoted post are not the quoting post\'s links');
  assert.equal(quoting.has_video, false, 'the video belongs to the quoted post, not to the quoting one');
});

test('links are the real urls: title beats t.co, the card adds nothing twice, truncated labels without a title are dropped', async () => {
  const withCard = (await parsedRich())[2];
  assert.deepEqual(withCard.links, [
    'https://www.youtube.com/watch?v=abc123XYZ',
    'https://x.com/someone/status/777',
  ]);
  assert.ok(withCard.links.every((u) => !u.includes('t.co/')));
  assert.equal(withCard.has_video, false);
  assert.equal(withCard.quoted, undefined);
});

test('a post with a video player has has_video, a plain one does not', async () => {
  const posts = await parsedRich();
  assert.equal(posts[3].has_video, true);
  assert.equal(posts[3].text, 'Screen recording of my paywall test');
  assert.equal(posts[2].has_video, false);
});

test('an ad stays an ad even with a video and a link', async () => {
  assert.deepEqual((await parsedRich())[4], { kind: 'ad' });
});

test('a card link with a real href (no t.co) is read from the card', () => {
  const html = fixtureHtml('profile-rich.html').replace('<a href="https://t.co/BBB222" role="link"><div data-testid="card.layoutLarge.detail">', '<a href="https://example.org/launch" role="link"><div data-testid="card.layoutLarge.detail">');
  const page = new FakePage({ [PROFILE]: { html } });
  return page.goto(PROFILE).then(async () => {
    const posts = await extractPosts(page);
    assert.ok(posts[2].links.includes('https://example.org/launch'));
  });
});

// ── reposts and quotes cost budget like any other read ────────────────────────────

const repostOnlyProfile = (count) => `<html><body>${Array.from({ length: count }, (_, i) => `<article data-testid="tweet" role="article">
  <div data-testid="socialContext"><span>Alex Dev reposted</span></div>
  <div data-testid="User-Name"><a href="/orig${i}"><span>@orig${i}</span></a><a href="/orig${i}/status/${9000 + i}"><time datetime="2026-11-2${i % 9}T01:00:00.000Z">d</time></a></div>
  <div data-testid="tweetText"><span>Original ${i}</span></div></article>`).join('')}</body></html>`;

test('reposts spend budget and a day never goes past 20 reads, even with X_DAILY_LIMIT=100', async () => {
  const home = mkdtempSync(join(tmpdir(), 'xrepost-'));
  const rawDir = join(home, 'raw');
  const clock = () => new Date('2026-11-29T03:00:00Z');
  const env = { X_DAILY_LIMIT: '100' };
  const counts = [];
  for (let i = 0; i < 4; i += 1) {
    await runReader({
      sources: [{ platform: 'x', handle: '@alexdev', status: 'approved' }], home, rawDir, env, clock, rand: () => 0.5, sleep: async () => {},
      openBrowser: async () => fakeBrowser(new FakePage({ [PROFILE]: { html: repostOnlyProfile(15) } })),
    });
    counts.push(loadState(join(home, 'x-state.json'), clock()).read);
  }
  assert.deepEqual(counts, [10, 20, 20, 20]);
  const rows = readFileSync(join(rawDir, '2026-48', 'x.jsonl'), 'utf8').split('\n').filter(Boolean).map((l) => JSON.parse(l));
  assert.equal(rows.length, 10, 'both runs see the same first 10 reposts: each spends budget, each is stored once');
  assert.ok(rows.every((r) => r.kind === 'repost' && r.reposted_by === 'Alex Dev'));
});

test('the rich fixture is stored whole: repost, quote, links and video flag all reach x.jsonl', async () => {
  const home = mkdtempSync(join(tmpdir(), 'xrich-'));
  const rawDir = join(home, 'raw');
  await runReader({
    sources: [{ platform: 'x', handle: '@alexdev', status: 'approved' }], home, rawDir, env: { X_DAILY_LIMIT: '5' },
    clock: () => new Date('2026-11-29T03:00:00Z'), rand: () => 0.5, sleep: async () => {},
    openBrowser: async () => fakeBrowser(new FakePage({ [PROFILE]: { html: fixtureHtml('profile-rich.html') } })),
  });
  const rows = readFileSync(join(rawDir, '2026-48', 'x.jsonl'), 'utf8').split('\n').filter(Boolean).map((l) => JSON.parse(l));
  assert.deepEqual(rows.map((r) => r.kind), ['repost', 'post', 'post', 'post']);
  assert.equal(rows[1].quoted.url, 'https://x.com/bobmaker/status/4242');
  assert.equal(rows[2].links[0], 'https://www.youtube.com/watch?v=abc123XYZ');
  assert.equal(rows[3].has_video, true);
  assert.ok(!rows.some((r) => r.url.endsWith('/888')), 'the ad is not stored');
});
