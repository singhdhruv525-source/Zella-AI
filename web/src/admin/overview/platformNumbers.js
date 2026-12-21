// The platform numbers on Overview, in words. Pure: tested in web/tests/settingsKit.test.mjs.
const MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];

// "2026-12" as "Dec 2026"; anything else as it came.
export function monthLabel(ym) {
  const m = /^(\d{4})-(\d{2})$/.exec(String(ym ?? ""));
  if (!m || Number(m[2]) < 1 || Number(m[2]) > 12) return String(ym ?? "");
  return `${MONTHS[Number(m[2]) - 1]} ${m[1]}`;
}

const n = (v) => (typeof v === "number" && Number.isFinite(v) ? v.toLocaleString("en-US") : "Not available");

// data_quality and analytics_overview as [label, value] rows.
export function qualityRows(q, a) {
  const rows = [
    ["Possible duplicate customers to review", n(q?.duplicatesOpen)],
    ["Team members without a business", n(q?.membersWithoutBusiness)],
    ["Payment events not matched to a business", n(q?.billingEventsUnmatched)],
    ["Businesses in setup for over 7 days", n(q?.onboardingStalled)],
    ["Usage records without a subscription", n(q?.usageWithoutSubscription)],
  ];
  if (a?.integrations) rows.push(["Integrations failing", `${n(a.integrations.failing)} of ${n(a.integrations.total)}`]);
  return rows;
}
