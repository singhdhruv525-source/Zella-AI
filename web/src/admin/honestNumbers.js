// Honest numbers on the admin (ADMIN_GAPS #10; NN-11, UX-1). Pure: web/tests/honestNumbers.test.mjs.

// The Voice page's answer rate: shown only when the server gives one (sql/zella_honest_numbers.sql gives none until
// an inbound call has completed); otherwise the reason, never 100%.
const RATE_REASON = { not_enough_calls: "Not enough calls for an answer rate", no_calls: "No calls yet" };
export function answerRateNote(o, pct = (v) => `${v}%`) {
  if (o?.answer_rate != null) return `Answer rate ${pct(o.answer_rate)}`;
  return RATE_REASON[o?.answer_rate_reason] ?? "No answer rate yet";
}

// "Sent": messages the provider accepted (sent or delivered), from zella_admin_messaging_overview's sms.sent and
// email.accepted; never outbound, which counts failed and blocked rows too. null when the server gave neither.
export function sentCount(channel) {
  const v = channel?.sent ?? channel?.accepted;
  return typeof v === "number" ? v : null;
}

// Missing routing with nothing missing: say how many receptionists were checked, so none is never "every".
export function routingEmptyWords(data) {
  const n = Number(data?.receptionists);
  if (data?.receptionists == null || !Number.isFinite(n)) return "None missing. Checking how many receptionists exist needs the latest Zella Voice update.";
  if (n === 0) return "No business has an AI receptionist yet.";
  if (n === 1) return "The 1 AI receptionist has a transfer and a fallback number.";
  return `All ${n} AI receptionists have a transfer and a fallback number.`;
}

// The bell: the server's exact count (a count query), falling back to what the list shows only when it couldn't count.
export function bellCount(result, fallback) {
  return !result?.error && typeof result?.count === "number" ? result.count : fallback;
}

// The bell when the exact count may be missing: the server's count when it gave one; otherwise what the list shows,
// which is every open alert only when the list wasn't full. A full list without a count is a lower bound ("40+"),
// never shown as the exact total.
export function alertTotal(result, shown, listFull) {
  if (!result?.error && typeof result?.count === "number") return { value: result.count, atLeast: false };
  return { value: shown, atLeast: Boolean(listFull) };
}

// The bell's badge and the tab's label from alertTotal: "3", "9+", "3+" for a lower bound, "?" when the lower bound is 0
// (a full list with no loud alerts: older ones may exist), "" when there is exactly nothing.
export function countBadge(total) {
  const value = Number(total?.value) || 0;
  if (total?.atLeast && value === 0) return "?";
  if (value === 0) return "";
  if (value > 9) return "9+";
  return total?.atLeast ? `${value}+` : String(value);
}

// The bell's panel. The list shows as soon as it arrives (the counts never hold it back). An empty list is "calm" only
// when all three counts (all, loud, urgent) came back exactly zero: a count above zero beside an empty list means an
// alert opened between the reads ("updating", and the bell reads again); counts still on their way are "checking";
// a count that failed can't confirm zero ("uncounted"). "failed" when the list couldn't be read and none is shown.
export function bellPanelState({ loaded, loadFailed, shown, counts }) {
  if (shown > 0) return "list";
  if (loadFailed) return "failed";
  if (!loaded) return "loading";
  const results = [counts?.all, counts?.loud, counts?.urgent];
  const exact = (r) => r && !r.error && typeof r.count === "number";
  if (results.some((r) => exact(r) && r.count > 0)) return "updating";
  if (results.every((r) => exact(r) && r.count === 0)) return "calm";
  if (!counts) return "checking";
  return "uncounted";
}

// How many open alerts the database keeps from this admin, from what zella_admin_alerts_left_out answered (sql/zella_ticket_subjects.sql: an alert from
// before it may hold what a support ticket says, which needs Support access). A database without the function yet, a refusal, a read that failed or anything
// but a whole number above zero is none: said quietly, never as an error, because without the function no alert is kept from anybody.
export function bellLeftOut(result) {
  return result && !result.error && Number.isInteger(result.data) && result.data > 0 ? result.data : 0;
}

// The panel once that count is known. "calm" is said only when this refresh's answer has come and nothing is left out: while it is on its way (null) the
// bell is still "checking", and with an alert left out it is "left_out" (the bell then says how many and why), never "All systems calm".
export function bellPanelLeftOut(panel, leftOut) {
  if (panel !== "calm") return panel;
  if (leftOut === null || leftOut === undefined) return "checking";
  return leftOut > 0 ? "left_out" : "calm";
}

// The bell's re-reads after "updating": at most `max` in a row. Only a load that agrees (the list, or calm) resets the
// count, and the 30 second refresh does too (AdminAlertsBell). "checking", which every re-read passes through while its
// counts are on their way, keeps the count, as do "uncounted", "loading" and "failed".
export function bellRetry(panel, tries, max = 3) {
  if (panel === "updating") return tries >= max ? { tries, reload: false } : { tries: tries + 1, reload: true };
  if (panel === "list" || panel === "calm") return { tries: 0, reload: false };
  return { tries, reload: false };
}
