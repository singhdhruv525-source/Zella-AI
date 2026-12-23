// Setting up after approval: the words that need no server (sql/zella_signup_provision.sql, D-351; ARCHITECTURE
// §10.21.6). The server gives each step's state and its words; this file only names the steps and picks a tone.
import { RECEPTIONIST } from "../../receptionistName.js";
export const STEP_TITLES = {
  payment: "Payment",
  draft: `Business details, ${RECEPTIONIST} and phone choice`,
  number: "Phone number",
  receptionist: `${RECEPTIONIST}, the receptionist`,
  number_link: `Number connected to ${RECEPTIONIST}`,
  texting: "Texting registration",
  automations: "Automations",
  welcome_email: "Welcome email",
  go_live_checks: "Go live checks",
  two_step_offer: "Two step sign in",
};

const TONES = { done: "success", failed: "danger", waiting: "warning", running: "warning" };
export const stepTone = (state) => TONES[state] ?? "neutral";
// each state its own label (CodeAnt on PR 940): optional and running never read "Later"
const LABELS = { done: "Done", failed: "Stopped", waiting: "Waiting", running: "In progress", optional: "Optional", later: "Later" };
export const stepLabel = (state) => LABELS[state] ?? "Waiting";

// the number step's own actions (D-356): a search that found nothing is searched again; Pick a number opens the business's
// Phone tab, where the existing number picker orders one
export const retryWords = (step) => (step?.key === "number" && step?.state !== "failed" ? "Search again" : "Try again");
export const pickNumberPath = (data) => (data?.business_id ? `/businesses/${data.business_id}/phone` : null);

export function settingUpSummary(data) {
  const steps = Array.isArray(data?.steps) ? data.steps : [];
  if (!steps.length) return "";
  if (data.status === "done") return "Everything is set up";
  const done = steps.filter((s) => s.state === "done").length;
  return `${done} of ${steps.length} done${data.status === "failed" ? ". One step stopped." : ""}`;
}

const WORDS = {
  NOT_ALLOWED: "Trying a step again needs permission to manage businesses.",
  NOT_FAILED: "That step isn't stopped, so it's already being worked on.",
  NOT_FOUND: "This signup has no setting up yet. Try again from the Signups list.",
};
export const provisionRefusal = (e) => WORDS[e?.code] ?? "That didn't work. Try again.";
