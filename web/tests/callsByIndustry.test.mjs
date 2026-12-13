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
});
