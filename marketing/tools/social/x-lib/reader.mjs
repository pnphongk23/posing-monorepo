import { appendFileSync, existsSync, mkdirSync, readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { BudgetExhausted, dailyLimit, loadState, markStopped, recordRead, remaining } from './budget.mjs';
import { extractPosts } from './parse-post.mjs';
import { detectStop, snapshotPage } from './stop-detector.mjs';
import { isoWeekLabel, vnDate } from './week.mjs';

export const PER_RUN_CAP = 10;
const MAX_SCROLLS_PER_SOURCE = 12;
// A repost carries someone else's post but costs the same read as a post of the profile's own.
const READABLE_KINDS = new Set(['post', 'repost']);
const HANDLE = /^[A-Za-z0-9_]{1,15}$/;

// Same schema as the TikTok side; only approved X sources are ever opened.
export function approvedXHandles(sources) {
  return sources
    .filter((s) => s.platform === 'x' && s.status === 'approved')
    .map((s) => {
      const handle = String(s.handle ?? '').replace(/^@/, '');
      if (!HANDLE.test(handle)) throw new Error(`handle X không hợp lệ: ${JSON.stringify(s.handle)}`);
      return handle;
    });
}

function seenUrls(file) {
  if (!existsSync(file)) return new Set();
  return new Set(
    readFileSync(file, 'utf8').split('\n').filter(Boolean).map((line) => JSON.parse(line).url),
  );
}

const between = (rand, lo, hi) => lo + rand() * (hi - lo);

// Reads at most `quota` new posts from one profile. Returns { got, stop }.
async function readProfile({ page, handle, quota, ctx }) {
  const { sleep, rand, clock, statePath, env, outFile, known } = ctx;
  await page.goto(`https://x.com/${handle}`, { waitUntil: 'domcontentloaded' });
  await sleep(between(rand, 2000, 5000));

  let stop = detectStop(await snapshotPage(page), { expectPosts: true });
  if (stop) return { got: 0, stop };

  const seenHere = new Set();
  let got = 0;
  for (let scroll = 0; scroll < MAX_SCROLLS_PER_SOURCE && got < quota; scroll += 1) {
    for (const post of await extractPosts(page)) {
      if (got >= quota) break;
      if (!READABLE_KINDS.has(post.kind) || seenHere.has(post.url)) continue;
      seenHere.add(post.url);
      try {
        recordRead(statePath, clock(), env);
      } catch (err) {
        if (err instanceof BudgetExhausted) return { got, stop: null, exhausted: true };
        throw err;
      }
      got += 1;
      if (!known.has(post.url)) {
        known.add(post.url);
        appendFileSync(outFile, `${JSON.stringify({ ...post, source: `@${handle}`, read_at: clock().toISOString() })}\n`);
      }
    }
    if (got >= quota) break;
    await page.mouse.wheel(0, Math.round(between(rand, 300, 700)));
    await sleep(between(rand, 3000, 12000));
    stop = detectStop(await snapshotPage(page));
    if (stop) return { got, stop };
  }
  return { got, stop: null };
}

/**
 * One run of the reader. `openBrowser` is only called once we know there is something to read,
 * so a STOPped day or an empty budget never opens a window.
 * Returns { code, message } where code is 0 (done), 2 (stopped/refused).
 */
export async function runReader({ sources, home, rawDir, openBrowser, clock = () => new Date(), env = process.env, sleep, rand = Math.random }) {
  const statePath = join(home, 'x-state.json');
  const state = loadState(statePath, clock());
  if (state.stopped) return { code: 2, message: `STOP hôm nay (${state.date}): ${state.reason}. Không chạy lại trong ngày, báo PM.` };

  const left = remaining(state, env);
  if (left === 0) return { code: 0, message: `Hết budget hôm nay (${state.read}/${dailyLimit(env)}).` };

  const handles = approvedXHandles(sources);
  if (handles.length === 0) return { code: 0, message: 'Không có nguồn X nào status: approved, không mở trình duyệt.' };

  const runBudget = Math.min(PER_RUN_CAP, left);
  const quota = Math.ceil(runBudget / handles.length);
  const dayIndex = Math.floor(Date.parse(`${vnDate(clock())}T00:00:00Z`) / 86400000);
  const rotated = handles.map((_, i) => handles[(dayIndex + i) % handles.length]);

  const outFile = join(rawDir, isoWeekLabel(clock()), 'x.jsonl');
  mkdirSync(dirname(outFile), { recursive: true });
  const ctx = { sleep, rand, clock, statePath, env, outFile, known: seenUrls(outFile) };

  const browser = await openBrowser();
  let total = 0;

  // Whatever the cause, the day ends here: later runs read the stop from the state file and never open a browser.
  const stopForToday = async (reason) => {
    try {
      markStopped(statePath, clock(), reason);
    } catch (err) {
      reason = `${reason} (không ghi được state: ${err.message})`;
    }
    const shot = join(home, `x-stop-${clock().toISOString().replace(/[:.]/g, '-')}.png`);
    await browser.page.screenshot({ path: shot }).catch(() => {});
    return { code: 2, message: `STOP — ${reason}. Đã đọc ${total} bài trong lượt. Ảnh: ${shot}. Không chạy lại trong ngày, báo PM.` };
  };

  try {
    for (const [i, handle] of rotated.entries()) {
      if (total >= runBudget) break;
      let result;
      try {
        if (i > 0) await sleep(between(rand, 20000, 60000));
        result = await readProfile({ page: browser.page, handle, quota: Math.min(quota, runBudget - total), ctx });
      } catch (err) {
        return await stopForToday(`@${handle}: lỗi bất ngờ: ${err.message}`);
      }
      total += result.got;
      if (result.stop) return await stopForToday(`@${handle}: ${result.stop.reason}`);
      if (result.exhausted) break;
    }
  } finally {
    await browser.close();
  }
  return { code: 0, message: `Xong: ${total} bài, hôm nay ${loadState(statePath, clock()).read}/${dailyLimit(env)}.` };
}
