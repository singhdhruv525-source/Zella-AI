import { useEffect, useRef, useState } from "react";
import { supabase } from "./supabase";
import { Field, Icon, Pill, avatarHue, initials, personName } from "./BusinessUI";
import { ZellaLoader } from "./ui/ZellaLoader.jsx";
import { EmptyState } from "./ui/EmptyState.jsx";
import { formatDay, formatTime, timeAgoLabel, todayInput, zonedDateTime } from "./businessTime";
import { Empty, Notice, PageHead, Pager, Segment, clock, explain, loadPeople, plural, useLoad, callResult, isAnswered } from "./BusinessShared";
import { useServerPages } from "./crm/paging";
import { inboxItem, replyBlock, supportProblems, threadFrom } from "./crm/inbox";
import { recordingAllowed } from "./BusinessCalls";
import { EscalationControls, Transcript, isOpenEscalation } from "./BusinessProfile";
import { Assignee, useRoster } from "./BusinessLeads";
import ManageMenu from "./business/ManageMenu";
import { ChipSelect } from "./ui/ChipSelect.jsx";
import "./business/businessDetail.css";
import { useStopped } from "./paymentStopContext";
import { PAYMENT_STOP_READ_ONLY } from "./paymentStop";

/* One place for every conversation: a list on the left, the thread on the right.
   Texts and emails can be answered here; calls show their summary and next steps. */

const PRIORITY_TONE = { urgent: "danger", high: "warning", normal: "" };
const CHANNEL = { sms: ["sms", "Text"], email: ["mail", "Email"], webchat: ["forum", "Chat"], other: ["forum", "Message"], call: ["call", "Call"] };

export const isUnread = (c) => Boolean(c.last_inbound_at) && (!c.last_read_at || new Date(c.last_inbound_at) > new Date(c.last_read_at));
export const needsHuman = (item) => item.kind === "call"
  ? isOpenEscalation(item.call)
  : !item.convo.ai_handled && Boolean(item.convo.handover_at) && item.convo.status !== "closed";

function Bubble({ m, tz }) {
  if (m.sender_type === "system") return <p className="ba-msg-system">{m.content}</p>;
  const mine = m.sender_type !== "customer";
  return (
    <div className={`ba-msg ${mine ? "mine" : ""} ${m.sender_type}`}>
      <b>{m.sender_type === "customer" ? "Customer" : m.sender_type === "ai" ? "AI receptionist" : "Team"}</b>
      <p>{m.content}</p>
      <small>{formatDay(m.created_at, tz)}, {formatTime(m.created_at, tz)}{m.metadata?.delivery === "queued" ? ", queued to send" : ""}</small>
    </div>
  );
}

/**
 * Display a conversation and its reply, assignment, and note controls; opening an unread
 * conversation marks it read. Replies require contact and integration checks to allow them.
 * Message reads fall back to provider records when no conversation messages are available;
 * failures of all message sources show a retry notice, and note failures use an empty list.
 */
function ConversationPane({ item, person, personStatus, workspace, roster, integrations, onChanged, onListChanged, onNotice, onOpenPerson, onBack, onRetrySupport, conversationReady, conversationError, onRetryConversation }) {
  const tz = workspace.timezone;
  const c = item.convo;
  const stopped = useStopped();   // the failed payment stop: no reply, assignment or note can be saved (R12b)
  const [body, setBody] = useState("");
  const [subject, setSubject] = useState("");
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState("");
  const [error, setError] = useState("");

  const { data, error: threadError, reload } = useLoad(async () => {
    const [msgs, notes, sms, mail] = await Promise.all([
      supabase.from("conversation_messages").select("*").eq("conversation_id", c.id).order("created_at").limit(300),
      supabase.from("conversation_notes").select("*").eq("conversation_id", c.id).order("created_at").limit(100),
      supabase.from("sms_message_log").select("*").eq("conversation_id", c.id).order("created_at").limit(300),
      supabase.from("email_message_log").select("*").eq("conversation_id", c.id).order("created_at").limit(100),
    ]);
    return threadFrom({ msgs, notes, sms, mail });
  }, [c.id]);

  // Opening a conversation reads it. Mark unread waits for this read, so it can never land after and undo it. If the read
  // lands after you switched away, only the list is read again (its unread count), never the old conversation's details.
  const opening = useRef(null);
  useEffect(() => {
    let live = true;
    // never while stopped: the database refuses the write, so no "couldn't mark read" error either (CodeAnt on #888)
    if (isUnread(c) && !stopped) opening.current = supabase.rpc("zella_inbox_mark_read", { p_conversation_id: c.id, p_read: true }).then(({ error: readFailed }) => { if (readFailed) { if (live) setError(`Couldn't mark this conversation read. ${explain(readFailed)}`); } else if (live) onChanged(); else onListChanged(); }).catch(() => { if (live) setError("Couldn't mark this conversation read. Check your connection, then try again."); });
    return () => { live = false; };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [c.id]);

  async function run(key, work, message, after) {
    if (!conversationReady) return false;
    setBusy(key);
    setError("");
    // a thrown failure (no network) is a failure too, so the actions never stay locked
    let failure;
    try { ({ error: failure } = await work()); } catch (e) { failure = e; }
    if (failure) setBusy("");
    if (failure) { setError(explain(failure)); return false; }
    if (message) onNotice(message);
    await onChanged();
    setBusy("");
    reload();
    after?.();
    return true;
  }
  const update = (extra, message) => run("update", () => supabase.rpc("zella_inbox_update", { p_conversation_id: c.id, ...extra }), message);

  const channel = c.channel;
  // B3-06: a reply needs the person's contact preferences and the channel's connection to be known. If either lookup
  // failed, replying waits for a retry instead of guessing (the server refuses opted-out people in any case).
  const blockedWhy = stopped ? { text: PAYMENT_STOP_READ_ONLY } : !conversationReady ? { text: "Conversation status unavailable. Replying is paused." } : replyBlock({ channel, person, personStatus, integrations });
  const send = (event) => {
    event.preventDefault();
    if (!body.trim()) return;
    run("send", () => supabase.rpc("zella_inbox_reply", { p_conversation_id: c.id, p_body: body.trim(), p_subject: channel === "email" ? subject.trim() || null : null }), "Reply queued to send.", () => setBody(""));
  };
  const addNote = (event) => {
    event.preventDefault();
    if (!note.trim()) return;
    run("note", () => supabase.rpc("zella_inbox_add_note", { p_conversation_id: c.id, p_body: note.trim() }), "Note added.", () => setNote(""));
  };
  const name = personName(person) ?? "Unknown contact";
  const [icon, channelName] = CHANNEL[channel] ?? CHANNEL.other;
  // Contact buttons open the person's own phone or mail app, and only where they have not opted out (NN-8).
  // ...and only once this person's preferences have loaded: while they load or fail, an older copy may predate an opt out
  const fresh = personStatus === "ok";
  const canCall = fresh && Boolean(person?.phone) && !person.do_not_contact && !person.do_not_call;
  const canText = fresh && Boolean(person?.phone) && !person.do_not_contact && !person.do_not_sms;
  const canEmail = fresh && Boolean(person?.email) && !person.do_not_contact && !person.do_not_email;
  const locked = Boolean(busy) || !conversationReady || stopped;   // stopped: the database refuses these writes (R12b)
  // unread means a customer message newer than the last read, so Mark unread only works where the customer wrote
  const more = [
    ...(c.last_inbound_at && !isUnread(c) ? [{ key: "unread", label: "Mark unread", detail: "Show it as new in the list again", run: () => run("unread", async () => { await opening.current; return supabase.rpc("zella_inbox_mark_read", { p_conversation_id: c.id, p_read: false }); }, "Marked unread.") }] : []),
    ...(person ? [{ key: "profile", label: "Open profile", detail: `See everything about ${name}`, run: () => onOpenPerson(person.id) }] : []),
  ];

  return (
    <div className="ba-inbox-pane">
      <header className="ba-inbox-head">
        <button type="button" className="ba-btn sm ba-inbox-back" onClick={onBack}><Icon name="arrow_back" size="sm" />Back</button>
        <div className="ba-inbox-person">
          <span className={`ba-avatar ${avatarHue(name)}`} aria-hidden="true">{person ? initials(name) : <Icon name="person" size="sm" />}</span>
          <div>
            <strong>{person ? <button type="button" className="ba-namebtn strong" onClick={() => onOpenPerson(person.id)}>{name}</button> : name}</strong>
            <small><Icon name={icon} size="sm" />{channelName}{c.subject ? `, ${c.subject}` : ""}</small>
          </div>
        </div>
        <div className="ba-inbox-actions">
          {canCall && <a className="ba-btn sm ba-icon-btn" href={`tel:${person.phone}`} aria-label={`Call ${name}`} title="Call"><Icon name="call" size="sm" /></a>}
          {canText && <a className="ba-btn sm ba-icon-btn" href={`sms:${person.phone}`} aria-label={`Text ${name}`} title="Text"><Icon name="sms" size="sm" /></a>}
          {canEmail && <a className="ba-btn sm ba-icon-btn" href={`mailto:${person.email}`} aria-label={`Email ${name}`} title="Email"><Icon name="mail" size="sm" /></a>}
          {!stopped && more.length > 0 && <ManageMenu icon id={`convo-more-${c.id}`} label={`More actions for ${name}`} disabled={locked} items={more} />}
        </div>
      </header>
      <div className="ba-inbox-handling">
        {c.status === "closed" ? <Pill>Closed</Pill>
          : c.ai_handled ? <Pill tone="indigo">Your AI receptionist is handling this</Pill>
          : c.handover_at ? <span title={`${formatDay(c.handover_at, tz)}, ${formatTime(c.handover_at, tz)}`}><Pill tone="warning">A person took over</Pill></span>
          : <Pill>Your team replies to this one</Pill>}
        {!stopped && <button type="button" className="ba-btn sm" disabled={locked}
          onClick={() => run("handover", () => supabase.rpc("zella_inbox_handover", { p_conversation_id: c.id, p_to_ai: !c.ai_handled }), c.ai_handled ? "You took over from the AI receptionist." : c.handover_at ? "Handed back to the AI receptionist." : "Handed to the AI receptionist.")}>
          {c.ai_handled ? "Take over" : c.handover_at ? "Hand back to AI receptionist" : "Hand to AI receptionist"}
        </button>}
      </div>
      {!conversationReady && <Notice error={conversationError || "Checking conversation status…"} onRetry={onRetryConversation} />}
      {error && <p className="ba-error" role="alert">{error}</p>}
      {threadError && <Notice error={`Couldn't load this conversation's messages. ${threadError}`} onRetry={reload} />}
      {data?.partial && <Notice error={data.notesFailed ? "Some messages or internal notes couldn't be loaded." : "Some messages couldn't be loaded."} onRetry={reload} />}

      <div className="ba-inbox-props">
        <ChipSelect label="Assigned to" value={c.assigned_to ?? ""} disabled={locked} missing="Team member"
          lead={c.assigned_to && roster.nameOf[c.assigned_to] ? <span className={`ba-avatar sm ${avatarHue(roster.nameOf[c.assigned_to])}`}>{initials(roster.nameOf[c.assigned_to])}</span> : <Icon name="person_add" size="sm" />}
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

      <div className="ba-thread">
        {threadError && !data ? <p className="ba-muted">Messages unavailable.</p> : !data ? <ZellaLoader />
          : !data.messages.length ? <p className="ba-muted">{data.partial ? "No messages to display." : "No messages yet."}</p> : data.messages.map((m) => <Bubble key={m.id} m={m} tz={tz} />)}
      </div>

      {data?.notes.length > 0 && (
        <ul className="ba-internal">
          {data.notes.map((n) => <li key={n.id}><b>{n.author_name ?? "Team"}</b> <small>{formatDay(n.created_at, tz)}, {formatTime(n.created_at, tz)}</small><p>{n.body}</p></li>)}
        </ul>
      )}

      <form className="ba-composer" onSubmit={send}>
        {blockedWhy ? (
          <p className="ba-muted ba-blocked">{blockedWhy.text}{blockedWhy.retry && <> <button type="button" className="ba-btn sm" onClick={onRetrySupport}>Try again</button></>}</p>
        ) : (
          <>
            {channel === "email" && <input value={subject} onChange={(e) => setSubject(e.target.value)} placeholder={c.subject ?? "Subject"} aria-label="Subject" />}
            <textarea rows={3} value={body} onChange={(e) => setBody(e.target.value)} placeholder={`Reply by ${channelName.toLowerCase()} to ${name}`} aria-label="Reply" />
            <div className="ba-form-actions">
              <button type="submit" className="ba-btn primary sm" disabled={!body.trim() || Boolean(busy)}><Icon name="send" size="sm" />{busy === "send" ? "Sending…" : "Send reply"}</button>
              <span className="ba-muted">{c.ai_handled ? "Replying also takes over from your AI receptionist." : ""}</span>
            </div>
          </>
        )}
      </form>
      {!stopped && <form className="ba-inline-form ba-note-form" onSubmit={addNote}>
        <input value={note} onChange={(e) => setNote(e.target.value)} placeholder="Internal note (customers never see this)" aria-label="Internal note" />
        <button type="submit" className="ba-btn sm" disabled={!note.trim() || Boolean(busy)}>Add note</button>
      </form>}
    </div>
  );
}

/**
 * Display a selected call and callback controls, fetching its full details from calls_view.
 * Retain the list row while details load or fail, and offer a retry for detail failures.
 * Scheduled callback times are interpreted in the workspace timezone.
 */
function CallPane({ item, person, personStatus, workspace, onChanged, onNotice, onOpenPerson, onBack }) {
  const tz = workspace.timezone;
  // the list row has no transcript or recording link; the opened call is read in full, under calls_view's rules
  const full = useLoad(async () => {
    const res = await supabase.from("calls_view").select("*").eq("business_id", workspace.id).eq("id", item.call.id).maybeSingle();
    if (res.error) throw res.error;
    return res.data;
  }, [workspace.id, item.call.id, item.call.updated_at]);
  const call = full.data ?? item.call;
  const [cb, setCb] = useState(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const missed = call.status === "missed";
  const phone = person?.phone ?? call.from_number;
  // Call, like the conversation pane, only once the caller's preferences loaded and they have not opted out (NN-8)
  const callerCanCall = Boolean(phone) && personStatus === "ok" && !person?.do_not_contact && !person?.do_not_call;
  const stopped = useStopped();   // the failed payment stop: no callback can be scheduled (R12b; CodeAnt on #888)

  async function schedule(event) {
    event.preventDefault();
    if (!phone) return setError("There's no number to call back.");
    setBusy(true);
    setError("");
    const { error: failure } = await supabase.rpc("zella_staff_create_callback", {
      p_business_id: workspace.id, p_contact_number: phone, p_customer_id: person?.id ?? call.customer_id ?? null,
      p_summary: call.summary ?? null, p_preferred_at: zonedDateTime(cb.date, cb.time, tz).toISOString(), p_priority: "normal",
    });
    setBusy(false);
    if (failure) return setError(explain(failure));
    onNotice("Callback scheduled.");
    setCb(null);
    onChanged();
  }

  return (
    <div className="ba-inbox-pane">
      <header className="ba-inbox-head">
        <button type="button" className="ba-btn sm ba-inbox-back" onClick={onBack}><Icon name="arrow_back" size="sm" />Back</button>
        <div>
          <strong>{person ? <button type="button" className="ba-namebtn strong" onClick={() => onOpenPerson(person.id)}>{personName(person)}</button> : call.from_number ?? "Unknown caller"}</strong>
          <small><Icon name={missed ? "phone_missed" : "call"} size="sm" />{missed ? "Missed call" : `${call.ai_handled ? "AI receptionist answered" : "Team answered"}, ${clock(call.duration_seconds)}`}, {formatDay(item.at, tz)}, {formatTime(item.at, tz)}</small>
        </div>
        <div className="ba-kn-head">
          {isOpenEscalation(call) && <Pill tone="danger">Needs a person</Pill>}
          {callerCanCall && <a className="ba-btn sm" href={`tel:${phone}`}><Icon name="call" size="sm" />Call</a>}
          {!stopped && <button type="button" className="ba-btn sm" onClick={() => setCb({ date: todayInput(tz), time: "10:00" })}>Schedule callback</button>}
          {person && <button type="button" className="ba-btn sm" onClick={() => onOpenPerson(person.id)}>Open profile</button>}
        </div>
      </header>
      {error && <p className="ba-error" role="alert">{error}</p>}
      {cb && !stopped && (
        <form className="ba-form-grid ba-finish" onSubmit={schedule}>
          <Field label="Day"><input type="date" min={todayInput(tz)} value={cb.date} onChange={(e) => setCb({ ...cb, date: e.target.value })} required /></Field>
          <Field label="Time"><input type="time" value={cb.time} onChange={(e) => setCb({ ...cb, time: e.target.value })} required /></Field>
          <div className="full ba-form-actions"><button type="submit" className="ba-btn primary sm" disabled={busy}>Schedule</button><button type="button" className="ba-btn sm" onClick={() => setCb(null)}>Cancel</button></div>
        </form>
      )}
      {full.error && <Notice error={`Couldn't load this call's summary and transcript. ${full.error}`} onRetry={full.reload} />}
      {!stopped && isOpenEscalation(call) && <EscalationControls call={call} onChanged={onChanged} onNotice={onNotice} />}
      {call.summary && <section><h3 className="ba-sub">Summary</h3><p className="ba-item-text">{call.summary}</p></section>}
      {call.recording_url && recordingAllowed(call) && <section><h3 className="ba-sub">Recording</h3><audio controls preload="none" src={call.recording_url} style={{ width: "100%" }} /></section>}
      {(call.transcript || !["owner", "admin", "manager"].includes(workspace.role)) && <section><h3 className="ba-sub">Transcript</h3><Transcript transcript={call.transcript} role={workspace.role} /></section>}
      {full.data && ["owner", "admin", "manager"].includes(workspace.role) && !call.summary && !call.transcript && <p className="ba-muted">No summary or transcript for this call.</p>}
    </div>
  );
}

const FILTERS = [["all", "All"], ["unread", "Unread"], ["calls", "Calls"], ["sms", "Texts"], ["email", "Email"], ["missed", "Missed calls"], ["human", "Needs a person"]];
const INBOX_PAGE = 50;

/**
 * Show calls and conversations in one server-paged inbox, retaining the selected item
 * across page changes. Previews, contacts, and integrations load separately and expose
 * retryable failures; unavailable contact or integration checks pause replies.
 */
export function InboxPage({ workspace, refreshKey, onNotice, onOpenPerson }) {
  const tz = workspace.timezone;
  const [filter, setFilter] = useState("all");
  const [selected, setSelected] = useState(null);   // the open item; kept when the list moves to another page
  useEffect(() => { setSelected(null); }, [workspace.id]);
  const roster = useRoster(workspace);

  // B3-02: calls and conversations merged, filtered and paged by the server (zella_inbox_page), newest activity first
  const list = useServerPages("zella_inbox_page", { p_business_id: workspace.id, p_filter: filter }, INBOX_PAGE);
  const { reload } = list;
  useEffect(() => { if (refreshKey) reload(); }, [refreshKey, reload]);
  const items = list.rows.map(inboxItem);

  // B3-06: what supports the list is loaded separately, for this page only; each can fail on its own and says so
  const convoIds = items.filter((i) => i.kind === "convo").map((i) => i.convo.id);
  const selectionKey = `${workspace.id}:${selected?.key ?? ""}`;
  const selectedVersion = useRef({ key: null, row: null });
  const conversation = useLoad(async () => {
    if (selected?.kind !== "convo") return null;
    const res = await supabase.from("conversations").select("*").eq("business_id", workspace.id).eq("id", selected.convo.id).maybeSingle();
    if (res.error) throw res.error;
    if (!res.data) throw new Error("Conversation unavailable.");
    return { key: selectionKey, row: res.data };
  }, [selectionKey, refreshKey]);
  if (selectedVersion.current.key !== selectionKey) selectedVersion.current = { key: selectionKey, row: null };
  const pageItem = selected ? items.find((i) => i.key === selected.key) : null;
  const authoritative = conversation.data?.key === selectionKey ? conversation.data.row : null;
  // Only updated_at versions order snapshots. Equal or unknown versions favor
  // the independent read; activity timestamps do not version handovers.
  const newer = (a, b) => {
    const at = Date.parse(a?.updated_at), bt = Date.parse(b?.updated_at);
    return Number.isFinite(at) && Number.isFinite(bt) && at > bt;
  };
  if (authoritative && (!selectedVersion.current.row || !newer(selectedVersion.current.row, authoritative))) selectedVersion.current.row = authoritative;
  if (authoritative && newer(pageItem?.convo, selectedVersion.current.row)) selectedVersion.current.row = pageItem.convo;
  const current = selected?.kind === "convo"
    ? { ...selected, convo: selectedVersion.current.row ?? selected.convo, customer_id: (selectedVersion.current.row ?? selected.convo).customer_id }
    : pageItem ?? selected;
  const conversationReady = !conversation.loading && !conversation.error && Boolean(authoritative);
  const refreshConversation = async () => { reload(); await conversation.reload(); };
  const peopleIds = [...new Set([...items.map((i) => i.customer_id), current?.customer_id].filter(Boolean))].sort();
  const previews = useLoad(async () => {
    if (!convoIds.length) return {};
    const res = await supabase.rpc("zella_inbox_previews", { p_business_id: workspace.id, p_conversation_ids: convoIds });
    if (res.error) throw res.error;
    return Object.fromEntries((res.data ?? []).map((r) => [r.conversation_id, r.preview]));
  }, [workspace.id, convoIds.join(","), list.data]);
  const people = useLoad(async () => loadPeople(peopleIds), [peopleIds.join(","), list.data]);
  const ints = useLoad(async () => {
    const res = await supabase.from("integrations").select("provider, status").eq("business_id", workspace.id);
    if (res.error) throw res.error;
    return res.data ?? [];
  }, [workspace.id, refreshKey]);
  const problems = supportProblems({ previews, people, integrations: ints });
  const retrySupport = () => { if (previews.error) previews.reload(); if (people.error) people.reload(); if (ints.error) ints.reload(); };
  const integrations = { status: ints.error ? "failed" : ints.loading && !ints.data ? "loading" : "ok", rows: ints.data ?? [] };
  // while this page's people are loading, an earlier page's map can't answer for them (no "not linked" flash)
  const personStatus = people.error ? "failed" : people.loading ? "loading" : "ok";
  const peopleMap = people.data ?? {};

  const unreadCount = Number(list.data?.unread_total) || 0;
  const person = current ? peopleMap[current.customer_id] ?? null : null;
  const listError = list.status === "stale" ? `${list.error} Showing the last list loaded.` : list.error;

  return (
    <>
      <PageHead crumb="Calls and messages / Inbox" title="Inbox"
        sub={unreadCount ? `${plural(unreadCount, "conversation")} unread.` : "Every call, text and email in one place."} />
      <Notice error={list.status === "failed" ? null : listError} onRetry={reload} />
      {problems && <div className="ba-banner" role="status" data-partial="inbox"><span>{problems}</span><button type="button" className="ba-btn sm" onClick={retrySupport}>Try again</button></div>}
      <div className="ba-inbox-filters">
        <Segment label="Inbox filter" value={filter} onChange={setFilter}
          options={FILTERS.map(([k, l]) => [k, k === "unread" && unreadCount ? `${l} (${unreadCount})` : l])} />
      </div>
      <div className={`ba-inbox ${current ? "has-open" : ""}`}>
        <aside className="ba-inbox-list" aria-label="Conversations">
          {list.loading && !list.data ? <ZellaLoader /> : list.status === "failed" ? (
            <div className="ba-pad"><Empty icon="error" alert title="The inbox didn't load" action={<button type="button" className="ba-btn sm" onClick={reload}>Try again</button>}>Nothing was changed.</Empty></div>
          ) : !items.length ? (
            <div className="ba-pad">
              <Empty icon={filter === "all" ? "forum" : "filter_alt_off"} title={filter === "all" ? "No conversations yet" : "No matches"}
                action={filter === "all" ? null : <button type="button" className="ba-btn sm" onClick={() => setFilter("all")}>Show all</button>}>
                {filter === "all" ? "Calls, texts and emails appear here as soon as your phone line and messaging are live." : "Nothing in the inbox matches this filter."}
              </Empty>
            </div>
          ) : items.map((i) => {
            const p = peopleMap[i.customer_id];
            const isCall = i.kind === "call";
            const missed = isCall && i.call.status === "missed";
            const unread = !isCall && isUnread(i.convo);
            const ch = isCall ? "call" : i.convo.channel;
            const label = personName(p) ?? (isCall ? i.call.from_number ?? "Unknown caller" : people.error && i.customer_id ? "Name unavailable" : "Unknown contact");
            const priority = !isCall ? i.convo.priority : null;
            const snippet = !isCall && previews.data ? previews.data[i.convo.id] : undefined;
            return (
              <button key={i.key} type="button" className={`ba-inbox-row ${selected?.key === i.key ? "active" : ""} ${unread ? "unread" : ""}`} onClick={() => setSelected(i)}>
                <span className="ba-inbox-who" aria-hidden="true">
                  <span className={`ba-avatar sm ${avatarHue(label)}`}>{p ? initials(label) : <Icon name="person" size="sm" />}</span>
                  <span className={`ba-inbox-badge ${missed ? "bad" : ""}`}><Icon name={missed ? "phone_missed" : (CHANNEL[ch] ?? CHANNEL.other)[0]} size="sm" /></span>
                </span>
                <span className="ba-inbox-text">
                  <span className="ba-inbox-line"><strong><span className="zv-visually-hidden">{(CHANNEL[ch] ?? CHANNEL.other)[1]}, </span>{label}</strong>{unread && <i className="ba-dot ba-inbox-unread" role="img" aria-label="Unread" />}<time title={`${formatDay(i.at, tz)} ${formatTime(i.at, tz)}`}>{timeAgoLabel(i.at)}</time></span>
                  <small>{isCall ? (missed ? "Missed call" : i.call.summary || (isAnswered(i.call) ? `${i.call.ai_handled ? "AI receptionist answered" : "Team answered"}, ${clock(i.call.duration_seconds)}` : `Call ${callResult(i.call).label.toLowerCase()}`))
                    : snippet || (previews.error ? "Preview unavailable" : i.convo.subject || `${(CHANNEL[ch] ?? CHANNEL.other)[1]} conversation`)}</small>
                  <span className="ba-inbox-tags">
                    {needsHuman(i) && <Pill tone="danger">Needs a person</Pill>}
                    {priority && priority !== "normal" && <Pill tone={PRIORITY_TONE[priority]}>{priority === "urgent" ? "Urgent" : "High"}</Pill>}
                    {!isCall && i.convo.ai_handled && <Pill tone="indigo">AI receptionist</Pill>}
                    {!isCall && i.convo.assigned_to && <Assignee id={i.convo.assigned_to} nameOf={roster.nameOf} />}
                  </span>
                </span>
              </button>
            );
          })}
          {list.data && (list.total > INBOX_PAGE || list.page > 0) && (
            <Pager page={list.page} pages={list.pages} total={list.total} hasNext={list.hasNext} busy={list.loading} size={INBOX_PAGE}
              onPage={(n) => (n > list.page ? list.next() : list.prev())} noun="item" />
          )}
        </aside>
        <section className="ba-inbox-detail">
          {!current ? <div className="ba-inbox-choose"><EmptyState icon="forum" title="Choose a conversation">Select one on the left to read it, reply, assign it or add a note.</EmptyState></div>
            : current.kind === "call"
              ? <CallPane key={current.key} item={current} person={person} personStatus={current.customer_id ? personStatus : "ok"} workspace={workspace} onChanged={reload} onNotice={onNotice} onOpenPerson={onOpenPerson} onBack={() => setSelected(null)} />
              : <ConversationPane key={current.key} item={current} person={person} personStatus={current.customer_id ? personStatus : "ok"} workspace={workspace} roster={roster} integrations={integrations}
                conversationReady={conversationReady} conversationError={conversation.error} onRetryConversation={conversation.reload} onChanged={refreshConversation} onListChanged={reload} onNotice={onNotice} onOpenPerson={onOpenPerson} onBack={() => setSelected(null)} onRetrySupport={retrySupport} />}
        </section>
      </div>
    </>
  );
}
