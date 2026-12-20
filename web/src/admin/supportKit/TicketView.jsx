// One support ticket in the UI Kit (owner, 20 Dec 2026, from the approved mock-up): the conversation with the business
// (a reply waits 10 seconds with Undo before it is sent), internal notes, the ticket's status, priority, category and
// assignee, the business link, and support access from the ticket.
import { useEffect, useMemo, useState } from "react";
import { Alert, AlertDescription } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Textarea } from "@/components/ui/textarea";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { formatDateTime } from "../../ownerFormat";
import { businessHoursText } from "../../adminAccess";
import { CATEGORIES, PRIORITIES, STATUSES, categoryText } from "../../supportLabels";
import { TAP, assigneeText, replyCountdownText, secondsLeft } from "./supportWords.js";
import { SupportAccess } from "./SupportAccess.jsx";

const H2 = ({ children }) => <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">{children}</h2></CardTitle>;
// "First reply: within a business hour." / "First reply: after 2.5 business hours."
const firstReplyText = (h) => (Number.isFinite(h) && h < 1 ? "First reply: within a business hour." : `First reply: after ${businessHoursText(h)}.`);

function replyTimeLine(t, timesKnown, goalHours) {
  if (!timesKnown) return { text: "Reply times aren't recorded yet.", tone: null };
  if (t.firstResponseHours !== null && t.firstResponseHours !== undefined) return { text: firstReplyText(t.firstResponseHours), tone: null };
  const age = businessHoursText(t.ageHours) || "under a business hour";
  return t.overdue === true
    ? { text: `No reply for ${age}, past the ${goalHours} business hour goal.`, tone: "danger" }
    : { text: `No reply yet: open for ${age}.`, tone: null };
}

function Field({ id, label, children }) {
  return <div className="tw:grid tw:gap-1"><Label htmlFor={id}>{label}</Label>{children}</div>;
}

export function TicketView({ ticket: t, data, busy, onBack, onOpenBusiness, onUpdate, note, setNote, reply, setReply, pendingReply, onSendReply, onUndoReply }) {
  const timesKnown = data?.conversations === true;
  const line = replyTimeLine(t, timesKnown, data?.supportHours?.first_response_hours ?? 4);
  const listed = CATEGORIES.some(([k]) => k === t.category);
  // the countdown of a reply waiting for its Undo window, redrawn twice a second while it waits
  const [, setTick] = useState(0);
  useEffect(() => {
    if (!pendingReply) return undefined;
    const timer = setInterval(() => setTick((n) => n + 1), 500);
    return () => clearInterval(timer);
  }, [pendingReply]);
  // what the screen reader hears once: the seconds left when the reply box appears (less after reopening the ticket)
  const leftAtStart = useMemo(() => (pendingReply ? secondsLeft(pendingReply.deadline) : 0), [pendingReply?.deadline]);
  const assignees = data?.assignees ?? [];
  const assignedKnown = !t.assigned_to || assignees.some((a) => a.id === t.assigned_to);

  return (
    <div className="tw:flex tw:flex-col tw:gap-3">
      <Button variant="ghost" className={`${TAP} tw:self-start`} onClick={onBack}><Icon name="arrow_back" size="sm" /> All tickets</Button>
      <div className="tw:grid tw:gap-3 tw:lg:grid-cols-[1.4fr_1fr]">
        <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-3">
          <Card>
            <CardHeader>
              <CardTitle><h2 tabIndex={-1} data-view-heading className="tw:m-0 tw:text-base tw:font-semibold tw:outline-none">{t.subject}</h2></CardTitle>
              <CardDescription>
                {[t.business_name, t.category ? categoryText(t.category) : "", `Opened ${formatDateTime(t.created_at)}${t.creator ? ` by ${t.creator}` : ""}`].filter(Boolean).join(". ")}.
              </CardDescription>
              {line.tone && <CardAction><StatusBadge tone="danger">No reply yet</StatusBadge></CardAction>}
            </CardHeader>
            <CardContent className="tw:flex tw:flex-col tw:gap-3 tw:text-sm">
              <p className={`tw:m-0 tw:text-xs ${line.tone ? "tw:text-[var(--zella-danger)]" : "tw:text-muted-foreground"}`}>{line.text}</p>
              {t.description && <div className="tw:whitespace-pre-wrap tw:break-words tw:rounded-[var(--zella-radius-control)] tw:bg-muted tw:p-3"><div className="tw:text-xs tw:text-muted-foreground">The business asked</div>{t.description}</div>}
              <h3 className="tw:m-0 tw:text-sm tw:font-semibold">Conversation with the business</h3>
              {!timesKnown ? (
                <p className="tw:m-0 tw:text-muted-foreground">Conversations with businesses aren't switched on yet.</p>
              ) : t.messages?.length ? (
                <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-2 tw:p-0">
                  {t.messages.map((m, i) => (
                    <li key={i} className={`tw:whitespace-pre-wrap tw:break-words tw:rounded-[var(--zella-radius-control)] tw:p-3 ${m.side === "zella" ? "tw:border tw:border-border" : "tw:bg-muted"}`}>
                      <div className="tw:text-xs tw:text-muted-foreground">{m.side === "zella" ? `Zella Voice (${m.author ?? "support"})` : t.business_name}, {formatDateTime(m.created_at)}</div>
                      {m.text}
                    </li>
                  ))}
                </ul>
              ) : <p className="tw:m-0 tw:text-muted-foreground">No replies yet.</p>}
              {pendingReply && (
                <div className="tw:whitespace-pre-wrap tw:break-words tw:rounded-[var(--zella-radius-control)] tw:border tw:border-[var(--zella-warning-border)] tw:bg-[var(--zella-warning-bg)] tw:p-3">
                  <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2">
                    {/* said once to a screen reader; the countdown ticks every second, so it stays out of the live region */}
                    <span role="status" className="tw:sr-only">{`${replyCountdownText(leftAtStart)}. Choose Undo to stop it.`}</span>
                    <span className="tw:text-xs" aria-hidden="true">{replyCountdownText(secondsLeft(pendingReply.deadline))}</span>
                    <Button size="sm" variant="outline" className={TAP} onClick={onUndoReply}>Undo</Button>
                  </div>
                  {pendingReply.text}
                </div>
              )}
              {timesKnown && (
                <>
                  <div className="tw:grid tw:gap-2">
                    <Label htmlFor={`reply-${t.id}`}>Reply to the business</Label>
                    <Textarea id={`reply-${t.id}`} rows={3} maxLength={4000} value={reply} placeholder="The business will see this" onChange={(e) => setReply(e.target.value)} aria-describedby={`reply-help-${t.id}`} />
                    <span id={`reply-help-${t.id}`} className="tw:text-xs tw:text-muted-foreground">The business sees this in its dashboard. You have 10 seconds to undo after Send.</span>
                  </div>
                  <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">
                    <Button className={TAP} disabled={Boolean(pendingReply) || !reply.trim() || reply.length > 4000} onClick={() => onSendReply(reply)}>Send reply</Button>
                    {pendingReply && <span className="tw:text-xs tw:text-muted-foreground">One reply at a time: this one waits for the reply above.</span>}
                  </div>
                </>
              )}
            </CardContent>
          </Card>
          <Card>
            <CardHeader><H2>Internal notes</H2><CardDescription>Only Zella Voice staff see these.</CardDescription></CardHeader>
            <CardContent className="tw:flex tw:flex-col tw:gap-2 tw:text-sm">
              {t.notes?.length ? (
                <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-2 tw:p-0">
                  {t.notes.map((n, i) => (
                    <li key={i} className="tw:whitespace-pre-wrap tw:break-words"><span className="tw:text-xs tw:text-muted-foreground">{n.author ?? "Someone on the team"}, {formatDateTime(n.created_at)}: </span>{n.text}</li>
                  ))}
                </ul>
              ) : <p className="tw:m-0 tw:text-muted-foreground">No notes yet.</p>}
              <Label htmlFor={`note-${t.id}`} className="tw:sr-only">Add a note</Label>
              <Textarea id={`note-${t.id}`} rows={2} value={note} placeholder="Add a note for the Zella Voice team" onChange={(e) => setNote(e.target.value)} />
              <Button variant="outline" className={`${TAP} tw:self-start`} disabled={busy || !note.trim()} onClick={() => onUpdate({ note })}>{busy ? "Saving" : "Add note"}</Button>
            </CardContent>
          </Card>
        </div>
        <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-3">
          <Card>
            <CardHeader><H2>Ticket</H2></CardHeader>
            <CardContent className="tw:grid tw:gap-3">
              <Field id={`st-${t.id}`} label="Status">
                <NativeSelect id={`st-${t.id}`} value={t.status} disabled={busy} onChange={(e) => onUpdate({ status: e.target.value })}>
                  {STATUSES.map(([k, v]) => <NativeSelectOption key={k} value={k}>{v}</NativeSelectOption>)}
                </NativeSelect>
              </Field>
              <Field id={`pr-${t.id}`} label="Priority">
                <NativeSelect id={`pr-${t.id}`} value={t.priority} disabled={busy} onChange={(e) => onUpdate({ priority: e.target.value })}>
                  {PRIORITIES.map(([k, v]) => <NativeSelectOption key={k} value={k}>{v}</NativeSelectOption>)}
                </NativeSelect>
              </Field>
              <Field id={`cat-${t.id}`} label="Category">
                <NativeSelect id={`cat-${t.id}`} value={listed ? t.category : ""} disabled={busy} onChange={(e) => e.target.value && onUpdate({ category: e.target.value })}>
                  {!listed && <NativeSelectOption value="" disabled>{t.category ? `${categoryText(t.category)} (choose one from the list)` : "Choose"}</NativeSelectOption>}
                  {CATEGORIES.map(([k, v]) => <NativeSelectOption key={k} value={k}>{v}</NativeSelectOption>)}
                </NativeSelect>
              </Field>
              <Field id={`as-${t.id}`} label="Assigned to">
                <NativeSelect id={`as-${t.id}`} value={t.assigned_to ?? ""} disabled={busy} onChange={(e) => onUpdate({ assignedTo: e.target.value })}>
                  <NativeSelectOption value="">Not assigned</NativeSelectOption>
                  {!assignedKnown && <NativeSelectOption value={t.assigned_to}>{t.assignee || "Someone who can't work tickets now"}</NativeSelectOption>}
                  {assignees.map((a) => <NativeSelectOption key={a.id} value={a.id}>{assigneeText(a)}</NativeSelectOption>)}
                </NativeSelect>
              </Field>
              <Button variant="outline" className={TAP} onClick={() => onOpenBusiness(t.business_id)}><Icon name="storefront" size="sm" /> Open {t.business_name}</Button>
            </CardContent>
          </Card>
          <SupportAccess ticket={t} />
        </div>
      </div>
    </div>
  );
}

// Errors and notices above the ticket or the list
export function ErrorNote({ error }) {
  if (!error) return null;
  return <Alert variant="destructive" role="alert"><Icon name="error" size="sm" /><AlertDescription>{error}</AlertDescription></Alert>;
}
