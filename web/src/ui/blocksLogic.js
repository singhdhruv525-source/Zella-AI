// The logic behind the CRM building blocks (redesign phase 1). A figure is only ever shown as the server gave it: a
// figure that didn't load is a small note, never 0 or a big "Not available"; a trend only when there is an earlier
// figure to compare with (no invented trends).

export function tileState({ value, previous, loaded, error, upIsGood = true } = {}) {
  if (!loaded) return error ? { kind: "missing", text: "Didn't load", trend: null } : { kind: "loading", text: "", trend: null };
  if (value === null || value === undefined) return { kind: "missing", text: "Didn't load", trend: null };
  const n = Number(value);
  const text = new Intl.NumberFormat("en-US").format(n);
  const base = { kind: n === 0 ? "zero" : "value", value: n, text, trend: null };
  if (previous === null || previous === undefined) return base;
  const trend = n > previous ? "up" : n < previous ? "down" : "flat";
  // Today's words (BusinessToday.jsx): "Up 12% vs last week"; colour by what is good for this figure (CRM polish)
  const change = trend === "flat" ? "Same as last period"
    : previous === 0 ? `Up from 0 last period`
      : `${trend === "up" ? "Up" : "Down"} ${Math.round(Math.abs((n - previous) / previous) * 100)}% vs last period`;
  const tone = trend === "flat" ? "" : (trend === "up") === upIsGood ? "up" : "down";
  return { ...base, trend, change, tone };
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
