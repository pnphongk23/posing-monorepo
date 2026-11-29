// DOM -> post. parseArticle is serialised into the page, so it must stay self-contained.

export const ARTICLE_SELECTOR = 'article[data-testid="tweet"]';

export function parseArticle(article) {
  const text = (el) => (el ? (el.innerText ?? el.textContent ?? '').trim() : '');
  const count = (raw, suffix) => {
    const n = Number(raw.replace(/,/g, ''));
    const scale = { k: 1e3, m: 1e6 }[suffix.toLowerCase()] ?? 1;
    return Number.isFinite(n) ? Math.round(n * scale) : null;
  };
  // A real http(s) URL (or a bare domain/path) that is neither a t.co wrapper nor cut off with an ellipsis.
  const realUrl = (raw) => {
    const s = (raw ?? '').trim();
    if (!s || /\s|…|\.\.\.$/.test(s)) return null;
    const full = /^https?:\/\//i.test(s) ? s : /^[\w-]+(\.[\w-]+)+(\/\S*)?$/.test(s) ? `https://${s}` : null;
    return full && !/^https?:\/\/t\.co\//i.test(full) ? full : null;
  };
  // X shows a shortened label and keeps the expanded URL in `title`; t.co is only the wrapper in `href`.
  const linksIn = (roots, { useLabel }) => {
    const found = [];
    for (const root of roots) {
      for (const a of root.querySelectorAll('a')) {
        const url = realUrl(a.getAttribute('title')) || realUrl(a.getAttribute('href')) || (useLabel ? realUrl(text(a)) : null);
        if (url && !found.includes(url)) found.push(url);
      }
    }
    return found;
  };
  const statusOf = (href) => (href || '').match(/^(?:https:\/\/(?:x|twitter)\.com)?\/([A-Za-z0-9_]+)\/status\/(\d+)/);

  const spans = Array.from(article.querySelectorAll('span'));
  if (article.querySelector('[data-testid="placementTracking"]') || spans.some((s) => ['Ad', 'Promoted'].includes(text(s)))) {
    return { kind: 'ad' };
  }
  const context = text(article.querySelector('[data-testid="socialContext"]'));
  const isRepost = /reposted/i.test(context);

  // The quoted post is rendered inside the article as its own link block with its own author line.
  const quote = Array.from(article.querySelectorAll('[data-testid="quoteTweet"], [role="link"]')).find((el) => el.querySelector('[data-testid="User-Name"]'));
  const outside = (el) => !quote || !quote.contains(el);

  const time = Array.from(article.querySelectorAll('time')).find(outside);
  const link = time && time.closest('a');
  const status = statusOf(link && link.getAttribute('href'));
  if (!status) return { kind: 'unparsed' };

  const metrics = {};
  const group = article.querySelector('[role="group"][aria-label]');
  const names = { repl: 'replies', repost: 'reposts', like: 'likes', bookmark: 'bookmarks', view: 'views' };
  for (const part of (group ? group.getAttribute('aria-label') : '').split(',')) {
    const m = part.trim().match(/^([\d.,]+)\s*([KkMm]?)\s+(repl|repost|like|bookmark|view)/i);
    if (m) metrics[names[m[3].toLowerCase()]] = count(m[1], m[2]);
  }

  const mainText = Array.from(article.querySelectorAll('[data-testid="tweetText"]')).find(outside);
  const cards = Array.from(article.querySelectorAll('[data-testid="card.wrapper"]')).filter(outside);
  const post = {
    kind: isRepost ? 'repost' : 'post',
    url: `https://x.com/${status[1]}/status/${status[2]}`,
    author: status[1],
    time: time.getAttribute('datetime'),
    text: text(mainText),
    metrics,
    links: [...linksIn(mainText ? [mainText] : [], { useLabel: true }), ...linksIn(cards, { useLabel: false })]
      .filter((url, i, all) => all.indexOf(url) === i),
    // The post's own video; a video inside the quoted post is reported on `quoted`.
    has_video: Array.from(article.querySelectorAll('[data-testid="videoPlayer"], video')).some(outside),
  };
  if (isRepost) post.reposted_by = context.replace(/\s*reposted\s*$/i, '').trim();

  if (quote) {
    const quoteTime = quote.querySelector('time');
    const quoteStatus = statusOf((quote.querySelector('a[href*="/status/"]') || (quoteTime && quoteTime.closest('a')) || { getAttribute: () => '' }).getAttribute('href'));
    const handle = text(quote.querySelector('[data-testid="User-Name"]')).match(/@([A-Za-z0-9_]{1,15})/);
    const quotedText = quote.querySelector('[data-testid="tweetText"]');
    post.quoted = {
      url: quoteStatus ? `https://x.com/${quoteStatus[1]}/status/${quoteStatus[2]}` : null,
      author: quoteStatus ? quoteStatus[1] : handle ? handle[1] : null,
      text: text(quotedText),
      links: linksIn(quotedText ? [quotedText] : [], { useLabel: true }),
      has_video: Boolean(quote.querySelector('[data-testid="videoPlayer"], video')),
    };
  }
  return post;
}

export async function extractPosts(page) {
  return page.evaluate(
    `Array.from(document.querySelectorAll(${JSON.stringify(ARTICLE_SELECTOR)})).map((${parseArticle.toString()}))`,
  );
}
