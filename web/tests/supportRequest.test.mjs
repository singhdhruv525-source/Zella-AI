// A help request from the CRM's Settings (22 Dec 2026): what was asked shows in words, not as the ticket's category
// (every one of the four help kinds is stored as "other"), and a failed send says so in words, keeps the typed text and
// offers Try again. The database side: tests/business_request_category/run.sh.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import * as labels from "../src/supportLabels.js";
import * as request from "../src/settings/supportRequest.js";
const { checkRequest, requestProblem, sendRequest } = request;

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
});

const LOST_ERRORS = ["TypeError: Failed to fetch", "Load failed", "NetworkError when attempting to fetch resource."];
// a server that answers send and find from lists, and what was asked of it
function server({ send = [], find = [] }) {
  const log = [];
  const next = (list) => { const a = list.length > 1 ? list.shift() : list[0]; if (a instanceof Error) throw a; return a; };
  return { log, say, pause: async () => { log.push("wait"); },
    call: async (name, args) => { log.push(["send", name, args.p_details.ref, args.p_details.urgent]); return next(send); },
    find: async (ref) => { log.push(["find", ref]); return next(find); } };
}
const outcome = async (promise) => { try { return { ok: await promise }; } catch (e) { return { message: e.message, unsure: e.unsure, last: e.last }; } };
const quiet = ({ message, unsure }) => ({ message, unsure });
const ARGS = { p_business_id: "b", p_kind: "issue", p_details: { urgent: true } };

test("sending: the answer comes back, with a reference of its own stored beside what was asked", async () => {
  const s = server({ send: [{ data: "id-1", error: null }] });
  assert.deepEqual(await sendRequest(s, ARGS), { arrived: false });
  const [kind, name, ref, urgent] = s.log[0];
  assert.deepEqual([kind, name, urgent, s.log.length], ["send", "zella_business_request", true, 1]);
  assert.match(ref, /^[0-9a-f-]{36}$/);
  assert.deepEqual(ARGS.p_details, { urgent: true }, "the form's own values are not changed");
});

test("a definite failure throws its words and never looks for the request", async () => {
  const s = server({ send: [{ data: null, error: RAW[0] }] });
  const r = await outcome(sendRequest(s, ARGS));
  assert.deepEqual(quiet(r), { message: "Your request wasn't sent. What you typed is still here. Try again.", unsure: false });
  assert.equal(s.log.length, 1);
});

test("a lost answer is looked up by its reference before anything is offered", async () => {
  for (const message of LOST_ERRORS) for (const send of [{ data: null, error: { message } }, new TypeError(message)]) {
    // it arrived
    let s = server({ send: [send], find: [{ data: [{ id: "t" }], error: null }] });
    assert.deepEqual(await sendRequest(s, ARGS), { arrived: true });
    assert.equal(s.log[1][1], s.log[0][2], "looked up by the reference that was sent");
    // a gateway that gave up is a lost answer too
    s = server({ send: [{ status: 504, error: { message: "<html>Gateway timeout</html>" } }], find: [{ data: [{ id: "t" }] }] });
    assert.deepEqual(await sendRequest(s, ARGS), { arrived: true });
    // it arrived a moment later
    s = server({ send: [send], find: [{ data: [], error: null }, { data: [{ id: "t" }], error: null }] });
    assert.deepEqual(await sendRequest(s, ARGS), { arrived: true });
    // it didn't: looked for twice, then Try again is right
    s = server({ send: [send], find: [{ data: [], error: null }] });
    assert.deepEqual(quiet(await outcome(sendRequest(s, ARGS))), { message: "The connection dropped and your request didn't arrive. What you typed is still here. Try again.", unsure: false });
    assert.deepEqual(s.log.slice(1).map((x) => (x === "wait" ? x : x[0])), ["find", "wait", "find"]);
    // the list can't be read: it is not known, and the reference is kept to check again
    for (const bad of [{ data: null, error: { message: "Failed to fetch" } }, new TypeError("Load failed")]) {
      s = server({ send: [send], find: [bad] });
      const r = await outcome(sendRequest(s, ARGS));
      assert.equal(r.message, "The connection dropped and Your requests can't be read, so we can't tell if your request was sent. What you typed is still here. Check again before you send it.");
      assert.equal(r.unsure, true);
      assert.equal(r.last.ref, s.log[0][2]);
    }
  }
});

test("Check again only looks, it never sends", async () => {
  const last = { ref: "ref-1", key: "k" };
  let s = server({ find: [{ data: [{ id: "t" }], error: null }] });
  assert.deepEqual(await checkRequest(s, last), { arrived: true });
  assert.deepEqual(s.log, [["find", "ref-1"]]);
  // the connection comes back between the two looks
  s = server({ find: [new TypeError("Load failed"), { data: [{ id: "t" }] }] });
  assert.deepEqual(await checkRequest(s, last), { arrived: true });
  // the second look fails: not known, never "didn't arrive"
  s = server({ find: [{ data: [] }, { error: { message: "Failed to fetch" } }] });
  assert.equal((await outcome(checkRequest(s, last))).unsure, true);
  s = server({ find: [{ data: [], error: null }] });
  assert.equal((await outcome(checkRequest(s, last))).unsure, false);
  s = server({ find: [{ data: null, error: { message: "Failed to fetch" } }] });
  assert.deepEqual([(await outcome(checkRequest(s, last))).unsure, s.log.some((x) => x[0] === "send")], [true, false]);
});

test("Try again sends the same reference, so the server answers the first one if it arrived after all", async () => {
  const gone = { error: { message: "Load failed" } };
  for (const send of [gone, { error: RAW[0] }]) {
    const first = server({ send: [send], find: [{ data: [] }] });
    const { last } = await outcome(sendRequest(first, ARGS));
    const again = server({ send: [{ data: "id-1", error: null }] });
    await sendRequest(again, ARGS, last);
    assert.equal(again.log[0][2], first.log[0][2]);
    // changed words are another request, never answered with the old one
    const changed = server({ send: [{ data: "id-2", error: null }] });
    await sendRequest(changed, { ...ARGS, p_subject: "Something else" }, last);
    assert.notEqual(changed.log[0][2], first.log[0][2]);
  }
  // Check again that finds nothing keeps the reference for Try again
  const r = await outcome(checkRequest(server({ find: [{ data: [] }] }), { ref: "ref-1", key: "k" }));
  assert.deepEqual([r.unsure, r.last], [false, { ref: "ref-1", key: "k" }]);
  assert.equal(settings.match(/requestOnce\(requestIo\(w[^;]*, last, unsure,/g).length, 2, "both senders pass the last one on");
});

test("the cancellation dialog has its own words: the reason is kept, nothing sends the owner away from it", async () => {
  const kept = "Your reason is still here.";
  for (const s of [server({ send: [{ error: RAW[0] }] }), server({ send: [{ error: { message: "Load failed" } }], find: [{ data: [] }] }), server({ send: [{ error: { message: "Load failed" } }], find: [{ error: { message: "Load failed" } }] })]) {
    const { message } = await outcome(sendRequest({ ...s, kept }, ARGS));
    assert.match(message, /Your reason is still here\./);
    assert.doesNotMatch(message, /What you typed|Look at|Help and support/);
  }
  const dialog = settings.slice(settings.indexOf("function Cancellation("), settings.indexOf("/* ---------- 6. Calendar"));
  assert.match(dialog, /kept: "Your reason is still here\."/);
  assert.match(dialog, /confirmLabel=\{unsure \? "Check again" : failed \? "Try again" : "Send request"\}/);
  // closed and opened again, it shows the same reason, which can't be changed while it may have been sent
  assert.match(dialog, /reasonText=\{typed\} reasonLocked=\{unsure\}/);
});

test("the form: Send, then Try again only after a definite failure, Check again while it isn't known", () => {
  const form = settings.slice(settings.indexOf("function SupportTickets("), settings.indexOf("function SystemStatus("));
  assert.match(form, /label=\{unsure \? "Check again" : form\.status\.error \? "Try again" : "Send"\}/);
  // while it is sent, and while it isn't known, the typed text is shown but can't be changed or thrown away
  assert.match(form, /const locked = unsure \|\| form\.busy;/);
  assert.equal(form.match(/(disabled|readOnly)=\{locked\}/g).length, 4);
  assert.match(form, /<SaveBar form=\{form\} locked=\{unsure\}/);
  assert.doesNotMatch(form, /unsure = [^;]*status\.error/, "Cancel clears the message, never what isn't known");
  // useForm changes the values only after the send worked, so a failure leaves them typed
  const kit = src("../src/settings/SettingsKit.jsx");
  const save = kit.slice(kit.indexOf("async function save("), kit.indexOf("const cancel ="));
  assert.ok(save.indexOf("await fn(values)") < save.indexOf("setValues("));
  assert.doesNotMatch(save.slice(save.indexOf("catch (err)")), /setValues\(/);
  assert.equal(settings.match(/requestOnce\(/g).length, 2);
  assert.doesNotMatch(settings, /rpc\("zella_business_request"/);
});

const GONE = { error: { message: "Load failed" } };
test("a request that may have been sent is kept outside the page: no way back sends another beside it", async () => {
  const { heldRequest, requestOnce } = request;
  const typed = { subject: "Help", description: "Words" };
  const first = server({ send: [GONE], find: [GONE] });
  const r = await outcome(requestOnce(first, "u:b:support", { args: ARGS, typed }));
  assert.equal(r.unsure, true);
  assert.deepEqual(heldRequest("u:b:support"), { last: r.last, typed, message: r.message });
  // another person, business or form never sees it
  for (const n of ["v:b:support", "u:c:support", "u:b:cancellation"]) assert.equal(heldRequest(n), null);
  // the page was left and opened again, and forgot everything: other words still only look for the first one
  const back = server({ send: [{ data: "id-2" }], find: [GONE] });
  assert.equal((await outcome(requestOnce(back, "u:b:support", { args: { ...ARGS, p_subject: "Other" }, typed: {} }))).unsure, true);
  assert.deepEqual(back.log, [["find", r.last.ref], "wait", ["find", r.last.ref]]);
  assert.deepEqual(heldRequest("u:b:support").typed, typed, "what was sent is what is kept");
  // it isn't there: let go, and Try again carries its reference
  assert.equal((await outcome(requestOnce(server({ find: [{ data: [] }] }), "u:b:support", { args: ARGS, typed, last: r.last, unsure: true }))).unsure, false);
  assert.equal(heldRequest("u:b:support"), null);
  const again = server({ send: [{ data: "id-1" }] });
  await requestOnce(again, "u:b:support", { args: ARGS, typed, last: r.last });
  assert.equal(again.log[0][2], r.last.ref);
});

test("left while it is being sent: kept from the start, let go once it is answered", async () => {
  const { heldRequest, requestOnce } = request;
  let answer; const s = server({ find: [{ data: [{ id: "t" }] }] });
  s.call = () => new Promise((done) => { answer = done; });
  const going = requestOnce(s, "u:b:issue", { args: ARGS, typed: { subject: "S" } });
  const now = heldRequest("u:b:issue");
  assert.match(now.message, /^Your last request may already have been sent\. .* Check again before you send it\.$/);
  // the page that came back looks for it, even after the first one was answered and let go
  answer({ data: "id-1", error: null }); await going;
  assert.equal(heldRequest("u:b:issue"), null);
  const late = server({ send: [{ data: "id-2" }], find: [{ data: [{ id: "t" }] }] });
  assert.deepEqual(await requestOnce(late, "u:b:issue", { args: ARGS, typed: {}, last: now.last, unsure: true }), { arrived: true });
  assert.deepEqual(late.log, [["find", now.last.ref]]);
  // refused: nothing is kept
  await outcome(requestOnce(server({ send: [{ error: RAW[0] }] }), "u:b:issue", { args: ARGS, typed: {} }));
  assert.equal(heldRequest("u:b:issue"), null);
});

// CodeAnt on #959: two visits to one form can both be waiting for an answer about the same request
const later = () => { let done; const promise = new Promise((d) => { done = d; }); return { promise, done }; };
test("a look up that ends after the send was let go still keeps the form locked when nothing is known", async () => {
  const { heldRequest, requestOnce } = request, name = "u:b:late1", typed = { subject: "S" };
  const send = later(), look = later();
  const s = server({ find: [{ data: [] }] }); s.call = () => send.promise;
  const going = outcome(requestOnce(s, name, { args: ARGS, typed }));
  const { last } = heldRequest(name);
  const back = server({}); back.find = () => look.promise;
  const checking = outcome(requestOnce(back, name, { args: ARGS, typed, last, unsure: true }));
  // the send's own answer was lost and its look up found nothing yet, while the second visit is still looking
  send.done(GONE); assert.equal((await going).unsure, false);
  assert.equal(heldRequest(name)?.last.ref, last.ref, "kept while someone is still looking for it");
  look.done(GONE); assert.equal((await checking).unsure, true);
  assert.deepEqual([heldRequest(name).last.ref, heldRequest(name).typed], [last.ref, typed]);
  await outcome(requestOnce(server({ find: [{ data: [] }] }), name, { args: ARGS, typed }));
  assert.equal(heldRequest(name), null);
});

test("a request known to have arrived is never locked again by a later look up that couldn't read the list", async () => {
  const { heldRequest, requestOnce } = request, name = "u:b:late2";
  const send = later(), look = later();
  const s = server({}); s.call = () => send.promise;
  const going = requestOnce(s, name, { args: ARGS, typed: {} });
  const { last } = heldRequest(name);
  const back = server({}); back.find = () => look.promise;
  const checking = requestOnce(back, name, { args: ARGS, typed: {}, last, unsure: true });
  send.done({ data: "id-1", error: null }); assert.deepEqual(await going, { arrived: false });
  look.done(GONE); assert.deepEqual(await checking, { arrived: true }, "the send's own answer settles it");
  assert.equal(heldRequest(name), null);
});

test("a look up that finds nothing while the send is still on its way never says it didn't arrive", async () => {
  const { heldRequest, requestOnce } = request, name = "u:b:late3";
  const send = later(); const s = server({ find: [{ data: [] }] }); s.call = () => send.promise;
  const going = requestOnce(s, name, { args: ARGS, typed: {} });
  const { last } = heldRequest(name);
  const r = await outcome(requestOnce(server({ find: [{ data: [] }] }), name, { args: ARGS, typed: {}, last, unsure: true }));
  assert.equal(r.unsure, true);
  assert.match(r.message, /may already have been sent\. What you typed is still here\. Check again/);
  assert.equal(heldRequest(name).last.ref, last.ref);
  send.done({ data: "id-1", error: null }); await going;
  assert.equal(heldRequest(name), null);
});

test("every form that can send is told whose it is: a request is kept for one person, business and form", () => {
  const uses = [...settings.matchAll(/\(([^()]*)\) => <(SupportTickets|Cancellation) ([^>]*)\/>/g)];
  assert.equal(uses.length, 3);
  for (const [, arg, form, props] of uses) assert.match(props, /userId=\{c\.userId\}/, `${form} (${arg}) ${props}`);
  assert.equal(settings.match(/const name = `\$\{userId\}:\$\{w\.id\}:/g).length, 2);
});

// CodeAnt on #959: what was sent can be read and reached by keyboard while it can't be changed, and a failed cancellation
// closed and opened again still says so
test("locked words are read only, not disabled, and a failed cancellation keeps its words and Try again", () => {
  const kit = readFileSync(new URL("../src/settings/SettingsKit.jsx", import.meta.url), "utf8");
  assert.match(kit, /<textarea rows=\{2\} value=\{why\}[^>]*?>[^>]*? readOnly=\{busy \|\| reasonLocked\} autoFocus \/>/);
  assert.match(kit, /const \[error, setError\] = useState\(errorText\);/);
  assert.equal(settings.match(/maxLength=\{(200|5000)\} readOnly=\{locked\}/g)?.length, 2);
  const cancel = settings.slice(settings.indexOf("function Cancellation("), settings.indexOf("/* ---------- 6."));
  assert.match(cancel, /setFailed\(err\.unsure \? "" : err\.message\);/);
  assert.match(cancel, /errorText=\{failed\}/);
  assert.match(cancel, /onClose=\{\(\) => setOpen\(false\)\}/);
});

// CodeAnt on #959: a reason edited in the dialog after a failed try was lost when the dialog closed
test("what is typed in the cancellation dialog is kept as it is typed, not only when it is sent", () => {
  const kit = readFileSync(new URL("../src/settings/SettingsKit.jsx", import.meta.url), "utf8");
  assert.match(kit, /onChange=\{\(e\) => \{ setWhy\(e\.target\.value\); onReason\?\.\(e\.target\.value\); \}\}/);
  assert.match(settings, /reasonText=\{typed\} reasonLocked=\{unsure\} errorText=\{failed\} onReason=\{setTyped\}/);
  // every dialog that opens with an earlier reason keeps its edits too
  assert.equal(settings.match(/reasonText=/g).length, settings.match(/onReason=/g).length);
});

test("BusinessSettings.jsx imports every React hook it uses", () => {
  const imported = settings.match(/^import \{([^}]+)\} from "react";/m)[1].split(",").map((x) => x.trim());
  const used = new Set([...settings.matchAll(/(?<![\w.])(useState|useEffect|useRef|useMemo|useCallback|useId)\(/g)].map((m) => m[1]));
  assert.deepEqual([...used].filter((h) => !imported.includes(h)), []);
});

test("the Support page's phone rows say what was asked too, and wrap instead of cutting the assignee and time off", () => {
  assert.match(src("../src/styles/phone-nav.css"), /\.pn-item \.pn-main small\.wrap \{ white-space: normal; overflow-wrap: anywhere; \}/);
  assert.match(src("../src/SupportTickets.jsx"), /<small className="wrap">\{\[t\.business_name, ticketTopic\(t\), t\.assignee \?\? "Not assigned", timeAgo\(t\.created_at\)\]\.filter\(Boolean\)\.join\("\. "\)\}<\/small>/);
});
