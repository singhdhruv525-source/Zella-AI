// Phone pages (redesign, 9 Dec 2026): the CRM's phone pages in the admin dashboard's approved design (owner: "Create it
// like the Zella Voice admin dashboard"; docs/DESIGN_SYSTEM.md "Phone pages"). Pure helpers, unit tested in
// tests/crmPhonePages.test.mjs. Dates are calendar dates ("YYYY-MM-DD") worked out in UTC, so the strip
// never drifts with the viewer's time zone.

import { badgeTone } from "../ui/blocksLogic.js";

const WEEKDAYS = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
const MONTHS = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"];

const parse = (day) => {
  const [y, m, d] = day.split("-").map(Number);
  return new Date(Date.UTC(y, m - 1, d));
};
const iso = (t) => `${t.getUTCFullYear()}-${String(t.getUTCMonth() + 1).padStart(2, "0")}-${String(t.getUTCDate()).padStart(2, "0")}`;

export function shiftDay(day, n) {
  const t = parse(day);
  t.setUTCDate(t.getUTCDate() + n);
  return iso(t);
}

// Today's week strip (Structured, day agenda): the Sunday to Saturday week that holds the chosen day, the chosen
// day selected, today marked wherever it falls, and the month line over it.
export function weekStrip(day, today) {
  const start = shiftDay(day, -parse(day).getUTCDay());
  const days = Array.from({ length: 7 }, (_, n) => {
    const date = shiftDay(start, n);
    const t = parse(date);
    return { date, weekday: WEEKDAYS[t.getUTCDay()], num: t.getUTCDate(), today: date === today, selected: date === day };
  });
  const a = parse(days[0].date);
  const b = parse(days[6].date);
  const month = a.getUTCMonth() === b.getUTCMonth()
    ? `${MONTHS[a.getUTCMonth()]} ${a.getUTCFullYear()}`
    : a.getUTCFullYear() === b.getUTCFullYear()
      ? `${MONTHS[a.getUTCMonth()]} to ${MONTHS[b.getUTCMonth()]} ${b.getUTCFullYear()}`
      : `${MONTHS[a.getUTCMonth()]} ${a.getUTCFullYear()} to ${MONTHS[b.getUTCMonth()]} ${b.getUTCFullYear()}`;
  return { month, days };
}

// The week as one group of the admin's pill tabs (TopTabs PillTabs): one tab per day, today named in its hint.
export function weekTabs(day, today) {
  const s = weekStrip(day, today);
  return [{ key: "week", label: s.month, tabs: s.days.map((d) => ({ key: d.date, label: `${d.weekday} ${d.num}`, ...(d.today ? { hint: "Today" } : {}) })) }];
}

// A page's own filter options ([key, label] pairs) as one group of pill tabs.
export function filterTabs(label, options) {
  return [{ key: "filter", label, tabs: options.map(([key, text]) => ({ key, label: text })) }];
}

// Figures as the admin's stat cards (Metric): the locale's thousands separator, "…" while loading, and "Not available"
// when a figure didn't load (shown at 13px faint, never a 32px figure, never 0). tone: warning or danger puts the dot
// before the label.
export function statCards(items) {
  return items.filter((i) => !i.hidden).map((i) => {
    const missing = !i.loading && (i.missing || i.value === null || i.value === undefined);
    const value = i.loading ? "…" : missing ? "Not available" : new Intl.NumberFormat("en-US").format(Number(i.value));
    return { key: i.key, label: i.label, value, note: i.loading ? "" : i.note ?? "", tone: i.tone ?? "" };
  });
}

// A status word as a DotText tone: the page's own tone where it has one, else the badge table (docs/DESIGN_SYSTEM.md
// "Badge tones"); neutral otherwise.
export function dotTone(word, tone) {
  const t = tone === undefined ? badgeTone(word) : tone;
  return ["success", "info", "warning", "danger"].includes(t) ? t : "neutral";
}
