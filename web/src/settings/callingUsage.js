// How calls are counted, in words, from the database's own rule (zella_usage_policy: the rule calls are charged by,
// sql/zella_usage_as_charged.sql), and what a usage row says.
export function roundingWords(p) {
  if (!p?.increment_seconds) return "";
  if (p.increment_seconds === 60 && p.rounding === "up") return "Whole minutes, rounded up";
  return `${p.increment_seconds === 1 ? "To the second" : `In steps of ${p.increment_seconds} seconds`}${p.rounding ? `, ${String(p.rounding).replace(/_/g, " ")}` : ""}`;
}
export const notCountedWords = (p) => `${p?.ignore_under_seconds ? `Calls shorter than ${p.ignore_under_seconds} seconds, spam` : "Spam"}, and calls that failed on our side`;
// how a business's calls are counted; its balance is named only when it has a plan with one
export const countingLine = (s) => (s?.counting
  ? `${roundingWords(s.counting)}${s.allowance?.configured ? ", as your balance does" : ""}. Not counted: ${notCountedWords(s.counting).replace(/^./, (c) => c.toLowerCase())}.` : "");
// 0 minutes: nothing was taken from the balance for this call, so it never says Counted
export function rowStatus(x) {
  if (x?.reconciliation === "adjusted") return { tone: "info", text: "Corrected" };
  return Number(x?.minutes) === 0 ? { tone: "", text: "Not counted" } : { tone: "success", text: "Counted" };
}
