// "Manage after setup" on the admin's business page: numbers, people, billing and closed days
// (docs/admin/MANAGE_BACKEND.md). The pure rules (business/manage.js) and how the screens use them.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import {
  NOT_AVAILABLE_YET, billingAccess, closureDays, closureHours, closureReady, inviteOutcome, lastActiveOwner, limitLine,
  changeWords, manageError, nextSteps, planChangeOutcome, readManage, readOnlyFact, requestOutcome, roleChoices, roleWord, statusWord,
  lookupGate, pageAfterRemove, planVersions, readFailed, searchRows,
} from "../src/business/manage.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");
const unknown = Object.assign(new Error("Unknown action"), { status: 400 });

test("an older server that doesn't know the action reads as not available yet, never an error or a 0", () => {
  assert.equal(NOT_AVAILABLE_YET, "Not available on this server yet.");
  assert.deepEqual(manageError(unknown), { kind: "unavailable", text: NOT_AVAILABLE_YET });
  // a read answered { available: false } until the database update is applied
  assert.deepEqual(readManage({ available: false }), { kind: "update" });
  assert.equal(readManage({ available: true, total: 0 }).kind, "ready");
  assert.equal(readManage(null).kind, "error");
});

test("refusals keep the server's words and code; NOT_INSTALLED and STALE are told apart", () => {
  const refused = manageError(Object.assign(new Error("This business already has that number. Nothing was changed."), { status: 409, code: "ALREADY_ASSIGNED" }));
  assert.deepEqual(refused, { kind: "refused", code: "ALREADY_ASSIGNED", text: "This business already has that number. Nothing was changed." });
  assert.equal(manageError(Object.assign(new Error("x"), { status: 503, code: "NOT_INSTALLED" })).kind, "update");
  const stale = manageError(Object.assign(new Error("Someone changed this."), { status: 409, code: "STALE" }));
  assert.equal(stale.kind, "stale");
  // words only (the order flow's refusals have no code) are still a refusal
  assert.equal(manageError(Object.assign(new Error("Number orders are switched off."), { status: 409 })).kind, "refused");
});

test("in a dialog, a refused change always says nothing was changed", () => {
  assert.equal(changeWords(unknown), "Not available on this server yet. Nothing was changed.");
  assert.equal(changeWords(Object.assign(new Error("These days overlap. Nothing was changed."), { status: 409, code: "OVERLAPS" })), "These days overlap. Nothing was changed.");
  assert.match(changeWords(new Error("x")), /isn't known whether this saved/);
});

test("a lost answer on a change says it isn't known whether it saved; on a read, that it didn't load", () => {
  const lost = new Error("That didn't work. Check your connection and try again.");
  const change = manageError(lost, { change: true });
  assert.equal(change.kind, "failed");
  assert.match(change.text, /isn't known whether/);
  assert.match(change.text, /Reload/);
  assert.match(manageError(lost).text, /didn't load/);
});

test("numbers and seats: used of the plan's limit, or no limit, never a made up number", () => {
  const numbers = limitLine({ used: 2, limit: 3, enforced: true, status: "within", requested: 1 }, "number");
  assert.equal(numbers.text, "2 of 3 numbers on the plan");
  assert.deepEqual(numbers.notes, ["+1 requested"]);
  const none = limitLine({ used: 1, limit: null, enforced: false, status: "no_limit", requested: 0 }, "number");
  assert.equal(none.text, "1 number in use");
  assert.equal(none.limit, "No limit set by the plan");
  assert.doesNotMatch(JSON.stringify(none), /of \d|of null|undefined/);
  const seats = limitLine({ used: 4, limit: 5, enforced: false, status: "within", pending_invitations: 1 }, "seat");
  assert.equal(seats.text, "4 of 5 seats");
  assert.deepEqual(seats.notes, ["Includes 1 open invitation", "Not enforced until the subscription starts"]);
  assert.equal(limitLine({ used: 3, limit: 3, enforced: true, status: "at_limit" }, "seat").state, "Plan limit reached");
  assert.equal(limitLine({ used: 4, limit: 3, enforced: true, status: "over_limit" }, "number").state, "Over the plan limit");
  assert.equal(limitLine(null, "seat"), null);
});

test("roles: owner offered only to a Zella Voice owner; the current role is never offered", () => {
  assert.deepEqual(roleChoices("staff", "platform_admin"), ["admin", "manager", "viewer"]);
  assert.deepEqual(roleChoices("staff", "zella_owner"), ["owner", "admin", "manager", "viewer"]);
  // only a Zella Voice owner makes or removes an owner
  assert.deepEqual(roleChoices("owner", "platform_admin"), []);
  assert.deepEqual(roleChoices("owner", "zella_owner"), ["admin", "manager", "staff", "viewer"]);
  assert.equal(roleWord("manager"), "Manager");
  const members = [{ user_id: "a", role: "owner", status: "active" }, { user_id: "b", role: "owner", status: "suspended" }, { user_id: "c", role: "staff", status: "active" }];
  assert.equal(lastActiveOwner(members, members[0]), true);
  assert.equal(lastActiveOwner(members, members[2]), false);
  assert.equal(lastActiveOwner([...members, { user_id: "d", role: "owner", status: "active" }], members[0]), false);
});

test("an invitation is saved, and the email is only ever said to be handed over, never delivered", () => {
  const sent = inviteOutcome({ invitation: { email: "person@example.com", status: "pending" }, email: { sent: true, existingAccount: false } });
  assert.equal(sent.tone, "ok");
  assert.match(sent.text, /^Invitation saved for person@example\.com\./);
  assert.doesNotMatch(sent.text, /delivered|received/i);
  const notSent = inviteOutcome({ invitation: { email: "person@example.com", status: "failed" }, email: { sent: false, status: 502, error: "The email service didn't answer." } });
  assert.equal(notSent.tone, "warning");
  assert.match(notSent.text, /^Invitation saved, email not sent\. The email service didn't answer\./);
  assert.doesNotMatch(notSent.text, /^Invited/);
});

test("a plan change while payments are off is a test: never 'Plan changed'", () => {
  const dry = planChangeOutcome({ status: "dry_run", payments_live: false, change_id: null, to_version: 2, repeated: false });
  assert.equal(dry, "Recorded as a test. No charge was made and the plan didn't change.");
  const up = planChangeOutcome({ status: "started", payments_live: true, direction: "up", change_status: "preparing", to_version: 2 });
  assert.match(up, /^Plan change to version 2 started\./);
  assert.match(planChangeOutcome({ status: "started", direction: "down", to_version: 1 }), /end of the billing period/);
  for (const a of [dry, up]) assert.doesNotMatch(a, /Plan changed/);
  assert.match(planChangeOutcome({ status: "dry_run", repeated: true }), /already recorded/);
});

test("billing: a different message for a missing billing.view and a missing billing.manage", () => {
  const none = billingAccess(() => false);
  assert.equal(none.view, false);
  const viewOnly = billingAccess((p) => p === "billing.view");
  assert.equal(viewOnly.view, true);
  assert.equal(viewOnly.manage, false);
  assert.notEqual(none.viewText, viewOnly.manageText);
  assert.match(none.viewText, /see billing/);
  assert.match(viewOnly.manageText, /change/);
});

test("what happens next, as plain steps with who does it", () => {
  const state = { payments_live: false, next: [
    { step: "paused_nonpayment", at: "2026-12-06T15:00:00Z", by: "system", automatic: false },
    { step: "person_decides", at: "2026-12-31T15:00:00Z", by: "person", automatic: false },
    { step: "grace_period", at: null, by: "system", automatic: null },
    { step: "renews", at: "2027-01-01T00:00:00Z", by: "system", automatic: true },
  ] };
  const steps = nextSteps(state);
  assert.deepEqual(steps.map((s) => s.text), ["Service pauses for nonpayment", "A person decides what happens next", "The grace period starts", "The plan renews"]);
  assert.equal(steps[0].how, "Won't happen automatically while payments are off");
  assert.equal(steps[1].how, "A person does this");
  assert.equal(steps[2].how, "Not known whether this runs on its own");
  assert.equal(steps[3].how, "Happens automatically");
  assert.deepEqual(nextSteps({ next: [] }), []);
  assert.equal(statusWord("past_due"), "Payment overdue");
  assert.equal(statusWord("paused_nonpayment"), "Paused for nonpayment");
});

test("closed days: calendar days as written, never shifted by a time zone, and their hours", () => {
  assert.equal(closureDays({ starts_on: "2026-12-24", ends_on: "2026-12-24" }), "Thu, Dec 24, 2026");
  assert.equal(closureDays({ starts_on: "2026-12-24", ends_on: "2026-12-26" }), "Thu, Dec 24, 2026 to Sat, Dec 26, 2026");
  assert.equal(closureHours({ opens: null, closes: null }), "Closed all day");
  assert.equal(closureHours({ opens: "10:00:00", closes: "14:00:00" }), "Open 10:00 AM to 2:00 PM");
  const ok = { startsOn: "2026-12-24", endsOn: "", special: false, reason: "Owner called" };
  assert.equal(closureReady(ok), true);
  assert.equal(closureReady({ ...ok, startsOn: "" }), false);
  assert.equal(closureReady({ ...ok, reason: "abc" }), false);
  assert.equal(closureReady({ ...ok, endsOn: "2026-12-20" }), false);
  assert.equal(closureReady({ ...ok, special: true, opens: "10:00", closes: "" }), false);
});

test("the business app says OVERLAPS in words", async () => {
  const hours = src("BusinessHours.jsx");
  assert.match(hours, /OVERLAPS: "These days overlap a closed day you already have\./);
});

test("Phone: the plan card asks for a number through the order flow; moving one is its own flow with a transfer reason", () => {
  const card = src("business/NumbersManage.jsx");
  assert.match(card, /useManageRead\("business_limits", businessId\)/);
  assert.match(card, /callOwnerFunction\("number_order_request", \{ kind: "purchase", confirm: "REQUEST"/);
  assert.match(card, /callOwnerFunction\("number_assign", \{ businessId, e164: found\.e164, transferReason/);
  assert.match(card, /Move a number from another business/);
  assert.match(src("business/PhoneTab.jsx"), /<PlanNumbersCard /);
  // the old manual assign is no longer reached from the business page
  assert.doesNotMatch(src("business/OverviewCards.jsx"), /voice\/numbers\?assign=/);
});

test("People: a role change sends the role the page showed and asks twice; invites go through member_invite", () => {
  const people = src("business/PeopleManage.jsx");
  assert.match(people, /callOwnerFunction\("member_role_set", \{ businessId, userId: member\.user_id, role, expectedRole: member\.role, reason \}\)/);
  assert.match(people, /callOwnerFunction\("member_invite"/);
  assert.match(people, /ready=\{Boolean\(role\) && confirmed\}/);
  assert.match(src("business/PeopleTab.jsx"), /<SeatsCard /);
});

test("Billing: the state card is first, and a plan change carries one key per dialog", () => {
  const billing = src("business/BillingState.jsx");
  assert.match(billing, /useManageRead\("billing_state", businessId, \{ enabled: access\.view \}\)/);
  assert.match(billing, /callOwnerFunction\("plan_change_start", \{ businessId, planId, reason, key \}\)/);
  assert.match(billing, /const \[key\] = useState\(newKey\)/);
  const tab = src("business/BillingTab.jsx");
  assert.ok(tab.indexOf("<BillingStateCard") < tab.indexOf("<PlanCard"), "the state comes first");
});

test("Closed days: listed, added and removed through the admin actions, beside the hours", () => {
  const card = src("business/ClosedDaysCard.jsx");
  assert.match(card, /useManageRead\("closures_list", businessId, \{ page \}\)/);
  for (const a of ["closure_add", "closure_remove"]) assert.match(card, new RegExp(`callOwnerFunction\\("${a}"`), a);
  assert.match(card, /time zone/);
  assert.match(src("business/ReceptionistTab.jsx"), /<ClosedDaysCard /);
});

test("each manage card has a not available yet state from the shared read, and selected states use the soft tokens", () => {
  for (const f of ["business/NumbersManage.jsx", "business/PeopleManage.jsx", "business/BillingState.jsx", "business/ClosedDaysCard.jsx"]) {
    assert.match(src(f), /useManageRead\(/, f);
  }
  const parts = src("business/ManageParts.jsx");
  assert.match(parts, /NOT_AVAILABLE_YET/);
  assert.match(parts, /Try again/);
  const css = src("business/businessDetail.css");
  assert.match(css, /\.bd-choice:has\(input:checked\) \{[^}]*--zella-primary-soft[^}]*--zella-primary-border/);
});

// owner decisions A1, A3, A4 (1 Dec 2026)
test("A1: the request is confirmed with REQUEST, never BUY", () => {
  const n = readFileSync(new URL("../src/business/NumbersManage.jsx", import.meta.url), "utf8");
  const o = readFileSync(new URL("../src/admin/ProviderOrders.jsx", import.meta.url), "utf8");
  assert.doesNotMatch(n + o, /"BUY"|Type BUY/);
  assert.match(n, /confirm: "REQUEST"/);
  assert.match(n, /Type REQUEST to confirm the request/);
  assert.match(o, /confirm: buy \? "REQUEST" : "RELEASE"/);
});

test("A4: a request made while ordering is off says it was recorded and nothing is ordered yet", () => {
  assert.equal(requestOutcome({ order: {}, ordering: { live: false, message: "Ordering is off." } }, "+15555550100"),
    "Request recorded for (555) 555 0100. Number ordering is off, so nothing is ordered until it's on and a Zella Voice owner approves.");
  assert.match(requestOutcome({ order: {}, ordering: { live: true } }, "+15555550100"), /^Request sent for \(555\) 555 0100\./);
  assert.match(requestOutcome({ order: { repeated: true } }, "+15555550100"), /already sent/);
});

test("A3: the read-only stage reads as a step and a fact, in words", () => {
  const steps = nextSteps({ payments_live: true, next: [{ step: "read_only", at: "2026-12-04T15:00:00Z", automatic: true }] });
  assert.equal(steps[0].text, "The account becomes read only");
  assert.equal(readOnlyFact({ read_only: { active: true, since: "2026-12-04T15:00:00Z" } }).startsWith("Read only since "), true);
  assert.equal(readOnlyFact({ read_only: { active: false } }), "No");
  assert.equal(readOnlyFact({}), null);
});

// review fixes (PR #169): a missing or partial answer is never an empty list or "no subscription" (UX-1)
test("each read's answer is checked for its fields; a real empty list stays a real empty list", () => {
  for (const bad of [{}, [], { rows: "x", total: 0 }, { total: 0 }, { rows: [] }]) assert.equal(readManage(bad, "closures_list").kind, "error", JSON.stringify(bad));
  assert.equal(readManage({ rows: [], total: 0, size: 50, page: 0 }, "closures_list").kind, "ready");
  for (const bad of [{}, [], { subscription: null }, { next: [] }, { subscription: null, plan: null, next: [] }]) assert.equal(readManage(bad, "billing_state").kind, "error", JSON.stringify(bad));
  assert.equal(readManage({ subscription: null, plan: null, latest_saved_version: null, next: [], payments_live: false, grace_ends_at: null,
    grace_end_source: null, read_only: { active: false, since: null }, plan_change: null }, "billing_state").kind, "ready");
  for (const bad of [{}, [], { numbers: {} }, { numbers: null, seats: {} }, { numbers: { used: 0 }, seats: { used: 1 } }]) assert.equal(readManage(bad, "business_limits").kind, "error", JSON.stringify(bad));
  assert.equal(readManage({ subscription: false, numbers: { used: 0, limit: null, enforced: false, status: "no_limit", requested: 0 },
    seats: { used: 1, limit: null, enforced: false, status: "no_limit", pending_invitations: 0 } }, "business_limits").kind, "ready");
  assert.equal(readManage({ available: false }, "billing_state").kind, "update");
  assert.equal(readManage([]).kind, "error");
});

test("saved plan versions: a missing list is an error, an empty list is ready and empty", () => {
  assert.deepEqual(planVersions({ versions: [] }), { kind: "ready", rows: [] });
  assert.equal(planVersions({ versions: [{ id: "v2", version: 2 }] }).rows.length, 1);
  assert.equal(planVersions({ denied: true }).kind, "refused");
  for (const bad of [null, undefined, {}, { versions: null }, { versions: {} }]) assert.equal(planVersions(bad).kind, "error", String(bad));
});

test("a number search without a rows list is an error, never no numbers found", () => {
  assert.equal(searchRows({}).rows, null);
  assert.match(searchRows({}).text, /couldn't be read/);
  assert.equal(searchRows(null).rows, null);
  assert.deepEqual(searchRows({ rows: [] }), { rows: [], text: "No numbers found for that area code. Try another." });
  assert.deepEqual(searchRows({ rows: [{ e164: "+15555550100" }] }), { rows: [{ e164: "+15555550100" }], text: "" });
});

test("removing the last closed day on a later page goes back to the last page that still has rows", () => {
  assert.equal(pageAfterRemove(2, 101, 50), 1);   // 100 left: pages 0 and 1
  assert.equal(pageAfterRemove(1, 51, 50), 0);
  assert.equal(pageAfterRemove(1, 60, 50), 1);
  assert.equal(pageAfterRemove(0, 1, 50), 0);
  assert.equal(pageAfterRemove(3, 0, 50), 0);
});

test("a failed page request keeps the last rows only when they are of the same page", () => {
  const prev = { key: "closures_list|b|0|0", base: "closures_list|b|0", kind: "ready", data: { rows: [1] } };
  const lost = { kind: "failed", text: "This didn't load." };
  const same = readFailed(prev, { key: "closures_list|b|0|1", base: "closures_list|b|0" }, lost);
  assert.equal(same.kind, "ready"); assert.deepEqual(same.data, { rows: [1] }); assert.equal(same.stale, "This didn't load.");
  const other = readFailed(prev, { key: "closures_list|b|1|0", base: "closures_list|b|1" }, lost);
  assert.equal(other.kind, "error"); assert.equal(other.data, null);
  assert.equal(readFailed(prev, { key: "k", base: "closures_list|b|0" }, { kind: "refused", text: "No." }).kind, "refused");
  // a different page loads, never shows another page's rows as refreshing (the check moved into manage.js readView)
  assert.match(src("business/manage.js"), /got\.data && got\.base === base \? \{ \.\.\.got, kind: "refreshing" \}/);
  assert.match(src("business/useManageRead.js"), /readView\(got, ids\)/);
});

test("a number lookup answer is used only when the field hasn't changed since it was asked", () => {
  const gate = lookupGate();
  const a = gate.next();
  gate.next();                  // the field was edited: A's answer is old
  assert.equal(gate.current(a), false);
  const b = gate.next();
  assert.equal(gate.current(b), true);
  gate.cancel();
  assert.equal(gate.current(b), false);
  assert.match(src("business/NumbersManage.jsx"), /gate\.current\.current\(asked\)/);
});

test("an email that went out but left the invitation un-updated says both, never 'email not sent'", () => {
  const o = inviteOutcome({ invitation: { email: "person@example.com" },
    email: { sent: true, finalized: false, status: 500, error: "The email was sent but the invitation couldn't be updated. Reload and check the invitation." } });
  assert.equal(o.tone, "warning");
  assert.match(o.text, /^The email to person@example\.com was handed to the email service, but the invitation couldn't be updated\./);
  assert.doesNotMatch(o.text, /email not sent/);
});

// follow-up review (PR #169): billing_state's fields are type checked, so a wrong type never reads as a real state
test("billing_state with a field of the wrong type or missing is an error, never 'No subscription yet' or 'Off'", () => {
  const good = { subscription: null, plan: null, latest_saved_version: null, next: [], payments_live: false,
    grace_ends_at: null, grace_end_source: null, read_only: { active: false, since: null }, plan_change: null };
  assert.equal(readManage(good, "billing_state").kind, "ready");
  assert.equal(readManage({ ...good, subscription: { id: "s", status: "active", current_period_start: "2026-12-01T00:00:00Z", current_period_end: "2027-01-01T00:00:00Z", cancel_at_period_end: false },
    plan: { version: 1, tier: "base", billing_interval: "monthly", price_cents: 29900, currency: "USD" }, latest_saved_version: 2,
    next: [{ step: "renews", at: "2027-01-01T00:00:00Z", by: "system", automatic: true }], payments_live: true, grace_ends_at: "2027-01-01T00:00:00Z", grace_end_source: "computed",
    read_only: { active: true, since: "2026-12-01T00:00:00Z" }, plan_change: { id: "c", status: "preparing", from_version: 1, to_version: 2, created_at: "2026-12-03T00:00:00Z" } }, "billing_state").kind, "ready");
  // the minimal nested shapes are errors now (follow-up review)
  assert.equal(readManage({ ...good, subscription: { id: "s", status: "active" } }, "billing_state").kind, "error");
  assert.equal(readManage({ ...good, plan: { version: 1 } }, "billing_state").kind, "error");
  assert.equal(readManage({ ...good, plan_change: { id: "c" } }, "billing_state").kind, "error");
  assert.equal(readManage({ ...good, next: [{ step: "renews", at: "2027-01-01T00:00:00Z" }] }, "billing_state").kind, "error");
  const without = (k) => { const o = { ...good }; delete o[k]; return o; };
  for (const bad of [
    { ...good, subscription: false }, { ...good, subscription: [] }, { ...good, subscription: "x" },
    { ...good, next: {} }, { ...good, next: [null] }, { ...good, next: ["renews"] },
    without("payments_live"), { ...good, payments_live: "false" }, { ...good, payments_live: null },
    without("plan"), { ...good, plan: true }, { ...good, latest_saved_version: "2" },
    { ...good, grace_ends_at: 5 }, { ...good, grace_end_source: false },
    without("read_only"), { ...good, read_only: { active: "yes" } }, { ...good, read_only: null },
    without("plan_change"), { ...good, plan_change: [] },
  ]) assert.equal(readManage(bad, "billing_state").kind, "error", JSON.stringify(bad));
});

// follow-up review (PR #169): the nested fields each card reads are checked too, with the nulls the database returns
test("business_limits: numbers and seats need every field the cards read; a null limit is real", () => {
  const numbers = { used: 1, limit: 2, enforced: true, status: "within", requested: 0 };
  const seats = { used: 2, limit: null, enforced: false, status: "no_limit", pending_invitations: 1 };
  const good = { business_id: "b", subscription: true, numbers, seats };
  assert.equal(readManage(good, "business_limits").kind, "ready");
  assert.equal(readManage({ ...good, subscription: false, numbers: { ...numbers, limit: null, enforced: false, status: "no_limit" } }, "business_limits").kind, "ready");
  const drop = (o, k) => { const c = { ...o }; delete c[k]; return c; };
  for (const bad of [
    { ...good, numbers: { used: 1 }, seats: { used: 1 } },
    ...["used", "limit", "enforced", "status", "requested"].map((k) => ({ ...good, numbers: drop(numbers, k) })),
    ...["used", "limit", "enforced", "status", "pending_invitations"].map((k) => ({ ...good, seats: drop(seats, k) })),
    { ...good, numbers: { ...numbers, used: "1" } }, { ...good, numbers: { ...numbers, limit: "2" } },
    { ...good, numbers: { ...numbers, status: "fine" } }, { ...good, seats: { ...seats, enforced: null } },
    { ...good, seats: { ...seats, pending_invitations: null } }, drop(good, "subscription"),
  ]) assert.equal(readManage(bad, "business_limits").kind, "error", JSON.stringify(bad));
});

test("billing_state: subscription, plan, plan_change and next steps need the fields the card reads; real nulls pass", () => {
  const sub = { id: "s", status: "active", provider: "stripe", billing_interval: "monthly", current_period_start: "2026-11-23T00:00:00Z",
    current_period_end: "2026-12-23T00:00:00Z", cancel_at_period_end: false, trial_end_at: null, past_due_since: null,
    grace_period_end_at: null, cancelled_at: null, expired_at: null };
  const plan = { id: "p", version: 1, tier: "base", billing_interval: "monthly", price_cents: 29900, currency: "USD", effective_from: "2026-10-24T00:00:00Z" };
  const change = { id: "c", direction: "up", status: "preparing", from_version: null, to_version: 2, created_at: "2026-12-03T00:00:00Z", preview_expires_at: null, reason: "More minutes" };
  const good = { subscription: sub, plan, latest_saved_version: 2, payments_live: false, grace_ends_at: null, grace_end_source: null,
    read_only: { active: false, since: null }, plan_change: change,
    next: [{ step: "renews", at: "2026-12-23T00:00:00Z", by: "system", automatic: null }, { step: "first_payment", at: null, by: "person", automatic: false }] };
  assert.equal(readManage(good, "billing_state").kind, "ready");
  assert.equal(readManage({ ...good, subscription: { ...sub, current_period_start: null, current_period_end: null } }, "billing_state").kind, "ready");
  const drop = (o, k) => { const c = { ...o }; delete c[k]; return c; };
  for (const bad of [
    { ...good, subscription: { status: "active" } },
    ...["status", "current_period_start", "current_period_end", "cancel_at_period_end"].map((k) => ({ ...good, subscription: drop(sub, k) })),
    { ...good, subscription: { ...sub, cancel_at_period_end: null } }, { ...good, subscription: { ...sub, current_period_end: 5 } },
    ...["version", "tier", "billing_interval", "price_cents", "currency"].map((k) => ({ ...good, plan: drop(plan, k) })),
    { ...good, plan: { ...plan, price_cents: "29900" } },
    ...["status", "to_version", "created_at", "from_version"].map((k) => ({ ...good, plan_change: drop(change, k) })),
    { ...good, next: [{ at: null, by: "system", automatic: true }] }, { ...good, next: [{ step: "renews", by: "system", automatic: true }] },
    { ...good, next: [{ step: "renews", at: null, by: "system", automatic: "yes" }] }, { ...good, next: [{ step: "renews", at: null, automatic: true }] },
    { ...good, read_only: { active: true } }, { ...good, read_only: { active: true, since: 5 } },
  ]) assert.equal(readManage(bad, "billing_state").kind, "error", JSON.stringify(bad));
});

// the invitation email live switch (NN-3, ARC-8): off saves the invitation and sends nothing, and says so plainly
test("invitation emails switched off: 'Invitation saved. No email was sent because invitation emails are switched off.'", () => {
  const o = inviteOutcome({ invitation: { email: "person@example.com", status: "pending" }, email: { sent: false, reason: "switch_off" } });
  assert.deepEqual(o, { tone: "warning", text: "Invitation saved. No email was sent because invitation emails are switched off." });
  const access = src("BusinessAccess.jsx");
  assert.match(access, /reason === "switch_off"/);
  assert.match(access, /Invitation saved\. No email was sent because invitation emails are switched off\./);
});

// review fixes (PR #169, review of 3 Dec 2026)
test("a number request answer without an order is never 'Request sent'; a real answer, repeated or ordering off, is kept", async () => {
  const { orderAnswer } = await import("../src/business/manage.js");
  for (const bad of [{}, null, { order: {} }, { order: { id: "o1" } }, { order: { id: "o1", repeated: false } }, { order: [], ordering: { live: true } },
    { order: { id: "o1", repeated: false }, ordering: {} }]) {
    assert.throws(() => orderAnswer(bad), (e) => e.code === "UNREADABLE" && /isn't known whether the request was recorded/.test(changeWords(e)), JSON.stringify(bad));
  }
  const off = { order: { id: "o1", status: "requested", repeated: false }, ordering: { live: false, enabled: false, connected: false } };
  assert.equal(orderAnswer(off), off);
  const again = { order: { id: "o1", status: "requested", repeated: true }, ordering: { live: true } };
  assert.equal(orderAnswer(again), again);
  const card = src("business/NumbersManage.jsx");
  assert.match(card, /onRun=\{async \(reason\) => orderAnswer\(await callOwnerFunction\("number_order_request"/);
});

test("a number can be asked for without a provider search, so a request works while ordering is off", async () => {
  const { numberToRequest } = await import("../src/business/manage.js");
  assert.equal(numberToRequest(" +1 (555) 555-0100 "), "+15555550100");
  for (const bad of ["", "5555550100", "+0555", "+1555abc0100", "+1234567"]) assert.equal(numberToRequest(bad), "", bad);
  const card = src("business/NumbersManage.jsx");
  // the number is typed or chosen from a search; the search stays optional
  assert.match(card, /const e164 = numberToRequest\(number\)/);
  assert.match(card, /Number, with its country code/);
  assert.match(card, /onChange=\{\(e\) => setNumber\(e\.target\.value\)\}/);
  assert.match(card, /ready=\{Boolean\(e164\) && typed\.trim\(\) === "REQUEST"\}/);
});

test("a role change is reported only from a complete answer for this member and this role", async () => {
  const { roleAnswer } = await import("../src/business/manage.js");
  const want = { userId: "u1", role: "manager", expected: "staff" };
  for (const bad of [{}, null, { role: "manager" }, { user_id: "u1", role: "manager" }, { user_id: "u2", role: "manager", before: "staff" },
    { user_id: "u1", role: "admin", before: "staff" }, { user_id: "u1", role: "manager", before: "viewer" }]) {
    assert.throws(() => roleAnswer(bad, want), (e) => e.code === "UNREADABLE" && /isn't known whether the role changed/.test(changeWords(e)), JSON.stringify(bad));
  }
  const ok = { business_id: "b1", user_id: "u1", role: "manager", before: "staff" };
  assert.equal(roleAnswer(ok, want), ok);
  const people = src("business/PeopleManage.jsx");
  assert.match(people, /roleAnswer\(await callOwnerFunction\("member_role_set"/);
  assert.doesNotMatch(people, /r\?\.before \?\? member\.role|r\?\.role \?\? role/);
});

test("a STALE role change closes the dialog and reloads; 'the list now shows the latest role' only after the reload is confirmed", () => {
  const tab = src("business/PeopleTab.jsx");
  // PR #169 review (second full review): the notice says the list is being reloaded, then what the reload did
  assert.match(tab, /onStale=\{async \(\) => \{ setRoleFor\(null\); setNotice\(ROLE_STALE_LOADING\); setNotice\(\(await load\(\)\) === true \? ROLE_STALE : ROLE_STALE_UNCONFIRMED\); \}\}/);
  assert.match(tab, /const ROLE_STALE = "Someone changed this member's role while it was open\. Nothing was changed\. The list now shows the latest role; check it before trying again\."/);
  assert.match(tab, /const ROLE_STALE_LOADING = "Someone changed this member's role while it was open\. Nothing was changed\. Reloading the list…"/);
  assert.match(tab, /const ROLE_STALE_UNCONFIRMED = "Someone changed this member's role while it was open\. Nothing was changed\. The list couldn't be reloaded, so the role shown may be out of date\. Refresh the page before trying again\."/);
  // the page's load says whether it worked
  const page = src("BusinessDetails.jsx");
  assert.match(page, /setData\(await callOwnerFunction\("business_detail", \{ businessId \}\)\);\s*return true;/);
  assert.match(page, /setError\(friendlyError\(err\)\);\s*return false;/);
});

test("read only for nonpayment never promises that calls are answered", () => {
  for (const s of [{ read_only: { active: true, since: "2026-12-04T15:00:00Z" } }, { read_only: { active: true, since: null } }]) {
    const fact = readOnlyFact(s);
    assert.match(fact, /Members can read and export/);
    assert.doesNotMatch(fact, /call/i);
  }
});

// owner decisions of 3 Dec 2026 (PR #169 review): Resend and Cancel for staff invitations on the People tab
test("open staff invitations are offered Resend and Cancel; owner invitations and closed ones are not", async () => {
  const { staffInviteActions } = await import("../src/business/manage.js");
  const can = { canManage: true, isCancelled: false };
  for (const s of ["pending", "sent", "failed", "expired"]) assert.deepEqual(staffInviteActions({ role: "staff", status: s }, can), { resend: true, cancel: true }, s);
  for (const s of ["accepted", "revoked"]) assert.deepEqual(staffInviteActions({ role: "staff", status: s }, can), { resend: false, cancel: false }, s);
  assert.deepEqual(staffInviteActions({ role: "owner", status: "pending" }, can), { resend: false, cancel: false });
  assert.deepEqual(staffInviteActions({ status: "pending" }, can), { resend: false, cancel: false });   // no role: the owner's
  assert.deepEqual(staffInviteActions({ role: "staff", status: "pending" }, { canManage: false, isCancelled: false }), { resend: false, cancel: false });
  assert.deepEqual(staffInviteActions({ role: "staff", status: "pending" }, { canManage: true, isCancelled: true }), { resend: false, cancel: false });
});

test("a resend is reported from the server's answer: switched off says nothing was sent; an unreadable answer is never success", async () => {
  const { resendOutcome, cancelAnswer } = await import("../src/business/manage.js");
  const inv = { id: "i1", status: "pending", email: "person@example.com" };
  assert.deepEqual(resendOutcome({ invitation: inv, email: { sent: false, reason: "switch_off" } }, "i1"),
    { tone: "warning", text: "Invitation reopened. No email was sent because invitation emails are switched off." });
  assert.equal(resendOutcome({ invitation: inv, email: { sent: true } }, "i1").tone, "ok");
  assert.match(resendOutcome({ invitation: inv, email: { sent: true } }, "i1").text, /handed to the email service/);
  assert.match(resendOutcome({ invitation: inv, email: { sent: false, error: "Auth said no." } }, "i1").text, /^Invitation reopened, email not sent\. Auth said no\./);
  for (const bad of [{}, null, { invitation: { id: "i2", status: "pending" }, email: {} }, { invitation: inv }, { invitation: { ...inv, status: "sent" }, email: { sent: true } }]) {
    assert.throws(() => resendOutcome(bad, "i1"), (e) => e.code === "UNREADABLE" && /isn't known whether the invitation was reopened/.test(changeWords(e)), JSON.stringify(bad));
  }
  assert.deepEqual(cancelAnswer({ id: "i1", status: "revoked", before: "sent" }, "i1"), { id: "i1", status: "revoked", before: "sent" });
  for (const bad of [{}, null, { id: "i1", status: "pending" }, { id: "i2", status: "revoked" }]) {
    assert.throws(() => cancelAnswer(bad, "i1"), (e) => e.code === "UNREADABLE" && /isn't known whether the invitation was canceled/.test(changeWords(e)), JSON.stringify(bad));
  }
});

test("People: the invitation buttons call the admin actions with the invitation's id and a reason", () => {
  const tab = src("business/PeopleTab.jsx");
  assert.match(tab, /staffInviteActions\(i, \{ canManage, isCancelled \}\)/);
  assert.match(tab, /resendOutcome\(await callOwnerFunction\("member_invite_resend", \{ businessId, invitationId: inviteFor\.row\.id, reason \}\), inviteFor\.row\.id\)/);
  assert.match(tab, /cancelAnswer\(await callOwnerFunction\("member_invite_cancel", \{ businessId, invitationId: inviteFor\.row\.id, reason \}\), inviteFor\.row\.id\)/);
});

// PR #169 review (second full review)
test("member_invite's answer must name the saved invitation and say what happened to the email; anything else is unconfirmed", async () => {
  const { inviteAnswer } = await import("../src/business/manage.js");
  const ok = { invitation: { id: "i1", status: "pending", email: "person@example.com" }, email: { sent: false, reason: "switch_off" } };
  assert.equal(inviteAnswer(ok), ok);
  for (const bad of [{}, null, { invitation: {} }, { invitation: { id: "i1", status: "pending" } }, { invitation: { id: "i1", status: "pending" }, email: {} },
    { invitation: { id: 1, status: "pending" }, email: { sent: true } }, { email: { sent: true } }]) {
    assert.throws(() => inviteAnswer(bad), (e) => e.code === "UNREADABLE" && /isn't known whether the invitation was saved/.test(changeWords(e)), JSON.stringify(bad));
  }
  const people = src("business/PeopleManage.jsx");
  assert.match(people, /onRun=\{async \(reason\) => inviteAnswer\(await callOwnerFunction\("member_invite"/);
});

// PR #169 review (third full review): an answer of {} is never a success; the dialog stays open and says so
test("plan change, closed days and moving a number report success only from a complete answer", async () => {
  const { planChangeAnswer, closureAddAnswer, closureRemoveAnswer, assignAnswer } = await import("../src/business/manage.js");
  const dry = { status: "dry_run", payments_live: false, change_id: null, to_version: 3, repeated: false };
  const started = { status: "started", payments_live: true, change_id: "c1", direction: "up", change_status: "awaiting_confirmation", to_version: 3, repeated: false };
  assert.equal(planChangeAnswer(dry), dry);
  assert.equal(planChangeAnswer(started), started);
  assert.equal(planChangeAnswer({ ...started, direction: "down" }).direction, "down");
  for (const bad of [{}, null, { status: "dry_run" }, { ...started, direction: undefined }, { ...started, direction: "" }, { ...started, direction: "sideways" },
    { ...dry, repeated: "no" }, { ...dry, status: "done" }]) {
    assert.throws(() => planChangeAnswer(bad), (e) => e.code === "UNREADABLE" && /isn't known whether the plan change was recorded/.test(changeWords(e)), JSON.stringify(bad));
  }
  const add = { id: "c1", business_id: "b1", starts_on: "2026-12-24", ends_on: "2026-12-24", label: "Closed", opens: null, closes: null };
  assert.equal(closureAddAnswer(add, "b1"), add);
  for (const bad of [{}, null, { ...add, business_id: "b2" }, { ...add, starts_on: undefined }, { ...add, id: 7 }]) {
    assert.throws(() => closureAddAnswer(bad, "b1"), (e) => /isn't known whether the closed days were added/.test(changeWords(e)), JSON.stringify(bad));
  }
  assert.deepEqual(closureRemoveAnswer({ id: "c1", business_id: "b1", removed: true }, "c1"), { id: "c1", business_id: "b1", removed: true });
  for (const bad of [{}, null, { id: "c2", removed: true }, { id: "c1", removed: false }]) {
    assert.throws(() => closureRemoveAnswer(bad, "c1"), (e) => /isn't known whether the closed day was removed/.test(changeWords(e)), JSON.stringify(bad));
  }
  const moved = { id: "n1", business_id: "b1", e164: "+15555550100", status: "active", transferred: true };
  assert.equal(assignAnswer(moved, { id: "n1", businessId: "b1" }), moved);
  for (const bad of [{}, null, { ...moved, business_id: "b2" }, { ...moved, id: "n2" }, { ...moved, transferred: undefined }]) {
    assert.throws(() => assignAnswer(bad, { id: "n1", businessId: "b1" }), (e) => /isn't known whether the number moved/.test(changeWords(e)), JSON.stringify(bad));
  }
  assert.match(src("business/BillingState.jsx"), /onRun=\{async \(reason\) => planChangeAnswer\(await callOwnerFunction\("plan_change_start"/);
  const days = src("business/ClosedDaysCard.jsx");
  assert.match(days, /closureAddAnswer\(await callOwnerFunction\("closure_add"/);
  assert.match(days, /closureRemoveAnswer\(await callOwnerFunction\("closure_remove", \{ businessId, closureId: dialog\.id, reason \}\), dialog\.id\)/);
  assert.match(days, /onDone=\{\(r\) => onDone\(\{ tone: "ok", text: `Added \$\{r\.label\}, \$\{closureDays\(r\)\}\.` \}\)\}/);
  assert.match(src("business/NumbersManage.jsx"), /assignAnswer\(await callOwnerFunction\("number_assign"/);
});

test("a resend answer must say whether the email was sent; {} for the email is not 'not sent'", async () => {
  const { resendOutcome } = await import("../src/business/manage.js");
  assert.throws(() => resendOutcome({ invitation: { id: "i1", status: "pending" }, email: {} }, "i1"), (e) => e.code === "UNREADABLE");
  assert.equal(resendOutcome({ invitation: { id: "i1", status: "pending" }, email: { sent: false, reason: "switch_off" } }, "i1").tone, "warning");
});

test("Team seats reloads after an invitation is sent again or canceled", () => {
  const tab = src("business/PeopleTab.jsx");
  assert.match(tab, /<SeatsCard key=\{seatsRead\} businessId=\{businessId\}/);
  assert.match(tab, /setSeatsRead\(\(n\) => n \+ 1\)/);
});

test("a read switched off and on again never shows the earlier answer as ready", async () => {
  const { readIds, readView } = await import("../src/business/manage.js");
  const first = readIds("billing_state", "b1", undefined, 0, 0);
  const got = { key: first.key, base: first.base, kind: "ready", data: { a: 1 } };
  assert.equal(readView(got, first).kind, "ready");
  const again = readIds("billing_state", "b1", undefined, 1, 0);   // a new enabled period
  assert.notEqual(again.base, first.base);
  assert.deepEqual(readView(got, again), { kind: "loading", data: null });
  const reload = readIds("billing_state", "b1", undefined, 0, 1);   // a reload in the same period keeps the last answer, as refreshing
  assert.equal(readView(got, reload).kind, "refreshing");
  assert.match(src("business/useManageRead.js"), /if \(!enabled\) setPeriod\(\(p\) => p \+ 1\)/);
});

// owner decision 4 Dec 2026 (option 1): a new version for a business paying through Stripe, Zella Voice owners only
test("a new version through Stripe: owner only; its answer says a test or Stripe was asked, never 'saved'", async () => {
  const { planVersionAnswer, planVersionOutcome, planVersionChanges } = await import("../src/business/manage.js");
  const dry = { status: "dry_run", payments_live: false, request_id: null, price_cents: 59900, repeated: false };
  const pricing = { status: "pricing", payments_live: true, request_id: "k1", price_cents: 59900, repeated: false };
  assert.equal(planVersionAnswer(dry), dry); assert.equal(planVersionAnswer(pricing), pricing);
  for (const bad of [{}, null, { ...dry, status: "saved" }, { ...pricing, repeated: undefined }, { ...pricing, price_cents: "59900" }]) {
    assert.throws(() => planVersionAnswer(bad), (e) => e.code === "UNREADABLE" && /isn't known whether the new version was asked for/.test(changeWords(e)), JSON.stringify(bad));
  }
  assert.equal(planVersionOutcome(dry).tone, "warning");
  assert.match(planVersionOutcome(dry).text, /^Recorded as a test\. Payments are off, so Stripe wasn't asked and no version was saved\./);
  assert.match(planVersionOutcome(pricing).text, /Stripe was asked for the price .*Change plan.*once Stripe answers/);
  assert.doesNotMatch(planVersionOutcome(pricing).text, /saved\./);
  // only what changed, in cents and whole numbers, from the dialog's fields
  const current = { price_cents: 29900, minutes: 500, texts: 200, emails: 200, team_seats: 3, phone_numbers: 1, locations: 1 };
  assert.deepEqual(planVersionChanges(current, { price: "599", minutes: "1500", texts: "200", emails: "200", team_seats: "3", phone_numbers: "1", locations: "1" }),
    { ok: true, changes: { price_cents: 59900, minutes: 1500 } });
  assert.equal(planVersionChanges(current, { price: "299", minutes: "500", texts: "200", emails: "200", team_seats: "3", phone_numbers: "1", locations: "1" }).ok, false);   // same price
  assert.equal(planVersionChanges(current, { price: "5.5x", minutes: "500", texts: "200", emails: "200", team_seats: "3", phone_numbers: "1", locations: "1" }).ok, false);
  const card = src("business/BillingState.jsx");
  assert.match(card, /platformRole === "zella_owner"/);
  assert.match(card, /planVersionAnswer\(await callOwnerFunction\("plan_version_stripe", \{ businessId, changes: c\.changes, reason, key \}\)\)/);
  assert.match(card, /New version through Stripe/);
  assert.match(src("business/BillingTab.jsx"), /<BillingStateCard businessId=\{businessId\} can=\{can\} isCancelled=\{isCancelled\} platformRole=\{platformRole\} \/>/);
});
