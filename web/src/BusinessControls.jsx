import { useEffect, useMemo, useState } from "react";
import { supabase } from "./supabase";
import { Icon, Pill } from "./BusinessUI";
import { Empty, Notice, PageHead, Segment, explain, loadPeople, orThrow, useLoad } from "./BusinessShared";
import { RUN_LABEL, RUN_TONE, RunsPanel, describe } from "./BusinessAutomationRuns";
import { formatDay, formatTime, timeAgo } from "./businessTime";
import { useRoster } from "./BusinessLeads";
import { AUTOMATION_OPTIONS, REMINDER_LIMIT_HINT, reminderChip, toggleReminderTime } from "./automationOptions";
import { OwnRuleButton } from "./BusinessOwnRule";
import { CATALOG, NOTIFY_OPTIONS, isPreferred, orderTypes } from "./automationCatalog";
import { receptionistName } from "./receptionistName";

const MANAGERS = ["owner", "admin", "manager"];
export const canControl = (workspace) => MANAGERS.includes(workspace.role);   // tries a failed run again
const canChange = (workspace) => ["owner", "admin"].includes(workspace.role);   // switches and options (ARCHITECTURE §27)

function Switch({ on, onChange, label, disabled }) {
  return (
    <button type="button" role="switch" aria-checked={on} aria-label={label} disabled={disabled}
      className={`ba-switch ${on ? "on" : ""}`} onClick={() => onChange(!on)}>
      <span />
    </button>
  );
}

const sameConfig = (a, b) => JSON.stringify(a ?? {}) === JSON.stringify(b ?? {});

// An automation saved with "AI call" before that channel was withdrawn: nothing is sent for it until the owner chooses
// (sql/zella_channel_review.sql). Text or email needs the owner to confirm customers agreed to it.
function ChannelReview({ row, canDecide, onNotice, onChanged }) {
  const [review, setReview] = useState(null);
  const [agreed, setAgreed] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  useEffect(() => {
    let live = true;
    supabase.from("automation_channel_reviews").select("requested_channel, created_at").eq("automation_id", row.id).eq("status", "needs_review").maybeSingle()
      .then(({ data }) => { if (live) setReview(data ?? null); });
    return () => { live = false; };
  }, [row.id, row.trigger_config, row.status]);
  if (!review) return null;
  const choices = row.trigger_type === "waitlist_offer" ? [["sms", "Send by text"]] : [["sms", "Send by text"], ["email", "Send by email"]];
  async function decide(choice) {
    setBusy(true); setError("");
    const { error: failure } = await supabase.rpc("zella_resolve_channel_review", { p_automation_id: row.id, p_choice: choice, p_consent_confirmed: choice !== "off" && agreed });
    setBusy(false);
    if (failure) return setError(/CONSENT_NOT_CONFIRMED/.test(failure.message ?? "") ? "Tick the box first: customers must have agreed to be contacted this way." : explain(failure));
    onNotice?.(choice === "off" ? `${row.name} is off.` : `${row.name} will be sent by ${choice === "sms" ? "text" : "email"}.`);
    setReview(null); onChanged();
  }
  return (
    <div className="ba-auto-review" role="alert">
      <strong><Icon name="pause_circle" size="sm" /> Nothing is being sent for this</strong>
      <p>It was set to {review.requested_channel === "sms_and_call" ? "text and AI call" : "AI call"}, which isn't available yet. Zella Voice didn't switch it to text
        for you, because your customers may only have agreed to calls. Choose how it should be sent, or turn it off.</p>
      {canDecide ? (
        <>
          <label className="ba-check"><input type="checkbox" checked={agreed} onChange={(e) => setAgreed(e.target.checked)} />
            <span>My customers agreed to be contacted by the channel I choose below</span></label>
          <div className="ba-auto-links">
            {choices.map(([c, label]) => <button key={c} type="button" className="ba-btn" disabled={busy || !agreed} onClick={() => decide(c)}>{label}</button>)}
            <button type="button" className="ba-link" disabled={busy} onClick={() => decide("off")}>Turn it off</button>
          </div>
        </>
      ) : <p className="ba-muted">Ask the owner or an admin to choose.</p>}
      {error && <div className="ba-error">{error}</div>}
    </div>
  );
}

function AutomationCard({ row, role, live, canManage, canEdit, recommended, runs, audits, historyFailed, people, nameOf, tz, onNotice, onChanged }) {
  const isBase = CATALOG.some(([t]) => t === row.trigger_type);
  const fields = [...(AUTOMATION_OPTIONS[row.trigger_type] ?? []), { key: "notify_via", label: "Tell the owner by", options: NOTIFY_OPTIONS }];
  const [draft, setDraft] = useState(row.trigger_config ?? {});
  const [open, setOpen] = useState(false);
  const [history, setHistory] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  useEffect(() => setDraft(row.trigger_config ?? {}), [row.trigger_config]);

  const on = row.status === "active" || row.status === "paused";
  const dirty = !sameConfig(draft, row.trigger_config);

  async function call(enabled, config, message) {
    setBusy(true);
    setError("");
    const { error: failure } = await supabase.rpc("zella_set_automation", {
      p_business_id: row.business_id, p_automation_id: row.id, p_enabled: enabled, p_config: config,
    });
    setBusy(false);
    if (failure) return setError(explain(failure));
    onNotice?.(message);
    onChanged();
  }

  const set = (key, value) => setDraft((d) => ({ ...d, [key]: value }));
  const stateText = row.status === "active" ? "On" : row.status === "paused" ? (live ? "Paused" : "On, starts when you go live") : "Paused (off)";
  const info = describe(row.trigger_type, row.trigger_config ?? {});
  const lastRun = runs[0];
  const nextRun = runs.filter((r) => ["queued", "waiting"].includes(r.status) && r.next_run_at).map((r) => r.next_run_at).sort()[0];
  const failedRecently = runs.filter((r) => r.status === "failed").length;

  return (
    <li className={`ba-auto ${on ? "" : "off"}`}>
      <div className="ba-auto-top">
        <span className="ba-thread-icon"><Icon name="bolt" size="sm" /></span>
        <div className="ba-auto-text">
          <strong>{row.name}{recommended && <Pill tone="success">Preferred for this business</Pill>}</strong>
          <small>{row.description}</small>
        </div>
        <div className="ba-auto-side">
          <Pill tone={row.status === "active" ? "success" : on ? "warning" : ""}>{stateText}</Pill>
          {canEdit && <Switch on={on} disabled={busy} label={`${row.name} on or off`} onChange={(next) => call(next, null, `${row.name} is ${next ? "on" : "off"}.`)} />}
        </div>
      </div>
      {canManage && <ChannelReview row={row} canDecide={["owner", "admin"].includes(role)} onNotice={onNotice} onChanged={onChanged} />}
      <dl className="ba-auto-facts">
        <div><dt>When</dt><dd>{info.trigger}</dd></div>
        <div><dt>Only if</dt><dd>{info.conditions}</dd></div>
        <div><dt>Then</dt><dd>{info.actions}</dd></div>
        <div><dt>Next run</dt><dd>{historyFailed ? "Run history unavailable" : row.status !== "active" ? "Not scheduled" : nextRun ? `${formatDay(nextRun, tz)}, ${formatTime(nextRun, tz)}` : "Runs when something triggers it"}</dd></div>
        <div><dt>Last run</dt><dd>{historyFailed ? "Run history unavailable" : lastRun ? <><Pill tone={RUN_TONE[lastRun.status]}>{RUN_LABEL[lastRun.status] ?? lastRun.status}</Pill> {timeAgo(lastRun.started_at ?? lastRun.created_at)}</> : "Hasn't run yet"}</dd></div>
      </dl>
      <div className="ba-auto-links">
        <button type="button" className="ba-link ba-auto-toggle" aria-expanded={history} onClick={() => setHistory(!history)}>
          {history ? "Hide history" : `History${failedRecently ? ` (${failedRecently} failed)` : ""}`}
        </button>
        {canEdit && (row.status === "active" || row.status === "disabled" || row.status === "paused") && (
          <button type="button" className="ba-link ba-auto-toggle" disabled={busy} onClick={() => call(row.status === "disabled", null, `${row.name} is ${row.status === "disabled" ? "on" : "paused"}.`)}>
            {row.status === "disabled" ? "Resume" : "Pause"}
          </button>
        )}
      </div>
      {history && historyFailed && <p className="ba-muted">Run history unavailable</p>}
      {history && !historyFailed && <RunsPanel runs={runs} audits={audits} nameOf={nameOf} people={people} canManage={canManage} tz={tz} onNotice={onNotice} onChanged={onChanged} />}
      {canEdit && fields.length > 0 && (
        <>
          <button type="button" className="ba-link ba-auto-toggle" aria-expanded={open} onClick={() => setOpen(!open)}>
            {open ? "Hide options" : "Change options"}
          </button>
          {open && (
            <div className="ba-auto-options">
              {fields.map((f) => (
                <div key={f.key} className="ba-auto-field">
                  <span>{f.label}</span>
                  {f.kind === "chips" ? (
                    <>
                    <div className="ba-chips">
                      {f.options.map(([value, label]) => {
                        const chip = reminderChip(draft[f.key] ?? [], value, f.max ?? Infinity);
                        return (
                          <button key={value} type="button" aria-pressed={chip.picked} className={`ba-chip ${chip.picked ? "on" : ""}`}
                            disabled={chip.disabled} title={chip.hint || undefined}
                            onClick={() => set(f.key, toggleReminderTime(draft[f.key] ?? [], value, !chip.picked, f.max ?? Infinity))}>
                            {label}
                          </button>
                        );
                      })}
                    </div>
                    {f.max && <p className="ba-muted">{REMINDER_LIMIT_HINT}.</p>}
                    </>
                  ) : f.kind === "check" ? (
                    <label className="ba-check"><input type="checkbox" checked={Boolean(draft[f.key])} onChange={(e) => set(f.key, e.target.checked)} /><span>{f.text}</span></label>
                  ) : (
                    <select aria-label={f.label} value={String(draft[f.key] ?? "")} onChange={(e) => set(f.key, typeof f.options[0][0] === "number" ? Number(e.target.value) : e.target.value)}>
                      {draft[f.key] === undefined && <option value="">Choose</option>}
                      {f.options.map(([value, label]) => <option key={value} value={value}>{label}</option>)}
                    </select>
                  )}
                </div>
              ))}
              {error && <p className="ba-error" role="alert">{error}</p>}
              <div className="ba-auto-actions">
                <button type="button" className="ba-btn" disabled={busy || !dirty} onClick={() => setDraft(row.trigger_config ?? {})}>Undo changes</button>
                <button type="button" className="ba-btn primary" disabled={busy || !dirty} onClick={() => call(null, isBase ? draft : { notify_via: draft.notify_via }, `${row.name} options saved.`)}>{busy ? "Saving…" : "Save options"}</button>
              </div>
            </div>
          )}
        </>
      )}
      {!open && error && <p className="ba-error" role="alert">{error}</p>}
    </li>
  );
}

const WEEK = 7 * 86400000;

export function AutomationsPage({ workspace, refreshKey, onNotice }) {
  const canManage = canControl(workspace);
  const canEdit = canChange(workspace);
  const tz = workspace.timezone;
  const [tab, setTab] = useState("all");
  const roster = useRoster(workspace);
  const { data, error, loading, reload } = useLoad(async () => {
    const list = orThrow(await supabase.from("automations").select("*").eq("business_id", workspace.id).order("name"));
    const f = await supabase.from("followup_tasks").select("id, status, outcome")
      .eq("business_id", workspace.id).order("created_at", { ascending: false }).limit(200);
    // Run history and the audit trail are optional until the latest update is applied.
    const runsRes = await supabase.from("automation_runs").select("*").eq("business_id", workspace.id).order("created_at", { ascending: false }).limit(300);
    const auditRes = await supabase.from("audit_logs").select("*").eq("business_id", workspace.id).eq("entity_type", "automation").order("created_at", { ascending: false }).limit(200);
    const missingTable = (e) => ["42P01", "PGRST205"].includes(e?.code);
    const runsFailed = Boolean(runsRes.error && !missingTable(runsRes.error));
    const auditsFailed = Boolean(auditRes.error && !missingTable(auditRes.error));
    const runs = runsRes.data ?? [];
    return { list, runsFailed, auditsFailed, follows: f.error ? [] : (f.data ?? []), runs, audits: auditRes.error ? [] : auditRes.data ?? [], people: await loadPeople(runs.slice(0, 60).map((r) => r.customer_id)) };
  }, [workspace.id, refreshKey]);

  const follows = data?.follows ?? [];
  const waiting = follows.filter((f) => f.status === "pending" || f.status === "in_progress").length;
  const rebooked = follows.filter((f) => f.outcome === "rescheduled").length;
  const unanswered = follows.filter((f) => f.outcome === "no_answer" || f.outcome === "voicemail").length;
  const live = workspace.onboarding_status === "active" || workspace.receptionist?.status === "active";

  const runsFor = (id) => (data?.runs ?? []).filter((r) => r.automation_id === id);
  const auditsFor = (id) => (data?.audits ?? []).filter((a) => a.entity_id === id);
  const failedFor = (id) => runsFor(id).some((r) => r.status === "failed" && Date.now() - new Date(r.created_at).getTime() < WEEK);
  const groups = useMemo(() => {
    const list = [...(data?.list ?? [])];
    const order = orderTypes(list.map((a) => a.trigger_type), workspace.industry);
    list.sort((a, b) => (isPreferred(b.trigger_type, workspace.industry) - isPreferred(a.trigger_type, workspace.industry)) || (order.indexOf(a.trigger_type) - order.indexOf(b.trigger_type)));
    return {
      all: list,
      active: list.filter((a) => a.status === "active"),
      paused: list.filter((a) => a.status !== "active"),
      failed: list.filter((a) => failedFor(a.id)),
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [data, workspace.industry]);
  const shown = groups[tab];
  const failedRuns = (data?.runs ?? []).filter((r) => r.status === "failed" && Date.now() - new Date(r.created_at).getTime() < WEEK).length;
  const doneRuns = (data?.runs ?? []).filter((r) => r.status === "completed" && Date.now() - new Date(r.created_at).getTime() < WEEK).length;

  return (
    <>
      <PageHead crumb={`${receptionistName(workspace)} and growth / Automations`} title="Automations"
        sub={canEdit ? "See what's running, what happened, and fix what failed. Changes apply straight away." : canManage ? "See what's running, what happened, and fix what failed." : "Follow ups, reminders and check ins that run for you."}>
        <OwnRuleButton workspace={workspace} onNotice={onNotice} onSaved={reload} />
      </PageHead>
      <Notice error={error} onRetry={reload} />
      {data?.list.length > 0 && (
        <>
          <div className="ba-toolbar ba-lead-tools">
            <Segment label="Automation status" value={tab} onChange={setTab}
              options={[["all", `All (${groups.all.length})`], ["active", `Active (${groups.active.length})`], ["paused", `Paused (${groups.paused.length})`], ["failed", data?.runsFailed ? "Run history unavailable" : `Failed (${groups.failed.length})`]]} />
          </div>
          <p className="ba-muted ba-auto-summary">
            {data?.runsFailed ? "Run history unavailable" : `Last 7 days: ${doneRuns} ${doneRuns === 1 ? "run" : "runs"} finished, ${failedRuns} failed`}
            {follows.length > 0 ? `, follow up calls: ${waiting} waiting, ${rebooked} rebooked, ${unanswered} unanswered` : ""}
            {workspace.industry ? ", Marked “Preferred for this business”: the ones that suit your industry." : ""}
          </p>
        </>
      )}
      <section className="ba-panel">
        {loading && !data ? <div className="ba-panel-body"><p className="ba-muted">Loading…</p></div> : !data?.list.length ? (
          <div className="ba-panel-body"><Empty title="No automations yet">Zella Voice sets up reminders, missed call callbacks and no show follow ups for you.<div className="ba-empty-actions"><OwnRuleButton workspace={workspace} onNotice={onNotice} onSaved={reload} /></div></Empty></div>
        ) : tab === "failed" && data?.runsFailed ? <p className="ba-muted">Run history unavailable</p> : !shown.length ? (
          <div className="ba-panel-body"><Empty title={tab === "failed" ? "Nothing has failed" : "Nothing here"}>{tab === "failed" ? "Failed runs from the last 7 days would show up here." : "No automations match this view."}</Empty></div>
        ) : (
          <ul className="ba-autos">
            {shown.map((row) => (
              <AutomationCard key={row.id} row={row} role={workspace.role} live={live} canManage={canManage} canEdit={canEdit} recommended={Boolean(workspace.industry) && isPreferred(row.trigger_type, workspace.industry)}
                historyFailed={data.runsFailed || data.auditsFailed} runs={runsFor(row.id)} audits={auditsFor(row.id)} people={data.people} nameOf={roster.nameOf} tz={tz}
                onNotice={onNotice} onChanged={reload} />
            ))}
          </ul>
        )}
      </section>
      {!canEdit && <p className="ba-muted ba-gap">Only an owner or admin can change automations.</p>}
    </>
  );
}
