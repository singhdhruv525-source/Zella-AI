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
  assert.match(src, /catch \(e\) \{ setSearching\(areaNow\.current === asked \? searchFailedWords\(e\) : ""\); \}/);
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

// Owner, 14 Dec 2026: the overview is read for this business only, so its open purchase never drops out behind 50 newer
// orders of other businesses and "Pick a free number and ask" isn't offered again (sql/zella_number_orders_per_business.sql)
test("the panel reads the number orders of its own business only", () => {
  assert.match(src, /callOwnerFunction\("provider_overview", \{ businessId \}\)/);
  assert.doesNotMatch(src, /callOwnerFunction\("provider_overview"\)/);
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
  // until known: checking, or the read failed (the next test: shown whatever the order says)
  assert.equal((src.match(/p\.canAsk && !nums\.known && <p className="op-muted" role="status">Checking this business's numbers…<\/p>/g) ?? []).length, 2);
  assert.match(src, /This business's numbers couldn't be read, so its number can't be confirmed here and no new one is offered\. Nothing was asked\./);
});

// CodeAnt on #832: a failed read of the business's numbers is shown with Try again whatever the order says: with an open
// or bought purchase (no request offered) too, where the bought step can't be confirmed without them
test("a failed numbers read is always shown with Try again, not only when a number could be asked for", () => {
  assert.doesNotMatch(src, /\{p\.canAsk && !nums\.known && \(nums\.failed/);
  assert.equal((src.match(/\{nums\.failed\s*\? <p className="op-error" role="alert">This business's numbers couldn't be read/g) ?? []).length, 2);
  assert.equal((src.match(/: p\.canAsk && !nums\.known && <p className="op-muted" role="status">Checking this business's numbers…<\/p>\}/g) ?? []).length, 2);
  assert.match(src, /This business's numbers couldn't be read, so its number can't be confirmed here and no new one is offered\. Nothing was asked\. <button type="button" className="owner-secondary-button" onClick=\{reload\}>Try again<\/button>/);
});

// CodeAnt on #832: a failed search never shows the provider's own text (the server passes Telnyx's details on a 502);
// only our own refusals (4xx: the area code, ordering off, not connected) keep their words
test("a failed number search is worded by the product, never the provider", async () => {
  const { searchFailedWords } = await import("../src/admin/numberOrders.js");
  const words = "Numbers couldn't be searched right now. Try again, or try another area code.";
  assert.equal(searchFailedWords(Object.assign(new Error("Telnyx refused the search (422: raw detail from Telnyx)"), { status: 502 })), words);
  assert.equal(searchFailedWords(Object.assign(new Error("Telnyx didn't answer (TypeError)"), { status: 502 })), words);
  assert.equal(searchFailedWords(Object.assign(new Error("boom"), { status: 500 })), words);
  assert.equal(searchFailedWords(new Error("anything without a status")), words);
  assert.equal(searchFailedWords(null), words);
  assert.equal(searchFailedWords(Object.assign(new Error("Enter a three digit US area code, like 415."), { status: 400 })), "Enter a three digit US area code, like 415.");
  assert.equal(searchFailedWords(Object.assign(new Error("Buying numbers is switched off."), { status: 409 })), "Buying numbers is switched off.");
  assert.equal(searchFailedWords(Object.assign(new Error(""), { status: 409 })), words);
  assert.match(src, /catch \(e\) \{ setSearching\(areaNow\.current === asked \? searchFailedWords\(e\) : ""\); \}/);
});

// CodeAnt on #832: the Phone tab showed the number panel only when business_detail's numbers were available, so a
// failed numbers read hid ordering and the panel's own read and Try again. The panel always shows on the tab; it gets the
// tab's numbers when they were read, and otherwise reads them itself (checking, or the read failed with Try again)
test("the Phone tab always shows the number panel, and lets it read the numbers when the tab has none", () => {
  const tab = readFileSync(new URL("../src/business/PhoneTab.jsx", import.meta.url), "utf8");
  // the kit layout (#816) draws it as a Section, not a Card
  assert.doesNotMatch(tab, /\{data\.numbers\?\.available && \(\s*<(Card|Section) title="Zella Voice number"/);
  assert.match(tab, /<Section title="Zella Voice number"/);
  assert.match(tab, /numbers=\{data\.numbers\?\.available && Array\.isArray\(data\.numbers\.rows\) \? data\.numbers\.rows : undefined\}/);
  // the panel reads them itself only when none are given
  assert.match(src, /if \(!businessId \|\| numbers !== undefined\) return undefined;/);
});

// CodeAnt on #832: the panel's and the forwarding guide's styles use the design tokens (web/src/styles/tokens.css,
// docs/DESIGN_SYSTEM.md), never a literal font size or spacing
test("the number panel's styles use the typography and spacing tokens", () => {
  const css = readFileSync(new URL("../src/wizard/NumberOrderPanel.css", import.meta.url), "utf8");
  assert.doesNotMatch(css, /font-size:\s*\d/);
  const fwd = css.split("\n").filter((l) => l.startsWith(".fwd")).join("\n");
  assert.doesNotMatch(fwd, /\b(gap|padding-left|padding|min-height):\s*\d+px/);
  assert.match(css, /\.fwd-steps > li > span \{ color: var\(--text-secondary\); font-size: var\(--zella-text-base\); \}/);
  assert.match(css, /\.fwd-code code \{[^}]*font-size: var\(--zella-text-md\)/);
});

// CodeAnt on #837 (NumberOrderPanel ~131): finishing setup doesn't need the Zella Voice number (finishBlockers and the
// server's finish check need the fallback number, not this one), so the panel never says it does
test("the panel says going live waits for the number, not finishing setup", () => {
  assert.doesNotMatch(src, /Finishing setup waits for the Zella Voice number/);
  assert.match(src, /Setup can be finished meanwhile; going live waits for the Zella Voice number\. Steps 2 to 4 come with the forwarding check\./);
});
