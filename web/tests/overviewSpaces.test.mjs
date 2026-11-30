// Overview on the industry spaces language (docs/superpowers/plans/2026-12-01-admin-spaces-overview.md, Task 6): the
// database reads it uses, the panels it keeps and drops, and where an industry space leads.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");

test("Overview reads the three database answers, each with its own loading state", () => {
  const o = src("OwnerOverview.jsx");
  for (const fn of ["zella_admin_industry_summary", "zella_admin_happening_now", "zella_admin_attention"]) {
    assert.match(o, new RegExp(`rpc\\("${fn}"`), fn);
  }
  assert.equal((o.match(/useRefreshable\(/g) ?? []).length, 4, "overview_data plus the three reads");
  assert.match(o, /callOwnerFunction\("overview_data"\)/);
});

test("Overview is built from the shared parts, top to bottom", () => {
  const o = src("OwnerOverview.jsx");
  const order = ["<GreetingBand", "\"owner-stat-grid", "<NeedsChips", ">Your industries<", 'title="Blocked from going live"', 'title="Setups in progress"', 'title="Upcoming cancellations"', "<HappeningNow"];
  const at = order.map((s) => o.indexOf(s));
  at.forEach((i, k) => assert.ok(i > 0, `${order[k]} is on the page`));
  assert.deepEqual([...at].sort((a, b) => a - b), at, "in the planned order");
  assert.match(o, /<IndustrySpaceCard/);
  // the industries with no business yet are one tile, never left out silently
  assert.match(o, /more industries/);
  assert.match(o, /\.others/);
});

test("Overview drops the setup funnel, the recent businesses table and the old activity list", () => {
  const o = src("OwnerOverview.jsx");
  for (const gone of ["Setup pipeline", "Recently added businesses", "Recent activity", "op-funnel"]) assert.ok(!o.includes(gone), gone);
});

test("an industry space opens the Businesses list filtered to that industry, also from the address", () => {
  const dash = src("OwnerDashboard.jsx");
  assert.match(dash, /onOpenIndustry=\{allowed\(navItem\("Businesses"\)\) \? \(id\) => openList\(\{ industryId: id \}\) : null\}/);
  assert.match(dash, /get\("industry"\)/);
  assert.match(src("OwnerOverview.jsx"), /onOpenIndustry=\{onOpenIndustry\}/);
});

test("review fixes: the greeting counts only a complete Needs you list, and each panel says when it is out of date", () => {
  const o = src("OwnerOverview.jsx");
  // a failed or loading attention read is never "Nothing is waiting for you" (UX-1, NN-11)
  assert.match(o, /waiting=\{att\.status === "ok" \? needsYouCount : null\}/);
  // the last good data after a failed refresh is labeled, in the industries, Happening now and Needs you (UX-1)
  assert.match(o, /function staleNote\(r\)/);
  assert.match(o, /The latest refresh failed/);
  for (const r of ["ind", "now", "att"]) assert.match(o, new RegExp(`staleNote\\(${r}\\)`), r);
  // the card counts answered calls, the same thing the greeting says
  assert.match(src("admin/spaces/IndustrySpaceCard.jsx"), /<dt>Answered today<\/dt>/);
});

test("review fixes: saving colors keeps the rest of the industry form as the admin left it (UX-5)", () => {
  const page = src("IndustryConfiguration.jsx");
  assert.doesNotMatch(page, /onSaved=\{\(\) => load\(/);
  assert.match(page, /onSaved=\{\(identity\) => setIndustries\(\(list\) => list\.map\(\(i\) => \(i\.id === selected\.id \? \{ \.\.\.i, identity \} : i\)\)\)\}/);
  assert.match(src("admin/spaces/IdentityEditor.jsx"), /onSaved\?\.\(r\?\.identity \?\? draft\)/);
});
