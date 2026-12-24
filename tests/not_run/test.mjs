// The unrun script check (find.mjs): what counts as run, what it must name, and that the repository has none left. Runs with the lint
// (web/package.json); no database.
import { test } from "node:test";
import assert from "node:assert/strict";
import { reached, check, list, repo } from "./find.mjs";

const run = (body, more = {}) => ({ "tests/a/run.sh": body, "tests/a/x.sh": "", ...more });
const says = (files, listed = "") => check(files, ["tests/a/run.sh"], list(listed));

test("a script is run when code names it: beside it by name, elsewhere with its folder, through another script, or in a loop", () => {
  for (const s of ['"$HERE/x.sh"', ". ./x.sh", "bash x.sh 1", '"$REPO/tests/a/x.sh"', 'for t in "$HERE"/*.sh; do "$t"; done']) assert.deepEqual(says(run(s)), [], s);
  assert.deepEqual(says(run('"$HERE/../b/y.sh"', { "tests/b/y.sh": '"$HERE/../a/x.sh"' })), []);
});
test("a comment, a longer name or the same name in another folder doesn't run it", () => {
  for (const s of ["# x.sh", "true   # then x.sh", '"$HERE/run_x.sh"', '"$HERE/../b/x.sh"', "x.sh.txt"]) assert.deepEqual(says(run(s)), ["tests/a/x.sh: nothing runs it"], s);
});
test("a listed script is known, and so is what it runs", () => {
  assert.deepEqual(says(run("", { "tests/a/x.sh": "./z.sh", "tests/a/z.sh": "" }), "db ;; tests/a/x.sh ;; load"), []);
});
test("a folder a person runs covers its scripts, never its tests", () => {
  const f = { "tests/a/run.sh": "", "tests/p/j.cjs": "", "tests/p/j.test.cjs": "", "tests/p/k_test.sh": "" };
  assert.deepEqual(says(f, "hand ;; tests/p/ ;; a browser"), ["tests/p/j.test.cjs: nothing runs it", "tests/p/k_test.sh: nothing runs it"]);
});
test("a stale or unexplained line is named", () => {
  assert.match(says(run('"$HERE/x.sh"'), "db ;; tests/a/x.sh ;; load")[0], /run by a suite now/);
  assert.match(says(run('"$HERE/x.sh"'), "db ;; tests/a/gone.sh ;; load")[0], /not there/);
  assert.match(says(run(""), "db ;; tests/a/x.sh")[0], /and why/);
});
test("every test script of the repository is run by a suite or listed", () => {
  const r = repo(); assert.ok(r.roots.length > 300, String(r.roots.length)); assert.ok(reached(r.files, r.roots).size > r.roots.length);
  assert.deepEqual(check(r.files, r.roots, r.listed), []);
});
