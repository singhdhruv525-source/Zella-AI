import { test } from "node:test";
import assert from "node:assert/strict";
import { doneText, textingProfileView } from "../src/business/textingProfile.js";

test("no profile yet: says so, and offers to create it only to telephony.manage", () => {
  const v = textingProfileView({ status: "none" }, { manage: true });
  assert.equal(v.tone, "neutral"); assert.equal(v.word, "Not made yet"); assert.equal(v.action, "Create messaging profile");
  assert.equal(textingProfileView({ status: "none" }, { manage: false }).action, null);
});

test("ready: its own profile, US only, STOP and START replies naming the business; nothing to do", () => {
  const v = textingProfileView({ status: "ready" }, { manage: true });
  assert.equal(v.tone, "success"); assert.equal(v.word, "Ready"); assert.equal(v.action, null);
  assert.match(v.detail, /STOP/); assert.match(v.detail, /United States/);
});

test("failed: the reason in words and Try again; being made: no button (no double action)", () => {
  const f = textingProfileView({ status: "failed", error: "Telnyx refused the profile (422: bad request)" }, { manage: true });
  assert.equal(f.tone, "danger"); assert.equal(f.action, "Try again"); assert.match(f.detail, /Telnyx refused/);
  const c = textingProfileView({ status: "creating" }, { manage: true });
  assert.equal(c.word, "Being made"); assert.equal(c.action, null);
});

test("nothing readable is never shown as not made: it says it couldn't be checked", () => {
  const v = textingProfileView(null, { manage: true });
  assert.equal(v.word, "Couldn't check"); assert.equal(v.action, null); assert.equal(v.retry, true);
});

test("ready with numbers not on it yet: says how many, and offers to put them on (telephony.manage only)", () => {
  const v = textingProfileView({ status: "ready", numbers_on_profile: 0, numbers_active: 1 }, { manage: true });
  assert.equal(v.word, "Ready"); assert.match(v.numbers, /0 of 1/); assert.equal(v.action, "Put numbers on the profile");
  assert.equal(textingProfileView({ status: "ready", numbers_on_profile: 0, numbers_active: 1 }, { manage: false }).action, null);
  const all = textingProfileView({ status: "ready", numbers_on_profile: 1, numbers_active: 1 }, { manage: true });
  assert.match(all.numbers, /1 of 1/); assert.equal(all.action, null);
  assert.match(textingProfileView({ status: "ready", numbers_on_profile: 0, numbers_active: 0 }, { manage: true }).numbers, /No active number/);
});

test("a failed action says nothing was changed only when the server refused before sending (CodeAnt on #823)", async () => {
  const { failedText } = await import("../src/business/textingProfile.js");
  for (const status of [400, 403, 409]) assert.match(failedText(Object.assign(new Error("Number orders are switched off."), { status })), /Nothing was changed/);
  for (const e of [Object.assign(new Error("boom"), { status: 500 }), Object.assign(new Error("lost"), { status: 502 }), new Error("no status")]) {
    const t = failedText(e);
    assert.doesNotMatch(t, /Nothing was changed/); assert.match(t, /isn't known/); assert.match(t, /read again/);
  }
});

test("a profile stuck being made for over 5 minutes can be tried again; a younger one offers Check again (CodeAnt on #823)", () => {
  const now = Date.parse("2026-12-14T12:00:00Z");
  const old = textingProfileView({ status: "creating", updated_at: "2026-12-14T11:54:00Z" }, { manage: true, now });
  assert.equal(old.word, "Stopped"); assert.equal(old.action, "Try again");
  assert.equal(textingProfileView({ status: "creating", updated_at: "2026-12-14T11:54:00Z" }, { manage: false, now }).action, null);
  for (const p of [{ status: "creating", updated_at: "2026-12-14T11:57:00Z" }, { status: "creating" }]) {
    const v = textingProfileView(p, { manage: true, now });
    assert.equal(v.word, "Being made"); assert.equal(v.action, null); assert.equal(v.refresh, true);
  }
});

// CodeAnt on #823 (textingProfile.js:14): an action the server would refuse (no Telnyx key, number orders off) is never
// offered; the card says why in words instead
test("no action is offered while Telnyx isn't connected or number orders are off; the reason is said", () => {
  const cases = [
    { status: "ready", numbers_on_profile: 0, numbers_active: 1 },
    { status: "none" }, { status: "failed", error: "Telnyx refused the profile" },
    { status: "creating", updated_at: "2026-12-14T11:50:00Z" },
  ];
  const now = Date.parse("2026-12-14T12:00:00Z");
  for (const p of cases) {
    const off = textingProfileView({ ...p, telnyx_connected: true, orders_on: false }, { manage: true, now });
    assert.equal(off.action, null, p.status); assert.match(off.blocked, /Number orders are switched off/);
    const nokey = textingProfileView({ ...p, telnyx_connected: false, orders_on: true }, { manage: true, now });
    assert.equal(nokey.action, null, p.status); assert.match(nokey.blocked, /Telnyx isn't connected/);
    const on = textingProfileView({ ...p, telnyx_connected: true, orders_on: true }, { manage: true, now });
    assert.notEqual(on.action, null, p.status); assert.equal(on.blocked, undefined);
    // someone who can't manage it is told nothing about switches
    assert.equal(textingProfileView({ ...p, telnyx_connected: false, orders_on: false }, { manage: false, now }).blocked, undefined);
  }
  // a ready profile with every number on it needs nothing, so nothing is said about switches
  assert.equal(textingProfileView({ status: "ready", numbers_on_profile: 1, numbers_active: 1, orders_on: false }, { manage: true }).blocked, undefined);
});

test("after putting numbers on: a number that left the business meanwhile is named, never counted as done (CodeAnt on #823)", async () => {
  assert.equal(doneText({ numbers_on_profile: 2 }, true), "Done. Its numbers are on the profile.");
  const t = doneText({ numbers_on_profile: 1, numbers_left_business: ["+14155550102"] }, true);
  assert.match(t, /1 number left this business/); assert.match(t, /business that has it now/); assert.doesNotMatch(t, /^Done\. Its numbers are on/);
  assert.match(doneText({ numbers_refused: ["+1"], numbers_unchecked: ["+2"] }, false), /^Made, but 2 numbers weren't put on it/);
  assert.equal(doneText({ status: "ready" }, false), "Made. Its messaging profile is ready.");
  assert.equal(doneText({ status: "failed" }, false), "Not made. The reason is shown above.");
  assert.equal(doneText({ numbers_error: "The profile is made, but its numbers weren't put on it yet." }, false), "The profile is made, but its numbers weren't put on it yet.");
});

// CodeAnt on #823 (TextingProfileCard.jsx:32): after a make or attach the card stays busy until the profile is read
// again, so the old status and its button are never offered a second time meanwhile
test("an action keeps the card busy until the profile has been read again", async () => {
  const { actThenRead } = await import("../src/business/textingProfile.js");
  const log = [];
  let release;
  const reading = new Promise((r) => { release = r; });
  const done = actThenRead(async () => { log.push("act"); return { status: "ready" }; },
    async () => { log.push("read"); await reading; log.push("read done"); }, (b) => log.push(`busy ${b}`));
  await new Promise((r) => setTimeout(r, 10));
  assert.deepEqual(log, ["busy true", "act", "read"]);   // still busy while the read is on its way
  release();
  const out = await done;
  assert.deepEqual(log, ["busy true", "act", "read", "read done", "busy false"]);
  assert.deepEqual(out, { result: { status: "ready" } });
  // a failed action is read again too, and hands back its error; busy ends even if the read fails
  log.length = 0;
  const err = new Error("no");
  // the failing read leaves a trace, so this proves it was asked for (CodeAnt nitpick on #823)
  const bad = await actThenRead(async () => { log.push("act"); throw err; }, async () => { log.push("read"); throw new Error("read failed"); }, (b) => log.push(`busy ${b}`));
  assert.equal(bad.error, err); assert.deepEqual(log, ["busy true", "act", "read", "busy false"]);
});

test("the Texting card waits for the read again before it stops being busy", async () => {
  const { readFileSync } = await import("node:fs");
  const card = readFileSync(new URL("../src/business/TextingProfileCard.jsx", import.meta.url), "utf8");
  assert.match(card, /actThenRead\(/);
  assert.doesNotMatch(card, /finally \{ setBusy\(false\); setTick/);
});

// CodeAnt on #823 (TextingProfileCard.jsx:37): the busy word says what is happening, putting numbers on or making it
test("Texting card: the busy word names the action under way", async () => {
  const { readFileSync } = await import("node:fs");
  const card = readFileSync(new URL("../src/business/TextingProfileCard.jsx", import.meta.url), "utf8");
  assert.doesNotMatch(card, /busy \? "Making…" : v\.action/);
  assert.match(card, /busy \? \(busy === "attach" \? "Putting numbers on…" : "Making…"\) : v\.action/);
});

// CodeAnt on #823 (providers.ts:414): a create Telnyx never answered keeps its claim; the card says to try again later,
// never "Not made"
test("a make Telnyx never answered says to try again in 5 minutes", () => {
  const lost = "Telnyx didn't answer in time and may still be making this business's messaging profile. Try again in 5 minutes: it finds the profile if Telnyx made it, and never makes a second one.";
  assert.equal(doneText({ status: "creating", error: lost }, false), lost);
});

// CodeAnt on #823 (PhoneTab.jsx:70): the claim refuses a canceled business (BUSINESS_CLOSED) and a suspended one
// (BUSINESS_NOT_AVAILABLE), so the card never offers making the profile there and says why. Putting numbers on a ready
// profile isn't refused by the claim, so it stays
test("a canceled or suspended business is never offered making its profile, and the card says why", () => {
  for (const status of ["none", "failed"]) {
    const c = textingProfileView({ status, error: "x" }, { manage: true, business: { cancelled_at: "2026-12-01T00:00:00Z" } });
    assert.equal(c.action, null); assert.match(c.blocked, /canceled/);
    const s = textingProfileView({ status, error: "x" }, { manage: true, business: { suspended_at: "2026-12-01T00:00:00Z" } });
    assert.equal(s.action, null); assert.match(s.blocked, /suspended/);
  }
  const stale = textingProfileView({ status: "creating", updated_at: "2026-12-01T00:00:00Z" }, { manage: true, now: Date.parse("2026-12-02T00:00:00Z"), business: { suspended_at: "2026-12-01T00:00:00Z" } });
  assert.equal(stale.action, null);
  // a canceled business that is also suspended is said as canceled
  assert.match(textingProfileView({ status: "none" }, { manage: true, business: { cancelled_at: "x", suspended_at: "y" } }).blocked, /canceled/);
  const ready = textingProfileView({ status: "ready", numbers_on_profile: 0, numbers_active: 1 }, { manage: true, business: { suspended_at: "x" } });
  assert.equal(ready.action, "Put numbers on the profile");
  assert.equal(textingProfileView({ status: "none" }, { manage: true, business: {} }).action, "Create messaging profile");
});

test("the Phone tab gives the Texting card the business, so it knows when making is refused", async () => {
  const { readFileSync } = await import("node:fs");
  const tab = readFileSync(new URL("../src/business/PhoneTab.jsx", import.meta.url), "utf8");
  const card = readFileSync(new URL("../src/business/TextingProfileCard.jsx", import.meta.url), "utf8");
  assert.match(tab, /<TextingProfileCard businessId=\{businessId\} business=\{b\}/);
  assert.match(tab, /export default function PhoneTab\(\{[^}]*\bb\b/);
  assert.match(card, /textingProfileView\(p, \{ manage, now: readAt, business \}\)/);
});

// #816 moved the business page onto the kit and removed shared.jsx's Card: the Texting card from #823 is on the kit too
// (Section, Button, StatusBadge), with none of the old owner-page styles
test("the Texting card is on the kit, with no old owner-page styles", async () => {
  const { readFileSync } = await import("node:fs");
  const card = readFileSync(new URL("../src/business/TextingProfileCard.jsx", import.meta.url), "utf8");
  assert.match(card, /import \{ Section \} from "\.\/kit"/);
  assert.match(card, /<StatusBadge tone=\{v\.tone\}>\{v\.word\}<\/StatusBadge>/);
  assert.doesNotMatch(card, /from "\.\/shared"|<Pill|className="(op-|owner-)|<button /);
  for (const word of ["Check again", "Try again", "Checking the texting profile…"]) assert.ok(card.includes(word), word);
});
