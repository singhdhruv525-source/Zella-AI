// Smaller admin fixes from the 29 Nov 2026 review: Overview numbers lead to their lists, and a business's Phone tab
// reads the one definition of connected and live instead of the integrations table alone.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");

test("Overview: five numbers lead somewhere, each only when the admin may open that page", () => {
  const overview = src("OwnerOverview.jsx");
  // each is a real link (an address, so it opens in a new tab), with a same tab action that resets filters where needed
  for (const key of ["businesses", "drafts", "receptionists", "calls", "support"]) assert.match(overview, new RegExp(`\\{\\.\\.\\.links\\.${key}\\}`), key);
  // the combined Suspended / canceling number and Needs attention (its list is right below) stay plain
  assert.doesNotMatch(overview, /links\.suspended/);
  const dash = src("OwnerDashboard.jsx");
  assert.match(dash, /drafts: overviewLink\("Businesses", "\/businesses\?stage=draft", \(\) => openList\(\{ stage: "draft" \}\)\)/);
  // opened in a new tab, the address carries the stage: only a known stage is applied, then the address is tidied
  assert.match(dash, /get\("stage"\);\n\s+if \(!stage \|\| !STAGE_OPTIONS\.some\(\(\[value\]\) => value === stage\)\) return;/);
  assert.match(dash, /clearListFilters\(\); setListFilters\(\{ stage \}\); setSearch\(""\);\n\s+navigate\("\/businesses", \{ replace: true, force: true \}\);/);
  assert.match(dash, /calls: overviewLink\("AI and phone", "\/ai-phone\/calls"\)/);
  assert.match(dash, /allowed\(navItem\(label\)\) \? \{ href, onClick \} : null/);
  // opening Support from Overview resets its status filter, even when the phone layout keeps the page mounted
  assert.match(dash, /setSupportReset\(\(value\) => value \+ 1\)/);
  assert.match(src("SupportTickets.jsx"), /const statusFilter = filter\.reset === statusReset \? filter\.status : "active";/);
  const metric = src("admin/adminOps.jsx");
  assert.match(metric, /if \(href\) \{/);
  assert.match(metric, /event\.button !== 0 \|\| event\.metaKey \|\| event\.ctrlKey/);
  // opening a list starts from clean filters and an empty search, so it shows exactly what the number counted
  assert.match(dash, /businessList\.clearFilters\(\); if \(filters\) businessList\.setFilters\(filters\); setSearch\(""\);/);
});

test("Phone tab: the Connections card reads business_detail's connections, says when it isn't available", () => {
  const tab = src("business/PhoneTab.jsx");
  // edit: each kit connection card's action opens the Phone and integrations setup step (owner-approved mock-up, 13 Dec 2026)
  // the density pass (13 Dec 2026): the cards also take the business's numbers and the card actions come from the tab
  assert.match(tab, /<ConnectionsCard connections=\{data\.connections\} numbers=\{data\.numbers\}/);
  // a missing connections answer (an older server) shows the unavailable card, never nothing
  assert.match(tab, /export const connectionCardsShown = \(connections\) => Boolean\(connections\?\.available && connections\.state\);[\s\S]*if \(!connectionCardsShown\(connections\)\)/);
  // live also needs the business itself switched on (zella_connection_state.sql), so the cards show that one too; the
  // kit's connection cards (owner-approved mock-up, 13 Dec 2026) come from sectionKit.js connectionCards
  const kit = src("business/sectionKit.js");
  // the density pass (compare/differences.md, 13 Dec 2026): the business and AI receptionist states are the header's,
  // so their cards are dropped; answering is the voice card's line, the problems lead the tab
  for (const f of ["c.phone", "c.vapi_linked", "c.answering", "c.calendar", "c.leads", "c.problems"]) assert.ok(kit.includes(f), f);
  assert.match(tab, /Email isn't tracked/);
  // the integrations table no longer speaks for every connection: only other provider records, and only when there are some
  assert.match(tab, /\{data\.integrations\.length > 0 && \(/);
  assert.doesNotMatch(tab, /most connections aren't recorded here yet/);
});

test("admin pages: BUSINESS_NOT_AVAILABLE says paused or canceled, never suspended (writing guide)", () => {
  const ops = src("admin/adminOps.jsx");
  const line = ops.split("\n").find((l) => /^\s*BUSINESS_NOT_AVAILABLE:/.test(l)) ?? "";
  assert.match(line, /"This business is paused or canceled\."/);
  assert.doesNotMatch(line, /suspended/i);
});
