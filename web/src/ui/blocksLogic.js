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

// docs/DESIGN_SYSTEM.md "Badge tones": a word always shows; the tone backs it up. Anything not listed is neutral ("").
const TONES = [
  [/^(live|active|ready|healthy)$/i, "success"],
  [/^(trial|in progress|scheduled)$/i, "info"],
  [/^(draft|not yet|pending|paused)\b/i, "warning"],
  [/^(failed|suspended|urgent)$/i, "danger"],
];

export function badgeTone(status) {
  const s = String(status ?? "").trim();
  for (const [re, tone] of TONES) if (re.test(s)) return tone;
  return "";
}
