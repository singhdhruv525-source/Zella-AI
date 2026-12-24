// A steady colour per person (owner, 13 Dec 2026). The Clients pages themselves: clientsHub.test.mjs.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const ui = readFileSync(new URL("../src/BusinessUI.jsx", import.meta.url), "utf8");
const start = ui.indexOf("export function avatarHue(");
const end = ui.indexOf("\n}\n", start) + 3;
const ctx = vm.createContext({});
vm.runInContext(`${ui.slice(start, end).replace("export ", "")}; this.avatarHue = avatarHue;`, ctx);
const pages = readFileSync(new URL("../src/BusinessPages.jsx", import.meta.url), "utf8");

test("the same name always gets the same of six tints", () => {
  assert.equal(ctx.avatarHue("Jordan Lee"), ctx.avatarHue("Jordan Lee"));
  assert.match(ctx.avatarHue("Jordan Lee"), /^hue-[0-5]$/);
  assert.match(ctx.avatarHue(""), /^hue-[0-5]$/);
  const seen = new Set(["Jordan Lee", "Avery Kim", "Sam Patel", "Riley Garcia", "Casey Nguyen", "Morgan Hale", "Alex Kim"].map(ctx.avatarHue));
  assert.ok(seen.size >= 3, "names spread over several tints");
});

test("empty-state actions are secondary buttons, so each page keeps one primary action (UX-7)", () => {
  const today = readFileSync(new URL("../src/BusinessToday.jsx", import.meta.url), "utf8");
  for (const [src, needle] of [[pages, '<Empty icon="event" title={`No ${term("appointments")']]) {
    const i = src.indexOf(needle);
    const seg = src.slice(i, src.indexOf("</button>", i));
    assert.ok(i > 0 && seg.includes('className="ba-btn sm"') && !seg.includes("primary"), needle);
  }
  // Home's empty day is in the kit: its outline button is the secondary one
  assert.match(today, /action=\{!loading && data && tab === "all" && canEdit\s*\? <Button variant="outline" onClick=\{\(\) => onBook\(\{ date: day \}\)\}>/);
});

