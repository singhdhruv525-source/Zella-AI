// The Industries desk (admin redesign, page 4): chips, counts, launch state in words and the list rows. Pure.
//
// Today the rows come from industries_list (one unpaged answer the editor needs anyway). The backend's industry_page
// (claude/industries-backend) will page the list on the server; readIndustryPage reads its answer into the same rows,
// and a server without it answers 400 "Unknown action" (isUnknownAction in businessList.js), where the page keeps
// industries_list.

const num = (n) => Number(n).toLocaleString("en-US");

// The sections of an industry, in the order the admin works through them (the business page rail's pattern).
export const SECTIONS = Object.freeze([
  { key: "overview", label: "Overview" },
  { key: "identity", label: "Identity" },
  { key: "modules", label: "Modules and terms" },
  { key: "records", label: "Records" },
  { key: "services", label: "Services" },
  { key: "automations", label: "Automations" },
  { key: "safety", label: "Safety lines" },
  { key: "receptionist", label: "AI receptionist" },
]);

// Launch state in words (BIZ-8, BIZ-10): not launched, pilot, launched. Only industry_page will send it; until then
// every industry is "Not tracked yet" in grey, never a made-up state. Launched is green; every "not yet" is grey;
// nothing here is a failure, so never red.
const LAUNCH = {
  not_launched: { key: "not_launched", word: "Not launched", tone: "neutral" },
  pilot: { key: "pilot", word: "Pilot", tone: "neutral" },
  launched: { key: "launched", word: "Launched", tone: "success" },
};
const UNTRACKED = { key: "untracked", word: "Not tracked yet", tone: "neutral" };
export function launchState(industry) {
  const key = String(industry?.launch_state ?? "");
  return { ...(Object.hasOwn(LAUNCH, key) ? LAUNCH[key] : UNTRACKED) };
}

// Whether a new business can pick the industry (industries.is_active), in words.
export const offeredWords = (industry) => (industry?.is_active === false ? "Not offered" : "Offered");

// How each industry books (industries.booking_model), in words. One list, read by the page and by readiness.
export const BOOKING_LABELS = Object.freeze({
  staff_appointment: "Appointments with a team member", class: "Classes", table: "Table reservations", stay: "Stays",
  consultation: "Consultations", viewing: "Viewings", field_job: "Jobs at the customer's address", none: "No bookings, orders only", general: "General appointments",
});

// Ready to sell (BIZ-10, owner controls M3, UX review): from the data the page already has. Done is green; missing is
// grey "Not yet", never red; checks the backend doesn't track say so; the evaluation set and journey test aren't built,
// so they say that, never passed. records: { types, usesGeneral } from IndustryRecords, { failed: true }, or null.
const item = (label, word, tone, detail = "") => ({ label, word, tone, detail });
const done = (label, detail) => item(label, "Done", "success", detail);
const notYet = (label) => item(label, "Not yet", "neutral");
export function readiness(industry, { records }) {
  const model = industry?.bookingModel;
  const greeting = String(industry?.terminology?.voice?.greeting ?? "").trim();
  const offered = (industry?.modules ?? []).filter((m) => m.is_active).length;
  let recordItem;
  if (!records) recordItem = item("Record types", "Not checked yet", "neutral");
  else if (records.failed) recordItem = item("Record types", "Couldn't check", "neutral");
  else if (records.types > 0) recordItem = done("Record types", records.usesGeneral ? "Uses the general set" : `${num(records.types)} record ${records.types === 1 ? "type" : "types"}`);
  else recordItem = notYet("Record types");
  return [
    model && Object.hasOwn(BOOKING_LABELS, model) ? done("Booking model", BOOKING_LABELS[model]) : notYet("Booking model"),
    greeting ? done("Default greeting") : notYet("Default greeting"),
    recordItem,
    offered ? done("Modules", `${num(offered)} offered`) : notYet("Modules"),
    item("Safety lines", "Not tracked yet", "neutral"),
    item("Legal review", "Not tracked yet", "neutral"),
    item("Pilot sign off", "Not tracked yet", "neutral"),
    item("AI evaluation set", "Not built yet", "neutral"),
    item("Industry journey test", "Not built yet", "neutral"),
  ];
}

// The save state for the whole industry, per tab: "All changes saved" only when no tab has unsaved edits.
export function saveWords(tabs) {
  if (!tabs.length) return "All changes saved";
  const names = tabs.map((k) => SECTIONS.find((x) => x.key === k)?.label ?? k);
  const list = names.length === 1 ? names[0] : `${names.slice(0, -1).join(", ")} and ${names[names.length - 1]}`;
  return `Unsaved changes in ${list}`;
}

const CHIPS = [
  { key: "all", label: "All", test: () => true },
  { key: "offered", label: "Offered", test: (i) => i.is_active !== false },
  { key: "inactive", label: "Not offered", test: (i) => i.is_active === false },
  { key: "sensitive", label: "Sensitive", test: (i) => i.sensitive === true, needsData: true },
];

// The chips with their counts. Sensitive only when the industry data is there: without it nobody knows, never 0.
export function chipOptions(industries, { industryData }) {
  const list = industries ?? [];
  return CHIPS.filter((c) => !c.needsData || industryData).map((c) => ({ key: c.key, label: c.label, count: list.filter(c.test).length }));
}

// Arrow keys move the chosen chip and wrap; Home and End jump. null: not a key the group handles.
export function chipKeyTarget(key, index, count) {
  if (key === "ArrowRight" || key === "ArrowDown") return (index + 1) % count;
  if (key === "ArrowLeft" || key === "ArrowUp") return (index - 1 + count) % count;
  if (key === "Home") return 0;
  if (key === "End") return count - 1;
  return null;
}

export const headCount = (industries) => `${num(industries.length)} ${industries.length === 1 ? "industry" : "industries"}`;

function usingWords(n) {
  if (!Number.isInteger(n)) return "";   // a count that didn't come is not zero
  if (n === 0) return "No businesses";
  return `${num(n)} ${n === 1 ? "business" : "businesses"}`;
}

// "Changed Nov 30, 2026", or "" when the list doesn't know
function changedWords(at) {
  const d = at ? new Date(at) : null;
  if (!d || Number.isNaN(d.getTime())) return "";
  return `Changed ${d.toLocaleDateString("en-US", { month: "short", day: "numeric", year: "numeric", timeZone: "UTC" })}`;
}

// One row of the list, from industries_list (businessCount) or industry_page (businesses).
export function rowOf(industry) {
  const businesses = Number.isInteger(industry.businessCount) ? industry.businessCount : Number.isInteger(industry.businesses) ? industry.businesses : null;
  return {
    id: industry.id, name: industry.name, identity: industry.identity ?? null, businesses, using: usingWords(businesses),
    sensitive: industry.sensitive === true, regulated: industry.regulated === true, offered: industry.is_active !== false,
    launch: launchState(industry), changed: changedWords(industry.configUpdatedAt ?? industry.updated_at),
  };
}

// The rows the list shows: the chosen chip and the name filter, in the order the server sent (by name).
export function listRows(industries, { chip, q }) {
  const test = CHIPS.find((c) => c.key === chip)?.test ?? (() => true);
  const words = String(q ?? "").trim().toLowerCase();
  return (industries ?? []).filter((i) => test(i) && (!words || i.name.toLowerCase().includes(words))).map(rowOf);
}

// loading, error (nothing to show), stale (the last list, with a warning), empty, ready. A refresh keeps the list.
export function deskState({ loading, loadFailed, loaded, count }) {
  if (!loaded) return loadFailed && !loading ? "error" : "loading";
  if (loadFailed) return "stale";
  return count ? "ready" : "empty";
}

// industry_page's answer, checked: { rows, total, totals } or null. A row without an id or name makes the answer
// unreadable, never a shorter list.
export function readIndustryPage(answer) {
  if (!answer || typeof answer !== "object" || !Array.isArray(answer.rows) || typeof answer.total !== "number") return null;
  if (!answer.rows.every((r) => r && r.id && typeof r.name === "string")) return null;
  return { rows: answer.rows.map(rowOf), total: answer.total, totals: answer.totals && typeof answer.totals === "object" ? answer.totals : {} };
}

// Which sections hold unsaved changes: the industry's draft (one Save for all of them), the colors card and the record
// types, which save on their own.
export function draftSections(saved, draft, identityDirty, recordsDirty = false) {
  const out = new Set();
  if (identityDirty) out.add("identity");
  if (recordsDirty) out.add("records");
  if (saved && draft) {
    const same = (a, b) => JSON.stringify(a ?? null) === JSON.stringify(b ?? null);
    const { voice: savedVoice, ...savedTerms } = saved.terminology ?? {};
    const { voice: draftVoice, ...draftTerms } = draft.terminology ?? {};
    if (!same(saved.description, draft.description) || !same(saved.bookingModel, draft.bookingModel)) out.add("identity");
    if (!same(saved.modules, draft.modules) || !same(savedTerms, draftTerms)) out.add("modules");
    if (!same(saved.automationDefaults, draft.automationDefaults)) out.add("automations");
    if (!same(savedVoice, draftVoice)) out.add("receptionist");
  }
  return SECTIONS.map((s) => s.key).filter((k) => out.has(k));
}
