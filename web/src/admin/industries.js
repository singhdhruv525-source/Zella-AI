// The Industries desk (admin redesign, page 4): chips, counts, launch state in words and the list rows. Pure.
//
// Today the rows come from industries_list (one unpaged answer the editor needs anyway). The backend's industry_page
// (claude/industries-backend) will page the list on the server; readIndustryPage reads its answer into the same rows,
// and a server without it answers 400 "Unknown action" (isUnknownAction in businessList.js), where the page keeps
// industries_list.

import { moduleName } from "../industryModules.js";

const num = (n) => Number(n).toLocaleString("en-US");
const plural = (n, one, many) => `${num(n)} ${n === 1 ? one : many}`;

export const PAGE_SIZE = 50;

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

// One row of the list, from industries_list (businessCount) or industry_page (businesses, live, versions). Only what
// the server sent is said: today's list has no versions, so a row from it says nothing about them.
export function rowOf(industry) {
  const businesses = Number.isInteger(industry.businessCount) ? industry.businessCount : Number.isInteger(industry.businesses) ? industry.businesses : null;
  let using = usingWords(businesses);
  if (businesses > 0 && Number.isInteger(industry.live)) using += `, ${industry.live ? `${num(industry.live)} live` : "none live"}`;
  const paged = Object.hasOwn(industry, "current_version");
  const tags = [];
  if (industry.regulated === true) tags.push("Regulated");
  if (industry.draft_pending === true) tags.push("Draft waiting");
  if (Number.isInteger(industry.updates_waiting) && industry.updates_waiting > 0) tags.push(`${plural(industry.updates_waiting, "update", "updates")} waiting`);
  return {
    id: industry.id ?? industry.industry_id, name: industry.name, identity: industry.identity ?? null, businesses, using,
    sensitive: industry.sensitive === true, regulated: industry.regulated === true, offered: industry.is_active !== false,
    launch: launchState(industry), changed: changedWords(industry.configUpdatedAt ?? industry.last_changed_at ?? industry.updated_at),
    version: !paged ? "" : Number.isInteger(industry.current_version) ? `Version ${industry.current_version}` : "No version yet", tags,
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

// The desk state from industry_page's read (IndustryConfiguration): loading only while the read for these filters is
// in flight. A failed read stores its key too, so a first read that failed is "error" with Try again, never loading.
export function pageDeskState(read, key) {
  const answer = read?.answer ?? null;
  return deskState({ loading: read?.key !== key, loadFailed: Boolean(read?.error), loaded: Boolean(answer),
    count: answer?.totals?.all ?? answer?.total ?? 0 });
}

// industry_page's answer, checked: { available: true, rows, total, totals, page, size }, { available: false } for a
// database without it, or null. A row without an id or name makes the answer unreadable, never a shorter list.
export function readIndustryPage(answer) {
  if (answer && answer.available === false) return { available: false };
  if (!answer || typeof answer !== "object" || !Array.isArray(answer.rows) || typeof answer.total !== "number") return null;
  if (!answer.rows.every((r) => r && (r.id || r.industry_id) && typeof r.name === "string")) return null;
  return {
    available: true, rows: answer.rows.map(rowOf), total: answer.total,
    totals: answer.totals && typeof answer.totals === "object" ? answer.totals : {},
    page: Number.isInteger(answer.page) ? answer.page : 0, size: Number.isInteger(answer.size) ? answer.size : PAGE_SIZE,
  };
}

// The launch state chips industry_page filters by, with its exact totals (a missing total is null, never 0).
const LAUNCH_CHIPS = [["all", "All"], ["not_launched", "Not launched"], ["pilot", "Pilot"], ["launched", "Launched"]];
export function launchChips(totals) {
  return LAUNCH_CHIPS.map(([key, label]) => ({ key, label, count: Number.isInteger(totals?.[key]) ? totals[key] : null }));
}

// What industry_page is asked for.
export function pageRequest({ chip, q, page }) {
  const out = { launchState: LAUNCH_CHIPS.some(([k]) => k === chip) ? chip : "all" };
  const search = String(q ?? "").trim().slice(0, 80);
  if (search) out.search = search;
  out.page = page;
  out.size = PAGE_SIZE;
  return out;
}

// A refusal in words. The server's words say nothing changed; the evaluation codes are said plainly here so a draft
// never reads as evaluated or passed when it wasn't (NN-11).
const EVAL_WORDS = "The AI evaluation for this draft hasn't passed, so it can't be published. Nothing was published.";
export function industryError(error) {
  if (error?.code === "EVAL_REQUIRED" || error?.code === "EVAL_FAILED") return EVAL_WORDS;
  const raw = String(error?.message ?? "");
  if (/failed to fetch|network/i.test(raw)) return "Couldn't reach the server. Nothing was changed. Check your connection and try again.";
  return raw || "That didn't work. Nothing was changed. Try again.";
}

// After a publish: what it did, and that no business changed (accepting updates isn't built).
export function publishedWords(answer) {
  const n = Number.isInteger(answer?.businesses_notified) ? answer.businesses_notified : 0;
  if (!n) return `Version ${answer.version} published. No business has an update waiting, because no business uses this industry. No business has changed.`;
  return `Version ${answer.version} published. ${plural(n, "business now has", "businesses now have")} an update waiting. No business has changed: accepting updates isn't built yet.`;
}

// What a draft changes, by section, in words (industry_draft_diff).
const SECTION_WORDS = { details: "Details", terminology: "Words", automation_defaults: "Automations", modules: "Modules", safety_rules: "Safety lines" };
const DETAIL_WORDS = { description: "Description", booking_model: "booking model" };
const andList = (xs) => (xs.length < 2 ? xs.join("") : `${xs.slice(0, -1).join(", ")} and ${xs[xs.length - 1]}`);
export function diffLines(diff) {
  const usage = new Map((diff?.module_usage ?? []).map((m) => [m.slug, m.businesses]));
  return (diff?.sections ?? []).filter((x) => x.changed).map((x) => {
    const label = SECTION_WORDS[x.section] ?? x.section;
    if (x.section === "details") {
      const keys = (x.changed_keys ?? []).map((k) => DETAIL_WORDS[k] ?? k);
      return { section: label, words: keys.length ? `${andList(keys).replace(/^./, (c) => c.toUpperCase())} changed` : "Changed" };
    }
    if (x.section === "safety_rules" || x.section === "automation_defaults") return { section: label, words: "Changed" };
    const name = x.section === "modules" ? moduleName : (k) => k;
    const parts = [];
    if (x.added?.length) parts.push(`Added ${x.added.map(name).join(", ")}`);
    if (x.removed?.length) parts.push(`Removed ${x.removed.map(name).join(", ")}`);
    if (x.switched_off?.length) parts.push(`Switched off ${x.switched_off.map((k) => (usage.has(k) ? `${name(k)} (${plural(usage.get(k), "business uses", "businesses use")} it)` : name(k))).join(", ")}`);
    if (x.switched_on?.length) parts.push(`Switched on ${x.switched_on.map(name).join(", ")}`);
    if (x.changed_keys?.length) parts.push(`Changed ${x.changed_keys.map(name).join(", ")}`);
    return { section: label, words: parts.join(". ") || "Changed" };
  });
}

// Businesses per version, in words.
export function versionsWords(byVersion) {
  if (!Array.isArray(byVersion)) return "";
  if (!byVersion.length) return "No businesses use this industry";
  return byVersion.map((v) => `Version ${v.version}: ${plural(v.businesses, "business", "businesses")}`).join(". ");
}

// Before "Change launch state" is sent: something changes and the reason is 10 to 500 characters ("" when fine).
export function statusCheck({ from, to, reason }) {
  if (from.launch_state === to.launch_state && from.regulated === to.regulated) return "Change the launch state or regulated first.";
  const n = String(reason ?? "").trim().length;
  if (n < 10 || n > 500) return "Say why, in 10 to 500 characters. It goes in the audit log.";
  return "";
}

// Which sections hold unsaved changes: the industry's draft (one Save for all of them), the colors card and the record
// types, which save on their own.
export function draftSections(saved, draft, identityDirty, recordsDirty = false, safetyDirty = false) {
  const out = new Set();
  if (identityDirty) out.add("identity");
  if (recordsDirty) out.add("records");
  if (safetyDirty) out.add("safety");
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

// industry_safety_lines, read for the Safety lines tab: the lines in force (the current version's), what the AI
// receptionist reads today when that differs (a published version no business has accepted yet), the draft's lines,
// where the editor starts (the draft's, else the current ones, never blank by accident), and the version the save must
// name (expectedRevision and expectedVersion), so a save based on lines the editor never loaded is refused. null: the
// answer can't be read.
export function safetyView(answer) {
  if (!answer || typeof answer !== "object" || !Number.isInteger(answer.current_version)) return null;
  const inForce = answer.current_safety_lines ?? null;
  const live = answer.live_safety_lines ?? null;
  const d = answer.draft && typeof answer.draft === "object" ? answer.draft : null;
  return {
    inForce, liveDiffers: live !== inForce, live, draft: d ? d.safety_lines ?? null : null,
    start: (d ? d.safety_lines : inForce) ?? "",
    expected: d ? { expectedRevision: d.revision, expectedVersion: d.base_version } : { expectedRevision: 0, expectedVersion: answer.current_version },
  };
}

export function safetyError(error) {
  if (error?.code === "STALE") return "Someone changed these safety lines while you were editing. Nothing was saved. Reload to see their version.";
  return industryError(error);
}
