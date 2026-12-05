// node --test web/src/receptionistProblem.test.mjs
// Owner decision 5 Dec 2026 (D-107): when the AI receptionist can't be served or synced, the business sees one plain
// apology, never the technical reason (it can quote AI model settings, D-96). The reason stays for Zella Voice admins.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { RECEPTIONIST_PROBLEM, receptionistProblem } from "./receptionistProblem.js";

const TECHNICAL = "model setting missing: provider rejected the request";

test("the published version failed: the business sees the apology", () => {
  const versions = [
    { id: "2", status: "published", sync_status: "failed", sync_error: TECHNICAL },
    { id: "1", status: "superseded", sync_status: "live" },
  ];
  assert.equal(receptionistProblem(versions), RECEPTIONIST_PROBLEM);
});

test("the published version is live, waiting or not used yet: no apology", () => {
  for (const sync_status of ["live", "pending", "none"]) {
    assert.equal(receptionistProblem([{ id: "1", status: "published", sync_status }]), null, sync_status);
  }
});

test("only an earlier version failed, or nothing is published: no apology", () => {
  assert.equal(receptionistProblem([{ id: "1", status: "superseded", sync_status: "failed" }]), null);
  assert.equal(receptionistProblem([{ id: "1", status: "draft", sync_status: "none" }]), null);
  assert.equal(receptionistProblem([]), null);
  assert.equal(receptionistProblem(undefined), null);
});

test("the apology is plain: brand in full, no technical text, no exclamation mark (BRD-1, BRD-2)", () => {
  assert.equal(RECEPTIONIST_PROBLEM, "Sorry, Zella Voice has a technical issue with your receptionist. We're working to fix it as soon as possible.");
  assert.ok(!RECEPTIONIST_PROBLEM.includes("!"));
  assert.ok(!RECEPTIONIST_PROBLEM.includes(TECHNICAL));
});

test("business pages never ask for or show the technical reason (UX-3: the server doesn't send it either)", () => {
  for (const file of ["./BusinessReceptionist.jsx", "./BusinessSettings.jsx"]) {
    const src = readFileSync(new URL(file, import.meta.url), "utf8");
    assert.ok(!src.includes("sync_error"), `${file} reads sync_error`);
    assert.ok(!/last_problem|\.problems\b/.test(src), `${file} reads delivery problems`);
  }
});
