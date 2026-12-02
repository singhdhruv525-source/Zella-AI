import { useState } from "react";
import "./spaces/spaces.css";
import { callOwnerFunction } from "../CreateBusinessWizard";
import { Banner, Card, LoadState, useAsync } from "../settings/SettingsKit";
import { describeAccessRequest } from "../copy/adminRoles";
import GuardDialog from "./GuardDialog";
import RequestList from "./RequestList";

// Requests for a second person about admin access (owner decision R1, sql/zella_admin_access_safety.sql): making an
// admin a Zella Voice owner, and changing what a restricted role may do. Asked for by an owner; decided by an owner or
// an approving admin who did not ask and is not the person it is about. `kind` shows one kind only.
export default function AccessRequests({ kind, catalog, refreshKey = 0, onChanged }) {
  const state = useAsync(() => callOwnerFunction("access_requests_list"), [refreshKey]);
  const [dialog, setDialog] = useState(null);
  const [notice, setNotice] = useState("");
  const decide = (r, approve) => setDialog({ r, approve });
  const cancel = async (r) => {
    setNotice("");
    try { await callOwnerFunction("access_request_cancel", { id: r.id }); setNotice("Request cancelled. Nothing was changed."); }
    catch (e) { setNotice(`${e.message} Nothing was changed.`); }
    state.reload();
  };
  return (
    <Card title="Waiting for a second person" sub="Making someone a Zella Voice owner and changing what a role may do need an owner's request and a yes from an owner or an approving admin who didn't ask.">
      <Banner tone="success">{notice}</Banner>
      <LoadState state={state}>{(d) => (
        <RequestList rows={(d.requests ?? []).filter((r) => !kind || r.kind === kind)} approver={d.approver}
          describe={(r) => describeAccessRequest(r, catalog)} onDecide={decide} onCancel={cancel} empty="Nothing is waiting." />
      )}</LoadState>
      {dialog && (
        <GuardDialog title={dialog.approve ? "Approve this change" : "Reject this request"} tone={dialog.approve ? "" : "danger"}
          reasonRequired={!dialog.approve} reasonLabel={dialog.approve ? "Note (kept in the audit log)" : "Why not (kept in the audit log)"}
          confirmLabel={dialog.approve ? "Approve and apply" : "Reject"} onClose={() => setDialog(null)}
          onConfirm={async ({ reason }) => {
            const r = await callOwnerFunction("access_request_decide", { id: dialog.r.id, approve: dialog.approve, reason });
            setNotice(r?.status === "applied" ? "Approved and applied." : r?.status === "expired" ? "That request had expired. Nothing was changed." : "Rejected. Nothing was changed.");
            state.reload(); onChanged?.();
          }}>
          <p>{describeAccessRequest(dialog.r, catalog)}.</p>
          <p className="zs-muted">Asked by {dialog.r.requested_by_email}: {dialog.r.reason}</p>
        </GuardDialog>
      )}
    </Card>
  );
}
