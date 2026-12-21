import { test } from "node:test";
import assert from "node:assert/strict";
import { hasUnsavedChanges, stepProgress, voicesNeedLoading } from "./wizardProgress.js";

const STEPS = [
  { key: "business" }, { key: "owner" }, { key: "operations" }, { key: "team", optional: true }, { key: "receptionist" },
  { key: "integrations", optional: true }, { key: "automations" }, { key: "crm", optional: true }, { key: "review" },
];
const rows = (over = {}) => [
  { key: "business", ok: true, required: true }, { key: "owner", ok: true, required: true }, { key: "owner", ok: true, required: true },
  { key: "operations", ok: false, required: true }, { key: "team", ok: false }, { key: "receptionist", ok: true },
  { key: "integrations", ok: true }, { key: "automations", ok: true }, { key: "crm", ok: true },
].map((r) => ({ ...r, ...(over[r.key] ?? {}) }));

test("a step that was only visited or skipped is not complete", () => {
  const p = stepProgress(STEPS, rows(), "owner_setup", new Set());
  assert.equal(p.business, "done");
  assert.equal(p.operations, "todo", "hours not saved yet");
  assert.equal(p.integrations, "optional", "always-ok row still needs a save");
  assert.equal(p.automations, "todo");
  assert.equal(p.receptionist, "todo", "has data from the industry but was never saved");
  assert.equal(p.review, "todo");
});

test("saving a step in this session, or server progress past it, marks it done", () => {
  const p = stepProgress(STEPS, rows(), "ai_setup", new Set(["integrations"]));
  assert.equal(p.receptionist, "done");
  assert.equal(p.integrations, "done");
  assert.equal(p.automations, "todo");
});

test("one failing row (documents) keeps the owner step open", () => {
  const r = rows(); r[2] = { ...r[2], ok: false };
  assert.equal(stepProgress(STEPS, r, "testing", new Set()).owner, "todo");
});

test("unsaved changes ignore documents and the invitation, which save on their own", () => {
  const saved = { business: { name: "A" }, documents: [], invitation: null };
  assert.equal(hasUnsavedChanges({ ...saved, documents: [{ id: 1 }], invitation: { status: "sent" } }, saved), false);
  assert.equal(hasUnsavedChanges({ ...saved, business: { name: "B" } }, saved), true);
  assert.equal(hasUnsavedChanges(saved, null), false);
});

test("voices load again each time the Receptionist or Review step is entered (the plan may have changed)", () => {
  const ok = { state: "ok", businessId: "b1", language: "en-US" };
  const base = { businessId: "b1", step: "receptionist", info: ok, language: "en-US" };
  // entering the step reloads even with a fresh looking list: a plan change elsewhere can change which voices fit
  assert.equal(voicesNeedLoading({ ...base, previousStep: "plan" }), true);
  assert.equal(voicesNeedLoading({ ...base, step: "review", previousStep: "plan" }), true);
  assert.equal(voicesNeedLoading({ ...base, previousStep: null }), true);
  // staying on the step: only when the business or the saved language changed, or the last load didn't succeed
  assert.equal(voicesNeedLoading({ ...base, previousStep: "receptionist" }), false);
  assert.equal(voicesNeedLoading({ ...base, previousStep: "receptionist", language: "en-US+es-US" }), true);
  assert.equal(voicesNeedLoading({ ...base, previousStep: "receptionist", businessId: "b2" }), true);
  assert.equal(voicesNeedLoading({ ...base, previousStep: "receptionist", info: { state: "error" } }), true);
  // other steps, or no business yet: nothing to load
  assert.equal(voicesNeedLoading({ ...base, step: "plan", previousStep: "receptionist" }), false);
  assert.equal(voicesNeedLoading({ ...base, businessId: null, previousStep: "plan" }), false);
});

// ---- Journey order (owner decision, 1 Dec 2026): the server records which step was saved (setup_data.saved_steps),
// because onboarding_status stays a ladder in the old order.
import { RESUME_AT, WIZARD_STEPS, resumeKey, sameStep, visibleSteps } from "./wizardProgress.js";

test("the wizard's steps follow the journey order", () => {
  assert.deepEqual(WIZARD_STEPS.map((s) => s.key),
    ["business", "plan", "owner", "integrations", "texting", "connections", "receptionist", "operations", "team", "automations", "crm",
     "addons", "locations", "review"]);
  // the plan right after Business (owner, 15 Dec 2026, D-311): what later steps offer follows the plan
  assert.equal(WIZARD_STEPS[1].key, "plan");
});

test("Locations is a step only when the server says the business can have more than one location", () => {
  assert.deepEqual(visibleSteps(WIZARD_STEPS).map((s) => s.key).slice(-3), ["crm", "addons", "review"]);
  assert.deepEqual(visibleSteps(WIZARD_STEPS, { locations: false }).some((s) => s.key === "locations"), false);
  assert.deepEqual(visibleSteps(WIZARD_STEPS, { locations: true }).map((s) => s.key).slice(-4), ["crm", "addons", "locations", "review"]);
});

test("when Locations comes or goes, the step on screen stays the same step, and never points past the end", () => {
  const without = visibleSteps(WIZARD_STEPS, { locations: false }), withIt = visibleSteps(WIZARD_STEPS, { locations: true });
  const at = (list, key) => list.findIndex((s) => s.key === key);
  // on Review when Locations is removed: still Review (the old index is past the end of the new list)
  assert.equal(sameStep(withIt, at(withIt, "review"), without), at(without, "review"));
  // on Review when Locations appears: still Review
  assert.equal(sameStep(without, at(without, "review"), withIt), at(withIt, "review"));
  // on Locations when it is removed: the step before it, never Review without a confirmation
  assert.equal(sameStep(withIt, at(withIt, "locations"), without), at(without, "addons"));
  // the same list, or an index the old list doesn't have: a valid index
  assert.equal(sameStep(without, 3, without), 3);
  assert.equal(sameStep(without, 99, without), without.length - 1);
  assert.equal(sameStep(without, 0, []), 0);
});

test("with saved_steps, a step is saved only when it was saved itself, never because the ladder moved past it", () => {
  // Phone saved first in the new order: the ladder reads communications_setup, which used to mean the receptionist
  // (ai_setup) was saved too
  const p = stepProgress(WIZARD_STEPS, rows(), "communications_setup", new Set(), { business: "t", owner: "t", integrations: "t" });
  assert.equal(p.integrations, "done");
  assert.equal(p.receptionist, "todo", "not saved itself");
  assert.equal(p.automations, "todo");
  // the same status without saved_steps (an older draft, old order): the ladder still decides
  const old = stepProgress(WIZARD_STEPS, rows(), "communications_setup", new Set(), {});
  assert.equal(old.receptionist, "done");
  assert.equal(stepProgress(WIZARD_STEPS, rows(), "communications_setup", new Set(), undefined).receptionist, "done");
  // saved in this session counts too
  assert.equal(stepProgress(WIZARD_STEPS, rows(), "business_info", new Set(["receptionist"]), { business: "t" }).receptionist, "done");
  // review is done only once setup is finished
  assert.equal(stepProgress(WIZARD_STEPS, rows(), "testing", new Set(), { business: "t" }).review, "done");
});

test("a draft reopens at the first step not done yet, in the journey order", () => {
  const steps = WIZARD_STEPS;
  assert.equal(resumeKey(steps, { business: "done", owner: "done", integrations: "optional", receptionist: "todo" }), "receptionist");
  assert.equal(resumeKey(steps, { business: "done", owner: "todo" }), "owner");
  assert.equal(resumeKey(steps, Object.fromEntries(steps.map((s) => [s.key, s.key === "team" ? "optional" : "done"]))), "review");
  assert.equal(resumeKey(steps, Object.fromEntries(steps.map((s) => [s.key, "todo"]))), "business");
});

test("the list's next step from status alone follows the journey order where the status settles it", () => {
  assert.equal(RESUME_AT.started, "business");
  assert.equal(RESUME_AT.business_info, "plan", "Plan comes right after Business (D-311)");
  for (const s of ["owner_setup", "industry_setup", "ai_setup"]) assert.equal(RESUME_AT[s], "integrations", s);
  assert.equal(RESUME_AT.communications_setup, "receptionist", "ambiguous: the earlier of the two flows' next steps");
  assert.equal(RESUME_AT.automation_setup, "crm");
  for (const s of ["testing", "ready", "active"]) assert.equal(RESUME_AT[s], "review", s);
});

test("an older draft keeps what its ladder said was saved when its first saved-step marker is added", () => {
  // set up in the older order up to automation_setup (receptionist and automations saved), then Owner saved again:
  // the server notes the ladder as it was before that first marker (setup_data.saved_steps_from)
  const p = stepProgress(WIZARD_STEPS, rows(), "automation_setup", new Set(), { owner: "t" }, "automation_setup");
  assert.equal(p.receptionist, "done", "saved in the older order before the marker");
  assert.equal(p.automations, "done");
  assert.equal(p.integrations, "done");
  assert.equal(p.owner, "done");
  // the baseline counts only up to where the ladder was then, never a later ladder move
  const q = stepProgress(WIZARD_STEPS, rows(), "automation_setup", new Set(), { owner: "t", integrations: "t" }, "ai_setup");
  assert.equal(q.receptionist, "done");
  assert.equal(q.automations, "todo", "the ladder reached automation_setup after the markers began");
  // a draft begun in the journey order has its first marker from the start: an early Phone save completes nothing else
  const fresh = stepProgress(WIZARD_STEPS, rows(), "communications_setup", new Set(), { business: "t", integrations: "t" }, "started");
  assert.equal(fresh.receptionist, "todo");
  assert.equal(stepProgress(WIZARD_STEPS, rows(), "communications_setup", new Set(), { business: "t", integrations: "t" }, null).receptionist, "todo");
  assert.equal(stepProgress(WIZARD_STEPS, rows(), "communications_setup", new Set(), { business: "t", integrations: "t" }, "nonsense").receptionist, "todo");
});

test("a step asked for before the steps changed is found again by its key", async () => {
  const { stepIndexOf } = await import("./wizardProgress.js");
  const without = [{ key: "addons" }, { key: "review" }];
  const withLoc = [{ key: "addons" }, { key: "locations" }, { key: "review" }];
  const asked = without[1].key;   // Review, chosen while Locations was still loading
  assert.equal(stepIndexOf(withLoc, asked, 0), 2, "Review, not Locations at Review's old index");
  assert.equal(stepIndexOf(without, "locations", 1), 1, "a step that went away: the fallback");
});

test("a step named in the address opens that step; it waits while the steps aren't known, never falls to resume", async () => {
  const { namedStep } = await import("./wizardProgress.js");
  const without = [{ key: "addons" }, { key: "review" }];
  const withLoc = [{ key: "addons" }, { key: "locations" }, { key: "review" }];
  assert.equal(namedStep(withLoc, "locations", false), 1, "listed: open it, even before the Locations read settles");
  assert.equal(namedStep(without, "locations", false), null, "not listed yet and the Locations read hasn't settled: wait");
  assert.equal(namedStep(without, "locations", true), -1, "the read settled and it doesn't apply: it can't open");
  assert.equal(namedStep(without, "review", false), 1);
  assert.equal(namedStep(without, null, true), -1);
});

test("while a named step isn't listed yet, the wizard says it is opening that step, by its own label", async () => {
  const { openingStep } = await import("./wizardProgress.js");
  const without = [{ key: "addons" }, { key: "review" }];
  const withLoc = [{ key: "addons" }, { key: "locations" }, { key: "review" }];
  assert.equal(openingStep(without, "locations", false), "Locations", "waiting for the Locations read: Opening Locations…");
  assert.equal(openingStep(withLoc, "locations", false), null, "listed: it opens, no waiting state");
  assert.equal(openingStep(without, "locations", true), null, "the read settled and it can't show: the resume step opens instead");
  assert.equal(openingStep(without, null, false), null, "no step named: no waiting state");
});

test("a draft reopens at its first step not done only once the saved-plan check has answered", async () => {
  const { planSettled } = await import("./wizardProgress.js");
  assert.equal(planSettled(null), false, "not asked yet (the mount render)");
  assert.equal(planSettled({ state: "loading" }), false);
  assert.equal(planSettled({ state: "ok", saved: true, version: 2 }), true);
  assert.equal(planSettled({ state: "error", saved: false, error: "x" }), true, "an error is an answer: Plan shows it");
  const done = Object.fromEntries(WIZARD_STEPS.map((s) => [s.key, s.key === "review" ? "todo" : "done"]));
  assert.equal(resumeKey(WIZARD_STEPS, done), "review", "every step saved, the plan included: Review");
});

// review 6167018733 follow-up: the CRM step is two saves (modules, then terminology) and only the second records the
// "crm" marker. A draft whose modules save went through but whose terminology save failed has modules enabled (its CRM
// row passes) and no crm marker: reopened, CRM is not done. Older drafts with no markers keep the earlier rule.
test("a partial CRM save (modules saved, terminology failed) reopens with CRM not done", () => {
  const marked = { business: "t", owner: "t", operations: "t", receptionist: "t", automations: "t" };
  const ok = { operations: { ok: true } };
  assert.notEqual(stepProgress(STEPS, rows(ok), "automation_setup", new Set(), marked).crm, "done", "no crm marker: not done");
  assert.equal(stepProgress(STEPS, rows(ok), "automation_setup", new Set(), { ...marked, crm: "t" }).crm, "done", "both saves: done");
  assert.equal(stepProgress(STEPS, rows(ok), "automation_setup", new Set(["crm"]), marked).crm, "done", "saved in this session");
  assert.notEqual(stepProgress(STEPS, rows({ ...ok, crm: { ok: false } }), "automation_setup", new Set(), { ...marked, crm: "t" }).crm, "done", "marker but no module");
  // an older draft (no markers, or its first marker kept the older ladder) keeps the earlier rule: its saved data
  assert.equal(stepProgress(STEPS, rows(ok), "automation_setup", new Set(), {}).crm, "done");
  assert.equal(stepProgress(STEPS, rows(ok), "automation_setup", new Set(), { business: "t" }, "ai_setup").crm, "done");
  // a draft begun in the journey order (baseline "started") needs the marker
  assert.notEqual(stepProgress(STEPS, rows(ok), "automation_setup", new Set(), marked, "started").crm, "done");
});

// ---- the card and the wizard agree (owner decision, 4 Dec 2026): one resume step from what the server saved
import { savedResume } from "./wizardProgress.js";
test("savedResume: the first step not saved in the journey order, from the markers, the ladder before them and the plan", () => {
  // the plan saved unless a case says otherwise: it comes right after Business (D-311), so an unsaved plan reopens there
  const at = (status, savedSteps = {}, extra = {}) => savedResume(WIZARD_STEPS, { status, savedSteps, planSaved: true, ...extra });
  assert.equal(at("started"), "business");
  assert.equal(at("business_info", { business: "t" }, { planSaved: false }), "plan", "after Business, the plan comes next");
  // the draft of the review: Business, Owner, Phone and AI receptionist saved, the ladder stuck at communications_setup
  // the plan comes right after Business (D-311): a draft without a saved plan reopens there
  assert.equal(at("communications_setup", { business: "t", owner: "t", integrations: "t", receptionist: "t" }, { planSaved: false }), "plan");
  assert.equal(at("communications_setup", { business: "t", owner: "t", integrations: "t", receptionist: "t" }, { planSaved: true }), "operations");
  // optional steps (Phone, Team, CRM) can wait
  assert.equal(at("ai_setup", { business: "t", owner: "t", receptionist: "t", operations: "t" }, { planSaved: true }), "automations");
  // the plan is saved or not by its own record
  const all = { business: "t", owner: "t", integrations: "t", receptionist: "t", operations: "t", team: "t", automations: "t", crm: "t" };
  assert.equal(at("automation_setup", all, { planSaved: false }), "plan");
  assert.equal(at("automation_setup", all), "review");
  // an older draft (no markers): the ladder in the older order says what was saved
  assert.equal(at("ai_setup", {}, { planSaved: true }), "automations", "Phone is optional, so it can wait as the wizard lets it");
  assert.equal(at("communications_setup", {}, { planSaved: true }), "automations");
  // a first marker that kept an older ladder: what that ladder said stays saved
  assert.equal(at("communications_setup", { integrations: "t" }, { savedFrom: "ai_setup", planSaved: true }), "automations");
  // a live receptionist update not confirmed yet reopens that step
  assert.equal(at("automation_setup", all, { planSaved: true, pending: { receptionist: "t" } }), "receptionist");
  assert.equal(at("automation_setup", all, { planSaved: true, pending: { integrations: "t" } }), "integrations", "even an optional step");
});

// #167 4794912776: a step whose live receptionist update isn't confirmed (setup_data.live_sync_pending) is not done in
// the shared progress either, the same as savedResume reopens it
test("a step with a pending live update is not done in the rail, Review or the go-live count", () => {
  const marked = { business: "t", owner: "t", operations: "t", receptionist: "t", integrations: "t" };
  const ok = rows({ operations: { ok: true } });
  assert.equal(stepProgress(STEPS, ok, "communications_setup", new Set(), marked).integrations, "done");
  const p = stepProgress(STEPS, ok, "communications_setup", new Set(), marked, null, { integrations: "t" });
  assert.equal(p.integrations, "todo", "pending: to do, even though the step is optional");
  assert.equal(p.receptionist, "done", "only the pending step");
  assert.equal(stepProgress(STEPS, ok, "communications_setup", new Set(["integrations"]), marked, null, { integrations: "t" }).integrations, "todo",
    "a save in this session with a warning stays pending too");
});

// #182 4794949651: with markers, Hours and services is done only with its own marker (or the ladder kept before the
// first marker), the same rule savedResume uses, so the rail and where setup reopens agree
test("Hours and services needs its marker on a draft with markers, as savedResume does", async () => {
  const { savedResume } = await import("./wizardProgress.js");
  const ok = rows({ operations: { ok: true } });
  const noOps = { business: "t", owner: "t", receptionist: "t" };
  assert.equal(stepProgress(STEPS, ok, "ai_setup", new Set(), noOps).operations, "todo");
  assert.equal(savedResume(STEPS, { status: "ai_setup", savedSteps: noOps }), "operations");
  assert.equal(stepProgress(STEPS, ok, "ai_setup", new Set(), { ...noOps, operations: "t" }).operations, "done");
  assert.equal(stepProgress(STEPS, ok, "ai_setup", new Set(), noOps, "industry_setup").operations, "done", "the ladder before the first marker");
  assert.equal(stepProgress(STEPS, ok, "ai_setup", new Set(["operations"]), noOps).operations, "done", "saved in this session");
  assert.equal(stepProgress(STEPS, rows(), "ai_setup", new Set(), { ...noOps, operations: "t" }).operations, "todo", "a marker without the data");
});

// #167 4794912783: the preview's next step counts this session's confirmed saves (the server records the same marker), and
// a draft without markers keeps its ladder as the server would when the first marker is added
test("resumeInputs: this session's saves count as saved for where setup goes next", async () => {
  const { resumeInputs, savedResume } = await import("./wizardProgress.js");
  const s = { onboardingStatus: "automation_setup", savedSteps: { business: "t", owner: "t", operations: "t", receptionist: "t", integrations: "t" }, savedStepsFrom: null, liveSyncPending: {} };
  assert.equal(savedResume(STEPS, resumeInputs(s, new Set(), null)), "automations");
  assert.equal(savedResume(STEPS, resumeInputs(s, new Set(["automations"]), null)), "review");
  const older = { onboardingStatus: "communications_setup", savedSteps: {}, savedStepsFrom: null, liveSyncPending: {} };
  assert.equal(savedResume(STEPS, resumeInputs(older, new Set(["automations"]), null)), "review", "an older draft's ladder stays");
  assert.deepEqual(resumeInputs(older, new Set(["automations"]), null).savedFrom, "communications_setup");
  // a pending live update still wins
  assert.equal(savedResume(STEPS, resumeInputs({ ...s, liveSyncPending: { receptionist: "t" } }, new Set(["automations"]), null)), "receptionist");
  assert.equal(resumeInputs(s, new Set(), { state: "ok", saved: true }).planSaved, true);
});

// #167 4794912765, #182 4794949630: the snapshot a save commits keeps the live update result noted for that save
test("committedSnapshot keeps the pending entries the save just noted", async () => {
  const { committedSnapshot } = await import("./wizardProgress.js");
  const onScreen = { a: 1, liveSyncPending: {} };
  assert.deepEqual(committedSnapshot(onScreen, { a: 0, liveSyncPending: { receptionist: "t" } }), { a: 1, liveSyncPending: { receptionist: "t" } });
  assert.deepEqual(committedSnapshot({ a: 1, liveSyncPending: { receptionist: "t" } }, { a: 0, liveSyncPending: {} }), { a: 1, liveSyncPending: {} }, "a confirmed update clears it");
  assert.deepEqual(committedSnapshot(onScreen, null), onScreen);
});
