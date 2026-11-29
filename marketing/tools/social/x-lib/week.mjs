// Vietnam has no DST, so UTC+7 is the whole conversion.
const VN_OFFSET_MS = 7 * 3600 * 1000;

export function vnDate(now) {
  return new Date(now.getTime() + VN_OFFSET_MS).toISOString().slice(0, 10);
}

export function isoWeekLabel(now) {
  const day = new Date(`${vnDate(now)}T00:00:00Z`);
  const mondayBased = (day.getUTCDay() + 6) % 7;
  day.setUTCDate(day.getUTCDate() - mondayBased + 3); // the Thursday decides the ISO year
  const isoYear = day.getUTCFullYear();
  const jan4 = new Date(Date.UTC(isoYear, 0, 4));
  const jan4Offset = (jan4.getUTCDay() + 6) % 7;
  const week = 1 + Math.round(((day - jan4) / 86400000 - 3 + jan4Offset) / 7);
  return `${isoYear}-${String(week).padStart(2, '0')}`;
}
