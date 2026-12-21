// Zella Voice Help (D-341, ARCHITECTURE §10.22.8), from the approved mock-ups (web/src/dev/KitSupportChat.jsx): the
// message icon on every sign-up step once the person is signed in, and the chat with the Zella Voice assistant (AI,
// labeled on every message) and, when the business asks or the issue is critical, the Zella Voice team. Hidden while
// support_chat_live is off or the person is signed out. New messages arrive live (Supabase Realtime) and by polling.
import { useCallback, useEffect, useRef, useState } from "react";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Separator } from "@/components/ui/separator";
import { Spinner } from "@/components/ui/spinner";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { supabase } from "../supabase";
import {
  CHIPS, FAILURE_EVENT, HINT, POLL_CLOSED_MS, POLL_OPEN_MS, SAFETY, actionButtons, askAssistant, chatClose, chatError, chatEscalate,
  chatMine, chatOpen, chatRate, chatSend, createFailureCounter, headerLine, isPhoneWidth, mergeMessages, messageTime, trapFocus, unreadCount,
} from "./helpChat";

const TAP = "tw:min-h-[var(--zella-tap-min)]";
const SEEN_KEY = "zella.help.seen";
const readSeen = () => { try { return Number(sessionStorage.getItem(SEEN_KEY) || 0); } catch { return 0; } };
const writeSeen = (n) => { try { sessionStorage.setItem(SEEN_KEY, String(n)); } catch { /* private window */ } };
const HINT_KEY = "zella.help.hinted";
const hinted = () => { try { return localStorage.getItem(HINT_KEY) === "1"; } catch { return true; } };

// a message from a live update (the table's columns) in the shape the functions answer
const fromRow = (r) => ({ id: r.id, seq: r.seq, kind: r.sender_kind, internal: r.internal, body: r.body, author: r.author_name,
  actions: r.actions, card_masked: r.card_masked, at: r.created_at });

// --- the messages
function Bot({ m, children, actions }) {
  return (
    <div className="tw:flex tw:max-w-[90%] tw:gap-2">
      <span aria-hidden="true" className="tw:grid tw:size-8 tw:shrink-0 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-subtle)] tw:text-muted-foreground"><Icon name="smart_toy" size="sm" /></span>
      <div className="tw:grid tw:gap-1">
        <span className="tw:text-xs tw:text-muted-foreground">Zella Voice assistant (AI){m ? `, ${messageTime(m.at)}` : ""}</span>
        <div className="tw:whitespace-pre-wrap tw:rounded-[var(--zella-radius-md)] tw:rounded-tl-none tw:bg-[var(--zella-subtle)] tw:p-3 tw:text-sm">{children}</div>
        {actions ? <div className="tw:flex tw:flex-wrap tw:gap-2">{actions}</div> : null}
      </div>
    </div>
  );
}
function Team({ m }) {
  const name = m.author || "Zella Voice";
  return (
    <div className="tw:flex tw:max-w-[90%] tw:gap-2">
      <span aria-hidden="true" className="tw:grid tw:size-8 tw:shrink-0 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-primary)] tw:text-xs tw:font-semibold tw:text-[var(--zella-on-primary)]">{name[0]}</span>
      <div className="tw:grid tw:gap-1">
        <span className="tw:flex tw:flex-wrap tw:items-center tw:gap-1 tw:text-xs tw:text-muted-foreground">{name}, <StatusBadge tone="info">Zella Voice team</StatusBadge>{messageTime(m.at)}</span>
        <div className="tw:whitespace-pre-wrap tw:rounded-[var(--zella-radius-md)] tw:rounded-tl-none tw:border tw:border-[var(--zella-info-border)] tw:bg-[var(--zella-info-bg)] tw:p-3 tw:text-sm">{m.body}</div>
      </div>
    </div>
  );
}
function Me({ m }) {
  return (
    <div className="tw:ml-auto tw:grid tw:max-w-[85%] tw:justify-items-end tw:gap-1">
      <span className="tw:text-xs tw:text-muted-foreground">You, {messageTime(m.at)}</span>
      <div className="tw:whitespace-pre-wrap tw:rounded-[var(--zella-radius-md)] tw:rounded-tr-none tw:bg-primary tw:p-3 tw:text-sm tw:text-primary-foreground">{m.body}</div>
    </div>
  );
}
const Sys = ({ m }) => (
  <div className="tw:flex tw:items-center tw:gap-2 tw:text-xs tw:text-muted-foreground">
    <Separator className="tw:flex-1" /><span className="tw:text-center">{m.body}, {messageTime(m.at)}</span><Separator className="tw:flex-1" />
  </div>
);

function Transcript({ chat, messages, thinking, busy, onAction, onChip, chips: chipList }) {
  const onlyGreeting = messages.length > 0 && !messages.some((m) => m.kind === "customer");
  return (
    <div className="tw:grid tw:content-start tw:gap-4" aria-live="polite">
      {messages.map((m, i) => {
        if (m.kind === "customer") return <Me key={m.id} m={m} />;
        if (m.kind === "team") return <Team key={m.id} m={m} />;
        if (m.kind === "system") return <Sys key={m.id} m={m} />;
        const buttons = actionButtons(m.actions, { chatStatus: chat?.status });
        const chips = onlyGreeting && i === 0 && chat?.status === "assistant";
        return (
          <Bot key={m.id} m={m} actions={buttons.length || chips ? (
            <>
              {buttons.map((b) => (
                <Button key={b.label} size="sm" variant={b.primary ? "default" : "outline"} disabled={busy} className={TAP} onClick={() => onAction(b)}>
                  <Icon name={b.icon} size="sm" />{b.label}
                </Button>
              ))}
              {chips ? chipList.map((c) => <Button key={c} variant="outline" size="sm" disabled={busy} className={`${TAP} tw:rounded-full`} onClick={() => onChip(c)}>{c}</Button>) : null}
            </>
          ) : null}>{m.body}</Bot>
        );
      })}
      {thinking ? <Bot><span role="status" className="tw:flex tw:items-center tw:gap-2"><Spinner className="tw:size-3" />Writing an answer</span></Bot> : null}
    </div>
  );
}

// step: the sign-up page the person is on; go: the sign-up app's navigation (a "Go to" button)
export default function HelpChat({ step, go }) {
  const [live, setLive] = useState(false);
  const [open, setOpen] = useState(false);
  const [chat, setChat] = useState(null);
  const [messages, setMessages] = useState([]);
  const [text, setText] = useState("");
  const [busy, setBusy] = useState(false);
  const [thinking, setThinking] = useState(false);
  const [error, setError] = useState("");
  const [seen, setSeen] = useState(readSeen);
  const [hint, setHint] = useState(false);
  const [rated, setRated] = useState(null);
  const [chips, setChips] = useState(CHIPS);   // the quick questions; the admin dashboard sets them (D-346)
  const box = useRef(null);
  // the window is a dialog (CodeAnt on #930): focus moves into it on open and back to the round button on close,
  // Escape closes it, and on a phone (full screen, modal) Tab stays inside it
  const dialogRef = useRef(null), bubbleRef = useRef(null), wasOpen = useRef(false);
  const phone = open && isPhoneWidth();   // read when the window renders: full screen and modal below 640px
  useEffect(() => {
    if (open) {
      wasOpen.current = true;
      const el = dialogRef.current;
      (el?.querySelector?.('input:not([disabled])') ?? el)?.focus?.({ preventScroll: true });
    } else if (wasOpen.current) {
      wasOpen.current = false;
      bubbleRef.current?.focus?.({ preventScroll: true });
    }
  }, [open]);
  const onDialogKey = (e) => {
    if (e.key === "Escape") { e.stopPropagation(); setOpen(false); return; }
    if (phone) trapFocus(e, dialogRef.current);
  };
  const stepRef = useRef(step);
  useEffect(() => { stepRef.current = step; }, [step]);
  const counter = useRef(createFailureCounter());

  const chatId = useRef(null);   // the chat the messages shown belong to: another chat's answer replaces them
  const apply = useCallback((answer) => {
    if (!answer || answer.live === false) { setLive(false); return; }
    setLive(true);
    if (Array.isArray(answer.chips)) setChips(answer.chips.filter((c) => typeof c === "string").slice(0, 6));
    const id = answer.chat ? answer.chat.id : answer.chat === null ? null : chatId.current;
    const same = id === chatId.current;
    chatId.current = id;
    if (answer.chat !== undefined) setChat(answer.chat);
    if (Array.isArray(answer.messages)) setMessages((list) => (same ? mergeMessages(list, answer.messages) : mergeMessages([], answer.messages)));
  }, []);

  const load = useCallback(async () => {
    try { apply(await chatMine()); } catch { /* signed out, or offline: the icon stays as it was */ }
  }, [apply]);

  // is the chat on for this person (and their chat so far)
  useEffect(() => { load(); }, [load]);
  useEffect(() => {
    if (!live) return undefined;
    if (!hinted() && !open) { setHint(true); try { localStorage.setItem(HINT_KEY, "1"); } catch { /* private window */ } }
    const t = setInterval(load, open ? POLL_OPEN_MS : POLL_CLOSED_MS);
    return () => clearInterval(t);
  }, [live, open, load]);

  // live updates for this chat: new messages and its status (row security: the person's own rows, never a note)
  useEffect(() => {
    if (!live || !chat?.id || !supabase.channel) return undefined;
    const channel = supabase.channel(`help-chat-${chat.id}`)
      .on("postgres_changes", { event: "INSERT", schema: "public", table: "support_chat_messages", filter: `chat_id=eq.${chat.id}` },
        (p) => { if (p?.new && !p.new.internal) setMessages((list) => mergeMessages(list, [fromRow(p.new)])); })
      .on("postgres_changes", { event: "UPDATE", schema: "public", table: "support_chats", filter: `id=eq.${chat.id}` }, () => { load(); })
      .subscribe();
    return () => { supabase.removeChannel?.(channel); };
  }, [live, chat?.id, load]);

  // opens at the newest message; what is shown while open counts as seen
  const lastSeq = messages.length ? Number(messages[messages.length - 1].seq) : 0;
  useEffect(() => {
    if (!open) return;
    if (box.current) box.current.scrollTop = box.current.scrollHeight;
    if (lastSeq > seen) { setSeen(lastSeq); writeSeen(lastSeq); }
  }, [open, lastSeq, thinking, seen]);

  const ensureChat = useCallback(async () => {
    if (chat && chat.status !== "closed") return chat;
    const a = await chatOpen(stepRef.current);
    setMessages([]);
    apply(a);
    setRated(null);
    return a?.chat ?? null;
  }, [chat, apply]);

  async function openWindow() {
    setOpen(true); setHint(false); setError("");
    try { await ensureChat(); } catch (e) { setError(chatError(e)); }
  }

  async function send(body) {
    const words = String(body ?? text).trim();
    if (!words || busy) return;
    setBusy(true); setError("");
    try {
      await ensureChat();
      const a = await chatSend(words, stepRef.current);
      setText("");
      apply(a);
      if (a?.answer) {
        setThinking(true);
        try { await askAssistant(); } catch { /* the database calls the team after two failed answers */ }
        await load();
        setThinking(false);
      }
    } catch (e) {
      setError(chatError(e));
      setThinking(false);
    } finally {
      setBusy(false);
    }
  }

  async function onAction(b) {
    if (b.kind === "go_step") { go?.(b.step); return; }
    if (b.kind === "connect_team") {
      setBusy(true); setError("");
      try { apply(await chatEscalate("asked_for_person")); } catch (e) { setError(chatError(e)); } finally { setBusy(false); }
    }
  }

  async function rate(r) {
    if (!chat || rated) return;
    try { await chatRate(chat.id, r); setRated(r); } catch { setRated(r); }
  }

  async function closeChat() {
    setBusy(true);
    try { apply(await chatClose()); } catch (e) { setError(chatError(e)); } finally { setBusy(false); }
  }

  // the same sign-up request failing 3 times in a row: open the chat and call the team (critical: repeated error)
  useEffect(() => {
    if (!live) return undefined;
    const onRequest = (ev) => {
      const { name, ok } = ev.detail || {};
      if (!name) return;
      if (ok) { counter.current.ok(name); return; }
      if (counter.current.fail(name)) {
        setOpen(true); setHint(false);
        chatEscalate("repeated_error").then(apply, () => {});
      }
    };
    window.addEventListener(FAILURE_EVENT, onRequest);
    return () => window.removeEventListener(FAILURE_EVENT, onRequest);
  }, [live, apply]);

  if (!live) return null;
  const unread = open ? 0 : unreadCount(messages, seen);
  const closed = chat?.status === "closed";
  const person = chat?.status === "team";
  return (
    <div className="zv">
      {open ? (
        <section ref={dialogRef} role="dialog" aria-modal={phone ? "true" : "false"} aria-label="Zella Voice Help" tabIndex={-1} onKeyDown={onDialogKey} className="tw:outline-none tw:fixed tw:inset-0 tw:z-40 tw:flex tw:flex-col tw:bg-card tw:text-foreground tw:sm:inset-auto tw:sm:bottom-24 tw:sm:right-6 tw:sm:h-[640px] tw:sm:max-h-[calc(100vh-8rem)] tw:sm:w-[400px] tw:sm:rounded-[var(--zella-radius-lg)] tw:sm:border tw:sm:border-border tw:sm:shadow-[var(--zella-shadow-pop)]">
          <header className="tw:flex tw:items-center tw:justify-between tw:gap-2 tw:border-b tw:border-border tw:p-3">
            <div className="tw:grid">
              <span className="tw:font-semibold">Zella Voice Help</span>
              <span className="tw:flex tw:items-center tw:gap-1 tw:text-xs tw:text-muted-foreground">
                <span aria-hidden="true" className={`tw:size-2 tw:rounded-full ${person ? "tw:bg-[var(--zella-success)]" : "tw:bg-[var(--zella-border-strong)]"}`} />
                {headerLine(chat)}
              </span>
            </div>
            <div className="tw:flex tw:items-center tw:gap-1">
              {chat && !closed ? <Button variant="ghost" size="sm" className={TAP} disabled={busy} onClick={closeChat}>End chat</Button> : null}
              <Button variant="ghost" aria-label="Close chat window" className={`${TAP} tw:min-w-[var(--zella-tap-min)]`} onClick={() => setOpen(false)}><Icon name="close" size="sm" /></Button>
            </div>
          </header>
          <div ref={box} className="tw:flex-1 tw:overflow-y-auto tw:p-4">
            {messages.length ? <Transcript chat={chat} messages={messages} thinking={thinking} busy={busy} onAction={onAction} onChip={(c) => send(c)} chips={chips} />
              : <div role="status" className="tw:grid tw:place-items-center tw:py-10"><Spinner /></div>}
          </div>
          {error ? (
            <p role="alert" className="tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:px-3 tw:pb-1 tw:text-sm tw:text-[var(--zella-danger)]">
              <Icon name="error" size="sm" />{error}
              <button type="button" className={`${TAP} tw:font-semibold tw:underline`} onClick={() => { setError(""); load(); }}>Try again</button>
            </p>
          ) : null}
          {closed ? (
            <div className="tw:grid tw:gap-3 tw:border-t tw:border-border tw:p-4 tw:text-center">
              <span className="tw:font-medium">{rated ? "Thank you for telling us." : "This chat is closed. Was this helpful?"}</span>
              {!rated && !chat?.rating ? (
                <div className="tw:flex tw:justify-center tw:gap-2">
                  <Button variant="outline" aria-label="Yes, helpful" className={`${TAP} tw:min-w-[64px]`} onClick={() => rate("up")}><Icon name="thumb_up" size="sm" /></Button>
                  <Button variant="outline" aria-label="Not helpful" className={`${TAP} tw:min-w-[64px]`} onClick={() => rate("down")}><Icon name="thumb_down" size="sm" /></Button>
                </div>
              ) : null}
              <Button className={TAP} disabled={busy} onClick={async () => { setError(""); try { setChat(null); setMessages([]); const a = await chatOpen(stepRef.current); apply(a); setRated(null); } catch (e) { setError(chatError(e)); } }}>Start a new chat</Button>
            </div>
          ) : (
            <form className="tw:grid tw:gap-1 tw:border-t tw:border-border tw:p-3" onSubmit={(e) => { e.preventDefault(); send(); }}>
              <div className="tw:flex tw:gap-2">
                <Input aria-label="Message" placeholder="Write a message" value={text} maxLength={2000} disabled={busy} onChange={(e) => setText(e.target.value)} className="tw:h-11" />
                <Button type="submit" aria-label="Send" disabled={busy || !text.trim()} className={`${TAP} tw:min-w-[var(--zella-tap-min)]`}>{busy ? <Spinner /> : <Icon name="send" size="sm" />}</Button>
              </div>
              <span className="tw:flex tw:items-center tw:gap-1 tw:text-xs tw:text-muted-foreground"><Icon name="lock" size="sm" />{SAFETY}</span>
            </form>
          )}
        </section>
      ) : null}
      {hint && !open ? (
        <div className="tw:fixed tw:bottom-44 tw:right-4 tw:z-30 tw:max-w-[280px] tw:rounded-[var(--zella-radius-md)] tw:border tw:border-border tw:bg-card tw:p-3 tw:text-sm tw:text-foreground tw:shadow-[var(--zella-shadow-md)] tw:lg:bottom-24 tw:lg:right-6">
          {HINT}
          <button type="button" aria-label="Hide this tip" className="tw:ml-2 tw:font-semibold tw:underline" onClick={() => setHint(false)}>OK</button>
        </div>
      ) : null}
      <Button ref={bubbleRef} aria-expanded={open} aria-haspopup="dialog" aria-label={open ? "Close Zella Voice Help" : unread ? `Open Zella Voice Help, ${unread} new ${unread === 1 ? "message" : "messages"}` : "Open Zella Voice Help"}
        onClick={() => (open ? setOpen(false) : openWindow())}
        className={`tw:fixed tw:bottom-24 tw:right-4 tw:z-30 tw:size-14 tw:rounded-full tw:p-0 tw:shadow-[var(--zella-shadow-pop)] tw:lg:bottom-6 tw:lg:right-6 ${open ? "tw:max-sm:hidden" : ""} tw:grid tw:place-items-center`}>
        <Icon name={open ? "close" : "chat"} />
        {unread ? <span aria-hidden="true" className="tw:absolute tw:right-0.5 tw:top-0.5 tw:size-3.5 tw:rounded-full tw:border-2 tw:border-card tw:bg-[var(--zella-danger)]" /> : null}
      </Button>
    </div>
  );
}

