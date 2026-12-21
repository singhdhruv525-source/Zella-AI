// The admin Businesses list: filter choices, how each cell reads, and the fallback for an older server.
//
// The list comes from the businesses_list action (owner-provision-business/businesses.ts): the server searches,
// filters, sorts and pages, and its totals are exact. A server deployed before that action answers 400 "Unknown
// action"; then, and only then, the page falls back to dashboard_data (one unpaged list, filtered here, with no plans,
// problems or last calls). Any other error is shown as an error, never as a shorter list.
import { businessState, setupDone, formatDate, formatDateTime, stageLabel } from "./ownerFormat.js";
import { WIZARD_STEPS, resumeStep, savedResume } from "./wizardProgress.js";
import { humanize } from "./copy/labels.js";
import { formatInstant, viewerZone, zoneDay } from "./lib/time.js";
import { TIERS, tierLabel } from "./lib/tiers.js";

export const STAGE_OPTIONS = [
  ["draft", "Draft"],
  ["complete", "Setup complete"],
  ["live", "Live"],
  ["paused", "Paused"],
  ["failed", "Setup failed"],
  ["cancelling", "Canceling"],
  ["suspended", "Suspended"],
  ["cancelled", "Canceled"],
];
export const PLAN_OPTIONS = [...TIERS, ["none", "No plan"]];
export const SORT_OPTIONS = [["newest", "Newest first"], ["oldest", "Oldest first"], ["name", "Name, A to Z"], ["problems", "Most problems"]];
export const PAGE_SIZE = 25;
export const EMPTY_FILTERS = { industryId: "", stage: "", plan: "", problem: false, sort: "newest" };

// The older server's list can't filter by plan or problem or sort by problems, so those are dropped when it takes over.
export const legacyFilters = (f) => ({ ...f, plan: "", problem: false, sort: f.sort === "problems" ? "newest" : f.sort });
export const legacyIgnores = (f) => Boolean(f.plan || f.problem || f.sort === "problems");

export const hasFilters = (search, f) => Boolean(String(search ?? "").trim() || f.industryId || f.stage || f.plan || f.problem);

// What businesses_list is asked for.
export function listRequest(search, f, page) {
  const out = { q: String(search ?? "").trim().slice(0, 80), sort: f.sort || "newest", page, size: PAGE_SIZE };
  if (f.industryId) out.industryId = f.industryId;
  if (f.stage) out.stage = f.stage;
  if (f.plan) out.plan = f.plan;
  if (f.problem) out.problem = true;
  return out;
}

// A server without zella_admin_businesses_page (sql/zella_admin_businesses_page.sql not applied yet): PostgREST answers
// PGRST202. rpc() (admin/adminOps.jsx) rewords the message but keeps the code; a raw error keeps the message.
export const functionMissing = (error) => error?.code === "PGRST202" || /could not find the function/i.test(String(error?.message ?? ""));

// The old deployed function refuses an action it doesn't know with 400 {error: "Unknown action"} and no code.
export const isUnknownAction = (error) => error?.status === 400 && error?.message === "Unknown action";

// A businesses_list answer this page can read: anything else (an empty or odd answer) is an error, not "no businesses".
export function readList(data) {
  // industries is always sent (an empty list is a real answer); a missing one is unreadable, never "no industries".
  if (!data || !Array.isArray(data.rows) || typeof data.total !== "number" || !Array.isArray(data.industries)) {
    throw new Error("Businesses didn't load. Try again.");
  }
  return {
    mode: "server",
    rows: data.rows,
    total: data.total,
    page: Number(data.page) || 0,
    industries: data.industries,
    stats: data.stats && typeof data.stats === "object" ? data.stats : null,
    unavailable: Array.isArray(data.unavailable) ? data.unavailable : [],
  };
}

// The Industry filter's choices: every industry with businesses (canceled ones counted, the count the filter returns)
// and the chosen one always. The fallback reads (businesses_list, which sends the active industries and those in use, and
// the older dashboard_data) send no count, so an industry without one always stays.
export function filterIndustries(industries, chosen) {
  return (industries ?? []).filter((i) => i.id === chosen || !Number.isInteger(i.businesses) || i.businesses > 0);
}

// The fallback: dashboard_data's unpaged list, shaped like businesses_list rows and filtered, sorted and paged here.
// Plans, problems and last calls are unknown (undefined), so they read "Not available", never "none".
export function legacyList(data, search, f, page) {
  // as with readList, a missing industry list is unreadable, never "no industries"
  if (!data || !Array.isArray(data.businesses) || !Array.isArray(data.industries)) throw new Error("Businesses didn't load. Try again.");
  const industries = data.industries;
  const nameOf = new Map(industries.map((i) => [i.id, i.name]));
  const all = data.businesses.map((b) => {
    const state = businessState(b);
    const invite = (b.invitations ?? []).find((i) => i.status !== "revoked");
    const sub = b.subscriptions?.[0];
    return {
      ...b,
      industry_name: nameOf.get(b.industry_id) ?? (b.industry_name && b.industry_name !== "Unassigned" ? b.industry_name : null),
      stage: state.key, cancelling: Boolean(state.cancelling), setupDone: setupDone(b.onboarding_status),
      owner: invite ? { name: invite.owner_name ?? null, email: invite.email ?? null, status: invite.status,
        expired: invite.status === "expired" || (["sent", "pending"].includes(invite.status) && Boolean(invite.expires_at) && Date.parse(invite.expires_at) < Date.now()) } : null,
      subscription: sub ? { status: sub.status } : null,
      plan: undefined, problems: undefined, lastCallAt: undefined,
    };
  });
  const q = String(search ?? "").trim().toLowerCase();
  const matching = all.filter((b) => {
    if (f.industryId && b.industry_id !== f.industryId) return false;
    if (f.stage === "cancelling" ? !b.cancelling : f.stage && b.stage !== f.stage) return false;
    if (!q) return true;
    return [b.name, b.phone, b.industry_name, b.owner?.name, b.owner?.email].some((v) => String(v ?? "").toLowerCase().includes(q));
  });
  const sorters = {
    oldest: (a, b) => String(a.created_at ?? "").localeCompare(String(b.created_at ?? "")),
    name: (a, b) => String(a.name ?? "").localeCompare(String(b.name ?? ""), undefined, { sensitivity: "base" }),
  };
  const sorted = [...matching].sort(sorters[f.sort] ?? ((a, b) => String(b.created_at ?? "").localeCompare(String(a.created_at ?? ""))));
  const last = Math.max(0, Math.ceil(sorted.length / PAGE_SIZE) - 1);
  const at = Math.min(page, last);
  return {
    mode: "legacy",
    rows: sorted.slice(at * PAGE_SIZE, at * PAGE_SIZE + PAGE_SIZE),
    total: sorted.length,
    page: at,
    industries,
    stats: data.stats && typeof data.stats === "object" ? data.stats : null,
    unavailable: ["plans", "problems", "lastCalls"],
  };
}


// "Pro, v2" or "No plan". undefined means the plan couldn't be looked up.
export function planLabel(plan) {
  if (plan === undefined) return "Not available";
  if (!plan) return "No plan";
  const tier = tierLabel(plan.tier) || humanize(plan.tier);
  return plan.version ? `${tier}, v${plan.version}` : tier;
}

export function subscriptionLabel(subscription) {
  if (subscription === undefined) return "Subscription: Not available";
  if (!subscription?.status) return "No subscription";
  return `Subscription: ${humanize(subscription.status)}`;
}

// "Plans and subscriptions show as Not available." for the sources the server couldn't read.
const SOURCE_NAMES = [["plans", "plans"], ["subscriptions", "subscriptions"], ["problems", "problems"], ["lastCalls", "last calls"]];
export function unavailableNote(missing) {
  const names = SOURCE_NAMES.filter(([key]) => missing.has(key)).map(([, name]) => name);
  if (!names.length) return "";
  const list = names.length === 1 ? names[0] : `${names.slice(0, -1).join(", ")} and ${names[names.length - 1]}`;
  return `${list[0].toUpperCase()}${list.slice(1)} show as Not available. Refresh to try again.`;
}

export function lastCallLabel(at) {
  if (at === undefined) return "Not available";
  if (!at) return "No calls yet";
  return formatRelative(at);
}

// "Just now", "5 minutes ago", "3 hours ago", "Yesterday", "10 days ago", then the date. Never "5 d ago".
export function formatRelative(value, now = Date.now()) {
  const t = new Date(value).getTime();
  if (!Number.isFinite(t)) return "Not available";
  const minutes = Math.floor(Math.max(0, now - t) / 60000);
  if (minutes < 1) return "Just now";
  if (minutes < 60) return minutes === 1 ? "1 minute ago" : `${minutes} minutes ago`;
  const hours = Math.floor(minutes / 60);
  if (hours < 24) return hours === 1 ? "1 hour ago" : `${hours} hours ago`;
  const days = Math.floor(hours / 24);
  if (days === 1) return "Yesterday";
  if (days < 30) return `${days} days ago`;
  return formatDate(value);
}

// "Nov 16" this year, "Nov 16, 2025" before it.
export function shortDate(value, now = new Date()) {
  if (!value) return "";
  const d = new Date(value);
  if (Number.isNaN(d.getTime())) return "";
  const zone = viewerZone();   // the platform admin: the person's own zone (AA23)
  return formatInstant(d, zone, { style: zoneDay(d, zone).slice(0, 4) === zoneDay(now, zone).slice(0, 4) ? "monthDay" : "date" });
}

// A page's rows with each draft's answer from zella_admin_setup_resume (answers: an array of { id, ... }).
export function withResume(rows, answers) {
  const byId = new Map((Array.isArray(answers) ? answers : []).map((a) => [a.id, a]));
  return rows.map((r) => (byId.has(r.id) ? { ...r, resume: byId.get(r.id) } : r));
}

// Rows of a page with the drafts asked for (ids) marked "loading" or "failed" while their resume read runs or after it
// failed; a row that already has an answer keeps it.
export function markResume(rows, ids, state) {
  const asked = new Set(ids);
  return rows.map((r) => (asked.has(r.id) && (r.resume === undefined || typeof r.resume === "string") ? { ...r, resume: state } : r));
}

// A draft's next step in words, the same on the Setups page and the Overview: from zella_admin_setup_resume through
// savedResume (owner decision 4 Dec 2026), the step the wizard opens. resume: the answer; "loading" while it runs;
// "failed" when it couldn't be read (said, never guessed, UX-1); null when it wasn't asked (the status ladder's guess).
export function nextStepNote(status, resume = null) {
  const words = (t) => String(t ?? "").replace(/ & /g, " and ");
  if (resume === "loading") return "Next step: checking…";
  if (resume === "failed") return "Next step not available. Open setup to see it.";
  const next = resume && typeof resume === "object"
    ? WIZARD_STEPS.find((s) => s.key === savedResume(WIZARD_STEPS, { status: resume.status ?? status, savedSteps: resume.savedSteps,
        savedFrom: resume.savedFrom, pending: resume.liveSyncPending, planSaved: resume.planSaved }))
    : resumeStep(status);
  return `Next: ${words(next?.label)}`;
}

// The Stage cell: a one word badge, with what comes next on a quiet line below ("Draft", "Next: Hours and services").
// resume: as nextStepNote takes it.
export function stageCell(b, resume = null) {
  const state = businessState(b);
  if (state.key === "cancelled" || state.key === "suspended") return { label: state.label, tone: state.tone, note: "" };
  const draft = state.key === "draft";
  // an approved self signup is being set up by Zella Voice, not a draft waiting for the team (D-348); a cancel already
  // set still says when (CodeAnt on PR 935, 5006253054)
  if (draft && b.cameFrom === "self_signup") return { label: "Setting up", tone: "warning", note: state.cancelling ? `Cancels ${formatDate(b.cancel_at)}` : "" };
  const label = draft ? "Draft" : stageLabel(b.onboarding_status);
  const tone = draft ? "warning" : state.tone;
  if (state.cancelling) return { label, tone: "warning", note: `Cancels ${formatDate(b.cancel_at)}` };
  return { label, tone, note: draft ? nextStepNote(b.onboarding_status, resume) : "" };
}

// The Plan cell: "Pro, v2" with the billing interval, or a neutral "No plan" badge. The subscription badge shows only
// when there is one.
export function planCell(plan, subscription) {
  const sub = subscription?.status ? humanize(subscription.status) : null;
  if (plan === undefined) return { label: null, note: "", sub };
  if (!plan) return { label: "No plan", none: true, note: "", sub };
  const interval = { month: "Monthly", monthly: "Monthly", year: "Yearly", yearly: "Yearly", annual: "Yearly" }[plan.billing_interval] ?? "";
  return { label: planLabel(plan), note: interval, sub };
}

// The line under the plan: its billing interval and the subscription's state, in words ("Monthly, Active"), or "".
export function planDetail(cell) {
  return [cell?.note, cell?.sub].filter(Boolean).join(", ");
}

export const lastCallTitle = (at) => (at ? formatDateTime(at) : undefined);

// Problems: a count with the first one's title. null or undefined means they couldn't be looked up.
export function problemSummary(problems) {
  if (!problems) return { label: "Not available", tone: "neutral", detail: "", count: null };
  if (!problems.count) return { label: "No problems", tone: "success", detail: "", count: 0 };
  const urgent = problems.items?.some((p) => p.severity === "urgent");
  return {
    label: problems.count === 1 ? "1 open" : `${problems.count} open`,
    tone: urgent ? "danger" : "warning",
    detail: problems.items?.[0]?.title ?? "",
    count: problems.count,
  };
}

// The owner cell: one clear line when nobody has been invited, never "Not invited" over "None".
export function ownerCell(owner) {
  if (!owner) return { title: "No owner invited yet", sub: "", status: null };
  const status = owner.expired && owner.status !== "expired" ? "expired" : owner.status;
  return { title: owner.name || owner.email || "Owner", sub: owner.name ? owner.email ?? "" : "", status };
}

// The row's actions. "View" is the main one for any business that finished setup; "Continue setup" is the main one
// for a draft. Setup buttons need businesses.manage (the server checks again); a canceled business has none.
export function rowActions(row, canManage) {
  const finished = row.setupDone ?? setupDone(row.onboarding_status);
  // a suspended business's setup can't be finished (the server refuses it), so it offers no Continue setup
  const blocked = row.stage === "cancelled" || (row.stage === "suspended" && !finished);
  const setup = canManage && !blocked ? (finished ? "Edit setup" : "Continue setup") : null;
  return { main: setup && !finished ? "setup" : "view", setup };
}

const countOk = (v) => typeof v === "number" && Number.isFinite(v) && v >= 0;
const n = (v) => v.toLocaleString("en-US");

// The Businesses page's summary line from real counts: "16 businesses, 12 live." A count that wasn't read is left out
// (never shown as 0); with no total there is no sentence.
export function listSummary(stats) {
  if (!countOk(stats?.totalBusinesses)) return "";
  const total = `${n(stats.totalBusinesses)} ${stats.totalBusinesses === 1 ? "business" : "businesses"}`;
  return countOk(stats.live) ? `${total}, ${n(stats.live)} live.` : `${total}.`;
}

// The page's own Needs you chips: what waits for a person here, each with the filter that shows it (null: no filter
// exists for it, so the chip only says the count). A count of 0 or one that wasn't read shows no chip.
export function pageNeeds(stats) {
  const rows = [
    { kind: "problems", label: "With a problem", count: stats?.withProblems, filter: { problem: true, sort: "problems" } },
    { kind: "drafts", label: "Drafts to finish", count: stats?.drafts, filter: { stage: "draft" } },
    { kind: "invitations", label: "Owner invitations waiting", count: stats?.pendingInvitations, filter: null },
  ];
  return rows.filter((r) => countOk(r.count) && r.count > 0);
}

// Each chip's state for the page: pressed when its filter is on (undefined for a chip with no filter), and what
// pressing it sets next: the filter, or clearing it when it is already on.
export function pageNeedsChips(rows, filters) {
  return rows.map((r) => {
    if (!r.filter) return { ...r, pressed: undefined, next: null };
    const on = r.kind === "problems" ? Boolean(filters?.problem) : filters?.stage === r.filter.stage;
    return { ...r, pressed: on, next: on ? (r.kind === "problems" ? { problem: false } : { stage: "" }) : r.filter };
  });
}

// What Needs you says when one of its counts wasn't read (an older server, or problems unavailable): never that
// nothing is waiting (UX-1). null when all three counts are there.
export function pageNeedsStatus(stats) {
  const all = ["withProblems", "drafts", "pendingInvitations"].every((k) => countOk(stats?.[k]));
  return all ? null : "Some counts aren't available right now.";
}

// The desk's stage chips (owner decision 1 Dec 2026, "Desk with preview"): each with its count from the list's stats
// and the filter it sets. A count that wasn't read is null (shown as no number, never 0).
export function stageChips(stats) {
  const c = (k) => (countOk(stats?.[k]) ? stats[k] : null);
  return [
    { key: "all", label: "All", count: c("totalBusinesses"), filter: { stage: "", problem: false } },
    { key: "draft", label: "Setting up", count: c("drafts"), filter: { stage: "draft", problem: false } },
    { key: "complete", label: "Ready to go live", count: c("complete"), filter: { stage: "complete", problem: false } },
    { key: "live", label: "Live", count: c("live"), filter: { stage: "live", problem: false } },
    { key: "need", label: "Need you", count: c("withProblems"), filter: { stage: "", problem: true } },
  ];
}

// Which stage chip is on for these filters; null when another stage is chosen in More filters (suspended and so on).
export function chosenStage(f) {
  if (f?.problem) return f.stage ? null : "need";
  if (!f?.stage) return "all";
  return ["draft", "complete", "live"].includes(f.stage) ? f.stage : null;
}

// The desk's note when a stage chip's count wasn't read (an older server): each chip then shows no number, and this
// says why (UX-1). null when every chip has its count.
export function stageChipsNote(stats) {
  return stageChips(stats).every((c) => c.count !== null) ? null : "Some counts aren't available right now.";
}

// A draft's resume answer from a read of a list of drafts (read: { key, byId, failed } for the ids it asked, as
// "id,id"): "loading" until the read for this list answers; "failed" when it failed or answered without this draft.
export function resumeFor(read, idsKey, id) {
  if (!read || read.key !== idsKey) return "loading";
  return read.byId?.[id] ?? "failed";
}

// Where a business came from (D-348, sql/zella_admin_businesses_signups.sql): its own signup, approved, or created by
// the Zella Voice team. null when the server doesn't say (an older list): the column is then left out.
export function cameFromWords(b) {
  if (b?.cameFrom === "self_signup") return "Self signup";
  if (b?.cameFrom === "team") return "Created by Zella Voice";
  return null;
}
