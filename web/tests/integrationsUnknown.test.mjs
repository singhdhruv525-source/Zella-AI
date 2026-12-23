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
  assert.match(google, /if \(r\.error\) \{ setVersion\(\(v\) => v \+ 1\); return setProblem/, "an answer that was lost may have made a key: read again");
});

test("the store and the other services: a read that failed is said, never shown as not connected", () => {
  assert.match(store, /if \(row\.error\) throw row\.error;/);
  assert.match(store, /if \(caps\.error\) throw caps\.error;/);
  assert.match(store, /\{canManage && known && !st && \(/);
  assert.match(store, /\{canManage && known && st && /);
  assert.match(card, /canManage && row && !failed && \(/);
  assert.match(page, /failed=\{Boolean\(error\)\}/);
});
