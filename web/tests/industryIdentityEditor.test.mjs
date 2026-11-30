// Industry configuration's "Colors and picture" editor: it saves through the database's checked function, offers every
// picture, and the industries list sends each industry's identity.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { ART_KEYS } from "../src/admin/spaces/identity.js";

const src = (p) => readFileSync(new URL(p, import.meta.url), "utf8");
const page = src("../src/IndustryConfiguration.jsx");
const editor = src("../src/admin/spaces/IdentityEditor.jsx");
const edge = src("../supabase/functions/owner-provision-business/index.ts");

test("the editor saves through zella_admin_industry_identity_save, never a direct table write", () => {
  assert.match(editor, /rpc\("zella_admin_industry_identity_save", \{ p_industry_id: [^,]+, p_identity: /);
  assert.doesNotMatch(editor, /from\("industries"\)/);
});

test("the editor offers every picture, previews the card and shows contrast", () => {
  assert.match(editor, /ART_KEYS\.map/);
  assert.match(editor, /<IndustrySpaceCard/);
  assert.match(editor, /contrastRatio\(/);
  assert.equal(ART_KEYS.length, 28);
});

test("only admins with platform.configure get Save; the page uses the editor", () => {
  assert.match(page, /<IdentityEditor[^>]*canEdit=\{[^}]*platform\.configure/);
});

test("industries_list sends each industry's identity", () => {
  const list = edge.slice(edge.indexOf("async function industriesList"), edge.indexOf("async function industriesList") + 600);
  assert.match(list, /from\("industries"\)\.select\("id, name, slug, description, is_active, created_at, identity"\)/);
});
