// A business's journey (six steps) and its one next step, for the Businesses preview and the business page
// (docs/superpowers/plans/2026-12-01-admin-businesses-desk.md, Task 2). Worked out only from the server's go live
// checks (goLiveRows in goLiveReadiness.js): a step the server sent no checks for is "unknown", never done, and the
// next step never says "every check is done" or "all set" while a step wasn't checked (UX-1, BIZ-5, NN-11). The bar's
// Next and the card always name the same step: both come from firstOpen. Pure: web/tests/businessJourney.test.mjs.
import { goLiveRows } from "./goLiveReadiness.js";
import { viewerZone } from "../lib/time.js";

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
const stepStates = (rows) => new Map(JOURNEY.filter((s) => s.key !== "live").map((s) => {
  const got = rowsOf(rows).filter((r) => stepOf(r.key) === s.key);
  return [s.key, !got.length ? "unknown" : got.every((r) => r.ok) ? "done" : "todo"];
}));


const SETUP_DONE = ["testing", "ready", "active", "paused"];

// The go live rows, live flag and state from a business_detail answer, read the same way as the Overview's Go live
// readiness card (OverviewCards.jsx): a report this role may not see, or an older server's missing one, gives no rows.
// A suspended or canceled business is never live here (the server's live flag reads its setup status only).
export function checksOf(data) {
  const b = data?.business ?? {};
  const state = b.cancelled_at ? "cancelled" : b.suspended_at ? "suspended" : null;
  const ladder = data?.readiness?.available ? data.readiness.report : null;
  const list = data?.activation?.available && !data.activation.notAllowed ? data.activation.report : null;
  // an activation read that failed (not withheld): the checklist is unknown, never a partial list "not shown to you"
  // a readiness read that failed too: the activation list alone isn't the whole either
  const failed = (Boolean(data?.activation) && data.activation.available === false && data.activation.notAllowed !== true)
    || (Boolean(data?.readiness) && data.readiness.available === false);
  const g = goLiveRows(ladder, list);
  const marked = b.onboarding_status === "active" && !state;   // the server's own word: marked live
  const live = (g ? g.live : marked) && !state;
  // without businesses.manage (or from an older server) only the ladder's checks come back: those rows are partial,
  // never the full checklist (CodeAnt on #804, UX-1)
  return { rows: g && !failed ? g.rows : null, partial: Boolean(g) && !list && !failed, live, state, setupDone: SETUP_DONE.includes(b.onboarding_status), marked, cancelAt: !state && b.cancel_at ? b.cancel_at : null };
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
    // partial (no businesses.manage): only the checks shown are counted, never said as the whole (CodeAnt on #804)
    else if (open && checks.partial) s = { label: `Live, ${open} of the checks shown open`, tone: "warning" };
    else if (open) s = { label: `Live, ${open} ${open === 1 ? "check" : "checks"} open`, tone: "warning" };
    else if ([...stepStates(rows).values()].includes("unknown")) s = { label: "Live, some checks not shown", tone: "neutral" };
    else if (receptionist !== "active") s = { label: "Live, AI receptionist off", tone: "warning" };
    else s = { label: "Live", tone: "live" };
  } else if (checks?.marked) {
    s = rows.length ? { label: "Marked live, not answering", tone: "warning" } : { label: "Marked live, checks not shown", tone: "neutral" };
  } else return null;
  if (!checks.cancelAt) return s;
  // in the viewer's own day, as the page's banner says it (formatDate), never UTC's
  const day = new Date(checks.cancelAt).toLocaleDateString("en-US", { month: "short", day: "numeric", timeZone: viewerZone() });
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
