// Signups under Businesses (D-348 layout; owner, 21 Dec 2026: "there be a new Signups option that should be part of
// Business; whoever tries to signup comes there, then it will automatically show in business list"; the mock-ups
// signups2-* approved the same day, web/src/dev/KitSignupsUnderBusiness.jsx). The words of the Signups list (one list
// of everyone who started, with status tabs) and of one signup, opened with the business page's header and tabs. The
// rules are the database's (sql/zella_signup_drafts.sql zella_admin_signups and _draft_get; the review's
// zella_admin_signup_get); these only say them in words. Pure: web/tests/signupsUnderBusiness.test.mjs.
import { usTime } from "../../signup/signupModel.js";
import { stepWords } from "./drafts.js";
import { codeOf, planWords } from "./signups.js";
import { RECEPTIONIST } from "../../receptionistName.js";

// the status tabs: the server's buckets (zella_signup_bucket), in the mock-up's order
export const STATUS_TABS = Object.freeze([
  { key: "progress", label: "In progress" },
  { key: "waiting", label: "Waiting for review" },
  { key: "changes", label: "Changes asked" },
  { key: "approved", label: "Approved" },
  { key: "declined", label: "Declined" },
  { key: "removed", label: "Removed" },
  { key: "all", label: "All" },
]);
// ?show= a tab; the old pages' addresses (?show=drafts, the queue's filters) still land on theirs
export function statusTabOf(show) {
  if (show === "drafts") return "progress";
  return STATUS_TABS.some((t) => t.key === show) ? show : "all";
}

const BUCKET = {
  progress: ["neutral", "In progress"], waiting: ["info", "Waiting for review"], changes: ["warning", "Changes asked"],
  approved: ["success", "Approved"], declined: ["danger", "Declined"], removed: ["neutral", "Removed"],
};
export const bucketBadge = (b) => { const [tone, label] = BUCKET[b] ?? ["neutral", "Unknown"]; return { tone, label }; };

const shortDate = (iso, zone) => {
  const d = new Date(iso ?? "");
  return Number.isNaN(d.getTime()) ? "" : d.toLocaleDateString("en-US", { month: "short", day: "numeric", timeZone: zone });
};
const longDate = (iso, zone) => {
  const d = new Date(iso ?? "");
  return Number.isNaN(d.getTime()) ? "" : d.toLocaleDateString("en-US", { year: "numeric", month: "short", day: "numeric", timeZone: zone });
};

const REMOVED = {
  inactive: "Removed after 30 days without a change",
  spam: "Removed: spam or not a real business",
  duplicate: "Removed: a duplicate of another signup",
  business_asked: "Removed: the business asked us to",
};

// where a signup is, in one line under its status
export function whereWords(row, zone) {
  const at = (iso) => usTime(iso, zone) ?? "";
  switch (row?.bucket) {
    case "progress": return stepWords(row.step) || "Started signing up";
    case "waiting": return row.submitted_at ? `Submitted ${at(row.submitted_at)}` : "Submitted";
    case "changes": return "Waiting for the business to make the changes";
    case "approved": {
      const when = row.decided_at ? ` ${at(row.decided_at)}` : "";
      return `Approved${when}${row.automatic ? " automatically" : row.decided_by_name ? ` by ${row.decided_by_name}` : ""}`;
    }
    case "declined": return `Declined${row.decided_at ? ` ${at(row.decided_at)}` : ""}${row.status === "refunded" ? ", refunded" : ""}`;
    case "removed": return REMOVED[row.removed_reason] ?? "Removed";
    default: return "";
  }
}

// the Card hold column (D-340): held with its end date, released, charged, not paid yet, or nothing
export function holdWords(row, zone) {
  const h = row?.hold;
  if (h?.state === "held" || h?.state === "ending") {
    return { tone: h.state === "ending" ? "warning" : "success", label: h.deadline ? `Held, ends ${shortDate(h.deadline, zone)}` : "Held" };
  }
  if (h?.state === "released") return { tone: "neutral", label: "Hold released" };
  if (h?.state === "captured") return { tone: "success", label: "Charged" };
  if (row?.not_paid) return { tone: "neutral", label: "Not paid yet" };
  return null;
}

// an approved signup's stage in All businesses (the server's stage: setting_up until it is live)
export function stageWords(stage) {
  if (stage === "live") return { tone: "success", label: "Live" };
  if (stage === "setting_up") return { tone: "warning", label: "Setting up" };
  return null;
}

const EMPTY = {
  progress: ["Nobody is signing up right now", "Every business that starts signing up shows here until it sends its signup for review."],
  waiting: ["Nothing waiting for review", "Signups sent for review show here first. The owners are alerted at once."],
  changes: ["No changes asked", "Signups you asked to change show here until the business sends them back."],
  approved: ["None approved yet", "Approved signups are businesses now. Open them from All businesses."],
  declined: ["None declined", "Declined signups show here with their reason."],
  removed: ["None removed", "Drafts removed by the team, or after 30 days without a change, show here."],
  all: ["No signups yet", "Every business that starts signing up shows here."],
};
export const listEmpty = (tab, searched) => (searched ? ["No matching signups", "Try a different name or email."] : EMPTY[tab] ?? EMPTY.all);

// ---------- one signup, with the business page's look ----------

export const SIGNUP_TABS = Object.freeze([
  { slug: "overview", label: "Overview" },
  { slug: "signup", label: "Signup" },
  { slug: "details", label: "Business details" },
  { slug: "ava", label: `${RECEPTIONIST} and Teach` },
  { slug: "phone", label: "Phone" },
  { slug: "billing", label: "Billing" },
  { slug: "activity", label: "Activity" },
  { slug: "chat", label: "Chat" },
]);
export const signupTabOf = (slug) => (SIGNUP_TABS.some((t) => t.slug === slug) ? slug : "overview");

// which of the signup's steps each tab shows (the Signup tab shows all of them, in the business's order)
const TAB_STEPS = {
  details: ["business", "plan"],
  ava: ["voice", "teach.top_questions", "teach.services", "teach.hours", "teach.service_area", "teach.questions", "teach.emergencies", "teach.transfers", "teach.never_say"],
  phone: ["phone", "notifications", "test_call", "id"],
  billing: ["review", "payment"],
};
export function stepsForTab(tab, steps) {
  const list = Array.isArray(steps) ? steps : [];
  if (tab === "signup") return list;
  const keys = TAB_STEPS[tab];
  if (!keys) return [];
  return keys.map((k) => list.find((s) => s.key === k)).filter(Boolean);
}

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
// /signups, /signups/<id>, /signups/<id>/<tab>
export function signupPath(id, tab = "overview") {
  if (!id) return "/signups";
  return tab && tab !== "overview" ? `/signups/${id}/${tab}` : `/signups/${id}`;
}
// the rejected Drafts design's address (/signups/draft-<id>) opens the signup's Signup tab
export function signupLegacyTarget(path) {
  const m = /^\/signups\/draft-([^/]+)\/?$/.exec(String(path ?? ""));
  return m && UUID.test(m[1]) ? `/signups/${m[1]}/signup` : null;
}

// the header (business/BusinessHeader.jsx's view): the status and the hold as badges, one line, and its facts. The
// server sends no phone number for a signup's list row or header; only the masked email.
export function signupHeader(row, zone) {
  const r = row ?? {};
  const badges = [bucketBadge(r.bucket)];
  const h = r.hold;
  if (h && ["held", "ending"].includes(h.state)) badges.push({ tone: h.state === "ending" ? "warning" : "success", label: h.deadline ? `Card held, ends ${shortDate(h.deadline, zone)}` : "Card held" });
  else if (h?.state === "released") badges.push({ tone: "neutral", label: "Hold released" });
  const plan = planWords(r.plan);
  const about = [r.industry, plan ? `${plan.split(", ")[0]} plan${plan.includes(", ") ? `, ${plan.split(", ")[1]}` : ""}` : ""].filter(Boolean).join(", ");
  const where = whereWords(r, zone);
  const line = [about, where].filter(Boolean).join(". ");
  const meta = [];
  if (r.email_masked) meta.push({ key: "email", icon: "mail", text: r.email_masked });
  if (r.started_at) meta.push({ key: "started", icon: "calendar_today", text: `Started ${longDate(r.started_at, zone)}` });
  return { name: r.business_name || "Not named yet", badges, line, meta, edit: null };
}

// a signup's status tab from its status, the same as the server's zella_signup_bucket (for a review read without the
// row's bucket, by an admin who may read reviews but not drafts)
const DRAFT_STATES = ["started", "consented", "business_saved", "teach_saved", "receptionist_saved", "plan_chosen", "reviewed", "held", "hold_released", "paid", "checklist_done"];
export function bucketOf(status) {
  if (DRAFT_STATES.includes(status)) return "progress";
  return { submitted: "waiting", changes_requested: "changes", approved: "approved", live: "approved", declined: "declined", refunded: "declined", abandoned: "removed" }[status] ?? "progress";
}

// what the business must still do itself before it can submit (from the signup's steps): the locked steps not done,
// the team's steps to check, then Submit
export function beforeSubmit(steps) {
  const list = Array.isArray(steps) ? steps : [];
  const todo = list.filter((s) => s.business_only && !s.done && !["account", "test_call"].includes(s.key)).map((s) => s.key);
  const marked = list.filter((s) => s.by === "zella_voice").length;
  const words = { consent: "Agree to Terms and consent", review: "Check the review", payment: "Authorize the card", id: "Upload their photo ID" };
  const items = todo.map((k) => words[k] ?? "Finish a step");
  if (marked) items.push(marked === 1 ? "Check the 1 step Zella Voice filled in" : `Check the ${marked} steps Zella Voice filled in`);
  items.push("Press Submit");
  return items;
}

// CodeAnt on PR 935 (5006111172): a Refresh that failed while the signup is already on screen. The page keeps the last
// answer, so it says so (with Try again) rather than let it look current. Nothing on screen yet: the page's own error
// view says it, so null here.
export function staleProblem({ draft, draftError, review, reviewError }) {
  const failed = (draft && draftError) || (review && reviewError);
  return failed ? "We couldn't refresh this signup. What you see may be out of date." : null;
}

// PR 935, thread 5006910420: one read of a signup's review (a Promise.allSettled result). A good read replaces it;
// NOT_FOUND means it was never sent for review (no review, no error); any other failure keeps the review already on
// screen, with the error, so its panels stay and staleProblem shows "Not up to date".
export function reviewAfterRead(prev, result) {
  if (result?.status === "fulfilled") return { review: result.value, error: null };
  if (codeOf(result?.reason) === "NOT_FOUND") return { review: null, error: null };
  return { review: prev ?? null, error: result?.reason ?? new Error("READ_FAILED") };
}

// PR 935, thread 5006758393: an answer is shown only for the tab, search and page it was asked for, so switching the
// tab or the page never shows the old rows under the new heading (the skeleton or the error shows instead).
export function answerFor(answer, { status, query, offset }) {
  const a = answer?.asked;
  return a && a.status === status && a.query === query && a.offset === offset ? answer : null;
}

// the "Showing x to y" range from the answer's own page, never from the page just asked for
export function pageRange(answer) {
  const n = answer?.rows?.length ?? 0;
  const start = answer?.asked?.offset ?? 0;
  return n ? { first: start + 1, last: start + n } : { first: 0, last: 0 };
}
