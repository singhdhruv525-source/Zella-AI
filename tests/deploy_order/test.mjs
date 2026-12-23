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

// CodeAnt on PR 951: a step published a workflow that calls a function a later step creates. A workflow is published only
// at or after the step of every pending file that makes or replaces a function it calls, and one that calls a function
// production doesn't have yet is published in some step.
function publishProblems({ order: list, sql, steps, workflows, live }) {
  const at = new Map(), made = new Set();
  list.forEach((name, i) => {
    const text = sql(name);
    const changed = [...text.matchAll(/create (?:or replace )?function public\.(\w+)/gi), ...text.matchAll(/\('public\.(\w+)\([^']*\)',\s*(?:'[0-9a-f]{32}'|null),\s*'[0-9a-f]{32}'/g)].map((m) => m[1]);
    for (const f of changed) { at.set(f, i); if (!live(f)) made.add(f); }
  });
  const problems = [], published = new Set();
  list.forEach((name, i) => {
    for (const sentence of steps(name).replace(/\s+/g, " ").split(/(?<=[.:]) /).filter((x) => /\bpublish\b/i.test(x))) {
      for (const w of workflows.filter((x) => sentence.includes(x.name))) {
        published.add(w.name);
        for (const f of w.calls) if (at.has(f) && at.get(f) > i) problems.push(`${name}: publishes ${w.name} before ${list[at.get(f)]}, which has ${f}`);
      }
    }
    // CodeAnt on PR 968: one step said a workflow waits for an earlier file than the other steps did
    for (const sentence of steps(name).replace(/\s+/g, " ").split(/(?<=[.:]) /)) {
      const m = /^(.*?)\bwaits? for .*?`sql\/(\w+)\.sql`/.exec(sentence);
      if (!m || !list.includes(m[2])) continue;
      for (const w of workflows.filter((x) => m[1].includes(x.name))) {
        for (const f of w.calls) if (at.has(f) && at.get(f) > list.indexOf(m[2])) problems.push(`${name}: says ${w.name} waits for ${m[2]}, but ${list[at.get(f)]} has ${f}`);
      }
    }
  });
  for (const w of workflows) if (!published.has(w.name)) for (const f of w.calls) if (made.has(f)) problems.push(`no step publishes ${w.name}, which calls the new ${f}`);
  return problems;
}
test("a step that publishes a workflow too early, or never, is found", () => {
  const files = { one: "create or replace function public.zella_a() returns void", two: "('public.zella_b(uuid)', '" + "a".repeat(32) + "', '" + "b".repeat(32) + "'" };
  const go = (steps) => publishProblems({ order: ["one", "two"], sql: (n) => files[n], steps: (n) => steps[n] ?? "", live: (f) => f === "zella_b",
    workflows: [{ name: "Text Sender", calls: ["zella_a", "zella_b"] }] });
  assert.deepEqual(go({ one: "3. Publish the Text\n   Sender workflow." }), ["one: publishes Text Sender before two, which has zella_b"]);
  assert.deepEqual(go({ two: "Publish the Text Sender workflow." }), []);
  assert.deepEqual(go({ one: "The Text\n   Sender waits for the step of `sql/one.sql`, which it calls.", two: "Publish the Text Sender workflow." }), ["one: says Text Sender waits for one, but two has zella_b"]);
  assert.deepEqual(go({ one: "The Text Sender waits for the step of `sql/two.sql`.", two: "Publish the Text Sender workflow." }), []);
  assert.deepEqual(go({ one: "Apply the file. The Text Sender waits." }), ["no step publishes Text Sender, which calls the new zella_a"]);
});
// Two files may have the same key (#968 and #978, 23 Dec 2026): each one's steps are those that name its own sql file. When
// none of the key's files does, all of them are read, so a step is never left out.
function stepsOf(name, key, files) {
  const same = files.filter(([f]) => f.startsWith(key)).map(([, text]) => text), own = same.filter((t) => t.includes(`sql/${name}.sql`));
  return (own.length ? own : same).join("\n");
}
test("two files with the same key are not given each other's steps", () => {
  const files = [["202612231100-a.md", "Apply `sql/zella_a.sql`."], ["202612231100-b.md", "Apply `sql/zella_b.sql`. Publish the Text Sender workflow."], ["202612231200-c.md", "Publish it."]];
  assert.equal(stepsOf("zella_a", "202612231100", files), files[0][1]);
  assert.equal(stepsOf("zella_b", "202612231100", files), files[1][1]);
  assert.equal(stepsOf("zella_c", "202612231200", files), files[2][1]);
});
test("no deploy step publishes a workflow before every function it calls is there", () => {
  const { readdirSync } = require_fs, read = (f) => readFileSync(join(REPO, f), "utf8");
  const listed = assemble(join(REPO, "docs/admin/deploy-order.d"), join(REPO, "sql/MANIFEST")).filter((l) => !/ skip: /.test(l)).map((l) => l.split(/\s+/)[0]);
  const keys = new Map(readdirSync(join(REPO, "docs/admin/deploy-order.d")).filter((f) => f.endsWith(".txt")).map((f) => [f.slice(13, -4), f.slice(0, 12)]));
  const stepFiles = readdirSync(join(REPO, "docs/admin/deploy-steps"));
  const schema = read("docs/BACKEND_SCHEMA.md");
  assert.deepEqual(publishProblems({
    order: listed, sql: (n) => read(`sql/${n}.sql`), live: (f) => new RegExp(`\\b${f}\\b`).test(schema),
    steps: (n) => stepsOf(n, keys.get(n), stepFiles.map((f) => [f, read(`docs/admin/deploy-steps/${f}`)])),
    workflows: readdirSync(join(REPO, "n8n/workflows")).map((f) => read(`n8n/workflows/${f}`)).map((t) => ({ name: JSON.parse(t).name.replace("Zella Voice - ", ""), calls: [...new Set(t.match(/\bzella_\w+/g) ?? [])] })),
  }), []);
});
