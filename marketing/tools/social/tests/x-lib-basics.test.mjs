import assert from 'node:assert/strict';
import { mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';
import { BudgetExhausted, HARD_CAP, StateError, dailyLimit, loadState, markStopped, recordRead, remaining } from '../x-lib/budget.mjs';
import { isoWeekLabel, vnDate } from '../x-lib/week.mjs';

const stateFile = () => join(mkdtempSync(join(tmpdir(), 'xstate-')), 'x-state.json');
const at = (iso) => new Date(iso);

test('the vietnam day rolls over at 17:00 UTC', () => {
  assert.equal(vnDate(at('2026-11-29T16:59:59Z')), '2026-11-29');
  assert.equal(vnDate(at('2026-11-29T17:00:00Z')), '2026-11-30');
});

test('iso week label matches the python side around the Monday boundary and new year', () => {
  assert.equal(isoWeekLabel(at('2026-11-29T16:59:59Z')), '2026-48');
  assert.equal(isoWeekLabel(at('2026-11-29T17:00:00Z')), '2026-49');
  assert.equal(isoWeekLabel(at('2027-01-03T05:00:00Z')), '2026-53');
  assert.equal(isoWeekLabel(at('2027-01-03T17:00:00Z')), '2027-01');
});

test('X_DAILY_LIMIT can lower the limit but never pass the hard cap of 20', () => {
  assert.equal(HARD_CAP, 20);
  assert.equal(dailyLimit({}), 15);
  assert.equal(dailyLimit({ X_DAILY_LIMIT: '3' }), 3);
  assert.equal(dailyLimit({ X_DAILY_LIMIT: '100' }), 20);
  assert.equal(dailyLimit({ X_DAILY_LIMIT: '0' }), 0);
  for (const junk of ['abc', '-5', '2.5', '']) assert.equal(dailyLimit({ X_DAILY_LIMIT: junk }), 15, junk);
});

test('with X_DAILY_LIMIT=100 the 21st read of the day is refused', () => {
  const file = stateFile();
  const env = { X_DAILY_LIMIT: '100' };
  const now = at('2026-11-29T03:00:00Z');
  for (let i = 0; i < 20; i += 1) recordRead(file, now, env);
  assert.equal(remaining(loadState(file, now), env), 0);
  assert.throws(() => recordRead(file, now, env), BudgetExhausted);
  assert.equal(loadState(file, now).read, 20);
});

test('two consecutive runs share one count', () => {
  const file = stateFile();
  const now = at('2026-11-29T03:00:00Z');
  for (let i = 0; i < 8; i += 1) recordRead(file, now);
  assert.equal(remaining(loadState(file, now)), 7);
  for (let i = 0; i < 7; i += 1) recordRead(file, now);
  assert.throws(() => recordRead(file, now), BudgetExhausted);
});

test('the count is on disk after every read, not at the end of a run', () => {
  const file = stateFile();
  const now = at('2026-11-29T03:00:00Z');
  recordRead(file, now);
  recordRead(file, now);
  assert.deepEqual(JSON.parse(readFileSync(file, 'utf8')), { date: '2026-11-29', read: 2, stopped: false, reason: null });
});

test('the count resets after 00:00 vietnam time and not before', () => {
  const file = stateFile();
  for (let i = 0; i < 15; i += 1) recordRead(file, at('2026-11-29T16:59:59Z'));
  assert.equal(loadState(file, at('2026-11-29T16:59:59Z')).read, 15);
  const next = loadState(file, at('2026-11-29T17:00:00Z'));
  assert.deepEqual(next, { date: '2026-11-30', read: 0, stopped: false, reason: null });
  assert.equal(recordRead(file, at('2026-11-29T17:00:00Z')).read, 1);
});

test('a stop lasts for the vietnam day and clears at midnight', () => {
  const file = stateFile();
  markStopped(file, at('2026-11-29T03:00:00Z'), 'captcha');
  assert.equal(loadState(file, at('2026-11-29T16:59:59Z')).stopped, true);
  assert.equal(loadState(file, at('2026-11-29T16:59:59Z')).reason, 'captcha');
  assert.equal(loadState(file, at('2026-11-29T17:00:00Z')).stopped, false);
});

test('a damaged state file is an error, never a silent reset to zero reads', () => {
  const file = stateFile();
  writeFileSync(file, '{not json');
  assert.throws(() => loadState(file, at('2026-11-29T03:00:00Z')), StateError);
  writeFileSync(file, JSON.stringify({ date: '2026-11-29', read: 'many' }));
  assert.throws(() => recordRead(file, at('2026-11-29T03:00:00Z')), StateError);
});
