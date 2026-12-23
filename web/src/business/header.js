// The header card of one business's page in the kit's User Profile layout (owner-approved mock-up
// web/src/dev/KitBusinessProfile.jsx): its badges, one line about it, a row of facts and the Edit setup button, and
// the row of section tabs under it. Worked out only from business_detail, with the same honest status as the
// Businesses list and preview (journey.js checksOf and statusOf). Pure: web/tests/businessPageKit.test.mjs.
import { checksOf, statusOf } from "./journey.js";
import { groupedTabs } from "./sections.js";
import { tabName } from "../ui/topTabsLogic.js";
import { formatDate, setupDone as isSetupDone } from "../ownerFormat.js";
import { formatCount, formatPhone, formatTimeZone } from "../lib/format.js";
import { countWords } from "./sectionKit.js";

// StatusBadge tones; statusOf's coral "live" is the badge's success
const TONE = { live: "success", success: "success", warning: "warning", danger: "danger", neutral: "neutral", info: "info" };
const cancels = (at) => ({ tone: "warning", label: `Cancels ${formatDate(at)}` });

// can: { canManage, canLifecycle }. Returns { phase, badges, line, meta, edit }.
//   phase "cancelled" | "suspended" | "live" (marked live: onboarding active) | "setup"; the Overview's layout follows it
//   edit null when hidden (canceled, or without businesses.manage); primary only while setting up (UX-7)
export function headerView(data, can = {}) {
  const b = data?.business ?? {};
  const checks = checksOf(data);
  const receptionist = data?.receptionist?.status;
  const cancelled = Boolean(b.cancelled_at), suspended = Boolean(b.suspended_at);
  const live = b.onboarding_status === "active" && !cancelled && !suspended;
  const phase = cancelled ? "cancelled" : suspended ? "suspended" : live ? "live" : "setup";
  const setupDone = isSetupDone(b.onboarding_status);

  let badges;
  if (phase === "cancelled") badges = [{ tone: "neutral", label: "Canceled" }];
  else if (phase === "suspended") badges = [{ tone: "danger", label: "Suspended" }, ...(b.cancel_at ? [cancels(b.cancel_at)] : [])];
  else if (phase === "live") {
    // statusOf already says the open checks, an AI receptionist that is off and a cancellation date
    const s = statusOf(checks, receptionist) ?? { label: "Live", tone: "neutral" };
    badges = [{ tone: TONE[s.tone] ?? "neutral", label: s.label }];
  } else {
    const rows = Array.isArray(checks.rows) ? checks.rows : [];
    const open = rows.filter((r) => !r.ok).length;
    // paused: setup finished, the business is held, not being set up (CodeAnt on #804)
    // failed: setup stopped with an error, said as such (the Businesses list's Failed stage)
    badges = [b.onboarding_status === "paused" ? { tone: "warning", label: "Paused" }
      : b.onboarding_status === "failed" ? { tone: "danger", label: "Setup failed" } : { tone: "warning", label: "Setting up" },
      // partial (no businesses.manage): only some checks came back, so they are said as shown, never as the whole
      !rows.length ? { tone: "neutral", label: "Checks not shown" }
        : checks.partial ? { tone: "neutral", label: `${open} of the ${rows.length} ${rows.length === 1 ? "check" : "checks"} shown open` }
        : { tone: "neutral", label: `${open} of ${rows.length} ${rows.length === 1 ? "check" : "checks"} open` },
      ...(b.cancel_at ? [cancels(b.cancel_at)] : [])];
  }

  const ai = receptionist === "active" ? "on" : receptionist === "missing" ? "not set up" : typeof receptionist === "string" ? "off" : "not known";
  const line = [data?.industryName, `workspace ${cancelled ? "canceled" : suspended ? "suspended" : b.is_active ? "active" : "inactive"}`, `AI receptionist ${ai}`].filter(Boolean).join(", ");

  // the business's own Zella Voice number (never a caller's), where it is, its time zone and when it was added. There is
  // no go live date in business_detail, so a live business says Added too, never a guessed "Live since".
  // numbers come newest first and include paused ones: an active number first, else the newest with its status
  // only the business's own numbers (no location, or the Main one): another location's is never shown as the business's
  const rows = data?.numbers?.available && Array.isArray(data.numbers.rows) ? data.numbers.rows.filter((n) => n?.e164 && n.main !== false) : [];
  const shown = rows.find((n) => n.status === "active") ?? rows[0] ?? null;
  const number = shown ? formatPhone(shown.e164) + (shown.status === "active" ? "" : `, ${String(shown.status ?? "status not known").replace(/_/g, " ")}`) : null;
  const place = [b.city, b.country].filter(Boolean).join(", ");
  const meta = [
    number && { key: "phone", icon: "call", text: number },
    place && { key: "place", icon: "location_on", text: place },
    b.timezone && { key: "zone", icon: "schedule", text: formatTimeZone(b.timezone) },
    b.created_at && { key: "date", icon: "calendar_today", text: `Added ${formatDate(b.created_at)}` },
  ].filter(Boolean);

  // BIZ-06: setup can't be finished while suspended (the server refuses too)
  const off = suspended && !setupDone;
  const edit = cancelled || !can.canManage ? null : {
    label: setupDone ? "Edit setup" : "Continue setup",
    primary: phase === "setup" && b.onboarding_status !== "paused",
    disabled: off,
    title: off ? "Reactivate the business before finishing setup" : undefined,
  };
  return { phase, badges, line, meta, edit };
}

// The section tabs as one row, in the sections' order (sections.js groupedTabs, without the group names). hints:
// { [slug]: words } from sectionHints, railHint and billingHint; tones: { [slug]: "quiet" | "danger" } for the hints
// that have one. A hint is said in the tab's accessible name ("People, No owner") and shown as a dot. counts:
// { [slug]: number } from sectionKit.js tabCounts (only what business_detail sent); a count shows as the tab's count
// badge and is said in its name ("Calls, 128 in all"). A tab without one has no count key at all.
// divider: true on the first tab of each group after the first (a thin line between the groups, as the owner-approved
// mock-up of 20 Dec 2026); the group names themselves are not shown.
export function tabRow(tabs, hints = {}, tones = {}, counts = {}) {
  return groupedTabs(tabs).flatMap((g, gi) => g.tabs.map((t, ti) => ({ t, divider: gi > 0 && ti === 0 }))).map(({ t, divider }) => {
    const hint = hints[t.slug] || undefined;
    const tone = tones[t.slug];
    const n = counts?.[t.slug];
    const has = typeof n === "number" && Number.isFinite(n);
    const said = [has ? countWords(t.slug, n) : "", hint].filter(Boolean).join(", ");
    const row = { slug: t.slug, label: t.label, hint, name: tabName(t.label, said || undefined), dot: hint ? (tone === "quiet" || tone === "danger" ? tone : "warning") : null };
    const out = has ? { ...row, count: formatCount(n) } : row;
    return divider ? { ...out, divider: true } : out;
  });
}
