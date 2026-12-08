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

// CodeAnt (PR #291): the versions list holds only the 20 newest, and a call can fail (not_ready) with no version
// published, so the database's member-safe status (zella_assistant_delivery_status: the flag and when, never the
// reason) decides too. Staff can't read the status; then the versions list decides alone.
test("the database's status shows the apology the versions list can't", () => {
  const draftsOnly = Array.from({ length: 20 }, (_, i) => ({ id: `d${i}`, status: "draft", sync_status: "none" }));
  // the failed published version is older than the 20 newest drafts
  assert.equal(receptionistProblem(draftsOnly, { version: { sync_status: "failed" } }), RECEPTIONIST_PROBLEM);
  // no version published, and a call couldn't be served, with none served since
  assert.equal(receptionistProblem([], { version: null, last_problem: { at: "2026-12-05T10:00:00Z", problems: null }, last_served_at: null }), RECEPTIONIST_PROBLEM);
  assert.equal(receptionistProblem([], { last_problem: { at: "2026-12-05T10:00:00Z" }, last_served_at: "2026-12-05T09:00:00Z" }), RECEPTIONIST_PROBLEM);
});
test("a call served after the last problem, or no problem at all: no apology from the status", () => {
  assert.equal(receptionistProblem([], { version: { sync_status: "live" }, last_problem: { at: "2026-12-05T10:00:00Z" }, last_served_at: "2026-12-05T10:05:00Z" }), null);
  assert.equal(receptionistProblem([], { version: { sync_status: "live" }, last_problem: null, last_served_at: "2026-12-05T10:05:00Z" }), null);
  assert.equal(receptionistProblem([], null), null);
  // the status never overrules a failed published version the list shows
  assert.equal(receptionistProblem([{ id: "2", status: "published", sync_status: "failed" }], { version: { sync_status: "live" } }), RECEPTIONIST_PROBLEM);
});
// CodeAnt nitpick on #291: the database sends microseconds, and Date.parse keeps only milliseconds, so a call served
// 1 to 999 microseconds after the problem compared equal and the apology stayed after the receptionist recovered.
test("a call served microseconds after the problem clears the apology; the same instant or earlier keeps it", () => {
  const at = "2026-12-05T10:00:00.123456+00:00";
  assert.equal(receptionistProblem([], { last_problem: { at }, last_served_at: "2026-12-05T10:00:00.123457+00:00" }), null);
  assert.equal(receptionistProblem([], { last_problem: { at }, last_served_at: "2026-12-05T10:00:00.1235+00:00" }), null);
  assert.equal(receptionistProblem([], { last_problem: { at }, last_served_at: at }), RECEPTIONIST_PROBLEM);
  assert.equal(receptionistProblem([], { last_problem: { at }, last_served_at: "2026-12-05T10:00:00.123455+00:00" }), RECEPTIONIST_PROBLEM);
  // the same instant written in another offset compares equal; a later one in another offset is later
  assert.equal(receptionistProblem([], { last_problem: { at }, last_served_at: "2026-12-05T11:00:00.123456+01:00" }), RECEPTIONIST_PROBLEM);
  assert.equal(receptionistProblem([], { last_problem: { at }, last_served_at: "2026-12-05T11:00:00.123457+01:00" }), null);
  // whole seconds, and an unreadable served time (the problem stands)
  assert.equal(receptionistProblem([], { last_problem: { at: "2026-12-05T10:00:00Z" }, last_served_at: "2026-12-05T10:00:00.000001Z" }), null);
  assert.equal(receptionistProblem([], { last_problem: { at }, last_served_at: "not a time" }), RECEPTIONIST_PROBLEM);
  assert.equal(receptionistProblem([], { last_problem: { at: "not a time" }, last_served_at: null }), null);
});
