// What setup's Receptionist and Hours and services saves send, built in one place so the setup wizard and a live
// business's own edit screens (business/LiveSectionEdit.jsx) send exactly the same thing to the same database save
// (setup_save_receptionist, setup_save_operations; sql/zella_setup_saves.sql). Each save takes the whole step, so a
// section edit sends the step as loaded with only that section changed. Tested in tests/stepSaves.test.mjs.
import { validatePhone } from "../formValidation.js";
import { dayProblem } from "./hoursRanges.js";

// the week in the step's order (options.js DAYS; kept here so this file loads without the step's other imports)
const DAYS = [["mon", "Monday"], ["tue", "Tuesday"], ["wed", "Wednesday"], ["thu", "Thursday"], ["fri", "Friday"], ["sat", "Saturday"], ["sun", "Sunday"]];

// setup_save_receptionist's body. Hours, services and business facts are saved by Hours and services, not here. The voice
// goes only when it differs from what was last saved, so a stale screen never puts back an older voice.
export function receptionistBody(businessId, r, savedVoiceId = "") {
  const { hours: _h, services: _s, about: _a, serviceArea: _sa, voiceId, ...rest } = r;
  const voiceChanged = voiceId !== (savedVoiceId ?? "");
  return {
    businessId,
    receptionist: {
      ...rest,
      ...(voiceChanged ? { voiceId } : {}),
      faqs: r.faqs.filter((f) => f.question.trim() && f.answer.trim()),
      restrictions: r.restrictions.split("\n").map((line) => line.trim()).filter(Boolean),
    },
  };
}

// setup_save_operations' body: the industry's details carry their labels (config.details), as the step saves them
export function operationsBody(businessId, o, config) {
  const details = config.details
    .map((d) => {
      const raw = o.details[d.key];
      // a select's choice goes as its words; a saved answer that matches no choice goes back as saved, never dropped
      // (detailsFromSaved keeps it; CodeAnt on #857)
      const value = d.type === "select" ? d.options.find(([v]) => v === raw)?.[1] ?? raw : raw;
      return { key: d.key, label: d.label, value: value === undefined || value === null ? "" : value };
    })
    .filter((d) => d.value !== "");
  // a saved answer to a question the industry no longer asks goes back as saved (CodeAnt on #857: it was dropped)
  const asked = new Set(config.details.map((d) => d.key));
  for (const d of o.extraDetails ?? []) if (!asked.has(d.key)) details.push(d);
  return { businessId, operations: { hours: o.hours, about: o.about, services: o.services, details, booking: o.booking, appointments: config.appointments } };
}

// the Receptionist step's own checks, before anything is sent ("" when there is nothing to fix)
export function receptionistProblem(r) {
  if (String(r.name ?? "").trim().length > 80) return "Give the AI receptionist a name of up to 80 characters.";
  if (validatePhone(r.escalation.transferTo.phone)) return `Transfer phone number: ${validatePhone(r.escalation.transferTo.phone)}`;
  if (r.faqs.some((f) => f.question.trim() && !f.answer.trim())) return "Answer every FAQ, or remove the ones without an answer.";
  return "";
}

// the hours checks the step and the server share (onboarding.ts cleanHours, hoursRanges.js)
export function hoursProblem(hours) {
  const label = Object.fromEntries(DAYS);
  for (const [day] of DAYS) {
    const h = hours[day];
    if (h.closed || (!h.open && !h.close && !(h.extra ?? []).length)) continue;
    const problem = dayProblem(h);
    if (problem) return `${label[day]}: ${problem.charAt(0).toLowerCase()}${problem.slice(1)}`;
  }
  if (!DAYS.some(([day]) => !hours[day].closed && hours[day].open)) return "Enter the opening hours for at least one day.";
  return "";
}

// The saved industry answers as the step edits them. A select answer is saved as its words ("Both", operationsBody), so
// it is read back to its choice ("both"); a value that matches no choice stays as saved (CodeAnt on #857: read as words,
// the next save matched no choice and dropped it).
export function detailsFromSaved(saved, config) {
  const fields = new Map((config?.details ?? []).map((d) => [d.key, d]));
  return Object.fromEntries((Array.isArray(saved) ? saved : []).map((d) => {
    const field = fields.get(d.key);
    if (field?.type !== "select") return [d.key, d.value];
    const byKey = field.options.find(([v]) => String(v) === String(d.value));
    const byWords = field.options.find(([, words]) => words === d.value);
    return [d.key, byKey ? byKey[0] : byWords ? byWords[0] : d.value];
  }));
}

// The saved answers to questions the industry no longer asks, with their own labels, so a save sends them back as saved
export function extraDetailsFromSaved(saved, config) {
  const asked = new Set((config?.details ?? []).map((d) => d.key));
  return (Array.isArray(saved) ? saved : []).filter((d) => d && d.key && !asked.has(d.key) && d.label && d.value !== "" && d.value != null)
    .map((d) => ({ key: d.key, label: d.label, value: d.value }));
}

// The industry's own question for the area it serves (plumbing: service_area, property: areas_covered), if it asks one
export const areaDetail = (config) => (config?.details ?? []).find((d) => d.key === "service_area" || d.key === "areas_covered") ?? null;

// Services as the step edits them. The save keeps a service's length as words (onboarding.ts: duration); a service
// saved with only minutes (duration_minutes) shows them as words, so it shows and the next save keeps it (CodeAnt on #857)
export const servicesFromSaved = (services) => (Array.isArray(services) ? services : []).map((s) => (
  s && typeof s === "object" && !String(s.duration ?? "").trim() && Number(s.duration_minutes) > 0
    ? { ...s, duration: `${Number(s.duration_minutes)} min` } : s));
