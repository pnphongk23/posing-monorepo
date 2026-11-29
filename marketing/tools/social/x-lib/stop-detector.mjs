// Decides whether the page in front of us means "stop for today". It never tries to get past anything.

const STOP_PATHS = ['/login', '/i/flow/login', '/account/access', '/account/locked'];
const CAPTCHA_FRAME = /arkoselabs|funcaptcha|captcha/i;
const STOP_TEXT = [
  [/rate limit exceeded/i, 'rate limit'],
  [/something went wrong\.?\s*try reloading/i, 'lỗi tải trang lặp lại ("Something went wrong")'],
  [/your account (?:is|has been) (?:temporarily )?(?:locked|suspended)/i, 'tài khoản bị khoá/đình chỉ'],
];

// Runs inside the page (and inside jsdom in tests), so it cannot use anything from this module.
export function collectSnapshot() {
  const body = document.body;
  return {
    url: location.href,
    text: body ? (body.innerText ?? body.textContent ?? '') : '',
    frameUrls: Array.from(document.querySelectorAll('iframe')).map((f) => f.src || f.getAttribute('src') || ''),
    articleCount: document.querySelectorAll('article[data-testid="tweet"]').length,
  };
}

export async function snapshotPage(page) {
  return page.evaluate(`(${collectSnapshot.toString()})()`);
}

export function detectStop(snapshot, { expectPosts = false } = {}) {
  const path = (() => {
    try {
      return new URL(snapshot.url).pathname;
    } catch {
      return snapshot.url;
    }
  })();
  const urlHit = STOP_PATHS.find((part) => path === part || path.startsWith(`${part}/`));
  if (urlHit) return { signal: 'url', reason: `bị chuyển tới ${urlHit} (cần đăng nhập/xác minh)` };

  if (snapshot.frameUrls.some((src) => CAPTCHA_FRAME.test(src))) {
    return { signal: 'captcha', reason: 'trang hiện captcha' };
  }
  for (const [pattern, reason] of STOP_TEXT) {
    if (pattern.test(snapshot.text)) return { signal: 'text', reason };
  }
  if (expectPosts && snapshot.articleCount === 0) {
    return { signal: 'empty', reason: 'tải xong mà không đọc được bài nào (selector đổi hoặc bị chặn)' };
  }
  return null;
}
