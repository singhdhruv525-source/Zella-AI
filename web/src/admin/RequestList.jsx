import { Pill } from "../settings/SettingsKit";
import { requestStatus, whyNotYou } from "../copy/secondPerson";
import { formatDate } from "../ownerFormat";

// Requests that wait for a second person (owner decisions R1 and R2), newest decisions after the waiting ones, as the
// database lists them. describe(row) says what would change. Buttons appear only where the server says this person may
// act (row.can_decide, row.mine); the server refuses anything else regardless (UX-3).
export default function RequestList({ rows, describe, approver, onDecide, onCancel, busy, empty = "No requests yet." }) {
  if (!rows?.length) return <p className="zs-muted">{empty}</p>;
  return (
    <ul className="sp-requests">
      {rows.map((r) => {
        const st = requestStatus(r.status);
        const why = whyNotYou(r, approver);
        return (
          <li key={r.id} className="sp-request">
            <div className="sp-request-text">
              <strong>{describe(r)}</strong>
              <span>
                Asked by {r.requested_by_email ?? "a former admin"} on {formatDate(r.created_at)}: {r.reason}
                {r.decided_by_email && r.status !== "requested" ? `. Decided by ${r.decided_by_email}${r.decision_reason ? `: ${r.decision_reason}` : ""}` : ""}
              </span>
              {r.extra}
              {why && <span className="zs-muted">{why}</span>}
            </div>
            <div className="sp-request-side">
              <Pill tone={st.tone}>{st.text}</Pill>
              {r.status === "requested" && (
                <div className="sp-request-buttons">
                  {r.can_decide && <button type="button" className="owner-secondary-button op-small" disabled={busy || r.blocked} onClick={() => onDecide(r, true)}
                    title={r.blocked || undefined}>Approve</button>}
                  {r.can_decide && <button type="button" className="owner-secondary-button op-small sp-quiet-danger" disabled={busy} onClick={() => onDecide(r, false)}>Reject</button>}
                  {r.mine && onCancel && <button type="button" className="owner-secondary-button op-small" disabled={busy} onClick={() => onCancel(r)}>Cancel request</button>}
                </div>
              )}
            </div>
          </li>
        );
      })}
    </ul>
  );
}
