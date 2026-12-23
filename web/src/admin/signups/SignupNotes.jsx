// Staff notes on a signup, a card in the signup page's side panel (owner, 21 Dec 2026, "finish this"; the mock-up's side
// panel). Only the Zella Voice team sees them: the business has no access at all. Newest first, each with its author and
// time; a card number is masked and a key refused by the server (signupNotes.js has the words).
import { useCallback, useEffect, useState } from "react";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Field, FieldDescription, FieldLabel } from "@/components/ui/field";
import { Skeleton } from "@/components/ui/skeleton";
import { Spinner } from "@/components/ui/spinner";
import { Textarea } from "@/components/ui/textarea";
import { viewerZone } from "../../lib/time";
import { usTime } from "../../signup/signupModel";
import { addNote, listNotes } from "./draftsApi.js";
import { NOTE_LIMIT, noteProblem, noteRefusal } from "./signupNotes.js";

const TAP = "tw:min-h-[var(--zella-tap-min)]";

export function StaffNotes({ id }) {
  const zone = viewerZone();
  const [data, setData] = useState(null);
  const [loadError, setLoadError] = useState("");
  const [text, setText] = useState("");
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState("");
  const [saved, setSaved] = useState("");
  const load = useCallback(async () => {
    try { setData(await listNotes(id)); setLoadError(""); } catch (e) { setLoadError(e?.code === "NOT_ALLOWED" ? "You don't have access to staff notes." : "Staff notes couldn't load. Try again."); }
  }, [id]);
  useEffect(() => { load(); }, [load]);

  async function save() {
    const p = noteProblem(text);
    if (p) { setProblem(p); return; }
    setBusy(true); setProblem(""); setSaved("");
    try {
      const n = await addNote(id, text.trim());
      setText(""); setSaved(n?.masked ? "Saved. A card number in it was hidden." : "Saved.");
      await load();
    } catch (e) { setProblem(noteRefusal(e)); } finally { setBusy(false); }
  }

  const notes = Array.isArray(data?.notes) ? data.notes : [];
  return (
    <Card className="tw:gap-3">
      <CardHeader><CardTitle>Staff notes</CardTitle><CardDescription>Only the Zella Voice team sees these. The business never does.</CardDescription></CardHeader>
      <CardContent className="tw:grid tw:gap-3 tw:text-sm">
        {loadError ? (
          <div className="tw:grid tw:gap-2"><p role="alert" className="tw:m-0 tw:text-[var(--zella-danger)]">{loadError}</p><Button variant="outline" className={TAP} onClick={load}>Try again</Button></div>
        ) : !data ? <Skeleton className="tw:h-16 tw:w-full" /> : notes.length ? (
          <ul className="tw:m-0 tw:grid tw:list-none tw:gap-3 tw:p-0">
            {notes.map((n) => (
              <li key={n.id} className="tw:grid tw:gap-1 tw:border-b tw:pb-3 tw:last:border-b-0 tw:last:pb-0">
                <span className="tw:text-xs tw:text-muted-foreground">{n.author || "A team member"}, {usTime(n.created_at, zone)}</span>
                <span className="tw:whitespace-pre-wrap tw:break-words">{n.body}</span>
              </li>
            ))}
          </ul>
        ) : <p className="tw:m-0 tw:text-muted-foreground">No notes yet.</p>}
      </CardContent>
      {data?.can_add ? (
        <CardFooter className="tw:grid tw:gap-2">
          <Field>
            <FieldLabel htmlFor="staff-note">Add a note</FieldLabel>
            <Textarea id="staff-note" rows={3} maxLength={NOTE_LIMIT} value={text} disabled={busy} aria-invalid={problem ? true : undefined}
              aria-describedby={problem ? "staff-note-error" : undefined} onChange={(e) => { setText(e.target.value); setProblem(""); setSaved(""); }} />
            <FieldDescription>Up to {NOTE_LIMIT} characters. Never write card numbers or keys here.</FieldDescription>
          </Field>
          {problem ? <p id="staff-note-error" role="alert" className="tw:m-0 tw:text-sm tw:text-[var(--zella-danger)]">{problem}</p> : null}
          {saved ? <p role="status" className="tw:m-0 tw:text-sm tw:text-muted-foreground">{saved}</p> : null}
          <Button className={TAP} disabled={busy} onClick={save}>{busy ? <Spinner /> : null}Add note</Button>
        </CardFooter>
      ) : null}
    </Card>
  );
}
