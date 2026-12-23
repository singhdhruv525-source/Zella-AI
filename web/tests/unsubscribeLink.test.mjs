// The unsubscribe page and links that are too old (owner decision D-362): sql/zella_unsubscribe_link_expiry.sql answers
// { ok: false, reason: "expired" }, and the page must never look as if it worked.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { afterLookup, afterSave, unsubscribeCode } from "../src/unsubscribeLink.js";

const page = readFileSync(new URL("../src/Unsubscribe.jsx", import.meta.url), "utf8");
const sql = readFileSync(new URL("../../sql/zella_unsubscribe_link_expiry.sql", import.meta.url), "utf8");
const expired = { data: { ok: false, reason: "expired" } };

test("links of 64 characters open, and the older ones of 32; a cut one doesn't", () => {
  const long = "a".repeat(64), short = "B".repeat(32);
  assert.equal(unsubscribeCode(`/u/${long}`), long);
  assert.equal(unsubscribeCode(`/u/${short}/`), short);
  for (const p of [`/u/${long.slice(1)}`, `/u/${long}a`, "/u/", "/u/abc", `/r/${long}`, `/u/${long}/x`, null]) assert.equal(unsubscribeCode(p), "");
});

test("a link that is too old says so, when opened and when Unsubscribe is pressed", () => {
  assert.equal(afterLookup(expired), "expired");
  assert.equal(afterSave(expired), "expired");
  assert.equal(sql.match(/'reason', 'expired'\)/g).length, 2);
});

test("only the server's yes shows You're unsubscribed", () => {
  assert.equal(afterSave({ data: { ok: true } }), "done");
  for (const r of [expired, { data: { ok: false } }, { data: null }, { error: {} }, { data: { ok: true }, error: {} }, {}]) assert.notEqual(afterSave(r), "done");
  assert.equal(page.match(/You're unsubscribed/g).length, 1);
});

test("the other answers stay as they were", () => {
  assert.equal(afterLookup({ data: { ok: true, business: "x" } }), "ready");
  assert.equal(afterLookup({ data: { ok: false, reason: "busy" } }), "busy");
  assert.equal(afterLookup({ data: { ok: false } }), "invalid");
  assert.equal(afterLookup({ error: {} }), "unreachable");
  assert.equal(afterSave({ error: {} }), "error");
});

test("the too old message gives two ways forward, claims nothing and names nobody", () => {
  const words = page.split("\n").find((l) => l.includes('state === "expired"'));
  assert.match(words, /This link is too old/);
  assert.match(words, /nothing was changed/);
  assert.match(words, /unsubscribe link in a newer email, or contact the business/);
  assert.doesNotMatch(words, /\{business|You're unsubscribed|<button|[–—]|customer/);
  assert.match(page, /if \(next === "expired"\) setBusiness\(""\)/);
});

// CodeAnt on #974: the pressed button goes away with the answer, so each answer is announced and its heading takes the focus
test("every answer is announced and its heading can take the focus", () => {
  assert.match(page, /<section className="cp-card" aria-live="polite">/);
  for (const st of ["invalid", "expired", "unreachable", "busy", "error", "done"]) {
    assert.match(page.split("\n").find((l) => l.includes(`state === "${st}"`)), /<h1 ref=\{heading\} tabIndex=\{-1\}>/, st);
  }
  assert.match(page, /if \(state !== "ready" && state !== "working"\) heading\.current\?\.focus\(\);/);
});
