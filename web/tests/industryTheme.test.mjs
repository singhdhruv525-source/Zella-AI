// Industry themes in the CRM (owner, 9 Dec 2026): each business's CRM takes its industry's identity (industries.identity:
// tint, deep, ink, picture; sql/zella_industry_identity.sql), the same one the admin's industry spaces use.
import { test } from "node:test";
import assert from "node:assert/strict";
import { industryTheme } from "../src/industryTheme.js";
import { contrastRatio, DEFAULT_IDENTITY } from "../src/admin/spaces/identity.js";
import { PREVIEW_INDUSTRIES } from "../src/preview/previewIndustries.js";

test("the business's industry identity becomes the CRM's industry theme variables", () => {
  const t = industryTheme({ industry_identity: { tint: "#E3F0F7", deep: "#8BB9D0", ink: "#1F475C", art: "hvac" } });
  assert.deepEqual(t.style, { "--ind-tint": "#E3F0F7", "--ind-deep": "#8BB9D0", "--ind-ink": "#1F475C" });
  assert.equal(t.art, "hvac");
  assert.equal(t.themed, true);
});

test("no identity, or a broken one, falls back to the neutral identity and says so", () => {
  for (const ws of [undefined, {}, { industry_identity: null }, { industry_identity: { tint: "red" } }]) {
    const t = industryTheme(ws);
    assert.equal(t.themed, false);
    assert.equal(t.style["--ind-tint"], DEFAULT_IDENTITY.tint);
    assert.equal(t.art, "generic");
  }
});

test("every preview industry has its seeded identity, ink readable on tint (4.5:1)", () => {
  for (const [slug, p] of Object.entries(PREVIEW_INDUSTRIES)) {
    const t = industryTheme(p.workspace);
    assert.equal(t.themed, true, slug);
    assert.ok(contrastRatio(t.style["--ind-ink"], t.style["--ind-tint"]) >= 4.5, slug);
  }
});
