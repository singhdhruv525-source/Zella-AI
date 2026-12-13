// The Overview's "Calls today by industry" card (admin/overview/callsByIndustry.js): the busiest industries from
// zella_admin_industry_summary, the rest summed into one slice, and never a made-up 0 for an unknown count (UX-1).
import test from "node:test";
import assert from "node:assert/strict";
import { callsByIndustry } from "../src/admin/overview/callsByIndustry.js";

const ind = (name, calls) => ({ industry_id: name.toLowerCase(), name, calls_today: calls });

test("busiest first, the rest in one slice, shares add up", () => {
  const r = callsByIndustry([ind("Dental", 20), ind("Plumbing", 50), ind("Salon", 10), ind("HVAC", 5), ind("Legal", 15)], 3);
  assert.deepEqual(r.slices.map((s) => [s.label, s.calls]), [["Plumbing", 50], ["Dental", 20], ["Legal", 15], ["Other industries", 15]]);
  assert.equal(r.total, 100);
  assert.equal(r.slices.reduce((a, s) => a + s.share, 0), 100);
  for (const s of r.slices) assert.ok(Number.isInteger(s.share), `${s.label} share ${s.share} is a whole percent`);
});

test("industries with no calls today are left out of the chart, not shown as empty slices", () => {
  const r = callsByIndustry([ind("Dental", 0), ind("Plumbing", 4)], 4);
  assert.deepEqual(r.slices.map((s) => s.label), ["Plumbing"]);
  assert.equal(r.total, 4);
});

test("no calls anywhere is a real zero; an unreadable answer is null, never zero", () => {
  assert.deepEqual(callsByIndustry([ind("Dental", 0)], 4), { total: 0, slices: [] });
  assert.equal(callsByIndustry(null, 4), null);
  assert.equal(callsByIndustry([ind("Dental", null)], 4), null, "a count the server didn't give is unknown");
});

test("shares are whole percents that add up to 100", () => {
  const r = callsByIndustry([ind("A", 1), ind("B", 1), ind("C", 1)], 4);
  assert.equal(r.slices.reduce((a, s) => a + s.share, 0), 100);
  // CodeAnt on #802: the sum alone would pass 100, 0, 0; each share is its own count's share, rounded
  assert.deepEqual(r.slices.map((s) => s.share).sort((a, b) => b - a), [34, 33, 33]);
  assert.deepEqual(callsByIndustry([ind("A", 3), ind("B", 1)], 4).slices.map((s) => s.share), [75, 25]);
  assert.deepEqual(callsByIndustry([ind("A", 2), ind("B", 1)], 4).slices.map((s) => s.share), [67, 33]);
});

// owner, 13 Dec 2026 (CodeAnt on #802): the other industries' bars are a medium grey token of at least 3:1 against
// the card (WCAG 1.4.11), so a low-vision reader can compare them; the busiest stays the dark primary
test("the other bars are a token of at least 3:1 against the card", async () => {
  const { readFileSync } = await import("node:fs");
  const card = readFileSync(new URL("../src/admin/overview/CallsTodayCard.jsx", import.meta.url), "utf8");
  const quiet = (card.match(/const QUIET = "var\((--[\w-]+)\)";/) ?? [])[1];
  assert.ok(quiet, "the other bars use one token");
  assert.match(card, /fill=\{i === 0 \? "var\(--primary\)" : QUIET\}/);
  const theme = readFileSync(new URL("../src/styles/zella-theme.css", import.meta.url), "utf8");
  const v = (n) => (theme.match(new RegExp(`${n}:\\s*(#[0-9A-Fa-f]{6})`)) ?? [])[1];
  const lin = (h) => [1, 3, 5].map((i) => parseInt(h.slice(i, i + 2), 16) / 255).map((c) => (c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4));
  const lum = (h) => { const [r, g, b] = lin(h); return 0.2126 * r + 0.7152 * g + 0.0722 * b; };
  const [a, b] = [lum(v(quiet)), lum(v("--zella-card"))].sort((x, y) => y - x);
  assert.ok((a + 0.05) / (b + 0.05) >= 3, `${quiet} on the card`);
});

test("CodeAnt on #802: the tooltip names the industry in full, as the axis shortens long names", async () => {
  const { readFileSync } = await import("node:fs");
  const card = readFileSync(new URL("../src/admin/overview/CallsTodayCard.jsx", import.meta.url), "utf8");
  assert.match(card, /<ChartTooltip cursor=\{false\} content=\{<ChartTooltipContent \/>\} \/>/);
  assert.doesNotMatch(card, /hideLabel/);
});
