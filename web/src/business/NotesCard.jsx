// Private staff notes on a business's page (sql/zella_business_staff_notes.sql), in the kit's card: what the Zella Voice
// team wants the next person to know ("owner prefers email", "waiting on their new number"). The business never sees
// them. Listing needs businesses.view; adding and removing need businesses.manage, and only the note's author or a Zella
// Voice owner or super admin removes one, with a reason. The database checks each of these again and audits every change.
import { useId, useState } from "react";
import { rpc, useLoad } from "../admin/adminOps";
import { formatDateTime } from "../ownerFormat";
import { ActionConfirm } from "../ui/ConfirmPopup";
import { Button } from "@/components/ui/button";
import { Textarea } from "@/components/ui/textarea";
import { BodyState, Section } from "./kit";

const MAX = 2000;
const notSetUp = (e) => /needs the latest Zella Voice update/i.test(String(e ?? ""));

// reloadWith: the page's business_detail answer; each reload of the page (Refresh included) reads the notes again
export default function NotesCard({ businessId, reloadWith }) {
  const fieldId = useId();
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

  const failed = !list.loading && (list.error || !Array.isArray(rows));
  return (
    <Section title="Staff notes" description="Private to the Zella Voice team. The business never sees these." flush={list.loading && !data || (failed && !notSetUp(list.error))}>
      {list.loading && !data ? <BodyState state="loading" rows={2} />
        : failed ? (
          notSetUp(list.error) ? <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Staff notes aren't switched on yet. They appear here once they are.</p>
            : <BodyState state="error" title="Staff notes didn't load" detail="Nothing was changed. Try again." onRetry={list.reload} retrying={list.loading} />)
        : (
          <div className="tw:flex tw:flex-col tw:gap-4">
            {data?.canAdd && (
              <div className="tw:flex tw:flex-col tw:gap-2">
                <label htmlFor={fieldId} className="tw:text-sm tw:font-medium">New note</label>
                <Textarea id={fieldId} rows={3} maxLength={MAX} value={draft} disabled={busy}
                  placeholder="For example: the owner prefers email to calls" onChange={(e) => setDraft(e.target.value)} />
                <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2">
                  <span className="tw:text-sm tw:text-muted-foreground">{draft.length} of {MAX}</span>
                  <Button type="button" variant="outline" size="sm" onClick={add} disabled={busy || !draft.trim()}>
                    {busy ? "Saving…" : "Add note"}
                  </Button>
                </div>
                {error && <p role="alert" className="tw:m-0 tw:text-sm tw:text-[var(--zella-danger)]">{error}</p>}
              </div>
            )}
            {rows.length ? (
              <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:divide-y tw:p-0 tw:text-sm">
                {rows.map((n) => (
                  <li key={n.id} className="tw:flex tw:flex-wrap tw:items-start tw:justify-between tw:gap-2 tw:py-3 tw:first:pt-0 tw:last:pb-0">
                    <div className="tw:min-w-0 tw:flex-[1_1_200px]">
                      <p className="tw:m-0 tw:whitespace-pre-wrap tw:break-words tw:text-foreground">{n.body}</p>
                      <span className="tw:text-muted-foreground">{n.mine ? "You" : n.author_email ?? "A former admin"}, {formatDateTime(n.created_at)}</span>
                    </div>
                    {n.canRemove && (
                      <Button type="button" variant="outline" size="sm" onClick={() => setRemoving(n)}>Remove</Button>
                    )}
                  </li>
                ))}
              </ul>
            ) : <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">No notes yet. A note added here is kept for the next person who opens this business.</p>}
            {data && data.total > rows.length && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">The newest {rows.length} of {data.total} are shown.</p>}
          </div>
        )}
      {removing && (
        <ActionConfirm title="Remove this note?" body="It disappears from this page for everyone. The audit log keeps who removed it and why."
          button="Remove note" danger reason={{ min: 3, max: 300 }}
          onRun={(reason) => rpc("zella_admin_business_note_remove", { p_note_id: removing.id, p_reason: reason })}
          onDone={() => { setRemoving(null); list.reload(); }}
          onClose={() => setRemoving(null)} />
      )}
    </Section>
  );
}
