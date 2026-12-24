// Leads along a path from the first question to a booking (owner approved 24 Dec 2026, D-371). A card moves to another step by a drag;
// in the lead's own page for the keyboard and a phone.
import { useState } from "react";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { sourceLabel } from "../BusinessShared";
import { TINT } from "../tasks/taskLook";
import { Face } from "./ClientCards";
import { ContactLink } from "../crm/ContactLink";
import { PATH, firstOf, leadStep, lostWords, nameOf, waitWords } from "./clientModel";

const SMALL = "tw:text-xs tw:text-muted-foreground";
const Fact = ({ big, what, when }) => <div className="tw:min-w-52 tw:flex-1"><p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{what}</p><p className="tw:m-0 tw:text-xl tw:font-bold">{big}</p><p className={`tw:m-0 ${SMALL}`}>{when}</p></div>;
const minutes = (m) => (m < 1 ? "Under a minute" : m < 90 ? `${Math.round(m)} ${Math.round(m) === 1 ? "minute" : "minutes"}` : m < 2160 ? `${Math.round(m / 60)} hours` : `${Math.round(m / 1440)} days`);

export function LeadsPath({ board, messages, onBook, canMove, onMove, onOpen, onWrite, onList }) {
  const [drag, setDrag] = useState(null), [over, setOver] = useState(null), [why, setWhy] = useState(false);
  const { facts = {}, lost } = board, takes = (step) => drag && drag.step !== step;
  const known = [facts.first_answer_minutes != null && { big: minutes(facts.first_answer_minutes), what: "First response time", when: "Median this month" },
    facts.closed > 0 && { big: `${Math.round((facts.won / facts.closed) * 100)}%`, what: "Conversion rate", when: `${facts.won} of ${facts.closed} leads, last 30 days` }, facts.top_source && { big: sourceLabel(facts.top_source.source), what: "Top source", when: `${facts.top_source.n} of ${facts.top_source.of} leads this month` }].filter(Boolean);
  return (
    <>
      {known.length > 0 && <Card className="tw:flex-row tw:flex-wrap tw:items-center tw:gap-x-8 tw:gap-y-4 tw:p-5">{known.map((f) => <Fact key={f.what} {...f} />)}</Card>}
      <ol className="tw:m-0 tw:grid tw:list-none tw:items-start tw:gap-x-3 tw:gap-y-6 tw:p-0 tw:sm:grid-cols-2 tw:xl:grid-cols-4">
        {PATH.map(([step, name, what, stage], i) => { const col = board.columns?.[step] ?? { n: 0, rows: [] }, target = takes(step) && over === step; return (
          <li key={step} data-step={step} onDragOver={(e) => { if (!takes(step)) return; e.preventDefault(); setOver(step); }} onDragLeave={(e) => { if (!e.currentTarget.contains(e.relatedTarget)) setOver(null); }}
            onDrop={(e) => { if (!takes(step)) return; e.preventDefault(); const r = drag.row; setDrag(null); setOver(null); onMove(r, stage, name); }}
            className={`tw:flex tw:min-w-0 tw:flex-col tw:gap-3 tw:rounded-[var(--zella-radius-lg)] ${target ? "tw:bg-[var(--zella-info-bg)] tw:outline-2 tw:outline-dashed tw:outline-[var(--zella-info)]" : ""}`}>
            <div className={`tw:flex tw:min-h-18 tw:items-center tw:gap-3 tw:py-3 tw:ps-8 tw:pe-6 ${i === 0 ? "tw:bg-primary tw:text-primary-foreground" : i === 3 ? TINT.success : TINT.brand}`} style={{ clipPath: `polygon(0 0, calc(100% - 16px) 0, 100% 50%, calc(100% - 16px) 100%, 0 100%${i ? ", 16px 50%" : ""})` }}>
              <span className="tw:text-2xl tw:font-bold tw:tabular-nums">{col.n.toLocaleString("en-US")}</span><span className="tw:min-w-0"><h2 className={`tw:m-0 tw:text-sm tw:font-semibold ${i === 0 ? "tw:text-primary-foreground!" : ""}`}>{name}</h2><span className="tw:block tw:text-xs">{target ? "Drop it here" : what}</span></span>
            </div>
            {!col.rows.length && <p className={`tw:m-0 tw:px-2 ${SMALL}`}>{"No leads"}</p>}
            {col.rows.map((r) => { const who = nameOf(r), [wait, tone] = waitWords(step, r), go = leadStep(step, r, { messages, book: Boolean(onBook) }) ?? (step !== "booked" && r.phone ? { do: "call", icon: "call", label: `Call ${firstOf(r)}` } : null); return (
              <Card key={r.id} draggable={canMove(r) || undefined} onDragStart={(e) => { e.dataTransfer.setData("text/plain", r.id); e.dataTransfer.effectAllowed = "move"; setDrag({ row: r, step }); }} onDragEnd={() => setDrag(null)} className={`tw:relative tw:gap-3 tw:p-4 ${canMove(r) ? "tw:cursor-grab" : ""} ${drag?.row.id === r.id ? "tw:opacity-50" : ""}`}>
                <div className="tw:flex tw:items-center tw:gap-3"><Face id={r.id} name={who} className="tw:size-9" /><div className="tw:min-w-0"><h3 className="tw:m-0 tw:text-sm"><button type="button" data-client={r.id} onClick={() => onOpen(r.id)} className="tw:cursor-pointer tw:bg-transparent tw:p-0 tw:text-left tw:font-semibold tw:break-words tw:text-foreground tw:outline-none tw:after:absolute tw:after:inset-0 tw:after:rounded-[var(--zella-radius-lg)] tw:focus-visible:after:ring-[3px] tw:focus-visible:after:ring-ring">{who}</button></h3><p className={`tw:m-0 ${SMALL}`}>{sourceLabel(r.source)}</p></div></div>
                {r.wants && <p className="tw:m-0 tw:line-clamp-3 tw:text-sm tw:break-words">{r.wants}</p>}
                <span className="tw:self-start"><StatusBadge tone={tone}>{wait}</StatusBadge></span>
                {go && <span className="tw:relative tw:z-10">{go.do === "call" ? <Button asChild variant={i === 0 ? "default" : "outline"} className="tw:w-full"><ContactLink channel="call" id={r.id} to={r.phone} never={r.do_not_contact}><Icon name={go.icon} size="sm" />{go.label}</ContactLink></Button> : <Button variant={i === 0 ? "default" : "outline"} className="tw:w-full" onClick={() => (go.do === "book" ? onBook(r) : onWrite(r))}><Icon name={go.icon} size="sm" />{go.label}</Button>}</span>}
              </Card>); })}
            {col.n > col.rows.length && <Button variant="outline" onClick={onList}>See all {col.n.toLocaleString("en-US")} in the list</Button>}
          </li>); })}
      </ol>
      {lost?.n > 0 && <div className="tw:flex tw:flex-col tw:gap-2"><p className="tw:m-0 tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:text-sm tw:text-muted-foreground">{lost.n} {lost.n === 1 ? "lead" : "leads"} lost this month<Button variant="outline" aria-expanded={why} onClick={() => setWhy(!why)}>{why ? "Hide reasons" : "View reasons"}</Button></p>
        {why && <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-1 tw:p-0 tw:text-sm">{(lost.reasons ?? []).map((r) => <li key={r.reason ?? "none"}><b className="tw:tabular-nums">{r.n}</b> {lostWords(r.reason)}</li>)}</ul>}</div>}
    </>
  );
}
