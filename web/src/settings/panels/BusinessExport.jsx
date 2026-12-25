import { useEffect } from "react";
import { callOwnerFunction } from "../../CreateBusinessWizard";
import { Card, LoadState, Pill, Table, useAsync, when } from "../SettingsKit";
import { exportState } from "../../businessLifecycle";

// Settings > Data and privacy > Whole business export (SET-DL-EXPORT, D-84, D-88, D-175). The list only: a business's owner
// asks for an export in their own app and confirms with a code, and it goes only to them. Nobody at Zella Voice asks for,
// approves, opens or downloads one, and the server has no such action. The owner's screens wait for their mock-up.
export default function BusinessExport() {
  const state = useAsync(() => callOwnerFunction("export_status", {}), []);
  // the worker changes jobs in the background: while one is waiting or running, look again every 30 seconds
  const open = (state.data?.jobs ?? []).some((j) => ["requested", "approved", "running"].includes(j.status));
  useEffect(() => {
    if (!open) return undefined;
    const t = setInterval(() => { if (document.visibilityState === "visible") state.reload(); }, 30000);
    return () => clearInterval(t);
  }, [open]); // eslint-disable-line react-hooks/exhaustive-deps
  return (
    <Card title="Whole business export" sub="Everything a business has, as one file per table plus its stored files. Only the business's owner can ask for it, and it goes only to them. The export belongs to the business: Zella Voice can't open or download it. Secret keys and recording links are never included, and in sensitive industries, call transcripts and call summaries are left out for now. Asking for one from the business's app isn't available yet.">
      <LoadState state={state}>{(s) => !s.available ? <p className="zs-muted">Business exports aren't installed on this database yet.</p> : (
        <>
          <div className="zs-actions">
            <button type="button" className="zs-btn ghost" disabled={state.loading} onClick={state.reload}>{state.loading ? "Checking…" : "Refresh"}</button>
          </div>
          <Table rows={s.jobs} empty="No exports yet." columns={[
            ["Business", (j) => j.business_name], ["Asked by", (j) => j.asked_by], ["Asked", (j) => when(j.created_at)],
            ["State", (j) => { const [label, tone] = exportState(j); return <Pill tone={tone}>{label}</Pill>; }],
            ["Progress", (j) => (j.status === "running" || j.status === "approved") && j.progress.tablesTotal ? `${j.progress.tables} of ${j.progress.tablesTotal} tables` : j.status === "ready" ? `Until ${when(j.expires_at)}` : (j.last_error ?? "")],
          ]} />
        </>
      )}</LoadState>
    </Card>
  );
}
