import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = readFileSync(new URL("../src/wizard/NumberOrderPanel.jsx", import.meta.url), "utf8");

// CodeAnt on #821: after an ask, the old overview still says a number can be asked while the reread runs
test("the picker is hidden while the business's number is being read again", () => {
  assert.match(src, /\{p\.canAsk && !blocked && !load\.loading && (canOrder && )?\(/);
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
  assert.match(src, /\{p\.canAsk && !blocked && !load\.loading && canOrder && \(/);
  assert.match(src, /\{p\.canAsk && !blocked && canOrder === false && \(/);
  assert.match(src, /An admin who can manage phone numbers asks for the number here\./);
});

// CodeAnt on #829: in setup (no numbers given), the panel reads the business's numbers itself, so a number assigned by
// hand is seen and no second one is asked for
test("without numbers given, the panel reads the business's own numbers", () => {
  assert.match(src, /callOwnerFunction\("business_detail", \{ businessId \}\)/);
  assert.match(src, /setReadNumbers\(d\?\.numbers\?\.available && Array\.isArray\(d\.numbers\.rows\) \? d\.numbers\.rows : undefined\)/);
  assert.match(src, /businessNumberProgress\(\{ businessId, orders: o\?\.orders, numbers: numbers \?\? readNumbers \}\)/);
});

// Owner, 14 Dec 2026: the overview is read for this business only, so its open purchase never drops out behind 50 newer
// orders of other businesses and "Pick a free number and ask" isn't offered again (sql/zella_number_orders_per_business.sql)
test("the panel reads the number orders of its own business only", () => {
  assert.match(src, /callOwnerFunction\("provider_overview", \{ businessId \}\)/);
  assert.doesNotMatch(src, /callOwnerFunction\("provider_overview"\)/);
});
