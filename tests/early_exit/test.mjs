// The early exit check (find.mjs): what it must find, what it must leave, that it reads every script to its end, and that the repository has
// none left. Runs with the lint (web/package.json); no database.
import { test } from "node:test";
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { find, check, exceptions, scripts, readRepo, repoExceptions } from "./find.mjs";

const rules = (s, pre = "set -uo pipefail\n") => find(pre + s + "\n").map((h) => h.rule).join("");

test("a pipe into grep -q is found wherever it stands", () => {
  for (const s of ['echo "$o" | grep -q x && ok', "printf '%s\\n' \"${F[@]}\" | grep -Fqx -- \"$U\"", 'if ! psql -c "select 1" | grep -qE "a|b"; then :; fi', "a | grep --quiet x", "a | grep -A 2 -q x", "a |\n  grep -q x", "a | b | egrep -q x",
    'x="$(a | grep -q y && echo 1)"', "f() { a | grep -q x; }", "( a | grep -q x )", "case $x in y) a | grep -q x;; esac", "a | LC_ALL=C grep -q x", "a |& grep -q x", "[ -n \"$x\" ] || { a | grep -q x; }"])
    assert.equal(rules(s), "1", s);
});
test("a script without pipefail of its own is read too: one that has it may source it", () => assert.equal(rules("a | grep -q x", ""), "1"));
test("another early reader is found where its result is used", () => {
  for (const s of ["a | head -1 && ok", "a | grep -m1 x || echo none", "if a | grep -m 1 x; then :; fi", "x=$(a | head -1) || exit 1", "while a | sed 1q; do :; done", "a | sed -n '/x/{p;q}' || b", "a | awk '{print; exit}' && b", "! a | head -1",
    'echo "$(a | grep -m1 x || echo none)"', "{ a | head -1; } || b"]) assert.equal(rules(s), "2", s);
  assert.equal(rules("x=$(a | head -1)", "set -euo pipefail\n"), "2", "an assignment under set -e");
  assert.equal(rules("a | head -1", "set -euo pipefail\n"), "2", "a command under set -e");
});
test("what is safe is left alone", () => {
  for (const s of ['grep -q x <<< "$o" && ok', "grep -q x file || exit 1", "a | head -1", "x=$(a | head -1); b && c", 'bad "msg: $(a | grep -m1 ERROR)" || c', "a | grep x && b", "a | tail -1 && b", "a || grep -q x f", "# a | grep -q x", "echo 'a | grep -q x'",
    'echo "a | grep -q x"', "cat <<'EOF'\na | grep -q x\nEOF", "a | sed 's/q/r/' && b", "a | grep -c quiet && b", "[[ $a =~ x|y ]] && grep -q x f", "a | grep -- -q && b"]) assert.equal(rules(s), "", s);
});
test("it reads every script of the repository to its end", () => {
  const files = scripts(); assert.ok(files.length > 400, String(files.length));
  for (const f of files) { const s = readRepo(f).replace(/\n*$/, "\n"); assert.ok(find(s + "a | grep -q zz_probe\n").some((h) => h.text.includes("zz_probe") && h.line === s.split("\n").length), `${f}: lost its place`); }
});
test("no script has one, but for the exceptions, each with its reason", () => assert.deepEqual(check(scripts(), readRepo, repoExceptions()), []));
test("an exception that matches nothing, or has no reason, fails", () => {
  const read = () => "a | grep -q x\n";
  assert.deepEqual(check(["f"], read, exceptions("f ;; grep -q x ;; why")), []);
  assert.equal(check(["f"], read, exceptions("f ;; grep -q x")).length, 1);
  assert.equal(check(["f"], read, exceptions("f ;; grep -q x ;; why\ng ;; gone ;; why")).length, 1);
});
test("why: with the match first and much after it, the pipe says no and the here-string says yes", () => {
  const sh = (s) => spawnSync("bash", ["-c", `set -uo pipefail; o=$(echo found; seq 200000); ${s} && echo yes || echo no`], { encoding: "utf8" }).stdout.trim();
  assert.equal(sh('echo "$o" | grep -q found'), "no"); assert.equal(sh('grep -q found <<< "$o"'), "yes");
});
