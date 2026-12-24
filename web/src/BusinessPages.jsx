import { supabase } from "./supabase";
import { Icon, Pill } from "./BusinessUI";
import { receptionistState } from "./businessWorkspace";
import { dayRange } from "./businessTime";
import { Notice, PageHead, clock, orThrow, useLoad } from "./BusinessShared";
import { ActivationCard } from "./BusinessWork";
import { ReceptionistEditor } from "./BusinessReceptionist";
import { humanize } from "./copy/labels";
import { PAYMENT_STOP_READ_ONLY } from "./paymentStop";
import { useStopped } from "./paymentStopContext";
import { receptionistName } from "./receptionistName";

// The rest of the business app: Leads, People (Patients / Customers / Clients…),
// Calendar, Calls, Messages, AI Receptionist, Automations, Team and Settings.
// Everything is read with the signed-in member's own session, so Row Level
// Security returns this business's records only. Where there is nothing yet,
// each page says so instead of showing made-up numbers.

/* ------------------------------------------------------------------ */
/* AI Receptionist and automations                                     */
/* ------------------------------------------------------------------ */

export function ReceptionistPage({ workspace, paymentStop = null, onNotice, onReload }) {
  const tz = workspace.timezone;
  const agent = receptionistState(workspace, paymentStop);
  const stopped = useStopped();   // the failed payment stop: drafts, publishing and rollback can't be saved (R12b; CodeAnt on #888)
  const { data, error, loading, reload } = useLoad(async () => {
    const week = dayRange(tz, -6).start.toISOString();
    const [agents, calls] = await Promise.all([
      supabase.from("ai_agents").select("id, name, status, description, channels, is_default").eq("business_id", workspace.id).order("is_default", { ascending: false }),
      supabase.from("calls_view").select("id, status, ai_handled, duration_seconds").eq("business_id", workspace.id).gte("created_at", week).limit(1000),
    ]);
    return { agents: orThrow(agents), calls: orThrow(calls) };
  }, [workspace.id]);

  const calls = data?.calls ?? [];
  const aiCalls = calls.filter((c) => c.ai_handled);
  const missed = calls.filter((c) => c.status === "missed").length;
  const primary = data?.agents?.[0];
  const checks = [
    ["AI receptionist created", Boolean(workspace.receptionist), "Zella Voice sets this up for you."],
    ["Phone line connected", workspace.phone_connected, "Zella Voice connects your number before going live."],
    ["AI receptionist connected", workspace.voice_connected, "The Zella Voice team connects your AI receptionist to your number."],
    ["AI receptionist switched on", workspace.receptionist?.status === "active", "It starts answering once everything above is done."],
  ];

  return (
    <>
      <PageHead crumb={`${receptionistName(workspace)} and growth / Voice and setup`} title={workspace.receptionist?.name ?? "AI receptionist"} sub="Answers your calls, books appointments and adds new people to your CRM.">
        <Pill tone={agent.tone} dot={agent.live} pulse={agent.live}>{agent.label}</Pill>
      </PageHead>
      <Notice error={error} onRetry={reload} />
      <ActivationCard workspace={workspace} onNotice={onNotice ?? (() => {})} onReload={onReload} />
      <div className="ba-grid-2">
        <section className="ba-panel">
          <div className="ba-panel-head"><div className="ba-panel-title"><div><h2>Setup status</h2><p>What has to be in place before calls are answered.</p></div></div></div>
          <ul className="ba-checks">
            {checks.map(([label, done, hint]) => (
              <li key={label} className={done ? "done" : ""}>
                <span><Icon name={done ? "check_circle" : "radio_button_unchecked"} size="sm" /></span>
                <div><strong>{label}</strong>{!done && <small>{hint}</small>}</div>
              </li>
            ))}
          </ul>
        </section>
        <section className="ba-panel">
          <div className="ba-panel-head"><div className="ba-panel-title"><div><h2>Last 7 days</h2><p>From your recorded calls.</p></div></div></div>
          <dl className="ba-stats">
            <div><dt>Calls</dt><dd>{calls.length}</dd></div>
            <div><dt>Handled by AI</dt><dd>{aiCalls.length}</dd></div>
            <div><dt>Missed</dt><dd>{missed}</dd></div>
            <div><dt>Avg length</dt><dd>{!data ? (loading ? "…" : "Not available") : aiCalls.length ? clock(Math.round(aiCalls.reduce((s, c) => s + (c.duration_seconds ?? 0), 0) / aiCalls.length)) : calls.length ? "No AI calls yet" : "No calls yet"}</dd></div>
          </dl>
          {primary?.description && <p className="ba-note pad">{primary.description}</p>}
          {primary?.channels?.length > 0 && (
            <p className="ba-note pad">Works on: {primary.channels.map(humanize).join(", ")}</p>
          )}
        </section>
      </div>
      {stopped ? <p className="ba-muted">{PAYMENT_STOP_READ_ONLY}</p> : <ReceptionistEditor workspace={workspace} agent={primary} onNotice={onNotice} />}
    </>
  );
}

export { AutomationsPage } from "./BusinessControls";

/* ------------------------------------------------------------------ */
/* Team and settings                                                   */
/* ------------------------------------------------------------------ */
