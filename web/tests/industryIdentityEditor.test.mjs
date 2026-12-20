// Industry configuration's "Picture" editor (colors removed, D-287): it saves through the database's checked function, offers every
// picture, and the industries list sends each industry's identity.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { ART_KEYS } from "../src/admin/spaces/identity.js";

const src = (p) => readFileSync(new URL(p, import.meta.url), "utf8");
const page = src("../src/admin/industries/IndustryDetail.jsx");
const listPage = src("../src/admin/industries/IndustriesPage.jsx");
const editor = src("../src/admin/spaces/IdentityEditor.jsx");
const edge = src("../supabase/functions/owner-provision-business/index.ts");

test("the editor saves through zella_admin_industry_identity_save, never a direct table write", () => {
  assert.match(editor, /rpc\("zella_admin_industry_identity_save", \{ p_industry_id: [^,]+, p_identity: /);
  assert.doesNotMatch(editor, /from\("industries"\)/);
});

test("the editor offers every picture and previews the card", () => {
  assert.match(editor, /ART_KEYS\.map/);
  assert.match(editor, /<IndustrySpaceCard/);
  assert.equal(ART_KEYS.length, 28);
});

test("owner, 13 Dec 2026 (D-287): industry colors can't be edited any more, only the picture", async () => {
  // no color fields, no contrast readout; the stored colors are sent back as they are, so the database keeps them
  assert.doesNotMatch(editor, /type="color"/);
  assert.doesNotMatch(editor, /contrast/i);
  assert.match(editor, /p_identity: \{ \.\.\.saved, art \}/);
  assert.match(editor, />Picture</);
  assert.doesNotMatch(editor, /Colors and picture/);
  const identity = await import("../src/admin/spaces/identity.js");
  assert.equal(identity.contrastRatio, undefined, "the colour editor's contrast helpers are gone");
  assert.equal(identity.contrastLabel, undefined);
});

test("only admins with platform.configure get Save; the page uses the editor", () => {
  // the Look tab of the UI Kit Industries page (owner, 20 Dec 2026): canEdit is the platform.configure permission
  assert.match(page, /<IdentityEditor[^>]*canEdit=\{canConfigure\}/);
  assert.match(listPage, /const canConfigure = Boolean\(me\?\.permissions\?\.includes\("platform\.configure"\)\);/);
});

test("industries_list sends each industry's identity", () => {
  const list = edge.slice(edge.indexOf("async function industriesList"), edge.indexOf("async function industriesList") + 600);
  assert.match(list, /from\("industries"\)\.select\("id, name, slug, description, is_active, created_at, identity"\)/);
});

test("the editor's key differs from its sibling's, so React never duplicates it", () => {
  const page = readFileSync(new URL("../src/admin/industries/IndustryDetail.jsx", import.meta.url), "utf8");
  const key = (tag) => page.match(new RegExp(`<${tag} key=\\{([^}]*\\})`))?.[1];
  assert.ok(key("IdentityEditor"), "the editor is keyed by industry");
  assert.notEqual(key("IdentityEditor"), key("IndustryRecords"));
});

test("CodeAnt on #812: the picture follows the saved one until the admin picks another, so a refresh never looks like a change", () => {
  const ed = readFileSync(new URL("../src/admin/spaces/IdentityEditor.jsx", import.meta.url), "utf8");
  assert.match(ed, /const \[picked, setPicked\] = useState\(null\);/);
  assert.match(ed, /const art = picked \?\? saved\.art;/);
  assert.match(ed, /const changed = picked !== null && picked !== saved\.art;/);
  assert.match(ed, /onChange=\{\(e\) => setPicked\(e\.target\.value\)\}/);
  // once saved, the editor follows the saved picture again
  assert.match(ed, /onSaved\?\.\(r\?\.identity \?\? draft\);\n      setPicked\(null\);/);
});
