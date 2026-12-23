// The CRM tab of an industry's page, in words (IndustryCrm.jsx; owner approved mock-up of 23 Dec 2026, D-366). Pure:
// tested in web/tests/industryCrm.test.mjs. Every setting and count is the server's answer (industry_crm_get).
import { RECEPTIONIST } from "../../receptionistName.js";
import { buildNavigation } from "../../navigation/navConfig.js";
import { makeTerm } from "../../businessWorkspace.js";
import { businessWord } from "../../industryModules.js";

// Every kind of work the database knows (zella_capability_catalog), in the words of the CRM's menu
export const PARTS = {
  scheduling: ["Calendar", "Bookings and the team's hours"], dispatch: ["Dispatch", "Send jobs to the team"],
  checkins: ["Check ins", "Mark people as arrived"], waitlist: ["Waitlist", "People waiting for a free slot"],
  tables: ["Tables", "A restaurant's tables"], classes: ["Classes", "Group classes and attendance"],
  orders: ["Orders", "Order questions and returns"], money: ["Money", "Invoices and payments"],
  access_vault: ["Access codes", "Gate codes and keys, for the people who need them"],
};
const ORDER = Object.keys(PARTS);
export const partName = (key) => PARTS[key]?.[0] ?? "Another part";

// The answer, checked: null when it can't be shown, so the tab says it didn't load instead of showing everything off
export function readCrmAnswer(d) {
  if (!d || typeof d !== "object" || typeof d.dashboard !== "string" || typeof d.version !== "string" || !Array.isArray(d.parts)) return null;
  const parts = d.parts.filter((p) => p && typeof p.key === "string" && typeof p.on === "boolean");
  if (parts.length !== d.parts.length || !Number.isInteger(d.businesses)) return null;
  return { ...d, parts };
}

// One row per part. A part whose own part is off (Check ins without Calendar) is off for everyone: it shows off and
// can't be switched until that one is on.
export function partRows(parts) {
  const on = new Set(parts.filter((p) => p.on).map((p) => p.key));
  const at = (k) => (ORDER.includes(k) ? ORDER.indexOf(k) : ORDER.length);
  return parts.map((p) => {
    const waits = p.needs && !on.has(p.needs) ? partName(p.needs) : null;
    return { key: p.key, name: partName(p.key), words: waits ? `Needs ${waits}, which is off` : PARTS[p.key]?.[1] ?? "", on: p.on && !waits, waits };
  }).sort((a, b) => at(a.key) - at(b.key));
}

// "14 businesses lose Dispatch", the biggest first; empty when nobody does
export function changeLines(part) {
  const on = part?.on === true;
  return Object.entries(part?.change ?? {}).filter(([, n]) => Number.isInteger(n) && n > 0).sort((a, b) => b[1] - a[1])
    .map(([key, n]) => ({ key, count: businessWord(n), verb: on ? (n === 1 ? "loses" : "lose") : (n === 1 ? "gets" : "get"), name: partName(key) }));
}

// ---------- the example business: the CRM's own menu (buildNavigation) with this industry's settings ----------
export const EXAMPLE_RECEPTIONIST = RECEPTIONIST;
export function previewMenu(industry, crm, records) {
  return buildNavigation({
    role: "owner", configured: true, receptionist: EXAMPLE_RECEPTIONIST, operationsLabel: crm.operations_label || `${industry.name} operations`,
    modules: new Set((industry.modules ?? []).filter((m) => m.is_active).map((m) => m.slug)),
    recordTypes: (records ?? []).map((t) => ({ key: t.key, plural: t.plural, icon: t.icon, enabled: true })),
    capabilities: Object.fromEntries(partRows(crm.parts).map((p) => [p.key, { enabled: p.on }])),
  }, makeTerm(industry));
}

// Home in outline: the cards today's Home shows (BusinessToday.jsx), for every industry until its family is built
export function previewHome(industry, crm) {
  const term = makeTerm(industry), bookings = term("appointments");
  const scheduling = partRows(crm.parts).some((p) => p.key === "scheduling" && p.on);
  return {
    figures: [`Calls answered by ${EXAMPLE_RECEPTIONIST}`, "Missed calls", scheduling ? `${bookings} booked` : "Open work", "Messages waiting", "Tasks due today"],
    blocks: [
      ["Needs attention", "Calls and messages a person should handle", 2], [`${EXAMPLE_RECEPTIONIST}, your receptionist`, "Its number, minutes and a test call", 1],
      ["Calls this week", "Answered and missed, by day", 2], ["Recent activity", "The latest calls, messages and new leads", 1],
      ...(scheduling ? [[`Today's ${bookings.toLowerCase()}`, "Who is coming and when", 2]] : []), ["Tasks and follow ups", "What the team still has to do", scheduling ? 1 : 3],
    ],
  };
}

// said aloud: "an HVAC business"
export const aName = (name) => `${/^([AEIOU]|HVAC\b)/i.test(name) ? "an" : "a"} ${name}`;
// the industry's own words, for "Also shown in the CRM"
export function wordLine(industry) {
  const t = industry?.terminology ?? {};
  return [t.customer, t.staff, t.appointment || t.job || t.visit].filter(Boolean).join(", ");
}
