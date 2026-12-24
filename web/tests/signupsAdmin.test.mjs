// Self signup step 5, the admin approval (ARCHITECTURE §10.21.13; sql/zella_signup_approval.sql): the New signups
// queue and review words and rules (web/src/admin/signups/signups.js), the wiring read from the source (the kit
// components only, the model required, the code dialog, the shell's route), and the applicant's side (the changes
// asked, approved, declined with the refund). node --test web/tests/signupsAdmin.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import {
  APPROVE_CHECKS, EMPTY_WORDS, FILTERS, NOTE_MAX, changeOptions, changesProblem, checksDone, codeOf, declineOptions, declineProblem, decidedElsewhere,
  chosenModelOf, filterOf, jobRows, mergePage, modelLabel, modelOptions, money, needsFreshCode, pageState, planWords, refundWords, signupRefusal, statusBadge, stepBadge,
  validCode, waitBadge,
} from "../src/admin/signups/signups.js";
import { CHANGE_WORDS, askedAreas, askedChanges, changesGo, changesList, refundStatusWords, waitingState } from "../src/signup/signupModel.js";

const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8");
const page = src("admin/signups/SignupsPage.jsx"), review = src("admin/signups/SignupReview.jsx"), api = src("admin/signups/signupsApi.js");
const dash = src("OwnerDashboard.jsx"), checklist = src("signup/SignupChecklist.jsx"), waiting = src("signup/SignupWaiting.jsx"), app = src("signup/SignupApp.jsx");
const sql = readFileSync(new URL("../../sql/zella_signup_approval.sql", import.meta.url), "utf8");

test("the queue's filters, statuses and waiting badge", () => {
  assert.deepEqual(FILTERS.map((f) => f.key), ["waiting", "changes", "approved", "declined", "all"]);
  assert.equal(filterOf("nope"), "waiting");
  assert.deepEqual(statusBadge("submitted"), { tone: "info", label: "Waiting for review" });
  assert.deepEqual(statusBadge("refunded"), { tone: "danger", label: "Declined, refunded" });
  assert.deepEqual(statusBadge("weird"), { tone: "neutral", label: "Unknown" });
  assert.deepEqual(waitBadge(6), { tone: "warning", label: "Waiting 6 min" });
  assert.deepEqual(waitBadge(14), { tone: "danger", label: "Waiting 14 min" });
  assert.deepEqual(waitBadge(125), { tone: "danger", label: "Waiting 2 h 5 min" });
  assert.equal(waitBadge(null), null);
  assert.equal(planWords({ tier: "nova", interval: "monthly" }), "Nova, monthly");
  assert.equal(money(88600), "$886");
  assert.equal(money(88650), "$886.50");
  for (const f of FILTERS) assert.equal(EMPTY_WORDS[f.key].length, 2, f.key);
});

test("states: loading, error with Try again, empty, stale and denied are different", () => {
  assert.equal(pageState({ answer: null, error: null, loading: true }), "loading");
  assert.equal(pageState({ answer: null, error: { message: "boom" }, loading: false }), "error");
  assert.equal(pageState({ answer: { rows: [] }, error: null, loading: false }), "empty");
  assert.equal(pageState({ answer: { rows: [{}] }, error: { message: "x" }, loading: false }), "stale");
  assert.equal(pageState({ answer: null, error: { code: "NOT_ALLOWED" }, loading: false }), "denied");
  // the Signups list (Businesses, Signups, D-348 layout): denied, error with Try again, empty and loading are different
  assert.match(page, /const denied = codeOf\(error\) === "NOT_ALLOWED";/);
  assert.match(page, /StateView state="error"[^>]*onRetry=\{retry\}/);
  assert.match(page, /<Empty>/);
  assert.match(page, /Skeleton/);
});

test("the server's codes, from the message Supabase passes, in words", () => {
  assert.equal(codeOf({ message: "FRESH_CODE_REQUIRED" }), "FRESH_CODE_REQUIRED");
  assert.equal(codeOf({ message: "ADDON_NOT_OFFERED: x" }), "ADDON_NOT_OFFERED");
  assert.equal(codeOf({ code: "P0001", message: "MODEL_REQUIRED" }), "MODEL_REQUIRED");
  assert.equal(codeOf({ message: "Failed to fetch" }), "");
  assert.ok(needsFreshCode({ message: "FRESH_CODE_REQUIRED" }));
  assert.ok(decidedElsewhere({ message: "ALREADY_DECIDED" }));
  assert.match(signupRefusal({ message: "MODEL_REQUIRED", status: 400 }), /Choose the AI model/);
  assert.match(signupRefusal({ message: "OWNER_REQUIRED", status: 400 }), /Only a Zella Voice owner/);
  assert.match(signupRefusal({ message: "Failed to fetch" }), /may or may not have been saved/);
  for (const c of ["NOT_ALLOWED", "OWNER_REQUIRED", "FRESH_CODE_REQUIRED", "MODEL_REQUIRED", "NOT_IN_ALLOWED_LIST", "NEEDS_PASSING_EVAL", "REASON_REQUIRED",
    "CHANGES_REQUIRED", "NOTE_REQUIRED", "NOTE_TOO_LONG", "ALREADY_DECIDED", "WAITING_FOR_CHANGES", "NOT_SUBMITTED", "NOT_FOUND", "INVALID_INPUT"]) {
    assert.ok(sql.includes(`'${c}'`), `the server raises ${c}`);
    assert.ok(!signupRefusal({ message: c, status: 400 }).includes(c), c);
  }
});

test("the AI model is required and comes from the server's approved list (D-337)", () => {
  const models = { default: "claude-example-5", choices: [
    { value: "claude-example-5", is_default: true, eval_state: "passed", eval_at: "2026-12-12T00:00:00Z" },
    { value: "claude-sample-5", eval_state: "none" },
  ] };
  const o = modelOptions(models);
  assert.deepEqual(o.map((r) => [r.value, r.selectable]), [["default", true], ["claude-example-5", true], ["claude-sample-5", false]]);
  assert.equal(modelLabel(models, "default"), "Platform default (Claude Example 5 by Anthropic)");
  assert.match(review, /<FieldLabel htmlFor="ai-model">AI model for this business<\/FieldLabel>/);
  assert.match(review, /aria-required="true"/);
  assert.match(review, /disabled=\{!o\.selectable\}/);
  assert.match(review, /!chosenModel \? "Choose the AI model for this business\."/);
  assert.match(review, /decide\("approve", \{ model, reason: null \}\)/);
});

test("with no platform default set, the default row can't be picked and Approve stays off (#928 review)", () => {
  const none = { default: null, choices: [{ value: "claude-sample-5", eval_state: "passed", eval_at: "2026-12-12T00:00:00Z" }] };
  const o = modelOptions(none);
  assert.deepEqual(o.map((r) => [r.value, r.selectable]), [["default", false], ["claude-sample-5", true]]);
  assert.equal(o[0].badge, "No platform default set");
  assert.equal(chosenModelOf(none, "default"), null);
  assert.equal(chosenModelOf(none, "claude-sample-5")?.value, "claude-sample-5");
  assert.equal(chosenModelOf({ default: "claude-example-5", choices: [] }, "default")?.value, "default");
  assert.equal(chosenModelOf(undefined, "default"), null);
  assert.match(review, /const chosenModel = data \? chosenModelOf\(data\.models, model\) : null;/);
});

test("a page of the list shows only for the request it was asked for (#928 review)", () => {
  const was = { rows: [{ id: "a" }, { id: "b" }], next: "c1", counts: { waiting: 3 } };
  const m = mergePage(was, { rows: [{ id: "b" }, { id: "c" }], next: null, counts: { waiting: 3 } });
  assert.deepEqual(m.rows.map((r) => r.id), ["a", "b", "c"]);
  assert.equal(m.next, null);
  assert.deepEqual(mergePage(null, { rows: [{ id: "x" }] }).rows.map((r) => r.id), ["x"]);
  // the Signups list (D-348 layout) pages with Previous and Next: one request guard for every read, so an answer for an
  // older tab, search or page is dropped, never shown; the page buttons are off while a read is on its way
  assert.match(page, /const mine = \+\+request\.current;\n\s+setLoading\(true\); setError\(null\);/);
  assert.match(page, /listAllSignups\(status, query, PAGE, offset\)\.then\(\(a\) => \{ if \(mine === request\.current\) \{ setAnswer\(\{ \.\.\.a, asked: \{ status, query, offset \} \}\)/);
  assert.match(page, /\.catch\(\(e\) => \{ if \(mine === request\.current\) \{ setError\(e\)/);
  assert.match(page, /disabled=\{loading \|\| !shown\?\.more\}/);
});

test("approve needs the three checks, the model and a six digit code in the dialog", () => {
  assert.equal(APPROVE_CHECKS.length, 3);
  assert.ok(!checksDone({ id: true, real: true }));
  assert.ok(checksDone({ id: true, real: true, answers: true }));
  assert.ok(validCode("123 456"));
  assert.ok(!validCode("12345"));
  assert.match(review, /<Dialog open=\{panel === "approve"\}/);
  assert.match(review, /<CodeField id="approve-code"/);
  assert.match(review, /inputMode="numeric" autoComplete="one-time-code" maxLength=\{6\}/);
  // the checks and the model are in the dialog too, since the header is the only place with the buttons (owner, 21 Dec 2026)
  assert.match(review, /disabled=\{busy \|\| Boolean\(approveBlock\) \|\| !validCode\(code\)\} onClick=\{\(\) => decide\("approve"/);
  // a refused or stale code asks for a new one; the code is checked before anything is sent
  assert.match(review, /needsFreshCode\(e\)\) \{ setCode\(""\); setProblem\("For this decision, enter a new code/);
  assert.match(api, /await verifyMfaCode\(code\)[^\n]*\n\s*return call\("zella_admin_signup_decide"/);
});

// the server's lists (zella_signup_reasons, D-338): the admin picks, never types
const REASONS = {
  changes: [
    { code: "id_photo", area: "id", words: "Your ID photo is hard to read" },
    { code: "business_details", area: "business", words: "Your business details don't match" },
    { code: "greeting", area: "voice", words: "Your greeting needs a change" },
  ],
  decline: [
    { code: "identity", words: "We couldn't verify your identity", note_required: false },
    { code: "other", words: "Other", note_required: true },
  ],
  note_max: 500,
};

test("ask for changes: checkboxes from the server's list, at least one, an optional note up to 500", () => {
  assert.deepEqual(changeOptions(REASONS).map((o) => o.code), ["id_photo", "business_details", "greeting"]);
  assert.deepEqual(changeOptions(null), []);
  assert.equal(NOTE_MAX, 500);
  assert.match(changesProblem([], ""), /at least one/);
  assert.equal(changesProblem(["id_photo"], ""), null);
  assert.equal(changesProblem(["id_photo"], "A short note"), null);
  assert.match(changesProblem(["id_photo"], "x".repeat(501)), /500/);
  for (const c of ["id_photo", "business_details", "business_name", "services", "emergency", "transfer", "greeting", "phone"]) assert.ok(sql.includes(`'code', '${c}'`), c);
  assert.match(review, /<Sheet open=\{panel === "changes"\}/);
  assert.match(review, /changeOptions\(data\.reasons\)\.map/);
  assert.match(review, /<Checkbox checked=\{picked\.includes\(o\.code\)\}/);
  assert.match(review, /decide\("changes_requested", \{ reason: text\.trim\(\) \|\| null, changes: picked \}\)/);
  assert.match(review, /<CodeField id="changes-code"/);
  assert.doesNotMatch(review, /CHANGE_AREAS/);
});

test("decline: one reason from the server's list; Other needs a note; the full refund said", () => {
  assert.deepEqual(declineOptions(REASONS).map((o) => o.code), ["identity", "other"]);
  assert.match(declineProblem(REASONS, "", ""), /Choose a reason/);
  assert.equal(declineProblem(REASONS, "identity", ""), null);
  assert.match(declineProblem(REASONS, "other", ""), /note/);
  assert.equal(declineProblem(REASONS, "other", "We only serve US businesses."), null);
  assert.match(declineProblem(REASONS, "identity", "x".repeat(501)), /500/);
  for (const c of ["identity", "industry", "duplicate", "incomplete", "unsupported", "other"]) assert.ok(sql.includes(`'code', '${c}'`), c);
  assert.match(review, /<Sheet open=\{panel === "decline"\}/);
  assert.match(review, /<RadioGroup value=\{declineCode\}/);
  assert.match(review, /decide\("decline", \{ reason: text\.trim\(\) \|\| null, changes: \{ reason: declineCode \} \}\)/);
  assert.match(review, /Full refund of \$\{money\(pay\.paid_minor\)\} will start/);
  assert.match(review, /Decline and refund/);
  assert.match(signupRefusal({ message: "NOTE_REQUIRED", status: 400 }), /note/);
  assert.equal(refundWords({ state: "sending", amount_minor: 88600 }), "Full refund of $886 started. It usually shows in 5 to 10 business days.");
  assert.equal(refundWords({ state: "processed", amount_minor: 88600 }), "Refunded in full: $886.");
  assert.match(refundWords({ state: "none" }), /nothing to refund/);
});

test("the provisioning panel: the job's steps in order, every state in words", () => {
  const rows = jobRows({ steps: [{ key: "draft", state: "waiting" }, { key: "number", state: "done" }, { key: "two_step_offer", state: "optional" }] });
  assert.deepEqual(rows.map((r) => [r.title, r.state]), [["Copy the details into the business", "waiting"], ["Buy the phone number", "done"],
    ["Owner offered two step sign in (optional)", "optional"]]);
  assert.deepEqual(stepBadge("failed"), { tone: "danger", label: "Failed" });
  assert.deepEqual(stepBadge("waiting"), { tone: "neutral", label: "Waiting" });
  for (const k of ["draft", "number", "receptionist", "number_link", "texting", "automations", "payment", "welcome_email", "go_live_checks", "two_step_offer"]) assert.ok(sql.includes(`'${k}'`), k);
});

test("kit components only, a sidebar item and a route for one signup", () => {
  for (const f of [page, review]) {
    for (const m of f.matchAll(/from "([^"]+)"/g)) {
      const from = m[1];
      assert.ok(from.startsWith("@/components/ui/") || from.startsWith("@/components/zv/") || from === "@/Icon" || from.startsWith(".") || from === "react", `import ${from}`);
    }
  }
  assert.match(review, /from "@\/components\/ui\/sheet"/);
  assert.match(review, /from "@\/components\/ui\/dialog"/);
  assert.match(page, /aria-label="Signup status"/);
  assert.match(page, /from "@\/components\/ui\/table"/);
  // Signups is part of Businesses (D-348 layout): /signups, /signups/<id> and /signups/<id>/<tab>
  assert.match(dash, /\{ label: "Signups", icon: "how_to_reg", path: "\/signups", group: "Businesses", perm: "businesses.view" \}/);
  assert.match(dash, /item\.label === "Signups" && second && UUID_RE\.test\(second\) && !fourth/);
  assert.match(dash, /<SignupsPage itemId=\{itemId\} tab=\{sub\}/);
  // the screens never print a full phone number or email: the server masks them
  assert.doesNotMatch(page + review, /forward_number_e164|\.email\b(?!_masked)/);
});

test("read only for businesses.view; deciding is a Zella Voice owner's; the photo opens with the desk's permission", () => {
  assert.match(sql, /'can_open_id', coalesce\(public\.zella_admin_can\('businesses\.manage'\), false\)/);
  assert.match(review, /<IdCard doc=\{data\.id_document\} canOpen=\{data\.can_open_id === true\} \/>/);
  assert.match(review, /\{canOpen \? <CardAction>/);
  assert.match(review, /Only a Zella Voice owner can approve, ask for changes or decline\. You can read this signup\./);
  assert.match(review, /const canDecide = Boolean\(data\.can_decide\)/);
  assert.match(sql, /if not coalesce\(public\.zella_platform_is_approver\(v_actor\), false\) then raise exception 'OWNER_REQUIRED'/);
  assert.match(sql, /if not public\.zella_signup_fresh_code\(\) then raise exception 'FRESH_CODE_REQUIRED'/);
});

test("the applicant: the changes asked with where to fix each, then Send back for review", () => {
  assert.deepEqual(askedAreas({ items: [{ area: "id" }, { area: "business" }] }), ["id", "business"]);
  // the words the admin picked, never codes (D-338)
  assert.deepEqual(changesList({ changes_requested: { items: [{ code: "id_photo", area: "id", words: "Your ID photo is hard to read" }], note: "Use daylight." } }),
    { items: ["Your ID photo is hard to read"], message: "Use daylight." });
  assert.match(checklist, /x\?\.words \?\? w\?\.label/);
  assert.equal(CHANGE_WORDS.business.step, "business");
  assert.equal(CHANGE_WORDS.id.row, "id");
  const seen = []; const go = (s) => seen.push(s);
  changesGo(go, true)("teach"); changesGo(go, true)("waiting"); changesGo(go, false)("plan");
  assert.deepEqual(seen, ["setup", "waiting", "plan"]);
  assert.match(checklist, /<ChangesAsked changes=\{askedChanges\(data\)\} message=\{changesList\(data\.application\)\.message\} go=\{go\} onFix=\{act\} \/>/);
  assert.match(checklist, /next=\{changes \? "Send back for review" : "Submit for approval"\}/);
  assert.match(app, /const stepProps = \{ \.\.\.props, go: changesGo\(go, status\?\.application\?\.status === "changes_requested"\) \}/);
  assert.match(app, /<SignupChecklist \{\.\.\.props\} \/>/);
});

test("the applicant: approved says the receptionist is getting ready; declined gives the reason and the refund", () => {
  assert.equal(waitingState({ application: null, decided: { status: "approved" } }), "approved");
  assert.match(waiting, /title=\{`\$\{RECEPTIONIST\} is getting ready`\}/);
  assert.match(waiting, /data\.decided\?\.reason/);
  assert.match(waiting, /refundStatusWords\(data\.decided\.refund\)/);
  assert.match(refundStatusWords({ state: "sending", amount_minor: 88600 }), /full refund of \$886 has started, the setup fee included/);
  assert.match(refundStatusWords({ state: "processed", amount_minor: 88600 }), /is done/);
});

test("D-340: the card hold and automatic approval, in words for the reviewer", async () => {
  const m = await import("../src/admin/signups/signups.js");
  assert.deepEqual(m.holdBadge({ state: "held", hours_left: 30 }), { tone: "warning", label: "Hold ends in 30 hours" });
  assert.deepEqual(m.holdBadge({ state: "ending", hours_left: 5 }), { tone: "danger", label: "Hold ends in 5 hours" });
  assert.deepEqual(m.holdBadge({ state: "held", hours_left: 100 }), { tone: "info", label: "Hold ends in 4 days" });
  assert.deepEqual(m.holdBadge({ state: "captured" }), { tone: "success", label: "Charged" });
  assert.equal(m.holdBadge(null), null);
  assert.equal(m.holdLine({ state: "held", amount_minor: 124800 }), "$1,248 held on the card, not charged. It's charged when you approve and released if you decline.");
  assert.equal(m.holdLine({ state: "released", released_reason: "decline" }), "Released because the signup was declined. Nothing was charged.");
  assert.equal(m.AUTO_BADGE.label, "Approved automatically");
  assert.match(m.signupRefusal({ message: "HOLD_RELEASED" }), /pays again/);
  const review = readFileSync(new URL("../src/admin/signups/SignupReview.jsx", import.meta.url), "utf8");
  assert.match(review, /Why this waits for a person/);
  assert.match(review, /Fraud check by Stripe, the payment service/);
  assert.match(review, /Free email address\. A note only; it doesn't block approval\./);
  assert.match(review, /Declining releases the hold\./);
});

test("the changes asked come from one place: the answer's own changes, else the application's (#928 review)", () => {
  const items = [{ area: "id", words: "Your ID photo is hard to read" }];
  // the checklist answer without its own `changes`: the application's changes_requested still shows and reopens
  const fromApp = { application: { status: "changes_requested", changes_requested: { items, message: "Please retake it" } } };
  assert.deepEqual(askedChanges(fromApp), { items, message: "Please retake it" });
  assert.deepEqual(askedAreas(askedChanges(fromApp)), ["id"]);
  assert.deepEqual(askedChanges({ changes: { items: [] }, application: { changes_requested: { items } } }), { items: [] });
  assert.equal(askedChanges({}), null);
  // the list shown and the areas reopened read the same helper
  const c = src("signup/SignupChecklist.jsx");
  assert.match(c, /<ChangesAsked changes=\{askedChanges\(data\)\}/);
  assert.match(c, /askedAreas\(askedChanges\(data\)\)/);
  assert.doesNotMatch(c, /changes=\{data\.changes\}/);
});
