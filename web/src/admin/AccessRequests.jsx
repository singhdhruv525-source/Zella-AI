import { useState } from "react";
import "./spaces/spaces.css";
import { callOwnerFunction } from "../CreateBusinessWizard";
import { Banner, Card, LoadState, useAsync } from "../settings/SettingsKit";
import { describeAccessRequest } from "../copy/adminRoles";
import { failureNote, listOrNull } from "../copy/secondPerson";
import GuardDialog from "./GuardDialog";
import RequestList from "./RequestList";

// Requests for a second person about admin access (owner decision R1, sql/zella_admin_access_safety.sql): making an
// admin a Zella Voice owner, and changing what a restricted role may do. Asked for by an owner; decided by an owner or
// an approving admin who did not ask and is not the person it is about. `kind` shows one kind only.
export default function AccessRequests({ kind, catalog, refreshKey = 0, onChanged }) {
  const state = useAsync(() => callOwnerFunction("access_requests_list"), [refreshKey]);
  const [dialog, setDialog] = useState(null);
  const [notice, setNotice] = useState({ text: "", tone: "success" });
  const [cancelling, setCancelling] = useState(false);
  const decide = (r, approve) => setDialog({ r, approve });
  const cancel = async (r) => {
    if (cancelling) return;   // one cancel at a time; the buttons are disabled meanwhile
    setCancelling(true); setNotice({ text: "", tone: "success" });
    try { await callOwnerFunction("access_request_cancel", { id: r.id }); setNotice({ text: "Request cancelled. Nothing was changed.", tone: "success" }); }
    catch (e) { setNotice({ text: `${e.message} ${failureNote(e)}`, tone: "error" }); }
    finally { setCancelling(false); state.reload(); }
  };
  return (
    <Card title="Waiting for a second person" sub="Making someone a Zella Voice owner and changing what a role may do need an owner's request and a yes from an owner or an approving admin who didn't ask.">
      <Banner tone={notice.tone}>{notice.text}</Banner>
      <LoadState state={state}>{(d) => {
        const rows = listOrNull(d, "requests");
        if (!rows) return <Banner tone="error">The waiting requests couldn&apos;t be read. <button type="button" className="zs-link" onClick={state.reload}>Try again</button></Banner>;
        return <RequestList rows={rows.filter((r) => !kind || r.kind === kind)} approver={d.approver} busy={cancelling}
          describe={(r) => describeAccessRequest(r, catalog)} onDecide={decide} onCancel={cancel} empty="Nothing is waiting." />;
      }}</LoadState>
      {dialog && (
        <GuardDialog title={dialog.approve ? "Approve this change" : "Reject this request"} tone={dialog.approve ? "" : "danger"}
          reasonRequired={!dialog.approve} reasonLabel={dialog.approve ? "Note (kept in the audit log)" : "Why not (kept in the audit log)"}
          confirmLabel={dialog.approve ? "Approve and apply" : "Reject"} onClose={() => setDialog(null)}
          onConfirm={async ({ reason }) => {
            const r = await callOwnerFunction("access_request_decide", { id: dialog.r.id, approve: dialog.approve, reason });
            setNotice({ text: r?.status === "applied" ? "Approved and applied." : r?.status === "expired" ? "That request had expired. Nothing was changed." : "Rejected. Nothing was changed.", tone: "success" });
            state.reload(); onChanged?.();
          }}>
          <p>{describeAccessRequest(dialog.r, catalog)}.</p>
          <p className="zs-muted">Asked by {dialog.r.requested_by_email}: {dialog.r.reason}</p>
        </GuardDialog>
      )}
    </Card>
  );
}
