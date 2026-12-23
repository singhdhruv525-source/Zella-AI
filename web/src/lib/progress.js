// A progress bar's fill, in percent of its own maximum, kept inside 0 to 100. Pure: web/tests/progressPercent.test.mjs.
export function progressPercent(value, max = 100) {
  const v = Number(value), m = Number(max);
  if (!Number.isFinite(v) || !Number.isFinite(m) || m <= 0) return 0;
  return Math.min(100, Math.max(0, (v / m) * 100));
}
