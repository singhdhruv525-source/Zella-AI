// A business's journey (six steps) and its one next step, for the Businesses preview and the business page
// (docs/superpowers/plans/2026-12-01-admin-businesses-desk.md, Task 2). Worked out only from the server's go live
// checks (goLiveRows in goLiveReadiness.js): a step the server sent no checks for is "unknown", never done, and the
// next step never says "every check is done" or "all set" while a step wasn't checked (UX-1, BIZ-5, NN-11). The bar's
// Next and the card always name the same step: both come from firstOpen. Pure: web/tests/businessJourney.test.mjs.
import { DETAIL_TABS } from "./tabs.js";
import { goLiveRows } from "./goLiveReadiness.js";

// each step and the go live check keys it is made of; a check the journey doesn't list (payment, or one the server
// adds later) belongs to the last step before going live. Live comes from the server's live flag.
export const JOURNEY = Object.freeze([
  { key: "business", label: "Business", checks: ["steps", "hours", "records", "capabilities"] },
  { key: "owner", label: "Owner", checks: ["owner", "identity"] },
  { key: "phone", label: "Phone number", checks: ["phone"] },
  { key: "receptionist", label: "AI receptionist", checks: ["voice", "receptionist", "transfer", "knowledge"] },
  { key: "test_call", label: "Test call", checks: ["automations", "test_call"] },
  { key: "live", label: "Live", checks: [] },
]);
const LAST = "test_call";
const stepOf = (key) => JOURNEY.find((s) => s.checks.includes(key))?.key ?? LAST;
// a check's place in the journey: its step, then its place in that step (checks outside the journey last)
const rank = (key) => {
  const i = JOURNEY.findIndex((s) => s.key === stepOf(key));
  const j = JOURNEY[i].checks.indexOf(key);
  return i * 100 + (j === -1 ? 99 : j);
};
const rowsOf = (rows) => (Array.isArray(rows) ? rows : []);
// the first check that isn't done, in the journey's order, or null
const firstOpen = (rows) => rowsOf(rows).filter((r) => !r.ok).sort((a, b) => rank(a.key) - rank(b.key))[0] ?? null;
const stepStates = (rows) => new Map(JOURNEY.filter((s) => s.key !== "live").map((s) => {
  const got = rowsOf(rows).filter((r) => stepOf(r.key) === s.key);
  return [s.key, !got.length ? "unknown" : got.every((r) => r.ok) ? "done" : "todo"];
}));

// rows: goLiveRows(...).rows or null; live: the server's live flag (false for a suspended or canceled business,
// checksOf). Each step: "done", "now" (the step of the next step's check), "todo", "unknown" or, for Live,
// "marked" (the server marks it live while checks are open or unseen).
export function journeyOf(rows, live) {
  const states = stepStates(rows);
  const open = firstOpen(rows);
  const anyUnknown = [...states.values()].includes("unknown");
  // the server marks a business live from its setup status alone: Live is done only once every check is done too,
  // otherwise "marked" (Marked live), so the bar never shows Live done ahead of open steps (design review, UX-1)
  states.set("live", live !== true ? "todo" : open || anyUnknown ? "marked" : "done");
  const nowKey = open ? stepOf(open.key) : !anyUnknown && live !== true ? "live" : null;
  return JOURNEY.map(({ key, label }) => ({ key, label, state: key === nowKey ? "now" : states.get(key) }));
}

// the business page tab that fixes each check; setup steps go back to the setup wizard
const FIX = {
  owner: "people", identity: "overview", phone: "phone", voice: "phone", test_call: "phone", receptionist: "receptionist",
  transfer: "receptionist", knowledge: "receptionist", automations: "automations", payment: "billing",
};
const SETUP = new Set(["steps", "hours", "records", "capabilities"]);
const tabLabel = (slug) => (DETAIL_TABS.find((t) => t.slug === slug)?.label ?? "Overview").replace(" & ", " and ");
const OPEN = { action: { open: true }, button: "Open full page" };

// The one next step, in the server's own words, and what fixes it: { title, note, action, button }.
// ctx: { state: "suspended" | "cancelled" | null, setupDone } from checksOf. A suspended or canceled business gets no
// fix: it says so and opens its page.
export function nextStepOf(rows, live, ctx = {}) {
  if (ctx.state === "cancelled") return { title: "Canceled", note: "This business has ended", ...OPEN };
  if (ctx.state === "suspended") return { title: "Suspended", note: "Reactivate it from Manage first", ...OPEN };
  if (!rowsOf(rows).length) return { title: "Not checked yet", note: "Checks aren't available for this business right now", ...OPEN };
  const first = firstOpen(rows);
  if (!first) {
    if ([...stepStates(rows).values()].includes("unknown")) return { title: "Some checks aren't shown", note: "Open the full page to see every check", ...OPEN };
    return live === true ? { title: "All set", note: "Answering calls", ...OPEN } : { title: "Ready to go live", note: "Every check is done", ...OPEN };
  }
  const note = first.detail || "Not yet";
  if (SETUP.has(first.key)) return { title: first.title, note, action: { setup: true }, button: ctx.setupDone ? "Edit setup" : "Continue setup" };
  const tab = FIX[first.key] ?? "overview";
  return { title: first.title, note, action: { tab }, button: `Open ${tabLabel(tab)}` };
}

const SETUP_DONE = ["testing", "ready", "active", "paused"];

// The go live rows, live flag and state from a business_detail answer, read the same way as the Overview's Go live
// readiness card (OverviewCards.jsx): a report this role may not see, or an older server's missing one, gives no rows.
// A suspended or canceled business is never live here (the server's live flag reads its setup status only).
export function checksOf(data) {
  const b = data?.business ?? {};
  const state = b.cancelled_at ? "cancelled" : b.suspended_at ? "suspended" : null;
  const ladder = data?.readiness?.available ? data.readiness.report : null;
  const list = data?.activation?.available && !data.activation.notAllowed ? data.activation.report : null;
  const g = goLiveRows(ladder, list);
  const marked = b.onboarding_status === "active" && !state;   // the server's own word: marked live
  const live = (g ? g.live : marked) && !state;
  return { rows: g ? g.rows : null, live, state, setupDone: SETUP_DONE.includes(b.onboarding_status), marked, cancelAt: !state && b.cancel_at ? b.cancel_at : null };
}

// One honest status for a business marked live (design review and screen 1 review, 1 Dec 2026): the coral Live only
// when every check is done and the AI receptionist answers. Open checks are counted ("Live, 2 checks open"); checks
// this role can't see are said as not shown, never as open (UX-1); a business marked live that the checks say isn't
// answering is "Marked live, not answering"; one set to cancel keeps its date and is never the coral Live. Not marked
// live: null (the page shows its stage). checks: checksOf(data); receptionist: the AI receptionist's status.
export function statusOf(checks, receptionist) {
  if (checks?.state === "cancelled") return { label: "Canceled", tone: "neutral" };
  if (checks?.state === "suspended") return { label: "Suspended", tone: "danger" };
  const rows = rowsOf(checks?.rows);
  let s;
  if (checks?.live === true) {
    const open = rows.filter((r) => !r.ok).length;
    if (!rows.length) s = { label: "Marked live, checks not shown", tone: "neutral" };
    else if (open) s = { label: `Live, ${open} ${open === 1 ? "check" : "checks"} open`, tone: "warning" };
    else if ([...stepStates(rows).values()].includes("unknown")) s = { label: "Live, some checks not shown", tone: "neutral" };
    else if (receptionist !== "active") s = { label: "Live, AI receptionist off", tone: "warning" };
    else s = { label: "Live", tone: "live" };
  } else if (checks?.marked) {
    s = rows.length ? { label: "Marked live, not answering", tone: "warning" } : { label: "Marked live, checks not shown", tone: "neutral" };
  } else return null;
  if (!checks.cancelAt) return s;
  const day = new Date(checks.cancelAt).toLocaleDateString("en-US", { month: "short", day: "numeric", timeZone: "UTC" });
  return { label: `${s.label}, cancels ${day}`, tone: "warning" };
}

// The Overview's compact Ready to go live list (owner-approved mock-up): the checks in the journey's order from the last
// done one before the first open check, at most max rows, so the open checks lead and one done one gives context. With
// nothing open, the first max checks. rows: checksOf(data).rows.
export function firstChecks(rows, max = 6) {
  const ordered = rowsOf(rows).map((r, i) => ({ r, i })).sort((a, b) => rank(a.r.key) - rank(b.r.key) || a.i - b.i).map((x) => x.r);
  const first = ordered.findIndex((r) => !r.ok);
  return ordered.slice(first === -1 ? 0 : Math.max(0, first - 1)).slice(0, max);
}
