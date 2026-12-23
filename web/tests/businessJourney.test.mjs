// A business's journey and its next step (docs/superpowers/plans/2026-12-01-admin-businesses-desk.md, Task 2): worked
// out only from the server's go live checks (goLiveRows), never invented. Shared by the Businesses preview and the
// business page.
import test from "node:test";
import assert from "node:assert/strict";
import { JOURNEY } from "../src/business/journey.js";

const row = (key, ok, detail = ok ? "Done" : "Not yet", title = key) => ({ key, ok, detail, title });
const ALL_OK = ["owner", "steps", "hours", "records", "capabilities", "identity", "phone", "voice", "receptionist", "transfer", "knowledge", "automations", "test_call"].map((k) => row(k, true));

test("six steps, in order, with their words", () => {
  assert.deepEqual(JOURNEY.map((s) => s.label), ["Business", "Owner", "Phone number", "AI receptionist", "Test call", "Live"]);
});

test("checksOf: the go live rows from a business_detail answer, the same way the Overview card reads them", async () => {
  const { checksOf } = await import("../src/business/journey.js");
  const data = {
    business: { onboarding_status: "active" },
    readiness: { available: true, report: { checks: [{ key: "owner", ok: true, detail: "Owner accepted" }] } },
    activation: { available: true, notAllowed: false, report: { live: true, checks: [{ key: "phone", ok: false, label: "Phone" }] } },
  };
  const c = checksOf(data);
  assert.equal(c.live, true);
  assert.deepEqual(c.rows.map((r) => [r.key, r.ok]), [["owner", true], ["phone", false]]);
  // a role that may not see the checklist, or an older server: no rows, and live from the business's own status
  const none = checksOf({ business: { onboarding_status: "active" }, activation: { available: true, notAllowed: true } });
  assert.deepEqual(none, { rows: null, partial: false, live: true, state: null, setupDone: true, marked: true, cancelAt: null });
  assert.deepEqual(checksOf({ business: { onboarding_status: "testing" } }), { rows: null, partial: false, live: false, state: null, setupDone: true, marked: false, cancelAt: null });
  assert.equal(c.partial, false);
});

test("CodeAnt on #804: without businesses.manage only the ladder's checks come back, and checksOf says the rows are partial", async () => {
  const { checksOf } = await import("../src/business/journey.js");
  const ladder = { available: true, report: { checks: [{ key: "owner", ok: true, detail: "Owner accepted" }, { key: "phone", ok: true, detail: "Number" }] } };
  const viewOnly = checksOf({ business: { onboarding_status: "testing" }, readiness: ladder, activation: { available: true, notAllowed: true } });
  assert.equal(viewOnly.rows.length, 2);
  assert.equal(viewOnly.partial, true);
  // an older server that sends no activation list at all is partial too
  assert.equal(checksOf({ business: { onboarding_status: "testing" }, readiness: ladder }).partial, true);
  const full = checksOf({ business: { onboarding_status: "testing" }, readiness: ladder, activation: { available: true, notAllowed: false, report: { live: false, checks: [{ key: "test_call", ok: false, label: "Test call" }] } } });
  assert.equal(full.partial, false);
});

test("statusOf: coral Live only when every check is done and the AI receptionist answers", async () => {
  const { statusOf } = await import("../src/business/journey.js");
  const rows = ALL_OK.map((r) => (r.key === "phone" ? row("phone", false) : r));
  const live = (x) => ({ rows: ALL_OK, live: true, state: null, cancelAt: null, marked: true, ...x });
  assert.deepEqual(statusOf(live({}), "active"), { label: "Live", tone: "live" });
  // open checks: how many, never "setup unfinished" (the setup wizard can be done while checks are open)
  assert.deepEqual(statusOf(live({ rows }), "active"), { label: "Live, 1 check open", tone: "warning" });
  assert.deepEqual(statusOf(live({}), "disabled"), { label: "Live, AI receptionist off", tone: "warning" });
  // checks this role can't see are not open checks (review I2)
  const ladderOnly = ["steps", "hours", "records", "capabilities", "owner", "phone", "voice", "receptionist"].map((k) => row(k, true));
  assert.deepEqual(statusOf(live({ rows: ladderOnly }), "active"), { label: "Live, some checks not shown", tone: "neutral" });
  assert.deepEqual(statusOf(live({ rows: null }), "active"), { label: "Marked live, checks not shown", tone: "neutral" });
  assert.deepEqual(statusOf(live({ state: "suspended", live: false }), "active"), { label: "Suspended", tone: "danger" });
  assert.equal(statusOf(live({ live: false, marked: false }), "active"), null, "not marked live: the stage word stays");
});

test("statusOf: marked live but not answering is never a green Live (review I3)", async () => {
  const { statusOf } = await import("../src/business/journey.js");
  const ladder = ["steps", "hours", "records", "capabilities", "owner", "phone", "voice"].map((k) => row(k, true)).concat(row("receptionist", false, "AI receptionist paused", "AI receptionist"));
  assert.deepEqual(statusOf({ rows: ladder, live: false, state: null, cancelAt: null, marked: true }, "paused"), { label: "Marked live, not answering", tone: "warning" });
});

test("statusOf: a business set to cancel keeps its date and never shows the coral Live (review I1)", async () => {
  const { statusOf, checksOf } = await import("../src/business/journey.js");
  const c = checksOf({ business: { onboarding_status: "active", cancel_at: "2026-12-31T12:00:00Z" }, readiness: { available: true, report: { checks: ALL_OK } }, activation: { available: true, notAllowed: false, report: { live: true, checks: [] } } });
  assert.equal(c.cancelAt, "2026-12-31T12:00:00Z");
  // a fixed viewer zone, so the day doesn't depend on the machine's (Jan 1 at UTC+14; CodeAnt on #804)
  const { setViewerZone } = await import("../src/lib/time.js");
  setViewerZone("America/New_York");
  try { assert.deepEqual(statusOf(c, "active"), { label: "Live, cancels Dec 31", tone: "warning" }); } finally { setViewerZone(null); }
});

test("CodeAnt on #804: the cancel date is said in the viewer's own day, as the banner says it", async () => {
  // 12:00 UTC on Dec 31 is already Jan 1 at UTC+14: the badge said Dec 31 (UTC) while the banner said Jan 1
  const { setViewerZone } = await import("../src/lib/time.js");
  const { statusOf } = await import("../src/business/journey.js");
  setViewerZone("Pacific/Kiritimati");
  try {
    const c = { live: true, marked: true, rows: [{ key: "a", ok: true }], cancelAt: "2026-12-31T12:00:00Z" };
    assert.match(statusOf(c, "active").label, /, cancels Jan 1$/);
  } finally { setViewerZone(null); }
});

test("CodeAnt on #804: an activation read that failed (not withheld) gives no rows, never a partial list 'not shown to you'", async () => {
  const { checksOf } = await import("../src/business/journey.js");
  const ladder = { available: true, report: { checks: [{ key: "owner", ok: true, detail: "Owner accepted" }] } };
  const failed = checksOf({ business: { onboarding_status: "testing" }, readiness: ladder, activation: { available: false, lastTest: null } });
  assert.equal(failed.rows, null);
  assert.equal(failed.partial, false);
  // withheld by permission stays partial
  assert.equal(checksOf({ business: { onboarding_status: "testing" }, readiness: ladder, activation: { available: false, notAllowed: true } }).partial, true);
});

test("CodeAnt on #804: live with a partial checklist counts only the checks shown", async () => {
  const { statusOf } = await import("../src/business/journey.js");
  const c = { live: true, marked: true, partial: true, rows: [{ key: "owner", ok: false }, { key: "phone", ok: true }], cancelAt: null };
  assert.equal(statusOf(c, "active").label, "Live, 1 of the checks shown open");
});

test("CodeAnt on #804: a readiness read that failed gives no rows either (the activation list alone isn't the whole)", async () => {
  const { checksOf } = await import("../src/business/journey.js");
  const c = checksOf({ business: { onboarding_status: "testing" }, readiness: { available: false },
    activation: { available: true, notAllowed: false, report: { live: false, checks: [{ key: "phone", ok: true, label: "Phone" }] } } });
  assert.equal(c.rows, null);
});
