// The development preview (/app/preview?industry=<slug>) shows a sample workspace per industry, so every screen can be
// checked in dental, HVAC, restaurant and salon without a database.
import { test } from "node:test";
import assert from "node:assert/strict";
import { PREVIEW_INDUSTRIES, previewFor } from "../src/preview/previewIndustries.js";

const on = (p, key) => Boolean(p.nav.capabilities?.[key]?.enabled);

test("five industries, each with its own words and capabilities", () => {
  // legal added for CRM batch 1, so a fifth family (advisory) can be looked at
  assert.deepEqual(Object.keys(PREVIEW_INDUSTRIES).sort(), ["beauty-salon", "dental", "hvac", "legal", "restaurant"]);
  assert.equal(previewFor("legal").workspace.terminology.bookings, "Consultations");
  assert.equal(on(previewFor("legal"), "scheduling"), true);
  assert.equal(on(previewFor("legal"), "checkins"), false);
  assert.equal(previewFor("hvac").workspace.terminology.customer, "Customer");
  assert.equal(previewFor("dental").workspace.terminology.customer, "Patient");
  assert.equal(previewFor("beauty-salon").workspace.terminology.customers, "Clients");
  assert.equal(on(previewFor("hvac"), "dispatch"), true);
  assert.equal(on(previewFor("restaurant"), "tables"), true);
  assert.equal(on(previewFor("dental"), "tables"), false);
  assert.equal(on(previewFor("dental"), "dispatch"), false);
});

test("words are in sentence case and US spelling", () => {
  for (const [slug, p] of Object.entries(PREVIEW_INDUSTRIES)) {
    for (const [key, word] of Object.entries(p.workspace.terminology)) {
      assert.doesNotMatch(word, /\b[a-z]+ [A-Z][a-z]/, `${slug}.${key} "${word}"`);
      assert.doesNotMatch(word, /^[A-Z][a-z]+ [A-Z][a-z]/, `${slug}.${key} "${word}" is title case`);
      assert.doesNotMatch(word, /Enquir|Colour|Enrolment/, `${slug}.${key} "${word}"`);
    }
  }
});

test("an unknown or missing industry falls back to dental", () => {
  assert.deepEqual(previewFor("nope"), previewFor("dental"));
  assert.deepEqual(previewFor(undefined), previewFor("dental"));
});

test("the samples are marked pure, so the production build drops them (sample names never ship)", async () => {
  const { readFileSync } = await import("node:fs");
  const src = readFileSync(new URL("../src/preview/previewIndustries.js", import.meta.url), "utf8");
  const calls = src.match(/:\s*(\/\* @__PURE__ \*\/ )?sample\(\{/g) ?? [];
  assert.equal(calls.length, 5);
  for (const c of calls) assert.match(c, /@__PURE__/, `unmarked sample call: ${c}`);
});
