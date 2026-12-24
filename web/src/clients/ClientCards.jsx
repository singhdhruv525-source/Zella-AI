// The parts of the Clients list (owner approved 24 Dec 2026, D-371): the groups worth looking after, a person as a card with the months
// they came, and the same as a table. Phone numbers never show in a list.
import { Avatar, AvatarFallback } from "@/components/ui/avatar";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { initials } from "../BusinessUI";
import { ContactLink, MessageButton } from "../crm/ContactLink";
import { TINT } from "../tasks/taskLook";
import { aboutWords, groupLine, groupsFor, monthEnds, monthsCount, nameOf, nextBadge, tintOf, upper } from "./clientModel";

const shortDay = (at, tz) => new Intl.DateTimeFormat("en-US", { month: "short", day: "numeric", year: "numeric", timeZone: tz }).format(new Date(at));
const SMALL = "tw:text-xs tw:text-muted-foreground";
export const Face = ({ id, name, className = "tw:size-12" }) => <Avatar className={className} aria-hidden="true"><AvatarFallback className={TINT[tintOf(id)]}>{name === "No name yet" ? <Icon name="person" size="sm" /> : initials(name)}</AvatarFallback></Avatar>;

export function Groups({ groups, active, onPick, tz, says }) {
  const shown = groupsFor(says);
  return (
    <section aria-label="Groups" className={`tw:grid tw:grid-cols-2 tw:gap-3 tw:sm:gap-4 ${shown.length === 4 ? "tw:xl:grid-cols-4" : shown.length === 3 ? "tw:xl:grid-cols-3" : ""}`}>
      {shown.map(([key, name, icon, tint]) => { const g = groups[key] ?? { n: 0 }, on = active === key; return (
        <button key={key} type="button" aria-pressed={on} disabled={!g.n && !on} onClick={() => onPick(on ? null : key)} className={`tw:flex tw:flex-col tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border-2 tw:p-4 tw:text-left tw:outline-none tw:enabled:cursor-pointer tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring ${on ? "tw:border-primary" : "tw:border-transparent"} ${TINT[tint]}`}>
          <span className="tw:flex tw:min-h-7 tw:items-center tw:justify-between tw:gap-2"><Icon name={on ? "check_circle" : icon} /><span aria-hidden="true" className="tw:flex tw:max-sm:hidden">{(g.names ?? []).map((n, i) => <Avatar key={`${n}${i}`} className="tw:-ms-2 tw:size-7 tw:border-2 tw:border-card tw:first:ms-0"><AvatarFallback className="tw:text-xs">{initials(n)}</AvatarFallback></Avatar>)}</span></span>
          <span className="tw:flex tw:flex-wrap tw:items-baseline tw:gap-x-2 tw:text-foreground"><span className="tw:text-2xl tw:font-bold tw:tabular-nums">{g.n.toLocaleString("en-US")}</span><span className="tw:font-semibold">{name}</span></span>
          <span className="tw:text-sm tw:text-foreground">{groupLine(key, g, tz, says)}</span>
        </button>); })}
    </section>
  );
}

// the last 12 months: a filled bar for a month they came
export const Visits = ({ months }) => <span role="img" aria-label={`Came in ${monthsCount(months)} of the last 12 months`} className="tw:grid tw:grid-cols-12 tw:gap-1">{[...months].map((m, i) => <span key={i} className={`tw:h-2.5 tw:rounded-full ${m === "1" ? "tw:bg-[var(--zella-live)]" : "tw:bg-secondary"}`} />)}</span>;
const Tags = ({ p }) => (p.tags ?? []).slice(0, 3).map((t) => <Badge key={t} variant="outline">{t}</Badge>);
const NAME = "tw:cursor-pointer tw:bg-transparent tw:p-0 tw:text-left tw:font-semibold tw:break-words tw:text-foreground tw:outline-none tw:after:absolute tw:after:inset-0 tw:after:rounded-[var(--zella-radius-lg)] tw:focus-visible:after:ring-[3px] tw:focus-visible:after:ring-ring";

// visits: this business books visits. says: its words and boxes (clientWords). messages, book: this person may write and book here
export function ClientCards({ rows, tz, says, visits, messages, onOpen, onWrite, onBook }) {
  const [from, to] = monthEnds(tz);
  return (
    <ul className="tw:m-0 tw:grid tw:list-none tw:gap-4 tw:p-0 tw:sm:grid-cols-2 tw:xl:grid-cols-3">
      {rows.map((p) => { const name = nameOf(p), [next, tone] = nextBadge(p, tz, says); return (
        <li key={p.id}>
          <Card className="tw:relative tw:h-full tw:gap-4 tw:p-4 tw:transition-shadow tw:hover:shadow-md">
            <div className="tw:flex tw:items-start tw:gap-3"><Face id={p.id} name={name} /><div className="tw:min-w-0 tw:flex-1"><h2 className="tw:m-0 tw:text-base"><button type="button" data-client={p.id} onClick={() => onOpen(p.id)} className={NAME}>{name}</button></h2><p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{aboutWords(p, tz, says)}</p></div></div>
            {visits && says.repeat && p.months && <div className="tw:flex tw:flex-col tw:gap-1"><Visits months={p.months} /><span aria-hidden="true" className={`tw:flex tw:justify-between ${SMALL}`}><span>{from}</span><span>{to}</span></span></div>}
            <div className="tw:flex tw:flex-wrap tw:gap-2">{visits && p.months && <StatusBadge tone={tone}>{next}</StatusBadge>}{p.do_not_contact && <StatusBadge tone="danger">Do not contact</StatusBadge>}<Tags p={p} /></div>
            <div className="tw:relative tw:z-10 tw:mt-auto tw:flex tw:min-h-14 tw:items-center tw:gap-2 tw:border-t tw:border-border tw:pt-3">
              <span className={`tw:flex-1 ${SMALL}`}>{says.staff && p.usual_staff?.name ? `Usual ${says.staff}: ${p.usual_staff.name.split(" ")[0]}` : ""}</span>
              {p.phone && <Button asChild variant="outline" size="icon" aria-label={`Call ${name}`}><ContactLink channel="call" id={p.id} to={p.phone} never={p.do_not_contact}><Icon name="call" size="sm" /></ContactLink></Button>}
              {messages && <MessageButton person={p} variant="outline" size="icon" aria-label={`Message ${name}`} onClick={() => onWrite(p.id)}><Icon name="sms" size="sm" /></MessageButton>}
              {onBook && <Button variant="outline" size="icon" aria-label={`Book ${name}`} onClick={() => onBook(p)}><Icon name="event" size="sm" /></Button>}
            </div>
          </Card>
        </li>); })}
    </ul>
  );
}

// sort: { key, dir }; a press on a head sorts by it, again turns it around
export function ClientTable({ rows, tz, says, visits, noun, sort, onSort, onOpen }) {
  const Head = (key, label) => <th key={label} scope="col" aria-sort={sort.key === key ? (sort.dir === "asc" ? "ascending" : "descending") : undefined} className="tw:px-4 tw:text-left tw:text-xs tw:font-semibold tw:text-muted-foreground">{key ? <button type="button" onClick={() => onSort({ key, dir: sort.key === key && sort.dir === "asc" ? "desc" : "asc" })} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:items-center tw:gap-1 tw:bg-transparent tw:p-0 tw:font-semibold tw:text-inherit tw:outline-none tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring">{label}{sort.key === key && <Icon name={sort.dir === "asc" ? "arrow_upward" : "arrow_downward"} size="sm" />}</button> : label}</th>;
  return (
    <Card className="tw:gap-0 tw:overflow-x-auto tw:py-0">
      <table className="tw:w-full tw:min-w-[720px] tw:text-sm">
        <thead><tr className="tw:border-b tw:border-border">{Head("name", noun)}{visits && [Head("last_visit", says.repeat ? `${upper(says.visits)}, last 12 months` : `Last ${says.visit}`), Head("next_visit", `Next ${says.visit}`), says.staff && Head(null, `Usual ${says.staff}`)]}{Head("added", "Added")}{Head(null, "Tags")}</tr></thead>
        <tbody>{rows.map((p) => { const name = nameOf(p), [next, tone] = nextBadge(p, tz, says); return (
          <tr key={p.id} className="tw:relative tw:border-b tw:border-border tw:last:border-0 tw:hover:bg-secondary/60">
            <td className="tw:px-4 tw:py-3"><span className="tw:flex tw:items-center tw:gap-3"><Face id={p.id} name={name} className="tw:size-9" /><span><button type="button" data-client={p.id} onClick={() => onOpen(p.id)} className={NAME}>{name}</button><span className={`tw:block ${SMALL}`}>{aboutWords(p, tz, says)}</span></span></span></td>
            {visits && <><td className="tw:w-52 tw:px-4">{says.repeat ? p.months && <Visits months={p.months} /> : p.last_visit ? shortDay(p.last_visit, tz) : "–"}</td><td className="tw:px-4">{p.months && <StatusBadge tone={tone}>{next}</StatusBadge>}</td>{says.staff && <td className="tw:px-4">{p.usual_staff?.name ?? "–"}</td>}</>}
            <td className="tw:px-4 tw:whitespace-nowrap">{shortDay(p.created_at, tz)}</td><td className="tw:px-4"><span className="tw:flex tw:flex-wrap tw:gap-1"><Tags p={p} /></span></td>
          </tr>); })}</tbody>
      </table>
    </Card>
  );
}
