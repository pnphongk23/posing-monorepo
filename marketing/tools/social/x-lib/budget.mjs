import { mkdirSync, readFileSync, renameSync, writeFileSync } from 'node:fs';
import { dirname } from 'node:path';
import { vnDate } from './week.mjs';

export const HARD_CAP = 20;
export const DEFAULT_LIMIT = 15;

export class StateError extends Error {}
export class BudgetExhausted extends Error {}

// X_DAILY_LIMIT can lower the limit but never raise it above the hard cap.
export function dailyLimit(env = process.env) {
  const raw = String(env.X_DAILY_LIMIT ?? '').trim();
  const asked = Number(raw);
  const wanted = raw !== '' && Number.isInteger(asked) && asked >= 0 ? asked : DEFAULT_LIMIT;
  return Math.min(HARD_CAP, wanted);
}

const fresh = (now) => ({ date: vnDate(now), read: 0, stopped: false, reason: null });

// A new Vietnam-time day starts from zero. A file we cannot trust is an error, never a reset.
export function loadState(file, now) {
  let raw;
  try {
    raw = readFileSync(file, 'utf8');
  } catch (err) {
    if (err.code === 'ENOENT') return fresh(now);
    throw new StateError(`không đọc được ${file}: ${err.message}`);
  }
  let state;
  try {
    state = JSON.parse(raw);
  } catch {
    throw new StateError(`${file} không phải JSON, sửa tay hoặc xoá file rồi chạy lại`);
  }
  if (typeof state?.date !== 'string' || !Number.isInteger(state.read) || state.read < 0) {
    throw new StateError(`${file} sai cấu trúc {date, read, stopped, reason}`);
  }
  return state.date === vnDate(now) ? { stopped: false, reason: null, ...state } : fresh(now);
}

function save(file, state) {
  mkdirSync(dirname(file), { recursive: true, mode: 0o700 });
  const tmp = `${file}.tmp`;
  writeFileSync(tmp, `${JSON.stringify(state)}\n`, { mode: 0o600 });
  renameSync(tmp, file);
}

export function remaining(state, env = process.env) {
  return Math.max(0, dailyLimit(env) - state.read);
}

// Counted and saved before the post is written, so a crash can only over-count.
export function recordRead(file, now, env = process.env) {
  const state = loadState(file, now);
  if (state.read >= dailyLimit(env)) throw new BudgetExhausted(`đã đọc ${state.read}/${dailyLimit(env)} bài hôm nay`);
  state.read += 1;
  save(file, state);
  return state;
}

export function markStopped(file, now, reason) {
  const state = { ...loadState(file, now), stopped: true, reason };
  save(file, state);
  return state;
}
