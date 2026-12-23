// The Integrations page never offers an action, nor says "Not set up" or "Not connected", before the status has been read
// (CodeAnt on #976): a new Google leads key replaces the live one, and the server doesn't ask first. The same cases run in
// a real browser in tests/browser/integrations-unknown.cjs.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const page = readFileSync(new URL("../src/BusinessMore.jsx", import.meta.url), "utf8");
const part = (from, to) => page.slice(page.indexOf(`function ${from}`), page.indexOf(`function ${to}`));
const google = part("GoogleLeadsCard(", "IntegrationsPage("), store = part("StoreCard(", "GoogleLeadsCard("), card = part("IntegrationCard(", "StoreCard(");

test("Google leads: no action until the status is read, and a failed read is an error, not an empty status", () => {
  assert.doesNotMatch(google, /status\.data \?\? \{\}/);
  assert.match(google, /const known = Boolean\(status\.data\) && !status\.loading && !status\.error;/);
  assert.match(google, /if \(!known\) return;\s+if \(status\.data\.has_key && !window\.confirm/);
  assert.match(google, /\{known && \(\s*<div className="ba-integration-actions">/);
  assert.match(google, /if \(r\.error\) \{\s+setVersion\(\(v\) => v \+ 1\);/, "an answer that was lost may have made a key: read again");
});

test("the store and the other services: a read that failed is said, never shown as not connected", () => {
  assert.match(store, /if \(row\.error\) throw row\.error;/);
  assert.match(store, /if \(caps\.error\) throw caps\.error;/);
  assert.match(store, /\{canManage && known && !st && \(/);
  assert.match(store, /\{canManage && known && st && /);
  assert.match(card, /canManage && row && !failed && \(/);
  assert.match(page, /failed=\{Boolean\(error\)\}/);
});

// sql/zella_google_lead_key_replace.sql: the server replaces only the key the screen showed. The page works with the
// database before and after that file, and names the key by the status's own text (a JS date would lose its microseconds)
test("a new key names the one it replaces, and a refusal says so in words", () => {
  assert.match(google, /const seen = status\.data\.has_key \? status\.data\.created_at : null;/);
  assert.match(google, /rpc\("zella_google_lead_key_replace", \{ p_business_id: workspace\.id, p_created_at: seen \}\)/);
  assert.match(google, /if \(!seen \|\| r\.error\?\.code === "PGRST202"\) r = await supabase\.rpc\("zella_google_lead_key_create", \{ p_business_id: workspace\.id \}\);/);
  assert.doesNotMatch(google, /new Date\(/);
  assert.match(google, /\/KEY_EXISTS\|KEY_CHANGED\/\.test\(r\.error\.message\)/);
  const sql = readFileSync(new URL("../../sql/zella_google_lead_key_replace.sql", import.meta.url), "utf8");
  for (const code of ["KEY_EXISTS", "KEY_CHANGED"]) assert.match(sql, new RegExp(`raise exception '${code}'`));
});
