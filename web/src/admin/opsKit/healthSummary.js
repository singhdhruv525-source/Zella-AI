// Operations, Health: the banner's verdict (was on Platform operations). Pure: web/tests/operationsKit.test.mjs.
import { isCount } from "../loadStatus.js";

// The banner: issues, incomplete, failed or nothing found, always scoped to the checks that ran.
// jobs: the scheduler health reader (useLoad); a failed or missing answer keeps the banner from saying "clear".
export function healthSummary(r, automation, jobs) {
  // every check waits for its answer: the automation read too, so a slow one never lets it say clear
  if (r.status === "loading" || automation?.status === "loading" || (jobs?.loading && !jobs.data)) return null;
  if (r.status === "failed") return { tone: "warn", state: "failed", text: "Health check failed: no results, so nothing here is confirmed healthy." };
  const h = r.data?.health ?? {};
  const counts = [h.failedSetups, h.failedInvites, h.brokenIntegrations, h.urgentTickets];
  const complete = counts.every(isCount) && Array.isArray(r.data?.configuration);
  const problems = counts.filter(isCount).reduce((a, b) => a + b, 0);
  // a configuration answer that isn't a list counts nothing here; `complete` above already says it is missing
  const missing = (Array.isArray(r.data?.configuration) ? r.data.configuration : []).filter((c) => c?.required && !c.set).length;
  // the scheduler's own findings count too: failed workflows and events in 24 hours and its open alerts
  const sj = jobs && !jobs.error && jobs.data && !jobs.data.missing ? jobs.data : null;
  const scheduler = sj ? [sj.failed_24h?.workflows, sj.failed_24h?.events, Array.isArray(sj.alerts) ? sj.alerts.length : 0].filter(isCount).reduce((a, b) => a + b, 0) : 0;
  const issues = problems + missing + scheduler;
  const notes = [missing ? `${missing} required ${missing === 1 ? "setting" : "settings"} missing` : "", scheduler ? `${scheduler} from the scheduler` : ""].filter(Boolean).join(", ");
  if (issues) return { tone: "warn", state: "issues", text: `${issues} ${issues === 1 ? "issue" : "issues"} found${notes ? ` (${notes})` : ""}` };
  // the scheduler's answer counts as read only with all of its counts (no reader passed is no answer)
  const jobsRead = Boolean(sj) && !jobs.loading && isCount(sj.failed_24h?.workflows) && isCount(sj.failed_24h?.events) && Array.isArray(sj.alerts);
  // an out of date health read (stale) is never a confirmation either
  if (!complete || r.status !== "ok" || automation?.status !== "ok" || !jobsRead) return { tone: "warn", state: "incomplete", text: "Checks incomplete: no issues in the checks that ran, but some results are missing." };
  return { tone: "ok", state: "clear", text: "No issues found in the checks below" };
}
