// Operations, Health (owner, 20 Dec 2026; was Platform operations and the Automations Overview and Scheduler & n8n
// tabs, same reads and rules): the health banner and its numbers, the problems list, providers and alerts, failed work
// with Send again, incidents, scheduled jobs with Record intent, the queue with n8n's answer to each hand over, and
// n8n's own status. Reads need businesses.view; each change is checked by the database (Record intent:
// platform.configure; Send again: integrations.manage; incidents: support.manage) and shows only to who may make it.
import { useEffect, useRef, useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Label } from "@/components/ui/label";
import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group";
import { Icon } from "@/Icon";
import { callOwnerFunction } from "../../CreateBusinessWizard";
import { formatDateTime } from "../../ownerFormat";
import { formatInstant, viewerZone } from "../../lib/time";
import { EmptyValue, PERIODS, durationText, numText, pct, rpc, since, useLoad, words, whenText } from "../adminOps";
import { navigate } from "../../router";
import { answersByWorkflow, dispatchAnswer } from "../dispatchAnswer";
import { allJobs, jobLabel, jobState } from "../jobState";
import { useRefreshable } from "../loadState";
import { isCount, metric } from "../loadStatus";
import { healthSummary } from "./healthSummary.js";
import { AlertList, DataTable, ErrorNote, Facts, Filters, Metric, Muted, NotAvailable, Panel, Pill, ReasonDialog, Select } from "./kit.jsx";
import { FailedEventsPanel, HealthPanel, IncidentsPanel } from "./Monitoring.jsx";
import { TAP, may, opsPath } from "./opsWords.js";

const loadStatus = () => callOwnerFunction("platform_status");
// whether automations are switched off on purpose (n8n_dispatch_enabled), from the Automations overview read
const loadAutomation = () => callOwnerFunction("automation_overview");
const clock = (d) => (d ? formatInstant(d, viewerZone(), { style: "time", label: true }) : "");

// What this page actually checks. It is not a test of whether phone, voice, text or email providers are reachable.
const SCOPE = "Checks failed setups, owner invitations, integrations, urgent tickets and server settings. It doesn't test whether phone, text or email providers answer.";

// the error or stale line under the banner: a failed read is never shown as zero (UX-1)
function LoadNotice({ r, what }) {
  if (r.status === "failed") return <div data-load="failed"><ErrorNote error={`Could not load ${what}: ${r.error}`} onRetry={r.reload} /></div>;
  if (r.status === "stale") {
    return (
      <Alert role="status" data-load="stale"><Icon name="history" size="sm" /><AlertTitle>Showing {what} from {clock(r.lastOk)}</AlertTitle>
        <AlertDescription className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">The latest refresh failed ({r.error}); it may be out of date.
          <Button type="button" variant="outline" size="sm" className={TAP} onClick={r.reload} disabled={r.loading}>{r.loading ? "Trying again" : "Try again"}</Button></AlertDescription></Alert>
    );
  }
  return null;
}

export default function HealthTab({ me, refresh, onNavigate, onOpenBusiness }) {
  const r = useRefreshable(loadStatus);
  const automation = useRefreshable(loadAutomation);
  // each scheduled job's real and intended state (PLT-07)
  const jobs = useLoad(() => rpc("zella_admin_scheduler_health"), [refresh]);
  // opened from Go live's jobs tile (/operations#scheduled-jobs): scroll there once the jobs have loaded
  const scrolled = useRef(false);
  const loaded = !jobs.loading && r.status !== "loading";
  useEffect(() => {
    const hash = window.location.hash.slice(1);
    if (!loaded || scrolled.current || !hash) return;
    scrolled.current = true;
    document.getElementById(hash)?.scrollIntoView({ block: "start" });
  }, [loaded]);
  const h = r.data?.health;
  const summary = healthSummary(r, automation, jobs);
  const counts = h ? [h.failedSetups, h.failedInvites, h.brokenIntegrations, h.urgentTickets] : [];
  const problems = counts.length && counts.every(isCount) ? counts.reduce((a, b) => a + b, 0) : null;
  const rows = h ? [
    ["Failed setups", h.failedSetups, "Businesses", "Businesses whose setup is marked as failed"],
    ["Failed owner invitations", h.failedInvites, "Overview", "Invitation emails that couldn't be sent"],
    ["Integration problems", h.brokenIntegrations, "Integrations", "Connections in error or disconnected"],
    ["Urgent support tickets", h.urgentTickets, "Support", "Open tickets marked urgent"],
  ] : [];
  return (
    <div className="tw:flex tw:flex-col tw:gap-4" key={refresh}>
      <LoadNotice r={r} what="the health check" />
      {r.lastOk && <Muted data-load-updated>{r.status === "stale" ? "Last updated" : "Updated"} {clock(r.lastOk)}</Muted>}
      {summary && (
        <Alert variant={summary.tone === "ok" ? "default" : "destructive"} data-health={summary.state} role={summary.state === "clear" ? "status" : "alert"}>
          <Icon name={summary.tone === "ok" ? "check_circle" : "warning"} size="sm" />
          <AlertTitle>{summary.text}</AlertTitle>
          <AlertDescription>{SCOPE}{r.data?.checkedAt ? ` Checked ${formatDateTime(r.data.checkedAt)}${r.status === "stale" ? " (earlier result)" : ""}.` : ""}</AlertDescription>
        </Alert>
      )}
      <div className="tw:grid tw:grid-cols-2 tw:gap-3 tw:lg:grid-cols-4">
        <Metric label="Businesses" value={String(metric(h?.businesses, r))} note={`${metric(h?.activeIndustries, r)} industries active`} />
        <Metric label="Calls, last 24 hours" value={String(metric(h?.callsLast24h, r))} note="Across all businesses" />
        <Metric label="Admin actions, last 24 hours" value={String(metric(h?.auditLast24h, r))} note="From the audit log" />
        <Metric label="Open problems" value={String(metric(problems, r))} note="See below" tone={problems ? "danger" : null} />
      </div>
      <Panel title="Problems" description="Things that block businesses or need a person.">
        <ul className="tw:m-0 tw:list-none tw:p-0">
          {rows.map(([title, count, page, detail]) => (
            <li key={title} className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2 tw:border-b tw:border-border tw:py-2 tw:last:border-b-0">
              <div><div className="tw:font-medium">{title}</div><div className="tw:text-sm tw:text-muted-foreground">{detail}</div></div>
              <span className="tw:flex tw:items-center tw:gap-2">
                {/* a count the answer didn't include is unknown, not "None" */}
                <Pill tone={!isCount(count) ? "neutral" : count ? "danger" : "success"}>{!isCount(count) ? "Unknown" : count ? String(count) : "None found"}</Pill>
                {isCount(count) && count > 0 && <Button type="button" variant="outline" size="sm" className={TAP} onClick={() => onNavigate(page)}>Review</Button>}
              </span>
            </li>
          ))}
          {!rows.length && <li><Muted>{r.status === "loading" ? "Checking" : "Not checked: the health check didn't return results."}</Muted></li>}
        </ul>
      </Panel>
      <div className="tw:grid tw:gap-4 tw:lg:grid-cols-2">
        <HealthPanel />
        <FailedEventsPanel onOpenBusiness={onOpenBusiness} canRetry={may(me, "integrations.manage")} />
      </div>
      <IncidentsPanel canAct={may(me, "support.manage")} />
      <AutomationSummary health={jobs} />
      <ScheduledJobs health={jobs} canRecord={may(me, "platform.configure")} />
      <Workers health={jobs} />
    </div>
  );
}

// ---------------------------------------------------------------- scheduled jobs
// A recorded reason in plain words: the default go live note reads "Off until you go live".
const plainIntent = (text) => (/^deliberately off until go live\.?$/i.test(String(text).trim()) ? "Off until you go live" : text);

export function ScheduledJobs({ health, canRecord = false }) {
  const [editing, setEditing] = useState(null);
  const s = health.data;
  const rows = allJobs(s);
  const mismatches = s?.intent_mismatches ?? 0;
  return (
    <Panel id="scheduled-jobs" title="Scheduled jobs" description="Timed jobs inside the database, and whether each one is in the state it should be. Recording what a job should be never switches it.">
      <ErrorNote error={health.error} onRetry={health.reload} />
      {mismatches > 0 && (
        <Alert variant="destructive" role="status" data-intent-mismatches={mismatches}><Icon name="warning" size="sm" />
          <AlertDescription><b>{mismatches} {mismatches === 1 ? "job is" : "jobs are"} not as intended.</b> {mismatches === 1 ? "Its state differs" : "Their state differs"} from the one recorded for {mismatches === 1 ? "it" : "them"}.</AlertDescription></Alert>
      )}
      <DataTable error={health.error} loading={health.loading} rows={rows} rowKey={(j) => j.name} empty="No Zella Voice jobs found."
        columns={[
          ["Job", (j) => <span data-job={j.name}><span className="tw:block tw:font-medium">{jobLabel(j.name)}</span>{j.drives && <span className="tw:block tw:text-xs tw:text-muted-foreground">{j.drives}</span>}</span>],
          ["State", (j) => { const st = jobState(s, j.name); return <Pill tone={st.on ? "success" : "neutral"}>{st.label}</Pill>; }],
          ["Intended", (j) => {
            const st = jobState(s, j.name);
            return <span data-intent={j.intended ?? "none"} className="tw:text-sm">{st.intent ? plainIntent(st.intent) : <span className="tw:text-muted-foreground">Not recorded</span>}{st.mismatch && <span className="tw:mt-1 tw:block"><Pill tone="warning">Not as intended</Pill></span>}</span>;
          }],
          ["Last run", (j) => (j.last_run ? <span className="tw:text-sm"><Pill tone={j.last_run.status === "succeeded" ? "success" : "danger"}>{words(j.last_run.status)}</Pill> <span className="tw:text-muted-foreground">{whenText(j.last_run.at)}</span></span> : <span className="tw:text-muted-foreground">Never</span>)],
          ["Failures, 24 hours", (j) => (j.failures_24h ? <Pill tone="danger">{String(j.failures_24h)}</Pill> : j.exists ? "0" : <EmptyValue label="No job" />), "num"],
          ...(canRecord ? [["Change", (j) => <Button type="button" variant="outline" size="sm" className={TAP} onClick={() => setEditing(j)} aria-label={`Record intent for ${jobLabel(j.name)}`}>Record intent</Button>]] : []),
        ]} />
      <Muted>You switch jobs on when you go live. Nothing on this page starts sending to customers.</Muted>
      {editing && <IntentDialog job={editing} onClose={() => setEditing(null)} onSaved={health.reload} />}
    </Panel>
  );
}

function IntentDialog({ job, onClose, onSaved }) {
  const [intended, setIntended] = useState(job.intended === "on" ? "on" : "off");
  return (
    <ReasonDialog title={`Intended state: ${jobLabel(job.name)}`} confirmLabel="Record" onClose={onClose}
      onConfirm={async (reason) => { await rpc("zella_admin_job_intent_save", { p_job: job.name, p_intended: intended, p_reason: reason }); onSaved(); }}>
      <p className="tw:m-0">This records what the job should be, with your reason, in the audit log. It doesn't switch the job on or off.</p>
      <RadioGroup value={intended} onValueChange={setIntended} className="tw:flex tw:gap-4" aria-label="Should be">
        <Label className={`${TAP} tw:flex tw:items-center tw:gap-2 tw:font-normal`}><RadioGroupItem value="off" /> Off</Label>
        <Label className={`${TAP} tw:flex tw:items-center tw:gap-2 tw:font-normal`}><RadioGroupItem value="on" /> On</Label>
      </RadioGroup>
    </ReasonDialog>
  );
}

// ---------------------------------------------------------------- background workers
const RUN = { success: ["success", "Succeeded"], error: ["danger", "Failed"], crashed: ["danger", "Failed"], running: ["warning", "Running"], waiting: ["warning", "Waiting"], canceled: ["neutral", "Canceled"] };

function Workers({ health }) {
  // n8n's answer per workflow (OPS-17); until its database update is applied the column reads Not available
  const answers = useLoad(() => rpc("zella_admin_dispatch_responses"), []);
  const n8n = useLoad(() => callOwnerFunction("n8n_status"), []);
  const byWorkflow = answersByWorkflow(answers.data);
  const s = health.data;
  const st = n8n.data;
  return (
    <>
      {s && (
        <Panel id="queue" title="The queue" description="Work waiting for n8n, the automation workers, and how n8n answered the last hand over of each workflow.">
          {!s.jobs?.some((j) => j.active && j.name === "zella_dispatch") && (
            <Muted>The dispatcher job is off, so due reminders and follow ups wait in the queue and nothing is handed to n8n. That's expected before go live.</Muted>
          )}
          <div className="tw:grid tw:grid-cols-2 tw:gap-3 tw:lg:grid-cols-5">
            <Metric label="Reminders late 15 min or more" value={numText(s.overdue?.reminders)} tone={s.overdue?.reminders ? "warning" : null} />
            <Metric label="Follow ups late 15 min or more" value={numText(s.overdue?.followups)} tone={s.overdue?.followups ? "warning" : null} />
            <Metric label="Events waiting 15 min or more" value={numText(s.overdue?.events)} tone={s.overdue?.events ? "warning" : null} />
            <Metric label="Failed runs, 24 hours" value={numText(s.failed_24h?.workflows)} tone={s.failed_24h?.workflows ? "danger" : null} />
            <Metric label="Failed events, 24 hours" value={numText(s.failed_24h?.events)} tone={s.failed_24h?.events ? "danger" : null} />
          </div>
          <DataTable error={health.error} rows={s.dispatch} rowKey={(d) => d.workflow} empty="Nothing has been handed to n8n yet."
            columns={[["Workflow", (d) => words(d.workflow)], ["Last handed over", (d) => whenText(d.last_triggered_at)], ["Waiting then", (d) => numText(d.waiting), "num"],
              ["n8n's answer", (d) => { const a = dispatchAnswer(byWorkflow.get(d.workflow));
                return a ? <span data-answer={a.kind}><Pill tone={a.tone}>{a.label}</Pill>{byWorkflow.get(d.workflow)?.answered_at ? <span className="tw:text-xs tw:text-muted-foreground"> {whenText(byWorkflow.get(d.workflow).answered_at)}</span> : ""}</span> : <span className="tw:text-muted-foreground">{answers.loading ? "…" : "Not available"}</span>; }],
              ["Total", (d) => numText(d.total), "num"], ["Attention", (d) => (d.stuck ? <Pill tone="warning">Looks stuck</Pill> : null)]]} />
        </Panel>
      )}
      {/* n8n's own view of each workflow (AUTO-N8N-STATUS), read on the server with a key that never reaches the browser */}
      <Panel title="n8n's own status" description="Whether each workflow is active in n8n, the automation workers, and how its last run went."
        action={st && !st.configured ? <Pill tone="neutral">Not connected yet</Pill> : st && !st.ok ? <Pill tone="danger">Not read</Pill> : null}>
        <ErrorNote error={n8n.error} onRetry={n8n.reload} />
        {n8n.loading && !st ? <Muted role="status">Loading</Muted>
          : st && !st.configured ? <Muted data-n8n-status="not_connected">Reading this needs n8n's key and address, set by a Zella Voice owner as server secrets. Until then nothing is read from n8n.</Muted>
            : st && !st.ok ? <p role="alert" data-n8n-status="error" className="tw:m-0 tw:text-sm tw:text-[var(--zella-danger)]">{st.error}. Nothing here is confirmed.</p>
              : st && (
                <div data-n8n-status="ok" className="tw:flex tw:flex-col tw:gap-2">
                  <Muted>Read from n8n {whenText(st.checkedAt)}. {st.workflows.filter((w) => w.active).length} of {st.workflows.length} workflows active.</Muted>
                  {st.complete === false && <Muted role="status">n8n has more workflows than one read covers; only the first pages are listed here.</Muted>}
                  <DataTable rows={st.workflows} rowKey={(w) => w.id} empty="n8n has no Zella Voice workflows."
                    columns={[["Workflow", (w) => w.name], ["In n8n", (w) => <Pill tone={w.active ? "success" : "warning"}>{w.active ? "Active" : "Inactive"}</Pill>],
                      ["Last run", (w) => { if (!w.lastExecution) return <span className="tw:text-muted-foreground">No run in n8n's history</span>; const [tone, label] = RUN[w.lastExecution.status] ?? ["neutral", "Unknown"];
                        return <span><Pill tone={tone}>{label}</Pill> <span className="tw:text-xs tw:text-muted-foreground">{whenText(w.lastExecution.stoppedAt ?? w.lastExecution.startedAt)}</span></span>; }]]} />
                </div>
              )}
      </Panel>
    </>
  );
}

// ---------------------------------------------------------------- automations at a glance (was the Automations Overview)
function AutomationSummary({ health }) {
  const [days, setDays] = useState(30);
  const data = useLoad(() => rpc("zella_admin_automation_overview", { p_from: since(days), p_to: null }), [days]);
  const o = data.data;
  const h = health.data && !health.data.missing ? health.data : null;
  const alerts = h ? [
    ...(h.alerts ?? []),
    ...(h.overdue?.reminders ? [{ severity: "warning", title: "Reminders overdue", detail: `${h.overdue.reminders} reminders are more than 15 minutes late.`, link: "queue" }] : []),
    ...(h.overdue?.followups ? [{ severity: "warning", title: "Follow ups overdue", detail: `${h.overdue.followups} follow ups are more than 15 minutes late.`, link: "queue" }] : []),
    ...(h.overdue?.events ? [{ severity: "warning", title: "Events not picked up", detail: `${h.overdue.events} events have waited more than 15 minutes.`, link: "queue" }] : []),
    ...(h.failed_24h?.workflows ? [{ severity: "warning", title: "Failed runs in 24 hours", detail: `${h.failed_24h.workflows} workflow runs failed.`, link: "failed" }] : []),
    ...(h.dispatch ?? []).filter((d) => d.stuck).map((d) => ({ severity: "warning", title: `${words(d.workflow)} looks stuck`, detail: "The same work has been waiting for 12 dispatches in a row.", link: "queue" })),
    ...(h.jobs ?? []).filter((j) => j.active && j.failures_24h).map((j) => ({ severity: "urgent", title: `${jobLabel(j.name)} is failing`, detail: `${j.failures_24h} failures in 24 hours. ${j.last_run?.message ?? ""}`, link: "scheduled-jobs" })),
  ] : null;
  const open = (a) => (a.link === "failed" ? navigate(opsPath("automations", "failed")) : document.getElementById(a.link)?.scrollIntoView({ behavior: "smooth", block: "start" }));
  const jobsOn = h?.jobs?.filter((j) => j.active).length ?? 0;
  return (
    <Panel title="Automations at a glance" description="Reminders, follow ups and other automations for every business, and what needs attention."
      action={<Filters><Select label="Period" value={String(days)} any={null} onChange={(v) => setDays(Number(v))} options={PERIODS.map(([d, l]) => [String(d), l])} /></Filters>}>
      <ErrorNote error={data.error} onRetry={data.reload} />
      {h && !h.jobs?.some((j) => j.active && j.name === "zella_dispatch") && (
        <NotAvailable title="The scheduler isn't running">The dispatcher job is off, so due reminders and follow ups wait in the queue and nothing is handed to n8n, the automation workers. That's expected before go live.</NotAvailable>
      )}
      {o && (
        <div className="tw:grid tw:grid-cols-2 tw:gap-3 tw:lg:grid-cols-4">
          <Metric label="Automations" value={numText(o.automations?.total)} note={`${numText(o.automations?.active)} active, ${numText(o.automations?.paused)} paused, ${numText(o.automations?.disabled)} archived`} />
          <Metric label="Workflow runs succeeded" value={numText(o.workflows?.succeeded)} note={o.workflows && o.success_rate == null ? "No finished runs yet" : `Success rate ${pct(o.success_rate)}`} />
          <Metric label="Workflow runs failed" value={numText(o.workflows?.failed)} tone={o.workflows?.failed ? "danger" : null} />
          <Metric label="Running now" value={numText((o.workflows?.running ?? 0) + (o.runs?.running ?? 0))} />
          <Metric label="Average run time" value={o.workflows && o.workflows.avg_seconds == null ? "No finished runs yet" : durationText(o.workflows?.avg_seconds)} />
          <Metric label="Need a person" value={numText(o.workflows?.needs_manual)} tone={o.workflows?.needs_manual ? "warning" : null} />
          <Metric label="Waiting in queue" value={numText((o.waiting?.followups ?? 0) + (o.waiting?.reminders ?? 0) + (o.waiting?.events ?? 0))} note={`${numText(o.waiting?.reminders)} reminders, ${numText(o.waiting?.followups)} follow ups, ${numText(o.waiting?.events)} events`} />
          <Metric label="Unresolved dead letters" value={numText(o.dead_letters_open)} tone={o.dead_letters_open ? "warning" : null} />
        </div>
      )}
      {o?.latest_failure && (
        <NotAvailable title={`Latest failure: ${words(o.latest_failure.workflow)}, ${whenText(o.latest_failure.at)}`}>{o.latest_failure.error ?? "No error message recorded."}</NotAvailable>
      )}
      <div className="tw:grid tw:gap-4 tw:lg:grid-cols-2">
        <div className="tw:flex tw:flex-col tw:gap-2"><h3 className="tw:m-0 tw:text-sm tw:font-semibold">Needs attention</h3>
          <ErrorNote error={health.error} onRetry={health.reload} /><AlertList error={health.error} alerts={alerts} onOpen={open} /></div>
        <div className="tw:flex tw:flex-col tw:gap-2"><h3 className="tw:m-0 tw:text-sm tw:font-semibold">Scheduler</h3>
          {h && <Facts rows={[["Scheduled jobs on", `${jobsOn} of ${h.jobs?.length ?? 0}`], ["Dispatcher switch", h.dispatch_switch ? "On" : "Off"],
            ["n8n address", h.n8n_address_set ? "Set" : "Not set"], ["n8n secret stored", h.n8n_secret_stored ? "Yes" : "No"]]} />}</div>
      </div>
    </Panel>
  );
}
