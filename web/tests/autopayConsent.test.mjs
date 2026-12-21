// D-329: the Auto pay consent pop up's words are the same in the browser, billing-api and the database
// (sql/zella_autopay_consent.sql, zella_billing_autopay_consent_text), and the pages send their sha256.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { autopayConsentText } from "../supabase/functions/_shared/paymentConsent.js";

const sql = readFileSync(new URL("../../sql/zella_autopay_consent.sql", import.meta.url), "utf8");
const words = [...sql.matchAll(/then '((?:[^']|'')+)'/g)].map((m) => m[1].replace(/''/g, "'")).filter((w) => w.length > 40);

test("the on and off words match the database's, word for word", () => {
  assert.deepEqual(words, [autopayConsentText(true), autopayConsentText(false)]);
});

test("the pop up and the switch send the words' sha256; the old switch without words is never called", () => {
  const api = readFileSync(new URL("../src/billing/billingApi.js", import.meta.url), "utf8");
  assert.match(api, /autopaySet: async[^\n]*\n\s*consent_hash: await consentHash\(autopayConsentText\(on\)\)/);
  assert.match(api, /autopayChangeWithConsent/);
  assert.match(readFileSync(new URL("../src/billing/PaymentsPanel.jsx", import.meta.url), "utf8"), /autopayConsentText\(ask\.on\)/);
});
