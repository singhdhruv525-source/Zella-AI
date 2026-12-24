// Mock-up only (24 Dec 2026, D-379): the Billing page, which takes Money's place. Plan and usage starts from the UI Kit's Settings, Billing page (plan with its next payment, card,
// invoices) and the kit's Finance page (figures, the bar in parts); Customer payments from the kit's Finance page and Money today. Sections are cards, like the receptionist's page
// (owner, 24 Dec 2026: "Boxes like Siva"). /dev/mockups/billing-plan, billing-buy, billing-customers and billing-invoice. Prices are the Nova plan's in the price list; people are made up.
import { cn } from "@/lib/utils";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { InputGroup, InputGroupAddon, InputGroupInput } from "@/components/ui/input-group";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group";
import { Sheet, SheetContent, SheetDescription, SheetFooter, SheetHeader, SheetTitle } from "@/components/ui/sheet";
import { Switch } from "@/components/ui/switch";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Icon } from "@/Icon";
import { Shell } from "./KitCrmCommonBase.jsx";
import { Act, Dot, H, MUTED, TINT, Title } from "./KitSivaPage.jsx";

const BIZ = { name: "Example Salon", customers: "Clients", group: "Salon", items: [{ id: "cards", label: "Client cards", icon: "palette" }, { id: "memberships", label: "Memberships", icon: "card_membership" }] };
const NOTE = cn("tw:m-0 tw:text-xs", MUTED), BIG = "tw:m-0 tw:text-3xl tw:font-semibold tw:tracking-tight tw:tabular-nums", HEAD = cn("tw:h-11 tw:text-xs", MUTED);
const FILL = { info: "var(--zella-info)", success: "var(--zella-success)", warning: "var(--zella-warning)", coral: "var(--zella-live)" };
const Status = ({ tint, children }) => <Badge className={cn("tw:border-0", TINT[tint] ?? "tw:bg-[var(--zella-alt)] tw:text-foreground")}>{children}</Badge>;

const Frame = ({ tab, action, children, panel }) => (
  <Shell current="money" biz={BIZ}>
    <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-4"><h1 className="tw:m-0 tw:text-2xl tw:font-semibold tw:tracking-tight">Billing</h1><Button className={H}><Icon name="add" size="sm" />{action}</Button></div>
    <Tabs value={tab} className="tw:w-full tw:overflow-x-auto tw:border-b tw:border-border"><TabsList variant="line" className="tw:h-11! tw:gap-6 tw:border-0! tw:p-0">{["Plan and usage", "Customer payments"].map((t) => <TabsTrigger key={t} value={t} className="tw:h-11 tw:flex-none tw:px-0 tw:text-sm tw:after:bottom-0! tw:after:bg-[var(--zella-live)]!">{t}</TabsTrigger>)}</TabsList></Tabs>
    {children}{panel}
  </Shell>
);

// a bar in parts, as on the kit's Finance page: what each part holds, and how much of it is used
const Parts = ({ parts, tint }) => <span aria-hidden="true" className="tw:flex tw:h-2 tw:gap-1">{parts.map(([size, used], i) => <span key={i} className="tw:overflow-hidden tw:rounded-full tw:bg-[var(--zella-border)]" style={{ flex: size }}><span className="tw:block tw:h-full tw:rounded-full" style={{ width: `${(used / size) * 100}%`, background: FILL[tint] }} /></span>)}</span>;
const USAGE = [
  { icon: "call", tint: "info", name: "Minutes", left: "408", of: "820", parts: [[120, 120], [600, 292], [100, 0]], rows: [["Rolled over", "0 of 120"], ["Nova plan", "308 of 600"], ["Pack, expires Mar 4", "100 of 100"]] },
  { icon: "sms", tint: "warning", name: "Texts", left: "145", of: "800", low: "82% used", parts: [[800, 655]], rows: [["Used", "655"], ["Renews", "Jan 9"]] },
  { icon: "mail", tint: "success", name: "Emails", left: "1,890", of: "2,500", parts: [[2500, 610]], rows: [["Used", "610"], ["Renews", "Jan 9"]] },
];
const Usage = () => (
  <section aria-labelledby="bp-use" className="tw:flex tw:flex-col tw:gap-4"><div className="tw:flex tw:flex-wrap tw:items-baseline tw:justify-between tw:gap-2"><h2 id="bp-use" className="tw:m-0 tw:text-base tw:font-semibold">Usage</h2><p className={NOTE}>Dec 9 to Jan 9, 16 days left. Updated just now</p></div>
    <div className="tw:grid tw:gap-6 tw:md:grid-cols-3">{USAGE.map((u) => (
      <Card key={u.name} className="tw:gap-4"><CardHeader className="tw:flex tw:items-center tw:gap-3"><Dot icon={u.icon} tint={u.tint} /><Title>{u.name}</Title>{u.low && <span className="tw:ms-auto"><Status tint="warning">{u.low}</Status></span>}</CardHeader>
        <CardContent className="tw:flex tw:flex-col tw:gap-4"><p className={BIG}>{u.left} <span className={cn("tw:text-sm tw:font-normal tw:tracking-normal", MUTED)}>left of {u.of}</span></p><Parts parts={u.parts} tint={u.tint} />
          <dl className="tw:m-0 tw:flex tw:flex-col tw:gap-2 tw:text-sm">{u.rows.map(([l, v]) => <div key={l} className="tw:flex tw:justify-between tw:gap-3"><dt className={MUTED}>{l}</dt><dd className="tw:m-0 tw:tabular-nums">{v}</dd></div>)}</dl></CardContent></Card>))}</div>
  </section>
);

const LINES = [["Nova plan", "$499"], ["Extra phone number", "$15"], ["AI texting", "$19"]];
const INVOICES = [["1042", "Dec 9, 2026", "Nova plan and add-ons", "$533.00"], ["1038", "Dec 4, 2026", "100 minutes", "$30.00"], ["1021", "Nov 9, 2026", "Nova plan and add-ons", "$533.00"], ["1007", "Oct 9, 2026", "Nova plan and add-ons", "$533.00"], ["0994", "Sep 9, 2026", "First month and setup", "$882.00"]];
const Plan = () => (
  <Card className="tw:gap-5 tw:pb-0"><CardHeader className="tw:flex tw:flex-wrap tw:items-start tw:justify-between tw:gap-4"><div><div className="tw:flex tw:items-center tw:gap-3"><Title>Nova plan</Title><Status tint="success">Active</Status></div><CardDescription className="tw:pt-2">Billed monthly since September 2026</CardDescription></div><p className={BIG}>$533 <span className={cn("tw:text-sm tw:font-normal tw:tracking-normal", MUTED)}>a month</span></p></CardHeader>
    <CardContent><dl className="tw:m-0 tw:divide-y tw:divide-border tw:text-sm">{LINES.map(([l, v]) => <div key={l} className="tw:flex tw:justify-between tw:py-3"><dt>{l}</dt><dd className="tw:m-0 tw:tabular-nums">{v}</dd></div>)}</dl></CardContent>
    <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3 tw:rounded-b-xl tw:border-t tw:border-border tw:bg-muted tw:px-6 tw:py-4"><p className="tw:m-0 tw:text-sm">Next payment: $533 on January 9, 2027</p><div className="tw:flex tw:gap-2"><Button variant="ghost" className={H}>Cancel plan</Button><Button variant="outline" className={H}>Change plan</Button></div></div>
  </Card>
);
const Invoices = () => (
  <Card className="tw:gap-3"><CardHeader><Title>Invoices</Title></CardHeader><CardContent>
    <Table className="tw:max-md:hidden"><TableHeader><TableRow className="tw:hover:bg-transparent">{["Invoice", "Date", "Description", "Status", "Amount"].map((h, i) => <TableHead key={h} className={cn(HEAD, !i && "tw:ps-0", i === 4 && "tw:text-end")}>{h}</TableHead>)}<TableHead><span className="tw:sr-only">Actions</span></TableHead></TableRow></TableHeader>
      <TableBody>{INVOICES.map(([n, d, w, a]) => <TableRow key={n}><TableCell className="tw:py-2 tw:ps-0 tw:font-medium">{n}</TableCell><TableCell className={MUTED}>{d}</TableCell><TableCell>{w}</TableCell><TableCell><Status tint="success">Paid</Status></TableCell><TableCell className="tw:text-end tw:tabular-nums">{a}</TableCell><TableCell className="tw:w-0 tw:pe-0"><span className="tw:flex tw:justify-end"><Button variant="ghost" size="icon" className="tw:size-11" aria-label={`Download invoice ${n}`}><Icon name="download" size="sm" /></Button><Button variant="ghost" size="icon" className="tw:-me-3 tw:size-11" aria-label={`Actions for invoice ${n}`}><Icon name="more_horiz" size="sm" /></Button></span></TableCell></TableRow>)}</TableBody></Table>
    <ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:p-0 tw:md:hidden">{INVOICES.map(([n, d, w, a]) => <li key={n} className="tw:flex tw:items-center tw:justify-between tw:gap-3 tw:py-3 tw:text-sm"><span><span className="tw:block tw:font-medium">{w}</span><span className={NOTE}>{d}, paid</span></span><span className="tw:flex tw:items-center tw:gap-1 tw:tabular-nums">{a}<Button variant="ghost" size="icon" className="tw:-me-3 tw:size-11" aria-label={`Download invoice ${n}`}><Icon name="download" size="sm" /></Button></span></li>)}</ul>
  </CardContent></Card>
);
const Row = ({ label, note, children }) => <div className="tw:flex tw:min-h-11 tw:items-center tw:justify-between tw:gap-4 tw:text-sm"><span>{label}{note && <span className={cn(NOTE, "tw:block tw:pt-1")}>{note}</span>}</span>{children}</div>;
const Side = () => (<>
  <Card className="tw:gap-4"><CardHeader><Title>Payment method</Title><Act label="Change payment method">Change</Act></CardHeader><CardContent className="tw:flex tw:flex-col tw:gap-4">
    <div className="tw:flex tw:h-40 tw:flex-col tw:justify-between tw:rounded-xl tw:bg-primary tw:p-5 tw:text-primary-foreground"><div className="tw:flex tw:items-start tw:justify-between"><span className="tw:text-sm">Olive Example</span><span className="tw:text-lg tw:font-semibold tw:italic">VISA</span></div><div className="tw:flex tw:items-end tw:justify-between"><span className="tw:text-lg tw:tracking-widest tw:tabular-nums">•••• 4242</span><span className="tw:text-sm tw:tabular-nums">12/28</span></div></div>
    <Label className="tw:cursor-pointer tw:font-normal"><span className="tw:flex tw:w-full tw:items-center tw:justify-between tw:gap-4"><span>Automatic payment<span className={cn(NOTE, "tw:block tw:pt-1")}>Charges this card on the 9th</span></span><Switch defaultChecked /></span></Label></CardContent></Card>
  <Card className="tw:gap-3"><CardHeader><Title>Automatic top up</Title><Act label="Edit automatic top up">Edit</Act></CardHeader><CardContent className="tw:flex tw:flex-col tw:gap-2">
    <Row label="Minutes" note="At 50 left, buys 100 for $30"><Status tint="success">On</Status></Row><Row label="Texts"><Status tint="plain">Off</Status></Row><Row label="Emails"><Status tint="plain">Off</Status></Row>
    <div className="tw:mt-1 tw:flex tw:flex-col tw:gap-3 tw:border-t tw:border-border tw:pt-4 tw:text-sm"><span className="tw:flex tw:justify-between"><span>Monthly limit</span><span className="tw:tabular-nums">$30 of $300</span></span><Parts parts={[[300, 30]]} tint="coral" /></div></CardContent></Card>
</>);
const PlanPage = ({ panel }) => (
  <Frame tab="Plan and usage" action="Buy more" panel={panel}><Usage />
    <div className="tw:grid tw:items-start tw:gap-6 tw:lg:grid-cols-[minmax(0,1fr)_360px]"><div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-6"><Plan /><Invoices /></div><div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-6"><Side /></div></div>
  </Frame>
);

const Panel = ({ title, sub, foot, children }) => <Sheet open><SheetContent className="zv tw:gap-0 tw:sm:max-w-md"><SheetHeader className="tw:pe-14"><SheetTitle className="tw:text-lg">{title}</SheetTitle><SheetDescription>{sub}</SheetDescription></SheetHeader><div className="tw:flex tw:flex-1 tw:flex-col tw:gap-6 tw:overflow-y-auto tw:px-4 tw:pb-4">{children}</div><SheetFooter className="tw:flex-row tw:border-t tw:border-border tw:[&>*]:flex-1">{foot}</SheetFooter></SheetContent></Sheet>;
const PACKS = [["100", "$30"], ["250", "$70"], ["500", "$130"], ["1,000", "$250"]];
const Buy = () => (
  <Panel title="Buy more" sub="Added at once. Lasts 90 days." foot={<><Button variant="outline" className={H}>Cancel</Button><Button className={H}>Pay $70</Button></>}>
    <Tabs value="Minutes"><TabsList className="tw:h-auto! tw:w-full">{["Minutes", "Texts", "Emails"].map((t) => <TabsTrigger key={t} value={t} className="tw:h-10 tw:flex-1">{t}</TabsTrigger>)}</TabsList></Tabs>
    <RadioGroup defaultValue="250" aria-label="Pack" className="tw:gap-3">{PACKS.map(([n, p]) => <Label key={n} className="tw:flex tw:min-h-14 tw:cursor-pointer tw:items-center tw:gap-3 tw:rounded-xl tw:border tw:border-[var(--zella-border-strong)] tw:px-4 tw:has-data-[state=checked]:border-[var(--zella-live)] tw:has-data-[state=checked]:bg-[var(--zella-primary-soft)]"><RadioGroupItem value={n} /><span className="tw:flex-1">{n} minutes</span><span className="tw:tabular-nums">{p}</span></Label>)}</RadioGroup>
    <dl className="tw:m-0 tw:flex tw:flex-col tw:gap-3 tw:border-t tw:border-border tw:pt-5 tw:text-sm">{[["Pay with", "Visa ending in 4242"], ["Minutes left after this", "658"], ["Expires", "March 24, 2027"]].map(([l, v]) => <div key={l} className="tw:flex tw:justify-between"><dt className={MUTED}>{l}</dt><dd className="tw:m-0">{v}</dd></div>)}</dl>
  </Panel>
);

// ---- what the business's own customers owe and paid
const STATS = [["schedule", "warning", "Unpaid", "$1,240", "5 open"], ["error", "coral", "Overdue", "$385", "2 late"], ["payments", "success", "Received in December", "$6,480", "$720 more than November"], ["description", "info", "Open estimates", "$2,150", "3 estimates"]];
const S = { Overdue: "coral", Unpaid: "warning", "Part paid": "info", Paid: "success", Sent: "plain", Proposed: "plain" };
const CHARGES = [["INV-118", "Ana Example", "Color and cut", "Invoice", "Dec 15", "Overdue", "$185.00"], ["INV-121", "Leo Example", "Bridal party, 4 people", "Invoice", "Dec 30", "Part paid", "$640.00"], ["DEP-032", "Mia Example", "Highlights, Jan 8", "Deposit", "Jan 2", "Unpaid", "$50.00"], ["EST-019", "Priya Example", "Hair extensions", "Estimate", "Jan 10", "Proposed", "$950.00"], ["INV-117", "Dan Example", "Keratin treatment", "Invoice", "Dec 12", "Paid", "$220.00"], ["GC-008", "Eva Example", "Gift card", "Gift card", null, "Paid", "$100.00"], ["FEE-004", "Kai Example", "Missed visit, Dec 18", "No show fee", "Dec 20", "Overdue", "$200.00"]];
const initials = (n) => n.split(" ").map((w) => w[0]).join("");
const Face = ({ n, i }) => <span aria-hidden="true" className={cn("tw:flex tw:size-9 tw:shrink-0 tw:items-center tw:justify-center tw:rounded-full tw:text-xs tw:font-semibold", TINT[["coral", "info", "success", "warning"][i % 4]])}>{initials(n)}</span>;
const dash = <span className={MUTED}>–</span>;
const CustomersPage = ({ panel }) => (
  <Frame tab="Customer payments" action="Add invoice" panel={panel}>
    <div className="tw:grid tw:gap-6 tw:sm:grid-cols-2 tw:xl:grid-cols-4">{STATS.map(([i, t, l, v, n]) => <Card key={l} className="tw:gap-3 tw:py-5"><CardContent className="tw:flex tw:flex-col tw:gap-3 tw:px-5"><span className="tw:flex tw:items-center tw:gap-3 tw:text-sm"><Dot icon={i} tint={t} />{l}</span><p className={cn(BIG, "tw:text-2xl")}>{v}</p><p className={NOTE}>{n}</p></CardContent></Card>)}</div>
    <Card className="tw:gap-4"><CardHeader className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3"><Tabs value="All" className="tw:max-w-full tw:overflow-x-auto"><TabsList className="tw:h-auto!">{["All", "Unpaid", "Overdue", "Estimates", "Paid"].map((t) => <TabsTrigger key={t} value={t} className="tw:h-10 tw:px-4">{t}</TabsTrigger>)}</TabsList></Tabs>
      <InputGroup className="tw:h-11 tw:w-full tw:sm:w-72"><InputGroupAddon><Icon name="search" size="sm" /></InputGroupAddon><InputGroupInput placeholder="Search client or number" aria-label="Search payments" /></InputGroup></CardHeader>
      <CardContent><Table className="tw:max-md:hidden"><TableHeader><TableRow className="tw:hover:bg-transparent">{["Client", "Number", "Type", "Due", "Status", "Amount"].map((h, i) => <TableHead key={h} className={cn(HEAD, !i && "tw:ps-0", i === 5 && "tw:text-end")}>{h}</TableHead>)}<TableHead><span className="tw:sr-only">Actions</span></TableHead></TableRow></TableHeader>
        <TableBody>{CHARGES.map(([n, who, what, kind, due, st, a], i) => <TableRow key={n}><TableCell className="tw:py-3 tw:ps-0"><span className="tw:flex tw:items-center tw:gap-3"><Face n={who} i={i} /><span><span className="tw:block tw:font-medium">{who}</span><span className={cn(NOTE, "tw:block tw:pt-0.5")}>{what}</span></span></span></TableCell><TableCell className={MUTED}>{n}</TableCell><TableCell>{kind}</TableCell><TableCell>{due ?? dash}</TableCell><TableCell><Status tint={S[st]}>{st}</Status></TableCell><TableCell className="tw:text-end tw:font-medium tw:tabular-nums">{a}</TableCell><TableCell className="tw:w-0 tw:pe-0"><Button variant="ghost" size="icon" className="tw:-me-3 tw:size-11" aria-label={`Actions for ${n}`}><Icon name="more_horiz" size="sm" /></Button></TableCell></TableRow>)}</TableBody></Table>
        <ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:p-0 tw:md:hidden">{CHARGES.map(([n, who, what, , , st, a], i) => <li key={n} className="tw:flex tw:items-center tw:gap-3 tw:py-3 tw:text-sm"><Face n={who} i={i} /><span className="tw:min-w-0 tw:flex-1"><span className="tw:block tw:font-medium">{who}</span><span className={cn(NOTE, "tw:block tw:pt-0.5")}>{what}</span></span><span className="tw:flex tw:flex-col tw:items-end tw:gap-1.5 tw:tabular-nums"><span className="tw:font-medium">{a}</span><Status tint={S[st]}>{st}</Status></span></li>)}</ul>
        <p className={cn(NOTE, "tw:pt-4")}>Payments your team records. Zella Voice doesn&apos;t charge your clients.</p></CardContent></Card>
  </Frame>
);
const One = () => (
  <Panel title="Invoice INV-121" sub="Leo Example, due December 30" foot={<><Button variant="outline" className={H}>Close</Button><Button className={H}>Record payment</Button></>}>
    <div><p className={BIG}>$440 <span className={cn("tw:text-sm tw:font-normal tw:tracking-normal", MUTED)}>left of $640</span></p><div className="tw:pt-4"><Parts parts={[[640, 200]]} tint="success" /></div></div>
    <dl className="tw:m-0 tw:flex tw:flex-col tw:gap-3 tw:text-sm">{[["For", "Bridal party, 4 people"], ["Added by", "Maya Example, Dec 16"]].map(([l, v]) => <div key={l} className="tw:flex tw:justify-between"><dt className={MUTED}>{l}</dt><dd className="tw:m-0">{v}</dd></div>)}</dl>
    <div className="tw:border-t tw:border-border tw:pt-5"><h3 className="tw:m-0 tw:pb-3 tw:text-sm tw:font-semibold">Payments</h3><div className="tw:flex tw:items-center tw:gap-3 tw:text-sm"><Dot icon="payments" tint="success" /><span className="tw:flex-1">Card terminal<span className={cn(NOTE, "tw:block tw:pt-0.5")}>Dec 16, recorded by Maya</span></span><span className="tw:tabular-nums">$200.00</span></div></div>
    <div className="tw:flex tw:flex-col tw:gap-4 tw:border-t tw:border-border tw:pt-5 tw:[&_[data-slot=native-select-wrapper]]:w-full"><h3 className="tw:m-0 tw:text-sm tw:font-semibold">New payment</h3><div className="tw:grid tw:grid-cols-2 tw:gap-3"><div className="tw:flex tw:flex-col tw:gap-2"><Label htmlFor="bp-a">Amount</Label><Input id="bp-a" className={H} defaultValue="440.00" /></div><div className="tw:flex tw:flex-col tw:gap-2"><Label htmlFor="bp-h">Paid by</Label><NativeSelect id="bp-h" className="tw:h-11 tw:w-full"><NativeSelectOption>Cash</NativeSelectOption><NativeSelectOption>Card terminal</NativeSelectOption></NativeSelect></div></div></div>
  </Panel>
);

export const BILLING_PAGE = { "billing-plan": () => <PlanPage />, "billing-buy": () => <PlanPage panel={<Buy />} />, "billing-customers": () => <CustomersPage />, "billing-invoice": () => <CustomersPage panel={<One />} /> };
