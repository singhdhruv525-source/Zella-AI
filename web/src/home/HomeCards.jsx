// Home's cards (owner approved 22 Dec 2026), each reading its own real data with the member's session, so row level
// security returns this business's rows only and one card's failure never hides another. Where each figure comes from is
// listed in docs/PRODUCT.md (Home). Lists never show a phone number.
import { useState } from "react";
import { Area, AreaChart, CartesianGrid, XAxis } from "recharts";
import { Button } from "@/components/ui/button";
import { Calendar } from "@/components/ui/calendar";
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { ChartContainer, ChartTooltip, ChartTooltipContent } from "@/components/ui/chart";
import { Popover, PopoverContent, PopoverTrigger } from "@/components/ui/popover";
import { Progress } from "@/components/ui/progress";
import { Skeleton } from "@/components/ui/skeleton";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { StateView } from "@/components/zv/StateView.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { personName } from "../BusinessUI";
import { CB_CLOSED, CB_REASON } from "../BusinessWork";
import { callResult, isAnswered } from "../BusinessShared";
import { timeAgo, timeAgoLabel, todayInput } from "../businessTime";
import { deviceZone } from "../lib/time";
import { needsNowRows } from "../navigation/phoneHelpers";
import { supabase } from "../supabase";
import { RANGES, addDays, attentionRows, callbacksOverdue, callsByDay, comparison, dayBounds, messagesWaiting, nameOr, openNow, presetRange, rangeBounds, sumCalls, trend, withoutHelp } from "./homeReads";
import { allRows, countOf, rowsOf, useCard } from "./useCard";

const iso = (d) => d.toISOString();
const DISC = "tw:grid tw:size-9 tw:shrink-0 tw:place-items-center tw:rounded-full tw:bg-secondary";
const TREND = { up: "tw:text-[var(--zella-success)]", down: "tw:text-[var(--zella-danger)]", "": "" };
async function namesOf(ids) {
  const wanted = [...new Set(ids.filter(Boolean))];
  if (!wanted.length) return () => null;
  // a name that can't be read never fails the card: the row says "a caller" instead
  const { data } = await supabase.from("customers").select("id, first_name, last_name, company_name").in("id", wanted);
  const names = Object.fromEntries((data ?? []).map((p) => [p.id, personName(p)]));
  return (id) => names[id] ?? null;
}

// ---------- Page title row ----------
const shortDay = (date, year) => new Intl.DateTimeFormat("en-US", { month: "short", day: "numeric", ...(year ? { year: "numeric" } : {}), timeZone: "UTC" }).format(new Date(`${date}T12:00:00Z`));
export const rangeWords = (range, today) => (range ? daysWords(range, today) : "All dates");
const daysWords = ({ from, to }, today) => (from === to ? (from === today ? `Today, ${shortDay(from)}` : shortDay(from, true)) : `${shortDay(from, from.slice(0, 4) !== to.slice(0, 4))} to ${shortDay(to, true)}`);
const toDate = (s) => { const [y, m, d] = s.split("-").map(Number); return new Date(y, m - 1, d); };   // the picker draws plain calendar days
const toStr = (d) => todayInput(deviceZone(), d);

// The days Home shows: a preset, or any days picked in the calendar (one day is a single tap, then Apply).
// all: also "All dates", a null range (Calls and Messages).
export function DateRangePicker({ range, today, onChange, wide, all }) {
  const [open, setOpen] = useState(false);
  const [draft, setDraft] = useState(undefined);
  const words = range ? rangeWords(range, today) : "All dates";
  const choose = (next) => { onChange(next); setOpen(false); };
  return (
    <Popover open={open} onOpenChange={(o) => { setOpen(o); setDraft(undefined); }}>
      <PopoverTrigger asChild><Button variant="outline" aria-label={`Days shown: ${words}. Change`}><Icon name="calendar_today" size="sm" />{words}</Button></PopoverTrigger>
      <PopoverContent align={wide ? "end" : "start"} className="zv tw:max-h-[80dvh] tw:w-auto tw:overflow-y-auto tw:p-0">
        <div className="tw:flex tw:flex-col tw:sm:flex-row">
          <div className="tw:flex tw:flex-row tw:flex-wrap tw:gap-1 tw:border-b tw:border-border tw:p-2 tw:sm:flex-col tw:sm:border-e tw:sm:border-b-0">
            {all && <Button variant={range ? "ghost" : "secondary"} aria-pressed={!range} className="tw:justify-start" onClick={() => choose(null)}>All dates</Button>}
            {RANGES.map(([key, label]) => { const r = presetRange(key, today); const on = r.from === range?.from && r.to === range?.to; return <Button key={key} variant={on ? "secondary" : "ghost"} aria-pressed={on} className="tw:justify-start" onClick={() => choose(r)}>{label}</Button>; })}
          </div>
          <div>
            <Calendar mode="range" numberOfMonths={wide ? 2 : 1} defaultMonth={toDate(wide ? addDays(`${(range?.to ?? today).slice(0, 8)}01`, -1) : range?.to ?? today)} selected={draft ?? (range ? { from: toDate(range.from), to: toDate(range.to) } : undefined)}
              onSelect={(_, day) => setDraft((d) => (d?.from && !d.to && day >= d.from ? { from: d.from, to: day } : { from: day, to: undefined }))} />
            <div className="tw:flex tw:justify-end tw:border-t tw:border-border tw:p-2">
              <Button disabled={!draft?.from} onClick={() => choose({ from: toStr(draft.from), to: toStr(draft.to ?? draft.from) })}>{draft?.from ? `Show ${rangeWords({ from: toStr(draft.from), to: toStr(draft.to ?? draft.from) }, today)}` : "Pick a day or days"}</Button>
            </div>
          </div>
        </div>
      </PopoverContent>
    </Popover>
  );
}

// ---------- Number cards ----------
// One figure: its name, the number and one line under it. onOpen makes the whole card a button.
export function StatCard({ label, icon, value, status = "ready", failedText = "Couldn't load", retry, note, tone = "", onOpen, openLabel }) {
  return (
    <Card className="zv tw:relative tw:gap-1 tw:py-4" data-stat={label}>
      <CardHeader className="tw:gap-1 tw:px-4">
        <CardDescription className="tw:text-sm">{onOpen ? <button type="button" onClick={onOpen} aria-label={openLabel} className="tw:text-left tw:outline-none tw:after:absolute tw:after:inset-0 tw:after:rounded-xl tw:focus-visible:after:ring-[3px] tw:focus-visible:after:ring-ring">{label}</button> : label}</CardDescription>
        <CardAction><Icon name={icon} size="sm" className="tw:text-muted-foreground" /></CardAction>
        <CardTitle className="tw:min-h-8 tw:text-2xl tw:font-semibold tw:tabular-nums" aria-live="polite">
          {status === "loading" ? <><Skeleton className="tw:h-7 tw:w-12" /><span className="tw:sr-only">Loading</span></> : status === "failed" ? <span className="tw:text-sm tw:font-medium tw:text-destructive" role="alert">{failedText}</span> : value}
        </CardTitle>
      </CardHeader>
      <CardContent className="tw:min-h-5 tw:px-4 tw:text-xs tw:text-muted-foreground">
        {status === "failed" && retry ? <Button variant="link" className="tw:relative tw:h-auto tw:min-h-6 tw:p-0 tw:text-xs tw:pointer-coarse:min-h-[var(--zella-tap-min)]" onClick={retry}>Try again</Button>
          : status === "ready" ? <span className={TREND[tone]}>{note}</span> : status === "stale" ? "Couldn't refresh just now" : null}
      </CardContent>
    </Card>
  );
}
export const StatRow = ({ children, label }) => <section aria-label={label} className="tw:grid tw:grid-cols-2 tw:gap-4 tw:max-sm:[&>:last-child:nth-child(odd)]:col-span-2 tw:sm:grid-cols-3 tw:sm:gap-6 tw:xl:grid-cols-[repeat(auto-fit,minmax(0,1fr))] tw:xl:grid-flow-col tw:xl:auto-cols-fr">{children}</section>;

// A figure counted by the server. With range: that many in those days, against the days before. Without: right now.
//   count: (bounds) => a query with an exact count and no rows; toNow: it counts things as they happen (comparison)
export function CountStat({ id, workspace, label, icon, range, toNow, upIsGood = true, count, refresh, onOpen }) {
  const tz = workspace.timezone;
  const { data, status, retry } = useCard(async () => {
    if (!range) return { now: await countOf(count()) };
    // the days before are only for the comparison: if they can't be read, the figure still shows, without it
    const before = comparison(range, tz, { toNow });
    const [cur, prev] = await Promise.all([countOf(count(rangeBounds(range, tz))), countOf(count(before)).catch(() => null)]);
    return { now: cur, prev, words: before };
  }, `${id}|${workspace.id}|${range ? `${range.from}|${range.to}` : ""}`, refresh);
  const change = data && range ? trend(data.now, data.prev, upIsGood, data.words) : null;
  return <StatCard label={label} icon={icon} value={data?.now} status={status} retry={retry} note={range ? change?.text : "Right now"} tone={change?.tone} onOpen={onOpen} openLabel={onOpen ? `${label}: open` : undefined} />;
}

// A smaller figure as one line of a card: its name, the number, and a word or two beside it.
export function FactRow({ label, value, status = "ready", failedText = "Couldn't load", retry, note, tone = "", onOpen, openLabel }) {
  return (
    <li className="tw:relative tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:gap-3 tw:py-1 tw:text-sm">
      {onOpen ? <button type="button" onClick={onOpen} aria-label={openLabel} className="tw:flex-1 tw:text-left tw:text-muted-foreground tw:outline-none tw:after:absolute tw:after:inset-0 tw:after:rounded-[var(--zella-radius-control)] tw:focus-visible:after:ring-[3px] tw:focus-visible:after:ring-ring">{label}</button> : <span className="tw:flex-1 tw:text-muted-foreground">{label}</span>}
      {status === "loading" ? <><Skeleton className="tw:h-5 tw:w-10" /><span className="tw:sr-only">Loading</span></>
        : status === "failed" ? <><span role="alert" className="tw:font-medium tw:text-destructive">{failedText}</span>{retry ? <Button variant="link" className="tw:relative tw:px-1" onClick={retry}>Try again</Button> : null}</>
          : <>{note ? <span className={`tw:text-right tw:text-xs ${TREND[tone] || "tw:text-muted-foreground"}`}>{note}</span> : null}<span className="tw:text-base tw:font-semibold tw:tabular-nums">{value}</span></>}
    </li>
  );
}

// ---------- Cards ----------
// natural: as tall as what it holds, instead of its row
const CALLS_PANEL = "home-calls-panel";   // what the Week and Month tabs show
function HomeCard({ title, description, action, children, className = "", natural = false, panel, ...rest }) {
  return (
    <Card className={`zv tw:min-w-0 ${natural ? "" : "tw:h-full"} ${className}`} {...rest}>
      <CardHeader><CardTitle role="heading" aria-level={2}>{title}</CardTitle>{description ? <CardDescription className="tw:line-clamp-2">{description}</CardDescription> : null}{action ? <CardAction>{action}</CardAction> : null}</CardHeader>
      <CardContent className="tw:flex tw:flex-1 tw:flex-col" {...(panel ? { role: "tabpanel", ...panel } : {})}>{children}</CardContent>
    </Card>
  );
}
const Stale = ({ show, retry }) => (show ? <p role="status" className="tw:mb-2 tw:text-xs tw:text-muted-foreground">Couldn't refresh just now; showing the last answer. <button type="button" className="tw:font-medium tw:text-primary tw:underline" onClick={retry}>Try again</button></p> : null);

const SHOWN = 6;
// Calls and messages a person should handle, in one list. The callers waiting, overdue tasks and spam come from the same
// reads as the notification bell (signals), so the two always agree; the rest is read here, each source on its own.
export function NeedsAttentionCard({ workspace, signals, urgent, receptionist, refresh, can, onGo }) {
  const id = workspace.id;
  const { data, status, retry } = useCard(async () => {
    const week = iso(new Date(Date.now() - 7 * 864e5));
    const parts = await Promise.allSettled([
      rowsOf(callbacksOverdue(supabase.from("callbacks").select("id, customer_id, reason, summary, due_at"), id, CB_CLOSED).order("due_at").limit(SHOWN)),
      rowsOf(messagesWaiting(supabase.from("conversations").select("id, channel, subject, customer_id, handover_at, last_inbound_at"), id).order("last_inbound_at").limit(SHOWN)),
      rowsOf(supabase.from("calls_view").select("id, customer_id, created_at, metadata").eq("business_id", id).eq("status", "missed").gte("created_at", week).order("created_at", { ascending: false }).limit(50)),
    ]);
    if (parts.every((p) => p.status === "rejected")) throw parts[0].reason;
    const [callbacks, messages, calls] = parts.map((p) => p.value ?? []);
    const missed = calls.filter((c) => !c.metadata?.followed_up_at).slice(0, SHOWN);
    return { callbacks, messages, missed, who: await namesOf([...callbacks, ...messages, ...missed].map((r) => r.customer_id)), partial: parts.some((p) => p.status === "rejected") };
  }, `attention|${id}`, refresh);
  const others = needsNowRows({ overdue: signals.overdue, overdueTotal: signals.overdueTotal, spam: signals.spam });
  const rows = attentionRows({ waiting: signals.waiting, others, reasons: CB_REASON, receptionist, can, ...(data ?? {}) });
  const partial = data?.partial || signals.unavailable || status === "failed";
  const waitingFor = status === "loading" || signals.loading;
  return (
    <HomeCard title="Needs attention" description="Calls and messages a person should handle" action={urgent > 0 ? <StatusBadge tone="danger">{`${urgent} urgent`}</StatusBadge> : null}>
      <Stale show={status === "stale"} retry={retry} />
      {partial && (rows.length || status !== "failed") ? <p role="status" className="tw:mb-2 tw:text-sm tw:text-muted-foreground">Some of this couldn't be checked just now. <button type="button" className="tw:font-medium tw:text-primary tw:underline" onClick={() => { retry(); signals.refresh?.(); }}>Try again</button></p> : null}
      {rows.length ? (
        <ul className="tw:flex tw:flex-col tw:divide-y tw:divide-border">
          {rows.slice(0, SHOWN + 1).map((r) => (
            <li key={r.key}>
              <button type="button" onClick={() => onGo(r.page)} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:w-full tw:items-start tw:gap-3 tw:rounded-[var(--zella-radius-control)] tw:py-3 tw:text-left tw:outline-none tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring">
                <span aria-hidden="true" className={DISC}><Icon name={r.icon} size="sm" /></span>
                <span className="tw:min-w-0 tw:flex-1"><span className="tw:block tw:font-medium">{r.title}</span><span className="tw:line-clamp-2 tw:text-sm tw:text-muted-foreground">{r.note}</span></span>
                <span className="tw:flex tw:shrink-0 tw:flex-col tw:items-end tw:gap-1"><StatusBadge tone={r.tone}>{r.word}</StatusBadge>{r.at ? <span className="tw:text-xs tw:text-muted-foreground">{r.late ? `Due ${timeAgo(r.at)}` : timeAgoLabel(r.at)}</span> : null}</span>
              </button>
            </li>
          ))}
        </ul>
      ) : status === "failed" ? <StateView state="error" title="Couldn't load what needs attention" onRetry={() => { retry(); signals.refresh?.(); }} />
        : waitingFor ? <StateView state="loading" />
          : partial ? null : <StateView state="empty" title="Nothing needs you right now" detail={`Callers who ask for a person and messages ${receptionist} hands over show up here.`} />}
      {rows.length ? <Button variant="outline" className="tw:mt-4 tw:w-full" onClick={() => onGo("attention")}>Open Needs attention</Button> : null}
    </HomeCard>
  );
}

// The receptionist: is she answering, what was used this period (owners only, from billing: usage), and how the last week went.
export function AvaCard({ workspace, agent, name, phone, usage, stopped, refresh, can, onGo, onTest }) {
  const id = workspace.id, tz = workspace.timezone;
  const { data, status, retry } = useCard(async () => {
    const week = iso(new Date(Date.now() - 7 * 864e5));
    const answered = () => supabase.from("calls_view").select("id", { count: "exact", head: true }).eq("business_id", id).eq("ai_handled", true).gte("created_at", week);
    const { start } = rangeBounds(presetRange("today", todayInput(tz)), tz);
    // each line on its own: one that can't be read says so, the others still show
    const parts = await Promise.allSettled([
      Promise.all([countOf(answered()), countOf(answered().not("escalated_at", "is", null))]).then(([all, passed]) => withoutHelp(all, passed) ?? "No calls yet"),
      countOf(supabase.from("calls_view").select("id", { count: "exact", head: true }).eq("business_id", id).gte("escalated_at", iso(start))),
      can("knowledge") ? countOf(supabase.from("knowledge_gaps").select("id", { count: "exact", head: true }).eq("business_id", id).eq("status", "open")) : Promise.resolve(null),
      // the tables of hours and closures aren't readable from the browser; every member may read them through this function
      supabase.rpc("zella_business_settings", { p_business_id: id }).then(({ data: b, error }) => {
        if (error) throw error;
        return openNow(b?.hours ?? [], b?.closures ?? [], tz) ?? "Not set";
      }),
    ]);
    if (parts.every((p) => p.status === "rejected")) throw parts[0].reason;
    return parts.map((p) => (p.status === "fulfilled" ? p.value : "Couldn't load"));
  }, `ava|${id}`, refresh);
  const [help, passed, questions, hours] = data ?? [];
  const lines = [["Hours", hours], ["Answered without help, last 7 days", help], ["Passed to your team today", passed], ...(questions === null ? [] : [["Questions to review", questions]])];
  const fmt = (n) => Number(n ?? 0).toLocaleString("en-US");
  const { minutes, texts, emails } = usage.data?.usage ?? {};
  const used = minutes?.configured ? Math.round(Number(minutes.percent_used) || 0) : null;
  const anyUsage = [minutes, texts, emails].some((u) => u?.configured);
  const usedOf = (u) => (u?.configured ? `${fmt(u.used)} of ${fmt(u.included)}` : "Starts with your first billing period");
  const row = ([k, v]) => <div key={k} className="tw:flex tw:min-h-10 tw:items-center tw:justify-between tw:gap-3 tw:py-2"><dt className="tw:text-muted-foreground">{k}</dt><dd className="tw:text-right tw:font-medium tw:tabular-nums">{v ?? "–"}</dd></div>;
  return (
    <HomeCard natural title={`${name}, your receptionist`} description={agent.note || (phone ? `${agent.live ? "Answering on" : "Your number is"} ${phone}` : "No Zella Voice number connected yet")} action={<StatusBadge tone={agent.tone || "neutral"}>{agent.label}</StatusBadge>}>
      {used !== null ? (
        <div className="tw:mb-2">
          <div className="tw:mb-2 tw:flex tw:justify-between tw:text-sm"><span>Minutes this period</span><span className="tw:tabular-nums">{fmt(minutes.used)} of {fmt(minutes.included)}</span></div>
          <Progress value={Math.min(100, used)} aria-label={`${fmt(minutes.used)} of ${fmt(minutes.included)} minutes used`} />
        </div>
      ) : null}
      {anyUsage ? <dl className="tw:flex tw:flex-col tw:divide-y tw:divide-border tw:border-b tw:border-border tw:text-sm">{[...(used === null ? [["Minutes this period", usedOf(minutes)]] : []), ["Texts this period", usedOf(texts)], ["Emails this period", usedOf(emails)]].map(row)}</dl> : null}
      {usage.state === "failed" ? <p role="status" className="tw:py-2 tw:text-xs tw:text-muted-foreground">{usage.data ? "Couldn't refresh usage just now; showing the last numbers." : "Usage isn't available right now. It will try again in a minute."}</p> : null}
      <Stale show={status === "stale"} retry={retry} />
      {status === "loading" ? <StateView state="loading" rows={4} /> : status === "failed" ? <StateView state="error" title={`Couldn't load how ${name} is doing`} onRetry={retry} /> : (
        <dl className="tw:flex tw:flex-col tw:divide-y tw:divide-border tw:text-sm">{lines.map(row)}</dl>
      )}
      <div className="tw:mt-4 tw:flex tw:flex-wrap tw:gap-2">
        {can("knowledge") ? <Button variant="outline" className="tw:flex-1" onClick={() => onGo("knowledge")}>Teach {name}</Button> : null}
        {!stopped && <Button variant="outline" className="tw:flex-1" onClick={onTest}><Icon name="call" size="sm" />Test call</Button>}
      </div>
    </HomeCard>
  );
}

const CHART = { answered: { label: "Answered", color: "var(--chart-1)" }, missed: { label: "Missed", color: "var(--chart-3)" } };
const weekday = (date) => new Intl.DateTimeFormat("en-US", { weekday: "short", timeZone: "UTC" }).format(new Date(`${date}T12:00:00Z`));
// The 7 or 30 days ending on the last day shown, from the call records. The totals are written out under the chart, so
// nothing is said by color alone.
export function CallsCard({ workspace, to, refresh, receptionist, onOpen }) {
  const [span, setSpan] = useState("week");
  const tz = workspace.timezone;
  const days = { from: addDays(to, span === "week" ? -6 : -29), to };
  const { data, status, retry } = useCard(async () => {
    const calls = await allRows((from, last) => supabase.from("calls_view").select("id, created_at, status, ai_handled").eq("business_id", workspace.id)
      .gte("created_at", iso(dayBounds(days.from, tz).start)).lt("created_at", iso(dayBounds(to, tz).end)).order("created_at").order("id").range(from, last));
    return callsByDay(calls, days, tz);
  }, `calls|${workspace.id}|${span}|${to}`, refresh);
  const sum = data && sumCalls(data);
  const label = (date) => (span === "week" ? weekday(date) : shortDay(date));
  return (
    <HomeCard title={span === "week" ? "Calls this week" : "Calls this month"} description={`Answered by ${receptionist} and missed, by day`} panel={{ id: CALLS_PANEL, "aria-label": span === "week" ? "Calls this week" : "Calls this month" }}
      action={<Tabs value={span} onValueChange={setSpan}><TabsList className="tw:pointer-coarse:h-auto"><TabsTrigger className="tw:pointer-coarse:min-h-[var(--zella-tap-min)]" value="week" aria-controls={CALLS_PANEL}>Week</TabsTrigger><TabsTrigger className="tw:pointer-coarse:min-h-[var(--zella-tap-min)]" value="month" aria-controls={CALLS_PANEL}>Month</TabsTrigger></TabsList></Tabs>}>
      <Stale show={status === "stale"} retry={retry} />
      {status === "loading" ? <StateView state="loading" rows={4} /> : status === "failed" ? <StateView state="error" title="Couldn't load calls" onRetry={retry} />
        : !sum.total ? <StateView state="empty" title={`No calls in the last ${span === "week" ? 7 : 30} days`} detail="Each day's calls appear here." /> : (
          <>
            <ChartContainer config={CHART} className="tw:aspect-auto tw:min-h-56 tw:w-full tw:flex-1" aria-hidden="true">
              <AreaChart accessibilityLayer={false} data={data} margin={{ left: 12, right: 12, top: 8 }}>
                <CartesianGrid vertical={false} strokeDasharray="3 3" />
                <XAxis dataKey="date" tickLine={false} axisLine={false} tickMargin={8} tickFormatter={label} interval="preserveStartEnd" minTickGap={24} />
                <ChartTooltip cursor={false} content={<ChartTooltipContent labelFormatter={(_, p) => (p?.[0] ? shortDay(p[0].payload.date) : "")} />} />
                <Area dataKey="answered" type="monotone" fill="var(--color-answered)" fillOpacity={0.15} stroke="var(--color-answered)" strokeWidth={2} isAnimationActive={false} />
                <Area dataKey="missed" type="monotone" fill="var(--color-missed)" fillOpacity={0.1} stroke="var(--color-missed)" strokeWidth={2} strokeDasharray="5 4" isAnimationActive={false} />
              </AreaChart>
            </ChartContainer>
            <div className="tw:mt-4 tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2">
              <p className="tw:text-sm tw:text-muted-foreground">{sum.total} {sum.total === 1 ? "call" : "calls"}: {sum.answered} answered by {receptionist} (solid line), {sum.missed} missed (dashed line)</p>
              {onOpen ? <Button variant="outline" onClick={onOpen}>View calls</Button> : null}
            </div>
          </>
        )}
    </HomeCard>
  );
}

// The latest calls, messages and new customers, whatever the day.
export function ActivityCard({ workspace, refresh, receptionist, note }) {
  const id = workspace.id;
  const { data, status, retry } = useCard(async () => {
    const parts = await Promise.allSettled([
      rowsOf(supabase.from("calls_view").select("id, status, answered, direction, ai_handled, needs_human, customer_id, created_at, outcome").eq("business_id", id).order("created_at", { ascending: false }).limit(8)),
      rowsOf(supabase.from("conversations").select("id, channel, customer_id, last_message_at").eq("business_id", id).eq("ai_handled", true).not("last_message_at", "is", null).order("last_message_at", { ascending: false }).limit(8)),
      rowsOf(supabase.from("customers").select("id, first_name, last_name, company_name, created_at").eq("business_id", id).order("created_at", { ascending: false }).limit(8)),
    ]);
    if (parts.every((p) => p.status === "rejected")) throw parts[0].reason;
    const [calls, convos, people] = parts.map((p) => p.value ?? []);
    const who = await namesOf([...calls, ...convos].map((r) => r.customer_id));
    const rows = [
      ...calls.map((c) => {
        const name = nameOr(who(c.customer_id), "a caller");
        const [icon, text] = c.status === "missed" ? ["phone_missed", `Missed call from ${name}`] : c.needs_human ? ["support_agent", `${receptionist} handed ${name} to a person`]
          : !isAnswered(c) ? ["call", `Call with ${name}: ${callResult(c).label.toLowerCase()}`] : ["call", c.ai_handled ? `${receptionist} answered ${name}` : `Call with ${name}`];
        return { key: `call-${c.id}`, icon, text, at: c.created_at };
      }),
      ...convos.map((c) => ({ key: `message-${c.id}`, icon: c.channel === "email" ? "mail" : "sms", text: `${receptionist} replied by ${c.channel === "email" ? "email" : "text"} to ${nameOr(who(c.customer_id), "a contact")}`, at: c.last_message_at })),
      ...people.map((p) => ({ key: `person-${p.id}`, icon: "person_add", text: `New lead: ${nameOr(personName(p), "someone without a name yet")}`, at: p.created_at })),
    ].sort((a, b) => new Date(b.at) - new Date(a.at)).slice(0, SHOWN);
    return { rows, partial: parts.some((p) => p.status === "rejected") };
  }, `activity|${id}`, refresh);
  return (
    <HomeCard title="Recent activity" description="The latest calls, messages and new leads">
      <Stale show={status === "stale"} retry={retry} />
      {data?.partial && status === "ready" ? <p role="status" className="tw:mb-3 tw:text-xs tw:text-muted-foreground">Some of the latest activity couldn't be loaded. <button type="button" className="tw:font-medium tw:text-primary tw:underline" onClick={retry}>Try again</button></p> : null}
      {status === "loading" ? <StateView state="loading" rows={4} /> : status === "failed" ? <StateView state="error" title="Couldn't load activity" onRetry={retry} />
        : !data.rows.length ? <StateView state="empty" title="No activity yet" detail={note} /> : (
          <ul className="tw:flex tw:flex-col tw:gap-4">
            {data.rows.map((r) => (
              <li key={r.key} className="tw:flex tw:items-start tw:gap-3">
                <span aria-hidden="true" className={DISC}><Icon name={r.icon} size="sm" /></span>
                <div className="tw:min-w-0 tw:flex-1"><p className="tw:text-sm">{r.text}</p><p className="tw:text-xs tw:text-muted-foreground">{timeAgoLabel(r.at)}</p></div>
              </li>
            ))}
          </ul>
        )}
    </HomeCard>
  );
}
export { HomeCard };
