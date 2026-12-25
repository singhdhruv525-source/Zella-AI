// AI and phone in the UI Kit (owner, 20 Dec 2026: the approved mock-up KitAiPhone.jsx): six tabs, the Providers view
// moved to the Providers page, vendors named with their role, never a raw permission key or "partner" on screen, both
// owners "a Zella Voice owner", and the kit's styles only.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { VIEWS, legacyTarget, viewOf } from "../src/admin/aiPhone.js";
import { PROVIDER_NAME, providerWord, toneOf } from "../src/admin/aiphone/kitWords.js";

const dir = new URL("../src/admin/aiphone/", import.meta.url);
const views = readdirSync(dir).filter((f) => f.endsWith(".jsx"));
const src = (f) => readFileSync(new URL(f, dir), "utf8");
// what a screen shows: the file without its comments
const shown = (f) => src(f).replace(/\/\/[^\n]*/g, "").replace(/\{\/\*[\s\S]*?\*\/\}/g, "");

test("six tabs: Today, Numbers, Receptionists, Calls, Quality, Switches; the Providers view is gone", () => {
  assert.deepEqual(VIEWS.map(([, l]) => l), ["Today", "Numbers", "Receptionists", "Calls", "Quality", "Switches"]);
  assert.equal(viewOf("providers"), "today");
  assert.equal(views.includes("ProvidersView.jsx"), false);
  // the old addresses of the Providers view open the Providers page
  assert.match(legacyTarget("/ai-phone/providers"), /^\/providers/);
  assert.match(legacyTarget("/voice/providers"), /^\/providers/);
  assert.match(src("TodayView.jsx"), /navigate\("\/providers"\)\}>Open Providers</);
});

test("Today's provider line: named with its role; unknown or unchecked is never shown as working", () => {
  assert.equal(PROVIDER_NAME.vapi, "Vapi, the voice provider");
  assert.equal(PROVIDER_NAME.telnyx, "Telnyx, the phone carrier");
  assert.deepEqual(providerWord({ ok: true }, false), ["Not checked", "grey"]);
  assert.deepEqual(providerWord({ ok: true }, true), ["Working", "ok"]);
  assert.deepEqual(providerWord({ ok: false }, true), ["Down", "red"]);
  // checks are on but none has reached this provider yet: said as that, not "Unknown" (owner, 25 Dec 2026)
  assert.deepEqual(providerWord({}, true), ["Not checked yet", "grey"]);
  assert.equal(toneOf("amb"), "warning");
  assert.equal(toneOf("whatever"), "neutral");
});

test("no raw permission keys, vendor ids or partner words on screen; both owners are a Zella Voice owner", () => {
  for (const f of views) {
    const s = shown(f);
    // a permission key only inside can(...), never as words on screen
    for (const m of s.matchAll(/"[^"\n]*\b(?:telephony|calls|businesses|platform|billing|analytics|ai)\.(?:manage|view|content|configure)\b[^"\n]*"/g)) {
      assert.match(s.slice(Math.max(0, m.index - 12), m.index), /can\([^,]*,\s*$/, `${f}: ${m[0]}`);
    }
    assert.doesNotMatch(s, /(?<![=-])>[^<{]*\b(First owner|Second owner|partner)\b/i, f);
    assert.doesNotMatch(s, /"(First owner|Second owner)"/, f);
    assert.doesNotMatch(s, /provider's number ID|vapi_phone_number_id|Vapi sign in/i, f);
  }
});

test("the kit only: no old ap-, owner- or op- classes in the AI and phone views", () => {
  for (const f of views) {
    const s = src(f);
    assert.doesNotMatch(s, /className="(ap-|owner-|op-)/, f);
    assert.doesNotMatch(s, /className=\{`(ap-|owner-|op-)/, f);
    assert.doesNotMatch(s, /aiPhone\.css/, f);
    assert.doesNotMatch(s, /#[0-9a-fA-F]{6}\b/, `${f}: no raw colours`);
  }
  assert.match(src("AiPhonePage.jsx"), /from "@\/components\/ui\/button"/);
  assert.match(src("parts.jsx"), /<StatusBadge tone=\{toneOf\(tone\)\}>/);
});

// CodeAnt on #869 (4992329207, 4992329209): a row that is a button stays a button for assistive technology; the list
// item is the wrapper around it, never the button itself
test("list rows that are buttons keep the button role: role=listitem is on a wrapper", async () => {
  const { readFileSync } = await import("node:fs");
  for (const f of ["NumbersView.jsx", "ReceptionistsView.jsx"]) {
    const s = readFileSync(new URL(`../src/admin/aiphone/${f}`, import.meta.url), "utf8");
    assert.doesNotMatch(s, /<button[^>]*role="listitem"/, f);
  }
});

// CodeAnt on #869 (4992496487): Today always lists both Vapi and Telnyx; one the health read didn't name says unknown
test("Today's providers card always lists Vapi and Telnyx", async () => {
  const { todayProviders } = await import("../src/admin/aiphone/kitWords.js");
  assert.deepEqual(todayProviders({ providers: [{ provider: "vapi", status: "ok" }] }).map((p) => p.provider), ["vapi", "telnyx"]);
  assert.deepEqual(todayProviders({ providers: [{ provider: "vapi", status: "ok" }] })[1], { provider: "telnyx" });
  assert.deepEqual(todayProviders({ providers: [] }).map((p) => p.provider), ["vapi", "telnyx"]);
  assert.equal(todayProviders({ providers: [{ provider: "telnyx", status: "down" }, { provider: "vapi" }] })[1].status, "down");
});

test("every rollout step state the data gives has its own look (done green, held red, now outlined)", async () => {
  const { rolloutSteps } = await import("../src/admin/aiPhone.js");
  const kit = readFileSync(new URL("../src/admin/aiphone/kit.js", import.meta.url), "utf8");
  const steps = kit.match(/steps: "([^"]*)"/)[1];
  const states = new Set(["proposed", "evaluating", "approved", "held", "approved_all"].flatMap((status) =>
    rolloutSteps({ status, evaluation: { passed: true } }).map((s) => s.state)));
  for (const st of states) {
    if (st === "todo") continue;
    assert.match(steps, new RegExp(`\\[&>li\\.${st}\\]`), `the step pill styles the "${st}" state`);
  }
  assert.match(steps, /\[&>li\.ok\]:bg-\[var\(--zella-success-bg\)\]/);
  assert.match(steps, /\[&>li\.bad\]:bg-\[var\(--zella-danger-bg\)\]/);
});
