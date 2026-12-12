// Industry identity in the web app (src/admin/spaces/identity.js) against the database's one definition
// (sql/zella_industry_identity.sql).
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { ART_KEYS, DEFAULT_IDENTITY, contrastLabel, contrastRatio, identityOf } from "../src/admin/spaces/identity.js";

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

test("contrast matches zella_contrast_ratio (WCAG 2.2)", () => {
  const two = (n) => Math.round(n * 100) / 100;
  assert.equal(two(contrastRatio("#000000", "#FFFFFF")), 21);
  assert.equal(two(contrastRatio("#777777", "#FFFFFF")), 4.48);
  assert.equal(two(contrastRatio("#FFFFFF", "#777777")), 4.48);
});

test("contrast is checked unrounded and never shown as passing when it fails", () => {
  // 4.496:1 is under 4.5:1: rounding it to 4.50 first would let unreadable text through (WCAG, zella_contrast_ratio)
  assert.ok(contrastRatio("#767776", "#FFFFFF") < 4.5);
  assert.equal(contrastLabel(contrastRatio("#767776", "#FFFFFF")), "4.49");
  assert.equal(contrastLabel(21), "21.00");
  assert.equal(contrastLabel(contrastRatio("#767676", "#FFFFFF")), "4.54");
  assert.doesNotMatch(sql, /select round\(\(\(max\(y\)/, "the database doesn't round before the check");
});

test("the pictures are exactly the database's list", () => {
  const list = sql.match(/p_identity ->> 'art' = any \(array\[([^\]]+)\]\)/);
  assert.ok(list, "the list is in zella_industry_identity_valid");
  assert.deepEqual([...ART_KEYS].sort(), list[1].split(",").map((s) => s.trim().replace(/'/g, "")).sort());
  assert.equal(ART_KEYS.length, 28);
});

test("the admin redesign's deploy step applies the identity migration before the edge functions that read industries.identity", () => {
  // docs/admin/deploy-steps/ (one file per change; DEPLOY_ORDER.md keeps the intro): the admin redesign's own step
  const dir = new URL("../../docs/admin/deploy-steps/", import.meta.url);
  const file = readdirSync(dir).find((f) => /^\d{12}-admin-redesign\.md$/.test(f));
  const doc = readFileSync(new URL(file, dir), "utf8");
  const migration = doc.indexOf("Apply `sql/zella_industry_identity.sql`");
  const edge = doc.indexOf("Deploy `owner-provision-business`");
  assert.ok(migration > 0 && edge > migration, "identity migration first, then the edge function");
  assert.ok(doc.indexOf("Deploy the web app") > edge, "web app last");
});
