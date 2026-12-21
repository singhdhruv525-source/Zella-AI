// Screen 3 of the admin redesign, the Setup builder (owner approved the mock-up, 1 Dec 2026): the setup wizard's steps
// grouped by the business journey in a left rail, and a live preview built only from what the admin entered.
//   cd web && node --test tests/setupBuilder.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { WIZARD_STEPS, visibleSteps } from "../src/wizardProgress.js";
import { SETUP_GROUPS, agreedRows, liveUpdateWords, doneCount, finishBlockers, railGroups, railLabel, refusedAnswer, saveOutcome, saveProblem, savedHeader, savedWords, setupTitle }
  from "../src/wizard/groups.js";
import { callPreview, goLiveCount, previewStatus } from "../src/wizard/preview.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");
const DAYS = [["mon", "Monday"], ["tue", "Tuesday"], ["wed", "Wednesday"], ["thu", "Thursday"], ["fri", "Friday"],
  ["sat", "Saturday"], ["sun", "Sunday"]];
const hoursOf = (spec) => Object.fromEntries(DAYS.map(([d]) => [d, spec[d] ?? { closed: false, open: "", close: "" }]));

// ---------------------------------------------------------------- rail groups
// the plan right after Business (owner, 15 Dec 2026, D-311): every later step offers what the plan includes
test("the steps are grouped by the business journey, each real step exactly once (the plan right after Business)", () => {
  assert.deepEqual(SETUP_GROUPS.map((g) => g.name), ["Business", "Owner", "Phone number", "AI receptionist", "Before calls"]);
  assert.deepEqual(SETUP_GROUPS.map((g) => g.steps), [["business", "plan"], ["owner"], ["integrations", "texting", "connections"],
    ["receptionist", "operations", "team"], ["automations", "addons", "locations", "review"]]);
  assert.deepEqual(WIZARD_STEPS.slice(0, 3).map((s) => s.key), ["business", "plan", "owner"]);
  const all = SETUP_GROUPS.flatMap((g) => g.steps).sort();
  assert.deepEqual(all, WIZARD_STEPS.map((s) => s.key).sort());
});

test("rail labels say and, never an ampersand", () => {
  // Texting registration only when the business will text its customers (owner, 14 Dec 2026)
  const labels = railGroups(visibleSteps(WIZARD_STEPS, { texting: true }), {}, 0, true).flatMap((g) => g.items.map((i) => i.label));
  assert.deepEqual(labels, ["Business", "Plan and pricing", "Owner and verification", "Phone number", "Texting registration", "Connections", "AI receptionist",
    "Hours and services", "Team", "Automations", "Add ons", "Review"]);
  const withLocations = railGroups(visibleSteps(WIZARD_STEPS, { locations: true }), {}, 0, true).flatMap((g) => g.items.map((i) => i.label));
  assert.deepEqual(withLocations.slice(-4), ["Automations", "Add ons", "Locations", "Review"]);
  assert.equal(railLabel({ label: "Plan and pricing" }), "Plan and pricing");
});

test("each item keeps its real step index, so a click opens that step", () => {
  const items = railGroups(WIZARD_STEPS, {}, 0, true).flatMap((g) => g.items);
  for (const item of items) assert.equal(WIZARD_STEPS[item.index].key, item.key);
});

test("states come only from saved progress: done has the word Done; current is marked; the rest are not yet", () => {
  const progress = { business: "done", owner: "done", operations: "todo", team: "optional", review: "todo" };
  const current = WIZARD_STEPS.findIndex((s) => s.key === "operations");
  const items = Object.fromEntries(railGroups(WIZARD_STEPS, progress, current, true).flatMap((g) => g.items).map((i) => [i.key, i]));
  assert.equal(items.business.state, "done");
  assert.equal(items.business.word, "Done");
  assert.equal(items.operations.current, true);
  assert.equal(items.business.current, false);
  assert.equal(items.team.state, "optional");
  assert.equal(items.team.word, "Optional");
  assert.equal(items.review.state, "todo");
  assert.equal(items.review.word, "Not yet", "not done yet is grey with a word, never red");
});

test("a step whose check failed (a rejected document) is the only red state", () => {
  const items = Object.fromEntries(railGroups(WIZARD_STEPS, {}, 0, true, new Set(["owner"])).flatMap((g) => g.items).map((i) => [i.key, i]));
  assert.equal(items.owner.state, "failed");
  assert.equal(items.owner.word, "Needs attention");
  assert.equal(items.owner.ariaLabel, "Owner and verification: needs attention");
  assert.equal(items.business.state, "todo");
});

test("accessible names keep their state words, as before", () => {
  const items = Object.fromEntries(railGroups(WIZARD_STEPS, { business: "done", team: "optional" }, 0, true)
    .flatMap((g) => g.items).map((i) => [i.key, i]));
  assert.equal(items.business.ariaLabel, "Business: saved and complete");
  assert.equal(items.team.ariaLabel, "Team: optional, not set up");
  assert.equal(items.owner.ariaLabel, "Owner and verification: not complete");
});

test("before the first save only the first step can be opened", () => {
  const items = railGroups(WIZARD_STEPS, {}, 0, false).flatMap((g) => g.items);
  for (const i of items) assert.equal(i.disabled, i.index > 0, i.key);
  for (const i of railGroups(WIZARD_STEPS, {}, 0, true).flatMap((g) => g.items)) assert.equal(i.disabled, false, i.key);
});

// ---------------------------------------------------------------- one source for the rail and Review
test("progress says how many steps are done, never the position on screen", () => {
  // 11 shown (CRM setup removed, 16 Dec 2026); 12 with Texting registration, 13 with Locations too
  assert.equal(doneCount(visibleSteps(WIZARD_STEPS), { business: "done", owner: "done", team: "optional" }), "2 of 11 done");
  assert.equal(doneCount(visibleSteps(WIZARD_STEPS, { texting: true }), {}), "0 of 12 done");
  assert.equal(doneCount(visibleSteps(WIZARD_STEPS, { texting: true, locations: true }), {}), "0 of 13 done", "Locations only when the plan allows more than one");
});

test("Review rows agree with the rail: a step whose data is fine but not saved yet is Not yet on both", () => {
  const rows = [
    { key: "business", ok: true, required: true }, { key: "integrations", ok: true }, { key: "integrations", ok: true },
    { key: "owner", ok: true, required: true }, { key: "owner", ok: false, required: true, failed: true },
    { key: "operations", ok: false, required: true }, { key: "team", ok: false },
  ];
  const progress = { business: "done", integrations: "optional", owner: "todo", operations: "todo", team: "optional" };
  const out = agreedRows(rows, progress);
  assert.deepEqual(out.map((r) => [r.state, r.word]), [
    ["done", "Done"], ["optional", "Optional"], ["optional", "Optional"],
    ["done", "Done"], ["failed", "Needs attention"],
    ["notyet", "Not yet"], ["optional", "Optional"],
  ]);
  // every step the rail shows as done has only done rows, and the other way round
  for (const key of Object.keys(progress)) {
    const mine = out.filter((r) => r.key === key);
    assert.equal(mine.every((r) => r.state === "done"), progress[key] === "done", key);
  }
  assert.equal(agreedRows(rows, null)[1].state, "done", "before the rail exists the rows stand alone");
});

test("Review never calls a required step Optional: an unsaved required step is Not yet, as on the rail", () => {
  // receptionist and automations are required steps whose rows carry no required flag (their data is always fine)
  const rows = [{ key: "receptionist", ok: true }, { key: "automations", ok: true }, { key: "team", ok: true }, { key: "crm", ok: false }];
  const progress = { receptionist: "todo", automations: "todo", team: "optional", crm: "optional" };
  assert.deepEqual(agreedRows(rows, progress).map((r) => [r.key, r.state, r.word]), [
    ["receptionist", "notyet", "Not yet"], ["automations", "notyet", "Not yet"], ["team", "optional", "Optional"], ["crm", "optional", "Optional"],
  ]);
  // a required row of an optional step (the fallback number) is Not yet when missing, never Optional (CodeAnt nitpick on
  // #837: finishing needs it); an optional row of that step still follows the rail
  assert.equal(agreedRows([{ key: "integrations", ok: false, required: true }], { integrations: "optional" })[0].state, "notyet");
  assert.equal(agreedRows([{ key: "integrations", ok: false }], { integrations: "optional" })[0].state, "optional");
  // without progress the row's own flag decides, as before
  assert.deepEqual(agreedRows([{ key: "receptionist", ok: false }, { key: "plan", ok: false, required: true }], null).map((r) => r.state), ["optional", "notyet"]);
});

test("the go-live count reads the agreed rows", () => {
  const out = agreedRows([{ key: "integrations", ok: true }, { key: "business", ok: true }], { integrations: "optional", business: "done" });
  assert.equal(goLiveCount(out.map((r) => ({ ok: r.state === "done" })), true), "1 of 2 checks done");
});

// ---------------------------------------------------------------- Finish and failed saves
test("a disabled Finish lists what is missing, each with its step", () => {
  const ok = { ownerEmail: "owner@example.com", docsReady: true, dirty: false, planStatus: { state: "ok", saved: true } };
  assert.deepEqual(finishBlockers(ok), []);
  assert.deepEqual(finishBlockers({ ...ok, ownerEmail: "" }), [{ text: "Add the owner's email.", step: "owner" }]);
  assert.deepEqual(finishBlockers({ ...ok, docsReady: false }), [{ text: "Upload the required documents.", step: "owner" }]);
  assert.deepEqual(finishBlockers({ ...ok, dirty: true }), [{ text: "Save or discard the changes on this step.", step: null }]);
  assert.deepEqual(finishBlockers({ ...ok, planStatus: { state: "ok", saved: false } }), [{ text: "Save the plan.", step: "plan" }]);
  assert.deepEqual(finishBlockers({ ...ok, planStatus: { state: "error" } }), [{ text: "The saved plan couldn't be checked.", step: "plan" }]);
  assert.deepEqual(finishBlockers({ ...ok, planStatus: null }), [{ text: "Checking the saved plan…", step: null }]);
  assert.equal(finishBlockers({ ownerEmail: "", docsReady: false, dirty: true, planStatus: { state: "ok", saved: false } }).length, 4);
});

test("a failed save says whether anything was saved", () => {
  assert.equal(saveProblem("Enter the business name.", { checked: true }), "Enter the business name. Nothing was saved.");
  assert.equal(saveProblem("That didn't work. Check your connection and try again.", { partly: false }),
    "Not saved. Your changes are still here. That didn't work. Check your connection and try again.");
  assert.equal(saveProblem("That didn't work.", { partly: true }),
    "Only part of this step was saved. Your changes are still here. That didn't work.");
});

test("a save whose answer never came back says it isn't confirmed, never Not saved (#182 thread 4789706259)", () => {
  const lost = "That didn't work, and it isn't clear whether anything was saved. Try again on this page without reloading it.";
  assert.equal(saveProblem(lost, { unconfirmed: true }), `Save not confirmed. Your changes are still here. ${lost}`);
  assert.equal(saveProblem(lost, { partly: true, unconfirmed: true }),
    `Part of this step was saved, and the rest isn't confirmed. Your changes are still here. ${lost}`);
  assert.equal(saveProblem("Enter the business name.", { checked: true, unconfirmed: true }), "Enter the business name. Nothing was saved.");
  const wiz = src("CreateBusinessWizard.jsx");
  assert.match(wiz, /const outcome = saveOutcome\(err, wrote\.current\);/, "the outcome decides the words and the header");
});

// ---------------------------------------------------------------- header
test("the title names the business once it is saved", () => {
  assert.equal(setupTitle("", false), "Create a business");
  assert.equal(setupTitle("Riverside Family Dentistry", false), "Create a business");
  assert.equal(setupTitle("Riverside Family Dentistry", true), "Set up Riverside Family Dentistry");
});

test("Saved shows only after a confirmed save", () => {
  const now = Date.parse("2026-12-01T12:00:00Z");
  assert.equal(savedWords(null, now), "");
  assert.equal(savedWords(now - 5000, now), "Saved just now");
  assert.equal(savedWords(now - 3 * 60000, now), "Saved 3 minutes ago");
  assert.equal(savedWords(now - 60000, now), "Saved 1 minute ago");
});

// ---------------------------------------------------------------- live preview: how a call will sound
test("the greeting is said exactly as stored", () => {
  const greeting = "Thank you for calling Riverside Family Dentistry, this is the Zella Voice AI receptionist.";
  const lines = callPreview({ greeting, hours: hoursOf({}), services: [], days: DAYS });
  assert.deepEqual(lines[0], { who: "ai", text: greeting });
  for (const l of lines) assert.doesNotMatch(l.text, /I'm Zella\b/);
});

test("nothing entered: no bubbles, only plain words saying what to add", () => {
  const lines = callPreview({ greeting: "  ", hours: hoursOf({}), services: [], days: DAYS });
  assert.ok(lines.every((l) => l.who === "missing"), JSON.stringify(lines));
  assert.deepEqual(lines.map((l) => l.text), [
    "Add a greeting to hear how a call starts.",
    "Add opening hours to hear how closed days sound.",
    "Add services to hear how they are described.",
  ]);
});

test("a closed day is answered from the hours entered, with the first open day", () => {
  const hours = hoursOf({ mon: { closed: false, open: "08:00", close: "17:00" }, tue: { closed: false, open: "08:00", close: "17:30" },
    sat: { closed: true, open: "", close: "" } });
  const lines = callPreview({ greeting: "Hello.", hours, services: [], days: DAYS });
  assert.deepEqual(lines[1], { who: "caller", text: "Are you open on Saturday?" });
  assert.deepEqual(lines[2], { who: "ai", text: "We're closed on Saturday. On Monday we're open from 8:00 AM to 5:00 PM." });
});

test("with no closed day, the caller asks when they're open", () => {
  const hours = hoursOf({ tue: { closed: false, open: "13:00", close: "21:00" } });
  const lines = callPreview({ greeting: "Hello.", hours, services: [], days: DAYS });
  assert.deepEqual(lines[1], { who: "caller", text: "When are you open?" });
  assert.deepEqual(lines[2], { who: "ai", text: "On Tuesday we're open from 1:00 PM to 9:00 PM." });
});

test("closed days alone, with no open hours, are not enough to answer", () => {
  const hours = hoursOf({ sat: { closed: true, open: "", close: "" } });
  const lines = callPreview({ greeting: "Hello.", hours, services: [], days: DAYS });
  assert.deepEqual(lines[1], { who: "missing", text: "Add opening hours to hear how closed days sound." });
});

test("services are named as entered, no serial comma, and at most three", () => {
  const one = callPreview({ greeting: "", hours: hoursOf({}), services: [{ name: "Cleaning" }], days: DAYS, servicesWord: "Treatments" });
  assert.deepEqual(one.slice(-2), [{ who: "caller", text: "What treatments do you offer?" }, { who: "ai", text: "We offer Cleaning." }]);
  const three = callPreview({ greeting: "", hours: hoursOf({}), services: [{ name: "Cleaning" }, { name: "Checkup" }, { name: " Whitening " }], days: DAYS });
  assert.deepEqual(three.at(-1), { who: "ai", text: "We offer Cleaning, Checkup and Whitening." });
  const five = callPreview({ greeting: "", hours: hoursOf({}), services: ["A", "B", "C", "D", "E"].map((name) => ({ name })), days: DAYS });
  assert.deepEqual(five.at(-1), { who: "ai", text: "We offer A, B, C and 2 more." });
  const unnamed = callPreview({ greeting: "", hours: hoursOf({}), services: [{ name: " " }], days: DAYS });
  assert.equal(unnamed.at(-1).who, "missing");
});

// ---------------------------------------------------------------- live preview: status and go-live count
test("the go-live count comes from the review rows, and says Not checked yet before the first save", () => {
  const rows = [{ ok: true }, { ok: false }, { ok: true }, { ok: false }];
  assert.equal(goLiveCount(rows, true), "2 of 4 checks done");
  assert.equal(goLiveCount(rows, false), "Not checked yet");
  assert.equal(goLiveCount([], true), "Not checked yet");
});

test("the status pill reads the real onboarding status", () => {
  assert.deepEqual(previewStatus("owner_setup", false), { label: "Not saved yet", tone: "neutral" });
  assert.deepEqual(previewStatus("owner_setup", true), { label: "Draft, next step: Phone number", tone: "warning" });
  assert.deepEqual(previewStatus("active", true), { label: "Workspace active", tone: "success" }, "Live is only for a recorded go live");
});

// ---------------------------------------------------------------- the screen
test("the builder has the steps across the top, the live preview behind Preview and exactly one primary action in its footer", () => {
  const wiz = src("CreateBusinessWizard.jsx");
  // the steps across the top on the kit's Stepper (owner-approved mock-up, 14 Dec 2026; was the top tabs shell, MA6):
  // a nav named Setup steps, one item per setup group (tests/setupStepper.test.mjs)
  assert.match(wiz, /<SetupStepper groups=\{groups\} disabled=\{saving\} onPick=\{\(it\) => request\(it\.index\)\} \/>/);
  assert.match(src("wizard/SetupStepper.jsx"), /<nav aria-label="Setup steps"/);
  // the live preview opens beside the form from Preview, so the form takes the full width
  assert.match(wiz, /<Button type="button" variant="outline" onClick=\{\(\) => setPreviewOpen\(true\)\}>/);
  assert.match(wiz, /<Sheet open=\{previewOpen\} onOpenChange=\{setPreviewOpen\}>/);
  assert.match(wiz, /<SheetContent side="right" aria-label="Live preview"/);
  assert.match(wiz, /railGroups\(STEPS, progress, step, Boolean\(businessId\), failedSteps\)/);
  assert.match(wiz, /reviewRows\(persisted, industries, persistedConfig, docsReady\)\.rows/);
  assert.doesNotMatch(wiz, /role="progressbar"/, "the rail replaces the progress bar");
  // Save and exit moved to the slim header as a secondary button
  assert.match(wiz, /className="owner-secondary-button" disabled=\{saving\} onClick=\{\(\) => run\(\(\) => onClose\(true\)\)\}>\s*Save and exit/);
  const footer = wiz.slice(wiz.indexOf('<div className="wiz-footer"'));
  // Finish moved into Review's Finish card (owner, 16 Dec 2026, layout A): the footer's one primary action is Save and continue
  assert.equal((footer.match(/owner-primary-button/g) ?? []).length, 1, "Save and continue only");
  assert.match(footer, /\{isLast \? null : /);
});

test("a draft that didn't load shows an error with Try again, never an empty form", () => {
  const wiz = src("CreateBusinessWizard.jsx");
  assert.match(wiz, /const \[loadError, setLoadError\] = useState\(""\);/);
  const branch = wiz.slice(wiz.indexOf("if (loadError) {"), wiz.indexOf("if (result) {"));
  assert.match(branch, /Setup for this business didn't load\. Nothing was changed\./);
  assert.match(branch, /className="owner-primary-button" onClick=\{loadDraft\}>Try again</);
  assert.doesNotMatch(branch, /wiz-rail|wiz-footer|Save and continue/);
});

test("a save error sits by the action, takes focus, keeps the unsaved notice and the header says Not saved", () => {
  const wiz = src("CreateBusinessWizard.jsx");
  assert.match(wiz, /<div id="wiz-error" ref=\{errorRef\} tabIndex=\{-1\} className="owner-form-error wiz-error" role="alert">/);
  assert.match(wiz, /errorRef\.current\?\.focus\(\)/);
  assert.match(wiz, /<p className="wiz-footer-error">\{error\}<\/p>/);
  assert.match(wiz, /\{dirty && <div className="wiz-unsaved" role="status">/, "the notice stays after a failed save");
  assert.match(wiz, /saveFailed \? savedHeader\(saveFailed\)/);
  assert.equal(savedHeader("refused"), "Not saved", "a confirmed refusal still says Not saved");
  // a lost answer may hide a save that went through: the header says so, never "Not saved" (UX-1, UX-2; #182 thread 4790248552)
  assert.match(wiz, /setSaveFailed\(outcome\);/);
  assert.match(wiz, /const headerSaved = saving \? "Saving…" : saveFailed \? savedHeader\(saveFailed\) : liveUpdateWords\(persisted\.liveSyncPending\) \|\| savedWords\(savedAt, now\);/);
  // fields the step files mark point at the message
  assert.match(src("wizard/BusinessStep.jsx"), /aria-describedby=\{showErrors && !value\.name\.trim\(\) \? "wiz-error" : undefined\}/);
  assert.match(src("wizard/OwnerStep.jsx"), /aria-describedby=\{showErrors && !value\.name\.trim\(\) \? "wiz-error" : undefined\}/);
});

test("Finish shows why it is disabled, beside it", () => {
  const wiz = src("CreateBusinessWizard.jsx");
  assert.match(wiz, /const blockers = finishBlockers\(/);
  // in Review's Finish card (layout A): the list beside the button, which describes it while blocked
  assert.match(wiz, /local=\{blockers\} onFinish=\{finish\} finishing=\{saving\}/);
  const review = src("wizard/ReviewStep.jsx");
  assert.match(review, /<ul id="wiz-finish-why"/);
  assert.match(review, /disabled=\{finishing \|\| blocked \|\| checking\} aria-describedby=\{blocked \? "wiz-finish-why" : undefined\}/);
});

test("Review reads the same agreed rows as the rail, and not yet is grey", () => {
  const review = src("wizard/ReviewStep.jsx");
  assert.match(review, /agreedRows\(reviewRows\(setup, industries, config, docsReady, voice\)\.rows, progress, saved\)/);
  const data = src("wizard/setupData.js");
  assert.match(data, /const rejected = docs\.some\(\(d\) => d\.doc\?\.status === "rejected"\);/, "a rejected document failed");
  assert.match(data, /title: "Verification documents", ok: !rejected, required: false,\s+failed: rejected,/, "a rejected document failed");
  assert.match(data, /failed: setup\.planStatus\?\.state === "error"/, "a plan that couldn't be checked failed");
  assert.match(review, /blocked \? `\$\{items\.length\} to do before finishing` : "Ready to finish"/);
  const css = src("CreateBusinessWizard.css");
  assert.doesNotMatch(css, /\.wiz-review-dot\.missing \{[^}]*danger/);
  assert.match(css, /\.wiz-review-dot\.failed \{[^}]*--status-danger/);
});

test("on phones the footer clears the app's bottom bar and controls are 44 px", () => {
  const css = src("CreateBusinessWizard.css");
  assert.match(css, /html\.pn-phone \.wiz-footer \{[^}]*bottom: calc\(var\(--pn-bar-h\) \+ var\(--pn-safe\) \+ var\(--pn-strip-h\)\)/);
  assert.match(css, /min-height: 44px/);
});

test("on phones a setup switch keeps a 44 px hit area, a 22 px track and a centered knob", () => {
  const css = src("CreateBusinessWizard.css");
  const phone = css.match(/@media \(max-width: 699px\) \{[\s\S]*?\n\}/)?.[0] ?? "";
  const rule = (sel) => phone.match(new RegExp(`${sel.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")} \\{[^}]*\\}`))?.[0] ?? "";
  assert.match(rule(".wiz .wiz-toggle, .wiz .wiz-toggle.on"), /min-height: 44px;[^}]*height: 44px;[^}]*width: 44px;[^}]*background: transparent/, "the button is the hit area, not the track");
  assert.match(rule(".wiz .wiz-toggle::before"), /height: 22px;[^}]*top: 50%;[^}]*translateY\(-50%\)[^}]*background: var\(--border-strong\)/, "the visible track stays 22 px, centered");
  assert.match(rule(".wiz .wiz-toggle.on::before"), /background: var\(--color-primary\)/);
  assert.match(rule(".wiz .wiz-toggle span"), /top: calc\(50% - 8px\)/, "the 16 px knob sits in the middle of the track");
});

test("selected states are a soft tint, never a midnight fill or ring", () => {
  const css = src("CreateBusinessWizard.css");
  for (const sel of [/\.wiz-segment button\.on \{[^}]*\}/, /\.wiz-choice\.selected \{[^}]*\}/]) {
    const rule = css.match(sel)?.[0] ?? "";
    assert.match(rule, /var\(--zella-primary-soft\)/, String(sel));
    assert.doesNotMatch(rule, /--color-primary\)|--text-inverse|box-shadow/, String(sel));
  }
});

test("the stepper's current step is a soft tint, never a midnight fill", () => {
  const css = src("ui/topTabs.css");
  const rule = css.match(/\.zt-step\[aria-current="step"\] \{[^}]*\}/)?.[0] ?? "";
  assert.match(rule, /var\(--zella-primary-soft\)/);
  assert.match(rule, /var\(--zella-primary-border\)/);
  assert.doesNotMatch(rule, /background: var\(--(text-primary|color-primary)\)|midnight/);
});

test("on narrow screens the stepper scrolls the current step into view, without moving the page", () => {
  const shell = src("ui/TopTabs.jsx");
  assert.match(shell, /useRow\('\[aria-current="step"\]'/);
  assert.match(shell, /const to = rowScrollTarget\(/);
  // only the row scrolls (its own scrollTo or scrollLeft), never scrollIntoView, which would move the page too
  assert.match(shell, /el\.scrollTo\(\{ left: to/);
  assert.doesNotMatch(shell, /scrollIntoView/);
});

test("saved steps come from the server, and a draft reopens at the first step not done in the journey order", () => {
  const data = src("wizard/setupData.js");
  assert.match(data, /setup\.savedSteps = setupData\.saved_steps && typeof setupData\.saved_steps === "object" \? setupData\.saved_steps : \{\};/);
  const wiz = src("CreateBusinessWizard.jsx");
  assert.match(wiz, /persisted\.onboardingStatus, savedKeys, persisted\.savedSteps, persisted\.savedStepsFrom, persisted\.liveSyncPending\)/);
  assert.match(data, /setup\.savedStepsFrom = typeof setupData\.saved_steps_from === "string" \? setupData\.saved_steps_from : null;/, "an older draft keeps its ladder baseline");
  // an Edit button's step first, a finished setup at Review, else the first step not done (after the plan check answers)
  assert.match(wiz, /if \(startStep\) setWantStep\(startStep\);[^\n]*\n\s+else await resumeTo\(next, id\);/);
  assert.match(wiz, /if \(\["testing", "ready", "active"\]\.includes\(next\.onboardingStatus\)\) \{ setStep\(RESUME_STEP\[next\.onboardingStatus\] \?\? 0\); return; \}\n[\s\S]{0,200}setStep\(STEP\[resumeOf\(next, plan\)\] \?\? 0\);/);
  assert.doesNotMatch(src("wizard/groups.js"), /Save and continue still follows/, "the rail and the buttons agree now");
});

test("the preview's next step is the step the wizard opens at, not the status ladder's guess", () => {
  assert.deepEqual(previewStatus("owner_setup", true, "Owner and verification"), { label: "Draft, next step: Owner and verification", tone: "warning" });
  // a finished setup keeps its own words
  assert.deepEqual(previewStatus("active", true, "Review"), { label: "Workspace active", tone: "success" });
  assert.match(readFileSync(new URL("../src/CreateBusinessWizard.jsx", import.meta.url), "utf8"),
    /previewStatus\(persisted\.onboardingStatus, Boolean\(businessId\), STEPS\[STEP\[resumeOf\(persisted, planStatus, savedKeys\)\]\]\?\.label\)/);
});

// review 6167018733: a saved draft reopens at its first step not done, and the Plan step's state comes from the saved
// plan check. The resume step is chosen only after that check for this business has answered (the first render's
// planStatus is still null, which would count Plan as to do). An Edit button's step (startStep) still wins first.
// After #167's merge the wait is the opening effect (planSettled), checked in the next test.
test("a reopened draft picks its resume step only after the plan check for that business answers", () => {
  const w = src("CreateBusinessWizard.jsx");
  assert.match(w, /const planCheck = \(id\) => supabase\.rpc\("zella_setup_plan_saved", \{ p_business_id: id \}\)/);
  assert.equal((w.match(/zella_setup_plan_saved/g) ?? []).length, 1, "one plan check, used by both");
  const reload = w.slice(w.indexOf("async function reload(id, jump"), w.indexOf("const loadRequest"));
  assert.ok(w.indexOf("async function reload(id, jump") > 0, "reload is found");
  assert.match(reload, /if \(startStep\) setWantStep\(startStep\);/);
  const wait = reload.indexOf("const plan = await planCheck(id);");
  assert.ok(wait > 0, "waits for the plan check");
  assert.ok(wait < reload.indexOf("resumeOf(next, plan)"), "chooses the step from the answered check");
  // the resume step is counted with the plan check it waited for (resumeOf's plan, savedResume)
  assert.match(w, /const resumeOf = \(s, plan = planStatus, keys = new Set\(\)\) => savedResume\(/);
  // the resume step (savedResume, owner decision 4 Dec 2026) takes the plan from the check it waited for, through
  // resumeInputs (wizardProgress.test.mjs checks that it makes planSaved)
  assert.match(w, /const resumeOf = \(s, plan = planStatus, keys = new Set\(\)\) => savedResume\(STEPS, resumeInputs\(s, keys, plan\)\);/);
});

test("a loaded draft picks its step only after the saved-plan check answers, and an older load never lands last", () => {
  const wiz = src("CreateBusinessWizard.jsx");
  // on this branch a named step opens through wantStep (namedStep) and resume awaits the plan check inside reload
  // (resumeTo), so the loading state stays until the step is chosen (UX-1)
  assert.match(wiz, /if \(startStep\) setWantStep\(startStep\);[^\n]*\n\s+else await resumeTo\(next, id\);/);
  assert.match(wiz, /const plan = await planCheck\(id\);\n\s+if \(pid === planRequest\.current\) setPlanStatus\(plan\);\n\s+setStep\(STEP\[resumeOf\(next, plan\)\] \?\? 0\);/);
  assert.match(wiz, /\.finally\(\(\) => id === loadRequest\.current && setLoading\(false\)\);/);
  // a superseded load commits nothing (StrictMode starts two setup_load calls on mount)
  assert.match(wiz, /async function reload\(id, jump, current = \(\) => true\) \{\n {4}const data = await callOwnerFunction\("setup_load", \{ businessId: id \}\);\n {4}if \(!current\(\)\) return null;/);
  assert.match(wiz, /reload\(initialBusinessId, true, \(\) => id === loadRequest\.current\)/);
});

test("each setup save is all or nothing on the server, so a refused save of one call is Not saved, never partly", () => {
  const wiz = src("CreateBusinessWizard.jsx");
  assert.match(wiz, /setError\(saveProblem\(friendlyError\(err\), \{ partly: wrote\.current, unconfirmed: !refusedAnswer\(err\) \}\)\);/);
  assert.doesNotMatch(wiz, /step_not_recorded/, "the server never answers a saved step it couldn't mark (sql/zella_setup_saves.sql)");
  assert.equal(saveProblem("Business not found", {}), "Not saved. Your changes are still here. Business not found");
});

test("only a refusal the server answered is Not saved; a gateway error or a lost answer is Save not confirmed; part saved is its own state (#167 4794547322, #182 4794560466)", () => {
  // a 4xx answer from the function, or NOT_INSTALLED, guarantees that save wrote nothing; anything else may have committed
  assert.equal(saveOutcome({ status: 409, code: "INVITE_ELSEWHERE" }, false), "refused");
  assert.equal(saveOutcome({ status: 503, code: "NOT_INSTALLED" }, false), "refused");
  for (const err of [{ status: 504 }, { status: 502 }, { status: 500 }, { status: 503 }, {}, undefined]) assert.equal(saveOutcome(err, false), "unconfirmed", JSON.stringify(err));
  assert.equal(saveOutcome({ status: 409 }, true), "partial", "an earlier write of the step went through");
  assert.equal(saveOutcome({ status: 504 }, true), "partial");
  assert.deepEqual(["refused", "unconfirmed", "partial"].map(savedHeader), ["Not saved", "Save not confirmed", "Partly saved"]);
  assert.equal(refusedAnswer({ status: 400 }), true);
  assert.equal(refusedAnswer({ status: 504 }), false);
});

test("the wizard opens where the Businesses card says, and says when the live receptionist update isn't confirmed (owner decision, 4 Dec 2026)", () => {
  const wiz = src("CreateBusinessWizard.jsx");
  // (on this branch resumeOf also takes the plan check resumeTo waited for; the current one otherwise)
  assert.match(wiz, /const resumeOf = \(s, plan = planStatus, keys = new Set\(\)\) => savedResume\(STEPS, resumeInputs\(s, keys, plan\)\);/);
  // one Phone save writes the choices and the spam settings together; no separate spam call
  // step 3 in parts (D-302): Connections saves the choices with the spam settings, the Phone number part without them
  assert.match(wiz, /await write\("setup_save_integrations", \{ businessId, integrations: setup\.integrations, part: "connections", spam: setup\.spam \}\)/);
  assert.doesNotMatch(wiz, /write\("setup_save_spam"/);
  // a save whose live update wasn't confirmed keeps its step pending until a save with a confirmed update
  assert.match(wiz, /notePending\("receptionist", await write\("setup_save_receptionist"/);
  assert.match(wiz, /notePending\("integrations", await write\("setup_save_integrations"/);
  assert.match(wiz, /: saveFailed \? savedHeader\(saveFailed\) : liveUpdateWords\(persisted\.liveSyncPending\) \|\| savedWords\(savedAt, now\);/);
  assert.match(src("wizard/setupData.js"), /setup\.liveSyncPending = setupData\.live_sync_pending && typeof setupData\.live_sync_pending === "object" \? setupData\.live_sync_pending : \{\};/);
  assert.equal(liveUpdateWords({}), "");
  assert.equal(liveUpdateWords({ receptionist: "t" }), "Saved. The receptionist update isn't confirmed yet.");
  assert.equal(liveUpdateWords(null), "");
});

// #182 4794949531: a new team member gets a client key when it is added, and the team save sends it, so a retry of that
// save is the same member (never matched by name and email)
test("a new team member carries a client key into the team save", () => {
  const step = src("wizard/TeamStep.jsx");
  // the team step (D-308): a person added from the sheet gets a new key; the save sends the whole list (the edge function
  // leaves out a row with no name and names a refused person by their place on screen)
  assert.match(step, /onChange\(\[\.\.\.value, \{ id: "", key: newMemberKey\(\), \.\.\.person \}\]\)/);
  assert.match(src("wizard/setupData.js"), /export const newMemberKey = \(\) => /);
  assert.match(src("CreateBusinessWizard.jsx"), /write\("setup_save_team", \{ businessId, team: setup\.team, known: knownIds\(saved\?\.team\) \}\)/);
});
