// The business page's side rail (owner approved the redesign mock-up, 1 Dec 2026): sections grouped as Run it, Set up,
// Money and support, each with what's missing beside its name, worked out from what business_detail already sent.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { SECTION_GROUPS, groupedTabs, sectionHints } from "../src/business/sections.js";
import { DETAIL_TABS, tabKeyTarget } from "../src/business/tabs.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");

test("three groups hold every section exactly once", () => {
  assert.deepEqual(SECTION_GROUPS.map((g) => g.label), ["Run it", "Set up", "Money and support"]);
  const all = SECTION_GROUPS.flatMap((g) => g.tabs);
  assert.deepEqual([...all].sort(), DETAIL_TABS.map((t) => t.slug).sort());
});

test("groupedTabs keeps only the sections this admin may open, and drops empty groups", () => {
  const tabs = DETAIL_TABS.filter((t) => t.slug !== "activity");
  const g = groupedTabs(tabs);
  assert.deepEqual(g[0].tabs.map((t) => t.slug), ["overview", "calls", "automations"]);
  assert.deepEqual(groupedTabs(DETAIL_TABS.filter((t) => ["billing", "support"].includes(t.slug))).map((x) => x.label), ["Money and support"]);
});

test("sectionHints: what's missing, only from what the server sent", () => {
  const empty = { members: [], invitation: null, numbers: { available: true, rows: [] }, plan: { available: true, plan: null }, receptionist: { status: "disabled" } };
  assert.deepEqual(sectionHints(empty), { people: "No owner", phone: "No number", billing: "No plan", receptionist: "Off" });
  const ok = { members: [{ role: "owner", status: "active", email: "o@x.test" }], numbers: { available: true, rows: [{ e164: "+15555550100" }] }, plan: { available: true, plan: { tier: "pro" } }, receptionist: { status: "active" } };
  assert.deepEqual(sectionHints(ok), {});
  // a read that wasn't sent or failed gives no hint, never a guess
  assert.deepEqual(sectionHints({ members: [], invitation: { status: "sent" }, numbers: { available: false }, plan: undefined, receptionist: undefined }), {});
  // an owner invitation that failed or expired is worth a hint
  assert.equal(sectionHints({ members: [], invitation: { status: "expired" } }).people, "Invitation expired");
});

test("vertical sections: up and down move too", () => {
  assert.equal(tabKeyTarget("ArrowDown", 2, 8), 3);
  assert.equal(tabKeyTarget("ArrowUp", 0, 8), 7);
});

test("sections running across (under 900 px) leave up and down to scroll the page (WAI-ARIA tabs)", () => {
  assert.equal(tabKeyTarget("ArrowDown", 2, 8, "horizontal"), null);
  assert.equal(tabKeyTarget("ArrowUp", 2, 8, "horizontal"), null);
  assert.equal(tabKeyTarget("ArrowRight", 2, 8, "horizontal"), 3);
  assert.equal(tabKeyTarget("ArrowLeft", 0, 8, "horizontal"), 7);
  assert.equal(tabKeyTarget("ArrowDown", 2, 8, "vertical"), 3);
  assert.match(src("BusinessDetails.jsx"), /tabKeyTarget\(event\.key, i, flat\.length, wide \? "vertical" : "horizontal"\)/);
});

test("the page: a side rail with the grouped sections, a slim header, the full summary only on Overview", () => {
  const d = src("BusinessDetails.jsx");
  assert.match(d, /className="sp-bpage"/);
  assert.match(d, /<aside className="sp-brail"/);
  assert.match(d, /groupedTabs\(tabs\)/);
  assert.match(d, /aria-orientation=\{wide \? "vertical" : "horizontal"\}/);
  assert.match(d, /sectionHints\(data\)/);
  assert.match(d, /<h2 className="sp-bpage-title"/);
  assert.match(d, /\{shown === "overview" && \(/);
  // one tab stop and every panel labelled by its tab, as before (WAI-ARIA tabs)
  assert.match(d, /role="tabpanel" id=\{`bd-panel-\$\{t\.slug\}`\} aria-labelledby=\{`bd-tab-\$\{t\.slug\}`\}/);
});

// Design review (1 Dec 2026)
test("one honest status on the page and in the preview; coral only when Zella Voice answers", () => {
  const d = src("BusinessDetails.jsx"), pv = src("admin/spaces/BusinessPreview.jsx");
  for (const s of [d, pv]) assert.match(s, /statusOf\(checks, (r|data\.receptionist)\?\.status\)/);
  assert.match(d, /status\?\.tone === "live" \? <LiveLight live label=\{status\.label\} \/>/);
});

test("one primary button per screen: setup in the rail is secondary; the next step card is the primary", () => {
  const d = src("BusinessDetails.jsx");
  assert.match(d, /<button type="button" className="owner-secondary-button" disabled=\{isSuspended && !setupDone\}/);
});

test("go live checks not done yet are grey 'to do', red stays for failures", () => {
  assert.match(src("business/shared.jsx"), /export function Check\(\{ ok, later, notNeeded, pending, title, detail \}\)/);
  assert.match(src("business/OverviewCards.jsx"), /<Check key=\{r\.key\} ok=\{r\.ok\} notNeeded=\{r\.notNeeded\} pending title=/);
});

test("selected chips and tabs: the soft tint with a hairline, never a midnight fill (DESIGN_SYSTEM.md, Tabs)", () => {
  const css = src("admin/spaces/spaces.css");
  for (const sel of [".sp-stage.is-on", ".sp-ind-chip.is-on", ".sp-brail-tab.is-on"]) {
    const rule = css.match(new RegExp(sel.replace(/\./g, "\\.") + " \\{([^}]*)\\}"))?.[1] ?? "";
    assert.match(rule, /background: var\(--zella-primary-soft\)/, sel);
    assert.doesNotMatch(rule, /background: var\(--zella-primary\)/, sel);
  }
});

test("no admin text under 12 px in the spaces styles, no middle dots in labels", () => {
  const css = src("admin/spaces/spaces.css");
  const small = [...css.matchAll(/font-size: (\d+(\.\d+)?)px/g)].map((m) => Number(m[1])).filter((n) => n < 12);
  assert.deepEqual(small, []);
  assert.doesNotMatch(src("OwnerPages.css"), /content: " · needs action"/);
});

// Review of screen 1 (1 Dec 2026)
test("an AI receptionist that doesn't exist is 'Not set up', not 'Off'", () => {
  assert.equal(sectionHints({ receptionist: { status: "missing" } }).receptionist, "Not set up");
  assert.equal(sectionHints({ receptionist: { status: "paused" } }).receptionist, "Off");
});

test("the status pills sit on the surface, not the industry tint (Glass contrast), and the rail scrolls within the window", () => {
  const d = src("BusinessDetails.jsx");
  const card = d.slice(d.indexOf('<div className="sp-brail-id">'), d.indexOf('<div className="sp-brail-actions">'));
  assert.ok(d.indexOf('className="op-header-pills sp-brail-status"') > d.indexOf('<div className="sp-brail-id">'));
  assert.doesNotMatch(card.split('className="op-header-pills')[0], /<Pill /, "no pill inside the tinted card");
  const css = src("admin/spaces/spaces.css");
  assert.match(css, /\.sp-brail \{ position: sticky; top: 12px; max-height: calc\(100vh - 24px\); overflow-y: auto; \}/);
  assert.match(css, /\.sp-brail-tab\.is-on em \{ color: var\(--text-primary\); \}/);
});

test("docs/PRODUCT.md describes the page as built: the grouped rail, its hints, and what only Overview shows", () => {
  const doc = readFileSync(new URL("../../docs/PRODUCT.md", import.meta.url), "utf8");
  const page = doc.slice(doc.indexOf("### 9.1 One business's page"), doc.indexOf("- **Header:**", doc.indexOf("### 9.1 One business's page")));
  for (const g of ["Run it", "Set up", "Money and support"]) assert.ok(page.includes(`**${g}**`), g);
  for (const words of ["No owner", "No number", "No plan", "next step card", "vital tiles", "Up and Down"]) assert.ok(page.includes(words), words);
});
