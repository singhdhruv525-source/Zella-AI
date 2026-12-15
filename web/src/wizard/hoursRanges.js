// Opening hours with breaks (owner, 14 Dec 2026). business_hours holds several ranges a day and the AI receptionist's
// instructions list each one (zella_brain_prompt_base). A day in the setup is its first range (open, close) plus any
// later ranges (extra), so older drafts without extra still read as one range.

const hm = (t) => String(t ?? "").slice(0, 5);

// One weekday's saved business_hours rows, as the setup holds the day.
export function dayFromRows(rows) {
  const sorted = [...(rows ?? [])].sort((a, b) => hm(a.opens).localeCompare(hm(b.opens)));
  if (!sorted.length) return { closed: true, open: "", close: "", extra: [] };
  const [first, ...rest] = sorted;
  return { closed: false, open: hm(first.opens), close: hm(first.closes), extra: rest.map((r) => ({ open: hm(r.opens), close: hm(r.closes) })) };
}

// A day's ranges in order; none when closed.
export function dayRanges(h) {
  if (!h || h.closed) return [];
  return [{ open: h.open ?? "", close: h.close ?? "" }, ...(h.extra ?? [])];
}

// What's wrong with a day, in words ("" when nothing is).
export const MISSING_TIMES = "Enter both the opening and the closing time.";

export function dayProblem(h) {
  const ranges = dayRanges(h);
  for (const r of ranges) {
    if (!r.open || !r.close) return MISSING_TIMES;
    if (r.close <= r.open) return "The closing time must be after the opening time.";
  }
  for (let i = 1; i < ranges.length; i++) {
    if (ranges[i].open < ranges[i - 1].close) return "The hours overlap. Each range must start after the one before it ends.";
  }
  return "";
}

// "13:30" as "1:30 PM" (US time, BRD-3).
export function timeLabel(t) {
  const m = /^(\d{2}):(\d{2})/.exec(String(t ?? ""));
  if (!m) return "";
  const h = Number(m[1]);
  return `${h % 12 === 0 ? 12 : h % 12}:${m[2]} ${h < 12 ? "AM" : "PM"}`;
}
