// The Calendar's board (D-376): the day by person, the week by day, and a restaurant's evening by table. A booking opens on a press and moves by
// dragging; Reschedule does the same from the keyboard and on a phone. An open time books itself on a press.
import { useEffect, useMemo, useRef, useState } from "react";
import { Avatar, AvatarFallback } from "@/components/ui/avatar";
import { Card } from "@/components/ui/card";
import { Icon } from "@/Icon";
import { initials } from "../BusinessUI";
import { formatTime, todayInput } from "../businessTime";
import { BySiva, LOOK, SMALL, STRIPES, TINT } from "./parts";
import { HOUR, aboutOf, blockWords, canMove, clockOf, dropAt, hourWords, lanes, minuteOf, minutesOf, nameOf, showsPlace, spanWords, stateOf } from "./calendarModel";

const LINES = { backgroundImage: "linear-gradient(var(--zella-border) 1px, transparent 1px)", backgroundSize: `100% ${HOUR}px` };
const CARD = "tw:absolute tw:overflow-hidden tw:rounded-[var(--zella-radius-control)] tw:text-left tw:text-foreground tw:outline-none tw:focus-visible:z-20 tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring";
const px = (min) => (min / 60) * HOUR;

// what a card says; ctx: tz, industry, guests, arrived, receptionist, staffName
export function CardWords({ b, ctx, tall = true, short = false, who }) {
  const [, word] = stateOf(b, ctx.arrived), about = aboutOf(b, ctx.industry, ctx.guests), gone = ["cancelled", "no_show"].includes(b.status);
  return (
    <>
      <span className="tw:flex tw:items-start tw:justify-between tw:gap-1"><span className={`tw:truncate tw:text-sm tw:font-semibold ${gone ? "tw:line-through" : ""}`}>{nameOf(b)}</span><span className="tw:flex tw:shrink-0 tw:gap-1">{b.conflict && <Icon name="warning" size="sm" />}{b.repeats && <Icon name="repeat" size="sm" />}{b.by_ai && <BySiva name={ctx.receptionist} />}</span></span>
      {!short && <span className="tw:truncate tw:text-xs">{[about, who, gone || word === "On hold" || word === "Planned" ? word : null].filter(Boolean).join(", ")}</span>}
      {tall && <span className="tw:truncate tw:text-xs tw:text-[var(--zella-text-2)]">{spanWords(b.start_time, b.end_time, ctx.tz)}</span>}
      {tall && minutesOf(b) >= 90 && showsPlace(ctx.industry) && b.location && <span className="tw:flex tw:items-center tw:gap-1 tw:truncate tw:pt-1 tw:text-xs"><Icon name="location_on" size="sm" />{b.location}</span>}
    </>
  );
}
export const cardLabel = (b, ctx) => [nameOf(b), aboutOf(b, ctx.industry, ctx.guests), spanWords(b.start_time, b.end_time, ctx.tz), b.staff_id && ctx.staffName[b.staff_id], stateOf(b, ctx.arrived)[1], b.repeats && "Repeats", b.conflict && "Scheduling conflict", b.by_ai && `Booked by ${ctx.receptionist}`].filter(Boolean).join(", ");
const Busy = ({ style, children, ...p }) => { const Tag = p.onClick ? "button" : "div"; return <Tag type={p.onClick ? "button" : undefined} {...p} className={`${CARD} tw:z-10 tw:flex tw:items-start tw:border-0 tw:bg-[var(--zella-alt)] tw:p-1.5 tw:text-xs tw:text-muted-foreground ${p.onClick ? "tw:cursor-pointer" : ""}`} style={{ ...style, ...STRIPES }}><span className="tw:flex tw:max-w-full tw:items-center tw:gap-1 tw:truncate tw:rounded tw:bg-card tw:px-1.5 tw:py-0.5">{children}</span></Tag>; };
const OPEN = `${CARD} tw:z-10 tw:flex tw:cursor-pointer tw:items-center tw:justify-center tw:gap-1.5 tw:border tw:border-dashed tw:border-[var(--zella-border-strong)] tw:bg-card tw:px-1 tw:text-sm tw:font-medium tw:hover:bg-secondary`;

// columns: { key, head, day, staffId, off: [[from, to, words]], bookings, blocks, openings }. onMove(booking, column, minute), onBook(column, minute): not given
// when this person can't.
export function TimeBoard({ columns, range: [from, to], ctx, now, tight = false, onOpen, onOpenBlock, onBook, onMove }) {
  const { tz } = ctx, bodies = useRef([]), hold = useRef(null), dropped = useRef(false), [drag, setDrag] = useState(null);
  const grid = { gridTemplateColumns: `64px repeat(${columns.length}, minmax(${tight ? 132 : 200}px, 1fr))` }, height = px(to - from);
  const placed = useMemo(() => columns.map((c) => lanes(c.bookings.map((b) => { const s = minuteOf(b.start_time, c.day, tz); return { b, from: s, to: Math.max(s + 20, minuteOf(b.end_time, c.day, tz) || 1440) }; }))), [columns, tz]);
  const today = todayInput(tz, now), nowAt = columns.some((c) => c.day === today) ? minuteOf(now, today, tz) : -1, line = nowAt >= from && nowAt <= to;

  const columnAt = (x) => bodies.current.findIndex((el) => { const r = el?.getBoundingClientRect(); return r && x >= r.left && x <= r.right; });
  const down = (e, b, start, length) => { if (e.button !== 0 || !onMove || !canMove(b) || e.pointerType === "touch") return; hold.current = { b, start, length, x: e.clientX, y: e.clientY, grab: ((e.clientY - e.currentTarget.getBoundingClientRect().top) / HOUR) * 60, col: columnAt(e.clientX) }; e.currentTarget.setPointerCapture?.(e.pointerId); };
  const move = (e) => {
    const h = hold.current;
    if (!h || (!h.moved && Math.hypot(e.clientX - h.x, e.clientY - h.y) < 6)) return;
    h.moved = true;
    const col = columnAt(e.clientX);
    if (col < 0) return;
    h.to = { col, at: dropAt(e.clientY - bodies.current[col].getBoundingClientRect().top, h.grab, h.length, [from, to]) };
    setDrag({ id: h.b.id, ...h.to, length: h.length });
  };
  const up = () => { const h = hold.current; hold.current = null; setDrag(null); if (!h?.moved) return; dropped.current = true; setTimeout(() => { dropped.current = false; }, 0); if (h.to && (h.to.col !== h.col || h.to.at !== h.start)) onMove(h.b, columns[h.to.col], h.to.at); };
  const drop = () => { hold.current = null; setDrag(null); };
  // an empty place books itself: the time pressed, on the quarter hour
  const press = (e, c) => { if (!onBook || dropped.current || e.target !== e.currentTarget) return; onBook(c, dropAt(e.clientY - e.currentTarget.getBoundingClientRect().top, 7, 15, [from, to])); };
  return (
    <Card className="tw:gap-0 tw:overflow-x-auto tw:py-0" role="region" aria-label="Schedule" tabIndex={0}>
      <div className="tw:grid tw:border-b tw:border-border" style={grid}><span className="tw:sticky tw:left-0 tw:z-30 tw:bg-card" />{columns.map((c) => <div key={c.key} className={`tw:min-w-0 tw:border-l tw:border-border tw:p-3 ${c.day === today && tight ? TINT.brand : ""}`}>{c.head}</div>)}</div>
      <div className="tw:relative tw:grid" style={{ ...grid, height }}>
        <div className="tw:sticky tw:left-0 tw:z-30 tw:bg-card">{Array.from({ length: Math.ceil((to - from) / 60) }, (_, i) => <span key={i} className={`tw:absolute tw:right-2 tw:tabular-nums ${SMALL}`} style={{ top: i * HOUR + 4 }}>{hourWords(from / 60 + i)}</span>)}
          {line && <span className="tw:absolute tw:inset-x-0 tw:rounded-full tw:bg-primary tw:py-0.5 tw:text-center tw:text-xs tw:font-semibold tw:text-primary-foreground tw:tabular-nums" style={{ top: px(nowAt - from) - 10 }}>{formatTime(now, tz)}</span>}</div>
        {columns.map((c, i) => (
          <div key={c.key} ref={(el) => { bodies.current[i] = el; }} onClick={(e) => press(e, c)} data-column={c.key} className={`tw:relative tw:border-l tw:border-border ${onBook ? "tw:cursor-cell" : ""}`} style={LINES}>
            {line && c.day === today && <span className="tw:pointer-events-none tw:absolute tw:inset-x-0 tw:h-0.5 tw:bg-[var(--zella-live)]" style={{ top: px(nowAt - from) }} />}
            {c.off.map(([a, z, words]) => <Busy key={`o${a}`} style={{ top: px(a - from) + 2, height: px(z - a) - 4, left: 4, right: 4 }}>{words}</Busy>)}
            {c.blocks.map((b) => { const a = Math.max(from, minuteOf(b.start_time, c.day, tz)), z = Math.min(to, minuteOf(b.end_time, c.day, tz) || 1440); return z > a && <Busy key={b.id} onClick={() => onOpenBlock(b)} aria-label={`${blockWords(b)}, ${spanWords(b.start_time, b.end_time, tz)}`} style={{ top: px(a - from) + 2, height: Math.max(22, px(z - a) - 4), left: 4, right: 4 }}>{b.from_calendar && <Icon name="event_busy" size="sm" />}{blockWords(b)}</Busy>; })}
            {onBook && c.openings.map((o) => { const a = minuteOf(o.start, c.day, tz), z = minuteOf(o.end, c.day, tz) || 1440; return <button key={o.start} type="button" onClick={(e) => onBook(c, e.detail && z - a > 60 ? Math.max(a, Math.min(z - 15, dropAt(e.clientY - e.currentTarget.parentElement.getBoundingClientRect().top, 7, 15, [from, to]))) : a)} className={OPEN} style={{ top: px(a - from) + 2, height: px(z - a) - 4, left: 4, right: 4 }}><Icon name="add" size="sm" />Available {z - a > 60 ? spanWords(o.start, o.end, tz) : formatTime(o.start, tz)}</button>; })}
            {placed[i].map(({ b, from: s, to: e, lane, of }) => { const [kind] = stateOf(b), [fill, edge] = LOOK[kind], tall = px(e - s); return (
              <button key={b.id} type="button" data-booking={b.id} aria-label={cardLabel(b, ctx)} onClick={() => { if (!dropped.current) onOpen(b); }} onPointerDown={(ev) => down(ev, b, s, e - s)} onPointerMove={move} onPointerUp={up} onPointerCancel={drop}
                className={`${CARD} tw:z-10 tw:flex tw:flex-col tw:items-stretch tw:border-0 tw:border-l-4 tw:px-2.5 ${tall < 40 ? "tw:justify-center" : "tw:justify-start tw:py-1.5"} ${fill} ${edge} ${onMove && canMove(b) ? "tw:cursor-grab" : "tw:cursor-pointer"} ${drag?.id === b.id ? "tw:opacity-50" : ""}`}
                style={{ top: px(s - from) + 2, height: Math.max(26, tall - 4), left: `calc(${(lane / of) * 100}% + 4px)`, width: `calc(${100 / of}% - 8px)` }}><CardWords b={b} ctx={ctx} tall={!tight && tall >= 66} short={tall < 40} /></button>); })}
            {drag?.col === i && <span aria-hidden="true" className="tw:pointer-events-none tw:absolute tw:inset-x-1 tw:z-20 tw:rounded-[var(--zella-radius-control)] tw:border-2 tw:border-primary tw:bg-card/80 tw:px-2 tw:py-1 tw:text-sm tw:font-semibold" style={{ top: px(drag.at - from), height: px(drag.length) }}>{hourWords(Math.floor(drag.at / 60)).replace(" ", `:${clockOf(drag.at).slice(3)} `)}</span>}
          </div>))}
      </div>
    </Card>
  );
}

export const PersonHead = ({ name, words }) => <div className="tw:flex tw:items-center tw:gap-3"><Avatar className="tw:size-10" aria-hidden="true"><AvatarFallback className={TINT.brand}>{initials(name)}</AvatarFallback></Avatar><div className="tw:min-w-0"><h2 className="tw:m-0 tw:truncate tw:text-sm tw:font-semibold">{name}</h2>{words && <p className={`tw:m-0 tw:truncate ${SMALL}`}>{words}</p>}</div></div>;

// A restaurant's day: a row for each table, the hours across. load: [[hour, guests]], seats: every table's most.
export function TableBoard({ groups, bookings, openings, blocks, day, range: [from, to], load, seats, ctx, now, onOpen, onOpenBlock, onBook }) {
  const { tz } = ctx, whole = to - from, grid = { gridTemplateColumns: "128px 1fr" }, at = (a, z) => ({ left: `calc(${((a - from) / whole) * 100}% + 2px)`, width: `calc(${((z - a) / whole) * 100}% - 4px)`, top: 6, bottom: 6 });
  const nowAt = todayInput(tz, now) === day ? minuteOf(now, day, tz) : -1, clamp = (iso, end) => { const m = minuteOf(iso, day, tz); return Math.min(to, Math.max(from, end && !m ? 1440 : m)); };
  const row = (key, name, sub, list, free, shut = []) => (
    <div key={key} className="tw:grid tw:border-b tw:border-border tw:last:border-0" style={grid}><div className="tw:sticky tw:left-0 tw:z-20 tw:border-r tw:border-border tw:bg-card tw:p-3"><p className="tw:m-0 tw:truncate tw:text-sm tw:font-semibold">{name}</p><p className={`tw:m-0 ${SMALL}`}>{sub}</p></div>
      <div className="tw:relative tw:min-h-[72px]" style={{ backgroundImage: "linear-gradient(90deg, var(--zella-border) 1px, transparent 1px)", backgroundSize: `${6000 / whole}% 100%` }}>
        {shut.map((b) => clamp(b.end_time, true) > clamp(b.start_time) && <Busy key={b.id} onClick={() => onOpenBlock(b)} aria-label={`${blockWords(b)}, ${name}, ${spanWords(b.start_time, b.end_time, tz)}`} style={at(clamp(b.start_time), clamp(b.end_time, true))}>{blockWords(b)}</Busy>)}
        {onBook && free.map((o) => <button key={o.start} type="button" onClick={(e) => { const r = e.currentTarget.parentElement.getBoundingClientRect(), a = clamp(o.start), z = clamp(o.end, true); onBook(e.detail && z - a > 90 ? Math.max(a, Math.min(z - 15, Math.floor((from + ((e.clientX - r.left) / r.width) * whole) / 15) * 15)) : a); }} aria-label={`Available ${spanWords(o.start, o.end, tz)}, ${name}`} className={OPEN} style={at(clamp(o.start), clamp(o.end, true))}><Icon name="add" size="sm" />{clamp(o.end, true) - clamp(o.start) >= 60 ? clamp(o.end, true) - clamp(o.start) > 90 ? `Available ${spanWords(o.start, o.end, tz)}` : `Available ${formatTime(o.start, tz)}` : ""}</button>)}
        {list.map((b) => { const [fill, edge] = LOOK[stateOf(b)[0]]; return <button key={b.id} type="button" data-booking={b.id} aria-label={cardLabel(b, ctx)} onClick={() => onOpen(b)} className={`${CARD} tw:z-10 tw:flex tw:cursor-pointer tw:flex-col tw:border-0 tw:border-l-4 tw:px-2.5 tw:py-1.5 ${fill} ${edge}`} style={at(clamp(b.start_time), clamp(b.end_time, true))}><CardWords b={b} ctx={ctx} tall={false} /></button>; })}
      </div></div>);
  const loose = bookings.filter((b) => !b.table_ids?.length);
  // a long day opens at the present hour, not at lunch
  const box = useRef(null), start = nowAt >= from && nowAt <= to ? Math.floor(nowAt / 60) * 60 : from;
  useEffect(() => { const el = box.current; if (el) el.scrollLeft = ((start - from) / whole) * (el.scrollWidth - 128); }, [day, start, from, whole]);
  return (
    <Card ref={box} className="tw:gap-0 tw:overflow-x-auto tw:py-0" role="region" aria-label="Tables" tabIndex={0}><div style={{ minWidth: 128 + (whole / 60) * 116 }}>
      <div className="tw:grid tw:border-b tw:border-border" style={grid}><span className={`tw:sticky tw:left-0 tw:z-20 tw:self-stretch tw:bg-card tw:p-3 ${SMALL}`}>{ctx.guests.many[0].toUpperCase() + ctx.guests.many.slice(1)}, of {seats} seats</span>
        <div className="tw:grid" style={{ gridTemplateColumns: `repeat(${load.length}, 1fr)` }}>{load.map(([h, n]) => <div key={h} className="tw:border-l tw:border-border tw:p-3"><span className="tw:flex tw:justify-between tw:gap-1 tw:text-sm"><span className="tw:font-medium">{hourWords(h)}</span><span className="tw:tabular-nums">{n}</span></span><span aria-hidden="true" className="tw:mt-2 tw:block tw:h-1.5 tw:overflow-hidden tw:rounded-full tw:bg-secondary"><span className="tw:block tw:h-full tw:rounded-full tw:bg-[var(--zella-live)]" style={{ width: `${seats ? Math.min(100, (n / seats) * 100) : 0}%` }} /></span></div>)}</div></div>
      <div className="tw:relative">
        {loose.length > 0 && <section aria-label="No table assigned"><h2 className={`tw:m-0 tw:px-3 tw:py-1.5 tw:text-xs tw:font-semibold ${TINT.warning}`}><span className="tw:sticky tw:left-3 tw:inline-block">No table assigned</span></h2>{lanes(loose.map((b) => ({ b, from: clamp(b.start_time), to: clamp(b.end_time, true) }))).reduce((rows, x) => { (rows[x.lane] ??= []).push(x.b); return rows; }, []).map((list, i) => row(`l${i}`, "Unassigned", "Choose a table", list, []))}</section>}
        {groups.map(([area, tables]) => <section key={area} aria-label={area}><h2 className="tw:m-0 tw:bg-secondary/60 tw:px-3 tw:py-1.5 tw:text-xs tw:font-semibold"><span className="tw:sticky tw:left-3 tw:inline-block">{area}</span></h2>{tables.map((t) => row(t.id, t.name, `${t.max_party} ${t.max_party === 1 ? "seat" : "seats"}`, bookings.filter((b) => b.table_ids?.includes(t.id)), openings.filter((o) => o.table_id === t.id), blocks.filter((b) => b.table_id === t.id || (!b.table_id && !b.staff_id && !b.resource_id))))}</section>)}
        {nowAt >= from && nowAt <= to && <span className="tw:pointer-events-none tw:absolute tw:inset-y-0 tw:right-0 tw:left-[128px]"><span className="tw:absolute tw:inset-y-0 tw:w-0.5 tw:bg-[var(--zella-live)]" style={{ left: `${((nowAt - from) / whole) * 100}%` }} /></span>}
      </div></div></Card>
  );
}
