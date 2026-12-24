// The Staff page's schedule (D-383): a day as a timeline, one line a person, or the week as shifts.
import { useEffect, useRef } from "react";
import { cn } from "@/lib/utils";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Notice } from "@/components/zv/Notice.jsx";
import { StateView } from "@/components/zv/StateView.jsx";
import { Icon } from "@/Icon";
import { useLoad } from "../BusinessShared";
import { formatTime, todayInput } from "../businessTime";
import { clockOf, clockWords, dayNumber, hourWords, hoursShown, minuteOf, titleOf, weekdayName } from "../calendar/calendarModel";
import { navigate, usePlace } from "../router";
import { call } from "../siva/useDraft";
import { Face, H, MUTED, NOTE, STRIPES, edge } from "./parts";
import { addDays, dayOf, dayStart, hoursWord, hrefOf, placeIn, weekOf, workSpan } from "./staffModel";

export const loadSchedule = (id, days, tz) => call("zella_staff_schedule", { p_business_id: id, p_from: dayStart(days[0], tz).toISOString(), p_to: dayStart(addDays(days.at(-1), 1), tz).toISOString() });
const Name = ({ p, note }) => <span className="tw:sticky tw:start-0 tw:z-2 tw:flex tw:w-44 tw:shrink-0 tw:items-center tw:gap-3 tw:bg-card tw:py-3 tw:pe-2 tw:max-md:w-24"><Face name={p.name} color={p.color} className="tw:size-9 tw:text-xs tw:max-md:hidden" /><span className="tw:min-w-0 tw:text-sm"><span className="tw:block tw:truncate tw:font-semibold">{p.name}</span><span className={cn("tw:block", NOTE)}>{note}</span></span></span>;

function Day({ people, data, day, now, tz, booked }) {
  const box = useRef(null), info = data.days.find((d) => d.day === day) ?? { day }, [from, to] = hoursShown([info], people, data.bookings.filter((b) => todayInput(tz, new Date(b.start)) === day).map((b) => ({ start_time: b.start, end_time: b.end })), tz);
  const span = to - from, x = (m) => `${((Math.min(Math.max(m, from), to) - from) / span) * 100}%`, wide = (a, z) => `${((Math.min(z, to) - Math.max(a, from)) / span) * 100}%`;
  const at = todayInput(tz, now) === day ? minuteOf(now, day, tz) : null, shown = at !== null && at >= from && at <= to, hours = Array.from({ length: span / 60 }, (_, i) => from + i * 60);
  useEffect(() => { const b = box.current; if (b && shown) b.scrollLeft = Math.max(0, ((at - from) / span) * b.scrollWidth - b.clientWidth / 2); }, [day]);   // eslint-disable-line react-hooks/exhaustive-deps
  return (
    <div ref={box} tabIndex={0} role="region" aria-label="The day by person" className="tw:overflow-x-auto tw:rounded-md tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring tw:focus-visible:outline-none"><div style={{ minWidth: `${Math.max(880, (span / 60) * 72)}px` }}>
      <div className="tw:flex tw:border-b tw:border-border tw:pb-2 tw:text-xs"><span className="tw:sticky tw:start-0 tw:z-2 tw:w-44 tw:shrink-0 tw:bg-card tw:max-md:w-24" /><div aria-hidden="true" className="tw:relative tw:h-6 tw:flex-1">{hours.map((h) => !(shown && Math.abs(h + 15 - at) < 45) && <span key={h} className={cn("tw:absolute tw:pt-1 tw:whitespace-nowrap", MUTED)} style={{ insetInlineStart: x(h) }}>{hourWords(h / 60)}</span>)}
        {shown && <span className="tw:absolute tw:-translate-x-1/2 tw:rounded-full tw:bg-primary tw:px-2 tw:py-1 tw:font-semibold tw:whitespace-nowrap tw:text-primary-foreground" style={{ insetInlineStart: x(at) }}>{formatTime(now, tz)}</span>}</div></div>
      <ul className="tw:m-0 tw:list-none tw:p-0">{people.map((p) => {
        const d = dayOf(p, data, day, tz), off = d.whole ?? (!d.w ? { label: d.info.closed ? d.info.label || "Closed" : "Day off" } : null), lane = (j) => ({ top: `calc(${(j.lane / j.of) * 100}% + 8px)`, height: `calc(${100 / j.of}% - 16px)` });
        return <li key={p.id} className="tw:flex tw:items-stretch tw:border-b tw:border-border tw:last:border-0"><Name p={p} note={d.whole ? (d.whole.staff_id && d.whole.time_off ? "Time off" : "Unavailable") : workSpan(d.w) || (d.w ? "Hours not set" : "Off")} />
          <div className="tw:relative tw:h-18 tw:flex-1" style={{ backgroundImage: "linear-gradient(90deg, var(--zella-border) 1px, transparent 1px)", backgroundSize: `${(60 / span) * 100}% 100%` }}>
            {shown && <span aria-hidden="true" className="tw:absolute tw:inset-y-0 tw:w-0.5 tw:bg-[var(--zella-live)]" style={{ insetInlineStart: x(at) }} />}
            {off ? <span className="tw:absolute tw:inset-x-0.5 tw:inset-y-2 tw:flex tw:items-center tw:rounded-md tw:bg-[var(--zella-alt)] tw:px-2 tw:text-xs" style={STRIPES}><span className="tw:rounded tw:bg-card tw:px-2 tw:py-1 tw:font-medium">{off.label ?? (off.staff_id && off.time_off ? "Time off" : "Unavailable")}</span></span>
              : !d.w.unknown && <span aria-hidden="true" className="tw:absolute tw:inset-y-2 tw:rounded-md tw:border tw:border-dashed tw:border-[var(--zella-border-strong)]" style={{ insetInlineStart: x(d.w.from), width: wide(d.w.from, d.w.to) }} />}
            {!off && [d.w.rest && { id: "rest", from: d.w.rest[0], to: d.w.rest[1], label: "Break" }, ...d.blocks.map((b) => ({ ...b, label: b.staff_id && b.time_off ? "Time off" : "Unavailable" }))].filter((b) => b && b.to > from && b.from < to).map((b) => <span key={b.id} className="tw:absolute tw:inset-y-2 tw:overflow-hidden tw:rounded-md tw:bg-[var(--zella-alt)] tw:p-1 tw:text-xs" style={{ ...STRIPES, insetInlineStart: x(b.from), width: wide(b.from, b.to) }}><span className={cn("tw:rounded tw:bg-card tw:px-1", MUTED)}>{b.label}</span></span>)}
            {d.jobs.map((j) => <span key={j.id} title={[j.title, j.who, `${formatTime(j.start, tz)} to ${formatTime(j.end, tz)}`].filter(Boolean).join(", ")} className={cn("tw:absolute tw:overflow-hidden tw:rounded-md tw:px-2 tw:py-1 tw:text-xs", new Date(j.end) <= now && "tw:opacity-60")} style={{ ...edge(p.color), ...lane(j), insetInlineStart: `calc(${x(j.from)} + 2px)`, width: `calc(${wide(j.from, j.to)} - 4px)` }}>
              <span className="tw:block tw:truncate tw:font-semibold">{j.title ?? booked}</span>{j.of === 1 && <span className="tw:block tw:truncate tw:pt-0.5">{j.who ?? clockWords(clockOf(j.from))}</span>}<span className="tw:sr-only">, {formatTime(j.start, tz)} to {formatTime(j.end, tz)}</span></span>)}
          </div></li>; })}</ul>
    </div></div>
  );
}

function Week({ people, data, days, today, tz }) {
  const plan = people.map((p) => days.map((d) => dayOf(p, data, d, tz))), works = (i) => plan.filter((x) => x[i].w && !x[i].whole).length;
  return (
    <div tabIndex={0} role="region" aria-label="The week by person" className="tw:overflow-x-auto tw:rounded-md tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring tw:focus-visible:outline-none"><table className="tw:w-full tw:min-w-[880px] tw:table-fixed tw:border-separate tw:border-spacing-x-1 tw:border-spacing-y-1">
      <thead><tr><th scope="col" className="tw:w-44 tw:max-md:w-24"><span className="tw:sr-only">Name</span></th>{days.map((d, i) => { const info = data.days.find((x) => x.day === d), on = d === today; return <th key={d} scope="col" aria-current={on ? "date" : undefined} className={cn("tw:rounded-xl tw:p-3 tw:text-start tw:text-sm", on ? "tw:bg-primary tw:text-primary-foreground" : "tw:bg-[var(--zella-alt)]")}><span className="tw:flex tw:justify-between tw:font-semibold"><span>{on ? "Today" : weekdayName(d)}</span><span className="tw:tabular-nums">{dayNumber(d)}</span></span><span className={cn("tw:block tw:truncate tw:pt-1 tw:text-xs tw:font-normal", !on && MUTED)}>{info?.closed ? info.label || "Closed" : `${works(i)} working`}</span></th>; })}</tr></thead>
      <tbody>{people.map((p, n) => <tr key={p.id}><th scope="row" className="tw:p-0 tw:text-start tw:font-normal"><Name p={p} note={p.title} /></th>{plan[n].map((d, i) => <td key={days[i]} className="tw:p-0 tw:align-middle">{d.whole ? <span className="tw:flex tw:h-16 tw:items-center tw:rounded-md tw:bg-[var(--zella-alt)] tw:p-2 tw:text-xs tw:font-medium" style={STRIPES}><span className="tw:rounded tw:bg-card tw:px-1.5 tw:py-0.5">{d.whole.staff_id && d.whole.time_off ? "Time off" : "Unavailable"}</span></span>
        : d.w ? <span className="tw:flex tw:h-16 tw:flex-col tw:justify-center tw:rounded-md tw:px-2 tw:text-xs" style={edge(p.color)}><span className="tw:font-semibold tw:tabular-nums">{workSpan(d.w) || "Hours not set"}</span><span className="tw:pt-0.5">{[d.hours > 0 && hoursWord(d.hours), d.booked > 0 && `${d.booked} booked`].filter(Boolean).join(", ")}</span></span>
        : <span className={cn("tw:flex tw:h-16 tw:items-center tw:justify-center tw:rounded-md tw:border tw:border-dashed tw:border-border tw:text-xs", MUTED)}>{d.info.closed ? "Closed" : "Off"}</span>}</td>)}</tr>)}</tbody>
    </table></div>
  );
}

export function Schedule({ workspace, base, page, now, tz, words, refreshKey }) {
  const place = usePlace(), today = todayInput(tz, now), { view, day } = placeIn(place.search, today), days = view === "week" ? weekOf(day) : [day], people = page.people.filter((p) => p.is_active);
  const { data, error, loading, reload } = useLoad(async () => ({ of: days.join(), ...(await loadSchedule(workspace.id, days, tz)) }), [workspace.id, days.join(), tz, refreshKey]);
  const go = (to) => navigate(hrefOf(base, { tab: "schedule", view, ...to, day: (to.day ?? day) === today ? null : to.day ?? day })), move = (n) => go({ day: addDays(day, n * (view === "week" ? 7 : 1)) }), known = data?.of === days.join() ? data : null;
  return (
    <Card className="tw:gap-4"><CardHeader className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3"><CardTitle className="tw:text-base"><h2 className="tw:m-0 tw:text-base tw:font-semibold">{titleOf(view, day)}</h2></CardTitle>
      <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-1"><Button type="button" variant="ghost" size="icon" className="tw:size-11" aria-label={`Previous ${view}`} onClick={() => move(-1)}><Icon name="chevron_left" /></Button><Button type="button" variant="outline" className={H} onClick={() => go({ day: today })}>Today</Button><Button type="button" variant="ghost" size="icon" className="tw:size-11" aria-label={`Next ${view}`} onClick={() => move(1)}><Icon name="chevron_right" /></Button>
        <Tabs value={view} onValueChange={(v) => go({ view: v })} activationMode="manual"><TabsList aria-label="View" className="tw:h-auto!">{[["day", "Day"], ["week", "Week"]].map(([k, l]) => <TabsTrigger key={k} value={k} className="tw:h-10 tw:px-5">{l}</TabsTrigger>)}</TabsList></Tabs></div></CardHeader>
      <CardContent aria-busy={loading} className="tw:flex tw:flex-col tw:gap-3">
        {error && known && <Notice tone="warning" icon="history" role="alert" title="Showing the last schedule we loaded" action={<Button type="button" variant="outline" className={H} onClick={reload}>Try again</Button>}>{error}</Notice>}
        {!people.length ? <StateView state="empty" title={`No active ${words.many.toLowerCase()}`} detail="Add someone to see their schedule here." /> : !known ? (error ? <StateView state="error" title="The schedule didn't load" detail={error} onRetry={reload} retrying={loading} /> : <StateView state="loading" rows={5} />)
          : view === "week" ? <Week people={people} data={known} days={days} today={today} tz={tz} /> : <Day people={people} data={known} day={day} now={now} tz={tz} booked="Booked" />}</CardContent></Card>
  );
}
