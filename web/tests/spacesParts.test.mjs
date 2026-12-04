// The industry spaces' shared logic: greeting, day sentence, celebration and Happening now words
// (src/admin/spaces/greeting.js, src/admin/spaces/happening.js).
import test from "node:test";
import assert from "node:assert/strict";
import { fileURLToPath } from "node:url";
import { celebrationOf, daySentence, greetingFor } from "../src/admin/spaces/greeting.js";
import { happeningWords } from "../src/admin/spaces/happening.js";

test("the greeting follows the clock in the admin's own time zone", () => {
  assert.equal(greetingFor(new Date("2026-12-01T14:00:00Z"), "America/Chicago"), "Good morning");      // 8 am
  assert.equal(greetingFor(new Date("2026-12-01T19:30:00Z"), "America/Chicago"), "Good afternoon");    // 1:30 pm
  assert.equal(greetingFor(new Date("2026-12-01T23:00:00Z"), "America/New_York"), "Good evening");     // 6 pm
  assert.equal(greetingFor(new Date("2026-12-01T08:00:00Z"), "America/New_York"), "Good evening");     // 3 am
  assert.equal(greetingFor(new Date("2026-12-01T14:00:00Z"), "Not/AZone"), greetingFor(new Date("2026-12-01T14:00:00Z"), "UTC"));
});

test("the day sentence leaves out what it doesn't know, and never shows a made up 0", () => {
  const s = daySentence({ live: 2, callsToday: null, waiting: 7 });
  assert.match(s, /2 businesses are live/);
  assert.match(s, /7 things are waiting for you/);
  assert.doesNotMatch(s, /\b0\b/);
  assert.match(daySentence({ live: 1, callsToday: 1, waiting: 1 }), /1 business is live.*1 call answered today.*1 thing is waiting for you/);
  assert.equal(daySentence({ live: null, callsToday: null, waiting: null }), "");
  assert.match(daySentence({ live: 3, callsToday: 0, waiting: 0 }), /No calls yet today\..*Nothing is waiting for you\./);
});

test("a celebration is only a real event from the last 24 hours", () => {
  const now = new Date("2026-12-01T15:00:00Z");
  assert.equal(celebrationOf([], now), null);
  assert.equal(celebrationOf([{ code: "business.went_live", at: "2026-11-29T10:00:00Z", business_name: "Old" }], now), null);
  assert.equal(celebrationOf([{ code: "admin.action", at: "2026-12-01T14:00:00Z", business_name: "Glow Studio" }], now), null);
  assert.equal(celebrationOf([{ code: "business.went_live", at: "2026-12-01T14:00:00Z", business_name: "Glow Studio" }], now), "Glow Studio went live in the last 24 hours");
  assert.equal(celebrationOf([{ code: "business.went_live", at: "2026-12-01T14:00:00Z", business_name: null }], now), null);
});

test("the celebration's words match its 24 hour window, never \"today\" for yesterday's event", () => {
  // 09:00 UTC on 1 Dec: an event from 17:00 UTC on 30 Nov is inside the window but wasn't today
  assert.equal(celebrationOf([{ code: "business.went_live", at: "2026-11-30T17:00:00Z", business_name: "Glow Studio" }], new Date("2026-12-01T09:00:00Z")),
    "Glow Studio went live in the last 24 hours");
});

test("every event code has words; an unknown one says something changed", () => {
  assert.equal(happeningWords({ code: "nope" }), "Something changed");
  assert.equal(happeningWords({ code: "business.went_live", business_name: "Glow Studio" }), "Glow Studio went live");
  assert.equal(happeningWords({ code: "document.uploaded", business_name: "Glow Studio" }), "Glow Studio uploaded a verification document");
  assert.equal(happeningWords({ code: "call.answered", business_name: "Glow Studio" }), "A call to Glow Studio was answered");
  assert.equal(happeningWords({ code: "admin.action", action: "business.size_changed", business_name: "Glow Studio" }), "Changed business size: Glow Studio");
  assert.equal(happeningWords({ code: "admin.action", action: "industry.identity_updated" }), "Changed an industry's colors");
  assert.equal(happeningWords({ code: "business.created", business_name: null }), "A business was added");
});

test("spaces.css class names belong to it alone (all stylesheets ship in one bundle)", async () => {
  const { readdirSync, readFileSync: read } = await import("node:fs");
  const { join } = await import("node:path");
  const root = fileURLToPath(new URL("../src/", import.meta.url));
  const walk = (d) => readdirSync(d, { withFileTypes: true }).flatMap((e) => (e.isDirectory() ? walk(join(d, e.name)) : [join(d, e.name)]));
  const names = (css) => new Set(css.match(/\.sp-[a-z0-9-]+/g) ?? []);
  const mine = names(read(join(root, "admin/spaces/spaces.css"), "utf8"));
  for (const f of walk(root).filter((f) => f.endsWith(".css") && !f.endsWith("admin/spaces/spaces.css"))) {
    for (const n of names(read(f, "utf8"))) assert.ok(!mine.has(n), `${n} is also defined in ${f.slice(root.length)}`);
  }
});
