// The share of calls the AI receptionists handled, as a whole percent, or null when it can't be said (a count is
// unknown, or there were no calls). Calls and AI calls are separate reads, so an AI call that lands between them can
// put AI calls above calls; the share is then 100, never more. Pure.
export function aiSharePct(calls, aiCalls) {
  if (typeof calls !== "number" || typeof aiCalls !== "number" || !(calls > 0)) return null;
  return Math.min(100, Math.round((100 * aiCalls) / calls));
}
