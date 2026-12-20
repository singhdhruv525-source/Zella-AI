// D-292 (owner, 14 Dec 2026): the admin dashboard never shows a customer's phone number, not even its last 4 digits.
// The server stops sending them (sql/zella_admin_no_caller_numbers.sql); the screens never draw them either, so an
// older server's masked value (…0101) can't reach the page in the meantime.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { NUMBER_HIDDEN, NUMBER_WITHHELD, callerWord, textParty } from "../src/lib/callerNumber.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");

test("a caller is named without digits: withheld when the server says so, hidden otherwise", () => {
  assert.equal(callerWord({ caller: null, caller_withheld: true }), NUMBER_WITHHELD);
  assert.equal(callerWord({ caller: null, caller_withheld: false }), NUMBER_HIDDEN);
  // an older server: no caller_withheld, the masked value or nothing
  assert.equal(callerWord({ caller: "…0101" }), NUMBER_HIDDEN);
  assert.equal(callerWord({ caller: null }), NUMBER_WITHHELD);
  assert.equal(callerWord({ from: "…0101" }, "…0101"), NUMBER_HIDDEN);
  for (const w of [NUMBER_HIDDEN, NUMBER_WITHHELD]) assert.doesNotMatch(w, /\d/);
});

test("a text's customer side is never drawn; the business's side is", () => {
  const inbound = { direction: "inbound", from: "…0105", to: "…9000" };
  const outbound = { direction: "outbound", from: "…9000", to: "…0106" };
  assert.equal(textParty(inbound, "from"), NUMBER_HIDDEN);
  assert.equal(textParty(inbound, "to"), "…9000");
  assert.equal(textParty(outbound, "to"), NUMBER_HIDDEN);
  assert.equal(textParty(outbound, "from"), "…9000");
  assert.equal(textParty({ direction: "outbound", from: null, to: null }, "from"), "Not recorded");
  // the server sends null for the customer's side, always (sql/zella_admin_no_caller_numbers.sql): it reads hidden,
  // never "Not recorded" (CodeAnt nitpick on #818, callerNumber.js:20)
  assert.equal(textParty({ direction: "inbound", from: null, to: "…9000" }, "from"), NUMBER_HIDDEN);
  assert.equal(textParty({ direction: "outbound", from: "…9000", to: null }, "to"), NUMBER_HIDDEN);
});

test("no admin screen draws a caller's digits", () => {
  for (const f of ["admin/aiphone/CallsView.jsx", "admin/aiphone/TodayView.jsx", "business/CallsTab.jsx", "admin/MessagingPage.jsx", "admin/messaging/DeliveryTab.jsx"]) {
    const s = src(f);
    assert.doesNotMatch(s, /slice\(-4\)|`Ending \$\{|ending \$\{/, `${f} draws the last digits`);
    assert.doesNotMatch(s, /r\.caller \?\?|c\.caller\.replace|String\(c\.(caller|from)\)/, `${f} draws the caller value`);
  }
  assert.match(src("admin/aiphone/CallsView.jsx"), /callerWord\(c\)/);
  // the call list's words say numbers are hidden, never that the last 4 digits show (CodeAnt nitpick on #818)
  assert.doesNotMatch(src("admin/aiphone/CallsView.jsx"), /show only their last 4 digits|masked\s+(\/\/\s+)?to their last 4 digits/);
  assert.match(src("admin/aiphone/CallsView.jsx"), /Callers' numbers are hidden/);
  assert.match(src("admin/aiphone/TodayView.jsx"), /callerWord\(c\)/);
  // the business page's Calls tab (kit, pull request 816) draws no caller field at all, not even Number hidden: its rows
  // come from sectionKit.js callRows, which never copies the caller (owner, 13 Dec 2026)
  assert.doesNotMatch(src("business/CallsTab.jsx"), /\.caller\b|caller_withheld|from_number/);
  assert.doesNotMatch(src("business/sectionKit.js").slice(src("business/sectionKit.js").indexOf("export function callRows")).split("\n}\n")[0], /caller|from_number/);
  // the Messaging page in the UI Kit: Delivery and its detail show a text's parties only through textParty
  assert.match(src("admin/messaging/DeliveryTab.jsx"), /textParty\(m, "to"\)/);
  assert.match(src("admin/messaging/DeliveryTab.jsx"), /textParty\(r, r\.direction === "inbound" \? "from" : "to"\)/);
});

test("Show contact details no longer reveals callers' numbers", () => {
  assert.doesNotMatch(src("business/PeopleTab.jsx"), /callers' numbers/);
  const detail = readFileSync(new URL("../supabase/functions/owner-provision-business/detail.ts", import.meta.url), "utf8");
  const reveal = detail.slice(detail.indexOf("export async function revealContacts"));
  assert.doesNotMatch(reveal.slice(0, reveal.indexOf("\n}\n")), /from_number|call_numbers|admin\.from\("calls"\)/);
});

// CodeAnt design review on #818 (CallsView.jsx:113): an outbound call's hidden number is the customer it called, so the
// call record names that side by direction, never "caller" for an outbound call
test("the call record names the other side by direction: the caller, or the customer called", () => {
  const s = src("admin/aiphone/CallsView.jsx");
  assert.match(s, /const caller = c \? `\$\{c\.direction === "outbound" \? "customer called" : "caller"\}, \$\{callerWord\(/);
});
