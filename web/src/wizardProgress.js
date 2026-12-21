// Setup wizard progress, worked out from what is SAVED (never from which step is on screen), so a step that was only
// looked at or skipped is not shown as done.

// Server progress, in order (businesses.onboarding_status). A save of a step moves it forward.
export const STATUS_ORDER = ["started", "business_info", "owner_setup", "industry_setup", "ai_setup", "communications_setup",
  "automation_setup", "testing", "ready", "active"];
// The setup wizard's steps, in the business journey's order (owner decision, 1 Dec 2026; the Setup builder's rail
// groups them as Business, Owner, Phone number, AI receptionist, Before calls). Save and continue follows this order.
export const WIZARD_STEPS = [
  { key: "business", label: "Business" },
  // right after Business (owner, 15 Dec 2026, D-311: "plan step should come at very first bcz there are phone number
  // location everything is according to the plan"): what later steps offer follows the plan; the business must exist to
  // hold it, so it can't come before Business
  { key: "plan", label: "Plan and pricing" },
  { key: "owner", label: "Owner and verification" },
  { key: "integrations", label: "Phone number", optional: true },
  // step 3 in parts (owner, 14 Dec 2026: "Divide step three in parts ... Like 4")
  { key: "texting", label: "Texting registration", optional: true, onlyWhen: "texting" },
  { key: "connections", label: "Connections", optional: true },
  { key: "receptionist", label: "AI receptionist" },
  { key: "operations", label: "Hours and services" },
  { key: "team", label: "Team", optional: true },
  { key: "automations", label: "Automations" },
  { key: "crm", label: "CRM setup", optional: true },
  // after the plan, because what they offer depends on it: the add ons the plan allows (owner decision O7, PR #177) and,
  // only when the server says the business can have more than one location, Locations (approved mock-up MA2, D2)
  { key: "addons", label: "Add ons", optional: true },
  { key: "locations", label: "Locations", optional: true, onlyWhen: "locations" },
  { key: "review", label: "Review" },
];
// The steps this wizard shows: a step with onlyWhen appears only when that flag is true (Locations: the server's
// allowance says more than one location, business/locations.js showLocations). Every other step always shows.
export const visibleSteps = (steps, flags = {}) => steps.filter((s) => !s.onlyWhen || flags[s.onlyWhen] === true);

// The index in the steps now shown (to) of the step that was at index in the steps shown before (from), so a step
// appearing or going (Locations) never moves the admin to another step or past the end. A step that went: the nearest
// step before it that is still shown.
export function sameStep(from, index, to) {
  if (!to.length) return 0;
  for (let k = Math.min(index, from.length - 1); k >= 0; k--) {
    const i = to.findIndex((s) => s.key === from[k]?.key);
    if (i >= 0) return i;
  }
  return Math.max(0, Math.min(index, to.length - 1));
}

// The next step from onboarding_status alone: the stage labels on the Businesses list name it (ownerFormat.js). The
// wizard itself reopens at resumeKey, from what was saved. onboarding_status is a one way ladder in the older step order
// (business, owner, hours, team, receptionist, phone, automations), so a status names the journey order's next step
// only where both orders agree. communications_setup is ambiguous: in the journey order it means Phone was saved (next:
// AI receptionist); in the older order everything through Phone was (next: Automations). It names the earlier one,
// "receptionist", so nothing is skipped. business_info names Plan: Plan comes right after Business (D-311) and its save
// doesn't move the ladder, so the ladder can't say the plan is saved (the resume answer's planSaved can). Any other
// status reopens at the first step.
// a step chosen in one list of steps, found again by its key in the list shown now (Locations can come or go while a
// question about unsaved changes is open); a step that went away gives the fallback
export const stepIndexOf = (steps, key, fallback) => { const i = steps.findIndex((s) => s.key === key); return i >= 0 ? i : fallback; };

// A step named in the address (or by an Edit button): its index in the steps shown; null while it isn't listed and the
// steps may still change (the Locations read hasn't settled), so the wizard waits instead of opening another step; -1
// once the steps are known and it isn't one of them
export function namedStep(steps, key, stepsKnown) {
  const i = key ? steps.findIndex((s) => s.key === key) : -1;
  if (i >= 0) return i;
  return stepsKnown || !key ? -1 : null;
}

// While a named step isn't listed and the steps may still change, the wizard says it is opening that step (by its
// own label) instead of showing another step's form; null when there is nothing to wait for
export function openingStep(steps, key, stepsKnown) {
  if (!key || namedStep(steps, key, stepsKnown) !== null) return null;
  return WIZARD_STEPS.find((s) => s.key === key)?.label ?? "that step";
}

export const RESUME_AT = {
  started: "business",
  business_info: "plan",
  owner_setup: "integrations",
  industry_setup: "integrations",
  ai_setup: "integrations",
  communications_setup: "receptionist",
  automation_setup: "crm",
  testing: "review",
  ready: "review",
  active: "review",
};
// A step key from an address (/businesses/<id>/setup/<step>), or null when it isn't one: the Edit buttons on a
// business's page open the step that card belongs to.
export const wizardStepFromPath = (key) => (WIZARD_STEPS.some((s) => s.key === key) ? key : null);
// The address that opens setup for a business, at one step when given (an unknown step opens where setup resumes).
export const setupPath = (businessId, step) => `/businesses/${businessId}/setup${wizardStepFromPath(step) ? `/${step}` : ""}`;
export const resumeStep = (status) => WIZARD_STEPS.find((s) => s.key === (RESUME_AT[status] ?? WIZARD_STEPS[0].key));

const rank = (status) => Math.max(0, STATUS_ORDER.indexOf(status));

// The status a step's save moves setup to (index.ts / onboarding.ts advance()).
const SAVED_AT = { receptionist: "ai_setup", integrations: "communications_setup", automations: "automation_setup", review: "testing" };

// rows: the review rows ({ key, ok, required }) computed from saved data. savedKeys: steps saved in this session.
// savedSteps: setup_data.saved_steps from the server ({ [stepKey]: ISO time }, each save records its own step). A draft
// with none at all is older and was set up in the older order, where the ladder (status) says what was saved.
// savedFrom: setup_data.saved_steps_from, the ladder as it was before the first marker was added (saved_steps.ts). An
// older draft keeps what that ladder said was saved; a draft begun in the journey order has it at "started" or none.
// pending: setup_data.live_sync_pending: a step whose live receptionist update isn't confirmed is to do, even an optional
// one (savedResume reopens it too).
// Returns { [stepKey]: "done" | "todo" | "optional" }.
// Whether a step's save is recorded: by the server (its marker, or the ladder for an older draft) or in this session
function stepSaved(key, status, savedKeys, savedSteps, savedFrom) {
  const recorded = savedSteps && typeof savedSteps === "object" && Object.keys(savedSteps).length > 0;
  const before = STATUS_ORDER.includes(savedFrom) ? savedFrom : null;
  const byServer = key === "review" || !recorded
    ? SAVED_AT[key] && rank(status) >= rank(SAVED_AT[key])
    : Object.hasOwn(savedSteps, key) || Boolean(before && SAVED_AT[key] && rank(before) >= rank(SAVED_AT[key]));
  return Boolean(savedKeys.has(key) || byServer);
}

// The steps whose save is recorded, whatever their data says: Review asks this per row (agreedRows), so a missing
// fallback number never makes the step's other rows read as saved or unsaved (CodeAnt on #837)
export const savedStepKeys = (steps, status, savedKeys, savedSteps, savedFrom = null) =>
  new Set(steps.filter((s) => stepSaved(s.key, status, savedKeys, savedSteps, savedFrom)).map((s) => s.key));

export function stepProgress(steps, rows, status, savedKeys, savedSteps, savedFrom = null, pending = null) {
  const out = {};
  const recorded = savedSteps && typeof savedSteps === "object" && Object.keys(savedSteps).length > 0;
  const before = STATUS_ORDER.includes(savedFrom) ? savedFrom : null;
  for (const step of steps) {
    const mine = rows.filter((r) => r.key === step.key);
    const dataOk = mine.length > 0 && mine.every((r) => r.ok);
    const saved = stepSaved(step.key, status, savedKeys, savedSteps, savedFrom);
    let done;
    if (step.key === "review") done = Boolean(saved);
    // CRM has no ladder status: it is two saves (modules, then terminology) and only the terminology save records the
    // crm marker. With markers it needs that marker too, so a partial save (modules only) is not done; an older draft
    // (no markers, or a first marker that kept an older ladder than "started") keeps the earlier rule, its data.
    else if (step.key === "crm") done = dataOk && (!recorded || Boolean(before && before !== "started") || savedKeys.has("crm") || Object.hasOwn(savedSteps, "crm"));
    // Hours and services on a draft with markers: its own marker, or the ladder before the first marker, as savedResume
    // reads it (the rail and where setup reopens agree); an older draft without markers keeps its data rule
    else if (step.key === "operations" && recorded) done = dataOk && (savedKeys.has("operations") || Object.hasOwn(savedSteps, "operations") || Boolean(before && rank(before) >= rank("industry_setup")));
    // step 3's Connections and Texting registration parts: done from their own saved marker (the database records
    // connections and texting), and Texting also from its saved details, its Review row (CodeAnt nitpick on #837)
    else if (step.key === "connections") done = savedKeys.has(step.key) || (recorded && Object.hasOwn(savedSteps, step.key)) || (mine.length > 0 && dataOk);
    // Texting registration: only from its Review row (every detail the database needs, or a request waiting or approved;
    // textingRow), never from its saved marker alone, so it agrees with the step's Details collected (CodeAnt on #837)
    else if (step.key === "texting") done = mine.length > 0 && dataOk;
    else if (SAVED_AT[step.key]) done = Boolean(saved) && (mine.length === 0 || dataOk);
    else done = dataOk;
    const waiting = pending && typeof pending === "object" && Object.hasOwn(pending, step.key);
    out[step.key] = waiting ? "todo" : done ? "done" : step.optional ? "optional" : "todo";
  }
  return out;
}

// What savedResume reads for a loaded draft s, with this session's confirmed saves (savedKeys) counted as saved: the
// server records the same markers. A draft with no markers yet keeps its ladder as the server does with the first
// marker (saved_steps_from). plan: the saved-plan check ({ state, saved }) or null.
export function resumeInputs(s, savedKeys, plan) {
  const server = s.savedSteps && typeof s.savedSteps === "object" ? s.savedSteps : {};
  const session = Object.fromEntries([...(savedKeys ?? [])].map((k) => [k, "this session"]));
  const first = Object.keys(server).length === 0 && Object.keys(session).length > 0;
  return { status: s.onboardingStatus, savedSteps: { ...server, ...session }, savedFrom: first ? (s.savedStepsFrom ?? s.onboardingStatus) : s.savedStepsFrom,
    pending: s.liveSyncPending, planSaved: plan?.state === "ok" && Boolean(plan.saved) };
}

// The snapshot a save commits as saved: what was on screen, with the live update result just noted for that save
// (current: the saved snapshot after notePending), so the header and the unsaved check read the same (#167 4794912765)
export const committedSnapshot = (onScreen, current) => (current ? { ...onScreen, liveSyncPending: current.liveSyncPending ?? {} } : onScreen);

// Where the wizard reopens a draft: the first step in the journey order that isn't done (optional steps can wait),
// else Review. progress: stepProgress(...).
export const resumeKey = (steps, progress) => steps.find((s) => progress[s.key] === "todo")?.key ?? "review";
// The status that proves a step was saved on the one way ladder (the older step order): business_info after Business,
// owner_setup after Owner, industry_setup after Hours and services, then the SAVED_AT ones.
const LADDER = { business: "business_info", owner: "owner_setup", operations: "industry_setup", ...SAVED_AT };

// Where setup reopens, from what the server saved only (owner decision, 4 Dec 2026): the wizard opens a draft here and
// the Businesses list names it, so the two always agree. A step is saved when its marker is in setup_data.saved_steps
// (each save records its own, in its transaction), or, for an older draft, when the ladder (status, or saved_steps_from
// kept with the first marker) says so; the plan by its own record (planSaved); Review by the ladder. A step whose live
// receptionist update isn't confirmed yet (setup_data.live_sync_pending) reopens, even an optional one. Pure.
export function savedResume(steps, { status, savedSteps, savedFrom = null, pending = null, planSaved = false }) {
  const recorded = savedSteps && typeof savedSteps === "object" && Object.keys(savedSteps).length > 0;
  const before = STATUS_ORDER.includes(savedFrom) ? savedFrom : null;
  const ladder = (from, key) => Boolean(LADDER[key] && from && rank(from) >= rank(LADDER[key]));
  for (const step of steps) {
    if (pending && typeof pending === "object" && Object.hasOwn(pending, step.key)) return step.key;
    let saved;
    if (step.key === "review") saved = ladder(status, "review");
    else if (step.key === "plan") saved = Boolean(planSaved);
    else if (recorded) saved = Object.hasOwn(savedSteps, step.key) || ladder(before, step.key);
    else saved = ladder(status, step.key);
    if (!saved && !step.optional) return step.key;
  }
  return "review";
}

// Whether the saved-plan check has answered (ok or error). A draft reopens at resumeKey only then: before it answers,
// Plan reads as not done and a fully saved draft would open at Plan instead of Review.
export const planSettled = (planStatus) => planStatus?.state === "ok" || planStatus?.state === "error";

// Unsaved changes: compare what is on screen with what was last saved. Documents upload straight away, so they
// never count as unsaved.
// What callers hear (callerGreeting) is read from the server, never typed, so it never counts either.
const comparable = (setup) => JSON.stringify({ ...setup, documents: undefined, invitation: undefined, callerGreeting: undefined });
export const hasUnsavedChanges = (setup, saved) => Boolean(saved) && comparable(setup) !== comparable(saved);

// Whether the wizard loads the voice list again (CreateBusinessWizard.jsx). The server lists only voices in the
// business's languages, within its plan (sql/zella_admin_languages.sql), and the plan can change while the wizard is
// open, so the list is loaded every time the Receptionist or Review step is entered, and again on those steps when the
// business or its saved language changes. info: the last load ({ state, businessId, language }).
export const VOICE_STEPS = ["receptionist", "review"];
export function voicesNeedLoading({ businessId, step, previousStep, info, language }) {
  if (!businessId || !VOICE_STEPS.includes(step)) return false;
  if (step !== previousStep) return true;
  return !(info?.state === "ok" && info.businessId === businessId && info.language === language);
}
