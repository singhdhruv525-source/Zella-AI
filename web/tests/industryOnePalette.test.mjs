// Industries share the Zella Voice palette (owner, 13 Dec 2026: "no more colors for industries", D-283). Screens draw
// an industry with displayIdentity: the palette's quiet fill, hairline and text, plus the industry's own icon. The
// stored colours (sql/zella_industry_identity.sql) are kept as data; only the colour editor reads them.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { displayIdentity } from "../src/admin/spaces/identity.js";

test("every industry is drawn in the same palette, with its own icon", () => {
  const dental = displayIdentity({ identity: { tint: "#E3F7F2", deep: "#8BD0BF", ink: "#1F5C4C", art: "dental" } });
  const plumbing = displayIdentity({ identity: { tint: "#E3EDF7", deep: "#8BADD0", ink: "#1F3D5C", art: "plumbing" } });
  assert.deepEqual({ ...dental, art: null }, { ...plumbing, art: null });
  assert.equal(dental.art, "dental");
  assert.equal(plumbing.art, "plumbing");
  for (const v of [dental.tint, dental.deep, dental.ink]) assert.match(v, /^var\(--zella-/);
  assert.equal(displayIdentity(null).art, "generic");
});

test("no screen draws an industry's own colours", () => {
  const files = ["admin/VerificationDesk.jsx", "admin/spaces/BusinessPreview.jsx", "admin/spaces/IndustryFilterChips.jsx",
    "admin/spaces/IndustryBadge.jsx", "admin/spaces/IndustryArt.jsx", "admin/spaces/IndustrySpaceCard.jsx", "wizard/BusinessStep.jsx",
    "BusinessesPage.jsx", "IndustryConfiguration.jsx", "CreateBusinessWizard.jsx", "BusinessDetails.jsx"];
  for (const f of files) assert.doesNotMatch(readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8"), /\bidentityOf\(/, f);
});

test("CodeAnt on #801: drawing an identity that is already drawn keeps its icon", () => {
  // BusinessDetails, BusinessPreview, IndustrySpaceCard, BusinessesPage, VerificationDesk and the wizard pass
  // displayIdentity(...) to IndustryArt and IndustryBadge, which call displayIdentity again on what they are given
  const shown = displayIdentity({ identity: { tint: "#E3F7F2", deep: "#8BD0BF", ink: "#1F5C4C", art: "dental" } });
  assert.deepEqual(displayIdentity({ identity: shown }), shown);
  // a stored identity is still checked whole: valid picture, broken colours, generic
  assert.equal(displayIdentity({ identity: { tint: "red", deep: "#8BD0BF", ink: "#1F5C4C", art: "dental" } }).art, "generic");
  // an unknown picture in the palette colours is still generic
  assert.equal(displayIdentity({ identity: { ...shown, art: "rocket" } }).art, "generic");
});
