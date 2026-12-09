// Settings > Billing and subscription > Spend cap (owner decision D-277, 9 Dec 2026: the business owner raises their
// own monthly spend cap, with no maximum). The pure helpers the panel uses; the database is the one that decides
// (sql/zella_spend_cap_owner.sql, tests/spend_cap_owner/run.sh).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { SPEND_CAP_WARNING, spendCapCheck, spendCapSaved, spendCapView } from "../src/settings/spendCap.js";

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
