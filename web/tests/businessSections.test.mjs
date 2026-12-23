// The business page's sections (owner approved the redesign mock-up, 1 Dec 2026; moved from a side rail to top tabs by
// owner decision MA6): grouped as Run it, Set up, Money and support, each with what's missing beside its name, worked out
// from what business_detail already sent.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { SECTION_GROUPS, groupedTabs, sectionHints } from "../src/business/sections.js";
import { DETAIL_TABS, tabKeyTarget } from "../src/business/tabs.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");

test("three groups hold every section exactly once", () => {
  assert.deepEqual(SECTION_GROUPS.map((g) => g.label), ["Run it", "Set up", "Money"]);   // support tickets are in Activity and support (owner, 20 Dec 2026)
  const all = SECTION_GROUPS.flatMap((g) => g.tabs);
  assert.deepEqual([...all].sort(), DETAIL_TABS.map((t) => t.slug).sort());
});

test("groupedTabs keeps only the sections this admin may open, and drops empty groups", () => {
  const tabs = DETAIL_TABS.filter((t) => t.slug !== "activity");
  const g = groupedTabs(tabs);
  assert.deepEqual(g[0].tabs.map((t) => t.slug), ["overview", "calls", "automations"]);
  assert.deepEqual(groupedTabs(DETAIL_TABS.filter((t) => ["billing"].includes(t.slug))).map((x) => x.label), ["Money"]);
});

test("sectionHints: what's missing, only from what the server sent", () => {
  const empty = { members: [], invitation: null, numbers: { available: true, rows: [] }, plan: { available: true, plan: null }, receptionist: { status: "disabled" } };
  // Billing's badge no longer comes from here: it is the Billing tab's own standing (billingHint, below; UX-1)
  assert.deepEqual(sectionHints(empty), { people: "No owner", phone: "No number", receptionist: "Off" });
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

test("sections running across (the top tabs, at every width) leave up and down to scroll the page (WAI-ARIA tabs)", () => {
  assert.equal(tabKeyTarget("ArrowDown", 2, 8, "horizontal"), null);
  assert.equal(tabKeyTarget("ArrowUp", 2, 8, "horizontal"), null);
  assert.equal(tabKeyTarget("ArrowRight", 2, 8, "horizontal"), 3);
  assert.equal(tabKeyTarget("ArrowLeft", 0, 8, "horizontal"), 7);
  assert.equal(tabKeyTarget("ArrowDown", 2, 8, "vertical"), 3);
  // the page's tabs are the header card's (owner-approved kit mock-up, 13 Dec 2026): one row, always across
  assert.match(src("BusinessDetails.jsx"), /<BusinessHeader /);
  const header = src("business/BusinessHeader.jsx");
  assert.match(header, /tabKeyTarget\(event\.key, i, tabs\.length, "horizontal"\)/);
  // the row's name is a prop: "Business sections" on a business, "Signup sections" on a signup (D-348 layout)
  assert.match(header, /role="tablist" aria-label=\{ariaLabel\} aria-orientation="horizontal"/);
  assert.match(header, /ariaLabel = "Business sections"/);
});

test("the page: a header card and one row of the sections in their order, the Overview's summary only on Overview", () => {
  const d = src("BusinessDetails.jsx");
  // the kit's User Profile header card (owner-approved mock-up, 13 Dec 2026) replaces the top tabs band; no rail, no
  // group names, no per section title
  assert.doesNotMatch(d, /sp-brail/);
  assert.doesNotMatch(d, /<TopTabs/);
  assert.doesNotMatch(d, /sp-bpage-title/);
  assert.match(d, /<BusinessHeader name=\{b\.name\} view=\{view\}/);
  // the tab counts come from business_detail only (sectionKit.js tabCounts; owner-approved mock-up, 13 Dec 2026)
  assert.match(d, /tabRow\(tabs, hints, \{ locations: locHint\?\.tone, billing: billHint\?\.tone \}, tabCounts\(data\)\)/);
  assert.match(src("business/header.js"), /groupedTabs\(tabs\)\.flatMap\(\(g, gi\) => g\.tabs\.map\(\(t, ti\) => \(\{ t, divider: gi > 0 && ti === 0 \}\)\)\)/);
  assert.match(d, /sectionHints\(data\)/);
  // the stat cards, the go live list and the rest of the summary are the Overview tab's own
  assert.match(src("business/OverviewTab.jsx"), /<StatCards tiles=\{live \? liveTiles\(data, calls30\) : setupTiles\(data\)\} \/>/);
  // one tab stop and every panel labelled by its tab, as before (WAI-ARIA tabs)
  assert.match(d, /role="tabpanel" id=\{`bd-panel-\$\{t\.slug\}`\} aria-labelledby=\{`bd-tab-\$\{t\.slug\}`\}/);
});

// Design review (1 Dec 2026)
test("one honest status on the page; coral only when Zella Voice answers", () => {
  const d = src("BusinessDetails.jsx");
  // the page's header reads the same status (business/header.js); its Live is the success badge, with words (UX-14)
  const h = src("business/header.js");
  assert.match(h, /const receptionist = data\?\.receptionist\?\.status;/);
  assert.match(h, /statusOf\(checks, receptionist\)/);
  assert.match(h, /const TONE = \{ live: "success"/);
  assert.match(d, /const view = headerView\(data, \{ canManage, canLifecycle \}\);/);
});

test("one primary button per screen: setup is the primary only while setting up, outline once live (kit mock-up)", () => {
  // the next step card is gone (the Ready to go live card replaces it); the gates stay in header.js
  assert.match(src("business/header.js"), /primary: phase === "setup" && b\.onboarding_status !== "paused",/);
  assert.match(src("business/header.js"), /const off = suspended && !setupDone;/);
  assert.match(src("business/BusinessHeader.jsx"), /<Button type="button" variant=\{edit\.primary \? "default" : "outline"\} disabled=\{edit\.disabled\} title=\{edit\.title\} onClick=\{onEdit\}>/);
});

test("go live checks not done yet are grey 'to do', red stays for failures", () => {
  // the kit's check row (business/kit.jsx CheckRow, owner-approved mock-up 13 Dec 2026): pending is the grey "To do",
  // a needed check that failed stays red, and every state has its word for screen readers
  const kit = src("business/kit.jsx");
  assert.match(kit, /export function CheckRow\(\{ ok, later, notNeeded, pending, title, detail \}\)/);
  assert.match(kit, /todo: \["radio_button_unchecked", "tw:text-muted-foreground", "To do"\]/);
  assert.match(kit, /missing: \["error", "tw:text-\[var\(--zella-danger\)\]", "Needed"\]/);
  assert.match(src("business/OverviewCards.jsx"), /<CheckRow key=\{r\.key\} ok=\{r\.ok\} notNeeded=\{r\.notNeeded\} pending title=/);
});

test("selected chips and tabs: the soft tint with a hairline, never a midnight fill (DESIGN_SYSTEM.md, Tabs)", () => {
  const css = src("admin/spaces/spaces.css");
  for (const sel of [".sp-stage.is-on"]) {
    const rule = css.match(new RegExp(sel.replace(/\./g, "\\.") + " \\{([^}]*)\\}"))?.[1] ?? "";
    assert.match(rule, /background: var\(--zella-primary-soft\)/, sel);
    assert.doesNotMatch(rule, /background: var\(--zella-primary\)/, sel);
  }
  // the section tabs are the shell's pills now (ui/topTabs.css)
  const tab = src("ui/topTabs.css").match(/\.zt-tab\[aria-selected="true"\] \.zt-pill,[^{]*\{([^}]*)\}/)?.[1] ?? "";
  assert.match(tab, /background: var\(--zella-primary-soft\)/);
  assert.match(tab, /var\(--zella-primary-border\)/, "the hairline");
  assert.doesNotMatch(tab, /background: var\(--zella-primary\)/);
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

test("the status badges sit on the card's surface under the cover band, each a word; a hint is a warning dot", () => {
  const h = src("business/BusinessHeader.jsx");
  // the statuses are StatusBadges (a word, its tint) on the white card, below the quiet cover band, never on a tint
  assert.match(h, /\{view\.badges\.map\(\(x\) => <StatusBadge key=\{x\.label\} tone=\{x\.tone\}>\{x\.label\}<\/StatusBadge>\)\}/);
  assert.match(h, /<div className="tw:h-24 tw:bg-\[var\(--zella-subtle\)\] tw:md:h-32" aria-hidden="true" \/>/);
  // the header no longer pins (the owner's mock-up scrolls with the page); the hint's dot is the warning token, and
  // its words are in the tab's name
  assert.match(h, /warning: "tw:bg-\[var\(--zella-warning\)\]"/);
  assert.match(h, /aria-label=\{t\.name\}/);
});

test("docs/PRODUCT.md describes the page as built: the header card, the tab row and its hints, and what Overview shows", () => {
  const doc = readFileSync(new URL("../../docs/PRODUCT.md", import.meta.url), "utf8");
  const page = doc.slice(doc.indexOf("### 9.1 One business's page"), doc.indexOf("- **Header:**", doc.indexOf("### 9.1 One business's page")));
  // the kit page (owner-approved mock-up, 13 Dec 2026): no group names, a dot and the hint in the tab's name
  for (const words of ["User Profile", "No owner", "No number", "Payment failed", "People, No owner", "Ready to go live", "How it's running", "Recent calls", "Up and Down"]) assert.ok(page.includes(words), words);
  for (const g of ["Run it", "Money and support", "next step card", "vital tiles"]) assert.ok(!page.includes(g), g);
});

// Coordinator note (UX-1): the Billing tab's badge comes from the same read the Billing tab shows
// (zella_admin_business_billing), in its own words, never from a second guess such as business_detail's plan.
test("the Billing badge is the Billing tab's own standing, only when something is wrong", async () => {
  const { billingHint } = await import("../src/business/sections.js");
  const at = (word) => ({ standing: { word } });
  assert.deepEqual(billingHint(at("payment_failed")), { text: "Payment failed", tone: "danger" });
  assert.deepEqual(billingHint(at("read_only")), { text: "Read only", tone: "danger" });
  assert.deepEqual(billingHint(at("paused")), { text: "Paused", tone: "danger" });
  assert.deepEqual(billingHint(at("suspended")), { text: "Suspended", tone: "danger" });
  for (const w of ["paid_up", "canceled", "no_subscription", "waiting_for_first_payment", "something_new"]) assert.equal(billingHint(at(w)), null, w);
  // loading, failed or not on this server: no badge, never a guess
  assert.equal(billingHint(null), null);
  assert.equal(billingHint(undefined), null);
  assert.equal(billingHint({}), null);
  // a read that failed says so on the tab, never the quiet of "nothing wrong" (UX-1)
  assert.deepEqual(billingHint(null, { error: "Couldn't reach the server." }), { text: "Not available", tone: "quiet" });
  assert.deepEqual(billingHint(at("payment_failed"), { error: "" }), { text: "Payment failed", tone: "danger" });
  // the old separate guess is gone from business_detail's hints
  assert.equal(sectionHints({ plan: { available: true, plan: null } }).billing, undefined);
  const d = src("BusinessDetails.jsx");
  assert.match(d, /rpc\("zella_admin_business_billing", \{ p_business_id: businessId, p_limit: 20, p_offset: 0 \}\)/);
  assert.match(d, /billingHint\(billRead\.data \?\? \(billRead\.loading \? lastBill : null\), billRead\)/);
  assert.match(src("business/sections.js"), /import \{ standingView \} from "\.\/billingTab\.js";/);
});
