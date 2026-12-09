// The logic behind the CRM building blocks (redesign phase 1). A figure is only ever shown as the server gave it: a
// figure that didn't load is a small note, never 0 or a big "Not available"; a trend only when there is an earlier
// figure to compare with (no invented trends).

export function tileState({ value, previous, loaded, error } = {}) {
  if (!loaded) return error ? { kind: "missing", text: "Didn't load", trend: null } : { kind: "loading", text: "", trend: null };
  if (value === null || value === undefined) return { kind: "missing", text: "Didn't load", trend: null };
  const n = Number(value);
  const text = new Intl.NumberFormat("en-US").format(n);
  const trend = previous === null || previous === undefined ? null : n > previous ? "up" : n < previous ? "down" : "flat";
  return { kind: n === 0 ? "zero" : "value", text, trend };
}

const TONES = [
  [/^(live|online|on call)$/i, "live"],
  [/fail|overdue|refused|canceled|blocked|missed|error/i, "danger"],
  [/paused|waiting|pending|due|needs|expir/i, "warning"],
  [/confirmed|done|paid|completed|answered|active|connected|booked|sent/i, "success"],
];

export function badgeTone(status) {
  const s = String(status ?? "");
  for (const [re, tone] of TONES) if (re.test(s)) return tone;
  return "neutral";
}
