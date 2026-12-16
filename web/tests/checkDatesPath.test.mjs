// scripts/check-dates.mjs run from a checkout whose path has a space still checks every file (review of PR #191):
// the URL of the running script and of argv[1] are compared both encoded, and src is read from a decoded path.
import test from "node:test";
import assert from "node:assert/strict";
import { copyFileSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";

test("check-dates finds a date without a zone when the checkout path has a space", () => {
  const dir = mkdtempSync(join(tmpdir(), "zella dates "));
  try {
    mkdirSync(join(dir, "web", "scripts"), { recursive: true });
    mkdirSync(join(dir, "web", "src"));
    copyFileSync(fileURLToPath(new URL("../scripts/check-dates.mjs", import.meta.url)), join(dir, "web", "scripts", "check-dates.mjs"));
    writeFileSync(join(dir, "web", "src", "bad.js"), 'const a = new Date(v).toLocaleDateString("en-US", { month: "short" });\n');
    const r = spawnSync(process.execPath, [join(dir, "web", "scripts", "check-dates.mjs")], { encoding: "utf8" });
    assert.notEqual(r.status, 0, "the bad file fails the check");
    assert.match(r.stdout + r.stderr, /bad\.js:1/);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

// The app itself keeps the date rule: lint ran it, the tests didn't, so the kit's calendar (two dates without a zone)
// reached main unnoticed. Running it here catches the next one in the web tests too.
test("every file in web/src shows a date only with its zone", () => {
  const r = spawnSync(process.execPath, [fileURLToPath(new URL("../scripts/check-dates.mjs", import.meta.url))], { encoding: "utf8" });
  assert.equal(r.status, 0, r.stdout + r.stderr);
});
