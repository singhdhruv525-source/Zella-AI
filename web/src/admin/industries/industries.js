// The Industries pages' rules, UI Kit build of the owner approved mock-up of 20 Dec 2026 (/dev/mockups/industries-v2 and
// its pages; owner's answers: cards then the industry's page; a Zella Voice owner changes launch status with a reason;
// safety lines shown to every admin, edited by an owner with a reason and, for a regulated industry, a legal review tick;
// changes stay direct after saying how many businesses they reach). Pure: tested in web/tests/industriesKit.test.mjs.
// Every status and count comes from the server's answer (industries_list); a missing one is said, never guessed (UX-1).

import { dashboardOf } from "../../navigation/dashboards.js";

export const BOOKING_WORDS = {
  staff_appointment: "Appointments with a team member", class: "Classes", table: "Table reservations", stay: "Stays",
  consultation: "Consultations", viewing: "Viewings", field_job: "Jobs at the customer's place", none: "No bookings (orders only)",
  general: "General appointments",
};

export const FILTERS = [["all", "All"], ["launched", "Launched"], ["pilot", "Pilot"], ["not_launched", "Not launched"], ["regulated", "Regulated"], ["inactive", "Not offered"]];

const matches = (i, f) => f === "all" || (f === "regulated" ? i.regulated === true : f === "inactive" ? i.is_active === false : i.launchState === f);

export function filterIndustries(list, filter, query) {
  const q = String(query ?? "").trim().toLowerCase();
  return (Array.isArray(list) ? list : []).filter((i) => matches(i, filter)).filter((i) => !q || String(i.name).toLowerCase().includes(q));
}

export function filterCounts(list) {
  return Object.fromEntries(FILTERS.map(([k]) => [k, filterIndustries(list, k, "").length]));
}

const LAUNCH = { launched: ["success", "Launched"], pilot: ["info", "Pilot"], not_launched: ["neutral", "Not launched"] };
export function launchWords(state) {
  const [tone, word] = LAUNCH[state] ?? ["neutral", "Launch status not known"];
  return { tone, word };
}
// the card's first badge: an industry no longer offered says so before its launch status
export const statusWords = (i) => (i?.is_active === false ? { tone: "warning", word: "Not offered" } : launchWords(i?.launchState));

// ---------- addresses: /industries, /industries/<slug>, /industries/<slug>/<tab> ----------
export const INDUSTRY_TABS = [["overview", "Overview"], ["crm", "CRM"], ["words", "Words"], ["ai", "AI receptionist"], ["modules", "Modules"],
  ["records", "Records"], ["automations", "Automations"], ["look", "Look"], ["activity", "Activity"]];
const TAB_KEYS = new Set(INDUSTRY_TABS.map(([k]) => k));
export function industryPath(slug, tab = "overview") {
  if (!slug) return "/industries";
  return tab && tab !== "overview" && TAB_KEYS.has(tab) ? `/industries/${slug}/${tab}` : `/industries/${slug}`;
}
export function readIndustryRoute(slug, tab) {
  return { slug: slug || null, tab: TAB_KEYS.has(tab) ? tab : "overview" };
}

// ---------- the draft the industry save sends (industry_save) ----------
export function toDraft(industry) {
  return {
    description: industry?.description || "",
    bookingModel: industry?.bookingModel ?? "",
    automationDefaults: industry?.automationDefaults ? structuredClone(industry.automationDefaults) : null,
    terminology: structuredClone(industry?.terminology || {}),
    modules: (industry?.modules || []).map((m) => ({ id: m.id, name: m.name, slug: m.slug, description: m.description || "", isActive: m.is_active })),
  };
}
export const draftChanged = (industry, draft) => Boolean(industry && draft) && JSON.stringify(toDraft(industry)) !== JSON.stringify(draft);

// ---------- safety lines ----------
export const safetyCount = (text) => String(text ?? "").split("\n").filter((l) => l.trim()).length;
export const safetyWords = (n) => (n === 1 ? "1 line" : n > 1 ? `${n} lines` : "None yet");

// ---------- what every business of the industry starts with ----------
export function startsWith(i) {
  const t = i?.terminology ?? {};
  const mods = Array.isArray(i?.modules) ? i.modules : [];
  const auto = i?.automationDefaults && typeof i.automationDefaults === "object" ? Object.values(i.automationDefaults) : null;
  return [
    ["CRM dashboard", dashboardOf(i?.crmDashboard)?.name ?? null],   // null until the server knows it
    ["Booking", BOOKING_WORDS[i?.bookingModel] ?? null],   // empty: IndustryDetail's Facts shows EmptyValue, the small dash (D-317)
    ["Customers are called", t.customers || null],
    ["Team members are called", t.staff_plural || null],
    ["Modules offered", `${mods.filter((m) => m.is_active).length} of ${mods.length}`],
    ["Automations on at start", auto ? `${auto.filter((a) => a?.enabled).length} of ${auto.length}` : "The standard set"],
    ["Safety lines", Number.isInteger(i?.safetyLineCount) ? safetyWords(i.safetyLineCount) : "Not known"],
  ];
}

// ---------- the Change launch status dialog ----------
export function launchChoices(industry) {
  return {
    current: industry?.launchState ?? null,
    choices: [
      { value: "not_launched", label: "Not launched", detail: "No new business can choose it." },
      { value: "pilot", label: "Pilot", detail: "Only businesses marked as pilots can choose it." },
      { value: "launched", label: "Launched", detail: "Every new business can choose it." },
    ],
    // the database refuses a regulated industry going to pilot or launched without it (LEGAL_REVIEW_REQUIRED)
    needsLegal: (to) => industry?.regulated === true && (to === "pilot" || to === "launched"),
  };
}

// ---------- the reason each change asks for (the database checks the same lengths) ----------
const REASON_MIN = 10;
export const REASON_MAX = 500;
export const reasonProblem = (r) => (r.trim().length < REASON_MIN || r.trim().length > REASON_MAX ? `Give a reason of ${REASON_MIN} to ${REASON_MAX} characters.` : "");
