// Opens Chrome on the dedicated profile at the X login page and waits. The owner signs in by hand
// (password, 2FA) and closes the window; nothing is typed, read or exported here.
import { mkdirSync } from 'node:fs';
import { homedir } from 'node:os';
import { join } from 'node:path';
import { chromium } from 'playwright';

const home = process.env.AI_POSE_HOME ?? join(homedir(), '.ai-pose');
const profileDir = join(home, 'x-profile');
mkdirSync(profileDir, { recursive: true, mode: 0o700 });

const context = await chromium.launchPersistentContext(profileDir, { channel: 'chrome', headless: false, viewport: null });
const page = context.pages()[0] ?? (await context.newPage());
await page.goto('https://x.com/login');
console.log(`Đăng nhập tài khoản X PHỤ trong cửa sổ Chrome vừa mở, xong thì đóng cửa sổ. Profile: ${profileDir}`);
await new Promise((resolve) => context.on('close', resolve));
console.log('Đã đóng. x:read sẽ dùng lại profile này, không cần mật khẩu.');
