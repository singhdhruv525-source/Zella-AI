// The Staff page's list (the UI Kit's Users list, D-383): search, filter, columns, sorting and what can be done with each person.
import { useMemo, useState } from "react";
import { cn } from "@/lib/utils";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { DropdownMenu, DropdownMenuCheckboxItem, DropdownMenuContent, DropdownMenuItem, DropdownMenuRadioGroup, DropdownMenuRadioItem, DropdownMenuSeparator, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";
import { InputGroup, InputGroupAddon, InputGroupInput } from "@/components/ui/input-group";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { StateView } from "@/components/zv/StateView.jsx";
import { Icon } from "@/Icon";
import { formatDate } from "../lib/format";
import { Card, Bar, Face, H, Light, MUTED, NOTE } from "./parts";
import { COLUMNS, SHOWS, accessOf, dayOf, mayDeactivate, pick, rowsOf, statusOf } from "./staffModel";

const SIZE = 25;
// what can be done with somebody, by who asks. a: the page's own actions
function actionsFor(r, page, a) {
  if (r.kind === "invite") { const cancel = ["close", "Cancel invitation", () => a.cancelInvite(r)]; return page.can_access ? [["send", "Send again", () => a.resend(r.invite)], null, cancel] : page.may_take ? [cancel] : []; }
  const self = (r.user_id ?? r.key) === page.me, owner = r.role === "owner", person = r.kind === "person";
  const list = [person && ["person", "View profile", () => a.open(r)], person && page.can_manage && ["edit", "Edit", () => a.edit(r)], person && r.is_active && page.can_manage && ["event_busy", "Add time off", () => a.timeOff(r)],
    r.role && page.can_manage && ["swap_horiz", "Reassign work", () => a.reassign(r)], r.invite && page.can_access && ["send", "Send again", () => a.resend(r.invite)], r.invite && (page.can_access || page.may_take) && ["close", "Cancel invitation", () => a.cancelInvite(r)],
    // during a payment stop only what takes access away is left (D-132): the database refuses the rest
    page.may_take && r.role && !owner && !self && (page.may_take_admin || r.role !== "admin") && ["key_off", "Remove access", () => a.access(r, true)],
    !r.invite && r.is_active && page.can_access && !owner && !self && ["key", r.role ? "Change access" : "Give access", () => a.access(r)], r.kind === "member" && page.can_access && ["calendar_add_on", "Add to schedule", () => a.toSchedule(r)]].filter(Boolean);
  const last = person && page.can_manage ? (r.is_active ? mayDeactivate(r, page) && ["person_off", "Deactivate", () => a.deactivate(r)] : ["person_check", "Reactivate", () => a.reactivate(r)]) : null;
  return last ? [...list, null, last] : list;
}
export function Actions({ r, page, actions }) {
  const list = actionsFor(r, page, actions);
  if (!list.length) return null;
  return (
    <DropdownMenu modal={false}>
      <DropdownMenuTrigger asChild><Button type="button" variant="ghost" size="icon" className="tw:size-11" aria-label={`Actions for ${r.name}`}><Icon name="more_horiz" /></Button></DropdownMenuTrigger>
      <DropdownMenuContent align="end" className="zv tw:w-56">{list.map((x, i) => (x ? <DropdownMenuItem key={x[1]} className={H} onSelect={x[2]}><Icon name={x[0]} size="sm" />{x[1]}</DropdownMenuItem> : <DropdownMenuSeparator key={`s${i}`} />))}</DropdownMenuContent>
    </DropdownMenu>
  );
}
const Access = ({ r }) => { const a = accessOf(r); return <span className="tw:inline-flex tw:flex-col tw:items-start tw:gap-1"><Badge variant={!a.role ? "outline" : ["owner", "admin", "manager"].includes(a.role) && !a.note ? "default" : "secondary"}>{a.word}</Badge>{a.note && <span className={NOTE}>{a.note}</span>}</span>; };
const Booked = ({ r }) => (r.today?.booked ? <span className="tw:block tw:w-28"><span className="tw:block tw:pb-1.5">{r.today.booked} today</span><Bar value={r.today.full} color={r.color} /></span> : <span className={MUTED}>–</span>);

export function People({ page, sched, now, tz, words, actions, onAdd }) {
  const [find, setFind] = useState(""), [show, setShow] = useState("active"), [sort, setSort] = useState({ key: "name", dir: "asc" }), [hidden, setHidden] = useState([]), [most, setMost] = useState(SIZE);
  const today = sched?.today, all = useMemo(() => rowsOf(page).map((r) => (r.kind === "person" ? { ...r, status: statusOf(r, sched, now, tz), today: sched && r.is_active ? dayOf(r, sched, today, tz) : null } : r)), [page, sched, now, tz, today]);
  const rows = pick(all, { words: find, show, sort }), cols = COLUMNS.map(([k, l]) => [k, l ?? words.bookings]).filter(([k]) => !hidden.includes(k)), pending = page.invitations.length, active = page.people.filter((p) => p.is_active).length;
  const clear = () => { setFind(""); setShow("active"); };
  const head = (k, l) => { const on = sort.key === k; return <TableHead key={k} className={k === "name" ? "tw:ps-0" : "tw:px-0"} aria-sort={on ? (sort.dir === "asc" ? "ascending" : "descending") : undefined}><Button type="button" variant="ghost" className={cn(H, "tw:gap-1 tw:px-3 tw:text-xs", MUTED)} onClick={() => setSort({ key: k, dir: on && sort.dir === "asc" ? "desc" : "asc" })}>{l}<Icon name={!on ? "unfold_more" : sort.dir === "asc" ? "arrow_upward" : "arrow_downward"} size="sm" /></Button></TableHead>; };
  const cell = { title: (r) => r.title || <span className={MUTED}>–</span>, status: (r) => (r.status?.[1] ? <span className="tw:whitespace-nowrap"><Light tone={r.status[0]}>{r.status[1]}</Light></span> : <span className={MUTED}>{r.kind === "member" ? "Not on the schedule" : "–"}</span>), booked: (r) => <Booked r={r} />, access: (r) => <Access r={r} />,
    joined: (r) => <span className={cn("tw:whitespace-nowrap", MUTED)}>{r.joined_at ? formatDate(r.joined_at, tz) : r.invite ? `Invited ${formatDate(r.invite.invited_at, tz)}` : "–"}</span> };
  const name = (r) => { const inside = <><Face name={r.name} color={r.color} tone={r.status?.[0]} /><span className="tw:min-w-0"><span className="tw:block tw:truncate tw:font-semibold">{r.name}</span>{(r.email || r.kind === "member") && <span className={cn("tw:block tw:truncate tw:pt-0.5 tw:font-normal", NOTE)}>{r.email || (r.key === page.me ? "You" : "")}</span>}</span></>;
    return r.kind === "person" ? <Button type="button" variant="ghost" data-person={r.id} className="tw:h-auto tw:min-h-[var(--zella-tap-min)] tw:max-w-72 tw:justify-start tw:gap-3 tw:px-2 tw:py-1 tw:text-start" onClick={() => actions.open(r)}>{inside}</Button> : <span className="tw:flex tw:max-w-72 tw:items-center tw:gap-3 tw:px-2 tw:py-1">{inside}</span>; };
  return (
    <Card>
      <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3">
        <div><h2 className="tw:m-0 tw:text-base tw:font-semibold">All {words.many.toLowerCase()}</h2><p className={cn("tw:m-0 tw:pt-1", NOTE)}>{active} {(active === 1 ? words.one : words.many).toLowerCase()}{pending ? `, ${pending} pending ${pending === 1 ? "invitation" : "invitations"}` : ""}</p></div>
        <div className="tw:flex tw:flex-wrap tw:gap-2 tw:max-md:w-full">
          <InputGroup className="tw:h-11 tw:w-64 tw:max-md:w-full"><InputGroupAddon><Icon name="search" size="sm" /></InputGroupAddon><InputGroupInput type="search" aria-label={`Search ${words.many.toLowerCase()}`} placeholder="Search name or email" value={find} onChange={(e) => setFind(e.target.value)} /></InputGroup>
          <DropdownMenu modal={false}><DropdownMenuTrigger asChild><Button type="button" variant="outline" className={H} aria-label={`Filters, showing ${SHOWS.find(([k]) => k === show)[1].toLowerCase()}`}><Icon name="filter_list" size="sm" />{show === "active" ? "Filters" : SHOWS.find(([k]) => k === show)[1]}</Button></DropdownMenuTrigger>
            <DropdownMenuContent align="end" className="zv"><DropdownMenuRadioGroup value={show} onValueChange={setShow}>{SHOWS.filter(([k]) => k !== "pending" || page.can_access).map(([k, l]) => <DropdownMenuRadioItem key={k} value={k} className={H}>{l}</DropdownMenuRadioItem>)}</DropdownMenuRadioGroup></DropdownMenuContent></DropdownMenu>
          <DropdownMenu modal={false}><DropdownMenuTrigger asChild><Button type="button" variant="outline" className={cn(H, "tw:max-md:hidden")}><Icon name="view_column" size="sm" />Columns</Button></DropdownMenuTrigger>
            <DropdownMenuContent align="end" className="zv">{COLUMNS.map(([k, l]) => <DropdownMenuCheckboxItem key={k} className={H} checked={!hidden.includes(k)} onSelect={(e) => e.preventDefault()} onCheckedChange={(v) => setHidden(v ? hidden.filter((x) => x !== k) : [...hidden, k])}>{l ?? words.bookings}</DropdownMenuCheckboxItem>)}</DropdownMenuContent></DropdownMenu>
        </div>
      </div>
      {!rows.length ? <div className="tw:flex tw:flex-col tw:items-center tw:pb-8">{all.length && (find || show !== "active") ? <><StateView state="empty" title="No matches" detail="Try a different search or filter." /><Button type="button" variant="outline" className={H} onClick={clear}>Clear</Button></>
        : <><StateView state="empty" title={`No ${words.many.toLowerCase()} yet`} detail="Add the people customers book with." />{onAdd && <Button type="button" className={H} onClick={onAdd}>Add {words.one.toLowerCase()}</Button>}</>}</div> : <>
        <div className="tw:max-md:hidden"><Table><TableHeader><TableRow className="tw:hover:bg-transparent">{head("name", "Name")}{cols.map(([k, l]) => head(k, l))}<TableHead><span className="tw:sr-only">Actions</span></TableHead></TableRow></TableHeader>
          <TableBody>{rows.slice(0, most).map((r) => <TableRow key={r.key} className="tw:text-sm"><TableCell className="tw:py-2 tw:ps-1">{name(r)}</TableCell>{cols.map(([k]) => <TableCell key={k} className="tw:px-3">{cell[k](r)}</TableCell>)}<TableCell className="tw:pe-3 tw:text-end"><Actions r={r} page={page} actions={actions} /></TableCell></TableRow>)}</TableBody></Table></div>
        <ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:p-0 tw:md:hidden">{rows.slice(0, most).map((r) => <li key={r.key} className="tw:flex tw:items-center tw:gap-2 tw:py-3 tw:text-sm"><div className="tw:min-w-0 tw:flex-1">{name(r)}<div className="tw:flex tw:flex-wrap tw:items-center tw:gap-x-3 tw:gap-y-1 tw:ps-15 tw:text-xs">{r.status?.[1] && <Light tone={r.status[0]}>{r.status[1]}</Light>}<span className={MUTED}>{[r.title, r.today?.booked && `${r.today.booked} ${(r.today.booked === 1 ? words.booking : words.bookings).toLowerCase()}`, accessOf(r).note ?? accessOf(r).word].filter(Boolean).join(", ")}</span></div></div><Actions r={r} page={page} actions={actions} /></li>)}</ul>
        {rows.length > most && <div className="tw:flex tw:items-center tw:justify-between tw:gap-3"><span className={NOTE}>1 to {most} of {rows.length}</span><Button type="button" variant="outline" className={H} onClick={() => setMost(most + SIZE)}>Show more</Button></div>}</>}
    </Card>
  );
}
