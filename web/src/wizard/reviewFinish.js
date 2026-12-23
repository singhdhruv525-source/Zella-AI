// The Review step's Finish card (owner, 16 Dec 2026, layout A of mock-up create-review-kit): what still blocks finishing,
// from the database's list (setup_finish_check, sql/zella_setup_finish_check.sql) and this screen's own state (unsaved
// changes, the plan still being checked). Pure; tested in web/tests/reviewStepKit.test.mjs.
import { SETUP_GROUPS } from "./groups.js";

// local blockers only this screen knows (unsaved changes, the plan check not answered yet); the rest come from the
// database once it answers, so the two never list the same thing twice
const SCREEN_ONLY = new Set(["Save or discard the changes on this step.", "Checking the saved plan…", "The saved plan couldn't be checked."]);

export const CHECK_FAILED = "What's left couldn't be checked. Choose Try again.";

// check: the server's answer ({ available, ready, problems }), "loading", or an Error; local: finishBlockers(...)
export function finishItems(check, local = []) {
  if (check && typeof check === "object" && check.available === true && Array.isArray(check.problems)) {
    return [...check.problems.map((p) => ({ text: p.text, step: p.step ?? null })), ...local.filter((b) => SCREEN_ONLY.has(b.text))];
  }
  // not installed yet (the server's finish then keeps its own checks) or still checking: this screen's own list decides
  if (check === "loading" || (check && typeof check === "object" && !(check instanceof Error) && check.available === false)) return local;
  // anything else (a failed read, or an answer of another shape) is one the server's finish refuses with 503 until the
  // check works, so it blocks Finish here too (CodeAnt on #856)
  return [...local, { text: CHECK_FAILED, step: null }];
}

// the checklist's rows, grouped as the step rail groups the steps
export function reviewGroups(rows) {
  return SETUP_GROUPS.map((g) => ({ name: g.name, rows: rows.filter((r) => g.steps.includes(r.key)) })).filter((g) => g.rows.length);
}

// a row's badge: the word the row already carries; grey for not yet and optional, red only for something that failed
// (a rejected document, a plan that couldn't be checked), as the rail says it
export const ROW_TONE = { done: "success", failed: "danger", notyet: "neutral", optional: "neutral" };

// A step's place among the steps the wizard shows (the wizard's goTo takes that place); null when it isn't shown now
// (Texting registration and Locations come and go), so no button leads to the wrong step (CodeAnt on #856)
export function shownStep(steps, key) {
  const i = key ? (steps ?? []).findIndex((s) => s.key === key) : -1;
  return i >= 0 ? i : null;
}
