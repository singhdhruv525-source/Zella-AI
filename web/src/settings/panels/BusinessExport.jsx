import { useEffect, useState } from "react";
import { createPortal } from "react-dom";
import { callOwnerFunction } from "../../CreateBusinessWizard";
import { Banner, Card, Confirm, LoadState, Pill, Table, useAsync, when } from "../SettingsKit";
import { exportState } from "../../businessLifecycle";

// Settings > Data lifecycle > Whole business export (SET-DL-EXPORT, D-88). Only the business's owner asks, in the
// business app; a Zella Voice owner approves that it runs, seeing only who asked and when. The worker writes it to a
// private bucket for 7 days and mails it to the owner who asked. Zella Voice staff never open or download it, so this
// panel has no request form, no download, and the server has neither action. Every step is audited.

const call = (action, payload) => callOwnerFunction(action, payload);

export default function BusinessExport({ me }) {
  const state = useAsync(() => call("export_status"), []);
  const [notice, setNotice] = useState({ text: "", error: "" });
  const [deciding, setDeciding] = useState(null);   // { job, approve }
  const done = (text) => { setNotice({ text, error: "" }); state.reload(); };
  // the worker changes jobs in the background: while one is waiting or running, look again every 30 seconds
  const open = (state.data?.jobs ?? []).some((j) => ["requested", "approved", "running"].includes(j.status));
  useEffect(() => {
    if (!open) return undefined;
    const t = setInterval(() => { if (document.visibilityState === "visible") state.reload(); }, 30000);
    return () => clearInterval(t);
  }, [open]); // eslint-disable-line react-hooks/exhaustive-deps
  const oops = (err) => setNotice({ text: "", error: err.message });
  return (
    <Card title="Whole business export" sub="Everything a business has, as one file per table plus its stored files. Only the business's owner asks for it, in their app. A Zella Voice owner approves that it runs, then it's mailed to that owner and kept for 7 days. The export belongs to the business: Zella Voice can't open or download it. Secret keys and recording links are never included, and in sensitive industries, call transcripts and call summaries are left out for now.">
      <Banner tone="success">{notice.text}</Banner>
      <Banner tone="error">{notice.error}</Banner>
      <LoadState state={state}>{(s) => !s.available ? <p className="zs-muted">Business exports aren't installed on this database yet.</p> : (
        <>
          <div className="zs-actions">
            <button type="button" className="zs-btn ghost" disabled={state.loading} onClick={state.reload}>{state.loading ? "Checking…" : "Refresh"}</button>
          </div>
          <Table rows={s.jobs} empty="No exports yet." columns={[
            ["Business", (j) => j.business_name], ["Asked by", (j) => j.asked_by], ["Asked", (j) => when(j.created_at)],
            ["State", (j) => { const [label, tone] = exportState(j); return <Pill tone={tone}>{label}</Pill>; }],
            ["Progress", (j) => (j.status === "running" || j.status === "approved") && j.progress.tablesTotal ? `${j.progress.tables} of ${j.progress.tablesTotal} tables` : j.status === "ready" ? `Until ${when(j.expires_at)}` : (j.last_error ?? "")],
            ["", (j) => (
              <span className="zs-actions">
                {s.canDecide && !j.mine && j.status === "requested" && <>
                  <button type="button" className="zs-btn sm" onClick={() => setDeciding({ job: j, approve: true })}>Approve</button>
                  <button type="button" className="zs-btn sm danger-outline" onClick={() => setDeciding({ job: j, approve: false })}>Reject</button>
                </>}
              </span>
            )],
          ]} />
        </>
      )}</LoadState>
      {deciding && createPortal(
        <Confirm title={`${deciding.approve ? "Approve" : "Reject"} the export of ${deciding.job.business_name}?`} reason={!deciding.approve} danger={!deciding.approve}
          confirmLabel={deciding.approve ? "Approve" : "Reject"} onClose={() => setDeciding(null)}
          onConfirm={async (reason) => { try { await call("export_decide", { id: deciding.job.id, approve: deciding.approve, reason }); done(deciding.approve ? "Approved. It is prepared in the background." : "Rejected."); } catch (err) { oops(err); } }}>
          <p>Asked by {String(deciding.job.asked_by).toLowerCase()} on {when(deciding.job.created_at)}. You approve only that it runs: you never see what's in it, and it goes only to the business's owner.</p>
        </Confirm>, document.body)}
    </Card>
  );
}
