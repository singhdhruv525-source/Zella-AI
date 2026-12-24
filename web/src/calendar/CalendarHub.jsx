// The Calendar (D-376, owner approved 24 Dec 2026; REQ-CRM-08; ARCHITECTURE 18.4b): one page for every industry. The week on top, then the day by
// person (or by table where people are seated), the week, the month or a list. /app/calendar?view=&day=&who=. The database decides every
// booking and says what is open (sql/zella_calendar_page.sql); before that file is applied the bookings still show, without how full a day is.
import { useEffect, useMemo, useState } from "react";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuLabel, DropdownMenuRadioGroup, DropdownMenuRadioItem, DropdownMenuSeparator, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";
import { InputGroup, InputGroupAddon, InputGroupInput } from "@/components/ui/input-group";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Notice } from "@/components/zv/Notice.jsx";
import { StateView } from "@/components/zv/StateView.jsx";
import { Icon } from "@/Icon";
import { changed, explain, loadPeople, orThrow, useLoad } from "../BusinessShared";
import { formatLongDate, todayInput, zonedDateTime } from "../businessTime";
import { makeTerm } from "../businessWorkspace";
import { Ask } from "../clients/parts";
import { usePhoneLayout } from "../navigation/usePhoneLayout";
import { PAYMENT_STOP_READ_ONLY } from "../paymentStop";
import { receptionistName } from "../receptionistName";
import { navigate, usePlace } from "../router";
import { supabase } from "../supabase";
import { todayConfig } from "../todayConfig";
import { PersonHead, TableBoard, TimeBoard } from "./Board";
import { BookingSheet } from "./BookingSheet";
import { DayRows, ListView, Month, WeekStrip } from "./Days";
import { BlockTime, NewBooking, useBookingLists } from "./NewBooking";
import { SMALL, TINT } from "./parts";
import { Waiting } from "./Waiting";
import { FILTERS, VIEWS, aroundRequests, blockFor, blockWords, clockOf, count, dayNumber, dayStart, found, guestsAt, hoursShown, hrefOf, isLive, matches, minuteOf, minutesOf, monthOf, nameOf, notYet, offHours, placeIn, rangeOf, sections, spanWords, step, sumWords, titleOf, weekOf, weekdayName, workWords } from "./calendarModel";
import { moveBooking } from "./saves";
import { addDays } from "../home/homeReads";

const TAP = "tw:min-h-[var(--zella-tap-min)]";
const NAME = "id, customer_id, title, appointment_type, status, booking_state, start_time, end_time, staff_id, table_ids, resource_ids, party_size, location, checked_in_at, metadata, external_event_id, conflict_note, hold_expires_at";
// what the database had before this page: the same bookings, without opening hours or how full a day is
async function oldRange(businessId, from, to, who, tz) {
  const start = dayStart(from, tz).toISOString(), end = dayStart(addDays(to, 1), tz).toISOString();
  let q = supabase.from("appointments").select(NAME).eq("business_id", businessId).gte("start_time", start).lt("start_time", end).order("start_time").limit(1000);
  if (who) q = q.eq("staff_id", who);
  const [rows, blocks] = await Promise.all([q, supabase.from("blocked_times").select("id, title, reason, start_time, end_time, all_day, staff_id, resource_id, source").eq("business_id", businessId).lt("start_time", end).gt("end_time", start).order("start_time")]);
  const bookings = orThrow(rows), people = await loadPeople(bookings.map((b) => b.customer_id)), days = [];
  for (let d = from; d <= to; d = addDays(d, 1)) days.push({ day: d, closed: false, opens: null, closes: null, label: null });
  return { old: true, days, more: bookings.length === 1000, calendars: [], blocks: orThrow(blocks).map((b) => ({ ...b, from_calendar: ["google", "outlook"].includes(b.source) ? b.source : null })),
    bookings: bookings.filter((b) => !(b.booking_state === "tentative" && b.hold_expires_at && new Date(b.hold_expires_at) < new Date())).map((b) => { const p = people[b.customer_id]; return { ...b, first_name: p?.first_name, last_name: p?.last_name, company_name: p?.company_name, resources: [], planned: Boolean(b.metadata?.planned), by_ai: ["zella", "ai_receptionist"].includes(b.metadata?.source), repeats: Boolean(b.metadata?.recurring_plan_id), synced: Boolean(b.external_event_id), conflict: Boolean(b.conflict_note) }; }) };
}

export function CalendarSection({ workspace, industry, base, can, stopped = false, refreshKey, onNotice, onOpenPerson, onChanged }) {
  const tz = workspace.timezone, term = makeTerm(workspace), cfg = todayConfig(industry), phone = usePhoneLayout(), receptionist = receptionistName(workspace);
  const words = { one: term("appointment").toLowerCase(), many: term("appointments").toLowerCase() }, guests = { one: term("customer").toLowerCase(), many: term("customers").toLowerCase() };
  const canEdit = workspace.role !== "viewer" && !stopped;
  const place = usePlace(), [now, setNow] = useState(() => new Date());
  useEffect(() => { const t = setInterval(() => setNow(new Date()), 60000); return () => clearInterval(t); }, []);
  const today = todayInput(tz, now), { view, day, who } = placeIn(place.search, today), [from, to] = rangeOf(view, day);
  const go = (next) => navigate(hrefOf(base, { view, day, who, ...next }, today));
  const [filter, setFilter] = useState("open"), [find, setFind] = useState(""), [open, setOpen] = useState(null), [block, setBlock] = useState(null), [form, setForm] = useState(null), [drop, setDrop] = useState(null), [bump, setBump] = useState(0);

  // ---------- What it reads ----------
  const lists = useBookingLists(workspace, can), staff = useMemo(() => lists.data?.staff ?? [], [lists.data]), tables = useMemo(() => lists.data?.tables ?? [], [lists.data]);
  const again = `${refreshKey}:${bump}`, byTable = view === "day" && tables.length > 0;
  const range = useLoad(async () => {
    if (view === "month") return null;
    const { data, error } = await supabase.rpc("zella_calendar_range", { p_business_id: workspace.id, p_from: from, p_to: to, p_staff_id: who });
    if (error && !notYet(error)) throw error;
    return { key: `${from}${to}${who}`, ...(error ? await oldRange(workspace.id, from, to, who, tz) : data) };
  }, [workspace.id, from, to, who, view === "month", again]);
  const strip = view === "month" ? monthOf(day) : weekOf(day);
  const days = useLoad(async () => {
    if (view === "list") return null;
    const { data, error } = await supabase.rpc("zella_calendar_days", { p_business_id: workspace.id, p_from: strip[0], p_to: strip.at(-1), p_staff_id: who });
    if (notYet(error)) return { old: true };
    if (error) throw error;
    return data;
  }, [workspace.id, strip[0], strip.at(-1), who, view === "list", again]);
  const openings = useLoad(async () => {
    if (view !== "day" || day < today) return [];
    const { data, error } = await supabase.rpc("zella_calendar_openings", { p_business_id: workspace.id, p_day: day });
    if (notYet(error)) return null;
    if (error) throw error;
    return { day, rows: data };
  }, [workspace.id, day, view === "day", today, again]);
  const waiting = useLoad(async () => {
    const { data, error } = await supabase.rpc("zella_calendar_waiting", { p_business_id: workspace.id });
    if (notYet(error)) return null;
    if (error) throw error;
    return data;
  }, [workspace.id, again]);

  const refresh = () => { setBump((n) => n + 1); onChanged?.(); };
  const saved = (message) => { setForm(null); setOpen(null); setBlock(null); setDrop(null); onNotice(message); refresh(); };

  // ---------- As it is on the page ----------
  const d = range.data?.key === `${from}${to}${who}` ? range.data : null, fresh = d && !range.error, free = openings.data?.day === day ? openings.data.rows.filter((o) => !who || o.staff_id === who) : null;
  const bookings = useMemo(() => (d?.bookings ?? []).filter((b) => matches(b, filter, null) && (view !== "list" || found(b, find))), [d, filter, find, view]);
  const member = staff.find((m) => m.id === who), ctx = { tz, industry, guests, arrived: cfg.arrived, receptionist, staffName: Object.fromEntries(staff.map((m) => [m.id, m.name])) };
  const inDay = (list, x) => list.filter((b) => todayInput(tz, new Date(b.start_time)) === x);
  const blocksOn = (x, id) => { const a = dayStart(x, tz), z = dayStart(addDays(x, 1), tz); return (d?.blocks ?? []).filter((b) => new Date(b.start_time) < z && new Date(b.end_time) > a && (id === undefined ? !b.resource_id && !b.table_id : blockFor(b, id))); };
  const rooms = (d?.blocks ?? []).filter((b) => b.resource_id && view === "day");
  const columns = useMemo(() => {
    if (!d || view === "month" || view === "list" || byTable) return [];
    if (view === "week") return d.days.map((x) => { const list = inDay(bookings, x.day), n = list.filter(isLive).length; return { key: x.day, day: x.day, info: x, staffId: who ?? undefined, bookings: list, blocks: blocksOn(x.day, who ?? undefined), openings: [],
      head: <><h2 className="tw:m-0 tw:text-sm tw:font-semibold"><button type="button" onClick={() => go({ view: "day", day: x.day })} className="tw:cursor-pointer tw:border-0 tw:bg-transparent tw:p-0 tw:font-semibold tw:text-foreground tw:outline-none tw:hover:underline tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring">{weekdayName(x.day)} {dayNumber(x.day)}</button></h2><p className={`tw:m-0 tw:truncate ${SMALL}`}>{x.closed && !n ? x.label || "Closed" : `${n} booked`}</p></> }; });
    const x = d.days[0], shown = who ? staff.filter((m) => m.id === who) : staff;
    if (!shown.length || !cfg.staffColumn) return [{ key: "all", day, info: x, staffId: undefined, bookings, blocks: blocksOn(day, undefined), openings: aroundRequests((free ?? []).filter((o) => !o.table_id), bookings), head: <PersonHead name={member?.name ?? "All bookings"} words={workWords(null, x)} /> }];
    const loose = bookings.filter((b) => !shown.some((m) => m.id === b.staff_id));
    return [...shown.map((m) => ({ key: m.id, day, info: x, staffId: m.id, member: m, bookings: bookings.filter((b) => b.staff_id === m.id), blocks: blocksOn(day, m.id), openings: aroundRequests((free ?? []).filter((o) => o.staff_id === m.id), bookings.filter((b) => b.staff_id === m.id)), head: <PersonHead name={m.name} words={[m.title, workWords(m, x)].filter(Boolean).join(", ")} /> })),
      ...(loose.length && !who ? [{ key: "none", day, info: x, staffId: "", bookings: loose, blocks: blocksOn(day, ""), openings: [], head: <PersonHead name="Unassigned" words={count(loose.length, words.one, words.many)} /> }] : [])];
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [d, bookings, free, staff, who, view, day, byTable]);
  const shownStaff = member ? [member] : view === "day" && !byTable && cfg.staffColumn ? staff : [], hours = d ? hoursShown(d.days, shownStaff, [...bookings, ...(free ?? []).map((o) => ({ start_time: o.start, end_time: o.end }))], tz) : [540, 1080];
  const board = columns.map((c) => ({ ...c, off: c.key === "none" ? [] : offHours(c.member ?? (view === "week" ? member : null), c.info, ...hours).filter(([a, z]) => !c.blocks.some((b) => minuteOf(b.start_time, c.day, tz) <= a && (minuteOf(b.end_time, c.day, tz) || 1440) >= z)) }));
  const rows = !d || view !== "day" ? [] : [...bookings.map((b) => ({ key: b.id, at: b.start_time, b })), ...(canEdit ? free ?? [] : []).map((o) => ({ key: `o${o.staff_id ?? o.table_id ?? ""}${o.start}`, at: o.start, open: o })), ...blocksOn(day, who ?? undefined).map((b) => ({ key: `b${b.id}`, at: new Date(Math.max(new Date(b.start_time), dayStart(day, tz))).toISOString(), busy: b }))].filter((r) => day !== today || new Date(r.b?.end_time ?? r.open?.end ?? r.busy.end_time) > now || r.b?.status === "scheduled").sort((a, b) => new Date(a.at) - new Date(b.at));
  const seats = tables.reduce((n, t) => n + (t.max_party ?? 0), 0), load = byTable ? Array.from({ length: Math.round((hours[1] - hours[0]) / 60) }, (_, i) => [hours[0] / 60 + i, guestsAt(bookings, day, hours[0] + i * 60, tz)]) : [];

  // ---------- What it changes ----------
  const book = (x) => setForm({ day, staffId: who ?? "", ...x });
  const bookAt = canEdit ? (c, min) => book({ day: c.day, time: clockOf(min), staffId: c.staffId || who || "" }) : undefined;
  async function moved(b, c, min, { yes = false, over = false } = {}) {
    const start = zonedDateTime(c.day, clockOf(min), tz), end = new Date(start.getTime() + minutesOf(b) * 60000), to2 = c.staffId === undefined ? b.staff_id ?? "" : c.staffId;
    const res = await moveBooking({ workspace, staff, booking: b, start, end, staffId: to2, yes, over, overlap: Boolean(d?.book_anyway) });
    if (res.id) return saved(`${nameOf(b)} moved to ${formatLongDate(start, tz)}, ${spanWords(start, end, tz)}.`);
    if (res.ask) return setDrop({ b, c, min, said: res, yes: yes || !res.taken });
    setDrop(null); onNotice(res.refused); refresh();
  }
  async function unblock() {
    const { error } = block.table_id ? await supabase.rpc("zella_table_action", { p_business_id: workspace.id, p_action: "unblock", p_args: { block_id: block.id } }) : await changed(supabase.from("blocked_times").delete().eq("business_id", workspace.id).eq("id", block.id));
    if (error) { setBlock(null); onNotice(explain(error)); return; }
    saved("Time unblocked.");
  }

  const w = waiting.data, requests = w?.requests.n ?? 0, line = can("waitlist") ? w?.waitlist.n ?? 0 : 0, filters = Number(filter !== "open"), nothing = d && !bookings.length;
  const month = days.data && !days.data.old ? days.data : null, sum = view === "month" ? (month ? count(month.filter((x) => x.day.slice(0, 7) === day.slice(0, 7)).reduce((n, x) => n + x.booked, 0), words.one, words.many) : "") : d ? sumWords(bookings, view === "day" ? free : null, { words, guests: cfg.guests ? guests : null, past: day < today }) : "";
  const viewName = VIEWS.find(([k]) => k === view)[1];
  return (
    <div className="zv tw:grid tw:grid-cols-[minmax(0,1fr)] tw:gap-6">
      <div className="tw:flex tw:flex-wrap tw:items-end tw:justify-between tw:gap-x-4 tw:gap-y-3">
        <div className="tw:min-w-0"><h1 className="tw:m-0 tw:text-2xl tw:font-bold">{titleOf(view, day)}</h1><p aria-live="polite" className="tw:m-0 tw:min-h-5 tw:text-sm tw:text-muted-foreground">{[sum, member && `with ${member.name}`].filter(Boolean).join(" ")}</p></div>
        <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:max-sm:w-full tw:max-sm:justify-between">
          <div className="tw:flex tw:items-center"><Button variant="ghost" size="icon" aria-label="Previous" onClick={() => go({ day: step(view, day, -1) })}><Icon name="chevron_left" size="sm" /></Button><Button variant="outline" aria-current={day === today ? "date" : undefined} onClick={() => go({ day: today })}>Today</Button><Button variant="ghost" size="icon" aria-label="Next" onClick={() => go({ day: step(view, day, 1) })}><Icon name="chevron_right" size="sm" /></Button></div>
          {phone ? <><DropdownMenu modal={false}><DropdownMenuTrigger asChild><Button variant="outline" aria-label={`View: ${viewName}`}>{viewName}<Icon name="expand_more" size="sm" /></Button></DropdownMenuTrigger><DropdownMenuContent className="zv"><DropdownMenuRadioGroup value={view} onValueChange={(v) => go({ view: v })}>{VIEWS.map(([k, l]) => <DropdownMenuRadioItem key={k} value={k} className={TAP}>{l}</DropdownMenuRadioItem>)}</DropdownMenuRadioGroup></DropdownMenuContent></DropdownMenu>
            {canEdit && <DropdownMenu modal={false}><DropdownMenuTrigger asChild><Button variant="outline" size="icon" aria-label="More"><Icon name="more_horiz" size="sm" /></Button></DropdownMenuTrigger><DropdownMenuContent align="end" className="zv"><DropdownMenuItem className={TAP} onSelect={() => setForm({ block: true })}>Block time</DropdownMenuItem></DropdownMenuContent></DropdownMenu>}</>
            : <><Tabs value={view} onValueChange={(v) => go({ view: v })} activationMode="manual"><TabsList aria-label="View" className="tw:h-[var(--zella-tap-min)]!">{VIEWS.map(([k, l]) => <TabsTrigger key={k} value={k} className="tw:min-h-9 tw:px-3">{l}</TabsTrigger>)}</TabsList></Tabs>
              {canEdit && <Button variant="outline" onClick={() => setForm({ block: true })}><Icon name="block" size="sm" />Block time</Button>}</>}
          {canEdit && !phone && <Button data-pn-page-action onClick={() => book({})}><Icon name="add" size="sm" />New {words.one}</Button>}
        </div>
      </div>
      {stopped && workspace.role !== "viewer" && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{PAYMENT_STOP_READ_ONLY}</p>}
      {view === "day" && <WeekStrip week={strip} days={month} day={day} today={today} onPick={(x) => go({ day: x })} />}
      <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:sm:gap-3">
        {requests > 0 && <Button variant="secondary" className={`${TINT.warning} tw:text-foreground!`} onClick={() => setForm({ waiting: true })}><Icon name="pending_actions" size="sm" />{count(requests, "pending request", "pending requests")}</Button>}
        {line > 0 && <Button variant="secondary" onClick={() => setForm({ waiting: true })}><Icon name="hourglass_top" size="sm" />Waitlist ({line.toLocaleString("en-US")})</Button>}
        {staff.length > 1 && cfg.staffColumn && <DropdownMenu modal={false}><DropdownMenuTrigger asChild><Button variant="outline"><Icon name="badge" size="sm" />{member?.name ?? `All ${term("staff_plural").toLowerCase()}`}<Icon name="expand_more" size="sm" /></Button></DropdownMenuTrigger><DropdownMenuContent align="start" className="zv tw:max-h-96 tw:overflow-y-auto"><DropdownMenuRadioGroup value={who ?? "*"} onValueChange={(v) => go({ who: v === "*" ? null : v })}>{[["*", `All ${term("staff_plural").toLowerCase()}`], ...staff.map((m) => [m.id, m.name])].map(([k, l]) => <DropdownMenuRadioItem key={k} value={k} className={TAP}>{l}</DropdownMenuRadioItem>)}</DropdownMenuRadioGroup></DropdownMenuContent></DropdownMenu>}
        {view !== "month" && <DropdownMenu modal={false}><DropdownMenuTrigger asChild><Button variant="ghost" aria-label={`Filters${filters ? ", 1 on" : ""}`}><Icon name="filter_list" size="sm" />Filters{filters > 0 && <Badge variant="secondary" aria-hidden="true">1</Badge>}</Button></DropdownMenuTrigger><DropdownMenuContent align="start" className="zv"><DropdownMenuLabel>Show</DropdownMenuLabel><DropdownMenuRadioGroup value={filter} onValueChange={setFilter}>{FILTERS.map(([k, l]) => <DropdownMenuRadioItem key={k} value={k} className={TAP}>{l}</DropdownMenuRadioItem>)}</DropdownMenuRadioGroup>{filters > 0 && <><DropdownMenuSeparator /><DropdownMenuItem className={TAP} onSelect={() => setFilter("open")}>Clear</DropdownMenuItem></>}</DropdownMenuContent></DropdownMenu>}
        {view === "list" && <InputGroup className="tw:h-[var(--zella-tap-min)] tw:min-w-52 tw:flex-1 tw:sm:max-w-xs"><InputGroupAddon><Icon name="search" size="sm" /></InputGroupAddon><InputGroupInput type="search" value={find} onChange={(e) => setFind(e.target.value)} aria-label={`Search ${words.many}`} placeholder="Search name or service" /></InputGroup>}
        {!phone && view !== "month" && <ul aria-label="Colors" className={`tw:m-0 tw:ms-auto tw:flex tw:list-none tw:flex-wrap tw:gap-x-4 tw:gap-y-1 tw:p-0 ${SMALL}`}>{[["tw:bg-[var(--zella-info)]", "Booked"], ["tw:bg-[var(--zella-success)]", cfg.arrived], ["tw:bg-[var(--zella-warning)]", "Requested or on hold"], ["tw:bg-[var(--zella-border-strong)]", "Completed"]].map(([c, l]) => <li key={l} className="tw:flex tw:items-center tw:gap-1.5"><span aria-hidden="true" className={`tw:size-2 tw:rounded-full ${c}`} />{l}</li>)}<li className="tw:flex tw:items-center tw:gap-1"><Icon name="record_voice_over" size="sm" />Booked by {receptionist}</li></ul>}
      </div>
      {rooms.length > 0 && <div className="tw:flex tw:flex-wrap tw:gap-2">{rooms.map((b) => <Button key={b.id} variant="outline" onClick={() => setBlock(b)}><Icon name="meeting_room" size="sm" />{[lists.data?.resources.find((r) => r.id === b.resource_id)?.name ?? "Room", blockWords(b), spanWords(b.start_time, b.end_time, tz)].join(", ")}</Button>)}</div>}
      {lists.error && <Notice tone="warning" icon="group" role="alert" title="Staff didn't load" action={<Button variant="outline" onClick={lists.reload}>Try again</Button>}>{lists.error}</Notice>}
      {days.error && view !== "month" && <Notice tone="warning" icon="calendar_month" role="alert" title="Daily capacity didn't load" action={<Button variant="outline" onClick={days.reload}>Try again</Button>}>{days.error}</Notice>}
      {waiting.error && <Notice tone="warning" icon="pending_actions" role="alert" title="Requests and the waitlist didn't load" action={<Button variant="outline" onClick={waiting.reload}>Try again</Button>}>{waiting.error}</Notice>}
      {openings.error && view === "day" && <Notice tone="warning" icon="event_available" role="alert" title="Available times didn't load" action={<Button variant="outline" onClick={openings.reload}>Try again</Button>}>{openings.error}</Notice>}
      {d && range.error && <Notice tone="warning" icon="history" role="alert" title="Showing the last loaded data" action={<Button variant="outline" onClick={range.reload}>Try again</Button>}>{range.error}</Notice>}
      {fresh && d.more && <Notice tone="warning" icon="info" title="Some bookings aren't shown">Choose one team member or a shorter period.</Notice>}

      <div aria-busy={range.loading || days.loading}>
        {view === "month" ? (month ? <Month cells={strip} days={month} day={day} today={today} onPick={(x) => go({ view: "day", day: x })} /> : days.error ? <StateView state="error" title="The month didn't load" detail={days.error} onRetry={days.reload} retrying={days.loading} /> : days.data?.old ? <StateView state="empty" title="The month view isn't available yet" detail="Available after the next Zella Voice update." /> : <StateView state="loading" rows={6} />)
          : !d || (!lists.data && !lists.error) ? (range.error && !range.loading ? <StateView state="error" title="The calendar didn't load" detail={range.error} onRetry={range.reload} retrying={range.loading} /> : <StateView state="loading" rows={8} />)
          : view === "list" || (phone && view === "day") ? (nothing && !(view === "day" && rows.length) ? <div className="tw:pb-6 tw:text-center"><StateView state="empty" title={find || filters ? "No matches" : `No ${words.many}`} detail={find || filters ? "Try a different search or filter." : view === "day" ? "Nothing is scheduled for this date." : "Nothing is scheduled for these 2 weeks."} />{(find || filters > 0) && <Button variant="outline" onClick={() => { setFind(""); setFilter("open"); }}>Clear</Button>}</div>
            : view === "list" ? <ListView days={d.days.map((x) => x.day)} bookings={bookings} ctx={ctx} onOpen={setOpen} />
            : <DayRows rows={rows} ctx={ctx} onOpen={setOpen} onBook={(o) => book({ time: clockOf(minuteOf(o.start, day, tz)), staffId: o.staff_id ?? "" })} openWords={(o) => (o.staff_id ? `Available with ${ctx.staffName[o.staff_id]?.split(" ")[0] ?? "the team"}` : o.table_id ? `Available, ${tables.find((t) => t.id === o.table_id)?.name ?? "a table"}` : "Available")} />)
          : byTable ? <TableBoard groups={sections(tables)} bookings={bookings} openings={free ?? []} blocks={d.blocks} onOpenBlock={setBlock} day={day} range={hours} load={load} seats={seats} ctx={ctx} now={now} onOpen={setOpen} onBook={canEdit ? (min) => book({ time: clockOf(min) }) : undefined} />
          : <TimeBoard columns={board} range={hours} ctx={ctx} now={now} tight={view === "week"} onOpen={setOpen} onOpenBlock={setBlock} onBook={bookAt} onMove={canEdit ? moved : undefined} />}
      </div>

      {open && <BookingSheet key={open.id} workspace={workspace} industry={industry} b={open} staff={staff} tables={tables} stopped={stopped} overlap={Boolean(d?.book_anyway)} can={can} receptionist={receptionist} onClose={() => setOpen(null)} onChanged={() => { setOpen(null); refresh(); }} onNotice={onNotice} onOpenPerson={onOpenPerson} onWrite={(id) => navigate(`${base}/inbox?to=${id}`)} onGoCall={(id) => navigate(`${base}/calls?call=${id}`)} />}
      {form?.waiting && <Waiting load={waiting} workspace={workspace} term={term} canEdit={canEdit} waitlist={can("waitlist")} onOpen={(r) => { setForm(null); setOpen({ ...r, status: "scheduled", booking_state: "requested", end_time: new Date(new Date(r.start_time).getTime() + r.minutes * 60000).toISOString() }); }} onOpenPerson={onOpenPerson} onClose={() => setForm(null)} onChanged={(m) => { onNotice(m); refresh(); }} />}
      {form?.block && <BlockTime workspace={workspace} staff={staff} staffId={who ?? ""} day={day < today ? today : day} onClose={() => setForm(null)} onSaved={saved} />}
      {form && !form.block && !form.waiting && <NewBooking workspace={workspace} industry={industry} can={can} initial={{ ...form, day: form.day < today ? today : form.day }} overlap={Boolean(d?.book_anyway)} onClose={() => setForm(null)} onSaved={saved} />}
      {block && <Ask title={blockWords(block)} yes={canEdit && !block.from_calendar ? "Unblock time" : "Close"} no={canEdit && !block.from_calendar ? "Cancel" : "Back"} onNo={() => setBlock(null)} onYes={canEdit && !block.from_calendar ? unblock : () => setBlock(null)}>{[formatLongDate(block.start_time, tz), block.all_day ? "all day" : spanWords(block.start_time, block.end_time, tz), ctx.staffName[block.staff_id] ?? (block.resource_id ? null : "all staff")].filter(Boolean).join(", ")}. {block.from_calendar ? "Managed in the connected calendar. Changes sync automatically." : block.reason ?? "Bookings aren't accepted during this time."}</Ask>}
      {drop && <Ask title="Scheduling conflict" yes="Reschedule" onNo={() => { setDrop(null); refresh(); }} onYes={() => moved(drop.b, drop.c, drop.min, { yes: drop.yes, over: Boolean(drop.said.taken) })}>{drop.said.ask}</Ask>}
    </div>
  );
}
