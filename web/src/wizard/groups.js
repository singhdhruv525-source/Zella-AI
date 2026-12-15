// The Setup builder's left rail and slim header (admin redesign screen 3, owner approved mock-up, 1 Dec 2026). The
// setup wizard's ten steps (WIZARD_STEPS in wizardProgress.js) grouped by the business journey. A step's state comes
// only from stepProgress (what is saved on the server), never from which step is on screen. Pure; tested in
// web/tests/setupBuilder.test.mjs.
import { formatRelative } from "../lib/format.js";

// Journey groups, by WIZARD_STEPS key, in the same order as WIZARD_STEPS (and Save and continue).
export const SETUP_GROUPS = Object.freeze([
  { name: "Business", steps: ["business", "plan"] },
  { name: "Owner", steps: ["owner"] },
  { name: "Phone number", steps: ["integrations", "texting", "connections"] },
  { name: "AI receptionist", steps: ["receptionist", "operations", "team"] },
  { name: "Before calls", steps: ["automations", "crm", "addons", "locations", "review"] },
]);

// The step's own label, with "and" for the ampersand (as the Businesses list says it)
export const railLabel = (step) => String(step?.label ?? "").replace(/ & /g, " and ");

// Grey with a word for not yet, red only for something that failed (a rejected document, a plan that couldn't be checked)
const SAID = { done: "saved and complete", optional: "optional, not set up", failed: "needs attention" };
const WORD = { done: "Done", optional: "Optional", failed: "Needs attention", todo: "Not yet" };

// steps: WIZARD_STEPS; progress: stepProgress(...) ({} before the first save); current: the open step's index;
// saved: whether the business exists yet (before that only the first step can be opened); failed: step keys with a
// failed check (agreedRows)
export function railGroups(steps, progress, current, saved, failed = new Set()) {
  const index = Object.fromEntries(steps.map((s, i) => [s.key, i]));
  return SETUP_GROUPS.map((group) => ({
    name: group.name,
    items: group.steps.filter((key) => key in index).map((key) => {
      const i = index[key];
      const state = progress[key] === "done" ? "done" : failed.has(key) ? "failed" : progress[key] === "optional" ? "optional" : "todo";
      const label = railLabel(steps[i]);
      return {
        key, index: i, label, state, current: i === current, word: WORD[state] ?? "",
        ariaLabel: `${label}: ${SAID[state] ?? "not complete"}`,
        disabled: i > 0 && !saved,
      };
    }),
  }));
}

export const setupTitle = (name, saved) => (saved && String(name ?? "").trim() ? `Set up ${String(name).trim()}` : "Create a business");

// "Saved 3 minutes ago", only after a save the server confirmed (savedAt: its time in ms, or null)
export function savedWords(savedAt, now = Date.now()) {
  if (!savedAt) return "";
  const ago = formatRelative(savedAt, now);
  return ago ? `Saved ${ago === "Just now" ? "just now" : ago}` : "";
}

// "2 of 10 done", from stepProgress: what is saved, never which step is on screen
export const doneCount = (steps, progress) => `${steps.filter((s) => progress[s.key] === "done").length} of ${steps.length} done`;

// The Review step's rows (reviewRows in setupData.js) made to agree with the rail: a step whose data looks right but
// whose save the server hasn't recorded yet is not done on either. Each row gets a state and its word.
// progress: stepProgress(...), or null to take the rows as they are.
const ROW_WORD = { done: "Done", optional: "Optional", failed: "Needs attention", notyet: "Not yet" };
// saved: the step keys whose save is recorded (savedStepKeys); with it each row asks about its own step, so one missing
// row (the fallback number) never skips the unsaved check for the others (CodeAnt on #837). Without it, as before.
export function agreedRows(rows, progress, saved = null) {
  return rows.map((row) => {
    const allOk = rows.filter((r) => r.key === row.key).every((r) => r.ok);
    const unsaved = Boolean(progress) && progress[row.key] !== "done" && (saved ? !saved.has(row.key) : allOk);
    // with progress, Optional only for a step the rail calls optional; a required step not saved yet is Not yet
    // a required row is Not yet when missing, even on an optional step (the fallback number; CodeAnt nitpick on #837)
    const pending = row.required ? "notyet" : progress ? (progress[row.key] === "optional" ? "optional" : "notyet") : "optional";
    const state = row.ok && !unsaved ? "done" : row.failed ? "failed" : pending;
    return { ...row, state, word: ROW_WORD[state] };
  });
}

// Why Finish is disabled, in the order to fix it; step: the step key that fixes it, or null
export function finishBlockers({ ownerEmail, docsReady, dirty, planStatus, fallback }) {
  const out = [];
  if (!ownerEmail) out.push({ text: "Add the owner's email.", step: "owner" });
  if (!docsReady) out.push({ text: "Upload the required documents.", step: "owner" });
  if (fallback === false) out.push({ text: "Save the fallback number.", step: "integrations" });
  if (dirty) out.push({ text: "Save or discard the changes on this step.", step: null });
  if (!planStatus || planStatus.state === "loading") out.push({ text: "Checking the saved plan…", step: null });
  else if (planStatus.state === "error") out.push({ text: "The saved plan couldn't be checked.", step: "plan" });
  else if (!planStatus.saved) out.push({ text: "Save the plan.", step: "plan" });
  return out;
}

// Whether a failed call's answer guarantees it wrote nothing: a refusal the function answered (4xx), or NOT_INSTALLED
// (the save doesn't exist yet). A gateway error (502, 504), a 500 or a lost answer may hide a save that committed.
export const refusedAnswer = (err) => (err?.status >= 400 && err?.status < 500) || err?.code === "NOT_INSTALLED";
// The header's state after a failed save: "partial" (an earlier write of the step went through), "refused" (nothing
// was saved) or "unconfirmed" (it may have been saved). UX-1, UX-2.
export function saveOutcome(err, wrote) {
  if (wrote) return "partial";
  return refusedAnswer(err) ? "refused" : "unconfirmed";
}
// The header while a save's live receptionist update isn't confirmed (setup_data.live_sync_pending, owner decision 4 Dec
// 2026): the step is saved, the receptionist may not have it yet; reopening goes back to that step.
export const liveUpdateWords = (pending) => (pending && typeof pending === "object" && Object.keys(pending).length
  ? "Saved. The receptionist update isn't confirmed yet." : "");
export const savedHeader = (outcome) => ({ refused: "Not saved", unconfirmed: "Save not confirmed", partial: "Partly saved" })[outcome] ?? "";

// A save that didn't go through says whether anything was saved (UX-10). checked: stopped by the screen's own check
// before anything was sent; partly: some of the step's writes went through before one failed; unconfirmed: the server's
// answer never came back, so whether the last write went through isn't known (never called "Not saved").
export function saveProblem(text, { checked = false, partly = false, unconfirmed = false } = {}) {
  if (checked) return `${text} Nothing was saved.`;
  const head = partly && unconfirmed ? "Part of this step was saved, and the rest isn't confirmed."
    : partly ? "Only part of this step was saved." : unconfirmed ? "Save not confirmed." : "Not saved.";
  return `${head} Your changes are still here. ${text}`;
}

// The unsaved changes dialog's Save changes (CodeAnt 4921312133): the step's checks run before the dialog closes. When
// one stops the save, the dialog stays open with where the admin was going and why (pending: { to, at }); else null
// (the dialog closes and the save goes on).
export const pendingAfterCheck = (pending, problem) => (problem ? { ...pending, problem } : null);
