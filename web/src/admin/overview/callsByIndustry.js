// The Overview's "Calls today by industry" card. Pure: tested in web/tests/callsByIndustry.test.mjs.
// industries: zella_admin_industry_summary's list ([{ industry_id, name, calls_today }]) or null when it couldn't be read.
// Returns { total, slices: [{ key, label, calls, share }] } with the busiest `top` industries and the rest summed into
// "Other industries", shares in whole percents that add up to 100; or null when any count is unknown, so the page never
// shows a made-up 0 (UX-1, NN-11). The database counts the calls; this only orders and groups them for the chart.
export function callsByIndustry(industries, top = 4) {
  if (!Array.isArray(industries)) return null;
  if (industries.some((i) => !Number.isInteger(i?.calls_today) || i.calls_today < 0)) return null;
  const busy = industries.filter((i) => i.calls_today > 0).sort((a, b) => b.calls_today - a.calls_today);
  const total = busy.reduce((sum, i) => sum + i.calls_today, 0);
  if (total === 0) return { total: 0, slices: [] };
  const head = busy.slice(0, top).map((i) => ({ key: String(i.industry_id), label: i.name, calls: i.calls_today }));
  const rest = busy.slice(top).reduce((sum, i) => sum + i.calls_today, 0);
  const slices = rest > 0 ? [...head, { key: "other", label: "Other industries", calls: rest }] : head;
  // largest remainder: whole percents that always add up to 100
  const raw = slices.map((s) => (100 * s.calls) / total);
  const share = raw.map(Math.floor);
  let left = 100 - share.reduce((a, b) => a + b, 0);
  raw.map((r, i) => [r - Math.floor(r), i]).sort((a, b) => b[0] - a[0]).forEach(([, i]) => { if (left > 0) { share[i] += 1; left -= 1; } });
  return { total, slices: slices.map((s, i) => ({ ...s, share: share[i] })) };
}
