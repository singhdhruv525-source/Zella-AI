// A business's journey (six steps) and its one next step, for the Businesses preview and the business page
// (docs/superpowers/plans/2026-12-01-admin-businesses-desk.md, Task 2). Worked out only from the server's go live
// checks (goLiveRows in goLiveReadiness.js): a step the server sent no checks for is "unknown", never done (UX-1,
// BIZ-5). Pure: web/tests/businessJourney.test.mjs.
import { DETAIL_TABS } from "./tabs.js";
import { goLiveRows } from "./goLiveReadiness.js";

// each step and the go live check keys it is made of (live comes from the server's live flag)
export const JOURNEY = Object.freeze([
  { key: "business", label: "Business", checks: ["steps", "hours", "records", "capabilities"] },
  { key: "owner", label: "Owner", checks: ["owner", "identity"] },
  { key: "phone", label: "Phone number", checks: ["phone"] },
  { key: "receptionist", label: "AI receptionist", checks: ["voice", "receptionist", "transfer", "knowledge"] },
  { key: "test_call", label: "Test call", checks: ["automations", "test_call"] },
  { key: "live", label: "Live", checks: [] },
]);

// rows: goLiveRows(...).rows or null; live: the server's live flag.
// Each step: "done", "now" (the first one not done, when nothing before it is unknown), "todo" or "unknown".
export function journeyOf(rows, live) {
  const byKey = new Map((Array.isArray(rows) ? rows : []).map((r) => [r.key, r]));
  let blocked = false;   // an earlier step is now or unknown: later steps that aren't done are "todo"
  return JOURNEY.map(({ key, label, checks }) => {
    let state;
    if (key === "live") state = live === true ? "done" : "todo";
    else {
      const got = checks.map((k) => byKey.get(k)).filter(Boolean);
      state = !got.length ? "unknown" : got.every((r) => r.ok) ? "done" : "todo";
    }
    if (state === "unknown") blocked = true;
    else if (state === "todo" && !blocked) { state = "now"; blocked = true; }
    return { key, label, state };
  });
}

// the business page tab that fixes each check; setup steps go back to the setup wizard
const FIX = {
  owner: "people", identity: "overview", phone: "phone", voice: "phone", test_call: "phone", receptionist: "receptionist",
  transfer: "receptionist", knowledge: "receptionist", automations: "automations", payment: "billing",
};
const SETUP = new Set(["steps", "hours", "records", "capabilities"]);
const tabLabel = (slug) => DETAIL_TABS.find((t) => t.slug === slug)?.label ?? "Overview";
const OPEN = { action: { open: true }, button: "Open full page" };

// The one next step: the first check that isn't done (in the journey's order), in the server's own words, and
// what fixes it. { title, note, action: { tab } | { setup: true } | { open: true }, button }
export function nextStepOf(rows, live) {
  if (!Array.isArray(rows) || !rows.length) return { title: "Not checked yet", note: "The server didn't send this business's checks", ...OPEN };
  // in the journey's order (the bar and this card always agree), then any check outside the journey
  const order = JOURNEY.flatMap((step) => step.checks);
  const rank = (r) => { const i = order.indexOf(r.key); return i === -1 ? order.length : i; };
  const first = rows.filter((r) => !r.ok).sort((a, b) => rank(a) - rank(b))[0];
  if (!first) return live === true ? { title: "All set", note: "Answering calls", ...OPEN } : { title: "Ready to go live", note: "Every check is done", ...OPEN };
  const note = first.detail || "Not yet";
  if (SETUP.has(first.key)) return { title: first.title, note, action: { setup: true }, button: "Continue setup" };
  const tab = FIX[first.key] ?? "overview";
  return { title: first.title, note, action: { tab }, button: `Open ${tabLabel(tab)}` };
}

// The go live rows and live flag from a business_detail answer, read the same way as the Overview's Go live readiness
// card (OverviewCards.jsx): a report this role may not see, or an older server's missing one, gives no rows. Live then
// comes from the business's own status, never guessed.
export function checksOf(data) {
  const ladder = data?.readiness?.available ? data.readiness.report : null;
  const list = data?.activation?.available && !data.activation.notAllowed ? data.activation.report : null;
  const g = goLiveRows(ladder, list);
  if (!g) return { rows: null, live: data?.business?.onboarding_status === "active" };
  return { rows: g.rows, live: g.live };
}
