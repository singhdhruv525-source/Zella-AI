import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Textarea } from "@/components/ui/textarea";
import { Notice } from "@/components/zv/Notice.jsx";
import { Icon } from "@/Icon";
import { explain } from "../BusinessShared";
import { lengthHint, saveDraft, sendDraft, sendWords } from "./messageModel";
import { useDraft } from "./useDraft";

// Writing one message. What is typed lives under id (messageModel.js), so it is there again after leaving; a send with no
// answer keeps it locked until it is known whether it went (never a second message, never "failed").
//   send(request, draft) makes the call; onSent(answer) runs once it is queued; tools(add, locked): buttons beside Send, add(text) adds to the message
export function Composer({ id, channel, label, subjectHint, hint, send, onSent, disabled, tools, className = "" }) {
  const d = useDraft(id);
  const sending = d.state === "sending", unsure = d.state === "unsure", locked = sending || unsure;
  const submit = async (event) => {
    event.preventDefault();
    if (!d.body?.trim() || disabled) return;
    const r = await sendDraft(id, (request) => send(request, d), { words: (error) => sendWords(error, explain) });
    if (r?.result === "sent") await onSent(r.data);
  };
  const add = (text) => saveDraft(id, { body: [d.body?.trimEnd(), text].filter(Boolean).join(" "), error: "" });
  const length = channel === "sms" ? lengthHint(d.body ?? "") : "";
  return (
    <form onSubmit={submit} className={`tw:flex tw:flex-col tw:gap-2 ${className}`}>
      {d.error && <Notice role="alert" tone="warning" icon="error">{d.error}</Notice>}
      {unsure && <Notice tone="warning" icon="help" action={<Button type="submit" variant="outline" size="sm">Check again</Button>}>We didn't get an answer, so this may or may not have been queued. Check again before writing another: it can't go twice.</Notice>}
      {channel === "email" && <Input value={d.subject ?? ""} disabled={locked} onChange={(e) => saveDraft(id, { subject: e.target.value })} placeholder={subjectHint || "Subject"} aria-label="Subject" className="tw:min-h-[var(--zella-tap-min)]" />}
      <Textarea rows={1} value={d.body ?? ""} readOnly={locked} aria-busy={sending} onChange={(e) => saveDraft(id, { body: e.target.value, error: "" })} placeholder={channel === "email" ? "Type an email" : "Type a message"} aria-label={label} className="tw:max-h-48 tw:min-h-[var(--zella-tap-min)]" />
      <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-x-1 tw:gap-y-2">
        {tools?.(add, locked)}
        <span className="tw:ms-auto tw:pe-1 tw:text-xs tw:text-muted-foreground" aria-live="polite">{length}</span>
        <Button type="submit" disabled={!d.body?.trim() || locked || disabled}><Icon name="send" size="sm" />{sending ? "Sending…" : "Send"}</Button>
      </div>
      {hint && <p className="tw:m-0 tw:text-xs tw:text-muted-foreground">{hint}</p>}
    </form>
  );
}
