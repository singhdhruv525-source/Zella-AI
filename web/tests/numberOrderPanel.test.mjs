import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = readFileSync(new URL("../src/wizard/NumberOrderPanel.jsx", import.meta.url), "utf8");

// CodeAnt on #821: after an ask, the old overview still says a number can be asked while the reread runs
test("the picker is hidden while the business's number is being read again", () => {
  assert.match(src, /\{askable && !blocked && !load\.loading && (canOrder && )?\(/);
});

// CodeAnt on #821: a search reply for an earlier area code never shows under a newer one
test("search results belong to the area code they were searched for", () => {
  assert.match(src, /const asked = area;/);
  assert.match(src, /if \(areaNow\.current !== asked\) \{ setSearching\(""\); return; \}/);
  assert.match(src, /catch \(e\) \{ setSearching\(areaNow\.current === asked \? e\.message : ""\); \}/);
  assert.match(src, /setFound\(\{ area: asked, rows: r\.rows \}\)/);
  assert.match(src, /const shown = found && found\.area === area \? found\.rows : null;/);
  assert.doesNotMatch(src, /found\?\.length|found\.map/);
  assert.match(src, /callOwnerFunction\("number_order_request", \{ kind: "purchase", e164: pick,/);
  assert.match(src, /shown\?\.length > 0 && \(\s*<>/);
});

// CodeAnt on #829: number_search and number_order_request need telephony.manage (providers.ts), which setup's own
// permission doesn't imply; without it the picker isn't offered and the panel says who can ask
test("the picker is offered only to an admin who can order numbers, and says so otherwise", () => {
  assert.match(src, /callOwnerFunction\("me_admin"\)\.then\(\(m\) => \{ if \(!off\) setCanOrder\(isPlatformOwner\(m\) \|\| Boolean\(m\?\.permissions\?\.includes\("telephony\.manage"\)\)\); \}/);
  assert.match(src, /\{askable && !blocked && !load\.loading && canOrder && \(/);
  assert.match(src, /\{askable && !blocked && canOrder === false && \(/);
  assert.match(src, /An admin who can manage phone numbers asks for the number here\./);
});

// CodeAnt on #829: in setup (no numbers given), the panel reads the business's numbers itself, so a number assigned by
// hand is seen and no second one is asked for
test("without numbers given, the panel reads the business's own numbers", () => {
  assert.match(src, /callOwnerFunction\("business_detail", \{ businessId \}\)/);
  assert.match(src, /setReadNumbers\(d\?\.numbers\?\.available && Array\.isArray\(d\.numbers\.rows\) \? \{ at, rows: d\.numbers\.rows \}/);
  assert.match(src, /businessNumberProgress\(\{ businessId, orders: o\?\.orders, numbers: nums\.rows \}\)/);
});

// CodeAnt on #832: in setup the business's numbers are read by business_detail, which can finish after the order read or
// fail. Until that read has succeeded for this business (and this reread), no number is known, so a main number is
// never offered: the panel says it is checking, or that the read failed with a way to try again
test("until the business's numbers are read, they are not known, and a failed read says so", async () => {
  const { panelNumbers } = await import("../src/admin/numberOrders.js");
  // given by the page (the Phone tab): known as given
  assert.deepEqual(panelNumbers({ given: [], read: null, at: "b:0" }), { known: true, failed: false, rows: [] });
  // not read yet, or a reply for an earlier business or reread: not known, not failed
  assert.deepEqual(panelNumbers({ given: undefined, read: null, at: "b:0" }), { known: false, failed: false, rows: undefined });
  assert.deepEqual(panelNumbers({ given: undefined, read: { at: "b:0", rows: [] }, at: "b:1" }), { known: false, failed: false, rows: undefined });
  assert.deepEqual(panelNumbers({ given: undefined, read: { at: "a:0", failed: true }, at: "b:0" }), { known: false, failed: false, rows: undefined });
  // read for this business and reread: known
  const rows = [{ e164: "+15125550100", status: "active" }];
  assert.deepEqual(panelNumbers({ given: undefined, read: { at: "b:1", rows }, at: "b:1" }), { known: true, failed: false, rows });
  // the read failed (or the numbers weren't available): not known, failed
  assert.deepEqual(panelNumbers({ given: undefined, read: { at: "b:1", failed: true }, at: "b:1" }), { known: false, failed: true, rows: undefined });
  assert.deepEqual(panelNumbers({ given: undefined, read: { at: "b:1", rows: "nope" }, at: "b:1" }), { known: false, failed: true, rows: undefined });
});

test("the panel offers a main number only once the business's numbers are known", () => {
  assert.match(src, /const at = `\$\{businessId\}:\$\{tick\}`;/);
  assert.match(src, /callOwnerFunction\("business_detail", \{ businessId \}\)\.then\(\(d\) => \{ if \(!off\) setReadNumbers\(d\?\.numbers\?\.available && Array\.isArray\(d\.numbers\.rows\) \? \{ at, rows: d\.numbers\.rows \} : \{ at, failed: true \}\); \},\s*\(\) => \{ if \(!off\) setReadNumbers\(\{ at, failed: true \}\); \}\)/);
  assert.match(src, /const nums = panelNumbers\(\{ given: numbers, read: readNumbers, at \}\);/);
  assert.match(src, /const askable = p\.canAsk && nums\.known;/);
  assert.doesNotMatch(src, /\{p\.canAsk && !blocked/);
  assert.equal((src.match(/\{askable && !blocked && !load\.loading && canOrder && \(/g) ?? []).length, 2);
  assert.equal((src.match(/\{p\.canAsk && !nums\.known && \(nums\.failed/g) ?? []).length, 2);
  assert.match(src, /This business's numbers couldn't be read, so no number is offered yet\. Nothing was asked\./);
});

// CodeAnt on #837 (NumberOrderPanel ~131): finishing setup doesn't need the Zella Voice number (finishBlockers and the
// server's finish check need the fallback number, not this one), so the panel never says it does
test("the panel says going live waits for the number, not finishing setup", () => {
  assert.doesNotMatch(src, /Finishing setup waits for the Zella Voice number/);
  assert.match(src, /Setup can be finished meanwhile; going live waits for the Zella Voice number\. Steps 2 to 4 come with the forwarding check\./);
});
