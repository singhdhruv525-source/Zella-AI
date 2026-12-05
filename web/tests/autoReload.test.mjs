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

// The highest monthly limit is the plan's (owner decision PL4, 5 Dec 2026, D-106): zella_auto_reload_cap_max answers
// { max_cents, source }; the database refuses above it, the form says so first.
import { autoReloadCapCheck } from "../src/settings/autoReload.js";

test("the monthly limit must allow one pack and stay within the plan's highest limit", () => {
  const max = { max_cents: 10000, source: "plan" };
  assert.equal(autoReloadCapCheck(5800, 2900, max).problem, "");
  assert.equal(autoReloadCapCheck(10000, 2900, max).problem, "");
  assert.equal(autoReloadCapCheck(2000, 2900, max).problem, "The monthly limit must be at least one pack ($29)");
  assert.equal(autoReloadCapCheck(10100, 2900, max).problem, "Your plan allows up to $100 a month");
  assert.equal(autoReloadCapCheck(5800, 2900, max).hint, "Your plan allows up to $100 a month.");
});

test("a limit a Zella Voice owner raised says so; an unknown maximum adds no rule of its own", () => {
  assert.equal(autoReloadCapCheck(50000, 2900, { max_cents: 60000, source: "override" }).hint, "Zella Voice set your highest limit to $600 a month.");
  for (const m of [null, undefined, {}, { max_cents: "x" }, { missing: true }]) {
    const c = autoReloadCapCheck(500000, 2900, m);
    assert.equal(c.problem, "");
    assert.equal(c.hint, "");
  }
});

test("a saved limit above the plan's highest is pointed out, never changed silently", () => {
  const c = autoReloadCapCheck(5800, 2900, { max_cents: 10000, source: "plan" }, 25000);
  assert.equal(c.savedAbove, "Your saved limit of $250 is above your plan's highest, $100. Save a limit of $100 or less.");
  assert.equal(autoReloadCapCheck(5800, 2900, { max_cents: 10000, source: "plan" }, 9000).savedAbove, "");
});

// Design review (UX-1, UX-10): the words name the plan only when the plan set the highest limit.
test("a highest limit Zella Voice or the platform set is never called the plan's", () => {
  for (const source of ["override", "platform"]) {
    const max = { max_cents: 10000, source };
    assert.equal(autoReloadCapCheck(10100, 2900, max).problem, "Your highest limit is $100 a month");
    assert.equal(autoReloadCapCheck(5800, 2900, max, 25000).savedAbove, "Your saved limit of $250 is above your highest limit, $100. Save a limit of $100 or less.");
  }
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
  assert.deepEqual(autoReloadCapRead({ loading: true, data: null, error: "" }), { problem: "Checking your highest monthly limit…", retry: false });
  assert.deepEqual(autoReloadCapRead({ loading: false, data: null, error: "Network down" }), { problem: "We couldn't check your highest monthly limit.", retry: true });
  assert.deepEqual(autoReloadCapRead({ loading: false, data: { max_cents: 10000, source: "plan" }, error: "" }), { problem: "", retry: false });
  assert.deepEqual(autoReloadCapRead({ loading: false, data: { missing: true }, error: "" }), { problem: "", retry: false });
  assert.deepEqual(autoReloadCapRead({ loading: true, data: { max_cents: 10000, source: "plan" }, error: "" }), { problem: "", retry: false });
});
