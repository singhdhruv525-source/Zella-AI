// The sign-up conformance audit's fixes (21 Dec 2026; D-339): no email promises the server didn't make, the server's
// total on Review, the changes list with "Send back for review", editing after payment with the plan locked, the phone
// save, the step number's contrast, the owner calling the receptionist, "Saved just now" only after a save, the kit period switch,
// the ID upload choice, a call demo that stops, and cards only. node --test web/tests/signupAuditFixes.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { changesList, checklistRows, decidePage, phoneChanged, signupError } from "../src/signup/signupModel.js";
import * as model from "../src/signup/signupModel.js";

const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8");
const SIGNUP = readdirSync(new URL("../src/signup/", import.meta.url)).filter((f) => /\.(jsx?|mjs)$/.test(f));

test("no screen says an email was sent: the server sends none from these steps", () => {
  // the 6 digit sign in code is sent by Supabase Auth, so the account step may say so; nothing else may
  const claim = /\b(we emailed|we('|’)ll email|we email you|in your email|on its way to your email|emailed the details|email you (at|when|the))/i;
  for (const f of SIGNUP.filter((x) => x !== "SignupAccount.jsx")) {
    const s = src(`signup/${f}`);
    assert.doesNotMatch(s, claim, `${f} promises an email`);
  }
  const pay = checklistRows({}).find((r) => r[0] === "payment");
  assert.match(pay[2], /receipt in Billing/);
  assert.doesNotMatch(signupError({ message: "PAYMENT_HELD" }), /email/i);
  assert.doesNotMatch(signupError({ message: "ALREADY_SUBMITTED" }), /email/i);
});

test("Review's total is the server's quote, never a sum made in the browser", () => {
  assert.equal(model.totals, undefined, "the browser total is gone");
  const plan = src("signup/SignupPlan.jsx");
  assert.match(plan, /signupPayPreview\(/);
  assert.match(plan, /quoteLines\(/);
  assert.doesNotMatch(plan, /\btotals\(/);
  // the add-ons follow the billing period
  assert.match(plan, /billed yearly/);
  assert.match(plan, /charged monthly/);
});

test("changes asked: the list reaches the checklist and the Waiting screen, with Send back for review", () => {
  assert.deepEqual(changesList({ changes_requested: ["Add your Saturday hours"], changes_message: "Please add your weekend hours." }),
    { items: ["Add your Saturday hours"], message: "Please add your weekend hours." });
  assert.deepEqual(changesList({ changes_requested: { items: [{ text: "A clearer ID photo" }, { title: "Your hours" }], message: "Two things" } }),
    { items: ["A clearer ID photo", "Your hours"], message: "Two things" });
  assert.deepEqual(changesList({ changes_requested: null }), { items: [], message: "" });
  assert.deepEqual(changesList({ changes_requested: [" ", 4, null] }), { items: [], message: "" });
  for (const f of ["SignupChecklist.jsx", "SignupWaiting.jsx"]) {
    const s = src(`signup/${f}`);
    assert.match(s, /changesList\(/, `${f} shows the list`);
    assert.match(s, /Send back for review/, `${f} offers Send back for review`);
  }
  assert.match(src("signup/SignupWaiting.jsx"), /submitSignup\(/);
});

test("after payment the earlier steps stay open, the plan is locked and the review is closed (D-339)", () => {
  const status = (st) => ({ available: true, application: { status: st }, next: "wait" });
  for (const st of ["paid", "held", "checklist_done", "changes_requested"]) {
    for (const step of ["consent", "business", "teach", "voice", "plan"]) assert.deepEqual(decidePage(step, { signedIn: true, status: status(st) }), { page: step });
    assert.deepEqual(decidePage("review", { signedIn: true, status: status(st) }), { page: "setup", redirect: "/signup/checklist" });
  }
  assert.deepEqual(decidePage("business", { signedIn: true, status: status("submitted") }), { page: "waiting", redirect: "/signup/status" });
  assert.match(src("signup/SignupPlan.jsx"), /Your plan is set\. You can change it from Billing once you're live\./);
  assert.match(signupError({ message: "UNDER_REVIEW" }), /We're reviewing your business/);
  assert.match(signupError({ message: "STEP_CLOSED" }), /Your plan is set/);
  // the checklist links back to the answers that can still change
  const ck = src("signup/SignupChecklist.jsx");
  for (const step of ["business", "teach", "voice"]) assert.match(ck, new RegExp(`go\\("${step}"\\)`));
});

test("keep my number: a new phone company or forwarding choice is saved even when the number isn't typed again", () => {
  const saved = { choice: "keep", number_masked: "(•••) •••-0142", carrier: "att", forward_when: "always" };
  assert.equal(phoneChanged(saved, { pick: "keep", number: "", carrier: "att", when: "always" }), false);
  assert.equal(phoneChanged(saved, { pick: "keep", number: "", carrier: "verizon", when: "always" }), true);
  assert.equal(phoneChanged(saved, { pick: "keep", number: "", carrier: "att", when: "no_answer" }), true);
  assert.equal(phoneChanged(saved, { pick: "keep", number: "5125550199", carrier: "att", when: "always" }), true);
  assert.equal(phoneChanged(saved, { pick: "new", number: "", carrier: "att", when: "always" }), true);
  assert.equal(phoneChanged(null, { pick: "keep", number: "", carrier: "att", when: "always" }), true);
  const ck = src("signup/SignupChecklist.jsx");
  assert.match(ck, /phoneChanged\(/);
  assert.doesNotMatch(ck, /if \(pick === "keep" && kept && !number\) \{ onBack\(\); return; \}/);
  // with the number left blank the server keeps the stored one
  assert.match(ck, /keep_number/);
});

test("the step now: midnight behind the number, coral only as a ring (white on coral is 3.3:1)", () => {
  for (const f of ["SignupFrame.jsx", "SignupWaiting.jsx"]) {
    const s = src(`signup/${f}`);
    assert.doesNotMatch(s, /tw:bg-\[var\(--zella-live\)\] tw:text-\[var\(--zella-on-primary\)\]/, f);
    assert.match(s, /tw:bg-\[var\(--zella-primary\)\] tw:text-\[var\(--zella-on-primary\)\] tw:ring-2 tw:ring-\[var\(--zella-live\)\]/, f);
  }
});

test("the test call: the owner calls the receptionist from their own phone, no number asked for", () => {
  const api = src("signup/signupApi.js");
  assert.match(api, /requestTestCall = \(\) => rpc\("zella_signup_test_call_request"\)/);
  const ck = src("signup/SignupChecklist.jsx");
  assert.match(ck, /Call \$\{RECEPTIONIST\} from your phone/);
  assert.doesNotMatch(ck, /RECEPTIONIST\} calls (you|your phone)/);
  assert.doesNotMatch(ck, /ck-call-phone/);
  assert.doesNotMatch(ck, /requestTestCall\([^)]/);
  const call = checklistRows({ test_call: { state: "requested" } }).find((r) => r[0] === "test_call");
  assert.doesNotMatch(call[2], /RECEPTIONIST\} calls/);
  assert.match(call[2], /from your phone/);
});

test("a new number: only the area code is noted; the number is picked and bought at approval", () => {
  const ck = src("signup/SignupChecklist.jsx");
  assert.match(ck, /We note your area code\. Your number is picked and bought when Zella Voice approves your business\./);
  assert.doesNotMatch(ck, /We hold/);
});

test("Saved just now only after a save in this visit; what was saved before says Saved", () => {
  const frame = src("signup/SignupFrame.jsx");
  assert.match(frame, /state === "stored"/);
  assert.match(frame, />Saved<\/span>/);
  for (const f of ["SignupPlan.jsx", "SignupSteps.jsx"]) assert.doesNotMatch(src(`signup/${f}`), /saved=\{saved \? "saved"/, f);
  assert.match(src("signup/SignupTeach.jsx"), /Object\.keys\(states\)\.length \? "saved" : Object\.keys\(stored\)\.length \? "stored"/);
});

test("the billing period switch is the kit RadioGroup (arrow keys come with it)", () => {
  const plan = src("signup/SignupPlan.jsx");
  assert.match(plan, /from "@\/components\/ui\/radio-group"/);
  assert.doesNotMatch(plan, /role="radiogroup"/);
});

test("the ID: take a photo, or upload a file from the device", () => {
  const ck = src("signup/SignupChecklist.jsx");
  assert.match(ck, /Take a photo/);
  assert.match(ck, /Upload a file/);
  // the camera input and the file input are separate, so a phone can still pick a saved file
  assert.equal((ck.match(/capture="environment"/g) ?? []).length, 1);
  assert.equal((ck.match(/type="file"/g) ?? []).length, 2);
});

test("the call demo plays once, then offers Play again outside the hidden picture", () => {
  const demo = src("auth/LiveCallDemo.jsx");
  assert.doesNotMatch(demo, /% FRAMES/);
  assert.match(demo, /onDone/);
  const split = src("auth/AuthSplit.jsx");
  assert.match(split, /Play again/);
  // the button is outside the aria-hidden panel body, so it can be reached and read
  const hidden = split.indexOf('aria-hidden="true"');
  const body = split.slice(hidden, split.indexOf("</div>\n", split.indexOf("zv-auth-foot")));
  assert.doesNotMatch(body, /Play again/);
});

test("Welcome's voice sample waits: the sample service needs a signed in person, so it is noted for later", () => {
  assert.doesNotMatch(src("signup/SignupWelcome.jsx"), /voice-sample|voiceSample/);
  assert.match(readFileSync(new URL("../../docs/ARCHITECTURE.md", import.meta.url), "utf8"), /Welcome voice sample[^\n]*deferred/i);
});

test("cards only: the Payment Element is told, and the server's session says so (D-329's words say saved card)", () => {
  assert.match(src("signup/signupStripe.js"), /cards only/i);
  assert.match(readFileSync(new URL("../../sql/zella_signup_checkout.sql", import.meta.url), "utf8"), /'payment_method_types', jsonb_build_array\('card'\)/);
});
