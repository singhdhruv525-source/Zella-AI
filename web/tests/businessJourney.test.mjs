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
  assert.deepEqual(nextStepOf(rows, false), { title: "Phone line", note: "No phone number assigned", action: { tab: "phone" }, button: "Open Phone & integrations" });
  const setup = ALL_OK.map((r) => (r.key === "hours" ? row("hours", false, "Add opening hours", "Opening hours") : r));
  assert.deepEqual(nextStepOf(setup, false).action, { setup: true });
  assert.equal(nextStepOf(setup, false).button, "Continue setup");
  const owner = ALL_OK.map((r) => (r.key === "owner" ? row("owner", false, "Invite the owner", "Owner") : r));
  assert.deepEqual(nextStepOf(owner, false).action, { tab: "people" });
});

test("next step when nothing is left, or nothing was checked", () => {
  assert.deepEqual(nextStepOf(ALL_OK, true), { title: "All set", note: "Answering calls", action: { open: true }, button: "Open full page" });
  assert.deepEqual(nextStepOf(ALL_OK, false), { title: "Ready to go live", note: "Every check is done", action: { open: true }, button: "Open full page" });
  assert.deepEqual(nextStepOf(null, false), { title: "Not checked yet", note: "The server didn't send this business's checks", action: { open: true }, button: "Open full page" });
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
  assert.deepEqual(none, { rows: null, live: true });
  assert.deepEqual(checksOf({ business: { onboarding_status: "testing" } }), { rows: null, live: false });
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
