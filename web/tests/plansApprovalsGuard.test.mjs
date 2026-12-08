// tests/browser/plans-approvals.cjs empties the approvals queue of the database it runs on, so it refuses any database
// that isn't its own (a name starting zapprovals_), before it connects to anything (CodeAnt on #227).
//   cd web && node --test tests/plansApprovalsGuard.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const script = fileURLToPath(new URL("../../tests/browser/plans-approvals.cjs", import.meta.url));
const run = (db) => spawnSync(process.execPath, [script], { env: { ...process.env, ZDB: db ?? "", BACKEND_URL: "http://127.0.0.1:9", APP_URL: "http://127.0.0.1:9" }, encoding: "utf8", timeout: 20000 });

test("plans-approvals refuses a database that isn't its own, before it touches anything", () => {
  for (const db of ["zella_ui", "zcd_pa227", "zapprovals", "my_zapprovals_x", ""]) {
    const r = run(db);
    assert.equal(r.status, 1, `${db}: ${r.stdout}${r.stderr}`);
    assert.match(r.stdout + r.stderr, /REFUSED: plans-approvals empties the approvals queue/, db);
    assert.doesNotMatch(r.stdout + r.stderr, /PASS|FAIL /, db);
  }
});
