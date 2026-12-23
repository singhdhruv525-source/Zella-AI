import { useEffect, useLayoutEffect, useRef, useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Avatar, AvatarFallback } from "@/components/ui/avatar";
import { Button } from "@/components/ui/button";
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";
import { Input } from "@/components/ui/input";
import { Notice } from "@/components/zv/Notice.jsx";
import { StateView } from "@/components/zv/StateView.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { initials, personName } from "../BusinessUI";
import { explain, useLoad } from "../BusinessShared";
import { formatPhone } from "../lib/format";
import { replyBlock, threadFrom } from "../crm/inbox";
import { PAYMENT_STOP_READ_ONLY } from "../paymentStop";
import { supabase } from "../supabase";
import { ChipSelect } from "../ui/ChipSelect.jsx";
import { Composer } from "./Composer";
import { consentWords, conversationWords, deliveryOf, draftKey, isUnread, listName, mergeMessages, messageTime, ownWords, saveDraft, standing, threadItems } from "./messageModel";
import { oneColumn } from "./oneColumn";
import { SuggestionCard } from "./Suggested";
import { useDraft } from "./useDraft";

const ITEM = "tw:min-h-[var(--zella-tap-min)]";
const THREAD_PAGE = 100;
const scrolls = (box) => (box && oneColumn() ? document.scrollingElement : box);

function Bubble({ m, tz, customer, receptionist, nameOf, delivery, say }) {
  const when = <time dateTime={m.created_at}>{messageTime(m.created_at, tz)}</time>;
  if (m.sender_type === "system") {
    // the receptionist handed it over: why, and the note it left for the team (sql/zella_ai_texting.sql)
    if (m.metadata?.ai_handover) {
      return (
        <Alert role="note" className="tw:border-[var(--zella-warning-border)] tw:bg-[var(--zella-warning-bg)]">
          <Icon name="support_agent" /><AlertTitle className="tw:line-clamp-none">{say(m.content)}</AlertTitle>
          <AlertDescription>{m.metadata.note && <p className="tw:m-0 tw:break-words"><span className="tw:font-medium">{receptionist}'s note: </span>{m.metadata.note}</p>}<p className="tw:m-0 tw:text-xs">{when}</p></AlertDescription>
        </Alert>
      );
    }
    return <p className="tw:m-0 tw:text-center tw:text-xs tw:text-muted-foreground">{say(m.content)} {when}</p>;
  }
  const mine = m.sender_type !== "customer";
  const who = !mine ? customer : m.sender_type === "ai" ? `${receptionist} (AI)` : nameOf[m.metadata?.sent_by ?? m.metadata?.user_id] ?? "Team";
  return (
    <div data-from={m.sender_type} className={`tw:flex tw:flex-col tw:gap-1 ${mine ? "tw:items-end" : "tw:items-start"}`}>
      <span className="tw:text-xs tw:text-muted-foreground"><span className="tw:font-semibold tw:text-foreground">{who}</span> · {when}</span>
      <p className={`tw:m-0 tw:max-w-[85%] tw:rounded-[var(--zella-radius-lg)] tw:px-3 tw:py-2 tw:text-sm tw:break-words tw:whitespace-pre-wrap tw:sm:max-w-[75%] ${mine ? "tw:bg-[var(--zella-primary-soft)]" : "tw:bg-secondary"}`}>{m.content}</p>
      {delivery && <span className={`tw:max-w-[85%] tw:text-xs ${delivery.tone === "danger" ? "tw:text-destructive" : "tw:text-muted-foreground"}`}>{say(delivery.text)}</span>}
    </div>
  );
}

function InternalNote({ n, tz }) {
  return (
    <div className="tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-dashed tw:border-[var(--zella-warning-border)] tw:px-3 tw:py-2 tw:text-sm">
      <p className="tw:m-0 tw:flex tw:flex-wrap tw:items-center tw:gap-1 tw:text-xs tw:text-muted-foreground"><Icon name="sticky_note_2" size="sm" /><span className="tw:font-semibold tw:text-foreground">Internal note by {n.author_name ?? "Team"}</span> · <time dateTime={n.created_at}>{messageTime(n.created_at, tz)}</time></p>
      <p className="tw:m-0 tw:break-words tw:whitespace-pre-wrap">{n.body}</p>
    </div>
  );
}

// One conversation: its messages, who answers it, what the team set on it, and the reply. Opening it marks it read.
export function ConversationPane({ c, ready, readError, onRetryRead, person, personStatus, workspace, userId, roster, integrations, live, receptionist, clientWord, clientsWord, canReply,
  suggestions, onSuggestion, canWrite, stopped, focusOnOpen, onChanged, onListChanged, onNotice, onOpenPerson, onBack, onRetrySupport }) {
  const tz = workspace.timezone;
  const say = (text) => ownWords(text, { receptionist, client: clientWord, clients: clientsWord });
  const [open, setOpen] = useState(false);   // on a phone: who answers, assignment, priority and status, folded away
  const channel = c.channel;
  const noteKey = draftKey(userId, workspace.id, c.id, "note");
  const note = useDraft(noteKey).body ?? "";
  const setNote = (body) => saveDraft(noteKey, { body });
  const [busy, setBusy] = useState("");
  const [error, setError] = useState("");
  const name = listName(personName(person), { failed: personStatus === "failed", linked: Boolean(c.customer_id) });
  const locked = Boolean(busy) || !ready || !canWrite;   // stopped, or a role that only reads: the server refuses these writes

  // ---------- The messages: the newest first read, earlier ones on request ----------
  const kept = useRef([]);
  const thread = useLoad(async () => {
    const newest = (table) => supabase.from(table).select("*").eq("conversation_id", c.id).order("created_at", { ascending: false });
    const [msgs, notes, sms, mail] = await Promise.all([
      newest("conversation_messages").limit(THREAD_PAGE + 1), supabase.from("conversation_notes").select("*").eq("conversation_id", c.id).order("created_at").limit(100),
      newest("sms_message_log").limit(300), newest("email_message_log").limit(300),
    ]);
    const read = threadFrom({ msgs, notes, sms, mail });
    kept.current = mergeMessages(kept.current, read.messages);
    const log = channel === "email" ? mail : sms;
    return { ...read, messages: kept.current, more: (msgs.data?.length ?? 0) > THREAD_PAGE, log: log.error ? null : log.data ?? [], since: log.data?.length === 300 ? log.data[299].created_at : null };
  }, [c.id]);
  const { data, error: threadError, reload } = thread;
  const [older, setOlder] = useState({ busy: false, error: "", more: null });
  async function showEarlier() {
    setOlder((o) => ({ ...o, busy: true, error: "" }));
    const { data: rows, error: failed } = await supabase.from("conversation_messages").select("*").eq("conversation_id", c.id)
      .lte("created_at", kept.current[0].created_at).order("created_at", { ascending: false }).limit(THREAD_PAGE + 1);
    if (failed) return setOlder((o) => ({ ...o, busy: false, error: explain(failed) }));
    const box = scrolls(scroller.current), below = box ? box.scrollHeight - box.scrollTop : 0;
    kept.current = mergeMessages(kept.current, rows);
    hold.current = below;   // what you were reading stays where it was
    setOlder({ busy: false, error: "", more: rows.length > THREAD_PAGE });
  }
  const messages = kept.current.length ? kept.current : data?.messages ?? [];
  const more = older.more ?? data?.more ?? false;
  // the team's notes sit where they were written; one older than the messages shown waits for "Show earlier"
  const shown = threadItems(messages, data?.notes ?? [], more);
  const lastId = shown.at(-1)?.id;
  const scroller = useRef(null);
  const hold = useRef(null);
  // the messages scroll in their own box beside the list; with one column the page does, and the reply box stays pinned
  useLayoutEffect(() => { const area = scrolls(scroller.current); if (hold.current !== null && area) { area.scrollTop = area.scrollHeight - hold.current; hold.current = null; } });

  const heading = useRef(null);
  useEffect(() => { if (focusOnOpen) heading.current?.focus({ preventScroll: true }); /* a phone shows only the conversation now */ // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  const consent = useLoad(async () => {
    if (!c.customer_id || !["sms", "email"].includes(channel)) return null;
    const res = await supabase.from("contact_consents").select("status").eq("business_id", workspace.id).eq("customer_id", c.customer_id).eq("channel", channel).eq("purpose", "transactional")
      .order("recorded_at", { ascending: false }).limit(1);
    if (res.error) throw res.error;
    return res.data?.[0]?.status ?? null;
  }, [workspace.id, c.customer_id, channel]);
  const agreed = personStatus === "ok" ? consentWords(channel, person, consent.data) : "";

  // Opening a conversation reads it. Mark unread waits for this read, so it can never land after and undo it. If the read
  // lands after you switched away, only the list is read again (its unread count), never the old conversation's details.
  const opening = useRef(null);
  useEffect(() => {
    let live = true;
    // never while stopped or for a viewer: the server refuses the write, so no "couldn't mark read" error either (CodeAnt on #888)
    if (isUnread(c) && canWrite) opening.current = supabase.rpc("zella_inbox_mark_read", { p_conversation_id: c.id, p_read: true }).then(({ error: readFailed }) => { if (readFailed) { if (live) setError(`Couldn't mark this conversation read. ${explain(readFailed)}`); } else if (live) onChanged(); else onListChanged(); }).catch(() => { if (live) setError("Couldn't mark this conversation read. Check your connection, then try again."); });
    return () => { live = false; };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [c.id]);

  async function run(key, work, message, after) {
    if (!ready) return;
    setBusy(key);
    setError("");
    // a thrown failure (no network) is a failure too, so the actions never stay locked
    let failure;
    try { ({ error: failure } = await work()); } catch (e) { failure = e; }
    if (failure) { setBusy(""); setError(explain(failure)); return; }
    onNotice(message);
    await onChanged();
    setBusy("");
    reload();
    after?.();
  }
  const update = (extra, message) => run("update", () => supabase.rpc("zella_inbox_update", { p_conversation_id: c.id, ...extra }), message);
  const addNote = (event) => {
    event.preventDefault();
    if (note.trim()) run("note", () => supabase.rpc("zella_inbox_add_note", { p_conversation_id: c.id, p_body: note.trim() }), "Note added.", () => setNote(""));
  };

  // B3-06: a reply needs the person's contact preferences and the channel's connection to be known. If either lookup
  // failed, replying waits for a retry instead of guessing (the server refuses opted-out people in any case).
  const asksNow = stopped ? { text: PAYMENT_STOP_READ_ONLY } : !canWrite ? { text: "Your role can read messages but not reply." }
    : !canReply ? { text: "Replying starts here once Zella Voice finishes an update." } : !ready ? { text: "Conversation status unavailable. Replying is paused." }
    : replyBlock({ channel, person, personStatus, integrations }) ?? (consent.data === "opted_out" ? { text: `This person opted out of ${channel === "sms" ? "texts" : "emails"}, so you can't reply here.` } : null);

  // A refresh checks them again. Until it answers, a reply box that was open stays (with its keyboard on a phone); a failure
  // or an opt out closes it, and the server decides in any case.
  const settled = Boolean(data) && !consent.loading && personStatus !== "loading" && integrations.status !== "loading" && (ready || Boolean(readError));
  const [first, setFirst] = useState({ settled: false, blocked: true });
  if (settled && (!first.settled || first.blocked !== Boolean(asksNow))) setFirst({ settled: true, blocked: Boolean(asksNow) });
  const blocked = !settled && !first.blocked && canWrite && canReply ? null : asksNow;
  // the end of the conversation is in view when it opens and when something is added
  useLayoutEffect(() => { const area = scrolls(scroller.current); if (area) area.scrollTop = area.scrollHeight; }, [lastId, suggestions.length, first.settled]);

  // Contact buttons open the person's own phone or mail app, only where they have not opted out (NN-8), and only once their
  // preferences have loaded: while they load or fail, an older copy may predate an opt out.
  const fresh = personStatus === "ok" && Boolean(person) && !person.do_not_contact;
  const contact = [
    fresh && person.phone && !person.do_not_call && ["call", "Call", `tel:${person.phone}`],
    fresh && person.phone && !person.do_not_sms && ["sms", "Text", `sms:${person.phone}`],
    fresh && person.email && !person.do_not_email && ["mail", "Email", `mailto:${person.email}`],
  ].filter(Boolean);
  // unread means a customer message newer than the last read, so Mark unread only works where the customer wrote
  const canUnread = canWrite && c.last_inbound_at && !isUnread(c);
  const channelLive = (channel === "email" ? live?.emails : live?.texts) ?? null;
  const closed = c.status === "closed";
  const markDone = () => update({ p_status: closed ? "open" : "closed" }, closed ? "Opened again." : "Marked done.");
  const doneWord = closed ? "Reopen" : "Mark done";
  const assignee = c.assigned_to ? roster.nameOf[c.assigned_to] : null;

  return (
    <section aria-label={`Conversation with ${name}`} className="tw:flex tw:min-w-0 tw:flex-1 tw:flex-col tw:lg:min-h-0">
      <header className="tw:flex tw:items-center tw:justify-between tw:gap-3 tw:border-b tw:border-border tw:p-4 tw:max-lg:sticky tw:max-lg:top-16 tw:max-lg:z-[2] tw:max-lg:bg-card tw:max-lg:px-2 tw:max-lg:py-2">
        <div className="tw:flex tw:min-w-0 tw:items-center tw:gap-2">
          <Button variant="ghost" size="icon" className="tw:lg:hidden" aria-label="Back to the list" onClick={onBack}><Icon name="arrow_back" size="sm" /></Button>
          <div className="tw:min-w-0">
            <h2 ref={heading} tabIndex={-1} className="tw:m-0 tw:text-base tw:font-semibold tw:break-words tw:outline-none">{name}</h2>
            <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">
              {conversationWords(channel)}{agreed && <> · <span className={agreed.startsWith("Opted out") ? "tw:text-destructive" : ""}>{agreed}</span></>}
              {/* one person's own conversation, not a list: the number is all there is to know them by */}
              {person?.phone && name === "No name yet" ? ` · ${formatPhone(person.phone)}` : ""}
            </p>
            {c.subject && <p className="tw:m-0 tw:text-sm tw:break-words">{c.subject}</p>}
          </div>
        </div>
        <div className="tw:flex tw:shrink-0 tw:items-center tw:gap-2">
          {contact.map(([icon, word, href]) => <Button key={word} asChild variant="outline" size="icon" className="tw:max-lg:hidden"><a href={href} aria-label={`${word} ${name}`} title={word}><Icon name={icon} size="sm" /></a></Button>)}
          {person && <Button variant="outline" className="tw:max-lg:hidden" onClick={() => onOpenPerson(person.id)}>Open {clientWord}</Button>}
          {canWrite && <Button variant="outline" className="tw:max-lg:hidden" disabled={locked} onClick={markDone}>{doneWord}</Button>}
          {(canUnread || person || canWrite) && (
            <DropdownMenu>
              <DropdownMenuTrigger asChild><Button variant="outline" size="icon" className={canUnread ? "" : "tw:lg:hidden"} aria-label={`More actions for ${name}`}><Icon name="more_vert" size="sm" /></Button></DropdownMenuTrigger>
              <DropdownMenuContent align="end">
                {person && <DropdownMenuItem className={`${ITEM} tw:lg:hidden`} onSelect={() => onOpenPerson(person.id)}><Icon name="person" size="sm" />Open {clientWord}</DropdownMenuItem>}
                {canWrite && <DropdownMenuItem className={`${ITEM} tw:lg:hidden`} disabled={locked} onSelect={markDone}><Icon name="check" size="sm" />{doneWord}</DropdownMenuItem>}
                {canUnread && <DropdownMenuItem className={ITEM} disabled={locked} onSelect={() => run("unread", async () => { await opening.current; return supabase.rpc("zella_inbox_mark_read", { p_conversation_id: c.id, p_read: false }); }, "Marked unread.")}><Icon name="mark_email_unread" size="sm" />Mark unread</DropdownMenuItem>}
              </DropdownMenuContent>
            </DropdownMenu>
          )}
        </div>
      </header>

      <div className="tw:flex tw:items-center tw:gap-2 tw:border-b tw:border-border tw:px-2 tw:py-1 tw:lg:hidden">
        <button type="button" aria-expanded={open} aria-controls={`handling-${c.id}`} onClick={() => setOpen(!open)}
          className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:min-w-0 tw:flex-1 tw:items-center tw:gap-2 tw:rounded-[var(--zella-radius-control)] tw:px-2 tw:text-left tw:text-sm tw:outline-none tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring">
          <span className="tw:min-w-0 tw:flex-1 tw:break-words">{standing(c, { receptionist, assignee })}</span><Icon name={open ? "expand_less" : "expand_more"} size="sm" />
        </button>
        {contact.map(([icon, word, href]) => <Button key={word} asChild variant="outline" size="icon"><a href={href} aria-label={`${word} ${name}`} title={word}><Icon name={icon} size="sm" /></a></Button>)}
      </div>
      <div id={`handling-${c.id}`} className={`tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-x-4 tw:gap-y-2 tw:border-b tw:border-border tw:px-4 tw:py-2 ${open ? "" : "tw:max-lg:hidden"}`}>
        <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">
          {closed ? <StatusBadge>Closed</StatusBadge>
            : c.ai_handled ? <StatusBadge tone="info">{`${receptionist} (AI) is answering`}</StatusBadge>
            : c.handover_at ? <span title={messageTime(c.handover_at, tz)}><StatusBadge tone="warning">A person took over</StatusBadge></span>
            : <StatusBadge>Your team replies to this one</StatusBadge>}
          {canWrite && <Button variant="outline" size="sm" disabled={locked}
            onClick={() => run("handover", () => supabase.rpc("zella_inbox_handover", { p_conversation_id: c.id, p_to_ai: !c.ai_handled }), c.ai_handled ? `You took over from ${receptionist}.` : c.handover_at ? `Handed back to ${receptionist}.` : `Handed to ${receptionist}.`)}>
            {c.ai_handled ? "Take over" : c.handover_at ? `Hand back to ${receptionist}` : `Hand to ${receptionist}`}
          </Button>}
        </div>
        <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">
          <ChipSelect label="Assigned to" value={c.assigned_to ?? ""} disabled={locked} missing="Team member"
            lead={assignee ? <span className="tw:text-xs tw:font-semibold">{initials(assignee)}</span> : <Icon name="person_add" size="sm" />}
            options={[["", "Unassigned"], ...roster.list.map((m) => [m.user_id, m.name])]}
            onChange={(v) => update(v ? { p_assign_to: v } : { p_unassign: true }, "Assignment saved.")} />
          <ChipSelect label="Priority" value={c.priority ?? "normal"} disabled={locked}
            tone={c.priority === "urgent" ? "danger" : c.priority === "high" ? "warning" : ""} lead={<Icon name="flag" size="sm" />}
            options={[["normal", "Normal"], ["high", "High"], ["urgent", "Urgent"]]}
            onChange={(v) => update({ p_priority: v }, "Priority saved.")} />
          <ChipSelect label="Status" value={c.status} disabled={locked}
            tone={c.status === "open" ? "info" : c.status === "pending" ? "warning" : "success"} lead={<span className="zv-chip-dot" />}
            options={[["open", "Open"], ["pending", "Waiting on them"], ["closed", "Closed"]]}
            onChange={(v) => update({ p_status: v }, "Status saved.")} />
        </div>
      </div>

      <div className="tw:flex tw:flex-col tw:gap-2 tw:px-4 tw:empty:hidden tw:[&>*]:mt-3">
        {!ready && readError && <Notice tone="warning" icon="warning" action={<Button variant="outline" size="sm" onClick={onRetryRead}>Try again</Button>}>{`Couldn't check this conversation's status. ${readError}`}</Notice>}
        {error && <Notice role="alert" tone="warning" icon="error">{error}</Notice>}
        {threadError && data && <Notice tone="warning" icon="warning" action={<Button variant="outline" size="sm" onClick={reload}>Try again</Button>}>{`Couldn't refresh the messages. ${threadError}`}</Notice>}
        {data?.partial && <Notice tone="warning" icon="warning" action={<Button variant="outline" size="sm" onClick={reload}>Try again</Button>}>{data.notesFailed ? "Some messages or internal notes couldn't be loaded." : "Some messages couldn't be loaded."}</Notice>}
      </div>

      <div ref={scroller} tabIndex={oneColumn() ? undefined : 0} role="region" aria-label="Messages" className="tw:flex tw:min-h-48 tw:flex-1 tw:flex-col tw:gap-4 tw:p-4 tw:outline-none tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring tw:focus-visible:ring-inset tw:lg:overflow-y-auto">
        {!data ? <StateView state={threadError ? "error" : "loading"} title="The messages didn't load" onRetry={reload} /> : (
          <>
            {more && <Button variant="ghost" size="sm" className="tw:self-center" disabled={older.busy} onClick={showEarlier}>{older.busy ? "Loading…" : "Show earlier messages"}</Button>}
            {older.error && <p role="alert" className="tw:m-0 tw:text-center tw:text-sm tw:text-destructive">Couldn't load earlier messages. {older.error}</p>}
            {!shown.length && <p className="tw:m-auto tw:text-sm tw:text-muted-foreground">{data.partial ? "No messages to show." : "No messages yet."}</p>}
            {shown.map((m) => m.note ? <InternalNote key={m.id} n={m} tz={tz} /> : <Bubble key={m.id} m={m} tz={tz} customer={name} receptionist={receptionist} nameOf={roster.nameOf} say={say}
              delivery={deliveryOf(m, { log: data.log, since: data.since, live: channelLive })} />)}
          </>
        )}
        {canWrite && !blocked && suggestions.map((s) => <SuggestionCard key={s.id} draft={s} compact receptionist={receptionist} userId={userId} workspace={workspace} onDone={() => { onSuggestion(); reload(); }} onNotice={onNotice} />)}
      </div>

      {canWrite && (
        <details className="tw:border-t tw:border-border tw:px-4" open={Boolean(note) || undefined}>
          <summary className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:items-center tw:gap-2 tw:text-sm tw:font-medium tw:outline-none tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring"><Icon name="sticky_note_2" size="sm" />Add an internal note</summary>
          <form className="tw:flex tw:items-center tw:gap-2 tw:pb-3" onSubmit={addNote}>
            <Input value={note} onChange={(e) => setNote(e.target.value)} placeholder="Customers never see this" aria-label="Internal note" className="tw:min-h-[var(--zella-tap-min)] tw:min-w-0 tw:flex-1" />
            <Button type="submit" variant="outline" disabled={!note.trim() || locked}>Add note</Button>
          </form>
        </details>
      )}
      {blocked ? (
        <div data-blocked className="pn-pin tw:bg-card tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:border-t tw:border-border tw:p-4 tw:text-sm tw:text-muted-foreground"><p className="tw:m-0">{blocked.text}</p>{blocked.retry && <Button variant="outline" size="sm" onClick={onRetrySupport}>Try again</Button>}</div>
      ) : (
        <Composer className="pn-pin tw:max-lg:bg-card tw:max-lg:p-3" id={draftKey(userId, workspace.id, c.id)} channel={channel} label={`Reply to ${name}`} subjectHint={c.subject}
          hint={channelLive === false ? `${channel === "email" ? "Emails" : "Texts"} aren't live yet, so this is saved here and not delivered.` : c.ai_handled ? `Replying also takes over from ${receptionist}.` : `Replies follow the ${clientWord}'s consent and contact hours.`}
          send={(request, d) => supabase.rpc("zella_message_send", { p_business_id: workspace.id, p_request_id: request, p_conversation_id: c.id, p_body: d.body.trim(), p_subject: channel === "email" ? d.subject?.trim() || null : null })}
          onSent={async () => { onNotice("Reply queued to send."); await onChanged(); reload(); }} />
      )}
    </section>
  );
}

export const PersonAvatar = ({ name, known }) => <Avatar className="tw:size-9"><AvatarFallback>{known ? initials(name) : <Icon name="person" size="sm" />}</AvatarFallback></Avatar>;
