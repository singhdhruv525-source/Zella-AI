// The New signups pages' words and rules that need no server (ARCHITECTURE §10.21.13 step 5; the owner approved the
// mock-ups, 21 Dec 2026). The decisions themselves are the database's (sql/zella_signup_approval.sql:
// zella_admin_signup_list, _get, _decide); these only say them in words. Pure: web/tests/signupsAdmin.test.mjs.
import { modelRows } from "../../business/aiModel.js";
import { RECEPTIONIST } from "../../receptionistName.js";

export const FILTERS = Object.freeze([
  { key: "waiting", label: "Waiting for review" },
  { key: "changes", label: "Changes asked" },
  { key: "approved", label: "Approved" },
  { key: "declined", label: "Declined" },
  { key: "all", label: "All" },
]);
export const filterOf = (key) => (FILTERS.some((f) => f.key === key) ? key : "waiting");

const STATUS = {
  submitted: ["info", "Waiting for review"],
  changes_requested: ["warning", "Changes asked"],
  approved: ["success", "Approved"],
  live: ["success", "Live"],
  declined: ["danger", "Declined"],
  refunded: ["danger", "Declined, refunded"],
};
export const statusBadge = (s) => { const [tone, label] = STATUS[s] ?? ["neutral", "Unknown"]; return { tone, label }; };

// how long a signup has waited, as a badge: the owners promise about 10 minutes (D-334), so 10 or more is red
export function waitBadge(minutes) {
  if (typeof minutes !== "number" || !Number.isFinite(minutes) || minutes < 0) return null;
  const words = minutes < 60 ? `${minutes} min` : `${Math.floor(minutes / 60)} h${minutes % 60 ? ` ${minutes % 60} min` : ""}`;
  return { tone: minutes >= 10 ? "danger" : "warning", label: `Waiting ${words}` };
}

const TIER = { core: "Core", nova: "Nova", apex: "Apex" };
export function planWords(plan) {
  const t = TIER[plan?.tier] ?? "";
  const i = plan?.interval === "yearly" ? "yearly" : plan?.interval === "monthly" ? "monthly" : "";
  return [t, i].filter(Boolean).join(", ");
}

// money in dollars, cents only when there are any: $886, $886.50
export function money(minor) {
  if (typeof minor !== "number" || !Number.isFinite(minor)) return "";
  const d = minor / 100;
  return `$${d.toLocaleString("en-US", { minimumFractionDigits: minor % 100 ? 2 : 0, maximumFractionDigits: 2 })}`;
}

// The reasons an admin picks (owner, 21 Dec 2026, D-338: picked, never typed). The lists are the server's
// (zella_signup_reasons, sent with the review); the screen shows its words and sends its codes. A note is optional,
// up to 500 characters, and needed only for the decline reason "Other".
export const NOTE_MAX = 500;
export const changeOptions = (reasons) => (Array.isArray(reasons?.changes) ? reasons.changes.filter((o) => o?.code && o?.words) : []);
export const declineOptions = (reasons) => (Array.isArray(reasons?.decline) ? reasons.decline.filter((o) => o?.code && o?.words) : []);
const noteProblem = (note) => (String(note ?? "").trim().length > NOTE_MAX ? `Keep the note under ${NOTE_MAX} characters.` : null);
// what keeps Send or Decline off, in words (null when it may go)
export function changesProblem(codes, note) {
  if (!Array.isArray(codes) || codes.length === 0) return "Tick at least one thing to fix.";
  return noteProblem(note);
}
export function declineProblem(reasons, code, note) {
  const pick = declineOptions(reasons).find((o) => o.code === code);
  if (!pick) return "Choose a reason.";
  if (pick.note_required && String(note ?? "").trim().length < 10) return "For Other, write a note of at least 10 characters. The business reads it.";
  return noteProblem(note);
}

// the reviewer's three checks before Approve (the approved mock-up); all three are needed
export const APPROVE_CHECKS = Object.freeze([
  { key: "id", label: "ID matches the owner's name" },
  { key: "real", label: "Business is real and in an open industry" },
  { key: "answers", label: "Answers are safe to say on calls" },
]);
export const checksDone = (c) => APPROVE_CHECKS.every(({ key }) => c?.[key] === true);

// the AI model select (D-337): the server's approved list, labelled as the business page labels it; the platform
// default is sent as "default", a model by its value. Only models whose test calls passed can be picked, and the
// platform default only while one is set (with none, the server refuses MODEL_REQUIRED; #928 review).
export function modelOptions(models) {
  const hasDefault = Boolean(models?.default);
  return modelRows(models ?? {}).map((r) => (r.value === ""
    ? { ...r, value: "default", selectable: hasDefault, ...(hasDefault ? {} : { badge: "No platform default set", tone: "warning" }) }
    : r));
}
// the model the reviewer picked, only while it can still be picked (the list can change under the reviewer)
export const chosenModelOf = (models, value) => modelOptions(models).find((o) => o.value === value && o.selectable) ?? null;
export const modelLabel = (models, value) => modelOptions(models).find((r) => r.value === value)?.label ?? "";

export const validCode = (c) => /^\d{6}$/.test(String(c ?? "").replace(/\s/g, ""));

// the provisioning job's steps (ARCHITECTURE §10.21.6, D-336), in the job's order, with what each does
export const PROVISION_STEPS = Object.freeze({
  draft: ["content_copy", "Copy the details into the business", `Business, Teach ${RECEPTIONIST} cards, voice and plan`],
  number: ["call", "Buy the phone number", "Telnyx, the phone carrier"],
  receptionist: ["support_agent", "Create the receptionist", "Vapi, the voice provider, with the voice chosen at signup"],
  number_link: ["link", "Link the number to the receptionist", `So calls to the number reach ${RECEPTIONIST}`],
  texting: ["sms", "Texting profile and registration", "Telnyx: the business's own texting profile, registration started"],
  automations: ["bolt", "Turn on the automations for the plan", "n8n, the automation workers"],
  payment: ["payments", "Charge the card hold, then start the subscription", "Stripe, the payment service: the capture, then the subscription with its first renewal one period later"],
  welcome_email: ["mail", "Welcome email", "Resend, the email service"],
  go_live_checks: ["fact_check", "Go live checks and test calls", "Test calls on the real line"],
  two_step_offer: ["shield_lock", "Owner offered two step sign in (optional)", "Offered before the owner first opens the CRM. Never holds up going live"],
});
const STEP_STATE = {
  done: ["success", "Done"], working: ["info", "Working"], waiting: ["neutral", "Waiting"],
  failed: ["danger", "Failed"], optional: ["neutral", "Optional"],
};
export const stepBadge = (s) => { const [tone, label] = STEP_STATE[s] ?? ["neutral", "Waiting"]; return { tone, label }; };
export function jobRows(job) {
  const steps = Array.isArray(job?.steps) ? job.steps : [];
  return steps.map((s) => {
    const [icon, title, detail] = PROVISION_STEPS[s?.key] ?? ["pending", String(s?.key ?? "Step"), ""];
    return { key: s?.key, icon, title, detail, state: s?.state ?? "waiting", error: s?.error ?? null };
  });
}

// D-340: the card hold, in words for the reviewer (the server's hold: state, deadline, fraud check, the card's country)
export function holdBadge(hold) {
  if (!hold) return null;
  if (hold.state === "captured") return { tone: "success", label: "Charged" };
  if (hold.state === "released") return { tone: "neutral", label: "Hold released" };
  if (typeof hold.hours_left === "number") {
    const h = hold.hours_left;
    return { tone: h < 24 ? "danger" : h < 48 ? "warning" : "info", label: h < 1 ? "Hold ends within the hour" : `Hold ends in ${h < 48 ? `${h} hours` : `${Math.floor(h / 24)} days`}` };
  }
  return { tone: "info", label: "Card held" };
}
const RELEASE_WORDS = {
  decline: "Released because the signup was declined. Nothing was charged.",
  review_timeout: "Released: nobody decided in time. The business can pay again.",
  no_agreement: "Released at once: no agreement was recorded.",
  duplicate: "Released: a second hold on the same signup.",
  hold_lapsed: "The hold ended before it could be charged. The business was asked to pay again.",
  stripe_expired: "Stripe, the payment service, ended the hold. Nothing was charged.",
};
export function holdLine(hold) {
  if (!hold) return "";
  const amount = money(hold.amount_minor);
  if (hold.state === "captured") return `${amount} charged at approval.`;
  if (hold.state === "released") return RELEASE_WORDS[hold.released_reason] ?? "Released. Nothing was charged.";
  return `${amount} held on the card, not charged. It's charged when you approve and released if you decline.`;
}
export const AUTO_BADGE = Object.freeze({ tone: "info", label: "Approved automatically" });
export const ID_CHECK_BADGE = Object.freeze({ tone: "warning", label: "ID to check" });

// the refund of a declined signup, in words
export function refundWords(r) {
  if (!r || r.state === "none") return "Nothing was paid, so there is nothing to refund.";
  const amount = money(r.amount_minor);
  if (r.state === "processed") return `Refunded in full: ${amount}.`;
  if (r.state === "failed") return `The refund of ${amount} needs a person: one part failed. Check Billing.`;
  return `Full refund of ${amount} started. It usually shows in 5 to 10 business days.`;
}

// the risk flags as words come from the server; none is said, never left blank
export const riskWords = (list) => (Array.isArray(list) && list.length ? list : []);

// The server's refusals in words (never a code on screen). Anything unknown says nothing was changed.
const REFUSAL = {
  NOT_ALLOWED: "Your role can't see new signups.",
  OWNER_REQUIRED: "Only a Zella Voice owner can decide a signup. Nothing was changed.",
  FRESH_CODE_REQUIRED: "For this decision, enter a new code from your authenticator app. Nothing was changed.",
  MODEL_REQUIRED: "Choose the AI model for this business. Nothing was changed.",
  NOT_IN_ALLOWED_LIST: "That model is not on the approved list. Nothing was changed.",
  NEEDS_PASSING_EVAL: "That model has no passing test calls, so it can't be used yet. Nothing was changed.",
  REASON_REQUIRED: "Choose a reason from the list. Nothing was changed.",
  REASON_TOO_LONG: "Keep the note under 1,000 characters. Nothing was changed.",
  NOTE_REQUIRED: "For Other, write a note of at least 10 characters. Nothing was changed.",
  NOTE_TOO_LONG: "Keep the note under 500 characters. Nothing was changed.",
  CHANGES_REQUIRED: "Tick at least one thing to fix. Nothing was changed.",
  ALREADY_DECIDED: "Someone already decided this signup. Nothing was changed. The page shows their decision.",
  HOLD_RELEASED: "The card hold has ended, so this signup can't be approved until the business pays again. Nothing was changed.",
  WAITING_FOR_CHANGES: "This signup is waiting for the business to make the changes asked. You can approve it once they send it back.",
  NOT_SUBMITTED: "This signup isn't sent for review yet. Nothing was changed.",
  NOT_FOUND: "This signup no longer exists. Nothing was changed.",
  INVALID_INPUT: "That couldn't be read. Nothing was changed. Try again.",
};
// the code the server raised: Supabase passes the exception's message ("CODE" or "CODE: detail")
export function codeOf(e) {
  if (e?.code && /^[A-Z][A-Z_]{2,}$/.test(e.code)) return e.code;
  const m = /^([A-Z][A-Z_]{2,})(?::|$)/.exec(String(e?.message ?? "").trim());
  return m ? m[1] : "";
}
export const needsFreshCode = (e) => codeOf(e) === "FRESH_CODE_REQUIRED";
export const decidedElsewhere = (e) => ["ALREADY_DECIDED", "NOT_FOUND"].includes(codeOf(e));
export function signupRefusal(e) {
  const c = codeOf(e);
  if (REFUSAL[c]) return REFUSAL[c];
  if (/could not find the function|PGRST202/i.test(String(e?.message ?? ""))) return "Signups needs the latest Zella Voice update.";
  // no answer at all: the decision may or may not have been saved (NN-11)
  if (!c && !(typeof e?.status === "number" && e.status < 500)) return "We couldn't confirm the decision. It may or may not have been saved. Check the signup's status before deciding again.";
  return "That didn't work. Nothing was changed. Try again.";
}

// what a list or review shows (UX-1): a first load that failed is an error, never empty; no permission is its own state
// "Show more": the next page joins the rows already shown (a row already shown is never repeated); the counts and the
// cursor come from the newer page
export function mergePage(was, page) {
  const seen = new Set((was?.rows ?? []).map((r) => r.id));
  return { ...page, rows: [...(was?.rows ?? []), ...(page?.rows ?? []).filter((r) => !seen.has(r.id))] };
}

export function pageState({ answer, error, loading }) {
  if (codeOf(error) === "NOT_ALLOWED") return "denied";
  if (!answer) return error && !loading ? "error" : "loading";
  if (error) return "stale";
  return Array.isArray(answer.rows) && answer.rows.length === 0 ? "empty" : "ready";
}

export const EMPTY_WORDS = {
  waiting: ["Nobody is waiting", "New signups appear here the moment a business submits. The owners get an alert at once."],
  changes: ["No changes asked", "Signups you asked to change appear here until the business sends them back."],
  approved: ["None approved yet", "Approved signups appear here with their setup progress."],
  declined: ["None declined", "Declined signups appear here; their card hold is released."],
  all: ["No signups yet", "Businesses that sign themselves up and pay appear here."],
};
