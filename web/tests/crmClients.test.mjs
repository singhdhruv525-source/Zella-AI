// CRM Clients (owner, 13 Dec 2026, page by page fix): a steady colour per person, calm words for what's missing, and an
// empty list that offers Add client; Clients and Inbox wait with the Zella Voice loader.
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

test("missing phone and never contacted read calmly, never None or a warning", () => {
  assert.match(pages, /<span className="ba-muted">No phone<\/span>/);
  assert.match(pages, /<span className="ba-muted">Never<\/span>/);
  assert.doesNotMatch(pages, /: "None"\}/);
  assert.doesNotMatch(pages, /<span className="ba-flag">Not yet<\/span>/);
});

test("an empty client list offers Add client; lists wait with the loader", () => {
  assert.match(pages, /action=\{!filtered && workspace\.role !== "viewer"/);
  assert.match(pages, /const searching = Boolean\(search\);/);
  assert.equal((pages.match(/<div className="ba-panel-body"><ZellaLoader \/><\/div>/g) ?? []).length, 2);
  assert.doesNotMatch(pages, /<p className="ba-muted">Loading…<\/p>/);
});

test("empty-state actions are secondary buttons, so each page keeps one primary action (UX-7)", () => {
  const today = readFileSync(new URL("../src/BusinessToday.jsx", import.meta.url), "utf8");
  for (const [src, needle] of [[pages, 'action={!filtered && workspace.role'], [pages, '<Empty icon="event" title={`No ${term("appointments")']]) {
    const i = src.indexOf(needle);
    const seg = src.slice(i, src.indexOf("</button>", i));
    assert.ok(i > 0 && seg.includes('className="ba-btn sm"') && !seg.includes("primary"), needle);
  }
  // Home's empty day is in the kit: its outline button is the secondary one
  assert.match(today, /action=\{!loading && data && tab === "all" && canEdit\s*\? <Button variant="outline" onClick=\{\(\) => onBook\(\{ date: day \}\)\}>/);
});

test("a thread without a last-message time says the time wasn't recorded, not that it is empty", () => {
  assert.match(pages, /: <span className="ba-muted">Time not recorded<\/span>/);
  assert.doesNotMatch(pages, /"No messages yet"/);
});

test("on a phone a conversation's status and time move under the name instead of squeezing it", () => {
  const css = readFileSync(new URL("../src/BusinessApp.css", import.meta.url), "utf8");
  assert.match(css, /@media \(max-width: 600px\) \{ \.ba-message-threads li \{ flex-wrap: wrap; \} \.ba-message-threads \.ba-thread-meta \{ flex-basis: 100%; padding-left: 42px; \} \}/);
});

test("Clients: a failed first read shows only the error and Try again, never the empty state with Add", () => {
  const pages = readFileSync(new URL("../src/BusinessPages.jsx", import.meta.url), "utf8");
  // ClientsPage (server paging, #786): a failed read with nothing loaded is "failed"; the Notice above shows it
  assert.match(pages, /<ZellaLoader \/><\/div> : list\.status === "failed" \? null : !rows\.length && list\.page > 0 \? \(/);
});

test("Messages: the phone wrap under 600px applies to the Messages list only, not every .ba-threads list", () => {
  const css = readFileSync(new URL("../src/BusinessApp.css", import.meta.url), "utf8");
  assert.match(css, /@media \(max-width: 600px\) \{ \.ba-message-threads li \{ flex-wrap: wrap; \} \.ba-message-threads \.ba-thread-meta \{ flex-basis: 100%; padding-left: 42px; \} \}/);
  assert.doesNotMatch(css, /@media \(max-width: 600px\) \{ \.ba-threads li/);
  const pages = readFileSync(new URL("../src/BusinessPages.jsx", import.meta.url), "utf8");
  assert.match(pages, /<ul className="ba-threads ba-message-threads">/);
});
