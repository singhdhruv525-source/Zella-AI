// Billing, Customer payments (D-379): what the business's own customers owe and paid, as the team records it (sql/zella_money.sql). Zella Voice never takes a card or
// charges anyone here. Staff add charges, managers and above record payments, owners and admins refund: the database checks each again. Figures come from the database's
// own summary (zella_charges_summary), so they are right however many charges there are; the list is read a page at a time.
import { useEffect, useState } from "react";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { InputGroup, InputGroupAddon, InputGroupInput } from "@/components/ui/input-group";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { StateView } from "@/components/zv/StateView.jsx";
import { cn } from "@/lib/utils";
import { Icon } from "@/Icon";
import { showMoney } from "../../BusinessMoney";
import { useLoad } from "../../BusinessShared";
import { personName } from "../../BusinessUI";
import { formatCalendarDate, zoneDay } from "../../lib/time.js";
import { formatMonthDay } from "../../lib/format";
import { call } from "../../siva/useDraft";
import { supabase } from "../../supabase";
import { ChargePanel, NewCharge } from "./Panels";
import { FILTERS, KIND_LABEL, aging, chargeStatus, count, filterQuery, methodParts, monthChange } from "./billingModel";
import { BIG, Bars, Box, FILL, H, MUTED, NOTE, Part, Pill, Ring, Rows3, Small, Split, TINT, Tile, Tip } from "./parts";

const SIZE = 25;
const monthName = (ym, style = "long") => new Intl.DateTimeFormat("en-US", { month: style, timeZone: "UTC" }).format(new Date(`${ym}-01T00:00:00Z`));
const initials = (n) => n.split(/\s+/).filter(Boolean).map((w) => w[0]).slice(0, 2).join("").toUpperCase();
const Face = ({ n, i }) => <span aria-hidden="true" className={cn("tw:flex tw:size-9 tw:shrink-0 tw:items-center tw:justify-center tw:rounded-full tw:text-xs tw:font-semibold", TINT[["coral", "info", "success", "warning"][i % 4]])}>{n ? initials(n) : <Icon name="receipt_long" size="sm" />}</span>;
// letters, digits, spaces and the dash of a number (INV-118) only reach the search, so nothing typed can change the query's shape
const clean = (q) => q.replace(/[^\p{L}\p{N} -]+/gu, " ").trim().slice(0, 60);

function Figures({ summary }) {
  return <Part state={summary} what="Your totals" rows={4}>{(s) => { const m = (v) => showMoney(v ?? 0, s.currency).replace(/\.0+$/, ""), months = Array.isArray(s.received_months) ? s.received_months : [], thisMonth = months[months.length - 1]?.month, last = months[months.length - 2]?.month;
    const change = last ? monthChange(s.received?.this_month_minor, s.received?.last_month_minor, monthName(last)) : null, ages = aging(s, m), parts = methodParts(s, m), old = s.overdue?.oldest;
    return <>
      <div className="tw:grid tw:gap-4 tw:sm:grid-cols-2 tw:md:gap-6 tw:xl:grid-cols-4">
        <Tile icon="payments" tint="success" label={thisMonth ? `Received in ${monthName(thisMonth)}` : "Received this month"} value={m(s.received?.this_month_minor)} note={change ? <><span className="tw:font-medium" style={{ color: FILL[change.up ? "success" : "danger"] }}>{change.strong}</span>{change.rest}</> : "Payments your team recorded"} />
        <Tile icon="schedule" tint="warning" label="Unpaid" value={m(s.unpaid?.minor)} note={`${count(s.unpaid?.count ?? 0)} ${s.unpaid?.count === 1 ? "charge" : "charges"} with a balance due`} />
        <Tile icon="error" tint="coral" label="Overdue" value={m(s.overdue?.minor)} note={s.overdue?.count ? <span style={{ color: FILL.danger }}>{count(s.overdue.count)} past the due date</span> : "Nothing is past its due date"} />
        <Tile icon="description" tint="info" label="Open estimates" value={m(s.estimates_open?.minor)} note={`${count(s.estimates_open?.count ?? 0)} ${s.estimates_open?.count === 1 ? "estimate" : "estimates"} not decided`} />
      </div>
      {s.other_currency_count > 0 && <p className={cn("tw:m-0 tw:text-sm", MUTED)}>{count(s.other_currency_count)} {s.other_currency_count === 1 ? "charge is" : "charges are"} in another currency and not in these totals.</p>}
      <div className="tw:grid tw:items-stretch tw:gap-6 tw:lg:grid-cols-3">
        <Box title="Payments received" sub="Last 6 months"><p className={BIG}>{m(s.received?.this_month_minor)}{thisMonth && <Small>in {monthName(thisMonth)}</Small>}</p>
          <Bars tint="success" data={months.map((x) => [monthName(x.month, "short"), Math.max(0, x.minor) / 100])} label={`Payments received by month: ${months.map((x) => `${monthName(x.month)}, ${m(x.minor)}`).join("; ")}`} /></Box>
        <Box title="Balance due" sub="By due date"><p className={BIG}>{m(s.unpaid?.minor)}<Small>from {count(s.unpaid?.count ?? 0)} {s.unpaid?.count === 1 ? "charge" : "charges"}</Small></p>
          <Split parts={ages.map((a) => [a.minor, a.tint])} /><Rows3 items={ages.map((a) => [a.label, a.note, a.amount, a.tint])} />
          {old && <Tip icon="schedule" tint="warning">Oldest: {old.number ?? "a charge"}, {count(old.days)} {old.days === 1 ? "day" : "days"} overdue</Tip>}</Box>
        <Box title="Paid by" sub={thisMonth ? monthName(thisMonth) : "This month"}>{parts.length === 0 ? <p className={cn("tw:m-0 tw:text-sm", MUTED)}>No payments recorded this month.</p> : <>
          <Ring value={m(parts.reduce((n, p) => n + p.minor, 0))} label="received" parts={parts.map((p) => [p.label, p.minor, p.tint])} /><Rows3 items={parts.map((p) => [p.label, p.share, p.amount, p.tint])} /></>}</Box>
      </div>
    </>; }}</Part>;
}

export function CustomerPayments({ workspace, refreshKey, onNotice, onOpenPerson, panel, setPanel }) {
  const tz = workspace.timezone, word = workspace.terminology?.customer ?? "Customer", [filter, setFilter] = useState("all"), [typed, setTyped] = useState(""), [q, setQ] = useState(""), [page, setPage] = useState(0), [bump, setBump] = useState(0), k = `${refreshKey}:${bump}`;
  const today = zoneDay(new Date(), tz);
  useEffect(() => { const t = setTimeout(() => { setQ(clean(typed)); setPage(0); }, 300); return () => clearTimeout(t); }, [typed]);
  const summary = useLoad(() => call("zella_charges_summary", { p_business_id: workspace.id }), [workspace.id, k]);
  const list = useLoad(async () => {
    const f = filterQuery(filter, today);
    let query = supabase.from("customer_charges").select("*, customers(id, first_name, last_name, company_name)", { count: "exact" }).eq("business_id", workspace.id);
    if (f.status) query = query.in("status", f.status);
    if (f.kind) query = query.eq("kind", f.kind);
    if (f.notKind) query = query.neq("kind", f.notKind);
    if (f.dueBefore) query = query.lt("due_on", f.dueBefore);
    if (q) query = query.or(`number.ilike.%${q}%,description.ilike.%${q}%`);
    const { data, error, count: total } = await query.order("created_at", { ascending: false }).range(page * SIZE, page * SIZE + SIZE - 1);
    if (error) throw error;
    return { rows: data ?? [], total: total ?? 0, of: `${filter}:${q}:${page}` };
  }, [workspace.id, k, filter, q, page, today]);
  const changed = (message) => { onNotice(message); setBump((n) => n + 1); };
  const rows = list.data?.rows ?? [], total = list.data?.total ?? 0, open = panel?.kind === "charge" ? rows.find((c) => c.id === panel.id) ?? panel.charge : null;
  const name = (c) => (c.customers ? personName(c.customers) : "");
  const currency = summary.data?.currency;
  return (
    <>
      <Figures summary={summary} />
      <Card className="tw:gap-0 tw:pb-2">
        <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3 tw:px-6 tw:pb-4"><Tabs value={filter} onValueChange={(v) => { setFilter(v); setPage(0); }} className="tw:max-w-full tw:overflow-x-auto"><TabsList aria-label="Show" className="tw:h-auto!">{FILTERS.map(([v, l]) => <TabsTrigger key={v} value={v} className="tw:h-10 tw:px-4">{l}</TabsTrigger>)}</TabsList></Tabs>
          <InputGroup className="tw:h-11 tw:w-full tw:sm:w-72"><InputGroupAddon><Icon name="search" size="sm" /></InputGroupAddon><InputGroupInput placeholder="Search number or description" aria-label="Search charges" value={typed} onChange={(e) => setTyped(e.target.value)} /></InputGroup></div>
        {list.error && !list.data ? <div className="tw:px-6 tw:pb-4"><StateView state="error" title="Your charges didn't load" detail={list.error} onRetry={list.reload} retrying={list.loading} /></div>
          : !list.data ? <div className="tw:px-6 tw:pb-4"><StateView state="loading" rows={5} /></div>
            : rows.length === 0 ? <div className="tw:px-6 tw:pb-4"><StateView state="empty" title={q || filter !== "all" ? "Nothing matches" : "No charges yet"} detail={q || filter !== "all" ? "Try another filter or search." : "Add an invoice, estimate, deposit or gift card to keep track of it here."} /></div> : <>
              {list.error && <p role="alert" className="tw:m-0 tw:px-6 tw:pb-3 tw:text-sm">Showing the last list we loaded. <Button type="button" variant="link" className="tw:h-auto tw:p-0" onClick={list.reload}>Try again</Button></p>}
              <Table className="tw:max-md:hidden"><TableHeader><TableRow className="tw:border-y tw:bg-[var(--zella-alt)] tw:hover:bg-[var(--zella-alt)]">{[word, "Number", "Type", "Due", "Status", "Amount"].map((h, i) => <TableHead key={h} className={cn("tw:h-11 tw:text-xs", MUTED, !i && "tw:ps-6", i === 5 && "tw:pe-6 tw:text-end")}>{h}</TableHead>)}</TableRow></TableHeader>
                <TableBody>{rows.map((c, i) => { const [tone, label] = chargeStatus(c, today), n = name(c);
                  return <TableRow key={c.id} className="tw:cursor-pointer" onClick={() => setPanel({ kind: "charge", id: c.id, charge: c })}><TableCell className="tw:py-3 tw:ps-6"><span className="tw:flex tw:items-center tw:gap-3"><Face n={n} i={i} /><span className="tw:min-w-0"><button type="button" className="tw:block tw:cursor-pointer tw:border-0 tw:bg-transparent tw:p-0 tw:text-start tw:font-medium tw:text-foreground" onClick={(e) => { e.stopPropagation(); setPanel({ kind: "charge", id: c.id, charge: c }); }}>{n || KIND_LABEL[c.kind]}<span className="tw:sr-only">, open {c.number ?? "charge"}</span></button>{c.description && <span className={cn(NOTE, "tw:block tw:pt-0.5")}>{c.description}</span>}</span></span></TableCell>
                    <TableCell className={MUTED}>{c.number ?? "–"}</TableCell><TableCell>{KIND_LABEL[c.kind] ?? "–"}</TableCell><TableCell>{c.due_on ? formatCalendarDate(c.due_on, "monthDay") : <span className={MUTED}>–</span>}</TableCell><TableCell><Pill t={tone}>{label}</Pill></TableCell>
                    <TableCell className="tw:pe-6 tw:text-end tw:font-medium tw:tabular-nums" style={label === "Overdue" ? { color: FILL.danger } : c.status === "paid" ? { color: FILL.success } : undefined}>{showMoney(c.amount_minor, c.currency)}</TableCell></TableRow>; })}</TableBody></Table>
              <ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:px-6 tw:py-0 tw:md:hidden">{rows.map((c, i) => { const [tone, label] = chargeStatus(c, today), n = name(c);
                return <li key={c.id}><button type="button" className="tw:flex tw:w-full tw:cursor-pointer tw:items-center tw:gap-3 tw:border-0 tw:bg-transparent tw:px-0 tw:py-3 tw:text-start tw:text-sm tw:text-foreground" onClick={() => setPanel({ kind: "charge", id: c.id, charge: c })}><Face n={n} i={i} /><span className="tw:min-w-0 tw:flex-1"><span className="tw:block tw:font-medium">{n || KIND_LABEL[c.kind]}</span><span className={cn(NOTE, "tw:block tw:pt-0.5")}>{[c.number, c.description].filter(Boolean).join(", ")}{c.due_on ? `, due ${formatMonthDay(c.due_on)}` : ""}</span></span>
                  <span className="tw:flex tw:flex-col tw:items-end tw:gap-1.5 tw:tabular-nums"><span className="tw:font-medium">{showMoney(c.amount_minor, c.currency)}</span><Pill t={tone}>{label}</Pill></span></button></li>; })}</ul>
              <div className={cn("tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3 tw:px-6 tw:pt-3 tw:text-sm", MUTED)}><span aria-live="polite">{count(page * SIZE + 1)} to {count(page * SIZE + rows.length)} of {count(total)}</span>
                {total > SIZE && <span className="tw:flex tw:gap-2"><Button type="button" variant="outline" className={H} disabled={page === 0 || list.loading} onClick={() => setPage((p) => p - 1)}>Previous</Button><Button type="button" variant="outline" className={H} disabled={(page + 1) * SIZE >= total || list.loading} onClick={() => setPage((p) => p + 1)}>Next</Button></span>}</div></>}
      </Card>
      {panel?.kind === "new" && (currency ? <NewCharge workspace={workspace} currency={currency} word={word} onClose={() => setPanel(null)} onSaved={(m) => { setPanel(null); changed(m); }} /> : null)}
      {open && <ChargePanel key={open.id} workspace={workspace} charge={open} today={today} customer={name(open)} onClose={() => setPanel(null)} onChanged={changed} onOpenPerson={onOpenPerson} />}
    </>
  );
}
