// Create a business, Hours and services (owner, 16 Dec 2026: "build it", layout B of mock-up create-hours-kit): the
// short line each summary row shows, and which rows need attention. Pure, so the node tests can check the words.
import { ARRIVAL_WINDOW_OPTIONS, LENGTH_OPTIONS } from "../onboardingConfig.js";

export const BUFFER_OPTIONS = [[0, "None"], [5, "5 min"], [10, "10 min"], [15, "15 min"], [30, "30 min"]];
export const NOTICE_OPTIONS = [[0, "No minimum"], [1, "1 hour"], [2, "2 hours"], [4, "4 hours"], [24, "1 day"], [48, "2 days"]];
export const AHEAD_OPTIONS = [[7, "1 week ahead"], [14, "2 weeks ahead"], [30, "1 month ahead"], [60, "2 months ahead"], [90, "3 months ahead"], [180, "6 months ahead"]];

// every 15 minutes, said the US way (9:00 AM); a saved time off the list (8:05) is offered too, so it shows as it is
export const TIME_OPTIONS = Array.from({ length: 96 }, (_, i) => {
  const h = Math.floor(i / 4), m = (i % 4) * 15;
  return [`${String(h).padStart(2, "0")}:${String(m).padStart(2, "0")}`, `${h % 12 || 12}:${String(m).padStart(2, "0")} ${h < 12 ? "AM" : "PM"}`];
});
export function timeOptions(value) {
  if (!value || TIME_OPTIONS.some(([v]) => v === value) || !/^\d{2}:\d{2}$/.test(value)) return TIME_OPTIONS;
  const [h, m] = value.split(":").map(Number);
  const extra = [value, `${h % 12 || 12}:${String(m).padStart(2, "0")} ${h < 12 ? "AM" : "PM"}`];
  return [...TIME_OPTIONS, extra].sort((a, b) => a[0].localeCompare(b[0]));
}

const labelOf = (options, v) => options.find(([k]) => Number(k) === Number(v))?.[1];
const names = (list, shown = 3) => {
  const n = list.map((s) => String(s.name ?? "").trim()).filter(Boolean);
  return n.length <= shown ? n.join(", ") : `${n.slice(0, shown).join(", ")} and ${n.length - shown} more`;
};

// closed days, as ClosedDays loaded them (useClosures): checking, couldn't check, none, or their names
export function closedSummary(load, businessId) {
  if (!businessId) return "Added once the business is saved.";
  if (load?.error) return "The closed days couldn't be checked.";
  if (!load?.rows) return "Checking this business's closed days…";
  if (!load.rows.length) return "None yet. The AI receptionist uses the opening hours every day.";
  return names(load.rows.map((c) => ({ name: c.label })));
}

// the description and the industry's questions answered
export function aboutSummary(value, details = []) {
  const about = String(value?.about ?? "").trim();
  const asked = details.length;
  const answered = details.filter((f) => { const v = value?.details?.[f.key]; return v !== undefined && v !== null && v !== ""; }).length;
  const desc = about ? (about.length > 140 ? `${about.slice(0, 137).trimEnd()}…` : about) : "No description yet.";
  return asked ? `${desc} ${answered} of ${asked} questions answered.` : desc;
}

// the business's services, in its own word (services: "Services", "Jobs")
export function servicesSummary(services = [], word = "Services") {
  const lower = word.toLowerCase();
  const listed = services.filter((s) => String(s.name ?? "").trim());
  if (!listed.length) return `None yet. The AI receptionist only describes ${lower} that are listed.`;
  return `${listed.length} ${listed.length === 1 ? lower.replace(/s$/, "") : lower}: ${names(listed)}`;
}

// the booking choices in words; a business that doesn't take bookings says so
export function bookingSummary(booking, takesBookings, appointment = "appointment") {
  if (!takesBookings) return "This business doesn't take bookings.";
  const b = booking ?? {};
  const length = (labelOf(LENGTH_OPTIONS, b.defaultMinutes) ?? `${b.defaultMinutes} min`).replace(/ hours$/, " hour");
  const gap = Number(b.bufferMinutes) ? `${labelOf(BUFFER_OPTIONS, b.bufferMinutes) ?? `${b.bufferMinutes} min`} gap` : "no gap";
  const notice = Number(b.minNoticeHours) ? `${labelOf(NOTICE_OPTIONS, b.minNoticeHours) ?? `${b.minNoticeHours} hours`} notice` : "no minimum notice";
  const ahead = `up to ${labelOf(AHEAD_OPTIONS, b.maxDaysAhead) ?? `${b.maxDaysAhead} days ahead`}`;
  const window = Number(b.arrivalWindowMinutes) ? labelOf(ARRIVAL_WINDOW_OPTIONS, b.arrivalWindowMinutes)?.replace(/^A /, "a ") : null;
  return [`${length} ${appointment.toLowerCase()}s`, gap, notice, ahead, window].filter(Boolean).join(", ");
}

// the rows that need attention: a required industry question left empty (once a save was tried), a refused service
export function problemRows(value, details = [], { showErrors = false, refused = null } = {}) {
  const rows = new Set();
  if (showErrors && details.some((f) => f.required && [undefined, null, ""].includes(value?.details?.[f.key]))) rows.add("about");
  if (refused && Number.isInteger(refused.service)) rows.add("services");
  return rows;
}

// The step's saved industry answers back into its controls: a select answer is saved as its words ("Both"), so it is
// read back as its option's key ("both"); words no option has, and every other answer, stay as saved (CodeAnt on #852).
export function detailsFromSaved(saved, fields) {
  return Object.fromEntries((saved ?? []).map((d) => {
    const field = (fields ?? []).find((f) => f.key === d.key);
    if (field?.type !== "select") return [d.key, d.value];
    const option = field.options.find(([k, word]) => k === d.value || word === d.value);
    return [d.key, option ? option[0] : d.value];
  }));
}

// a day's time range said apart from the others, for each time's own name: the first, then after each break
export function rangeWords(day, i) {
  const after = i === 0 ? "" : i === 1 ? " after the break" : " after the second break";
  return [`${day} opens${after}`, `${day} closes${after}`];
}

// A select's choices: its options, and a saved answer none of them has (words from an older configuration), so the
// select can show it and the next save keeps it (CodeAnt on #852).
export function selectChoices(field, value) {
  const options = field?.options ?? [];
  if (typeof value !== "string" || value === "" || options.some(([k]) => k === value)) return options;
  return [...options, [value, `${value} (saved earlier)`]];
}

// The step's industry answers as the save sends them: a select's key back to its words; a saved answer no option has
// is sent as it was saved, never dropped; an empty answer is left out.
export function detailsForSave(fields, values) {
  return (fields ?? []).map((d) => {
    const raw = values?.[d.key];
    const value = d.type === "select" ? (d.options.find(([v]) => v === raw)?.[1] ?? (typeof raw === "string" ? raw : "")) : raw;
    return { key: d.key, label: d.label, value: value === undefined || value === null ? "" : value };
  }).filter((d) => d.value !== "");
}
