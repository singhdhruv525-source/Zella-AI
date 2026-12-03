// Edit price list (owner decision O5): a draft of the next version, review, publish with the two choices, history and
// restore, through the pricing versions actions (docs/admin/PLANS_OFFERS_BACKEND.md section 3). Amounts typed as text
// become integer cents by text, never floating point. Pure rules in src/admin/priceDraft.js.
//   cd web && node --test tests/priceDraft.test.mjs
// The dates below are written for UTC; pin it so the test reads the same on every machine.
process.env.TZ = "UTC";
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { priceCatalog } from "./fixtures/priceCatalog.mjs";
import {
  DRAFT_FIELDS, applyReview, centsFromText, draftBase, draftDiff, draftErrors, draftPayload, historyRows, publishBody, publishText,
  reviewRows, draftRefusal,
} from "../src/admin/priceDraft.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");

test("dollars typed as text become integer cents exactly", () => {
  assert.equal(centsFromText("529"), 52900);
  assert.equal(centsFromText("1,099"), 109900);
  assert.equal(centsFromText(" 0.4 "), 40);
  assert.equal(centsFromText("19.99"), 1999);
  for (const bad of ["", "abc", "1.999", "-5", "1e3", "$"]) assert.equal(centsFromText(bad), null, bad);
});

test("the draft starts as the current price list, as text", () => {
  const b = draftBase(priceCatalog);
  assert.deepEqual(Object.keys(b), ["plan_core", "plan_nova", "plan_apex", "plan_custom"]);
  assert.deepEqual(b.plan_core, { monthly: "239", yearly: "2390", setup: "199", minutes: "200", texts: "400", emails: "1000", users: "2" });
  assert.equal(b.plan_apex.users, "Unlimited");
  assert.deepEqual(DRAFT_FIELDS.map((f) => f.key), ["monthly", "yearly", "setup", "minutes", "texts", "emails", "users"]);
});

test("changes list old to new in words; a value typed back is no change", () => {
  const base = draftBase(priceCatalog);
  const d = structuredClone(base);
  d.plan_nova.monthly = "529"; d.plan_core.minutes = "250";
  const ch = draftDiff(base, d);
  assert.deepEqual(ch.map((c) => [c.plan, c.label, c.from, c.to]), [["Core", "Minutes a month", "200", "250"], ["Nova", "Price a month", "$499", "$529"]]);
  d.plan_nova.monthly = "499.00";
  assert.equal(draftDiff(base, d).length, 1);
});

test("a value that isn't a number is named before review; users may be Unlimited", () => {
  const base = draftBase(priceCatalog);
  const d = structuredClone(base);
  d.plan_core.monthly = "abc"; d.plan_core.users = "unlimited"; d.plan_nova.minutes = "1.5";
  assert.deepEqual(draftErrors(d), ["Core price a month", "Nova minutes a month"]);
});

test("the save sends every field of each touched plan, as cents and limits", () => {
  const base = draftBase(priceCatalog);
  const d = structuredClone(base);
  d.plan_nova.monthly = "529"; d.plan_apex.users = "Unlimited";
  const p = draftPayload(base, d, new Set(["plan_nova"]));
  assert.deepEqual(p, { plans: { plan_nova: { monthly_price_cents: 52900, yearly_price_cents: 499000, setup_fee_cents: 34900,
    limits: { minutes: 600, texts: 800, emails: 2500, users: 5 } } } });
});

test("an existing draft's review changes are laid over the price list when it's opened again", () => {
  const base = draftBase(priceCatalog);
  const d = applyReview(base, { changes: [{ plan_code: "plan_nova", field: "monthly_price_cents", old: 49900, new: 52900 },
    { plan_code: "plan_core", field: "minutes", old: 200, new: 250 }, { plan_code: "plan_core", field: "users", old: 2, new: "unlimited" },
    { plan_code: "plan_core", field: "rollover_percent", old: 20, new: 25 }] });
  assert.equal(d.plan_nova.monthly, "529");
  assert.equal(d.plan_core.minutes, "250");
  assert.equal(d.plan_core.users, "Unlimited");
  assert.equal(base.plan_nova.monthly, "499");
});

test("the review shows the server's changes in words, money from cents", () => {
  const rows = reviewRows({ changes: [{ plan_code: "plan_nova", field: "monthly_price_cents", old: 49900, new: 52900 },
    { plan_code: "plan_core", field: "minutes", old: 200, new: 250 }, { plan_code: "plan_core", field: "users", old: 2, new: "unlimited" },
    { plan_code: "plan_core", field: "knowledge_words", old: 5000, new: 6000 }], businesses_by_plan: { nova: 14, core: 21 } }, priceCatalog);
  assert.deepEqual(rows.map((r) => r.plan), ["Core", "Nova"]);
  assert.equal(rows[0].businesses, "21 businesses on it");
  assert.deepEqual(rows[0].changes.map((c) => [c.label, c.from, c.to]), [["Minutes a month", "200", "250"], ["Team members", "2", "Unlimited"], ["Knowledge words", "5,000", "6,000"]]);
  assert.deepEqual(rows[1].changes.map((c) => [c.label, c.from, c.to]), [["Price a month", "$499", "$529"]]);
});

test("publishing sends the version typed again and the choice; new prices for new businesses is the default", () => {
  assert.deepEqual(publishBody("v12", "new_only", " v12 "), { version: "v12", scope: "new_only", confirm: "v12" });
  assert.deepEqual(publishBody("v12", "move_all", "v12"), { version: "v12", scope: "move_all", confirm: "v12" });
  assert.equal(publishBody("v12", "move_all", "v11"), null);
  assert.equal(publishText({ status: "published", version: "v12", scope: "new_only" }), "Published v12. New businesses get v12 prices now. Current businesses keep their price for 12 months, with 30 days' notice before it changes.");
  assert.equal(publishText({ status: "published", version: "v12", scope: "move_all", notices: 41 }), "Published v12. 41 businesses get a price change notice. Nothing is sent yet.");
  assert.equal(publishText({ status: "scheduled", version: "v12", scheduled_for: "2027-01-01T05:00:00Z" }), "Scheduled v12 for Jan 1, 2027.");
  assert.equal(publishText({}), "");
});

test("history: newest first with who and when, current marked, earlier published versions can be restored", () => {
  const rows = historyRows({ versions: [
    { version: "v12", status: "draft", is_current: false, created_at: "2026-12-02T15:00:00Z", created_by: { email: "owner@example.com" } },
    { version: "v11", status: "published", is_current: true, published_at: "2026-12-02T12:00:00Z", published_by: { email: "owner@example.com" }, scope: "new_only" },
    { version: "v10", status: "superseded", is_current: false, published_at: "2026-11-01T12:00:00Z", published_by: null, scope: "move_all" },
  ] });
  assert.deepEqual(rows.map((r) => [r.version, r.state, r.restore]), [["v12", "Draft", false], ["v11", "Current", false], ["v10", "Earlier", true]]);
  assert.equal(rows[1].line, "Published Dec 2, 2026 by owner@example.com. New businesses only.");
  // move_all records notices; it doesn't move anyone by itself (publishText says the same)
  assert.equal(rows[2].line, "Published Nov 1, 2026. Price change notices recorded.");
});

test("refusals in words, a lost answer never claims either way", () => {
  assert.equal(draftRefusal({ status: 403, message: "OWNER_ONLY" }), "Only a Zella Voice owner can change the price list. Nothing was changed.");
  assert.equal(draftRefusal({ status: 403, message: "Not allowed" }), "Your role can't change the price list. Nothing was changed.");
  assert.equal(draftRefusal({ status: 400, message: "CONFIRM_MISMATCH" }), "The version typed doesn't match. Nothing was changed.");
  assert.equal(draftRefusal({ status: 409, message: "DRAFT_EXISTS" }), "A draft already exists. Reload to continue it. Nothing was changed.");
  assert.equal(draftRefusal({ status: 503, message: "NOT_INSTALLED" }), "Price list versions aren't on this server yet. Nothing was changed.");
  assert.match(draftRefusal(new TypeError("Failed to fetch")), /may or may not have been saved/);
});

test("the editor uses the pricing versions actions and is owner only", () => {
  const s = src("admin/PriceDraft.jsx");
  for (const a of ["pricing_history", "pricing_draft_create", "pricing_draft_save", "pricing_review", "pricing_publish", "pricing_restore", "pricing_draft_discard"]) {
    assert.match(s, new RegExp(`callOwnerFunction\\("${a}"`), a);
  }
});

// PR 177 review fixes
import { keepStored } from "../src/admin/priceDraft.js";

test("a blank where a value is stored is refused before save and review, so the screen never shows a blank the server kept", () => {
  const base = draftBase(priceCatalog);
  const d = structuredClone(base);
  d.plan_core.monthly = ""; d.plan_custom.yearly = "";
  // Core's price is stored, so a blank is refused; Custom has no yearly price stored, so blank stays blank
  assert.deepEqual(draftErrors(d, base), ["Core price a month"]);
  assert.deepEqual(draftErrors(d), []);
  // once a value is saved, blanking it is refused too
  const typed = structuredClone(base); typed.plan_custom.yearly = "24000";
  const stored = keepStored(base, typed);
  assert.equal(stored.plan_custom.yearly, "24000");
  assert.equal(base.plan_custom.yearly, "");
  assert.deepEqual(draftErrors(d, stored), ["Core price a month", "Custom price a year"]);
});

test("the price draft: no typing until it has opened, pending saves finish before review, Restore waits for no draft", () => {
  const s = readFileSync(new URL("../src/admin/PriceDraft.jsx", import.meta.url), "utf8");
  assert.match(s, /disabled=\{opening \|\| busy\}/);
  assert.match(s, /await saving\.current/);
  assert.match(s, /draftErrors\(draft, stored\)/);
  assert.match(s, /<HistoryFold history=\{history\} canRestore=\{false\}/);
  assert.match(s, /Discard or publish this draft first/);
});

import { draftSaveSequence } from "../src/admin/priceDraft.js";

test("an earlier save that finishes after a newer edit never says the draft is saved", async () => {
  const seq = draftSaveSequence();
  let release;
  const slow = seq.run(() => new Promise((r) => { release = r; }));
  // a stored field is cleared while that save is still on its way
  seq.edited();
  release();
  assert.equal(await slow, null);
  // with no newer edit, the save's own answer is shown
  assert.deepEqual(await seq.run(async () => {}), { text: "Saved in the draft.", bad: false });
  let fail;
  const lost = seq.run(() => new Promise((_, no) => { fail = no; }));
  seq.edited();
  fail(Object.assign(new Error("NOT_DRAFT"), { status: 409 }));
  assert.equal(await lost, null);
  const refused = await seq.run(async () => { throw Object.assign(new Error("Bad"), { status: 400 }); });
  assert.equal(refused.bad, true);
  assert.match(refused.text, /^Not saved\. /);
  // stored is updated only by a save the server confirmed
  let kept = 0;
  await seq.run(async () => {}, () => { kept += 1; });
  await seq.run(async () => { throw new Error("x"); }, () => { kept += 1; });
  assert.equal(kept, 1);
  const s = src("admin/PriceDraft.jsx");
  assert.match(s, /useState\(draftSaveSequence\)/);
  assert.match(s, /saves\.edited\(\)/);
  assert.match(s, /if \(said\) setStatus\(said\)/);
});
