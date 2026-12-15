import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

// Owner, 15 Dec 2026 ("Do it as recommended"): a second main number for a business that has one is bought only as a
// replacement, with a reason of 5 to 300 characters. The Numbers page's buy dialog offers "Replace this business's
// number" once a business is chosen, with a reason box, and sends both.
const src = readFileSync(new URL("../src/admin/ProviderOrders.jsx", import.meta.url), "utf8");

test("the replacement fields: only for a purchase for a business, with a reason of 5 to 300 characters", async () => {
  const { replacementFields, REPLACEMENT_REASON_WORDS } = await import("../src/admin/numberOrders.js");
  const biz = "b1000000-0000-4000-8000-000000000001";
  assert.deepEqual(replacementFields({ businessId: biz, replace: false, replaceReason: "x" }, true), {});
  assert.deepEqual(replacementFields({ businessId: biz, replace: true, replaceReason: "  Spam calls  " }, true), { replacement: true, replacementReason: "Spam calls" });
  // not for a release, nor without a business
  assert.deepEqual(replacementFields({ businessId: biz, replace: true, replaceReason: "Spam calls" }, false), {});
  assert.deepEqual(replacementFields({ businessId: "", replace: true, replaceReason: "Spam calls" }, true), {});
  // a reason too short or too long is refused before anything is sent
  assert.throws(() => replacementFields({ businessId: biz, replace: true, replaceReason: " Old " }, true), { message: REPLACEMENT_REASON_WORDS });
  assert.throws(() => replacementFields({ businessId: biz, replace: true, replaceReason: "x".repeat(301) }, true), { message: REPLACEMENT_REASON_WORDS });
  assert.equal(REPLACEMENT_REASON_WORDS, "Say why the business's number is being replaced, in 5 to 300 characters.");
});

test("the buy dialog offers the replacement once a business is chosen, and sends it", () => {
  assert.match(src, /\{buy && f\.businessId && \(/);
  assert.match(src, /<input type="checkbox" checked=\{f\.replace\} onChange=\{\(e\) => setF\(\{ \.\.\.f, replace: e\.target\.checked \}\)\} \/> Replace this business's number/);
  assert.match(src, /\{f\.replace && <label className="owner-field"><span>Why it is replaced<\/span><textarea value=\{f\.replaceReason\} onChange=\{set\("replaceReason"\)\} maxLength=\{300\}/);
  assert.match(src, /const replacing = replacementFields\(f, buy\);/);
  assert.match(src, /key: dialog\.key, \.\.\.replacing \}\);/);
});

// CodeAnt on #832 (numberOrders.js ~60): the database counts characters (char_length), not UTF-16 units, so the screen
// does too: three emoji are three characters and refused, five are allowed
test("the replacement reason is counted in characters, as the database counts them", async () => {
  const { replacementFields } = await import("../src/admin/numberOrders.js");
  const f = (replaceReason) => replacementFields({ businessId: "b", replace: true, replaceReason }, true);
  assert.throws(() => f("😀😀😀"));
  assert.deepEqual(f("😀😀😀😀😀"), { replacement: true, replacementReason: "😀😀😀😀😀" });
  assert.throws(() => f("😀".repeat(301)));
  assert.deepEqual(f("😀".repeat(300)).replacement, true);
});
