import { test } from "node:test";
import assert from "node:assert/strict";
import { autoReloadChoices } from "../src/settings/autoReload.js";

const packs = [
  { code: "minutes_100", resource: "minutes", quantity: 100, price_cents: 2900 },
  { code: "texts_500", resource: "texts", quantity: 500, price_cents: 1800 },
];

test("each resource gets only its own packs and its saved choice", () => {
  const o = { packs, auto_reload: [{ resource: "texts", enabled: true, pack: "texts_500" }] };
  assert.deepEqual(autoReloadChoices(o, "minutes").packs.map((p) => p.code), ["minutes_100"]);
  assert.equal(autoReloadChoices(o, "minutes").current, null);
  assert.equal(autoReloadChoices(o, "texts").current.pack, "texts_500");
});

test("a missing, empty or broken packs list gives no packs instead of a crash", () => {
  for (const o of [{}, { packs: null }, { packs: [] }, { packs: "x" }, { packs: [null, 3] }, null, undefined]) {
    const c = autoReloadChoices(o, "emails");
    assert.deepEqual(c.packs, []);
    assert.equal(c.current, null);
  }
});

test("a resource with no packs on offer has none to choose, while others still do", () => {
  const c = autoReloadChoices({ packs, auto_reload: null }, "emails");
  assert.deepEqual(c.packs, []);
  assert.equal(autoReloadChoices({ packs }, "minutes").packs.length, 1);
});

// The auto reload limit stays within the business's monthly spend cap (owner decision D-277, 9 Dec 2026, which replaces
// D-106 for the cap): zella_auto_reload_cap_max answers { max_cents, source, plan_default_cents }, source owner (the
// owner set it), override (Zella Voice set it), plan (the plan's default) or none (no cap, max_cents null). The
// database refuses above it; the form says so first and points to Spend cap, where the owner raises it.
import { autoReloadCapCheck } from "../src/settings/autoReload.js";

test("the monthly limit must allow one pack and stay within the spend cap", () => {
  const max = { max_cents: 10000, source: "plan", plan_default_cents: 10000 };
  assert.equal(autoReloadCapCheck(5800, 2900, max).problem, "");
  assert.equal(autoReloadCapCheck(10000, 2900, max).problem, "");
  assert.equal(autoReloadCapCheck(2000, 2900, max).problem, "The monthly limit must be at least one pack ($29)");
  assert.equal(autoReloadCapCheck(10100, 2900, max).problem, "Above your monthly spend cap of $100. Raise your spend cap first.");
  assert.equal(autoReloadCapCheck(5800, 2900, max).hint, "Up to your monthly spend cap, $100 (your plan's default). You can raise it in Spend cap.");
});

test("the hint names who set the cap; no cap, or an unknown answer, adds no rule of its own", () => {
  assert.equal(autoReloadCapCheck(50000, 2900, { max_cents: 60000, source: "override" }).hint, "Up to your monthly spend cap, $600 (set by Zella Voice). You can raise it in Spend cap.");
  assert.equal(autoReloadCapCheck(50000, 2900, { max_cents: 9000000, source: "owner" }).hint, "Up to your monthly spend cap, $90,000 (set by you). You can change it in Spend cap.");
  for (const m of [null, undefined, {}, { max_cents: "x" }, { missing: true }, { max_cents: null, source: "none" }]) {
    const c = autoReloadCapCheck(50000000, 2900, m);
    assert.equal(c.problem, "");
    assert.equal(c.hint, "");
  }
});

test("a cap of $0 refuses every limit and says to raise it", () => {
  assert.equal(autoReloadCapCheck(2900, 2900, { max_cents: 0, source: "owner" }).problem, "Above your monthly spend cap of $0. Raise your spend cap first.");
});

test("a saved limit above the spend cap is pointed out, never changed silently", () => {
  const c = autoReloadCapCheck(5800, 2900, { max_cents: 10000, source: "plan" }, 25000);
  assert.equal(c.savedAbove, "Your saved limit of $250 is above your monthly spend cap, $100. Save a limit of $100 or less, or raise your spend cap.");
  assert.equal(autoReloadCapCheck(5800, 2900, { max_cents: 10000, source: "plan" }, 9000).savedAbove, "");
});

// Design review (UX-10, SEC-14): a refused save shows plain words, never the server's code (CAP_ABOVE_PLAN).
import { readFileSync } from "node:fs";
test("the auto reload save turns a refusal into plain words before the save bar shows it", () => {
  const src = readFileSync(new URL("../src/settings/BillingPanels.jsx", import.meta.url), "utf8");
  const form = src.slice(src.indexOf("function AutoReloadForm("), src.indexOf("function AutoReloadForm(") + 3000);
  assert.match(form, /zella_auto_reload_save[\s\S]*?if \(e\) throw new Error\(friendly\(e\)\);/);
  assert.doesNotMatch(form, /throw e;/);
});

// While the highest limit is still being read, or the read failed, Save stays off: no limit is sent before it can be
// checked (CodeAnt, PR #289; UX-1, UX-4). A finished read, or a database without the read, lets the form decide.
import { autoReloadCapRead } from "../src/settings/autoReload.js";

test("Save waits for the highest limit to be read, and a failed read says so with a way to try again", () => {
  assert.deepEqual(autoReloadCapRead({ loading: true, data: null, error: "" }), { problem: "Checking your monthly spend cap…", retry: false });
  assert.deepEqual(autoReloadCapRead({ loading: false, data: null, error: "Network down" }), { problem: "We couldn't check your monthly spend cap.", retry: true });
  assert.deepEqual(autoReloadCapRead({ loading: false, data: { max_cents: 10000, source: "plan" }, error: "" }), { problem: "", retry: false });
  assert.deepEqual(autoReloadCapRead({ loading: false, data: { missing: true }, error: "" }), { problem: "", retry: false });
  assert.deepEqual(autoReloadCapRead({ loading: true, data: { max_cents: 10000, source: "plan" }, error: "" }), { problem: "", retry: false });
});
