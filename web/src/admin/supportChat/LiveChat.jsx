// Support, Live chat (D-341, D-342; ARCHITECTURE §10.22.8), from the approved mock-ups (web/src/dev/KitSupportChat.jsx):
// the list of Zella Voice Help chats, waiting and critical first with the reason a person was asked for, and one chat
// with Join chat (one person at a time), replies, internal notes, Leave and Close, and everything about the business
// beside it. The server checks support.manage on every call; the business panel checks each section's own permission.
import { useCallback, useEffect, useRef, useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Field, FieldDescription } from "@/components/ui/field";
import { Input } from "@/components/ui/input";
import { Separator } from "@/components/ui/separator";
import { Spinner } from "@/components/ui/spinner";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Textarea } from "@/components/ui/textarea";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import {
  EMPTY, FILTERS, POLL_MS, adminChatError, businessChips, dateUS, idWords, money, reasonChip, signupWords, stateChip, statusChip, stepWords, tierWords,
  timeUS, waitWords, zoneWords,
} from "./chatAdmin";
import { chatContext, closeChat, getChat, joinChat, leaveChat, listChats, postChat } from "./chatAdminApi";
import { nearBottom } from "./chatScroll.js";
import { RECEPTIONIST } from "../../receptionistName.js";

const TAP = "tw:min-h-[var(--zella-tap-min)]";

function ErrorLine({ text, onRetry }) {
  if (!text) return null;
  return (
    <p role="alert" className="tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:text-sm tw:text-[var(--zella-danger)]">
      <Icon name="error" size="sm" />{text}
      {onRetry ? <button type="button" className={`${TAP} tw:font-semibold tw:underline`} onClick={onRetry}>Try again</button> : null}
    </p>
  );
}

// the list
function ChatList({ onOpen, onCounts }) {
  const [filter, setFilter] = useState("waiting");
  const [search, setSearch] = useState("");
  const [data, setData] = useState(null);
  const [error, setError] = useState("");
  const gen = useRef(0);
  const load = useCallback(async () => {
    const mine = ++gen.current;
    try {
      const d = await listChats(filter, search.trim());
      if (mine !== gen.current) return;   // a newer read started
      setData(d); setError(""); onCounts?.(d?.counts ?? null);
    } catch (e) { if (mine === gen.current) setError(adminChatError(e)); }
  }, [filter, search, onCounts]);
  useEffect(() => { load(); const t = setInterval(load, POLL_MS); return () => clearInterval(t); }, [load]);
  const rows = data?.rows ?? [];
  const counts = data?.counts ?? {};
  return (
    <div className="tw:grid tw:gap-4">
      <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2">
        <div role="group" aria-label="Show" className="tw:flex tw:flex-wrap tw:gap-2">
          {FILTERS.map(([key, text]) => (
            <Button key={key} variant={filter === key ? "secondary" : "ghost"} size="sm" aria-pressed={filter === key} className={TAP} onClick={() => setFilter(key)}>
              {text} <span className={`tw:text-xs ${key === "waiting" && counts.waiting ? "tw:text-[var(--zella-danger)]" : "tw:text-muted-foreground"}`}>{counts[key] ?? ""}</span>
            </Button>
          ))}
        </div>
        <Input aria-label="Search chats" placeholder="Search by business or email" value={search} onChange={(e) => setSearch(e.target.value)} className="tw:h-11 tw:w-full tw:sm:w-[260px]" />
      </div>
      <ErrorLine text={error} onRetry={load} />
      <Card className="tw:py-0"><CardContent className="tw:px-0">
        {data === null && !error ? <div role="status" className="tw:grid tw:place-items-center tw:py-10"><Spinner /></div>
          : !rows.length ? <p className="tw:p-6 tw:text-center tw:text-muted-foreground">{filter === "waiting" ? "Nobody is waiting for a person right now." : "No chats here."}</p> : (
            <>
              <div className="tw:hidden tw:md:block">
                <Table>
                  <TableHeader><TableRow><TableHead>Chat</TableHead><TableHead>Business</TableHead><TableHead>Why</TableHead><TableHead>Status</TableHead><TableHead>With</TableHead><TableHead className="tw:text-right"><span className="tw:sr-only">Open</span></TableHead></TableRow></TableHeader>
                  <TableBody>{rows.map((r) => {
                    const why = reasonChip(r), st = statusChip(r);
                    return (
                      <TableRow key={r.id}>
                        <TableCell className="tw:whitespace-normal">
                          <div className="tw:font-medium">{r.business ?? <span className="tw:text-muted-foreground">Not named yet</span>}</div>
                          <div className="tw:text-xs tw:text-muted-foreground">{r.email ?? EMPTY}. <span className={r.status === "waiting" ? "tw:text-[var(--zella-danger)]" : ""}>{waitWords(r)}</span></div>
                        </TableCell>
                        <TableCell><div className="tw:flex tw:flex-wrap tw:gap-1">{businessChips(r).map((c) => <StatusBadge key={c.text} tone={c.tone}>{c.text}</StatusBadge>)}</div></TableCell>
                        <TableCell>{why ? <StatusBadge tone={why.tone}>{why.text}</StatusBadge> : <span className="tw:text-muted-foreground">{EMPTY}</span>}</TableCell>
                        <TableCell><StatusBadge tone={st.tone}>{st.text}</StatusBadge></TableCell>
                        <TableCell className="tw:text-sm">{r.status === "assistant" ? "Assistant" : r.with ?? "Nobody yet"}</TableCell>
                        <TableCell className="tw:text-right"><Button variant={r.status === "waiting" ? "default" : "ghost"} size="sm" className={TAP} onClick={() => onOpen(r.id)}>{r.status === "waiting" ? "Join" : "Open"}</Button></TableCell>
                      </TableRow>
                    );
                  })}</TableBody>
                </Table>
              </div>
              <div className="tw:divide-y tw:divide-border tw:px-4 tw:md:hidden">{rows.map((r) => {
                const why = reasonChip(r), st = statusChip(r);
                return (
                  <button key={r.id} type="button" className={`${TAP} tw:grid tw:w-full tw:gap-2 tw:py-3 tw:text-left`} onClick={() => onOpen(r.id)}>
                    <span className="tw:font-medium">{r.business ?? "Not named yet"}</span>
                    <span className="tw:text-sm tw:text-muted-foreground">{r.email ?? EMPTY}, {waitWords(r)}</span>
                    <span className="tw:flex tw:flex-wrap tw:gap-1">{why ? <StatusBadge tone={why.tone}>{why.text}</StatusBadge> : null}<StatusBadge tone={st.tone}>{st.text}</StatusBadge>{businessChips(r).map((c) => <StatusBadge key={c.text} tone={c.tone}>{c.text}</StatusBadge>)}</span>
                  </button>
                );
              })}</div>
            </>
          )}
      </CardContent></Card>
    </div>
  );
}

// one chat
function Line({ m, name }) {
  if (m.kind === "system") {
    return <div className="tw:flex tw:items-center tw:gap-2 tw:text-xs tw:text-muted-foreground"><Separator className="tw:flex-1" /><span className="tw:text-center">{m.body}, {timeUS(m.at)}</span><Separator className="tw:flex-1" /></div>;
  }
  if (m.kind === "customer") {
    return (
      <div className="tw:ml-auto tw:grid tw:max-w-[85%] tw:justify-items-end tw:gap-1">
        <span className="tw:text-xs tw:text-muted-foreground">{name}, {timeUS(m.at)}</span>
        <div className="tw:whitespace-pre-wrap tw:rounded-[var(--zella-radius-md)] tw:rounded-tr-none tw:bg-primary tw:p-3 tw:text-sm tw:text-primary-foreground">{m.body}</div>
        {m.card_masked ? <span className="tw:text-xs tw:text-muted-foreground">A card number was hidden before it was saved.</span> : null}
        {m.flag ? <StatusBadge tone={m.flag === "threat" ? "danger" : "warning"}>{m.flag === "threat" ? "Threat" : "Abusive language"}</StatusBadge> : null}
      </div>
    );
  }
  if (m.kind === "team" && m.internal) {
    return (
      <div className="tw:rounded-[var(--zella-radius-md)] tw:border tw:border-[var(--zella-warning-border)] tw:bg-[var(--zella-warning-bg)] tw:p-3 tw:text-sm">
        <div className="tw:mb-1 tw:flex tw:items-center tw:gap-2 tw:text-xs tw:text-muted-foreground"><Icon name="lock" size="sm" />Internal note, {m.author ?? "Zella Voice"}, {timeUS(m.at)}</div>
        <div className="tw:whitespace-pre-wrap">{m.body}</div>
      </div>
    );
  }
  const team = m.kind === "team";
  return (
    <div className="tw:flex tw:max-w-[90%] tw:gap-2">
      <span aria-hidden="true" className={`tw:grid tw:size-8 tw:shrink-0 tw:place-items-center tw:rounded-full ${team ? "tw:bg-[var(--zella-primary)] tw:text-xs tw:font-semibold tw:text-[var(--zella-on-primary)]" : "tw:bg-[var(--zella-subtle)] tw:text-muted-foreground"}`}>
        {team ? (m.author ?? "Z")[0] : <Icon name="smart_toy" size="sm" />}
      </span>
      <div className="tw:grid tw:gap-1">
        <span className="tw:flex tw:flex-wrap tw:items-center tw:gap-1 tw:text-xs tw:text-muted-foreground">
          {team ? <>{m.author ?? "Zella Voice"}, <StatusBadge tone="info">Zella Voice team</StatusBadge></> : "Zella Voice assistant (AI),"} {timeUS(m.at)}
        </span>
        <div className={`tw:whitespace-pre-wrap tw:rounded-[var(--zella-radius-md)] tw:rounded-tl-none tw:p-3 tw:text-sm ${team ? "tw:border tw:border-[var(--zella-info-border)] tw:bg-[var(--zella-info-bg)]" : "tw:bg-[var(--zella-subtle)]"}`}>{m.body}</div>
      </div>
    </div>
  );
}

function Row({ k, v }) {
  return <div className="tw:flex tw:justify-between tw:gap-3 tw:text-sm"><span className="tw:text-muted-foreground">{k}</span><span className="tw:text-right">{v ?? EMPTY}</span></div>;
}
function Section({ icon, title, locked, children }) {
  return (
    <Card className="tw:gap-3">
      <CardHeader><CardTitle className="tw:flex tw:items-center tw:gap-2"><Icon name={icon} size="sm" />{title}</CardTitle></CardHeader>
      <CardContent className="tw:grid tw:gap-2">
        {locked ? <span className="tw:flex tw:items-center tw:gap-2 tw:text-sm tw:text-muted-foreground"><Icon name="lock" size="sm" />You don't have access to this</span> : children}
      </CardContent>
    </Card>
  );
}

// everything about the chat's business (D-342)
export function BusinessPanel({ ctx, onOpenBusiness, onOpenSignup, onCreateTicket }) {
  if (!ctx) return <div role="status" className="tw:grid tw:place-items-center tw:py-10"><Spinner /></div>;
  const h = ctx.header ?? {}, s = ctx.signup, b = ctx.billing ?? {}, a = ctx.ava ?? {}, act = ctx.activity ?? {};
  const st = stateChip(h.state);
  return (
    <div className="tw:grid tw:gap-4">
      <Card className="tw:gap-3">
        <CardHeader>
          <CardTitle className="tw:text-lg">{h.business ?? "Not named yet"}</CardTitle>
          <CardDescription>{[h.industry, tierWords(h.plan)].filter(Boolean).join(". ")}</CardDescription>
          <CardAction><StatusBadge tone={st.tone}>{st.text}</StatusBadge></CardAction>
        </CardHeader>
        <CardContent className="tw:grid tw:gap-2">
          <Row k="Owner" v={h.owner} /><Row k="Email" v={h.email} /><Row k="Time zone" v={zoneWords(h.time_zone)} />
        </CardContent>
        <CardFooter className="tw:flex tw:flex-wrap tw:gap-2">
          {h.business_id ? <Button variant="outline" size="sm" className={TAP} onClick={() => onOpenBusiness?.(h.business_id)}><Icon name="storefront" size="sm" />Open business page</Button> : null}
          {s?.application_id && s?.submitted_at ? <Button variant="outline" size="sm" className={TAP} onClick={() => onOpenSignup?.(s.application_id)}><Icon name="how_to_reg" size="sm" />Open signup review</Button> : null}
          {h.business_id ? <Button variant="outline" size="sm" className={TAP} onClick={() => onCreateTicket?.(h.business_id)}><Icon name="confirmation_number" size="sm" />Create ticket from this chat</Button> : null}
        </CardFooter>
      </Card>
      {s ? (
        <Section icon="how_to_reg" title="Signup" locked={s.locked}>
          <Row k="Where" v={stepWords(s.step) ?? signupWords(s.status)} />
          <Row k="State" v={signupWords(s.status)} />
          <Row k="Card" v={s.captured_at ? `Charged ${dateUS(s.captured_at)}` : s.released_at ? "Hold released" : s.held_at ? `Held, ${money(s.hold_amount_minor)}` : "Not paid yet"} />
          <Row k="Hold ends" v={s.held_at && !s.captured_at && !s.released_at ? dateUS(s.hold_ends) : EMPTY} />
          <Row k="Photo ID" v={idWords(s.id_status)} />
          <Row k="Review" v={s.decision ? signupWords(s.decision) : s.submitted_at ? "Waiting for review" : "Not submitted"} />
        </Section>
      ) : null}
      <Section icon="payments" title="Billing" locked={b.locked}>
        <Row k="Last payment" v={b.last_paid ? `${money(b.last_paid.amount_minor, b.last_paid.currency)}, ${dateUS(b.last_paid.at)}` : EMPTY} />
        <Row k="Next renewal" v={dateUS(b.next_renewal)} />
        <Row k="Open bills" v={b.open_bills ? String(b.open_bills) : "No open bills"} />
        <Row k="Refunds" v={b.refunds ? String(b.refunds) : "No refunds"} />
        <Row k="Payments this month" v={b.paid_this_month > 1 ? <StatusBadge tone="warning">{b.paid_this_month} payments</StatusBadge> : String(b.paid_this_month ?? 0)} />
        {b.payment_stopped ? <Row k="Payment" v={<StatusBadge tone="danger">Payment stopped</StatusBadge>} /> : null}
      </Section>
      <Section icon="support_agent" title={`${RECEPTIONIST} and phone`} locked={a.locked}>
        <Row k="Receptionist" v={<StatusBadge tone={a.answering ? "success" : "neutral"}>{a.answering ? "Answering calls" : "Not live yet"}</StatusBadge>} />
        <Row k="Voice" v={a.voice} />
        <Row k="Number" v={a.number_last4 ? `${a.phone_choice === "keep" ? "Their number" : "New number"}, ending ${a.number_last4}` : a.phone_choice === "keep" ? "Keeping their number" : a.phone_choice === "new" ? "New local number, after approval" : EMPTY} />
      </Section>
      <Section icon="history" title="Recent activity">
        <Row k="Calls, last 7 days" v={act.calls_7_days ?? EMPTY} />
        <Row k="Alerts" v={act.open_alerts ? `${act.open_alerts} open` : "None open"} />
        <Row k="Open tickets" v={act.open_tickets ? `${act.open_tickets}, latest ${dateUS(act.last_ticket_at)}` : "No open tickets"} />
        <Row k="Past chats" v={act.past_chats?.length ? act.past_chats.map((c) => `${dateUS(c.at)}${c.reason_words ? `, ${c.reason_words}` : ""}`).join(". ") : "No earlier chats"} />
      </Section>
    </div>
  );
}

function ChatView({ id, onBack, onOpenBusiness, onOpenSignup, onCreateTicket }) {
  const [data, setData] = useState(null);
  const [ctx, setCtx] = useState(null);
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const [reply, setReply] = useState("");
  const [note, setNote] = useState("");
  const box = useRef(null);
  const load = useCallback(async () => {
    try { setData(await getChat(id)); setError(""); } catch (e) { setError(adminChatError(e)); }
  }, [id]);
  useEffect(() => { load(); const t = setInterval(load, 4000); return () => clearInterval(t); }, [load]);
  useEffect(() => { chatContext(id).then(setCtx, () => setCtx({ header: {} })); }, [id]);
  const count = data?.messages?.length ?? 0;
  useEffect(() => { if (box.current) box.current.scrollTop = box.current.scrollHeight; }, [count]);
  const act = async (fn) => {
    setBusy(true); setError("");
    try { const d = await fn(); if (d) setData(d); return true; } catch (e) { setError(adminChatError(e)); return false; } finally { setBusy(false); }
  };
  if (!data) {
    return (
      <div className="tw:grid tw:gap-4">
        <Button variant="ghost" className={`${TAP} tw:w-fit`} onClick={onBack}><Icon name="arrow_back" size="sm" />Live chat</Button>
        {error ? <ErrorLine text={error} onRetry={load} /> : <div role="status" className="tw:grid tw:place-items-center tw:py-10"><Spinner /></div>}
      </div>
    );
  }
  const chat = data.chat ?? {}, team = data.team ?? {};
  const mine = chat.status === "team" && team.assigned_to_me;
  const closed = chat.status === "closed";
  const taken = chat.status === "team" && !team.assigned_to_me;
  const name = ctx?.header?.owner ? `${ctx.header.owner}, the business` : "The business";
  const first = ctx?.header?.owner ? ctx.header.owner.split(" ")[0] : "the business";
  const why = reasonChip({ reason: chat.reason, critical: chat.critical, reason_words: team.reason_words });
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <Button variant="ghost" className={`${TAP} tw:w-fit`} onClick={onBack}><Icon name="arrow_back" size="sm" />Live chat</Button>
      <div className="tw:grid tw:items-start tw:gap-6 tw:lg:grid-cols-[minmax(0,1fr)_24rem]">
        <div className="tw:grid tw:gap-4">
          <Card className="tw:gap-0 tw:py-0">
            <CardHeader className="tw:border-b tw:border-border tw:py-4">
              <CardTitle>Chat with {ctx?.header?.business ?? "a new signup"}</CardTitle>
              <CardDescription>Started {dateUS(chat.created_at)}, {timeUS(chat.created_at)}{stepWords(chat.step) ? ` on ${stepWords(chat.step)}` : ""}</CardDescription>
              <CardAction className="tw:flex tw:flex-wrap tw:justify-end tw:gap-1">
                {why ? <StatusBadge tone={why.tone}>{why.text}</StatusBadge> : null}
                {mine ? <StatusBadge tone="info">You joined</StatusBadge> : <StatusBadge tone={statusChip(chat).tone}>{statusChip(chat).text}</StatusBadge>}
              </CardAction>
            </CardHeader>
            <CardContent ref={box} className="tw:max-h-[560px] tw:overflow-y-auto tw:p-4">
              <div className="tw:grid tw:content-start tw:gap-4">{(data.messages ?? []).map((m) => <Line key={m.id} m={m} name={name} />)}</div>
            </CardContent>
            {mine ? (
              <form className="tw:grid tw:gap-2 tw:border-t tw:border-border tw:p-4" onSubmit={async (e) => { e.preventDefault(); if (reply.trim() && await act(() => postChat(id, reply.trim(), false))) setReply(""); }}>
                <Field><Textarea aria-label="Reply" rows={2} maxLength={4000} value={reply} onChange={(e) => setReply(e.target.value)} placeholder={`Reply to ${first}. They see it in the chat.`} /></Field>
                <div className="tw:flex tw:flex-wrap tw:justify-between tw:gap-2">
                  <div className="tw:flex tw:gap-2">
                    <Button type="button" variant="outline" className={TAP} disabled={busy} onClick={() => act(() => leaveChat(id))}>Leave chat</Button>
                    <Button type="button" variant="outline" className={TAP} disabled={busy} onClick={() => act(() => closeChat(id))}>Close chat</Button>
                  </div>
                  <Button type="submit" className={TAP} disabled={busy || !reply.trim()}><Icon name="send" size="sm" />Send</Button>
                </div>
              </form>
            ) : closed ? (
              <div className="tw:border-t tw:border-border tw:p-4 tw:text-sm tw:text-muted-foreground">This chat is closed{chat.rating ? `. The business rated it ${chat.rating === "up" ? "helpful" : "not helpful"}.` : "."}</div>
            ) : (
              <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2 tw:border-t tw:border-border tw:p-4">
                <span className="tw:text-sm tw:text-muted-foreground">{taken ? `${chat.with} is in this chat.` : `Joining stops the assistant and tells ${first} a person is here.`}</span>
                <div className="tw:flex tw:gap-2">
                  {!taken ? <Button variant="outline" className={TAP} disabled={busy} onClick={() => act(() => closeChat(id))}>Close chat</Button> : null}
                  <Button className={TAP} disabled={busy} onClick={() => act(() => joinChat(id, taken))}><Icon name="support_agent" size="sm" />{taken ? "Take over" : "Join chat"}</Button>
                </div>
              </div>
            )}
          </Card>
          <ErrorLine text={error} onRetry={load} />
          {!mine && !closed ? (
            <Alert><Icon name="info" size="sm" /><AlertTitle>One person at a time</AlertTitle><AlertDescription>When you join, the others on the team see who joined and the chat leaves their waiting list. Anyone can still read it.</AlertDescription></Alert>
          ) : null}
          <Card className="tw:gap-3">
            <CardHeader><CardTitle>Internal note</CardTitle><CardDescription>Only our team sees notes. The business never does.</CardDescription></CardHeader>
            <CardContent>
              <Field><Textarea aria-label="Add a note" rows={2} maxLength={4000} value={note} onChange={(e) => setNote(e.target.value)} placeholder="Add a note for the team" /><FieldDescription>Notes are kept with the chat and logged.</FieldDescription></Field>
            </CardContent>
            <CardFooter><Button variant="outline" className={TAP} disabled={busy || !note.trim()} onClick={async () => { if (await act(() => postChat(id, note.trim(), true))) setNote(""); }}>Save note</Button></CardFooter>
          </Card>
        </div>
        <BusinessPanel ctx={ctx} onOpenBusiness={onOpenBusiness} onOpenSignup={onOpenSignup}
          onCreateTicket={(businessId) => onCreateTicket?.({ businessId, subject: `Live chat, ${dateUS(chat.created_at)}`, description: `From the Zella Voice Help chat started ${dateUS(chat.created_at)} at ${timeUS(chat.created_at)}.` })} />
      </div>
    </div>
  );
}

// The same chat, compact, beside a signup draft ("Continue this signup", D-348): the transcript, Join chat, replies,
// Leave and Close. The Live chat page keeps the full view with the business panel and notes.
export function ChatThread({ id, title = "Help chat" }) {
  const [data, setData] = useState(null);
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const [reply, setReply] = useState("");
  const box = useRef(null);
  const load = useCallback(async () => {
    try { setData(await getChat(id)); setError(""); } catch (e) { setError(adminChatError(e)); }
  }, [id]);
  useEffect(() => { load(); const t = setInterval(load, POLL_MS); return () => clearInterval(t); }, [load]);
  const count = data?.messages?.length ?? 0;
  // jump to the newest message only when the reader is already near the bottom (CodeAnt on PR 935, 5006595729)
  const stick = useRef(true);
  const onScroll = () => { stick.current = nearBottom(box.current); };
  useEffect(() => { if (box.current && stick.current) box.current.scrollTop = box.current.scrollHeight; }, [count]);
  const act = async (fn) => {
    setBusy(true); setError("");
    try { const d = await fn(); if (d) setData(d); return true; } catch (e) { setError(adminChatError(e)); return false; } finally { setBusy(false); }
  };
  const chat = data?.chat ?? {}, team = data?.team ?? {};
  const mine = chat.status === "team" && team.assigned_to_me;
  const taken = chat.status === "team" && !team.assigned_to_me;
  const why = data ? reasonChip({ reason: chat.reason, critical: chat.critical, reason_words: team.reason_words }) : null;
  return (
    <Card className="tw:gap-0 tw:py-0">
      <CardHeader className="tw:border-b tw:border-border tw:py-4">
        <CardTitle>{title}</CardTitle>
        {data ? <CardDescription>Started {dateUS(chat.created_at)}, {timeUS(chat.created_at)}</CardDescription> : null}
        {data ? (
          <div className="tw:mt-1 tw:flex tw:flex-wrap tw:gap-1">
            {why ? <StatusBadge tone={why.tone}>{why.text}</StatusBadge> : null}
            {mine ? <StatusBadge tone="info">You joined</StatusBadge> : <StatusBadge tone={statusChip(chat).tone}>{statusChip(chat).text}</StatusBadge>}
          </div>
        ) : null}
      </CardHeader>
      {/* focusable and named, so a keyboard can scroll the history (CodeAnt on PR 935, 5006438725) */}
      <CardContent ref={box} tabIndex={0} role="log" aria-label="Chat history" onScroll={onScroll} className="tw:max-h-[420px] tw:overflow-y-auto tw:p-4 tw:focus-visible:outline-2 tw:focus-visible:outline-ring">
        {!data ? (error ? <ErrorLine text={error} onRetry={load} /> : <div role="status" aria-label="Loading the chat" className="tw:grid tw:place-items-center tw:py-6"><Spinner /></div>)
          : <div className="tw:grid tw:content-start tw:gap-4">{(data.messages ?? []).map((m) => <Line key={m.id} m={m} name="The business" />)}</div>}
      </CardContent>
      {data && chat.status !== "closed" ? (mine ? (
        <form className="tw:grid tw:gap-2 tw:border-t tw:border-border tw:p-4" onSubmit={async (e) => { e.preventDefault(); if (reply.trim() && await act(() => postChat(id, reply.trim(), false))) setReply(""); }}>
          <Field><Textarea aria-label="Reply" rows={2} maxLength={4000} value={reply} onChange={(e) => setReply(e.target.value)} placeholder="Reply to the business. They see it in the chat." /></Field>
          <div className="tw:flex tw:flex-wrap tw:justify-between tw:gap-2">
            <Button type="button" variant="outline" className={TAP} disabled={busy} onClick={() => act(() => leaveChat(id))}>Leave chat</Button>
            <Button type="submit" className={TAP} disabled={busy || !reply.trim()}><Icon name="send" size="sm" />Send</Button>
          </div>
        </form>
      ) : (
        <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2 tw:border-t tw:border-border tw:p-4">
          <span className="tw:text-sm tw:text-muted-foreground">{taken ? `${chat.with} is in this chat.` : "Joining stops the assistant and tells the business a person is here."}</span>
          <Button className={TAP} disabled={busy} onClick={() => act(() => joinChat(id, taken))}><Icon name="support_agent" size="sm" />{taken ? "Take over" : "Join chat"}</Button>
        </div>
      )) : data ? <div className="tw:border-t tw:border-border tw:p-4 tw:text-sm tw:text-muted-foreground">This chat is closed.</div> : null}
      {data ? <div className="tw:px-4 tw:pb-2"><ErrorLine text={error} onRetry={load} /></div> : null}
    </Card>
  );
}

// openId: a chat to open (the toast's Join chat); onCounts: the counts for the tab's badge
export default function LiveChat({ openId, onOpenBusiness, onOpenSignup, onCreateTicket, onCounts }) {
  const [id, setId] = useState(openId ?? null);   // a new openId remounts this (SupportPage's key)
  return id ? <ChatView key={id} id={id} onBack={() => setId(null)} onOpenBusiness={onOpenBusiness} onOpenSignup={onOpenSignup} onCreateTicket={onCreateTicket} />
    : <ChatList onOpen={setId} onCounts={onCounts} />;
}
