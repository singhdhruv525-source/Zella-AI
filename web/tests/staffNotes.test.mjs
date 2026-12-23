// Private staff notes on a business's page (sql/zella_business_staff_notes.sql, NotesCard.jsx). The database rules are
// tested in tests/business_staff_notes/run.sh; these check the page uses them as intended.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = (f) => readFileSync(new URL(f, import.meta.url), "utf8");
const card = src("../src/business/NotesCard.jsx");
const sql = src("../../sql/zella_business_staff_notes.sql");

test("the card calls the three permission checked functions, nothing else", () => {
  const calls = [...card.matchAll(/rpc\("([a-z_]+)"/g)].map((m) => m[1]).sort();
  assert.deepEqual(calls, ["zella_admin_business_note_add", "zella_admin_business_note_remove", "zella_admin_business_notes"]);
  assert.doesNotMatch(card, /from\("business_staff_notes"\)/);
});

test("add only when the server says so; remove only on notes the server marks removable, with a reason", () => {
  assert.match(card, /\{data\?\.canAdd && \(/);
  assert.match(card, /\{n\.canRemove && \(/);
  assert.match(card, /reason=\{\{ min: 3, max: 300 \}\}/);
  assert.match(card, /maxLength=\{MAX\}/);
  assert.match(card, /const MAX = 2000;/);
});

test("before the update is applied the card says so instead of failing", () => {
  assert.match(card, /Staff notes aren't switched on yet\. They appear here once they are\./);
});

test("the database keeps notes and their audit away from the business", () => {
  assert.match(sql, /revoke all on table public\.business_staff_notes from public, anon, authenticated;/);
  assert.doesNotMatch(sql, /create policy/i);
  // audit rows for notes leave business_id empty (members can read their business's audit rows)
  const calls = [...sql.matchAll(/zella_admin_audit\('business\.note_([a-z]+)', 'business_staff_note', [a-z_.]+, ([a-z_.]+),/g)];
  assert.deepEqual(calls.map((m) => m[1]).sort(), ["added", "removed"]);
  for (const m of calls) assert.equal(m[2], "null");
  assert.match(sql, /'length', length\(v_body\)/);
  assert.doesNotMatch(sql, /'body', v_body\)\)/);
});

test("the card is on the Overview tab, right after open alerts", () => {
  assert.match(src("../src/business/OverviewTab.jsx"), /<AlertsCard alerts=\{data\.alerts\} \/>\n\s+<NotesCard businessId=\{businessId\} reloadWith=\{data\} \/>/);
});
