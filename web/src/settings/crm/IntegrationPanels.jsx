// The Integrations tab's panels (D-387, from the approved drawing web/src/dev/KitIntegrationsPage.jsx): one connection in a side panel on the same page, Add integration, a request to
// the Zella Voice team, recent activity and "Using another CRM?". A calendar's sign in starts and stops here; everything with several steps keeps its own page (BusinessSettings.jsx).
// Each read that failed says so in its own box with Try again, and nothing is said to be saved or sent before the server confirms it (UX-1, UX-2).
import { useId, useState } from "react";
import { cn } from "@/lib/utils";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { InputGroup, InputGroupAddon, InputGroupInput } from "@/components/ui/input-group";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Sheet, SheetContent, SheetDescription, SheetFooter, SheetHeader, SheetTitle } from "@/components/ui/sheet";
import { Skeleton } from "@/components/ui/skeleton";
import { Textarea } from "@/components/ui/textarea";
import { Icon } from "@/Icon";
import { formatDateTime, formatRelative } from "../../lib/format";
import { BottomSheet } from "../../navigation/BottomSheet";
import { usePhoneLayout } from "../../navigation/usePhoneLayout";
import { TINT } from "../../tasks/taskLook";
import { BrandLogo } from "./BrandLogo";
import { CRM_CHOICES, CRM_LIMIT, META_REQUEST, REQUEST_LIMIT, actionsOf, activityFor, activityLine, addable, crmName, crmPick, doesFor, factsOf, replaces, requestProblem, shown, stripOf } from "./integrationsModel";
import { Confirm, Dot, H, MUTED, NOTE, Problem, WriteButton } from "./parts";

const FILL = { info: "var(--zella-info)", success: "var(--zella-success)", warning: "var(--zella-warning)", brand: "var(--zella-live)", danger: "var(--zella-danger)", plain: "var(--zella-border-strong)" };
// a status color as a dot or a bar: the color never speaks alone, the words beside it say the same
export const Spot = ({ t, className }) => <span aria-hidden="true" className={className} style={{ background: FILL[t] ?? FILL.plain }} />;
export const Line = ({ v, t }) => <span aria-hidden="true" className="tw:block tw:h-2 tw:overflow-hidden tw:rounded-full tw:bg-[var(--zella-border)]"><span className="tw:block tw:h-full tw:rounded-full" style={{ width: `${Math.max(0, Math.min(100, v))}%`, background: FILL[t] }} /></span>;
// the kit's status pill: an outline with a colored dot and the word
export const Pill = ({ t = "plain", children }) => <Badge variant="outline" className="tw:gap-1.5 tw:bg-card tw:font-normal tw:whitespace-nowrap"><Spot t={t} className="tw:size-1.5 tw:rounded-full" />{children}</Badge>;
const None = ({ children }) => <p className={cn("tw:m-0 tw:text-sm", MUTED)}>{children}</p>;
const When = ({ at, zone, now }) => <time dateTime={at} title={formatDateTime(at, zone)} className={cn(NOTE, "tw:whitespace-nowrap")}>{formatRelative(at, now)}</time>;
const Box = ({ title, sub, body, children }) => <Card className="tw:min-w-0 tw:gap-4"><CardHeader><CardTitle className="tw:text-base"><h2 className="tw:m-0 tw:text-base tw:font-semibold">{title}</h2></CardTitle><p className={cn(NOTE, "tw:pt-1.5")}>{sub}</p></CardHeader><CardContent className={body}>{children}</CardContent></Card>;
// a box whose own read didn't answer says so in its place and offers Try again; the rest of the page stays
const Part = ({ load, what, rows = 3, children }) => (load.data ? children(load.data)
  : load.error ? <div role="alert" className="tw:flex tw:flex-col tw:items-start tw:gap-3 tw:text-sm"><span><b className="tw:block tw:font-semibold">{what} didn&apos;t load</b><span className={MUTED}>{load.error}</span></span><Button type="button" variant="outline" className={H} disabled={load.loading} onClick={load.reload}>Try again</Button></div>
    : <div role="status" className="tw:flex tw:flex-col tw:gap-3"><span className="tw:sr-only">Loading</span>{Array.from({ length: rows }, (_, i) => <Skeleton key={i} className="tw:h-9 tw:w-full" />)}</div>);

export function ActivityBox({ load, zone, now, words }) {
  return <Box title="Recent activity" sub="What your connections did, newest first"><Part load={load} what="Recent activity" rows={4}>{(o) => (!o.activity.length ? <None>No activity yet</None>
    : <ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:p-0">{o.activity.slice(0, 8).map((a, i) => { const l = activityLine(a, words); return <li key={`${a.at}:${i}`} className="tw:flex tw:items-center tw:gap-3 tw:py-3 tw:text-sm tw:first:pt-0 tw:last:pb-0"><Dot icon={l.icon} tint={l.tint} /><span className="tw:min-w-0 tw:flex-1"><span className="tw:block tw:font-medium">{l.title}</span>{l.sub && <span className={cn("tw:block tw:truncate", MUTED)}>{l.sub}</span>}</span><When at={a.at} zone={zone} now={now} /></li>; })}</ul>)}</Part></Box>;
}

// which CRM the business uses today, so the Zella Voice team sees which to build (Admin, Operations, Integrations)
function CrmForm({ saved, api, ctx, words, onSaved }) {
  const id = useId(), first = crmPick(saved), [choice, setChoice] = useState(first.choice), [other, setOther] = useState(first.other), [busy, setBusy] = useState(false), [problem, setProblem] = useState("");
  const now = crmName(choice, other), same = !now.problem && (now.name ?? null) === (saved ?? null);
  async function save(e) {
    e.preventDefault(); if (busy || !ctx.edit) return; if (now.problem) return setProblem(now.problem);
    setBusy(true); setProblem(""); try { await api.saveCrm(ctx.w.id, now.name); ctx.onNotice("CRM saved."); await onSaved(); } catch (x) { setProblem(x.message); } setBusy(false);
  }
  return <form noValidate onSubmit={save} className="tw:flex tw:flex-col tw:gap-4"><div className="tw:flex tw:flex-col tw:gap-2 tw:[&_[data-slot=native-select-wrapper]]:w-full"><Label htmlFor={id}>CRM you use today</Label>
    <NativeSelect id={id} className="tw:h-11 tw:w-full" disabled={!ctx.edit || busy} value={choice} onChange={(e) => { setChoice(e.target.value); setProblem(""); }}>{CRM_CHOICES.map((c) => <NativeSelectOption key={c} value={c}>{c}</NativeSelectOption>)}</NativeSelect></div>
    {choice === "Another one" && <div className="tw:flex tw:flex-col tw:gap-2"><Label htmlFor={`${id}n`}>Its name</Label><Input id={`${id}n`} className="tw:h-11 tw:w-full" maxLength={CRM_LIMIT} disabled={!ctx.edit || busy} value={other} onChange={(e) => { setOther(e.target.value); setProblem(""); }} /></div>}
    <Problem always>{problem}</Problem><WriteButton type="submit" variant="outline" disabled={!ctx.edit || busy || same}>{busy ? "Saving…" : "Save"}</WriteButton>
    <p className={NOTE}>Until it is built, the Zella Voice team can bring your {words.customer.toLowerCase()} list in from a file.</p></form>;
}
export function OtherCrmBox({ load, api, ctx, words }) {
  return <Box title="Using another CRM?" sub="Tell us which one. We build the ones businesses ask for most."><Part load={load} what="Your CRM" rows={2}>{(o) => <CrmForm key={o.otherCrm ?? ""} saved={o.otherCrm} api={api} ctx={ctx} words={words} onSaved={load.reload} />}</Part></Box>;
}

// a note to the Zella Voice team: it becomes a support request, and "sent" is said only once the server has it
export function RequestForm({ api, ctx, label, start = "", onSent }) {
  const id = useId(), [text, setText] = useState(start), [busy, setBusy] = useState(false), [problem, setProblem] = useState("");
  async function send(e) {
    e.preventDefault(); if (busy || !ctx.edit) return; const wrong = requestProblem(text); if (wrong) return setProblem(wrong);
    setBusy(true); setProblem(""); try { await api.request(ctx.w.id, text.trim()); setText(""); ctx.onNotice("Request sent. The Zella Voice team answers it in your support requests."); onSent?.(); } catch (x) { setProblem(x.message); } setBusy(false);
  }
  return <form noValidate onSubmit={send} className="tw:flex tw:flex-col tw:gap-2"><Label htmlFor={id}>{label}</Label><Textarea id={id} rows={2} maxLength={REQUEST_LIMIT} placeholder="Tell us which service and what you want it to do" disabled={!ctx.edit || busy} value={text} onChange={(e) => { setText(e.target.value); setProblem(""); }} />
    <Problem always>{problem}</Problem><WriteButton type="submit" variant="outline" className="tw:self-start" disabled={!ctx.edit || busy}>{busy ? "Sending…" : "Send request"}</WriteButton></form>;
}
export function RequestDialog({ api, ctx, onClose }) {
  return <Dialog open onOpenChange={(o) => !o && onClose()}><DialogContent className="zv tw:gap-4 tw:sm:max-w-md"><DialogHeader><DialogTitle>Request an integration</DialogTitle><DialogDescription>Tell us which service you need. The Zella Voice team reads every request.</DialogDescription></DialogHeader>
    <RequestForm api={api} ctx={ctx} label="Your request" onSent={onClose} /></DialogContent></Dialog>;
}

// Add integration: everything that isn't connected in one list, and a request for what isn't on it
export function AddDialog({ cards, api, ctx, onPick, onClose }) {
  const [q, setQ] = useState(""), list = shown(addable(cards), "All", q);
  return <Dialog open onOpenChange={(o) => !o && onClose()}><DialogContent className="zv tw:max-h-[calc(100dvh-2rem)] tw:gap-4 tw:overflow-y-auto tw:sm:max-w-xl">
    <DialogHeader><DialogTitle>Add integration</DialogTitle><DialogDescription>Connect a service to Zella Voice. You can disconnect it any time.</DialogDescription></DialogHeader>
    <InputGroup className="tw:h-11"><InputGroupAddon><Icon name="search" size="sm" /></InputGroupAddon><InputGroupInput aria-label="Search" placeholder="Search" value={q} onChange={(e) => setQ(e.target.value)} /></InputGroup>
    {list.length ? <ul className="tw:m-0 tw:max-h-96 tw:list-none tw:divide-y tw:divide-border tw:overflow-y-auto tw:p-0">{list.map((c) => <li key={c.key} className="tw:flex tw:items-center tw:gap-3 tw:py-3 tw:text-sm"><BrandLogo service={c} /><span className="tw:min-w-0 tw:flex-1"><span className="tw:block tw:font-medium">{c.name}</span><span className={cn("tw:block tw:truncate", MUTED)}>{c.what}</span></span>
      {c.verb ? <Button type="button" variant={c.state === "bad" ? "default" : "outline"} className={H} aria-label={`${c.verb} ${c.name}`} onClick={() => onPick(c)}>{c.verb}</Button> : <Pill>Not available yet</Pill>}</li>)}</ul>
      : <None>{q.trim() ? "No services match your search" : "Every service is connected"}</None>}
    <div className="tw:border-t tw:border-border tw:pt-4"><RequestForm api={api} ctx={ctx} label="Need something else?" onSent={onClose} /></div>
  </DialogContent></Dialog>;
}

const Fact = ({ l, children }) => <div className="tw:flex tw:justify-between tw:gap-4 tw:text-sm"><dt className={cn("tw:shrink-0", MUTED)}>{l}</dt><dd className="tw:m-0 tw:min-w-0 tw:text-end tw:font-medium tw:break-words">{children || "–"}</dd></div>;
const Head = ({ children }) => <p className="tw:m-0 tw:pb-3 tw:text-sm tw:font-semibold">{children}</p>;
const OPENING = { google: "Opening Google…", outlook: "Opening Microsoft…" };

// One connection, on the same page: what it does, the account, when it last worked, and how to stop it. over: the page's own read (activity and leads), which may have failed.
// Focus goes to the panel itself, not to its first button (UX-17), and back to the card's button when it closes.
export function ServicePanel({ card, cards, api, ctx, over, words, onClose, onReload }) {
  const phone = usePhoneLayout(), [opener] = useState(() => document.activeElement), [busy, setBusy] = useState(""), [problem, setProblem] = useState(""), [asking, setAsking] = useState(null);
  const now = ctx.now.getTime(), [tint, icon, text] = stripOf(card, now), act = actionsOf(card), facts = factsOf(card, { zone: ctx.w.timezone, now, leads: over.data?.leads?.byService }), recent = activityFor(over.data?.activity, card.key).slice(0, 5);
  const other = replaces(card, cards), off = !ctx.edit || Boolean(busy), many = words.appointments.toLowerCase();
  const open = async () => window.location.assign(await api.startCalendar(ctx.w.id, card.provider));
  async function start() { setProblem(""); setBusy("start"); try { await open(); } catch (x) { setBusy(""); setProblem(x.message); } }
  const close = (label, variant = "outline") => <Button type="button" variant={variant} className={H} disabled={Boolean(busy)} onClick={onClose}>{label}</Button>;
  const body = <>
    <div className={cn("tw:flex tw:items-center tw:gap-3 tw:rounded-xl tw:p-3 tw:text-sm", TINT[tint], "tw:text-foreground")}><Icon name={icon} size="sm" /><span className="tw:min-w-0 tw:flex-1">{text}</span>{act.retry && <Button type="button" variant="outline" className={cn(H, "tw:bg-card")} onClick={onReload}>Try again</Button>}</div>
    {facts.length > 0 && <dl className="tw:m-0 tw:flex tw:flex-col tw:gap-3">{facts.map(([l, v]) => <Fact key={l} l={l}>{v}</Fact>)}</dl>}
    <div><Head>What it does</Head><ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-3 tw:p-0 tw:text-sm">{doesFor(card, words).map(([i, t, s]) => <li key={s} className="tw:flex tw:gap-3"><span aria-hidden="true" style={{ color: FILL[t] }}><Icon name={i} size="sm" /></span><span>{s}</span></li>)}</ul></div>
    {!card.fixed && <div><Head>Recent activity</Head>{over.data ? (recent.length ? <ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:p-0 tw:text-sm">{recent.map((a, i) => <li key={`${a.at}:${i}`} className="tw:flex tw:justify-between tw:gap-3 tw:py-2.5"><span className="tw:min-w-0">{activityLine(a, words).short}</span><When at={a.at} zone={ctx.w.timezone} now={now} /></li>)}</ul> : <None>No activity yet</None>)
      : over.error ? <div role="alert" className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3 tw:text-sm"><span className={MUTED}>Recent activity didn&apos;t load.</span><Button type="button" variant="outline" className={H} disabled={over.loading} onClick={over.reload}>Try again</Button></div> : <None>…</None>}</div>}
    {act.ask && <RequestForm api={api} ctx={ctx} label="Your request" start={META_REQUEST} onSent={onClose} />}
    {act.stop && <p className={NOTE}>Disconnecting stops the sync. {words.appointments} already in your calendar stay there.</p>}
    <Problem>{problem}</Problem>
  </>;
  const footer = card.provider ? <>{act.stop && <WriteButton variant="outline" className="tw:text-[var(--zella-danger)]" disabled={off} onClick={() => setAsking("stop")}>Disconnect</WriteButton>}
    {act.start ? <>{!act.stop && close("Close")}<WriteButton disabled={off} onClick={() => (other ? setAsking("replace") : start())}>{busy === "start" ? OPENING[card.provider] : act.start}</WriteButton></> : close("Done", "default")}</>
    : act.go ? <>{close("Close")}<Button type="button" className={H} onClick={() => ctx.onGo(card.to)}>{act.go}</Button></> : close("Close");
  const asks = <>
    {asking === "stop" && <Confirm title={`Disconnect ${card.name}?`} verb="Disconnect" onClose={() => setAsking(null)} onDone={(said) => { setAsking(null); ctx.onNotice(said); onReload(); onClose(); }} work={async () => { await api.stopCalendar(ctx.w.id); return "Calendar disconnected."; }}>
      Zella Voice stops adding {many} to it and stops reading its busy times. {words.appointments} already in that calendar stay there. Its saved sign in details are deleted.</Confirm>}
    {asking === "replace" && <Confirm title={`Connect ${card.name}?`} verb="Connect" onClose={() => setAsking(null)} onDone={() => {}} work={open}>
      A business has one calendar, so {other} is disconnected once {card.name} is connected. {words.appointments} already in {other} stay there.</Confirm>}
  </>;
  // on a phone the question takes the sheet's place while it is asked: the app's own sheet and the kit's dialog each keep the keyboard, so only one is open at a time
  if (phone) return asking ? asks : <BottomSheet title={card.name} description={card.what} onClose={onClose} busy={Boolean(busy)} size="fit" footer={<div className="zv tw:flex tw:w-full tw:flex-wrap tw:gap-2 tw:[&>*]:flex-1">{footer}</div>}><div className="zv tw:flex tw:flex-col tw:gap-6">{body}</div></BottomSheet>;
  return <Sheet open onOpenChange={(o) => { if (!o && !busy && !asking) onClose(); }}>
    <SheetContent className="zv tw:gap-0 tw:outline-none! tw:sm:max-w-md" onOpenAutoFocus={(e) => { e.preventDefault(); e.currentTarget.focus({ preventScroll: true }); }} onCloseAutoFocus={(e) => { e.preventDefault(); if (opener?.isConnected) opener.focus({ preventScroll: true }); }}>
      <SheetHeader className="tw:pe-14"><div className="tw:flex tw:items-center tw:gap-3"><BrandLogo service={card} size="tw:size-12" /><div className="tw:min-w-0"><SheetTitle className="tw:text-lg">{card.name}</SheetTitle><SheetDescription>{card.what}</SheetDescription></div></div></SheetHeader>
      <div className="tw:flex tw:min-h-0 tw:flex-1 tw:flex-col tw:gap-6 tw:overflow-y-auto tw:px-4 tw:pb-4">{body}</div>
      <SheetFooter className="tw:flex-row tw:flex-wrap tw:border-t tw:border-border tw:[&>*]:flex-1">{footer}</SheetFooter>{asks}
    </SheetContent></Sheet>;
}
