import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { ORDER_STATUS, orderActions, ordersBlocked } from "../src/admin/numberOrders.js";

test("ordering is off until both keys are added, then until the owner switches it on", () => {
  assert.match(ordersBlocked({ telnyx: false, vapi: true, enabled: true }), /^Not connected yet/);
  assert.match(ordersBlocked({ telnyx: true, vapi: false, enabled: true }), /^Not connected yet/);
  assert.match(ordersBlocked({ telnyx: true, vapi: true, enabled: false }), /^Number ordering is off\./);
  assert.equal(ordersBlocked({ telnyx: true, vapi: true, enabled: true }), "");
  assert.equal(ordersBlocked(null), "");
});

test("only an owner who didn't ask is offered Approve, and only while ordering is on", () => {
  const row = { status: "requested", requested_by: "a" };
  assert.deepEqual(orderActions(row, { you: "a", owner: true, manage: true, blocked: "" }), { approve: false, reject: false, cancel: true, resolve: false });
  assert.deepEqual(orderActions(row, { you: "b", owner: true, manage: true, blocked: "" }), { approve: true, reject: true, cancel: true, resolve: false });
  assert.deepEqual(orderActions(row, { you: "b", owner: true, manage: true, blocked: "off" }), { approve: false, reject: true, cancel: true, resolve: false });
  assert.deepEqual(orderActions(row, { you: "b", owner: false, manage: true, blocked: "" }), { approve: false, reject: false, cancel: false, resolve: false });
  assert.deepEqual(orderActions({ ...row, status: "approved" }, { you: "b", owner: true, manage: true, blocked: "" }), { approve: false, reject: false, cancel: false, resolve: false });
});

test("only an owner is offered recording what the provider shows for an order that needs a check", () => {
  const row = { status: "needs_check", requested_by: "a" };
  assert.equal(orderActions(row, { you: "a", owner: true, manage: true, blocked: "off" }).resolve, true);
  assert.equal(orderActions(row, { you: "b", owner: false, manage: true, blocked: "" }).resolve, false);
  assert.equal(orderActions({ ...row, status: "failed" }, { you: "a", owner: true, manage: true, blocked: "" }).resolve, false);
});

test("every state has words without dashes", () => {
  for (const k of ["requested", "approved", "placing", "completed", "failed", "needs_check", "rejected", "cancelled"]) {
    assert.ok(ORDER_STATUS[k]); assert.doesNotMatch(ORDER_STATUS[k][0], /[-–—]/);
  }
});

test("the server's can_decide wins: the partner approves, the owner who asked doesn't (AA1, sql/zella_number_order_approvers.sql)", () => {
  const row = { status: "requested", requested_by: "a" };
  assert.equal(orderActions({ ...row, can_decide: true }, { you: "p", owner: false, manage: true, blocked: "" }).approve, true);
  assert.equal(orderActions({ ...row, can_decide: false }, { you: "b", owner: true, manage: true, blocked: "" }).reject, false);
  assert.equal(orderActions({ ...row, can_decide: true }, { you: "p", owner: false, manage: true, blocked: "off" }).approve, false);
});

test("the server's can_resolve wins: the partner records an outcome too, not only an owner (AA1, CodeRabbit on PR #181)", () => {
  const row = { status: "needs_check", requested_by: "a" };
  assert.equal(orderActions({ ...row, can_resolve: true }, { you: "p", owner: false, manage: true, blocked: "" }).resolve, true);
  assert.equal(orderActions({ ...row, can_resolve: false }, { you: "o", owner: true, manage: true, blocked: "" }).resolve, false);
});

// #169 rebuild R1: owner decisions A1 and A4 (1 Dec 2026)
test("asking for a number is typed as REQUEST, a release as RELEASE (A1)", async () => {
  const { REQUEST_WORD } = await import("../src/admin/numberOrders.js");
  assert.deepEqual(REQUEST_WORD, { purchase: "REQUEST", release: "RELEASE" });
  const page = readFileSync(new URL("../src/admin/ProviderOrders.jsx", import.meta.url), "utf8");
  assert.doesNotMatch(page, /"BUY"/);
  assert.match(page, /word=\{REQUEST_WORD\[dialog\.kind\]\}/);
  assert.match(page, /confirm: REQUEST_WORD\[dialog\.kind\]/);
});

test("a request while ordering is off says it was saved and nothing is bought; only a readable answer counts (A4)", async () => {
  const { requestOutcome } = await import("../src/admin/numberOrders.js");
  const off = "Request saved. Number ordering is off, so nothing is bought or released until it is on and a Zella Voice owner approves the request.";
  assert.equal(requestOutcome({ order: { status: "requested" }, ordering: { live: false, message: off } }), off);
  assert.match(requestOutcome({ order: { status: "requested" }, ordering: { live: true, message: null } }), /^Request sent for approval\. Nothing is bought or released until a Zella Voice owner who didn't ask approves it\.$/);
  // an older server without `ordering`: never claims ordering is on or off
  assert.match(requestOutcome({ order: { status: "requested" } }), /^Request sent for approval\./);
  for (const bad of [null, {}, { order: {} }, { order: { status: "cancelled" } }]) {
    assert.throws(() => requestOutcome(bad), /isn't known whether the request was saved/, JSON.stringify(bad));
  }
});

test("while ordering is off an admin can still ask, typing the number; approving stays off (A4)", async () => {
  const { typedNumber } = await import("../src/admin/numberOrders.js");
  assert.equal(typedNumber(" +1 (415) 555-0123 "), "+14155550123");
  assert.equal(typedNumber("4155550123"), "");
  const page = readFileSync(new URL("../src/admin/ProviderOrders.jsx", import.meta.url), "utf8");
  // the two ask buttons no longer wait for ordering to be on; Approve still does (orderActions' approve)
  assert.doesNotMatch(page, /disabled=\{Boolean\(blocked\)\} onClick=\{\(\) => setDialog\(\{ kind:/);
  assert.match(page, /requestOutcome\(await callOwnerFunction\("number_order_request"/);
  assert.match(page, /typedNumber\(f\.e164\)/);
});

// #401 screen team must-fix (owner M1 to M2, design N1 to N4, UX M1 to M4): one name "Number ordering", no setting key
// in anything people read, one "Ask to buy a number" button, the Orders table as phone cards at 360 (BRD-4, UX-7, UX-21).
test("one name for the switch, Number ordering, and no setting key in words people read (BRD-4, BRD-2)", async () => {
  const { requestOutcome } = await import("../src/admin/numberOrders.js");
  assert.equal(ordersBlocked({ telnyx: true, vapi: true, enabled: false }), "Number ordering is off. A Zella Voice owner switches it on in AI and phone, Switches.");
  assert.equal(requestOutcome({ order: { status: "requested" }, ordering: { live: true } }),
    "Request sent for approval. Nothing is bought or released until a Zella Voice owner who didn't ask approves it.");
  assert.throws(() => requestOutcome({}), { message: "Zella Voice couldn't read the answer, so it isn't known whether the request was saved. Reload the page to check before asking again." });
  const page = readFileSync(new URL("../src/admin/ProviderOrders.jsx", import.meta.url), "utf8");
  assert.doesNotMatch(page.replace(/^\s*\/\/.*$/gm, "").replace(/\{\/\*[\s\S]*?\*\/\}/g, ""), /number_orders_enabled/);
  assert.doesNotMatch(page, /"Number orders"|Number orders are switched off/);
  assert.match(page, /\["Number ordering", o\.enabled \? "On" : "Off"\]/);
  assert.match(page, /navigate\("\/ai-phone\/switches"\)/);
  const { LIVE_SWITCHES } = await import("../src/copy/liveSwitches.js");
  assert.deepEqual(LIVE_SWITCHES.number_orders_enabled, { thing: "Number ordering", on: "Number ordering is on", off: "Number ordering is off" });
});

test("one Ask to buy a number on the page (the page head's), and the Orders table turns into cards on a phone (UX-7, UX-21)", () => {
  const page = readFileSync(new URL("../src/admin/ProviderOrders.jsx", import.meta.url), "utf8");
  const panel = page.slice(page.indexOf("<Panel title=\"Buy and release numbers\""), page.indexOf("<ErrorNote error={data.error}"));
  assert.doesNotMatch(panel, />Ask to buy a number</);
  assert.match(panel, />Ask to release a number</);
  assert.match(page, /<DataTable rows=\{o\.orders\} cards /);
  assert.match(page, /\["", \(r\) => \{ const a = orderActions[\s\S]*?, ACTION_CELL\]/);
  assert.match(page, /^const ACTION_CELL = "col-actions";$/m);
});

// #169 rebuild R2 (owner decision, 3 Dec 2026): an approved order that was never claimed
test("an approved order that wasn't claimed is offered Cancel to either Zella Voice owner, never once claimed or sent", async () => {
  const { canCancelApproved, cancelReasonProblem } = await import("../src/admin/numberOrders.js");
  const row = { status: "approved", requested_by: "a", decided_by_email: "owner@example.com" };
  assert.equal(canCancelApproved(row, { owner: true }), true);
  assert.equal(canCancelApproved(row, { owner: false }), false);
  for (const s of ["requested", "placing", "completed", "failed", "needs_check", "rejected", "cancelled"]) assert.equal(canCancelApproved({ ...row, status: s }, { owner: true }), false, s);
  assert.match(cancelReasonProblem("too short"), /10 to 300 characters/);
  assert.match(cancelReasonProblem("x".repeat(301)), /10 to 300 characters/);
  assert.equal(cancelReasonProblem("  Ordering was switched off  "), "");
  // CodeAnt nitpick on #602: counted as the database counts (length(btrim(reason))): characters, not UTF-16 units, and
  // only spaces trimmed, so the page and REASON_LENGTH agree on every reason
  assert.match(cancelReasonProblem("\u{1F4DE}".repeat(5)), /10 to 300 characters/);   // 5 characters, 10 UTF-16 units
  assert.equal(cancelReasonProblem("\u{1F4DE}".repeat(200)), "");                    // 200 characters, 400 UTF-16 units
  assert.match(cancelReasonProblem("\u{1F4DE}".repeat(301)), /10 to 300 characters/);
  // the reason reaches the database already trimmed by the dialog (ConfirmPopup: text.trim(), which also drops tabs and
  // line breaks), so it is counted after a JS trim (reviewer P3 on #602): a tab then 9 letters is 9 characters there
  assert.match(cancelReasonProblem("\tabcdefghi"), /10 to 300 characters/);
  assert.match(cancelReasonProblem("\n abcdefghi \n"), /10 to 300 characters/);
  assert.equal(cancelReasonProblem("\tabcdefghij\n"), "");
  assert.match(cancelReasonProblem(" ".repeat(20) + "abc"), /10 to 300 characters/);
  const page = readFileSync(new URL("../src/admin/ProviderOrders.jsx", import.meta.url), "utf8");
  assert.match(page, /canCancelApproved\(r, \{ owner \}\)/);   // owner is isPlatformOwner(me): the owner or the partner (D-80)
  assert.match(page, /cancelReasonProblem\(reason\)/);
});

test("a cancel of an approved order is reported only from an answer that names this order as cancelled", async () => {
  const { cancelledOrder } = await import("../src/admin/numberOrders.js");
  assert.deepEqual(cancelledOrder({ order: { id: "o1", status: "cancelled" } }, "o1"), { id: "o1", status: "cancelled" });
  for (const bad of [{}, null, { order: {} }, { order: { id: "o2", status: "cancelled" } }, { order: { id: "o1", status: "approved" } }]) {
    assert.throws(() => cancelledOrder(bad, "o1"), /isn't known whether the order was canceled/, JSON.stringify(bad));
  }
  const page = readFileSync(new URL("../src/admin/ProviderOrders.jsx", import.meta.url), "utf8");
  assert.match(page, /cancelledOrder\(await callOwnerFunction\("number_order_cancel_approved", \{ id: dialog\.cancelApproved\.id, reason \}\), dialog\.cancelApproved\.id\)/);
});

// #602 screen team must-fix (owner M1, design 1, UX M1 to M4): never two buttons called Cancel; one name for the row
// action; the body says who approved what and what canceling means; the field itself holds the 10 to 300 rule
// (UX-6, UX-10, BRD-4).
test("cancel pop-ups: Keep the order to go back, Cancel order on every row, the reason rule in the field (UX-6, BRD-4)", () => {
  const page = readFileSync(new URL("../src/admin/ProviderOrders.jsx", import.meta.url), "utf8");
  const pops = page.split("<ReasonConfirm title={`Cancel ").slice(1);
  assert.equal(pops.length, 2);
  for (const p of pops) {
    const open = p.slice(0, p.indexOf("onConfirm"));
    assert.match(open, /cancelLabel="Keep the order"/);
    assert.match(open, /confirmLabel="Cancel the order"/);
  }
  // the approved order's rule is the database's (10 to 300, sql/zella_number_order_cancel_approved.sql); a requested
  // order's cancel keeps its own (3 or more, sql/zella_number_orders.sql), so the page never adds a rule of its own
  assert.match(pops.find((p) => p.startsWith("the approved order")), /reason=\{CANCEL_REASON\}/);
  assert.doesNotMatch(pops.find((p) => p.startsWith("the order")).slice(0, 400), /reason=/);
  assert.match(page, /const CANCEL_REASON = \{ min: 10, max: 300, hint: "10 to 300 characters\. Kept in the audit log\.", tooShort: "Give a reason of at least 10 characters\." \};/);
  assert.doesNotMatch(page, />Cancel<\/button>/);
  assert.equal((page.match(/>Cancel order<\/button>/g) ?? []).length, 2);
  assert.match(page, /approved buying this number\. It hasn't been placed yet\. If you cancel it, nothing is sent to Telnyx or Vapi\. You can ask for the number again later\./);
  assert.match(page, /approved releasing this number\. It hasn't been released yet\. If you cancel it, nothing is sent to Telnyx or Vapi and the number stays\./);
  assert.doesNotMatch(page, /The reason needs 10 to 300 characters/);
  const popup = readFileSync(new URL("../src/ui/ConfirmPopup.jsx", import.meta.url), "utf8");
  assert.match(popup, /export function ReasonConfirm\(\{ onConfirm, reason = null, \.\.\.rest \}\)/);
});

// #401 owner-reviewer recheck MUST: a card's header actions keep their full width at 1280 ("Ask to release a number"
// was cut to "to release a num"); they wrap under the title only when there's no room (UX-21)
test("a card header's action buttons never shrink below their words (UX-21)", () => {
  const css = readFileSync(new URL("../src/OwnerPages.css", import.meta.url), "utf8");
  assert.match(css, /\.owner-panel-heading > \.ao-actions \{ flex-shrink: 0; \}/);
});

// #169 rebuild R3 (D-114): a release request that expired while ordering was off
test("a release request that expired says so, with no person as decider", async () => {
  const { decidedBy, EXPIRED_REASON } = await import("../src/admin/numberOrders.js");
  assert.equal(EXPIRED_REASON, "Expired: not decided within 7 days while number ordering was off.");
  assert.equal(decidedBy({ status: "cancelled", decided_by_email: null, decision_reason: EXPIRED_REASON }), "No one, expired after 7 days");
  assert.equal(decidedBy({ status: "cancelled", decided_by_email: "owner@example.com", decision_reason: "Wrong number" }), "owner@example.com");
  assert.equal(decidedBy({ status: "approved", decided_by_email: null, decision_reason: "x" }), "Unknown");
  const sql = readFileSync(new URL("../../sql/zella_number_release_expiry.sql", import.meta.url), "utf8");
  assert.ok(sql.includes(`'${EXPIRED_REASON}'`), "the page and the database use the same words");
  const page = readFileSync(new URL("../src/admin/ProviderOrders.jsx", import.meta.url), "utf8");
  assert.match(page, /\{decidedBy\(r\)\}, \{when\(r\.decided_at\)\}/);
});

// #603 screen team must-fix (owner M1 and M2, design 1 to 3, UX M1 and M2): an expired request says Expired, never
// Canceled, and says the number is still active (UX-14, BRD-4, NN-11)
test("an expired release request is Expired, not Canceled, and says the number is still active (UX-14, NN-11)", async () => {
  const { orderStatus, expiredNote, EXPIRED_REASON } = await import("../src/admin/numberOrders.js");
  const expired = { kind: "release", status: "cancelled", decided_by_email: null, decision_reason: EXPIRED_REASON };
  assert.deepEqual(orderStatus(expired), ["Expired", "warning"]);
  assert.equal(expiredNote(expired), "Expired after 7 days while number ordering was off. The number is still active. Ask again if it should still be released.");
  const canceled = { ...expired, decided_by_email: "owner@example.com", decision_reason: "Wrong number" };
  assert.deepEqual(orderStatus(canceled), ["Canceled", "neutral"]);
  assert.equal(expiredNote(canceled), "");
  assert.deepEqual(orderStatus({ status: "requested" }), ["Waiting for an owner", "warning"]);
  assert.deepEqual(orderStatus({ status: "odd" }), ["odd", undefined]);
  const page = readFileSync(new URL("../src/admin/ProviderOrders.jsx", import.meta.url), "utf8");
  assert.match(page, /const \[word, tone\] = orderStatus\(r\), note = expiredNote\(r\);/);
  assert.match(page, /<Pill tone=\{tone\}>\{word\}<\/Pill>\{note && <><br \/><span className="op-muted">\{note\}<\/span><\/>\}/);
});

// CodeAnt nitpick on #401 (numberOrders.js requestOutcome): a retry with the same key returns the order the first ask
// saved, which may since have been decided. That answer is readable: the request was saved, so say so and give its
// status now, instead of "isn't known whether the request was saved" (UX-2, NN-11).
test("a retry that returns an order decided since is read as saved, with its status now", async () => {
  const { requestOutcome } = await import("../src/admin/numberOrders.js");
  assert.equal(requestOutcome({ order: { status: "approved", repeated: true } }), "This request was already saved. Its status is now Approved.");
  assert.equal(requestOutcome({ order: { status: "rejected", repeated: true }, ordering: { live: false, message: "x" } }), "This request was already saved. Its status is now Rejected.");
  assert.equal(requestOutcome({ order: { status: "completed", repeated: true } }), "This request was already saved. Its status is now Done.");
  // only a repeat with a known status counts; a first answer must still be a requested order
  for (const bad of [{ order: { status: "approved", repeated: false } }, { order: { status: "approved" } }, { order: { status: "nonsense", repeated: true } }, { order: { repeated: true } }]) {
    assert.throws(() => requestOutcome(bad), /isn't known whether the request was saved/, JSON.stringify(bad));
  }
});

// Impeccable design nitpick on #401 (ProviderOrders.jsx:37, Ask to release a number): every button on Orders and moves
// is a 44 px target on a phone (UX-19, --zella-tap-min).
test("the Orders and moves buttons are 44 px targets on a phone (UX-19)", () => {
  const page = readFileSync(new URL("../src/admin/ProviderOrders.jsx", import.meta.url), "utf8");
  const spans = page.match(/<span className="ao-actions[^"]*"/g) ?? [];
  assert.ok(spans.length >= 2, "the heading's and the rows' action groups");
  for (const s of spans) assert.match(s, /\bpo-actions\b/);
  const css = readFileSync(new URL("../src/OwnerPages.css", import.meta.url), "utf8");
  // through the whole phone layout, under 768 wide (docs/DESIGN_SYSTEM.md, phone navigation 7; CodeAnt nitpick on #401)
  assert.match(css, /@media \(max-width: 767px\) \{ \.po-actions > button \{[^}]*min-height: var\(--zella-tap-min\);/);
});

// #401's decided retry (requestOutcome) with R3's expiry: a retry that returns a release request expired since says
// Expired, as the table does (orderStatus), never Canceled (UX-14, NN-11)
test("a retry that returns an expired release request says Expired, as the table does", async () => {
  const { requestOutcome, EXPIRED_REASON } = await import("../src/admin/numberOrders.js");
  const expired = { kind: "release", status: "cancelled", decided_by_email: null, decided_by: null, decision_reason: EXPIRED_REASON, repeated: true };
  assert.equal(requestOutcome({ order: expired }), "This request was already saved. Its status is now Expired.");
  assert.equal(requestOutcome({ order: { ...expired, decided_by: "ca000000-0000-0000-0000-000000000001", decided_by_email: "owner@example.com", decision_reason: "Wrong number" } }), "This request was already saved. Its status is now Canceled.");
});

// Reviewer P3 on #603 (numberOrders.js isExpired): only the expiry job leaves decided_by empty. A person's cancel that
// happens to carry the expiry sentence, with their email not joined (decided_by set, decided_by_email null), is a
// cancel, never "Expired"; the list and the request answer both carry decided_by
test("an order a person canceled is never read as expired, whatever its reason says", async () => {
  const { orderStatus, expiredNote, decidedBy, requestOutcome, EXPIRED_REASON } = await import("../src/admin/numberOrders.js");
  const byPerson = { kind: "release", status: "cancelled", decided_by: "ca000000-0000-0000-0000-000000000001", decided_by_email: null, decision_reason: EXPIRED_REASON };
  assert.deepEqual(orderStatus(byPerson), ["Canceled", "neutral"]);
  assert.equal(expiredNote(byPerson), "");
  assert.equal(decidedBy(byPerson), "Unknown");
  assert.equal(requestOutcome({ order: { ...byPerson, repeated: true } }), "This request was already saved. Its status is now Canceled.");
  const byJob = { ...byPerson, decided_by: null };
  assert.deepEqual(orderStatus(byJob), ["Expired", "warning"]);
  assert.equal(requestOutcome({ order: { ...byJob, repeated: true } }), "This request was already saved. Its status is now Expired.");
});

// CodeAnt design nitpick on #401 (ProviderOrders.jsx:45): the Switches link inside "Number ordering is off" is reached
// on phones too, so it keeps its inline look but is at least the tap size (--zella-tap-min, 44px), not .ap-link's 32px
test("the Switches link in the ordering-off note is tap sized", () => {
  const page = readFileSync(new URL("../src/admin/ProviderOrders.jsx", import.meta.url), "utf8");
  assert.match(page, /className="ap-link ap-link--tap" onClick=\{\(\) => navigate\("\/ai-phone\/switches"\)\}/);
  const css = readFileSync(new URL("../src/admin/aiphone/aiPhone.css", import.meta.url), "utf8");
  assert.match(css, /\.ap-link--tap \{ min-height: var\(--zella-tap-min\); \}/);
});

// CodeAnt design nitpick on #401: the Area code label names only its input; the Search button sits beside it, outside
// the label, so a label never holds two controls
test("the Area code label is tied to its input by id, and the Search button is outside it", () => {
  const page = readFileSync(new URL("../src/admin/ProviderOrders.jsx", import.meta.url), "utf8");
  assert.match(page, /<label htmlFor=\{areaId\}>Area code<\/label>/);
  assert.match(page, /<input id=\{areaId\} value=\{f\.areaCode\}/);
  assert.doesNotMatch(page, /<label className="owner-field"><span>Area code<\/span>/);
});

// CodeAnt nitpick on #603 (zella_number_release_expiry.sql:79): a request that expired (or was decided) while the page
// was open is answered NOT_PENDING; the page then refreshes the list, so the stale row and its Approve and Reject go,
// and says why, never a dead end until a manual refresh
test("a decision or cancel answered NOT_PENDING refreshes the orders and says why", async () => {
  const { staleOrder } = await import("../src/admin/numberOrders.js");
  assert.equal(staleOrder(Object.assign(new Error("x"), { code: "NOT_PENDING" })), "This order was already decided or has expired. The list is refreshed. Nothing was changed.");
  assert.equal(staleOrder(Object.assign(new Error("x"), { code: "OWNER_REQUIRED" })), null);
  assert.equal(staleOrder(new Error("x")), null);
  const page = readFileSync(new URL("../src/admin/ProviderOrders.jsx", import.meta.url), "utf8");
  assert.equal((page.match(/staleOrder\(e\)/g) ?? []).length, 2, "the decision and the cancel both refresh on it");
});

// CodeAnt nitpick on #401 (ProviderOrders.jsx:43): vapiImport says only whether the Vapi credential for Telnyx is set,
// not that any number was added, so the fact names the credential and what it does, never a "Yes" about numbers
test("the Vapi import fact names the credential, never claims numbers were added", () => {
  const page = readFileSync(new URL("../src/admin/ProviderOrders.jsx", import.meta.url), "utf8");
  assert.doesNotMatch(page, /"Bought numbers added to Vapi", o\.vapiImport \? "Yes"/);
  assert.match(page, /\["Vapi credential for Telnyx", o\.vapiImport \? "Set, so bought numbers are added to Vapi" : "Not set, so bought numbers aren't added to Vapi"\]/);
});

// CodeAnt nitpick on #401 (ProviderOrders.jsx:25): with the page's own read supplied, a failed refresh keeps the last
// rows; the table then says they are from the last good read and may be out of date (as Providers does)
test("orders kept after a failed refresh say when they are from", () => {
  const page = readFileSync(new URL("../src/admin/ProviderOrders.jsx", import.meta.url), "utf8");
  assert.match(page, /data\.status === "stale" && <p className="ap-stale" role="status" data-state="stale">The latest refresh failed\. These orders are from \{clock\(data\.okAt\)\} and may be out of date\.<\/p>/);
});
