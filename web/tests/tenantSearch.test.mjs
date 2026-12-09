import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { stripTypeScriptTypes } from "node:module";
const source = readFileSync(new URL("../supabase/functions/owner-provision-business/settings.ts", import.meta.url), "utf8");
const toUrl = (src) => "data:text/javascript;base64," + Buffer.from(src).toString("base64");
// settings.ts imports reason_chars.ts (#602): a data: module can't resolve a relative import, so it is inlined the same way
const reasonUrl = toUrl(stripTypeScriptTypes(readFileSync(new URL("../supabase/functions/owner-provision-business/reason_chars.ts", import.meta.url), "utf8")));
const { settingsHandlers } = await import(toUrl(stripTypeScriptTypes(source).replace('"./reason_chars.ts"', JSON.stringify(reasonUrl))));
for (const [label, subscriptions, failed] of [
  ["subscription", { data: [{ business_id: "fake-business", status: "active", plan_id: "fake-plan" }] }, false],
  ["none", { data: [] }, false],
  ["failed", { data: null, error: { message: "unavailable" } }, true],
  ["empty page", { data: [] }, false],
]) test("tenants_search: " + label, async () => {
  const tables = [];
  const admin = { from(table) {
    tables.push(table);
    const response = table === "businesses" ? { data: label === "empty page" ? [] : [{ id: "fake-business" }], count: label === "empty page" ? 0 : 1 }
      : table === "subscriptions" ? subscriptions : { data: [] };
    const query = new Proxy({}, { get: (_, key) => key === "then" ? (resolve) => resolve(response) : () => query });
    return query;
  }};
  const k = { text: (v) => v ?? "", UUID_RE: /^never$/ };
  const result = await settingsHandlers(admin, {}, {}, k).handlers.tenants_search();
  assert.equal(result.subscriptionLookupFailed, failed);
  assert.equal(result.rows.length, label === "empty page" ? 0 : 1);
  if (result.rows.length) assert.equal(Boolean(result.rows[0].subscription), label === "subscription");
  else assert.ok(!tables.includes("subscriptions"));
});
// The Settings page that showed this search (All businesses) was removed on 29 Nov 2026: it repeated the Businesses
// page. The server action is still used (the business picker, phone numbers), so the tests above stay.
