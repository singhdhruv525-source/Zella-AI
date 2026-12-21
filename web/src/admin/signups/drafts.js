// Signup drafts (D-348; ARCHITECTURE §10.21.16; the owner approved the mock-ups with the Help chat, 21 Dec 2026): the
// words and rules of the Drafts tab, "Continue this signup" and the business's "Filled in by Zella Voice" marks. The
// rules themselves are the database's (sql/zella_signup_drafts.sql); these only say them in words. Pure:
// web/tests/signupDrafts.test.mjs.
import { STEPS, TEACH, TOP_QUESTIONS, errorCode, signupError, usTime } from "../../signup/signupModel.js";
import { codeOf } from "./signups.js";

// the Signups page's three tabs: the review queue (its own filters), the drafts, and the decided ones
export const GROUPS = Object.freeze([
  { key: "review", label: "Waiting for review", filters: ["waiting", "changes"] },
  { key: "drafts", label: "Drafts" },
  { key: "decided", label: "Decided", filters: ["approved", "declined", "all"] },
]);
// ?show= a queue filter, or "drafts"
export function groupOf(show) {
  if (show === "drafts") return "drafts";
  return GROUPS.find((g) => g.filters?.includes(show))?.key ?? "review";
}

export const DRAFT_FILTERS = Object.freeze([
  { key: "all", label: "All" },
  { key: "chat", label: "Open chat" },
  { key: "not_paid", label: "Not paid" },
  { key: "held", label: "Card held" },
]);
export const draftFilterOf = (key) => (DRAFT_FILTERS.some((f) => f.key === key) ? key : "all");
export const DRAFT_EMPTY = {
  all: ["No drafts", "Every business that starts signing up shows here until it sends its signup for review."],
  chat: ["No open chats", "Drafts whose business is in the Help chat show here first."],
  not_paid: ["None unpaid", "Unpaid drafts get reminders after 1 and 3 days and are removed 30 days after their last change."],
  held: ["No cards held", "Drafts that paid by a card hold and haven't submitted yet show here."],
};

// "Step 4 of 9, Teach Ava"
export function stepWords(step) {
  const n = Number(step?.n);
  if (!Number.isInteger(n) || n < 1 || n > STEPS.length) return "";
  return `Step ${n} of ${STEPS.length}, ${STEPS[n - 1].label}`;
}

const shortDate = (iso, zone) => {
  const d = new Date(iso ?? "");
  return Number.isNaN(d.getTime()) ? "" : d.toLocaleDateString("en-US", { month: "short", day: "numeric", timeZone: zone });
};

// the Help chat on a draft, in words
export function chatChip(chat) {
  if (!chat) return null;
  if (chat.status === "waiting") {
    const m = Number(chat.waiting_minutes);
    return { tone: "danger", label: Number.isFinite(m) ? `Waiting for a person, ${m} min` : "Waiting for a person" };
  }
  if (chat.status === "team") return { tone: "info", label: chat.with ? `In chat with ${chat.with}` : "In chat with Zella Voice" };
  return { tone: "neutral", label: "In chat with the assistant" };
}

// the status chips of one draft (never a phone number: the server sends none)
export function draftChips(row, zone) {
  const chips = [];
  const hold = row?.hold;
  if (hold && ["held", "ending"].includes(hold.state)) {
    chips.push({ tone: "success", label: "Card held" });
    if (hold.deadline) chips.push({ tone: hold.state === "ending" ? "warning" : "neutral", label: `Hold ends ${shortDate(hold.deadline, zone)}` });
  } else if (hold?.state === "released") {
    chips.push({ tone: "neutral", label: "Hold released" });
  }
  if (row?.not_paid) chips.push({ tone: "neutral", label: "Not paid" });
  if (row?.reminder_sent_at) chips.push({ tone: "neutral", label: "Reminder sent" });
  const n = Number(row?.team_steps);
  if (n > 0) chips.push({ tone: "info", label: n === 1 ? "1 step by Zella Voice" : `${n} steps by Zella Voice` });
  return chips;
}

// the steps of a draft, as the business sees them, with their words
const TEACH_TITLE = Object.fromEntries([...TEACH, TOP_QUESTIONS].map((t) => [t.key, t.title]));
export const STEP_LABELS = Object.freeze({
  account: "Account",
  consent: "Your calls (Terms and consent)",
  business: "Business",
  "teach.top_questions": "Teach Ava: the top questions",
  voice: "Receptionist",
  plan: "Plan",
  review: "Review",
  payment: "Payment (card authorization)",
  "teach.services": `Setup, Teach Ava: ${TEACH_TITLE.services}`,
  "teach.hours": `Setup, Teach Ava: ${TEACH_TITLE.hours}`,
  "teach.service_area": `Setup, Teach Ava: ${TEACH_TITLE.service_area}`,
  "teach.questions": `Setup, Teach Ava: ${TEACH_TITLE.questions}`,
  "teach.emergencies": `Setup, Teach Ava: ${TEACH_TITLE.emergencies}`,
  "teach.transfers": `Setup, Teach Ava: ${TEACH_TITLE.transfers}`,
  "teach.never_say": `Setup, Teach Ava: ${TEACH_TITLE.never_say}`,
  id: "Setup: photo ID",
  phone: "Setup: phone",
  notifications: "Setup: notifications",
  test_call: "Setup: test call",
});
export const stepLabel = (key) => STEP_LABELS[key] ?? "A step";
// which of the team's edit forms a step opens (null: the business's only)
export function editKind(step) {
  if (!step || step.business_only) return null;
  if (step.key === "business" || step.key === "voice" || step.key === "plan" || step.key === "phone" || step.key === "notifications") return step.key;
  if (String(step.key).startsWith("teach.")) return "teach";
  return null;
}
export function stepState(step) {
  if (step?.by === "zella_voice") return { tone: "info", label: "Filled in by Zella Voice" };
  if (step?.by === "business") return { tone: "success", label: "Done by the business" };
  if (step?.key === "test_call") return { tone: "neutral", label: "Recommended" };
  return { tone: "neutral", label: "Not started" };
}

// removing a draft: the server's three reasons (D-348)
export const REMOVE_REASONS = Object.freeze([
  { code: "business_asked", words: "The business asked us to" },
  { code: "duplicate", words: "Duplicate of another signup" },
  { code: "spam", words: "Spam or not a real business" },
]);

// what happened, in words, for the activity log
const ACTION_WORDS = {
  "signup.start": "Started signing up",
  "signup.consent": "Agreed to Terms and consent",
  "signup.business": "Saved the business details",
  "signup.teach": "Saved Teach Ava",
  "signup.voice": "Saved the receptionist",
  "signup.plan": "Chose a plan",
  "signup.review": "Checked the review",
  "signup.phone_chosen": "Chose the phone setup",
  "signup.notifications_saved": "Saved the notifications",
  "signup.submitted": "Sent the signup for review",
  "signup.team_steps_confirmed": "Confirmed the steps Zella Voice filled in",
  "signup_draft.saved": "Filled in",
  "signup_draft.contact_revealed": "Showed the contact details",
  "signup_draft.finish_link": "Sent the finish link",
  "signup_draft.removed": "Removed the draft",
};
export function activityWords(entry) {
  const base = ACTION_WORDS[entry?.action] ?? (String(entry?.action ?? "").startsWith("signup.hold") ? "Card hold changed" : "Changed the signup");
  return entry?.action === "signup_draft.saved" && entry?.step ? `${base} ${stepLabel(entry.step)}` : base;
}
export const activityWhen = (entry, zone) => usTime(entry?.at, zone) ?? "";

// a team member's refusals in words; the business's own step rules keep their words
const REFUSAL = {
  NOT_ALLOWED: "Your role can't work on signup drafts. Ask a Zella Voice owner if you need it.",
  NOT_FOUND: "This draft is no longer a draft: it was sent for review, decided or removed. Reload the list.",
  CHANGED_BY_BUSINESS: "The business changed this signup since you opened it. Reload to see their changes, then try again. Nothing was saved.",
  CHANGED_BY_TEAM: "Someone on the team changed this signup since you opened it. Reload to see their changes, then try again. Nothing was saved.",
  BUSINESS_ONLY: "Only the business can do this step. Nothing was saved.",
  STEP_CLOSED: "This step is closed for this signup now (for example the plan after payment). Nothing was saved.",
  STEP_NOT_READY: "The business hasn't reached this step yet. Fill in the earlier steps first. Nothing was saved.",
  SENT_RECENTLY: "The finish link was sent in the last 10 minutes. Try again later.",
  NO_BUSINESS_YET: "The business hasn't entered its details yet, so there is nowhere to send the finish link. Fill in Business first.",
  DRAFT_PAID: "This draft was charged, so it can't be removed. Decline it from its review instead, so it is refunded.",
  REASON_REQUIRED: "Choose a reason from the list. Nothing was removed.",
  VERSION_REQUIRED: "Reload the draft, then try again. Nothing was saved.",
  RATE_LIMITED: "Too many changes in a short time. Wait a minute and try again.",
  SELF_SIGNUP_OFF: "Signups are switched off, so drafts can't change right now.",
  INVALID_INPUT: "That couldn't be read. Nothing was saved. Try again.",
};
export function draftRefusal(e) {
  const c = codeOf(e);
  if (REFUSAL[c]) return REFUSAL[c];
  if (errorCode(e)) return signupError(e);   // the business's own rules, in their words
  if (/could not find the function|PGRST202/i.test(String(e?.message ?? ""))) return "Signup drafts need the latest Zella Voice update.";
  return "That didn't work. Nothing was saved. Try again.";
}
export const changedElsewhere = (e) => ["CHANGED_BY_BUSINESS", "CHANGED_BY_TEAM"].includes(codeOf(e));

// the draft page's address (/signups/draft-<id>)
export const draftPath = (id) => `/signups/draft-${id}`;
