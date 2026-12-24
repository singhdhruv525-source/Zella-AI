import { useState } from "react";
import { supabase } from "./supabase";
import { Icon, Pill } from "./BusinessUI";
import { timeAgo } from "./businessTime";
import { Empty, Notice, PageHead, friendly, useLoad } from "./BusinessShared";
import { humanize } from "./copy/labels";

// Approvals and the Security log (team access is part of the Staff page: staff/StaffHub, D-383). Sending failed is a tab of Messages (messages/SendingFailed.jsx).
// Every action goes through a Supabase function that checks the person's role itself.

const ERRORS = { NOT_ALLOWED: "Only an owner or admin can do this.", NOT_RETRYABLE: "This can't be retried anymore. It may already have been retried, or the appointment has passed." };
const say = (error) => {
  const code = Object.keys(ERRORS).find((k) => (error?.message ?? "").includes(k));
  return code ? ERRORS[code] : friendly(error);
};

const words = humanize;

/* ---------- Approvals ---------- */
export function ApprovalsPage({ workspace, refreshKey, onNotice }) {
  const { data, error, loading, reload } = useLoad(async () => {
    const { data: rows, error: e } = await supabase.rpc("zella_pending_approvals", { p_business_id: workspace.id });
    if (e) throw e;
    if (!rows) throw new Error("Approvals unavailable.");
    return rows;
  }, [workspace.id, refreshKey]);
  const [busy, setBusy] = useState("");

  async function decide(row, approve) {
    setBusy(row.id);
    const { error: e } = await supabase.rpc("zella_decide_approval", { p_approval_id: row.id, p_approve: approve });
    setBusy("");
    if (e) return onNotice(say(e));
    onNotice(approve ? "Approved. The action can go ahead." : "Declined. Nothing was changed.");
    reload();
  }

  return (
    <>
      <PageHead crumb="Settings / Approvals" title="Approvals" sub="Sensitive actions wait here until a second person says yes." />
      <Notice error={error} onRetry={reload} />
      <section className="ba-panel">
        {loading || error || !data ? <p className="ba-muted">{loading ? "Loading…" : "Items unavailable"}</p> : !data.length ? (
          <div className="ba-panel-body"><Empty title={loading ? "Loading…" : "Nothing waiting"}>When someone asks to erase a customer's data or do something similar, it shows up here.</Empty></div>
        ) : (
          <ul className="ba-threads">
            {data.map((a) => (
              <li key={a.id}>
                <span className="ba-thread-icon"><Icon name="verified_user" size="sm" /></span>
                <div>
                  <strong>{words(a.action)}</strong>
                  <small>Asked {timeAgo(a.created_at)}{a.mine ? " by you" : ""}, expires {timeAgo(a.expires_at)}</small>
                </div>
                <div className="ba-thread-meta">
                  {a.mine ? <Pill tone="warning">Needs another person</Pill> : (
                    <>
                      <button type="button" className="ba-btn sm" disabled={busy === a.id} onClick={() => decide(a, false)}>Decline</button>
                      <button type="button" className="ba-btn primary sm" disabled={busy === a.id} onClick={() => decide(a, true)}>Approve</button>
                    </>
                  )}
                </div>
              </li>
            ))}
          </ul>
        )}
      </section>
    </>
  );
}

/* ---------- Security log ---------- */
// Zella Voice staff opening this business's lists (sql/zella_admin_reads_audited.sql): one entry a day for each list
const VIEWED = {
  calls: "calls", messages: "texts and emails", automations: "automations", automation_runs: "automation activity",
  platform_emails: "emails from Zella Voice", call_usage: "call usage",
};
const viewedByZella = (a) => a.action === "platform.business_data_viewed";
export function SecurityLogPage({ workspace, refreshKey }) {
  const { data, error, loading, reload } = useLoad(async () => {
    const { data: d, error: e } = await supabase.rpc("zella_security_log", { p_business_id: workspace.id, p_limit: 100 });
    if (e) throw e;
    if (!d) throw new Error("Security log unavailable.");
    return d;
  }, [workspace.id, refreshKey]);
  return (
    <>
      <PageHead crumb="Settings / Security log" title="Security log" sub="Who changed what in this workspace, and when Zella Voice looked at its data. The last 100 entries." />
      <Notice error={error} onRetry={reload} />
      <section className="ba-panel">
        {loading || error || !data ? <p className="ba-muted">{loading ? "Loading…" : "Items unavailable"}</p> : !data.length ? (
          <div className="ba-panel-body"><Empty title={loading ? "Loading…" : "Nothing recorded yet"}>Changes to access, plans and customer data will appear here.</Empty></div>
        ) : (
          <ul className="ba-threads">
            {data.map((a) => (
              <li key={a.id}>
                <span className="ba-thread-icon"><Icon name="history" size="sm" /></span>
                {viewedByZella(a)
                  ? <div><strong>Zella Voice viewed your {VIEWED[a.view] ?? "data"}</strong><small>{timeAgo(a.at)}</small></div>
                  : <div><strong>{words(a.action)}</strong><small>{a.who}, {timeAgo(a.at)}</small></div>}
                <div className="ba-thread-meta">{a.entity_type && !viewedByZella(a) && <Pill>{words(a.entity_type)}</Pill>}</div>
              </li>
            ))}
          </ul>
        )}
      </section>
    </>
  );
}
