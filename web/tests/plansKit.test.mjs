// The Plans and offers page in the UI Kit (owner, 20 Dec 2026: one combined page, every discount needs approval).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { FIXED_RULES, RULE_WORDS, TABS, discountRules, headLine, reasonError, ruleRow, ruleValueError, tabFrom, tabHash, waitingBadge, approvalsPageBack } from "../src/admin/plansKit/plansKit.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");

test("seven tabs in the approved order; /plans opens the overview, /offers opens Offers, a hash opens its tab", () => {
  assert.deepEqual(TABS.map(([, l]) => l), ["Overview", "Businesses", "Price list", "Approvals", "Offers", "Automation", "Reports"]);
  assert.equal(tabFrom("/plans", ""), "overview");
  assert.equal(tabFrom("/offers", ""), "offers");
  assert.equal(tabFrom("/offers", "#reports"), "reports");
  assert.equal(tabFrom("/plans", "#approvals"), "approvals");
  assert.equal(tabFrom("/plans", "#overage"), "price");
  assert.equal(tabFrom("/plans", "#nope"), "overview");
  assert.equal(tabHash("overview"), "");
  assert.equal(tabHash("offers"), "#offers");
});

test("the approvals count is a number only when the server gave one; the head says payments only as the server said", () => {
  assert.equal(waitingBadge(3), "3");
  assert.equal(waitingBadge(0), "");
  assert.equal(waitingBadge(undefined), "");
  assert.equal(waitingBadge("2"), "");
  assert.equal(headLine({ version: "v11", payments: "off" }), "Price list v11. Payments are off.");
  assert.equal(headLine({ payments: "maybe" }), "Payments status isn't shown.");
});

test("every discount and every offer waits for an approver, in words; the old 10% line is gone", () => {
  const rules = discountRules();
  assert.match(rules[0], /^Every discount and every offer waits for an approver\. Nobody approves their own request\.$/);
  assert.ok(rules.some((r) => r === "A request not decided in 14 days runs out."));
  assert.ok(rules.some((r) => r === "Each admin can ask for up to 10 discounts a day."));
  for (const f of ["admin/plansKit/PlansTabs.jsx", "admin/plansKit/OffersTabs.jsx", "admin/plansKit/plansKit.js", "admin/plansHome.js"]) {
    assert.doesNotMatch(src(f), /above 10%/, f);
  }
});

test("the approval thresholds rule is fixed: shown always on, never with a switch or settings", () => {
  assert.deepEqual(FIXED_RULES, ["approval_thresholds"]);
  const r = ruleRow({ key: "approval_thresholds", enabled: true, config: { percent_bp: 3000 } }, { isOwner: true });
  assert.deepEqual([r.title, r.fixed, r.canChange, r.fields, r.state], ["Every offer needs approval", true, false, [], ["Always on", "success"]]);
  const w = ruleRow({ key: "win_back", enabled: false, config: { inactive_days: 60, max_contacts: 1 } }, { isOwner: true });
  assert.deepEqual([w.canChange, w.state, w.fields.map((f) => [f.key, f.value])], [true, ["Off", "neutral"], [["inactive_days", 60], ["max_contacts", 1]]]);
  assert.equal(ruleRow({ key: "win_back", enabled: true, config: {} }, { isOwner: false }).canChange, false);
  assert.equal(ruleRow({ key: "referral", enabled: false, missing: ["payments"] }, { isOwner: true }).state[0], "Not available yet");
  // each of the 13 rules in production has words
  for (const k of ["auto_activate", "auto_expire", "approval_thresholds", "claim_hold", "expiry_warning", "limit_warning", "unusual_activity",
    "completion_report", "abandoned_checkout", "intro_renewal", "referral", "win_back", "promo_email"]) assert.ok(RULE_WORDS[k], k);
});

test("rule settings are whole numbers; a reason is 5 to 500 characters as the database counts them", () => {
  assert.equal(ruleValueError("14"), "");
  for (const v of ["", "1.5", "-2", "ten", "1234567890"]) assert.equal(ruleValueError(v), "Use a whole number.", v);
  assert.equal(reasonError("abcd"), "Write a reason of at least 5 characters.");
  assert.equal(reasonError("  Agreed  "), "");
  assert.equal(reasonError("\u{1F600}".repeat(501)), "Keep the reason to 500 characters.");
});

test("one page in the UI Kit: kit components only, no old owner or wizard styles, Zella Voice in full", () => {
  for (const f of ["admin/plansKit/PlansOffersPage.jsx", "admin/plansKit/PlansTabs.jsx", "admin/plansKit/OffersTabs.jsx", "admin/plansKit/parts.jsx"]) {
    const s = src(f);
    assert.doesNotMatch(s, /className="(owner-|wiz-|op-|pd-|po-|sp-)/, f);
    assert.doesNotMatch(s, /#[0-9a-fA-F]{6}\b/, `${f}: no raw colours`);
    assert.doesNotMatch(s, /\bZella\b(?! Voice)/, `${f}: the brand in full`);
  }
  assert.match(src("admin/plansKit/PlansTabs.jsx"), /from "@\/components\/ui\/card"/);
  // the shared plans editor is gone; plans come only from the published price list
  assert.doesNotMatch(src("admin/plansKit/PlansTabs.jsx") + src("admin/plansKit/PlansOffersPage.jsx"), /plan_save|plans_list/);
});

test("a new offer: saved as a draft with zella_offer_save, then sent for approval when asked; nothing chosen for the owner", () => {
  const s = src("admin/plansKit/OffersTabs.jsx");
  assert.match(s, /rpc\("zella_offer_save", \{ p_id: null, p_data: newOfferPayload\(f\) \}\)/);
  assert.match(s, /rpc\("zella_offer_transition", \{ p_id: id, p_action: "submit", p_note: null \}\)/);
  assert.match(s, /useState\(\(\) => \(\{ \.\.\.blankNewOffer\(\), \.\.\.\(start \?\? \{\}\) \}\)\)/);
  // a draft saved but not sent says so, never that it was sent
  assert.match(s, /Saved as a draft, but it wasn't sent for approval\./);
});

test("the approval thresholds can't be saved from the page: Automation never sends them", () => {
  const s = src("admin/plansKit/OffersTabs.jsx");
  assert.match(s, /r\.fixed \|\| !r\.canChange \? <StatusBadge/);
  assert.match(src("admin/plansKit/refusalWords.js"), /RULE_FIXED: "Every offer needs approval\. This rule can't be changed\."/);
});

// CodeAnt on #865 (4992277883): a failed refresh keeps the offers shown, said as not refreshed with a way to try again
test("offers that didn't refresh are shown as stale, with Try again, never as current", () => {
  const page = src("admin/plansKit/PlansOffersPage.jsx");
  assert.match(page, /stale=\{offers\.state === "stale"\}/);
  const tabs = src("admin/plansKit/OffersTabs.jsx");
  assert.match(tabs, /export function OffersTab\(\{[^}]*\bstale\b/);
  assert.match(tabs, /\{stale && <StateView state="stale"[^>]*onRetry=\{onReload\}/);
});

// CodeAnt on #865 (4992279051, 4992279054, 4992279059): the mock-up's rules say what the built rules do
test("the automation mock-up's rules match the built rules' words", () => {
  const kit = readFileSync(new URL("../src/dev/KitPlansOffers.jsx", import.meta.url), "utf8");
  assert.doesNotMatch(kit, /Above 30% off, above \$100 off/);
  assert.doesNotMatch(kit, /Money off waits 14 days before it counts/);
  assert.doesNotMatch(kit, /pauses the code/);
  for (const k of ["approval_thresholds", "claim_hold", "unusual_activity"]) assert.ok(kit.includes(RULE_WORDS[k][0]), k);
});

// CodeAnt on #865 (4992499242): the offer editor gets the server's capabilities, never an empty set
test("the offer editor is given the offers read's capabilities", () => {
  const s = src("admin/plansKit/OffersTabs.jsx");
  assert.doesNotMatch(s, /caps=\{\{\}\}/);
  assert.match(s, /<OfferEditor offerId=\{id\} caps=\{caps\}/);
  // CodeAnt on #865 (4993735145): no empty fallback either; while the list's capabilities aren't known the editor
  // waits for them (an empty set would mark every offer type as needing something)
  assert.doesNotMatch(s, /capabilities \?\? \{\}/);
  assert.doesNotMatch(s, /caps = \{\}/);
  assert.match(s, /caps=\{list\?\.capabilities \?\? null\}/);
  assert.match(s, /editing && isOwner && \(caps \? \(\s*<OfferEditor/);
});

// CodeAnt on #865 (4992499246): a slower, earlier plans read never replaces a later one
test("the plans list keeps only the latest read", () => {
  const s = src("admin/plansKit/PlansTabs.jsx");
  assert.match(s, /const t = seq\.ticket\(\);[\s\S]{0,200}maybe\("plans_page"/);
  assert.match(s, /if \(seq\.isLatest\(t\)\) setAnswer\(/);
});

// CodeAnt on #865 (4992498987): the coupon tick box and its words are tied by id, so the words name and toggle it
test("the coupon tick box has its own label", () => {
  const s = src("admin/plansKit/OffersTabs.jsx");
  assert.match(s, /<Checkbox id="no-coupon"/);
  assert.match(s, /<Label htmlFor="no-coupon"/);
});

// CodeAnt on #865 (4992498991): the page's tabs are page links (each has its own address); each shows a focus ring
test("the plans and offers tabs show a focus ring", () => {
  assert.match(src("admin/plansKit/PlansOffersPage.jsx"), /aria-current=\{tab === k \? "page" : undefined\}[\s\S]{0,120}tw:focus-visible:shadow-\[var\(--zella-focus\)\]/);
});

// CodeAnt on #865 (4994507276): deciding the only item on a later page never leaves an empty page with no pager
test("an empty later page of approvals goes back to the last page that has items", () => {
  assert.equal(approvalsPageBack({ rows: [], total: 25, size: 25 }, 1), 0);
  assert.equal(approvalsPageBack({ rows: [], total: 51, size: 25 }, 3), 2);
  assert.equal(approvalsPageBack({ rows: [{}], total: 26, size: 25 }, 1), null);
  assert.equal(approvalsPageBack({ rows: [], total: 0, size: 25 }, 1), 0);
  assert.equal(approvalsPageBack({ rows: [], total: 0, size: 25 }, 0), null);
  assert.equal(approvalsPageBack({ rows: [] }, 2), 0);
  const tabs = src("admin/plansKit/PlansTabs.jsx");
  assert.match(tabs, /const pageBack = approvalsState === "ready" \? approvalsPageBack\(approvals, page\) : null;/);
  assert.match(tabs, /useEffect\(\(\) => \{ if \(pageBack !== null\) onPage\(pageBack\); \}, \[pageBack, onPage\]\);/);
});

// CodeAnt on #865 (20 Dec): the Money off choice is a named group, and each choice's words are its own label
test("Money off is a named radio group, each choice labelled by its words", () => {
  const offers = src("admin/plansKit/OffersTabs.jsx");
  assert.match(offers, /<RadioGroup aria-labelledby="no-kind-label"/);
  assert.match(offers, /<Label id="no-kind-label">Money off<\/Label>/);
  for (const v of ["percent", "fixed"]) {
    assert.match(offers, new RegExp(`<RadioGroupItem id="no-kind-${v}" value="${v}" />`));
    assert.match(offers, new RegExp(`htmlFor="no-kind-${v}"`));
  }
});

// CodeAnt on #865 (20 Dec): the owner's own request says to add an approver when nobody else can approve, so the
// Approvals tab counts the approvers and passes the count to waitingCards
test("Approvals passes the approver count, so an owner with no other approver is told to add one", () => {
  const tabs = src("admin/plansKit/PlansTabs.jsx");
  const fn = tabs.slice(tabs.indexOf("export function ApprovalsTab("));
  assert.match(fn, /callOwnerFunction\("admins_list"\)\.then\(\(a\) => live && setApprovers\(approverCount\(approverRows\(a\)\)\)\)/);
  assert.match(fn, /waitingCards\(approvals, \{ isOwner, approvers: approvers \?\? undefined \}\)/);
  // the hook runs before the tab's early return
  assert.ok(fn.indexOf("admins_list") < fn.indexOf('if (approvalsState !== "ready") return'));
});

// CodeAnt on #865 (20 Dec): switching a rule on or off sends only the switch (the database keeps the saved settings,
// config || p_config), never numbers typed but not saved, and keeps those typed numbers on screen
test("an offer rule's switch saves only on or off, never the unsaved numbers", () => {
  const offers = src("admin/plansKit/OffersTabs.jsx");
  assert.match(offers, /async function save\(row, enabled, withEdits = true\) \{/);
  assert.match(offers, /if \(!withEdits\) break;|for \(const fld of withEdits \? row\.fields : \[\]\)/);
  assert.match(offers, /onCheckedChange=\{\(on\) => save\(r, on, false\)\}/);
  assert.match(offers, /if \(withEdits\) setEdit\(\(e\) => \(\{ \.\.\.e, \[row\.key\]: undefined \}\)\);/);
});
