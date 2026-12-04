// A business's journey and its next step (docs/superpowers/plans/2026-12-01-admin-businesses-desk.md, Task 2): worked
// out only from the server's go live checks (goLiveRows), never invented. Shared by the Businesses preview and the
// business page.
import test from "node:test";
import assert from "node:assert/strict";
import { JOURNEY, journeyOf, nextStepOf } from "../src/business/journey.js";

const row = (key, ok, detail = ok ? "Done" : "Not yet", title = key) => ({ key, ok, detail, title });
const ALL_OK = ["owner", "steps", "hours", "records", "capabilities", "identity", "phone", "voice", "receptionist", "transfer", "knowledge", "automations", "test_call"].map((k) => row(k, true));
const states = (j) => j.map((s) => `${s.key}:${s.state}`).join(" ");

test("six steps, in order, with their words", () => {
  assert.deepEqual(JOURNEY.map((s) => s.label), ["Business", "Owner", "Phone number", "AI receptionist", "Test call", "Live"]);
});

test("everything done and live: six done", () => {
  assert.equal(states(journeyOf(ALL_OK, true)), "business:done owner:done phone:done receptionist:done test_call:done live:done");
});

test("the first step not done is now; the rest are to do", () => {
  const rows = ALL_OK.map((r) => (r.key === "owner" ? row("owner", false) : r));
  assert.equal(states(journeyOf(rows, false)), "business:done owner:now phone:done receptionist:done test_call:done live:todo");
});

test("a step the server sent no checks for is not checked, never done", () => {
  const rows = ALL_OK.filter((r) => r.key !== "owner" && r.key !== "identity");
  assert.equal(journeyOf(rows, false).find((s) => s.key === "owner").state, "unknown");
  assert.equal(states(journeyOf(null, false)), "business:unknown owner:unknown phone:unknown receptionist:unknown test_call:unknown live:todo");
});

test("next step: the first failing check, its own words, and the tab that fixes it", () => {
  const rows = ALL_OK.map((r) => (r.key === "phone" ? row("phone", false, "No phone number assigned", "Phone line") : r));
  assert.deepEqual(nextStepOf(rows, false), { title: "Phone line", note: "No phone number assigned", action: { tab: "phone" }, button: "Open Phone and integrations" });
  const setup = ALL_OK.map((r) => (r.key === "hours" ? row("hours", false, "Add opening hours", "Opening hours") : r));
  assert.deepEqual(nextStepOf(setup, false).action, { setup: true });
  assert.equal(nextStepOf(setup, false).button, "Continue setup");
  const owner = ALL_OK.map((r) => (r.key === "owner" ? row("owner", false, "Invite the owner", "Owner") : r));
  assert.deepEqual(nextStepOf(owner, false).action, { tab: "people" });
});

test("next step when nothing is left, or nothing was checked", () => {
  assert.deepEqual(nextStepOf(ALL_OK, true), { title: "All set", note: "Answering calls", action: { open: true }, button: "Open full page" });
  assert.deepEqual(nextStepOf(ALL_OK, false), { title: "Ready to go live", note: "Every check is done", action: { open: true }, button: "Open full page" });
  assert.deepEqual(nextStepOf(null, false), { title: "Not checked yet", note: "Checks aren't available for this business right now", action: { open: true }, button: "Open full page" });
});

test("a check the server passed as not needed counts as done", () => {
  const rows = [...ALL_OK, { key: "payment", ok: true, notNeeded: true, detail: "Not needed until payments are live", title: "First payment" }];
  assert.equal(nextStepOf(rows, true).title, "All set");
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
  assert.deepEqual(none, { rows: null, live: true, state: null, setupDone: true, marked: true, cancelAt: null });
  assert.deepEqual(checksOf({ business: { onboarding_status: "testing" } }), { rows: null, live: false, state: null, setupDone: true, marked: false, cancelAt: null });
});

test("the next step follows the journey's order, so the bar and the card always agree", () => {
  // the server lists the owner check first, but opening hours belong to the earlier Business step
  const rows = ALL_OK.map((r) => (r.key === "owner" ? row("owner", false, "Invite the owner", "Owner") : r.key === "hours" ? row("hours", false, "Add opening hours", "Opening hours") : r));
  const now = journeyOf(rows, false).find((s) => s.state === "now");
  assert.equal(now.key, "business");
  assert.equal(nextStepOf(rows, false).title, "Opening hours");
  // a check outside the journey (payment) comes after every journey step
  const pay = [...ALL_OK, { key: "payment", ok: false, detail: "Not paid yet", title: "First payment" }];
  assert.equal(nextStepOf(pay, false).title, "First payment");
});

// Final review fixes (1 Dec 2026)
const ladderOnly = ["steps", "hours", "records", "capabilities", "owner", "phone", "voice", "receptionist"].map((k) => row(k, true));

test("checks the server didn't send never become 'every check is done' or 'all set'", () => {
  // a role that may not see the go live checklist gets the readiness ladder only: test call and knowledge aren't known
  assert.equal(journeyOf(ladderOnly, false).find((s) => s.key === "test_call").state, "unknown");
  for (const live of [false, true]) {
    const n = nextStepOf(ladderOnly, live);
    assert.equal(n.title, "Some checks aren't shown");
    assert.deepEqual(n.action, { open: true });
  }
});

test("a suspended or canceled business is never live or all set, and offers no fix", async () => {
  const { checksOf } = await import("../src/business/journey.js");
  const base = { readiness: { available: true, report: { checks: ALL_OK } }, activation: { available: true, notAllowed: false, report: { live: true, checks: [] } } };
  const susp = checksOf({ ...base, business: { onboarding_status: "active", suspended_at: "2026-11-30T10:00:00Z" } });
  assert.equal(susp.live, false);
  assert.equal(susp.state, "suspended");
  assert.equal(journeyOf(susp.rows, susp.live).find((s) => s.key === "live").state === "done", false);
  assert.deepEqual(nextStepOf(susp.rows, susp.live, { state: "suspended" }).action, { open: true });
  assert.equal(nextStepOf(susp.rows, susp.live, { state: "suspended" }).title, "Suspended");
  const canc = checksOf({ ...base, business: { onboarding_status: "active", cancelled_at: "2026-11-30T10:00:00Z" } });
  assert.equal(canc.state, "cancelled");
  assert.equal(canc.live, false);
  assert.equal(nextStepOf(canc.rows, canc.live, { state: "cancelled" }).title, "Canceled");
});

test("the bar's Next is always the step of the card's check, also after a step that wasn't checked", () => {
  const agree = (rows, live) => {
    const now = journeyOf(rows, live).filter((s) => s.state === "now").map((s) => s.key);
    const n = nextStepOf(rows, live);
    return [now, n.title];
  };
  // no readiness ladder (business steps unknown) and the phone failing: Next is the phone step
  const noLadder = ALL_OK.filter((r) => !["steps", "hours", "records", "capabilities"].includes(r.key)).map((r) => (r.key === "phone" ? row("phone", false, "No number", "Phone line") : r));
  assert.deepEqual(agree(noLadder, false), [["phone"], "Phone line"]);
  // a check outside the journey (payment) belongs to the last step before going live
  const pay = [...ALL_OK, { key: "payment", ok: false, detail: "Not paid yet", title: "First payment" }];
  assert.deepEqual(agree(pay, true), [["test_call"], "First payment"]);
  // everything checked and done, not live yet: Next is going live
  assert.deepEqual(agree(ALL_OK, false), [["live"], "Ready to go live"]);
});

test("setup from the next step: 'Edit setup' once setup is done", () => {
  const rows = ALL_OK.map((r) => (r.key === "hours" ? row("hours", false, "Add opening hours", "Opening hours") : r));
  assert.equal(nextStepOf(rows, true, { setupDone: true }).button, "Edit setup");
  assert.equal(nextStepOf(rows, false, { setupDone: false }).button, "Continue setup");
});

test("plain words when nothing was checked", () => {
  assert.equal(nextStepOf(null, false).note, "Checks aren't available for this business right now");
});

// Design review (1 Dec 2026): Live is honest
test("a business marked live with open checks is 'Marked live', never Live done, and Next stays on the open step", () => {
  const rows = ALL_OK.map((r) => (r.key === "owner" ? row("owner", false, "Invite the owner", "Owner") : r));
  const j = journeyOf(rows, true);
  assert.equal(j.find((s) => s.key === "live").state, "marked");
  assert.equal(j.find((s) => s.key === "owner").state, "now");
  // all checks done and live: Live is done
  assert.equal(journeyOf(ALL_OK, true).find((s) => s.key === "live").state, "done");
  // some checks unseen and live: marked, not done
  assert.equal(journeyOf(ALL_OK.filter((r) => r.key !== "owner" && r.key !== "identity"), true).find((s) => s.key === "live").state, "marked");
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
  assert.deepEqual(statusOf(c, "active"), { label: "Live, cancels Dec 31", tone: "warning" });
});
