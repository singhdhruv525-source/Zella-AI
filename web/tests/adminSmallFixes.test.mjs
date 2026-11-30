// Smaller admin fixes from the 29 Nov 2026 review: Overview numbers lead to their lists, and a business's Phone tab
// reads the one definition of connected and live instead of the integrations table alone.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");

test("Overview: five numbers lead somewhere, each only when the admin may open that page", () => {
  const overview = src("OwnerOverview.jsx");
  for (const key of ["businesses", "drafts", "receptionists", "calls", "support"]) assert.match(overview, new RegExp(`\\{\\.\\.\\.links\\.${key}\\}`), key);
  // the combined Suspended / canceling number and Needs attention (its list is right below) stay plain
  assert.doesNotMatch(overview, /links\.suspended/);
  const dash = src("OwnerDashboard.jsx");
  assert.match(dash, /drafts: allowed\(navItem\("Businesses"\)\) \? \{ href: "\/businesses\?stage=draft", onClick: \(\) => openList\(\{ stage: "draft" \}/);
  assert.match(dash, /calls: openIf\("Voice & numbers", "\/voice\/calls"\)/);
  assert.match(dash, /const openIf = \(label, path = pathFor\(label\)\) => \(allowed\(navItem\(label\)\) \?/);
  // opening a list starts from clean filters and an empty search, so it shows exactly what the number counted
  assert.match(dash, /businessList\.clearFilters\(\); if \(filters\) businessList\.setFilters\(filters\); setSearch\(""\);/);
});

test("Phone tab: the Connections card reads business_detail's connections, says when it isn't available", () => {
  const tab = src("business/PhoneTab.jsx");
  assert.match(tab, /<ConnectionsCard connections=\{data\.connections\} \/>/);
  assert.match(tab, /if \(!connections\.available \|\| !connections\.state\)/);
  for (const f of ["c.phone", "c.vapi_linked", "c.receptionist", "c.answering", "c.calendar", "c.leads", "c.problems", "c.live"]) assert.ok(tab.includes(f), f);
  assert.match(tab, /Email isn't tracked/);
  // the integrations table no longer speaks for every connection: only other provider records, and only when there are some
  assert.match(tab, /\{data\.integrations\.length > 0 && \(/);
  assert.doesNotMatch(tab, /most connections aren't recorded here yet/);
});
