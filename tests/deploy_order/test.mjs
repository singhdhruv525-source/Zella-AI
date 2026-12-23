// scripts/deploy_order.mjs: the pending migrations' order, assembled from docs/admin/deploy-order.d/ (one file per
// pending SQL file). Run: node --test tests/deploy_order/test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import * as require_fs from "node:fs";
import { existsSync, mkdtempSync, writeFileSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { order, parseEntry, assemble } from "../../scripts/deploy_order.mjs";

const REPO = fileURLToPath(new URL("../..", import.meta.url));
const e = (file, after = [], declare = "") => ({ file, name: file.replace(/^\d{12}-/, "").replace(/\.txt$/, ""), after, declare });
const names = (list) => list.map((x) => x.name);

test("files come in name order (the time first) when nothing says otherwise", () => {
  assert.deepEqual(names(order([e("202612090003-c.txt"), e("202612090001-a.txt"), e("202612090002-b.txt")])), ["a", "b", "c"]);
});

test("after: moves a file only as far as it needs, and keeps the rest in name order (stable)", () => {
  const out = order([e("202612090001-a.txt", ["c"]), e("202612090002-b.txt"), e("202612090003-c.txt"), e("202612090004-d.txt")]);
  assert.deepEqual(names(out), ["b", "c", "a", "d"]);
  // chains: a after b after d
  assert.deepEqual(names(order([e("202612090001-a.txt", ["b"]), e("202612090002-b.txt", ["d"]), e("202612090003-c.txt"), e("202612090004-d.txt")])), ["c", "d", "b", "a"]);
});

test("a cycle is an error that names the files", () => {
  assert.throws(() => order([e("202612090001-a.txt", ["b"]), e("202612090002-b.txt", ["a"]), e("202612090003-c.txt")]), /cycle of after: lines among: a, b/);
  assert.throws(() => order([e("202612090001-a.txt", ["a"])]), /names itself/);
});

test("after: an unknown name is an error; an applied one (sql/MANIFEST) is already satisfied", () => {
  assert.throws(() => order([e("202612090001-a.txt", ["nope"])]), /after: nope is neither pending/);
  assert.deepEqual(names(order([e("202612090001-a.txt", ["old"])], new Set(["old"]))), ["a"]);
});

test("a name listed twice, a bad file name and an unknown line are errors", () => {
  assert.throws(() => order([e("202612090001-a.txt"), e("202612090002-a.txt")]), /listed twice/);
  assert.throws(() => parseEntry("a.txt", "sql: sql/a.sql"), /<YYYYMMDDHHMM>-<sql file name>\.txt/);
  assert.throws(() => parseEntry("202612090001-a.txt", "sql: sql/a.sql\nbefore: b"), /unknown line/);
  assert.throws(() => parseEntry("202612090001-a.txt", "sql: sql/b.sql"), /needs the line "sql: sql\/a\.sql"/);
  assert.throws(() => parseEntry("202612090001-a.txt", "sql: sql/a.sql\nskip: x\nkeeps: t; y"), /only one skip: or keeps:/);
});

test("the time in a file name must be a real date and time (CodeAnt on #753: month 13 would sort silently)", () => {
  for (const bad of ["202613090001", "202612320001", "202602300001", "202612092401", "202612090060", "202600090001"]) {
    assert.throws(() => parseEntry(`${bad}-a.txt`, "sql: sql/a.sql"), /not a real date and time/, bad);
  }
  assert.equal(parseEntry("202402292359-a.txt", "sql: sql/a.sql").name, "a");   // 29 Feb in a leap year
});

test("skip: and keeps: come out in the rehearsal's line format", () => {
  const dir = mkdtempSync(join(tmpdir(), "zv-order-"));
  try {
    writeFileSync(join(dir, "202612090001-a.txt"), "# why\nsql: sql/a.sql\nkeeps: t.c; kept on purpose\n");
    writeFileSync(join(dir, "202612090002-b.txt"), "sql: sql/b.sql\nskip: needs data\nafter: a\n");
    assert.deepEqual(assemble(dir, join(dir, "none")), ["a  keeps: t.c; kept on purpose", "b  skip: needs data"]);
  } finally { rmSync(dir, { recursive: true, force: true }); }
});

// The folder replaced docs/admin/deploy-order.txt on 9 Dec 2026 keeping its exact order (fixture: that file's lines).
// Files leave the folder once applied (sql/MANIFEST), and new ones join it, so every file of the old list that is still
// pending keeps its place relative to the others, with its line unchanged unless it only gained a skip: or keeps:
// declaration (main's #729 marked zella_callback_customer_backfill "skip: never apply", D-257).
test("the repository's folder keeps the old deploy-order.txt order for every file still pending", () => {
  const out = execFileSync("node", [join(REPO, "scripts/deploy_order.mjs")], { encoding: "utf8" }).trim().split("\n");
  const old = readFileSync(new URL("./fixtures/deploy-order-2026-12-09.txt", import.meta.url), "utf8").trim().split("\n");
  const name = (l) => l.split(/\s+/)[0];
  const outNames = out.map(name);
  const oldNames = old.map(name);
  const still = oldNames.filter((n) => outNames.includes(n));
  assert.deepEqual(outNames.filter((n) => oldNames.includes(n)), still, "same relative order");
  for (const l of old) {
    const now = out.find((o) => name(o) === name(l));
    if (now === undefined || now === l) continue;
    assert.equal(l, name(l), `${name(l)}: only a line without a declaration may change`);
    assert.match(now, new RegExp(`^${name(l)}\\s+(skip|keeps): \\S`), `${name(l)}: changed only by gaining skip: or keeps:`);
  }
  const gone = oldNames.filter((n) => !outNames.includes(n));
  const manifest = readFileSync(join(REPO, "sql/MANIFEST"), "utf8");
  // a file the owner retired leaves the order without being applied; each is named here with its reason, and must be gone
  // from sql/ (so it can't be applied by mistake). Every other file that left the order is in sql/MANIFEST (applied).
  const RETIRED = {
    // superseded by production's zella_staff_invite_resend (D-199); owner, 15 Dec 2026 (deploy queue repair, #838)
    zella_invitation_resend_authorization: "sql/zella_invitation_resend_authorization.sql",
  };
  // every retired file, whether or not it is still in the old fixture's list: never back in the order, never applied,
  // and gone from sql/ (restoring the order entry with the file is refused too; CodeAnt on #841)
  for (const [n, file] of Object.entries(RETIRED)) {
    assert.equal(outNames.includes(n), false, `${n} is retired but back in the deploy order`);
    assert.equal(existsSync(join(REPO, file)), false, `${n} is retired but ${file} is still there`);
    assert.doesNotMatch(manifest, new RegExp(`^${n}\\b`, "m"), `${n} is retired but listed as applied`);
  }
  for (const n of gone) {
    if (n in RETIRED) continue;
    assert.match(manifest, new RegExp(`^${n}\\b`, "m"), `${n} left the order without being applied`);
  }
});

// the order check on the folder layout, as tests/release_rehearsal/run.sh's order step does before any database:
// pending = sql/*.sql in neither sql/MANIFEST nor docs/admin/before-baseline.txt; each listed once, each with its rollback
test("the repository's order lists every pending migration exactly once, each with its rollback, nothing applied", () => {
  const { readdirSync, existsSync } = require_fs;
  const list = (f) => readFileSync(join(REPO, f), "utf8").split("\n").map((l) => l.replace(/#.*/, "").trim().split(/\s+/)[0]).filter(Boolean);
  const applied = new Set([...list("sql/MANIFEST"), ...list("docs/admin/before-baseline.txt")]);
  const pending = readdirSync(join(REPO, "sql")).filter((f) => f.endsWith(".sql")).map((f) => f.slice(0, -4)).filter((n) => !applied.has(n)).sort();
  const listed = assemble(join(REPO, "docs/admin/deploy-order.d"), join(REPO, "sql/MANIFEST")).map((l) => l.split(/\s+/)[0]);
  // main's gap of 9 Dec 2026 (zella_contact_key, zella_sms_stop_line, zella_merge_ledger, zella_form_lead_match) closed
  // with #729: the first two are in sql/MANIFEST, the other two are listed. No gap is accepted now
  assert.deepEqual(pending.filter((n) => !listed.includes(n)), [], "pending but not listed");
  assert.deepEqual(listed.filter((n) => !pending.includes(n)), [], "listed but not pending (applied, before the baseline or unknown)");
  assert.equal(new Set(listed).size, listed.length, "each once");
  for (const n of listed) assert.ok(existsSync(join(REPO, `sql/rollback/${n}_rollback.sql`)), `${n} has its rollback`);
});
