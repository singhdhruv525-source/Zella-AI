// Private staff notes on a business's page (sql/zella_business_staff_notes.sql): what the Zella Voice team wants the
// next person to know ("owner prefers email", "waiting on their new number"). The business never sees them. Listing
// needs businesses.view; adding and removing need businesses.manage, and only the note's author or a Zella Voice owner
// or super admin removes one, with a reason. The database checks each of these again and audits every change.
import { useState } from "react";
import { rpc, useLoad } from "../admin/adminOps";
import { formatDateTime } from "../ownerFormat";
import { Card, Empty } from "./shared";
import { ActionConfirm } from "../ui/ConfirmPopup";

const MAX = 2000;
const notSetUp = (e) => /needs the latest Zella Voice update/i.test(String(e ?? ""));

// reloadWith: the page's business_detail answer; each reload of the page (Refresh included) reads the notes again
export default function NotesCard({ businessId, reloadWith }) {
  const list = useLoad(() => rpc("zella_admin_business_notes", { p_business_id: businessId, p_limit: 50 }), [businessId, reloadWith]);
  const [draft, setDraft] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [removing, setRemoving] = useState(null);
  const data = list.data;
  const rows = data?.rows;

  async function add() {
    setBusy(true);
    setError("");
    try {
      await rpc("zella_admin_business_note_add", { p_business_id: businessId, p_body: draft });
      setDraft("");
      list.reload();
    } catch (err) {
      setError(err.message);
    } finally {
      setBusy(false);
    }
  }

  return (
    <Card title="Staff notes" description="Private to the Zella Voice team. The business never sees these.">
      {list.loading && !data ? <Empty>Loading notes…</Empty>
        : list.error || !Array.isArray(rows) ? (
          notSetUp(list.error) ? <Empty>Staff notes aren't switched on yet. They appear here once they are.</Empty> : (
            <div className="owner-form-error" role="alert">
              Staff notes didn't load. <button type="button" className="owner-secondary-button op-small" onClick={list.reload}>Try again</button>
            </div>
          ))
        : (
          <>
            {data?.canAdd && (
              <div className="bd-note-add">
                <label className="owner-field">
                  <span>New note</span>
                  <textarea className="wiz-textarea" rows={3} maxLength={MAX} value={draft} disabled={busy}
                    placeholder="For example: the owner prefers email to calls" onChange={(e) => setDraft(e.target.value)} />
                </label>
                <div className="bd-note-actions">
                  <span className="op-muted">{draft.length} of {MAX}</span>
                  <button type="button" className="owner-secondary-button op-small" onClick={add} disabled={busy || !draft.trim()}>
                    {busy ? "Saving…" : "Add note"}
                  </button>
                </div>
                {error && <div className="owner-form-error" role="alert">{error}</div>}
              </div>
            )}
            {rows.length ? (
              <ul className="op-list bd-notes">
                {rows.map((n) => (
                  <li key={n.id}>
                    <div>
                      <p className="bd-note-body">{n.body}</p>
                      <span>{n.mine ? "You" : n.author_email ?? "A former admin"}, {formatDateTime(n.created_at)}</span>
                    </div>
                    {n.canRemove && (
                      <button type="button" className="owner-secondary-button op-small" onClick={() => setRemoving(n)}>Remove</button>
                    )}
                  </li>
                ))}
              </ul>
            ) : <Empty>No notes yet.</Empty>}
            {data && data.total > rows.length && <p className="op-muted">The newest {rows.length} of {data.total} are shown.</p>}
          </>
        )}
      {removing && (
        <ActionConfirm title="Remove this note?" body="It disappears from this page for everyone. The audit log keeps who removed it and why."
          button="Remove note" danger reason={{ min: 3, max: 300 }}
          onRun={(reason) => rpc("zella_admin_business_note_remove", { p_note_id: removing.id, p_reason: reason })}
          onDone={() => { setRemoving(null); list.reload(); }}
          onClose={() => setRemoving(null)} />
      )}
    </Card>
  );
}
