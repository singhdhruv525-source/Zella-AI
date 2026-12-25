// The Siva page's words and rules (D-380): web/src/siva. The database side: tests/siva_page/run.sh.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { changeSentence, changeWords, changesOf, draftRows, refused, tabHref, tabIn, transferNumber, transferWords, usNumber, weekStats } from "../src/siva/sivaModel.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");
const LIVE = { name: "Siva", voice_id: null, greeting: null, personality: "warm", tone: "", system_prompt: "Greet callers.", escalation_rules: { transfer_enabled: true, transfer_number: "+12125550119", after_hours_mode: "take_message", triggers: ["upset_customer"] }, knowledge_base: { restrictions: ["Give medical advice"], faqs: [1] } };

test("what counts as a change is the same answer the database gives", () => {
  const cases = JSON.parse(readFileSync(new URL("../../tests/siva_page/changes.json", import.meta.url), "utf8"));
  assert.ok(cases.length >= 8);
  for (const c of cases) assert.deepEqual(changesOf(c.was, c.now), c.says, c.why);
});

test("changes are counted and said by what the page calls them, never by a setting's own name", () => {
  const next = { ...LIVE, personality: "calm", tone: "x", greeting: "Hello", escalation_rules: { ...LIVE.escalation_rules, after_hours_mode: "book_only" } }, keys = changesOf(LIVE, next);
  assert.deepEqual(changeWords(keys), ["After hours", "Greeting", "Tone"]);
  assert.equal(changeSentence(keys), "After hours, greeting and tone changed");
  assert.equal(changeSentence([]), ""); assert.equal(changeSentence(["voice_id"]), "Voice changed");
  assert.equal(changeSentence(["goals", "appointment_rules.notes", "appointment_rules.buffer_minutes"]), "Other settings and booking rules changed");
});

test("the draft beside what is live, in words", () => {
  const rows = draftRows(LIVE, { ...LIVE, voice_id: "v1", greeting: "Hello, an AI here.", escalation_rules: { ...LIVE.escalation_rules, triggers: ["billing_question"] }, goals: { x: 1 } }, [{ id: "v1", name: "Katie" }]);
  assert.deepEqual(rows, [["Transfer reasons", "Upset caller", "Billing or payment question"], ["Other settings", null, null], ["Greeting", "The standard greeting", "Hello, an AI here."], ["Voice", "Zella Voice default", "Katie"]]);
  assert.deepEqual(draftRows(LIVE, LIVE, []), []);
  assert.deepEqual(draftRows(LIVE, { escalation_rules: { ...LIVE.escalation_rules, transfer_number: "+12125550177" } }, []), [["Transfer number", "(212) 555-0119", "(212) 555-0177"]]);
});

test("the addresses: the knowledge base keeps its own, which the whole team can open", () => {
  assert.deepEqual(["overview", "rules", "knowledge", "versions"].map((t) => tabHref("/app", t)), ["/app/receptionist", "/app/receptionist?tab=rules", "/app/knowledge", "/app/receptionist?tab=versions"]);
  assert.deepEqual([["receptionist", ""], ["receptionist", "?tab=rules"], ["receptionist", "?tab=knowledge"], ["receptionist", "?tab=x"], ["knowledge", "?tab=rules"]].map(([p, q]) => tabIn(p, q)), ["overview", "rules", "overview", "overview", "knowledge"]);
});

test("a US number however it is typed, and nothing else", () => {
  for (const n of ["(212) 555-0119", "212 555 0119", "1-212-555-0119", "+12125550119"]) assert.equal(usNumber(n), "+12125550119", n);
  for (const n of ["", null, "555-0119", "+442071838750", "012 555 0119", "212555011912"]) assert.equal(usNumber(n), null, String(n));
});

test("the number calls are transferred to is the one the database uses (zella_transfer_destination), in Settings and on the page", () => {
  const OWN = "+12125550120", older = { transfer_enabled: true, transfer_number: "", transfer_to: { type: "phone_number", phone: "+12125550133" } }, toOwn = { transfer_enabled: true, transfer_number: "", transfer_route: "fallback", fallback_number: OWN };
  assert.equal(transferNumber(LIVE.escalation_rules), "+12125550119", "the transfer number");
  assert.equal(transferNumber(older), "+12125550133", "else the older transfer_to.phone");
  assert.equal(transferNumber({ ...older, transfer_number: "+12125550119" }), "+12125550119", "the transfer number comes first");
  assert.equal(transferNumber(toOwn), OWN, "the route sends them to the fallback number");
  assert.equal(transferNumber({ ...older, transfer_route: "fallback", fallback_number: OWN }), OWN, "also with a transfer number");
  assert.equal(transferNumber({ ...older, transfer_route: "fallback", fallback_number: "" }), "+12125550133", "a fallback route with no fallback number: the transfer number");
  assert.equal(transferNumber({ ...toOwn, fallback_number: "+12125550999" }, OWN), OWN, "a draft's rules: the fallback number that is live");
  assert.equal(transferNumber({ ...older, transfer_route: "primary", fallback_number: OWN }), "+12125550133");
  for (const none of [undefined, null, {}, { transfer_enabled: true }, { transfer_enabled: true, transfer_route: "fallback" }, { transfer_number: "", transfer_to: { phone: "" } }]) assert.equal(transferNumber(none), "", JSON.stringify(none));
  // Settings, "Passing calls to a person"
  assert.equal(transferWords(LIVE.escalation_rules), "To +12125550119");
  assert.equal(transferWords(older), "To +12125550133", "said Off before");
  assert.equal(transferWords({ ...toOwn, transfer_open_hours_only: true }), `To ${OWN} during opening hours`, "said Off before");
  for (const off of [{ ...LIVE.escalation_rules, transfer_enabled: false }, { ...toOwn, transfer_enabled: false }, { transfer_enabled: true }, { transfer_enabled: true, transfer_route: "fallback" }, {}, undefined]) assert.equal(transferWords(off), "Off", JSON.stringify(off));
  assert.match(src("BusinessSettings.jsx"), /\["Passing calls to a person", transferWords\(r\)\]/);
  assert.doesNotMatch(src("BusinessSettings.jsx"), /!r\.transfer_number/, "never the transfer number alone");
  // the page: the Overview and the draft beside what is live say On, and Call rules says where the calls go
  assert.match(src("siva/Overview.jsx"), /transfers = rules\.transfer_enabled !== false && transferNumber\(rules, page\.live\?\.escalation_rules\?\.fallback_number\)/);
  assert.deepEqual(draftRows({ ...LIVE, escalation_rules: toOwn }, { ...LIVE, escalation_rules: { ...toOwn, transfer_enabled: false } }, []), [["Transfers", "On", "Off"]]);
  assert.deepEqual(draftRows({ ...LIVE, escalation_rules: older }, { ...LIVE, escalation_rules: { ...older, transfer_enabled: false } }, []), [["Transfers", "On", "Off"]]);
  assert.match(src("siva/CallRules.jsx"), /\{toOwn && <p className=\{NOTE\}>Calls go to your own number, \{formatPhoneUs\(own\)\}\.<\/p>\}/);
  assert.match(src("siva/CallRules.jsx"), /toOwn = rules\.transfer_route === "fallback" && Boolean\(own\)/);
});

test("the week, with nothing to show said in words", () => {
  const w = { calls: 79, answered: 72, answered_before: 60, transferred: 6, transferred_before: 6, average_seconds: 130, texts: 41, texts_before: 33, booked: 18, booked_before: 20 };
  assert.deepEqual(weekStats(w).map(([, v, n]) => [v, n]), [["72", "of 79 in 7 days"], ["41", "8 more than the week before"], ["18", "2 fewer than the week before"], ["6", "Same as the week before"], ["2 min 10 sec", "Per answered call"]]);
  const none = weekStats({ ...w, calls: 0, answered: 0, average_seconds: null });
  assert.deepEqual([none[0], none[4]], [["Calls answered", "0", "No calls in 7 days"], ["Average call", "–", "No answered calls"]]);
});

test("a refusal is said in words, never by its name", () => {
  for (const code of ["NOT_ALLOWED", "OWN_NUMBER_NEEDED", "TEXTING_NOT_LIVE", "PLAN_NOT_INCLUDED", "NOTHING_TO_PUBLISH", "OLD_VERSION_NOT_VALID_ANY_MORE", "FALLBACK_LOOPS", "NOT_FOUND"]) { const said = refused({ message: code }, () => "OTHER_WORDS"); assert.doesNotMatch(said, /_/, code); }
  assert.equal(refused({ message: "boom" }, () => "Try again."), "Try again.");
});

test("one place to change it: Settings leads to the page, and nothing else saves a version", () => {
  const settings = src("BusinessSettings.jsx");
  assert.match(settings, /page\("versions", [^\n]*to="receptionist\?tab=versions"/); assert.match(settings, /page\("knowledge", [^\n]*to="knowledge"/);
  assert.doesNotMatch(settings, /JSON\.stringify\(d\.config/, "rules are never shown as code");
  for (const f of ["BusinessSettings.jsx", "BusinessApp.jsx", "siva/useDraft.js", "siva/Versions.jsx"]) assert.doesNotMatch(src(f), /zella_(save|publish|validate|rollback)_agent_config/, f);
});

test("every save says which state it was made on, and somebody else's change is never written over", () => {
  const d = src("siva/useDraft.js");
  assert.match(d, /"zella_siva_draft_save", \{ p_business_id: businessId, p_config: sent, p_state: n\.state \}/);
  assert.match(d, /\.\.\.args, p_state: now\.current\.state \}/);
  assert.equal([...d.matchAll(/includes\(CHANGED\)\) setConflict\(true\)/g)].length, 2);
});

test("the voice is chosen in the carousel of Create Business and sign up (owner, 24 Dec 2026)", () => {
  const v = src("siva/Voices.jsx");
  assert.match(v, /<VoiceSelect value=\{value \?\? ""\} onChange=\{\(e\) => onChange\(e\.target\.value \|\| null\)\}/, "the default is held as null");
  assert.match(v, /disabled=\{disabled\}/);
  assert.match(v, /languages=\{voice\.languages\}/, "the business's languages first");
  for (const size of [/\.zs-vc-arrow \{[^}]*width: 44px; height: 44px/, /\.zs-vc-play \{[^}]*width: 44px; height: 44px/]) assert.match(src("settings/settings.css"), size);
});

test("a business never sees the company behind a voice; the admin dashboard does (owner, 24 Dec 2026, D-382)", () => {
  for (const f of ["siva/Voices.jsx", "signup/SignupSteps.jsx"]) { assert.match(src(f), /<VoiceSelect/, f); assert.doesNotMatch(src(f), /showProvider|voiceLabel|voiceSummary|unusedVoiceNote/, f); }
  for (const f of ["settings/VoicePanel.jsx", "wizard/ReceptionistStep.jsx"]) assert.match(src(f), /<VoiceSelect showProvider /, f);
  assert.match(src("settings/VoiceSelect.jsx"), /showProvider = false/, "off unless asked for");
  assert.match(src("settings/VoiceSelect.jsx"), /\{showProvider && <span className=\{`zs-pill zs-vc-provider/);
});
