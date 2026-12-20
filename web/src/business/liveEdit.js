// A live business's own edit screens on its AI receptionist tab (business/LiveSectionEdit.jsx; owner, 16 Dec 2026,
// layout B). Which setup step each section saves through, which of the step's fields it changes, and the words after a
// save. Pure, tested in tests/liveEdit.test.mjs.
import { areaDetail, hoursProblem, receptionistProblem } from "../wizard/stepSaves.js";

export const LIVE_SECTIONS = {
  identity: { step: "receptionist", title: "Identity and voice", description: "How the AI receptionist introduces itself.", fields: ["name", "greeting", "personality", "instructions"] },
  about: { step: "operations", title: "About and hours", description: "What the AI receptionist may say about the business, and when it is open.", fields: ["about", "details", "hours"] },
  services: { step: "operations", title: "Services", description: "What the AI receptionist offers and books.", fields: ["services"] },
  faqs: { step: "receptionist", title: "FAQs", description: "Approved answers the AI receptionist may give.", fields: ["faqs"] },
  policies: { step: "receptionist", title: "Policies", description: "What the AI receptionist tells callers about the business's terms.", fields: ["policies"] },
  rules: { step: "receptionist", title: "Rules", description: "What it may do, when it hands over, and what it must never do.", fields: ["capabilities", "escalation", "restrictions"] },
};

// the section's own Edit button on the AI receptionist tab, in the order the tab draws them
export const SECTION_OF_CARD = { "bd-rc-identity": "identity", "bd-rc-about": "about", "bd-rc-services": "services", "bd-rc-faqs": "faqs", "bd-rc-policies": "policies", "bd-rc-rules": "rules" };

// A live business edits here; a business not live yet, a canceled one, or an admin without businesses.manage keeps the
// setup way (Edit in setup, or nothing).
// a suspended business isn't edited live: its changes couldn't be said to reach callers (review nit on #857); it is
// edited in setup, as before it went live
export const liveEditOpen = ({ live, canManage, isCancelled, setupDone, suspended = false }) => Boolean(live && canManage && !isCancelled && !suspended && setupDone);

// whether this section's own fields differ from what was read (Save changes waits for a change)
export function sectionChanged(section, saved, draft) {
  const part = LIVE_SECTIONS[section];
  if (!part || !saved || !draft) return false;
  return part.fields.some((f) => JSON.stringify(saved[f] ?? null) !== JSON.stringify(draft[f] ?? null));
}

// the line the tab shows after a save: the live update confirmed, or not (setup_saves.ts LIVE_SYNC_WARNING: saving
// again sends it again)
export function savedWords(section, liveSyncWarning, term = (k) => k) {
  const title = section === "services" ? term("services") : LIVE_SECTIONS[section]?.title ?? "The change";
  return liveSyncWarning
    ? `${title} saved and recorded in Activity, but the live AI receptionist hasn't confirmed it yet. Save it again, or check Settings.`
    : `${title} saved. The next call uses it. Recorded in Activity.`;
}

// A day's open switch, as setup's own (OperationsStep.jsx): off only marks it closed (the save sends no times for a closed
// day), so on again brings back its times and its later opening after a break (CodeAnt on #857: they were cleared).
export function toggleDay(h, on) {
  if (!on) return { ...h, closed: true };
  return { ...h, closed: false, open: h.open || "09:00", close: h.close || "17:00" };
}

// The check before a save, on this section's own fields only: a saved value another section owns (a transfer number, an
// unanswered FAQ) is changed in its own form and can't block this one (CodeAnt on #857). Setup's own checks and words.
// About and hours also refuses an empty required area, the one industry detail it shows (setup's missingDetails rule).
export function sectionProblem(section, draft, config = null) {
  const part = LIVE_SECTIONS[section];
  if (section === "about") {
    const hours = hoursProblem(draft.hours);
    if (hours) return hours;
    const area = areaDetail(config);
    return area?.required && String(draft.details?.[area.key] ?? "").trim() === "" ? `Fill in: ${area.label}.` : "";
  }
  if (part?.step !== "receptionist") return "";
  const own = Object.fromEntries(part.fields.map((f) => [f, draft[f]]));
  return receptionistProblem({ name: "", faqs: [], escalation: { transferTo: { phone: "" } }, ...own });
}

// The step to save: as saved now (read again just before the save), with only this section's fields from the form, so a
// change saved meanwhile to another section of the same step is kept (CodeAnt on #857)
// About and hours edits only one industry detail (the area), so only that detail goes on the details saved now, and
// another detail saved meanwhile is kept too (CodeAnt on #857)
export function withSection(section, fresh, draft, config = null) {
  const next = { ...fresh, ...Object.fromEntries(LIVE_SECTIONS[section].fields.map((f) => [f, draft[f]])) };
  if (section === "about") {
    const area = areaDetail(config);
    next.details = area ? { ...(fresh.details ?? {}), [area.key]: draft.details?.[area.key] } : fresh.details;
  }
  return next;
}
