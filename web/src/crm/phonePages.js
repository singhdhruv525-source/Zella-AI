// Phone pages (redesign, 9 Dec 2026; docs/superpowers/specs/2026-12-09-crm-phone-design.md). Pure helpers, unit
// tested in tests/crmPhonePages.test.mjs. Dates are calendar dates ("YYYY-MM-DD") worked out in UTC, so the strip
// never drifts with the viewer's time zone.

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

// Today's number cards as one compact row (Apple Stocks): the order kept, a figure that didn't load says so in a
// small note (never 0, never a big "Not available"), a zero is a real figure.
export function kpiRow(items) {
  return items.filter((i) => !i.hidden).map((i) => {
    const state = i.loading ? "loading" : i.missing || i.value === null || i.value === undefined ? "missing" : "value";
    return { key: i.key, label: i.label, state, value: state === "value" ? i.value : null, note: state === "missing" ? i.note ?? "Didn't load" : "" };
  });
}

// One row of filter pills (Fresha) from the page's own filter options ([key, label] pairs): exactly one selected.
export function filterPills(options, value) {
  const chosen = options.some(([key]) => key === value) ? value : options[0]?.[0];
  return options.map(([key, label]) => ({ key, label, selected: key === chosen }));
}
