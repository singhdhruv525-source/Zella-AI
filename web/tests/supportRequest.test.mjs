// A help request from the CRM's Settings (22 Dec 2026): what was asked shows in words, not as the ticket's category
// (every one of the four help kinds is stored as "other"), and a failed send says so in words, keeps the typed text and
// offers Try again. The database side: tests/business_request_category/run.sh.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import * as labels from "../src/supportLabels.js";
import { requestProblem, sendRequest } from "../src/settings/supportRequest.js";

const src = (p) => readFileSync(new URL(p, import.meta.url), "utf8");
const settings = src("../src/BusinessSettings.jsx");

test("each kind of request has words, the same as the form offers", () => {
  assert.deepEqual(labels.REQUEST_KINDS, [["support", "Question or help"], ["issue", "Something isn't working"], ["feature", "Feature request"], ["feedback", "Feedback"]]);
  const sql = src("../../sql/zella_business_request_category.sql");
  const kinds = [...sql.match(/v_cat := case([\s\S]*?)end;/)[1].matchAll(/'([a-z_]+)'/g)].map((m) => m[1]).filter((k) => !["billing", "other"].includes(k));
  assert.equal(kinds.length, 6);
  for (const k of kinds) assert.ok(labels.requestType({ kind: k, category: "other" }).length > 4 && !/_/.test(labels.requestType({ kind: k })), k);
  assert.equal(labels.requestType({ kind: "cancellation", category: "billing" }), "Cancellation request");
  assert.equal(labels.requestType({ kind: "plan_change", category: "billing" }), "Plan change request");
});

test("a ticket without a kind falls back to its category's words, then to the small dash", () => {
  assert.equal(labels.requestType({ kind: null, category: "texts_email" }), "Texts and email");
  assert.equal(labels.requestType({ metadata: {}, category: "calendar" }), "Calendar and bookings");
  assert.equal(labels.requestType({ kind: "constructor", category: "calls" }), "Calls");
  assert.equal(labels.requestType({ category: null }), "–");
  // the support page's rows carry metadata, the CRM's the kind alone
  assert.equal(labels.requestType({ metadata: { kind: "issue" }, category: "other" }), "Something isn't working");
});

test("the support page shows the kind, and the category beside it when it says more than Other", () => {
  assert.equal(labels.ticketTopic({ metadata: { kind: "issue" }, category: "other" }), "Something isn't working");
  assert.equal(labels.ticketTopic({ metadata: { kind: "issue" }, category: "calls" }), "Something isn't working. Calls");
  assert.equal(labels.ticketTopic({ metadata: {}, category: "other" }), "Other");
  assert.equal(labels.ticketTopic({ category: null }), "");
  for (const f of ["../src/SupportTickets.jsx", "../src/admin/supportKit/TicketView.jsx"]) assert.match(src(f), /\[t\.business_name, ticketTopic\(t\),/, f);
});

test("the CRM's list reads the kind and shows it as Type", () => {
  assert.match(settings, /from\("support_tickets"\)\.select\("id, subject, status, priority, category, kind:metadata->>kind, created_at, resolved_at"\)/);
  assert.match(settings, /\["Type", requestType\]/);
  assert.doesNotMatch(settings, /words\(t\.category\)/);
  assert.match(settings, /\{REQUEST_KINDS\.map\(\(\[k, t\]\) => <option/);
});

const say = (e) => ({ NOT_ALLOWED: "Your role can't change this.", SUBJECT_REQUIRED: "Write a short subject." })[e.message] ?? (/failed to fetch/i.test(e.message) ? "Couldn't reach" : e.message);
const RAW = [
  { code: "23514", message: 'new row for relation "support_tickets" violates check constraint "support_tickets_category_check"' },
  { code: "57014", message: "canceling statement due to statement timeout" },
  { code: "XX000", message: "cache lookup failed for relation 1234" }, { message: "" },
];

test("a failed send is said in words, never the database's own", () => {
  for (const e of RAW) {
    const p = requestProblem(e, say);
    assert.equal(p.message, "Your request wasn't sent. What you typed is still here. Try again.");
    assert.equal(p.unsure, false);
  }
  // a refusal keeps its own words
  assert.equal(requestProblem({ code: "P0001", message: "NOT_ALLOWED" }, say).message, "Your role can't change this.");
  assert.equal(requestProblem({ message: "SUBJECT_REQUIRED" }, say).message, "Write a short subject.");
  // a lost answer may have been sent: say so, so it isn't sent twice
  for (const message of ["TypeError: Failed to fetch", "Load failed", "NetworkError when attempting to fetch resource."]) {
    const p = requestProblem({ message }, say);
    assert.equal(p.unsure, true);
    assert.equal(p.message, "The connection dropped, so your request may or may not have been sent. Look at Your requests, under Help and support, before you try again.");
  }
});

test("sending: the answer comes back, a failure throws the words, a thrown request too", async () => {
  assert.equal(await sendRequest(async (name, args) => ({ data: `${name} ${args.p_kind}`, error: null }), { p_kind: "issue" }, say), "zella_business_request issue");
  await assert.rejects(sendRequest(async () => ({ data: null, error: RAW[0] }), {}, say), /^Error: Your request wasn't sent\./);
  await assert.rejects(sendRequest(async () => { throw new TypeError("Failed to fetch"); }, {}, say), (e) => e.unsure === true && /may or may not/.test(e.message));
});

test("the form keeps the typed text, offers Try again and reads the list again after a lost answer", () => {
  const form = settings.slice(settings.indexOf("function SupportTickets("), settings.indexOf("function SystemStatus("));
  assert.match(form, /label=\{form\.status\.error \? "Try again" : "Send"\}/);
  assert.match(form, /catch \(err\) \{ if \(err\.unsure\) state\.reload\(\); throw err; \}/);
  // useForm changes the values only after the send worked, so a failure leaves them typed
  const kit = src("../src/settings/SettingsKit.jsx");
  const save = kit.slice(kit.indexOf("async function save("), kit.indexOf("const cancel ="));
  assert.ok(save.indexOf("await fn(values)") < save.indexOf("setValues("));
  assert.doesNotMatch(save.slice(save.indexOf("catch (err)")), /setValues\(/);
  // both senders go through it, the cancellation request too; none sends with the plain helper
  assert.equal(settings.match(/sendRequest\(/g).length, 2);
  assert.doesNotMatch(settings, /rpc\("zella_business_request"/);
});
