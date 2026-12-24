// The Calendar's other views (D-376): the week strip over the day, the month, and the bookings as a list (a phone's day too).
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { formatTime, todayInput } from "../businessTime";
import { CardWords, cardLabel } from "./Board";
import { LOOK, SMALL, TINT } from "./parts";
import { blockWords, dayNumber, lengthWords, loadWords, minutesOf, spanWords, stateOf, titleOf, weekdayName } from "./calendarModel";

const Full = ({ full, on }) => <span aria-hidden="true" className={`tw:block tw:h-1.5 tw:overflow-hidden tw:rounded-full ${on ? "tw:bg-primary-foreground/25" : "tw:bg-secondary"}`}><span className="tw:block tw:h-full tw:rounded-full tw:bg-[var(--zella-live)]" style={{ width: `${full ?? 0}%` }} /></span>;
const dayLabel = (d, x) => [titleOf("day", d), x && loadWords(x), x?.full != null && !x.closed && `${x.full}% full`].filter(Boolean).join(", ");

export const WeekStrip = ({ week, days, day, today, onPick }) => (
  <div role="group" aria-label="Choose a day" className="tw:-mx-1 tw:flex tw:gap-2 tw:overflow-x-auto tw:px-1 tw:py-1">
    {week.map((d) => { const x = days?.find((y) => y.day === d), on = d === day; return (
      <button key={d} type="button" aria-pressed={on} aria-label={dayLabel(d, x)} onClick={() => onPick(d)} className={`tw:flex tw:min-w-24 tw:flex-1 tw:cursor-pointer tw:flex-col tw:gap-2 tw:rounded-[var(--zella-radius-lg)] tw:border-0 tw:p-3 tw:text-left tw:outline-none tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring ${on ? "tw:bg-primary tw:text-primary-foreground" : "tw:bg-card tw:text-foreground tw:shadow-sm"}`}>
        <span className="tw:flex tw:items-baseline tw:justify-between"><span className={`tw:text-sm ${d === today ? "tw:font-bold" : ""}`}>{d === today ? "Today" : weekdayName(d)}</span><span className="tw:text-lg tw:font-bold tw:tabular-nums">{dayNumber(d)}</span></span>
        <Full full={x?.full} on={on} /><span className={`tw:truncate tw:text-xs ${on ? "" : "tw:text-muted-foreground"}`}>{x ? loadWords(x) : "–"}</span>
      </button>); })}
  </div>
);

export function Month({ cells, days, day, today, onPick }) {
  return (
    <Card className="tw:gap-0 tw:overflow-hidden tw:py-0"><div className="tw:grid tw:grid-cols-7">
      {cells.slice(0, 7).map((d) => <span key={d} className="tw:border-b tw:border-border tw:p-3 tw:text-xs tw:font-semibold tw:text-muted-foreground tw:max-sm:p-2 tw:max-sm:text-center">{weekdayName(d)}</span>)}
      {cells.map((d, i) => { const x = days?.find((y) => y.day === d), out = d.slice(0, 7) !== day.slice(0, 7); return (
        <button key={d} type="button" aria-label={dayLabel(d, x)} onClick={() => onPick(d)} className={`tw:flex tw:min-h-28 tw:min-w-0 tw:cursor-pointer tw:flex-col tw:items-stretch tw:gap-2 tw:border-0 tw:border-b tw:border-border tw:p-3 tw:text-left tw:text-foreground tw:outline-none tw:hover:bg-secondary/60 tw:focus-visible:ring-[3px] tw:focus-visible:ring-inset tw:focus-visible:ring-ring tw:max-sm:min-h-16 tw:max-sm:p-2 ${i % 7 === 6 ? "" : "tw:border-r"} ${d === today ? TINT.brand : "tw:bg-transparent"} ${out ? "tw:opacity-60" : ""}`}>
          <span className="tw:text-sm tw:font-semibold tw:tabular-nums">{dayNumber(d)}</span>
          {x && (x.booked ? <><span className="tw:truncate tw:text-xs tw:max-sm:hidden">{loadWords(x)}</span><Full full={x.full} />{x.label && <span className={`tw:truncate tw:max-sm:hidden ${SMALL}`}>{x.label}</span>}</> : x.closed ? <span className={`tw:truncate tw:max-sm:hidden ${SMALL}`}>{x.label || "Closed"}</span> : null)}
        </button>); })}
    </div></Card>
  );
}

// rows: bookings, open times and busy times of one day, in order. openWords(o): "Open with Ivy"
export function DayRows({ rows, ctx, onOpen, onBook, openWords }) {
  return (
    <ol className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-2 tw:p-0">
      {rows.map((r, i) => <li key={r.key} className="tw:grid tw:grid-cols-[68px_minmax(0,1fr)] tw:gap-2"><span className={`tw:pt-3 tw:tabular-nums ${SMALL}`}>{rows[i - 1] && formatTime(rows[i - 1].at, ctx.tz) === formatTime(r.at, ctx.tz) ? "" : formatTime(r.at, ctx.tz)}</span>
        {r.open ? <Button variant="outline" className="tw:h-14 tw:border-dashed" onClick={() => onBook(r.open)}><Icon name="add" size="sm" />{openWords(r.open)}</Button>
          : r.busy ? <span className="tw:flex tw:min-h-14 tw:items-center tw:gap-2 tw:rounded-[var(--zella-radius-control)] tw:bg-secondary tw:px-3 tw:text-sm tw:text-muted-foreground"><Icon name={r.busy.from_calendar ? "event_busy" : "block"} size="sm" /><span className="tw:min-w-0">{[blockWords(r.busy), ctx.staffName[r.busy.staff_id], spanWords(r.busy.start_time, r.busy.end_time, ctx.tz)].filter(Boolean).join(", ")}</span></span>
          : <button type="button" data-booking={r.b.id} aria-label={cardLabel(r.b, ctx)} onClick={() => onOpen(r.b)} className={`tw:flex tw:min-h-14 tw:cursor-pointer tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-control)] tw:border-0 tw:border-l-4 tw:px-3 tw:py-2 tw:text-left tw:text-foreground tw:outline-none tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring ${LOOK[stateOf(r.b)[0]].join(" ")}`}>
              <span className="tw:flex tw:min-w-0 tw:flex-1 tw:flex-col"><CardWords b={r.b} ctx={ctx} tall={false} who={[ctx.staffName[r.b.staff_id], lengthWords(minutesOf(r.b))].filter(Boolean).join(", ")} /></span><StatusBadge tone={stateOf(r.b)[2]}>{stateOf(r.b, ctx.arrived)[1]}</StatusBadge></button>}</li>)}
    </ol>
  );
}

export function ListView({ days, bookings, ctx, onOpen }) {
  const groups = days.map((d) => [d, bookings.filter((b) => todayInput(ctx.tz, new Date(b.start_time)) === d)]).filter(([, l]) => l.length);
  return <div className="tw:flex tw:flex-col tw:gap-6">{groups.map(([d, list]) => <section key={d} aria-label={titleOf("day", d)} className="tw:flex tw:flex-col tw:gap-3"><h2 className="tw:m-0 tw:text-sm tw:font-semibold">{titleOf("day", d)}</h2><DayRows rows={list.map((b) => ({ key: b.id, at: b.start_time, b }))} ctx={ctx} onOpen={onOpen} /></section>)}</div>;
}
