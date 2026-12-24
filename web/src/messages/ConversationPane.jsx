import { useEffect, useLayoutEffect, useRef, useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Avatar, AvatarFallback } from "@/components/ui/avatar";
import { Button } from "@/components/ui/button";
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuRadioGroup, DropdownMenuRadioItem, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";
import { Textarea } from "@/components/ui/textarea";
import { Notice } from "@/components/zv/Notice.jsx";
import { StateView } from "@/components/zv/StateView.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { initials, personName } from "../BusinessUI";
import { explain, plural, useLoad } from "../BusinessShared";
import { formatDay, formatTime } from "../businessTime";
import { NewTaskModal } from "../tasks/TaskPanel";
import { whatHappened, whenWords, lengthWords } from "../calls/callWords";
import { countOf, rowsOf } from "../home/useCard";
import { formatPhoneUs } from "../lib/format";
import { replyBlock, threadFrom } from "../crm/inbox";
import { PAYMENT_STOP_READ_ONLY } from "../paymentStop";
import { supabase } from "../supabase";
import { Composer } from "./Composer";
import { SavedReplies } from "./SavedReplies";
import { answering, consentWords, conversationWords, deliveryOf, draftKey, isUnread, listName, mergeMessages, messageTime, ownWords, saveDraft, sentWords, threadItems } from "./messageModel";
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
      <p className="tw:m-0 tw:flex tw:flex-wrap tw:items-center tw:gap-1 tw:text-xs tw:text-muted-foreground"><Icon name="sticky_note_2" size="sm" /><span className="tw:font-semibold tw:text-foreground">Internal note by {n.author_name ?? "your team"}</span> · <time dateTime={n.created_at}>{messageTime(n.created_at, tz)}</time></p>
      <p className="tw:m-0 tw:break-words tw:whitespace-pre-wrap">{n.body}</p>
    </div>
  );
}

// A call with the same person, among the messages: one story, with the call a press away.
function CallLine({ call, tz, receptionist, href, onOpen }) {
  const who = call.direction === "outbound" ? "Outgoing call" : call.status === "missed" ? "Missed call" : `Call answered by ${call.ai_handled ? receptionist : "your team"}`;
  const body = <><Icon name="call" size="sm" /><span className="tw:min-w-0 tw:flex-1"><span className="tw:block tw:font-medium">{who}{call.duration_seconds > 0 ? `, ${lengthWords(call.duration_seconds)}` : ""}</span><span className="tw:line-clamp-2 tw:text-xs tw:text-muted-foreground">{whenWords(call.created_at, tz)}{call.summary?.trim() ? `. ${whatHappened(call)}` : ""}</span></span></>;
  const box = "tw:flex tw:min-h-[var(--zella-tap-min)] tw:shrink-0 tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-md)] tw:border tw:border-border tw:px-3 tw:py-2 tw:text-sm tw:text-foreground";
  return href ? <a href={href} onClick={(e) => { if (e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return; e.preventDefault(); onOpen(href); }} className={`${box} tw:no-underline tw:outline-none tw:hover:bg-secondary/60 tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring`}>{body}<span className="tw:shrink-0 tw:font-medium">Open call</span></a> : <div className={box}>{body}</div>;
}

// One conversation, in the Calls layout (D-369): what to do on top, who it is and who answers, their next visit, the messages with the
// calls and the team's notes among them, what the receptionist suggests, and the reply. Opening it marks it read; auto: it is only the
// first of the list, nobody opened it, so it isn't.
export function ConversationPane({ c, ready, readError, onRetryRead, person, personStatus, workspace, userId, roster, integrations, live, receptionist, clientWord, clientsWord, canReply,
  suggestions, onSuggestion, canWrite, canSpam, stopped, focusOnOpen, auto = false, ai, failed, callHref, onOpenCall, onBook, visitWord, onOffer, onChanged, onListChanged, onNotice, onOpenPerson, onBack, onRetrySupport }) {
  const tz = workspace.timezone;
  const say = (text) => ownWords(text, { receptionist, client: clientWord, clients: clientsWord });
  const channel = c.channel;
  const noteKey = draftKey(userId, workspace.id, c.id, "note");
  const note = useDraft(noteKey).body ?? "";
  const [noting, setNoting] = useState(Boolean(note));   // the box writes a team note instead of a reply
  const [task, setTask] = useState(false);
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
  // the same person's calls and next visit: each reads on its own, so one that fails never hides the messages
  const about = useLoad(async () => {
    if (!c.customer_id) return { calls: [], visit: null, visits: 0 };
    const [calls, next, visits] = await Promise.all([
      callHref ? rowsOf(supabase.from("calls_view").select("id, direction, status, ai_handled, summary, metadata, duration_seconds, created_at").eq("business_id", workspace.id).eq("customer_id", c.customer_id).order("created_at", { ascending: false }).limit(20)) : [],
      rowsOf(supabase.from("appointments").select("id, title, start_time").eq("business_id", workspace.id).eq("customer_id", c.customer_id).in("status", ["scheduled", "confirmed"]).gte("start_time", new Date().toISOString()).order("start_time").limit(1)),
      countOf(supabase.from("appointments").select("id", { count: "exact", head: true }).eq("business_id", workspace.id).eq("customer_id", c.customer_id).eq("status", "completed")).catch(() => 0),   // extra: without it the rest still shows
    ]);
    return { calls, visit: next[0] ?? null, visits };
  }, [workspace.id, c.customer_id, Boolean(callHref)]);
  const visit = about.data?.visit;
  // the team's notes and the calls sit where they happened; one older than the messages shown waits for "Show earlier"
  const shown = threadItems(messages, data?.notes ?? [], more, about.data?.calls);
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
    if (isUnread(c) && canWrite && !auto) opening.current = supabase.rpc("zella_inbox_mark_read", { p_conversation_id: c.id, p_read: true }).then(({ error: readFailed }) => { if (readFailed) { if (live) setError(`Couldn't mark this conversation read. ${explain(readFailed)}`); } else if (live) onChanged(); else onListChanged(); }).catch(() => { if (live) setError("Couldn't mark this conversation read. Check your connection, then try again."); });
    return () => { live = false; };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [c.id, auto]);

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
    if (note.trim()) run("note", () => supabase.rpc("zella_inbox_add_note", { p_conversation_id: c.id, p_body: note.trim() }), "Note added.", () => { setNote(""); setNoting(false); });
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
  const who = answering(c, { receptionist, assignee });
  const spam = Boolean(c.spam);
  // the receptionist can have it back where it really answers by itself (sql/zella_crm_messages.sql zella_messages_ai)
  const canHandBack = channel === "sms" && !c.ai_handled && !closed && ai?.answers;
  const handOver = () => run("handover", () => supabase.rpc("zella_inbox_handover", { p_conversation_id: c.id, p_to_ai: !c.ai_handled }), c.ai_handled ? `You took over from ${receptionist}.` : `Handed back to ${receptionist}.`);
  const markSpam = (yes) => run("spam", () => supabase.rpc("zella_conversation_mark_spam", { p_conversation_id: c.id, p_spam: yes }), yes ? "Marked as spam. Nobody gets a reply." : "Not spam. It's back in your messages.");
  const [callIcon, callWord, callLink] = contact.find(([icon]) => icon === "call") ?? [];
  const urgent = c.priority === "urgent";
  const label = "tw:max-xl:sr-only";
  const noteButton = <Button type="button" variant="ghost" aria-label="Internal note" onClick={() => setNoting(true)}><Icon name="sticky_note_2" size="sm" /><span aria-hidden="true" className="tw:max-sm:hidden">Internal note</span></Button>;
  const menu = [
    person && ["person", `Open ${clientWord}`, () => onOpenPerson(person.id)],
    ...contact.filter(([icon]) => icon !== "call").map(([icon, word, href]) => [icon, `${word} from this device`, () => { window.location.href = href; }]),
    canWrite && person && onBook && ["event", `Book ${/^[aeiou]/i.test(visitWord) ? "an" : "a"} ${visitWord}`, () => onBook({ id: person.id, name })],
    canWrite && person && ["add_task", "Create task", () => setTask(true)],
    canWrite && !spam && ["priority_high", urgent ? "Not urgent" : "Mark as urgent", () => update({ p_priority: urgent ? "normal" : "urgent" }, urgent ? "No longer urgent." : "Marked as urgent."), locked],
    canUnread && ["mark_email_unread", "Mark unread", () => run("unread", async () => { await opening.current; return supabase.rpc("zella_inbox_mark_read", { p_conversation_id: c.id, p_read: false }); }, "Marked unread."), locked],
    canSpam && !spam && ["gpp_maybe", "Mark as spam", () => markSpam(true), locked],
  ].filter(Boolean);

  return (
    <section aria-label={`Conversation with ${name}`} className="tw:flex tw:min-w-0 tw:flex-1 tw:flex-col tw:lg:min-h-0">
      <div className="tw:flex tw:min-h-14 tw:shrink-0 tw:items-center tw:gap-1 tw:border-b tw:border-border tw:bg-card tw:px-2 tw:py-1 tw:max-lg:sticky tw:max-lg:top-16 tw:max-lg:z-[2]">
        <Button variant="ghost" size="icon" className="tw:lg:hidden" aria-label="Back to the list" onClick={onBack}><Icon name="arrow_back" size="sm" /></Button>
        {spam ? canSpam && canWrite && c.spam === "review" && <Button variant="ghost" disabled={locked} onClick={() => markSpam(true)}><Icon name="block" size="sm" />Mark as spam</Button> : <>
          {canWrite && <Button variant="ghost" disabled={locked} onClick={markDone}><Icon name={closed ? "undo" : "check"} size="sm" /><span className={label}>{doneWord}</span></Button>}
          {canWrite && (
            <DropdownMenu modal={false}>
              <DropdownMenuTrigger asChild><Button variant="ghost" disabled={locked} aria-label={`Assign. Now: ${assignee ?? (c.assigned_to ? "team member" : "nobody")}`}><Icon name="person_add" size="sm" /><span aria-hidden="true" className={label}>Assign</span></Button></DropdownMenuTrigger>
              <DropdownMenuContent align="start" className="zv tw:max-h-80 tw:overflow-y-auto">
                <DropdownMenuRadioGroup value={c.assigned_to ?? ""} onValueChange={(v) => update(v ? { p_assign_to: v } : { p_unassign: true }, "Assignment saved.")}>
                  {[["", "Unassigned"], ...(c.assigned_to && !assignee ? [[c.assigned_to, "Team member"]] : []), ...roster.list.map((m) => [m.user_id, m.name])].map(([v, l]) => <DropdownMenuRadioItem key={v} value={v} className={ITEM}>{l}</DropdownMenuRadioItem>)}
                </DropdownMenuRadioGroup>
              </DropdownMenuContent>
            </DropdownMenu>
          )}
          {callLink && <Button asChild variant="ghost"><a href={callLink} aria-label={`${callWord} ${name}`}><Icon name={callIcon} size="sm" /><span aria-hidden="true" className={label}>{callWord}</span></a></Button>}
        </>}
        <span className="tw:ms-auto" />
        {spam ? canSpam && canWrite && <Button disabled={locked} onClick={() => markSpam(false)}><Icon name="undo" size="sm" />Not spam</Button>
          : canWrite && (who.who === "siva" ? <Button disabled={locked} onClick={handOver}><Icon name="front_hand" size="sm" />Take over</Button>
          : canHandBack && <Button variant="outline" disabled={locked} onClick={handOver}><Icon name="support_agent" size="sm" />Hand back to {receptionist}</Button>)}
        {menu.length > 0 && (
          <DropdownMenu modal={false}>
            <DropdownMenuTrigger asChild><Button variant="ghost" size="icon" aria-label={`More actions for ${name}`}><Icon name="more_vert" size="sm" /></Button></DropdownMenuTrigger>
            <DropdownMenuContent align="end" className="zv">{menu.map(([icon, word, act, off]) => <DropdownMenuItem key={word} className={ITEM} disabled={off} onSelect={act}><Icon name={icon} size="sm" />{word}</DropdownMenuItem>)}</DropdownMenuContent>
          </DropdownMenu>
        )}
      </div>

      <header className="tw:flex tw:shrink-0 tw:flex-wrap tw:items-center tw:gap-x-3 tw:gap-y-2 tw:border-b tw:border-border tw:px-4 tw:py-3">
        <PersonAvatar name={name} known={Boolean(person) && name !== "No name yet"} />
        <div className="tw:min-w-0 tw:flex-1 tw:basis-48">
          <h2 ref={heading} tabIndex={-1} className="tw:m-0 tw:text-base tw:font-semibold tw:break-words tw:outline-none">{name}</h2>
          {/* one person's own conversation, not a list: their number may show */}
          <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{[channel === "email" ? person?.email : person?.phone && formatPhoneUs(person.phone), person?.created_at && `${clientWord} since ${new Intl.DateTimeFormat("en-US", { month: "long", year: "numeric", timeZone: tz }).format(new Date(person.created_at))}`, about.data?.visits > 0 && plural(about.data.visits, "visit")].filter(Boolean).join(", ") || conversationWords(channel)}{agreed && <>. <span className={agreed.startsWith("Opted out") ? "tw:text-destructive" : ""}>{agreed}</span></>}</p>
          {c.subject && <p className="tw:m-0 tw:text-sm tw:break-words">{c.subject}</p>}
        </div>
        {!spam && <div className="tw:text-right tw:max-sm:w-full tw:max-sm:text-left"><StatusBadge tone={who.tone}>{who.label}</StatusBadge>{who.more && <p className="tw:m-0 tw:mt-1 tw:text-xs tw:text-muted-foreground">{who.more}</p>}</div>}
        {visit && (
          <button type="button" onClick={() => onOpenPerson(c.customer_id)} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:w-full tw:items-center tw:gap-2 tw:rounded-[var(--zella-radius-md)] tw:bg-secondary tw:px-3 tw:py-2 tw:text-left tw:text-sm tw:outline-none tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring">
            <Icon name="event" size="sm" /><span className="tw:min-w-0 tw:flex-1"><span className="tw:font-semibold">Next {visitWord}</span> {formatDay(visit.start_time, tz)} at {formatTime(visit.start_time, tz)}{visit.title ? `, ${visit.title}` : ""}</span><span className="tw:font-medium">Open</span>
          </button>
        )}
      </header>

      <div className="tw:flex tw:shrink-0 tw:flex-col tw:gap-2 tw:px-4 tw:empty:hidden tw:[&>*]:mt-3">
        {!ready && readError && <Notice tone="warning" icon="warning" action={<Button variant="outline" size="sm" onClick={onRetryRead}>Try again</Button>}>{`Couldn't check this conversation's status. ${readError}`}</Notice>}
        {error && <Notice role="alert" tone="warning" icon="error">{error}</Notice>}
        {threadError && data && <Notice tone="warning" icon="warning" action={<Button variant="outline" size="sm" onClick={reload}>Try again</Button>}>{`Couldn't refresh the messages. ${threadError}`}</Notice>}
        {data?.partial && <Notice tone="warning" icon="warning" action={<Button variant="outline" size="sm" onClick={reload}>Try again</Button>}>{data.notesFailed ? "Some messages or internal notes couldn't be loaded." : "Some messages couldn't be loaded."}</Notice>}
        {about.error && <Notice tone="warning" icon="warning" action={<Button variant="outline" size="sm" onClick={about.reload}>Try again</Button>}>Their calls and next visit couldn't be loaded.</Notice>}
        {spam && <Notice icon="gpp_maybe">{c.spam === "review" ? "This looks like spam. Nobody gets a reply until someone chooses. Don't open links in it." : "Marked as spam. Nobody gets a reply. Don't open links in it."}{!canSpam && c.spam === "review" ? " A manager can say whether it is." : ""}</Notice>}
      </div>

      <div ref={scroller} tabIndex={oneColumn() ? undefined : 0} role="region" aria-label="Messages" className="tw:flex tw:min-h-48 tw:flex-1 tw:flex-col tw:gap-4 tw:p-4 tw:outline-none tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring tw:focus-visible:ring-inset tw:lg:min-h-0 tw:lg:overflow-y-auto">
        {!data ? <StateView state={threadError ? "error" : "loading"} title="The messages didn't load" onRetry={reload} /> : (
          <>
            {more && <Button variant="ghost" size="sm" className="tw:self-center" disabled={older.busy} onClick={showEarlier}>{older.busy ? "Loading…" : "Show earlier messages"}</Button>}
            {older.error && <p role="alert" className="tw:m-0 tw:text-center tw:text-sm tw:text-destructive">Couldn't load earlier messages. {older.error}</p>}
            {!shown.length && <p className="tw:m-auto tw:text-sm tw:text-muted-foreground">{data.partial ? "No messages to show." : "No messages yet."}</p>}
            {shown.map((m) => m.call ? <CallLine key={m.id} call={m} tz={tz} receptionist={receptionist} href={callHref?.(m.id)} onOpen={onOpenCall} /> : m.note ? <InternalNote key={m.id} n={m} tz={tz} /> : <Bubble key={m.id} m={m} tz={tz} customer={name} receptionist={receptionist} nameOf={roster.nameOf} say={say}
              delivery={deliveryOf(m, { log: data.log, since: data.since, live: channelLive, tz })} />)}
          </>
        )}
        {failed}
      </div>

      {spam ? null : <div className="pn-pin tw:flex tw:shrink-0 tw:flex-col tw:gap-2 tw:border-t tw:border-border tw:bg-card tw:p-3">
        {canWrite && !blocked && !noting && suggestions.map((s) => <SuggestionCard key={s.id} draft={s} compact receptionist={receptionist} userId={userId} workspace={workspace} onDone={() => { onSuggestion(); reload(); }} onNotice={onNotice} />)}
        {onOffer && channel === "sms" && !c.ai_handled && !noting && <p className="tw:m-0 tw:flex tw:flex-wrap tw:items-center tw:gap-x-2 tw:text-sm tw:text-muted-foreground"><span>Want {receptionist} to answer texts by itself? {onOffer.price} a month.</span><Button variant="link" className="tw:px-0" onClick={onOffer.open}>See AI texting</Button></p>}
        {noting && canWrite ? (
          <form className="tw:flex tw:flex-col tw:gap-2" onSubmit={addNote}>
            <Textarea autoFocus rows={2} value={note} onChange={(e) => setNote(e.target.value)} placeholder={`Only your team sees this, never the ${clientWord}`} aria-label="Internal note" className="tw:max-h-48 tw:min-h-[var(--zella-tap-min)] tw:border-dashed" />
            <div className="tw:flex tw:justify-end tw:gap-2"><Button type="button" variant="ghost" onClick={() => setNoting(false)}>Back to the reply</Button><Button type="submit" disabled={!note.trim() || locked}>Add note</Button></div>
          </form>
        ) : blocked ? (
          <div data-blocked className="tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:text-sm tw:text-muted-foreground"><p className="tw:m-0 tw:flex-1 tw:basis-48">{blocked.text}</p>{blocked.retry && <Button variant="outline" size="sm" onClick={onRetrySupport}>Try again</Button>}{canWrite && noteButton}</div>
        ) : (
          <Composer id={draftKey(userId, workspace.id, c.id)} channel={channel} label={`Reply to ${name}`} subjectHint={c.subject}
            tools={(add, busyNow) => <><SavedReplies workspace={workspace} onPick={add} disabled={busyNow} />{noteButton}</>}
            hint={channelLive === false ? `${channel === "email" ? "Emails" : "Texts"} aren't live yet, so this is saved here and not delivered.` : ""}
            send={(request, d) => supabase.rpc("zella_message_send", { p_business_id: workspace.id, p_request_id: request, p_conversation_id: c.id, p_body: d.body.trim(), p_subject: channel === "email" ? d.subject?.trim() || null : null })}
            onSent={async (answer) => { onNotice(sentWords(answer, { what: answer?.send_after ? "Text" : "Reply", tz, live: channelLive })); await onChanged(); reload(); }} />
        )}
      </div>}
      {task && <NewTaskModal workspace={workspace} about={{ id: person.id, name }} conversation={c.id} onClose={() => setTask(false)} onSaved={(m) => { setTask(false); onNotice(m); }} />}
    </section>
  );
}

export const PersonAvatar = ({ name, known }) => <Avatar className="tw:size-11"><AvatarFallback>{known ? initials(name) : <Icon name="person" size="sm" />}</AvatarFallback></Avatar>;
