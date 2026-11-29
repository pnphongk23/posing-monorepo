// DOM -> post. parseArticle is serialised into the page, so it must stay self-contained.

export const ARTICLE_SELECTOR = 'article[data-testid="tweet"]';

export function parseArticle(article) {
  const text = (el) => (el ? (el.innerText ?? el.textContent ?? '').trim() : '');
  const count = (raw, suffix) => {
    const n = Number(raw.replace(/,/g, ''));
    const scale = { k: 1e3, m: 1e6 }[suffix.toLowerCase()] ?? 1;
    return Number.isFinite(n) ? Math.round(n * scale) : null;
  };

  const spans = Array.from(article.querySelectorAll('span'));
  if (article.querySelector('[data-testid="placementTracking"]') || spans.some((s) => ['Ad', 'Promoted'].includes(text(s)))) {
    return { kind: 'ad' };
  }
  if (/reposted/i.test(text(article.querySelector('[data-testid="socialContext"]')))) {
    return { kind: 'repost' };
  }

  const time = article.querySelector('time');
  const link = time && time.closest('a');
  const href = link && link.getAttribute('href');
  const status = href && href.match(/^\/([A-Za-z0-9_]+)\/status\/(\d+)/);
  if (!status) return { kind: 'unparsed' };

  const metrics = {};
  const group = article.querySelector('[role="group"][aria-label]');
  const names = { repl: 'replies', repost: 'reposts', like: 'likes', bookmark: 'bookmarks', view: 'views' };
  for (const part of (group ? group.getAttribute('aria-label') : '').split(',')) {
    const m = part.trim().match(/^([\d.,]+)\s*([KkMm]?)\s+(repl|repost|like|bookmark|view)/i);
    if (m) metrics[names[m[3].toLowerCase()]] = count(m[1], m[2]);
  }

  return {
    kind: 'post',
    url: `https://x.com/${status[1]}/status/${status[2]}`,
    author: status[1],
    time: time.getAttribute('datetime'),
    text: text(article.querySelector('[data-testid="tweetText"]')),
    metrics,
  };
}

export async function extractPosts(page) {
  return page.evaluate(
    `Array.from(document.querySelectorAll(${JSON.stringify(ARTICLE_SELECTOR)})).map((${parseArticle.toString()}))`,
  );
}
