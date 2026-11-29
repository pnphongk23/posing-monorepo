// Read-only reader for the approved X sources. Budget, stop rules and the no-write guarantees live in x-lib/.
import { existsSync, readFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { parse } from 'yaml';
import { StateError } from './x-lib/budget.mjs';
import { runReader } from './x-lib/reader.mjs';

const repo = fileURLToPath(new URL('../../../', import.meta.url));
const home = process.env.AI_POSE_HOME ?? join(homedir(), '.ai-pose');
const profileDir = join(home, 'x-profile');

const sources = parse(readFileSync(join(repo, 'marketing/research/sources.yaml'), 'utf8'))?.sources;
if (!Array.isArray(sources)) {
  console.error('marketing/research/sources.yaml cần khóa "sources" là một danh sách');
  process.exit(2);
}

async function openBrowser() {
  if (!existsSync(profileDir)) {
    console.error(`Chưa có profile ${profileDir}. Chủ chạy "npm run x:login" và tự đăng nhập tài khoản phụ trước.`);
    process.exit(2);
  }
  const { chromium } = await import('playwright');
  const context = await chromium.launchPersistentContext(profileDir, { channel: 'chrome', headless: false, viewport: null });
  return { page: context.pages()[0] ?? (await context.newPage()), close: () => context.close() };
}

try {
  const { code, message } = await runReader({
    sources,
    home,
    rawDir: join(repo, 'marketing/research/raw'),
    openBrowser,
    sleep: (ms) => new Promise((resolve) => setTimeout(resolve, ms)),
  });
  console.log(message);
  process.exit(code);
} catch (err) {
  console.error(err instanceof StateError ? `LỖI state: ${err.message}` : `LỖI: ${err.message}`);
  process.exit(2);
}
