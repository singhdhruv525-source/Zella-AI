import { useState } from "react";
import { Button } from "@/components/ui/button";
import { Textarea } from "@/components/ui/textarea";
import { Notice } from "@/components/zv/Notice.jsx";
import { StateView } from "@/components/zv/StateView.jsx";
import { timeAgoLabel } from "../businessTime";
import { friendly } from "../BusinessShared";
import { nameOr } from "../home/homeReads";
import { supabase } from "../supabase";
import { clearDraft, draftKey, saveDraft, sendOutcome } from "./messageModel";
import { useDraft } from "./useDraft";

// Messages the receptionist suggests (zella_list_drafts). Nothing goes until a person sends it: zella_decide_draft checks
// the role, prices and promotions, and the opt out, and decides each one once.
const ERRORS = {
  NOT_ALLOWED: "You don't have permission to do this.",
  ALREADY_DECIDED: "Someone has already dealt with this message.",
  CANNOT_REACH: "This person can't be messaged. They may have opted out or have no phone or email saved.",
  NO_MARKETING_OR_PRICES: "Messages can't include prices or promotions.",
};
const say = (error) => ERRORS[Object.keys(ERRORS).find((k) => (error?.message ?? "").includes(k))] ?? friendly(error);
const MOST = 300;

// compact: inside a conversation (Send, Edit, Dismiss); otherwise a row of the Suggested tab, open for editing
export function SuggestionCard({ draft, compact = false, receptionist, userId, workspace, canWrite = true, onDone, onNotice }) {
  const key = draftKey(userId, workspace.id, "suggestion", draft.id);
  const d = useDraft(key);
  const text = d.edited ? d.body ?? "" : draft.body;
  const [editing, setEditing] = useState(!compact || Boolean(d.edited));
  const [busy, setBusy] = useState("");
  const [error, setError] = useState("");
  const [unsure, setUnsure] = useState(null);   // what was asked when no answer came: { send }
  const who = nameOr(draft.customer, "No name yet");

  const finish = (words) => { clearDraft(key); onNotice(words); onDone(); };
  // No answer: is it still waiting? The server decides each one once, so asking again can't send it twice.
  async function check(send) {
    const { data, error: failed } = await supabase.rpc("zella_list_drafts", { p_business_id: workspace.id });
    setBusy("");
    if (failed || !Array.isArray(data)) return setUnsure({ send });
    setUnsure(null);
    // gone: this answered it, or someone else did first; the list can't say which
    if (!data.some((x) => x.id === draft.id)) return finish("This suggestion has been dealt with. The conversation shows whether it was sent.");
    setError("We didn't get an answer, and it's still waiting here. Try again: it can't go twice.");
  }
  async function decide(send) {
    setBusy(send ? "send" : "dismiss"); setError("");
    const answer = await supabase.rpc("zella_decide_draft", { p_draft_id: draft.id, p_send: send, p_body: send ? text : null });
    const out = sendOutcome(answer);
    if (out === "unsure") return check(send);
    setBusy("");
    if (out === "sent") return finish(send ? "Message queued to send." : "Dismissed. Nothing was sent.");
    if (/ALREADY_DECIDED/.test(answer.error.message ?? "")) return finish(ERRORS.ALREADY_DECIDED);
    setError(say(answer.error));
  }
  const locked = Boolean(busy) || Boolean(unsure) || !canWrite;

  return (
    <div className={compact ? "tw:flex tw:flex-col tw:gap-2 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-dashed tw:border-border tw:p-3 tw:text-sm" : "tw:flex tw:flex-col tw:gap-2 tw:p-4"} role="group" aria-label={`Suggested message to ${who}`}>
      {compact ? <p className="tw:m-0 tw:text-xs tw:font-semibold">Suggested by {receptionist}</p>
        : <div><p className="tw:m-0 tw:font-semibold">{who}</p><p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{draft.reason ? `${draft.reason} · ` : ""}{timeAgoLabel(draft.created_at)}</p></div>}
      {editing ? (
        <>
          <Textarea rows={3} maxLength={MOST} value={text} readOnly={locked} aria-label={`Message to ${who}`} onChange={(e) => saveDraft(key, { body: e.target.value, edited: true })} />
          <p className="tw:m-0 tw:text-xs tw:text-muted-foreground tw:tabular-nums">{text.length} of {MOST}</p>
        </>
      ) : <p className="tw:m-0 tw:break-words tw:whitespace-pre-wrap">{text}</p>}
      {error && <Notice role="alert" tone="warning" icon="error">{error}</Notice>}
      {unsure && <Notice tone="warning" icon="help" action={<Button variant="outline" size="sm" disabled={Boolean(busy)} onClick={() => { setBusy("check"); check(unsure.send); }}>Check again</Button>}>We didn't get an answer, so this may or may not have been queued. Check again: it can't go twice.</Notice>}
      {canWrite && <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">
        <Button disabled={locked || !text.trim()} onClick={() => decide(true)}>{busy === "send" ? "Sending…" : "Send"}</Button>
        {!editing && <Button variant="outline" disabled={locked} onClick={() => setEditing(true)}>Edit</Button>}
        <Button variant="ghost" disabled={locked} onClick={() => decide(false)}>Dismiss</Button>
        <span className="tw:text-xs tw:text-muted-foreground">Goes by text or email, whichever they prefer.</span>
      </div>}
    </div>
  );
}

export function SuggestedTab({ drafts, clients, ...rest }) {
  if (!drafts.data) return <StateView state={drafts.error ? "error" : "loading"} title="The suggested messages didn't load" detail={drafts.error ? `${drafts.error} Nothing was sent.` : undefined} onRetry={drafts.reload} />;
  return (
    <>
      <p className="tw:m-0 tw:border-b tw:border-border tw:p-4 tw:text-sm tw:text-muted-foreground">{rest.receptionist} writes these when a follow up is due. Nothing is sent until you check it and press Send.</p>
      {drafts.error && <div className="tw:p-4 tw:pb-0"><Notice tone="warning" icon="history" action={<Button variant="outline" size="sm" onClick={drafts.reload}>Try again</Button>}>Couldn't refresh this list just now. It may be out of date.</Notice></div>}
      {!drafts.data.length ? <StateView state="empty" title="Nothing to review" detail={`When a follow up with one of your ${clients} is due, the suggested message shows here.`} />
        : <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:divide-y tw:divide-border tw:p-0">{drafts.data.map((d) => <li key={d.id}><SuggestionCard draft={d} onDone={drafts.reload} {...rest} /></li>)}</ul>}
    </>
  );
}
