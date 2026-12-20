import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { orderE164, withOrderNumber, ORDER_NOT_LISTED } from "../src/admin/aiphone/orderConfirm.js";

// CodeAnt on #822 (and Today on main): approving a number order needs its full number as the confirm
// (providers.ts number_order_decide), but a waiting item only carries its last four digits
const overview = { orders: [{ id: "o1", kind: "purchase", e164: "+14155550142", status: "requested" }, { id: "o2", kind: "release", e164: "+14155550199" }] };

test("the order's full number comes from the number orders list, by id", () => {
  assert.equal(orderE164(overview, "o1"), "+14155550142");
  assert.equal(orderE164(overview, "o2"), "+14155550199");
  assert.equal(orderE164(overview, "nope"), null);
  assert.equal(orderE164(null, "o1"), null);
  assert.equal(orderE164({ orders: [{ id: "o3", e164: "" }] }, "o3"), null);
});

test("Approve of a number order reads the list and asks for the full number; other kinds pass through untouched", async () => {
  const asked = [];
  const call = async (name) => { asked.push(name); return overview; };
  const card = { id: "o1", decide: "number_order_decide", title: "Buy the number ending 0142", word: "" };
  const c = await withOrderNumber(card, call);
  assert.deepEqual(asked, ["provider_overview"]);
  assert.equal(c.e164, "+14155550142"); assert.equal(c.word, "+14155550142"); assert.equal(c.title, card.title);
  const sw = { id: "s1", decide: "live_switch_decide", word: "ON" };
  assert.equal(await withOrderNumber(sw, call), sw);
  assert.deepEqual(asked, ["provider_overview"]);
});

test("an order that isn't in the list is refused with a clear message, and nothing is decided", async () => {
  await assert.rejects(withOrderNumber({ id: "gone", decide: "number_order_decide" }, async () => overview), (e) => e.message === ORDER_NOT_LISTED);
  assert.match(ORDER_NOT_LISTED, /Nothing was (changed|approved)/);
});

for (const [name, file] of [["the popup", "../src/admin/ApprovalPopup.jsx"], ["Today", "../src/admin/aiphone/TodayView.jsx"]]) {
  test(`${name}: Approve of a number order opens the confirm only with the full number, and sends it`, () => {
    const src = readFileSync(new URL(file, import.meta.url), "utf8");
    assert.match(src, /import \{ withOrderNumber \} from "[./]*(aiphone\/)?orderConfirm\.js";/);
    assert.match(src, /await withOrderNumber\(card, callOwnerFunction\)/);
    assert.match(src, /if \(c\.decide === "number_order_decide"\) body\.confirm = c\.e164;/);
    assert.match(src, /if \(c\.decide === "live_switch_decide"\) body\.confirm = word;/);
  });
}

// CodeAnt on #822: while the full number is being read, no other choice can be made, so the lookup can't replace it
test("the popup: Decline and Later wait while the number is read after Approve", () => {
  const src = readFileSync(new URL("../src/admin/ApprovalPopup.jsx", import.meta.url), "utf8");
  assert.match(src, /<Button variant="ghost" disabled=\{opening\} onClick=\{putOffItem\}>Later<\/Button>/);
  assert.match(src, /<Button variant="outline" disabled=\{opening\} onClick=\{\(\) => setConfirm\(\{ approve: false, card \}\)\}>Decline<\/Button>/);
  assert.match(src, /onOpenChange=\{\(open\) => \{ if \(!open && !opening\) putOffItem\(\); \}\}/);
});
test("Today: Decline waits while the number is read after Approve", () => {
  const src = readFileSync(new URL("../src/admin/aiphone/TodayView.jsx", import.meta.url), "utf8");
  assert.match(src, /<button type="button" className="ap-btn ghost" disabled=\{opening\} onClick=\{\(\) => setDialog\(\{ approve: false, card \}\)\}>Decline<\/button>/);
});
