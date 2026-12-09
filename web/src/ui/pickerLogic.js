// The rules behind PickerChip (CRM page system, batch 1; docs/DESIGN_SYSTEM.md "CRM page system"): a compact chip that
// opens a small menu of choices (desktop) or the admin's bottom sheet (phone). Pure: tested in web/tests/pickerChip.test.mjs.
// the same rule as BusinessUI's initials (kept here so this file stays free of React)
const initials = (name) => (name || "?").split(/\s+/).filter(Boolean).slice(0, 2).map((w) => w[0].toUpperCase()).join("");

// Keys inside the open menu (WAI-ARIA menu button): arrows move and wrap, Home and End jump, Enter and Space choose,
// Escape closes and puts focus back on the chip, Tab closes and lets focus move on. Closed: ArrowDown, Enter and Space
// open it on the chosen option. index: the focused option; count: how many.
export function pickerKey(key, index, count, { closed = false, selected = 0 } = {}) {
  if (closed) return ["ArrowDown", "Enter", " "].includes(key) ? { open: Math.max(0, selected) } : null;
  if (!count) return key === "Escape" ? { close: true, refocus: true } : null;
  if (key === "ArrowDown") return { move: (index + 1) % count };
  if (key === "ArrowUp") return { move: (index - 1 + count) % count };
  if (key === "Home") return { move: 0 };
  if (key === "End") return { move: count - 1 };
  if (key === "Enter" || key === " ") return { choose: index };
  if (key === "Escape") return { close: true, refocus: true };
  if (key === "Tab") return { close: true, refocus: false };
  return null;
}

// What the closed chip shows for a value: the chosen option's words, tone and avatar, and which option has the check.
// A value with no option says "Not set" (or, for a person no longer on the team, "Team member"), never a raw value.
export function chipView(options, value) {
  const selected = options.findIndex((o) => o.value === (value ?? ""));
  const o = selected >= 0 ? options[selected] : null;
  if (!o) {
    const person = options.some((x) => x.kind === "person");
    return { label: person && value ? "Team member" : "Not set", tone: "neutral", selected: -1, muted: !person, initials: person && value ? "?" : null };
  }
  return { label: o.chipLabel ?? o.label, tone: o.tone ?? "neutral", selected, muted: Boolean(o.muted), initials: o.initials ?? null, icon: o.icon ?? null };
}

// The conversation's three fields, from the values the server stores (zella_inbox_update). Tones follow the badge
// table: danger, warning, info, neutral.
export const priorityOptions = () => [
  { value: "urgent", label: "Urgent", tone: "danger" },
  { value: "high", label: "High", tone: "warning" },
  { value: "normal", label: "Normal", tone: "neutral" },
];
export const statusOptions = () => [
  { value: "open", label: "Open", tone: "info" },
  { value: "pending", label: "Waiting on them", tone: "warning" },
  { value: "closed", label: "Closed", tone: "neutral" },
];

// roster: zella_team_roster ({ user_id, name }); me: the signed in person. Assign to me first when I'm on the team.
export function assigneeOptions(roster, me) {
  const list = roster ?? [];
  const mine = me ? list.find((m) => m.user_id === me) : null;
  return [
    mine && { value: mine.user_id, label: "Assign to me", chipLabel: mine.name, initials: initials(mine.name), kind: "person" },
    { value: "", label: "Unassigned", muted: true, icon: "person", kind: "person" },
    ...list.filter((m) => m !== mine).map((m) => ({ value: m.user_id, label: m.name, initials: initials(m.name), kind: "person" })),
  ].filter(Boolean);
}

// Who may change the conversation's fields (the server checks again): everyone but viewers.
export const inboxCanEdit = (role) => Boolean(role) && role !== "viewer";

// Choices from stored values and their words: an object ({ key: word }) with tones from the badge table, or a plain list
// of words (each word is its own value). empty: the "none chosen" word, first and muted (a call's outcome: Not set).
export function choiceOptions(words, tones = {}, empty = null) {
  const pairs = Array.isArray(words) ? words.map((w) => [w, w]) : Object.entries(words ?? {});
  const tone = (k) => (["success", "info", "warning", "danger"].includes(tones[k]) ? tones[k] : "neutral");
  return [
    empty && { value: "", label: empty, tone: "neutral", muted: true },
    ...pairs.map(([value, label]) => ({ value, label, tone: tone(value) })),
  ].filter(Boolean);
}
