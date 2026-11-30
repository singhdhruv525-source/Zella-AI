// Industry identity in the web app (src/admin/spaces/identity.js) against the database's one definition
// (sql/zella_industry_identity.sql).
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { ART_KEYS, DEFAULT_IDENTITY, contrastRatio, identityOf } from "../src/admin/spaces/identity.js";

const sql = readFileSync(new URL("../../sql/zella_industry_identity.sql", import.meta.url), "utf8");

test("an industry with no identity, or a broken one, uses the default", () => {
  assert.deepEqual(identityOf(null), DEFAULT_IDENTITY);
  assert.deepEqual(identityOf({}), DEFAULT_IDENTITY);
  assert.deepEqual(identityOf({ identity: { tint: "red" } }), DEFAULT_IDENTITY);
  assert.deepEqual(identityOf({ identity: { tint: "#E3F2EE", deep: "#8CC9B8", ink: "#1F4E42", art: "spaceship" } }), DEFAULT_IDENTITY);
  const ok = { tint: "#E3F2EE", deep: "#8CC9B8", ink: "#1F4E42", art: "dental" };
  assert.deepEqual(identityOf({ identity: ok }), ok);
});

test("the default is the database's default", () => {
  const m = sql.match(/default '(\{"tint":"#[0-9A-F]{6}","deep":"#[0-9A-F]{6}","ink":"#[0-9A-F]{6}","art":"generic"\})'::jsonb;/);
  assert.ok(m, "the column default is in the migration");
  assert.deepEqual(DEFAULT_IDENTITY, JSON.parse(m[1]));
});

test("contrast matches zella_contrast_ratio (WCAG 2.2, 2 places)", () => {
  assert.equal(contrastRatio("#000000", "#FFFFFF"), 21);
  assert.equal(contrastRatio("#777777", "#FFFFFF"), 4.48);
  assert.equal(contrastRatio("#FFFFFF", "#777777"), 4.48);
});

test("the pictures are exactly the database's list", () => {
  const list = sql.match(/p_identity ->> 'art' = any \(array\[([^\]]+)\]\)/);
  assert.ok(list, "the list is in zella_industry_identity_valid");
  assert.deepEqual([...ART_KEYS].sort(), list[1].split(",").map((s) => s.trim().replace(/'/g, "")).sort());
  assert.equal(ART_KEYS.length, 28);
});
