// Staff can't give anyone access to private record details (sql/zella_private_record_access.sql, TEN-9, PRV-3).
// The record screen must say why in plain words, and must not trip the guard on a save that changes nothing.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = (f) => readFileSync(new URL(f, import.meta.url), "utf8");
const shared = src("../src/BusinessShared.jsx");
const records = src("../src/BusinessRecords.jsx");
const sql = src("../../sql/zella_private_record_access.sql");

test("the database's refusal has its own words, checked before the generic access message", () => {
  assert.match(sql, /raise exception 'PRIVATE_ACCESS_GRANT'/);
  const at = shared.indexOf('"PRIVATE_ACCESS_GRANT"');
  assert.ok(at > 0, "explain() handles PRIVATE_ACCESS_GRANT");
  assert.ok(at < shared.indexOf("const code = Object.keys(CODE_MESSAGES)"), "it is matched before the generic codes");
  assert.match(shared, /Only an owner, admin or manager can give someone access to private details\./);
});

test("an unchanged due date is sent back exactly as stored", () => {
  // the input shows minutes only: converting it back would move a due time with seconds, which the guard reads as a
  // new access window for assigned work at a private record
  assert.match(records, /const shownDue = toInputDateTime\(record\?\.due_at, tz\);/);
  assert.match(records, /p_due_at: due === shownDue \? record\?\.due_at \?\? null :/);
});
