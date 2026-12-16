// Settings > Billing and subscription > Spend cap (owner decision D-277, 9 Dec 2026: the business owner raises their
// own monthly spend cap, with no maximum). The pure helpers the panel uses; the database is the one that decides
// (sql/zella_spend_cap_owner.sql, tests/spend_cap_owner/run.sh).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { SPEND_CAP_WARNING, spendCapCheck, spendCapInput, spendCapNeedsConfirm, spendCapSaved, spendCapSettable, spendCapView } from "../src/settings/spendCap.js";

test("the warning the owner sees when raising the cap is the owner's plain sentence", () => {
  assert.equal(SPEND_CAP_WARNING, "Charges above your plan are billed up to this amount each month.");
});

test("the current cap reads in words, with who set it and the plan's default", () => {
  assert.deepEqual(spendCapView({ max_cents: 30000, source: "plan", plan_default_cents: 30000 }),
    { amount: "$300 a month", setBy: "Your plan's default", planDefault: "$300 a month", cents: 30000 });
  assert.deepEqual(spendCapView({ max_cents: 5000050, source: "owner", plan_default_cents: 30000 }),
    { amount: "$50,000.50 a month", setBy: "You", planDefault: "$300 a month", cents: 5000050 });
  assert.equal(spendCapView({ max_cents: 0, source: "override", plan_default_cents: 10000 }).setBy, "Zella Voice");
  assert.equal(spendCapView({ max_cents: 0, source: "override", plan_default_cents: 10000 }).amount, "$0 a month");
  assert.deepEqual(spendCapView({ max_cents: null, source: "none", plan_default_cents: null }),
    { amount: "No cap set", setBy: "Your plan has no default cap", planDefault: "None", cents: null });
  // before the database update the read still answers with the old platform limit
  assert.equal(spendCapView({ max_cents: 10000000, source: "platform" }).setBy, "Zella Voice, for every business");
  // a broken answer never reads as a cap
  for (const m of [null, undefined, {}, { max_cents: "x" }, { max_cents: -5, source: "owner" }]) assert.equal(spendCapView(m).cents, null);
});

test("any amount from $0 up is accepted, with no maximum; anything else says how to fix it", () => {
  const cur = { max_cents: 30000, source: "plan" };
  assert.deepEqual(spendCapCheck("1000000000", cur), { cents: 100000000000, problem: "", raising: true });
  assert.deepEqual(spendCapCheck("299.99", cur), { cents: 29999, problem: "", raising: false });
  assert.deepEqual(spendCapCheck("0", cur), { cents: 0, problem: "", raising: false });
  assert.deepEqual(spendCapCheck(" 300 ", cur), { cents: 30000, problem: "", raising: false });
  assert.deepEqual(spendCapCheck("1,500", cur), { cents: 150000, problem: "", raising: true });
  for (const bad of ["", "-1", "abc", "1.234", "1e5", "99999999999999999999"]) {
    const c = spendCapCheck(bad, cur);
    assert.equal(c.cents, null, bad);
    assert.equal(c.problem, "Enter an amount in dollars, $0 or more.", bad);
  }
});

test("with no cap yet, any amount above $0 counts as raising, so the warning shows", () => {
  assert.equal(spendCapCheck("50", { max_cents: null, source: "none" }).raising, true);
  assert.equal(spendCapCheck("0", { max_cents: null, source: "none" }).raising, false);
  assert.equal(spendCapCheck("50", null).raising, true);
});

test("after a save the owner is told the new cap, and any auto reload limit it lowered", () => {
  assert.equal(spendCapSaved({ result: "saved", max_cents: 500000, auto_reload_lowered: [] }), "Saved. Your monthly spend cap is $5,000.");
  assert.equal(spendCapSaved({ result: "unchanged", max_cents: 500000, auto_reload_lowered: [] }), "No change: your monthly spend cap is already $5,000.");
  assert.equal(spendCapSaved({ result: "saved", max_cents: 5000, auto_reload_lowered: [{ resource: "minutes" }, { resource: "texts" }] }),
    "Saved. Your monthly spend cap is $50. Your auto reload limits for minutes and texts were lowered to it.");
  assert.equal(spendCapSaved({ result: "saved", max_cents: 5000, auto_reload_lowered: [{ resource: "minutes" }] }),
    "Saved. Your monthly spend cap is $50. Your auto reload limit for minutes was lowered to it.");
  assert.equal(spendCapSaved({ result: "saved", max_cents: 0, auto_reload_lowered: [{ resource: "emails" }] }),
    "Saved. Your monthly spend cap is $0. Auto reload for emails is now off.");
  // a cap below the auto reload pack's price switches that auto reload off (CodeAnt on #758)
  assert.equal(spendCapSaved({ result: "saved", max_cents: 2000, auto_reload_lowered: [{ resource: "minutes", enabled: false }] }),
    "Saved. Your monthly spend cap is $20. Auto reload for minutes is now off: the cap is below the price of its pack.");
  assert.equal(spendCapSaved({ result: "saved", max_cents: 5000, auto_reload_lowered: [{ resource: "minutes", enabled: true }, { resource: "texts", enabled: false }] }),
    "Saved. Your monthly spend cap is $50. Your auto reload limit for minutes was lowered to it. Auto reload for texts is now off: the cap is below the price of its pack.");
});

// TEN-9: only the owner sees amounts. The panel reads the cap with zella_auto_reload_cap_max, which the database answers
// only for the business's active owner; anyone else gets the "Billing is for the business owner" card, no amount.
test("the panel asks the database, shows non-owners no amount, and confirms before raising", () => {
  const src = readFileSync(new URL("../src/settings/BillingPanels.jsx", import.meta.url), "utf8");
  const panel = src.slice(src.indexOf("export function SpendCapPanel("), src.indexOf("// ---------- Paid extra locations"));
  assert.match(panel, /zella_auto_reload_cap_max/);
  assert.match(panel, /zella_owner_spend_cap_set/);
  assert.match(panel, /ownerOnly\(/);
  assert.match(panel, /<NotOwner \/>/);
  assert.match(panel, /SPEND_CAP_WARNING/);
  assert.match(panel, /<Confirm /);
  assert.match(panel, /throw new Error\(missingFn\(e\) \? "Changing your spend cap isn't available on this workspace yet\. Nothing changed\." : friendly\(e\)\)/);
  const settings = readFileSync(new URL("../src/BusinessSettings.jsx", import.meta.url), "utf8");
  assert.match(settings, /page\("spend-cap", "Spend cap", \(\) => <SpendCapPanel w=\{w\} \/>/);
});

// CodeAnt on #758: commas only in groups of three, so a typo never saves a different cap ("1,2" is not $12)
test("commas are accepted only as thousands separators", () => {
  const cur = { max_cents: 30000, source: "plan" };
  assert.deepEqual(spendCapCheck("1,234,567.89", cur), { cents: 123456789, problem: "", raising: true });
  assert.deepEqual(spendCapCheck("12,500", cur), { cents: 1250000, problem: "", raising: true });
  for (const bad of ["1,2", "12,34", "1,2345", ",500", "1,,500", "1500,", "1,500,00", "1.5,0"]) {
    const c = spendCapCheck(bad, cur);
    assert.equal(c.cents, null, bad);
    assert.equal(c.problem, "Enter an amount in dollars, $0 or more.", bad);
  }
});

// CodeAnt on #758: no maximum means any amount whose cents are exact in the browser (up to $90,071,992,547,409.91),
// 14 digits and more included, parsed without rounding
test("any amount up to the largest exact number of cents is accepted, exactly", () => {
  const cur = { max_cents: 30000, source: "plan" };
  assert.deepEqual(spendCapCheck("10000000000000", cur), { cents: 1000000000000000, problem: "", raising: true });
  assert.deepEqual(spendCapCheck("10,000,000,000,000.01", cur), { cents: 1000000000000001, problem: "", raising: true });
  assert.deepEqual(spendCapCheck("90071992547409.91", cur), { cents: Number.MAX_SAFE_INTEGER, problem: "", raising: true });
  assert.equal(spendCapCheck("90071992547409.92", cur).cents, null);
  assert.equal(spendCapCheck("0.29", cur).cents, 29);
  assert.equal(spendCapCheck("1.1", cur).cents, 110);
});

// CodeAnt on #758: before sql/zella_spend_cap_owner.sql the read (D-106) answers without plan_default_cents and the
// setter doesn't exist, so the form must not be offered
test("the form is offered only when the database has the owner's setter (the read names the plan's default)", () => {
  assert.equal(spendCapSettable({ max_cents: 30000, source: "plan", plan_default_cents: 30000 }), true);
  assert.equal(spendCapSettable({ max_cents: null, source: "none", plan_default_cents: null }), true);
  for (const old of [{ max_cents: 30000, source: "plan" }, { max_cents: 10000000, source: "platform" }, { max_cents: 5000, source: "override" }, null, undefined, "x"])
    assert.equal(spendCapSettable(old), false, JSON.stringify(old));
});

// CodeAnt on #758: whether a save raises the cap is decided on the cap read again just before saving (another tab may
// have lowered it); a failed read asks first
test("the confirmation is decided on the cap read again before saving", () => {
  const stale = { max_cents: 100000, source: "owner", plan_default_cents: 30000 };
  const fresh = { max_cents: 10000, source: "owner", plan_default_cents: 30000 };
  assert.equal(spendCapCheck("500", stale).raising, false);
  assert.equal(spendCapNeedsConfirm("500", fresh, false), true);
  assert.equal(spendCapNeedsConfirm("50", fresh, false), false);
  assert.equal(spendCapNeedsConfirm("50", fresh, true), true);
  const src = readFileSync(new URL("../src/settings/BillingPanels.jsx", import.meta.url), "utf8");
  const form = src.slice(src.indexOf("function SpendCapForm("), src.indexOf("// ---------- Paid extra locations"));
  assert.match(form, /supabase\.rpc\("zella_auto_reload_cap_max"[\s\S]*spendCapNeedsConfirm\(/);
});

// CodeAnt on #758: a save keeps what the owner typed while it was saving; the form is not remounted on the new cap
test("the form isn't remounted when the saved cap comes back, and the save reports the stored cap", () => {
  const src = readFileSync(new URL("../src/settings/BillingPanels.jsx", import.meta.url), "utf8");
  const panel = src.slice(src.indexOf("export function SpendCapPanel("), src.indexOf("// ---------- Paid extra locations"));
  assert.doesNotMatch(panel, /<SpendCapForm key=\{[^}]*max_cents/);
  assert.match(panel, /spendCapSettable\(m\)/);
  assert.match(panel, /return \{ cap: /);
});

test("the box shows a saved cap exactly, as it would be typed", () => {
  assert.equal(spendCapInput(150000), "1500");
  assert.equal(spendCapInput(150050), "1500.50");
  assert.equal(spendCapInput(5), "0.05");
  assert.equal(spendCapInput(1000000000000001), "10000000000000.01");
  assert.equal(spendCapInput(null), "");
  assert.equal(spendCapInput(-1), "");
  for (const c of [0, 1, 99, 100, 12345, Number.MAX_SAFE_INTEGER]) assert.equal(spendCapCheck(spendCapInput(c), null).cents, c);
});

// CodeAnt on #758 (two threads at BillingPanels.jsx:280): while the fresh cap read is pending, the amount can't be
// edited and Save can't start a second read or save, so an earlier choice never lands after a newer one
test("one save at a time: no edits or repeat saves while the fresh cap read is pending", () => {
  const src = readFileSync(new URL("../src/settings/BillingPanels.jsx", import.meta.url), "utf8");
  const form = src.slice(src.indexOf("function SpendCapForm("), src.indexOf("// ---------- Paid extra locations"));
  const decide = form.slice(form.indexOf("const decide = async"), form.indexOf("return (", form.indexOf("const decide = async")));
  // a ref, not state: two clicks in the same tick both see it
  assert.match(decide, /if \(deciding\.current\) return;\s*deciding\.current = true;/);
  assert.match(decide, /finally \{[^}]*deciding\.current = false;/);
  // the save is awaited inside the guard, so a second Save waits for the first to finish
  assert.match(decide, /await save\(\)/);
  // and Cancel during the read (the one change the disabled box doesn't stop) means nothing is saved
  assert.match(form, /capNow\.current = form\.values\.cap;/);
  assert.match(decide, /const asked = form\.values\.cap;[\s\S]*if \(capNow\.current !== asked\) return;/);
  assert.match(form, /<input inputMode="decimal"[^>]*disabled=\{checking\}/);
  assert.match(form, /<SaveBar form=\{form\} disabled=\{check\.cents == null \|\| checking\}/);
});
