// Mock-up only (24 Dec 2026, D-379): the Billing page, which takes Money's place. Second drawing (owner, 25 Dec 2026: "It was looking too plain. There is a billing in shadcn ui kit").
// Plan and usage follows the UI Kit's Finance Dashboard (figure cards with their buttons, the bar in parts with its list, the bar chart, the ring, the wallet card, the spending limit)
// and its Settings, Billing page (plan with its next payment, invoices with Pay now). Customer payments follows the Finance Dashboard and the kit's Transactions table.
// /dev/mockups/billing-plan, billing-failed, billing-buy, billing-customers and billing-invoice. Prices are the Nova plan's in the price list; people are made up.
import { Bar, BarChart, CartesianGrid, Cell, XAxis } from "recharts";
import { cn } from "@/lib/utils";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardHeader } from "@/components/ui/card";
import { ChartContainer } from "@/components/ui/chart";
import { Checkbox } from "@/components/ui/checkbox";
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
const FILL = { info: "var(--zella-info)", success: "var(--zella-success)", warning: "var(--zella-warning)", coral: "var(--zella-live)", danger: "var(--zella-danger)", ink: "var(--zella-primary)", plain: "var(--zella-border-strong)" };
const SOFT = { info: "var(--zella-info-border)", success: "var(--zella-success-border)", warning: "var(--zella-warning-border)", coral: "var(--zella-primary-border)" };
const Status = ({ tint, children }) => <Badge className={cn("tw:border-0", TINT[tint] ?? "tw:bg-[var(--zella-alt)] tw:text-foreground")}>{children}</Badge>;
// the kit's status pill: an outline with a colored dot
const Pill = ({ t = "plain", children }) => <Badge variant="outline" className="tw:gap-1.5 tw:bg-card tw:font-normal tw:whitespace-nowrap"><span aria-hidden="true" className="tw:size-1.5 tw:rounded-full" style={{ background: FILL[t] }} />{children}</Badge>;
const Change = ({ up = true, children }) => <span className="tw:font-medium" style={{ color: FILL[up ? "success" : "danger"] }}>{children}</span>;
const Line = ({ v, t }) => <span aria-hidden="true" className="tw:block tw:h-2 tw:overflow-hidden tw:rounded-full tw:bg-[var(--zella-border)]"><span className="tw:block tw:h-full tw:rounded-full" style={{ width: `${v}%`, background: FILL[t] }} /></span>;
const Split = ({ parts }) => <span aria-hidden="true" className="tw:flex tw:h-2.5 tw:gap-1">{parts.map(([w, t], i) => <span key={i} className="tw:rounded-full" style={{ flex: w, background: FILL[t] }} />)}</span>;
const Bars = ({ data, tint = "info", h = "tw:h-44", every = 0 }) => <ChartContainer config={{}} className={cn("tw:aspect-auto! tw:w-full", h)}><BarChart data={data.map(([x, v]) => ({ x, v }))} margin={{ left: 0, right: 0, top: 8 }} accessibilityLayer={false}><CartesianGrid vertical={false} /><XAxis dataKey="x" tickLine={false} axisLine={false} tickMargin={8} interval={every} /><Bar isAnimationActive={false} dataKey="v" radius={5} maxBarSize={34}>{data.map(([x], i) => <Cell key={x} fill={i === data.length - 1 ? FILL[tint] : SOFT[tint]} />)}</Bar></BarChart></ChartContainer>;
// a ring from parts of a circle, as the kit's Spending Summary
const Ring = ({ parts, value, label }) => { const R = 62, C = 2 * Math.PI * R, sum = parts.reduce((n, p) => n + p[1], 0); let at = 0;
  return <div className="tw:relative tw:mx-auto tw:size-44"><svg viewBox="0 0 160 160" aria-hidden="true" className="tw:size-44 tw:-rotate-90">{parts.map(([n, v, t]) => { const len = (v / sum) * C, el = <circle key={n} cx="80" cy="80" r={R} fill="none" strokeWidth="16" stroke={FILL[t]} strokeDasharray={`${Math.max(len - 5, 2)} ${C}`} strokeDashoffset={-(at + 2.5)} />; at += len; return el; })}</svg><span className="tw:absolute tw:inset-0 tw:flex tw:flex-col tw:items-center tw:justify-center"><b className="tw:text-2xl tw:font-semibold tw:tabular-nums">{value}</b><span className={NOTE}>{label}</span></span></div>; };
const Rows3 = ({ items }) => <ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:p-0 tw:text-sm">{items.map(([n, mid, v, t]) => <li key={n} className="tw:flex tw:items-center tw:gap-3 tw:py-3 tw:last:pb-0"><span aria-hidden="true" className="tw:size-2 tw:shrink-0 tw:rounded-full" style={{ background: FILL[t] }} /><span className="tw:flex-1">{n}</span><span className={cn("tw:text-xs", MUTED)}>{mid}</span><b className="tw:w-16 tw:text-end tw:font-semibold tw:tabular-nums">{v}</b></li>)}</ul>;
const Tip = ({ icon, tint, children, action }) => <p className={cn("tw:m-0 tw:mt-auto tw:flex tw:items-center tw:gap-3 tw:rounded-xl tw:p-3 tw:text-sm", TINT[tint], "tw:text-foreground")}><Icon name={icon} size="sm" /><span className="tw:flex-1">{children}</span>{action}</p>;
const Sub = ({ children }) => <p className={cn(NOTE, "tw:pt-1.5")}>{children}</p>;
const Tile = ({ icon, tint, label, value, unit, note, badge, children }) => <Card className="tw:gap-4 tw:py-5"><CardContent className="tw:flex tw:h-full tw:flex-col tw:gap-3 tw:px-5"><span className="tw:flex tw:items-center tw:gap-3 tw:text-sm"><Dot icon={icon} tint={tint} /><span className="tw:flex-1">{label}</span>{badge}</span><p className={BIG}>{value}{unit && <span className={cn("tw:ps-2 tw:text-sm tw:font-normal tw:tracking-normal", MUTED)}>{unit}</span>}</p>{children}<p className={cn(NOTE, "tw:mt-auto")}>{note}</p></CardContent></Card>;

const Frame = ({ tab, action, note, children, panel }) => (
  <Shell current="money" biz={BIZ}>
    <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-4"><div><h1 className="tw:m-0 tw:text-2xl tw:font-semibold tw:tracking-tight">Billing</h1><p className={cn("tw:m-0 tw:pt-1 tw:text-sm", MUTED)}>{note}</p></div><Button className={H}><Icon name="add" size="sm" />{action}</Button></div>
    <Tabs value={tab} className="tw:w-full tw:overflow-x-auto tw:border-b tw:border-border"><TabsList variant="line" className="tw:h-11! tw:gap-6 tw:border-0! tw:p-0">{["Plan and usage", "Customer payments"].map((t) => <TabsTrigger key={t} value={t} className="tw:h-11 tw:flex-none tw:px-0 tw:text-sm tw:after:bottom-0! tw:after:bg-[var(--zella-live)]!">{t}</TabsTrigger>)}</TabsList></Tabs>
    {children}{panel}
  </Shell>
);

// ---- what the business pays Zella Voice (the owner only)
const DAYS = [["9", 22], ["10", 31], ["11", 28], ["12", 12], ["13", 6], ["14", 27], ["15", 34], ["16", 29], ["17", 25], ["18", 30], ["19", 14], ["20", 8], ["21", 33], ["22", 36], ["23", 38], ["24", 39]];
const INVOICES = [["1042", "Dec 9, 2026", "Nova plan and add-ons", "$533.00"], ["1038", "Dec 4, 2026", "100 minutes", "$30.00"], ["1021", "Nov 9, 2026", "Nova plan and add-ons", "$533.00"], ["1007", "Oct 9, 2026", "Nova plan and add-ons", "$533.00"], ["0994", "Sep 9, 2026", "First month and setup", "$882.00"]];
const Top = ({ failed }) => (
  <div className="tw:grid tw:gap-4 tw:sm:grid-cols-2 tw:md:gap-6 tw:xl:grid-cols-4">
    <Card className="tw:gap-4 tw:py-5"><CardContent className="tw:flex tw:h-full tw:flex-col tw:gap-3 tw:px-5"><span className="tw:flex tw:items-center tw:justify-between tw:gap-3 tw:text-sm">Nova plan<Pill t={failed ? "danger" : "success"}>{failed ? "Payment overdue" : "Active"}</Pill></span><p className={BIG}>$533<span className={cn("tw:ps-2 tw:text-sm tw:font-normal tw:tracking-normal", MUTED)}>a month</span></p><p className={NOTE}>{failed ? "Due since January 9, 2027" : "Next payment on January 9, 2027"}</p><div className="tw:mt-auto tw:flex tw:gap-2 tw:pt-1 tw:[&>*]:flex-1"><Button className={H}>Change plan</Button><Button variant="outline" className={H}>Cancel plan</Button></div></CardContent></Card>
    <Tile icon="call" tint="info" label="Minutes" value="408" unit="left of 820" note="412 used, 26 a day on average"><Line v={50} t="info" /></Tile>
    <Tile icon="sms" tint="warning" label="Texts" value="145" unit="left of 800" note="655 used, renews Jan 9" badge={<Pill t="warning">82% used</Pill>}><Line v={82} t="warning" /></Tile>
    <Tile icon="mail" tint="success" label="Emails" value="1,890" unit="left of 2,500" note="610 used, renews Jan 9"><Line v={24} t="success" /></Tile>
  </div>
);
const Middle = () => (
  <div className="tw:grid tw:items-stretch tw:gap-6 tw:lg:grid-cols-3">
    <Card className="tw:gap-4"><CardHeader><Title>Minutes by source</Title><Sub>Used in this order</Sub><Act label="Buy more minutes">Buy more</Act></CardHeader><CardContent className="tw:flex tw:flex-1 tw:flex-col tw:gap-5"><p className={BIG}>408<span className={cn("tw:ps-2 tw:text-sm tw:font-normal tw:tracking-normal", MUTED)}>minutes left</span></p><Split parts={[[308, "info"], [100, "coral"], [412, "plain"]]} /><Rows3 items={[["Rolled over", "Used first", "0", "ink"], ["Nova plan", "Renews Jan 9", "308", "info"], ["Pack of 100", "Expires Mar 4", "100", "coral"], ["Used", "Since Dec 9", "412", "plain"]]} /><Tip icon="trending_up" tint="info">At 26 a day, your minutes last about 15 days. This period has 16 days left.</Tip></CardContent></Card>
    <Card className="tw:gap-4"><CardHeader><Title>Minutes used</Title><Sub>By day, December 9 to 24</Sub></CardHeader><CardContent className="tw:flex tw:flex-col tw:gap-4"><p className={BIG}>39<span className={cn("tw:ps-2 tw:text-sm tw:font-normal tw:tracking-normal", MUTED)}>today, 1 more than yesterday</span></p><Bars data={DAYS} every={2} h="tw:h-72" /></CardContent></Card>
    <Card className="tw:gap-4"><CardHeader><Title>Charges this period</Title><Sub>December 9 to January 9</Sub></CardHeader><CardContent className="tw:flex tw:flex-col tw:gap-4"><Ring value="$563" label="so far" parts={[["Plan", 499, "info"], ["Add ons", 34, "success"], ["Packs", 30, "coral"]]} /><Rows3 items={[["Nova plan", "89%", "$499", "info"], ["Extra phone number, AI texting", "6%", "$34", "success"], ["Pack of 100 minutes", "5%", "$30", "coral"]]} /></CardContent></Card>
  </div>
);
const IST = { Paid: "success", Overdue: "danger" };
const Invoices = ({ rows = INVOICES }) => (
  <Card className="tw:gap-0 tw:pb-2"><CardHeader className="tw:pb-4"><Title>Invoices</Title><Sub>From your first payment in September 2026</Sub><Act label="Download all invoices">Download all</Act></CardHeader>
    <Table className="tw:max-md:hidden"><TableHeader><TableRow className="tw:border-y tw:bg-[var(--zella-alt)] tw:hover:bg-[var(--zella-alt)]">{["Invoice", "Date", "Description", "Status", "Amount"].map((h, i) => <TableHead key={h} className={cn(HEAD, !i && "tw:ps-6", i === 4 && "tw:text-end")}>{h}</TableHead>)}<TableHead><span className="tw:sr-only">Actions</span></TableHead></TableRow></TableHeader>
      <TableBody>{rows.map(([n, d, w, a]) => { const st = n === "1051" ? "Overdue" : "Paid"; return <TableRow key={n}><TableCell className="tw:py-2 tw:ps-6 tw:font-medium">{n}</TableCell><TableCell className={MUTED}>{d}</TableCell><TableCell>{w}</TableCell><TableCell><Pill t={IST[st]}>{st}</Pill></TableCell><TableCell className="tw:text-end tw:font-medium tw:tabular-nums">{a}</TableCell><TableCell className="tw:w-0 tw:pe-4"><span className="tw:flex tw:items-center tw:justify-end tw:gap-1">{st === "Overdue" && <Button variant="outline" className={H}>Pay now</Button>}<Button variant="ghost" size="icon" className="tw:size-11" aria-label={`Download invoice ${n}`}><Icon name="download" size="sm" /></Button></span></TableCell></TableRow>; })}</TableBody></Table>
    <ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:px-6 tw:md:hidden">{rows.map(([n, d, w, a]) => <li key={n} className="tw:flex tw:items-center tw:justify-between tw:gap-3 tw:py-3 tw:text-sm"><span><span className="tw:block tw:font-medium">{w}</span><span className={NOTE}>{d}, {n === "1051" ? "overdue" : "paid"}</span></span><span className="tw:flex tw:items-center tw:gap-1 tw:tabular-nums">{a}<Button variant="ghost" size="icon" className="tw:-me-3 tw:size-11" aria-label={`Download invoice ${n}`}><Icon name="download" size="sm" /></Button></span></li>)}</ul>
  </Card>
);
const TOPUP = [["call", "info", "Minutes", "At 50 left, buys 100 for $30", 30, 90], ["sms", "warning", "Texts", "Off"], ["mail", "success", "Emails", "Off"]];
const Side = () => (<>
  <Card className="tw:gap-4"><CardHeader><Title>Payment method</Title><Act label="Change payment method">Change</Act></CardHeader><CardContent className="tw:flex tw:flex-col tw:gap-4">
    <div className="tw:flex tw:h-40 tw:flex-col tw:justify-between tw:relative tw:overflow-hidden tw:rounded-xl tw:bg-primary tw:p-5 tw:text-primary-foreground tw:[&>div]:relative"><span aria-hidden="true" className="tw:absolute tw:-top-20 tw:-right-16 tw:size-56 tw:rounded-full tw:bg-[var(--zella-live)] tw:opacity-70 tw:blur-3xl" /><div className="tw:flex tw:items-start tw:justify-between"><span className="tw:text-sm">Credit card</span><span className="tw:rounded tw:border tw:border-current tw:px-1.5 tw:text-xs tw:font-semibold tw:italic">VISA</span></div><div className="tw:flex tw:items-end tw:justify-between"><span className="tw:text-lg tw:tracking-widest tw:tabular-nums">•••• •••• •••• 4242</span><span className="tw:text-sm tw:tabular-nums">12/28</span></div></div>
    <Label className="tw:cursor-pointer tw:font-normal"><span className="tw:flex tw:w-full tw:items-center tw:justify-between tw:gap-4"><span>Automatic payment<span className={cn(NOTE, "tw:block tw:pt-1")}>Charges this card on the 9th</span></span><Switch defaultChecked /></span></Label></CardContent></Card>
  <Card className="tw:gap-4"><CardHeader><Title>Automatic top up</Title><Sub>Buys a pack before you run out</Sub><Act label="Edit automatic top up">Edit</Act></CardHeader><CardContent><ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-4 tw:p-0 tw:text-sm">{TOPUP.map(([icon, tint, l, n, spent, cap]) => <li key={l} className="tw:flex tw:flex-col tw:gap-3"><span className="tw:flex tw:items-center tw:gap-3"><Dot icon={icon} tint={tint} /><span className="tw:flex-1">{l}<span className={cn(NOTE, "tw:block tw:pt-0.5")}>{cap ? n : "No automatic top up"}</span></span><Pill t={cap ? "success" : "plain"}>{cap ? "On" : "Off"}</Pill></span>{cap && <span className="tw:flex tw:flex-col tw:gap-2 tw:ps-12"><Line v={(spent / cap) * 100} t={tint} /><span className={cn("tw:flex tw:justify-between tw:text-xs", MUTED)}><span>Monthly limit</span><span className="tw:tabular-nums"><b className="tw:font-semibold tw:text-foreground">${spent}</b> of ${cap}</span></span></span>}</li>)}</ul></CardContent></Card>
</>);
// a payment that failed: what happens next and the one thing to do, above everything else
const Failed = () => <div role="alert" className="tw:flex tw:flex-wrap tw:items-center tw:gap-4 tw:rounded-xl tw:border tw:border-[var(--zella-danger-border)] tw:bg-[var(--zella-danger-bg)] tw:p-5"><Icon name="credit_card_off" className="tw:text-[var(--zella-danger)]" /><p className="tw:m-0 tw:min-w-60 tw:flex-1 tw:text-sm"><b className="tw:block tw:font-semibold">Your payment of $533 failed</b><span className="tw:block tw:pt-1">Visa ending in 4242 was declined on January 9. Update your card to keep your plan active.</span></p><Button className={H}>Update card</Button></div>;
const PlanPage = ({ panel, failed }) => (
  <Frame tab="Plan and usage" action="Buy more" note={failed ? "January 9 to February 9. Updated just now" : "December 9 to January 9, 16 days left. Updated just now"} panel={panel}>{failed && <Failed />}<Top failed={failed} /><Middle />
    <div className="tw:grid tw:items-start tw:gap-6 tw:lg:grid-cols-[minmax(0,1fr)_360px]"><Invoices rows={failed ? [["1051", "Jan 9, 2027", "Nova plan and add-ons", "$533.00"], ...INVOICES.slice(0, 4)] : undefined} /><div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-6"><Side /></div></div>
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
const S = { Overdue: "danger", Unpaid: "warning", "Part paid": "info", Paid: "success", Proposed: "plain" };
const CHARGES = [["INV-118", "Ana Example", "Color and cut", "Invoice", "Dec 15", "Overdue", "$185.00"], ["INV-121", "Leo Example", "Bridal party, 4 people", "Invoice", "Dec 30", "Part paid", "$640.00"], ["D-032", "Mia Example", "Highlights, Jan 8", "Deposit", "Jan 2", "Unpaid", "$50.00"], ["E-019", "Priya Example", "Hair extensions", "Estimate", "Jan 10", "Proposed", "$950.00"], ["INV-117", "Dan Example", "Keratin treatment", "Invoice", "Dec 12", "Paid", "$220.00"], ["GC-008", "Eva Example", "Gift card", "Gift card", null, "Paid", "$100.00"], ["F-004", "Kai Example", "Missed visit, Dec 18", "No show fee", "Dec 20", "Overdue", "$200.00"]];
const initials = (n) => n.split(" ").map((w) => w[0]).join("");
const Face = ({ n, i }) => <span aria-hidden="true" className={cn("tw:flex tw:size-9 tw:shrink-0 tw:items-center tw:justify-center tw:rounded-full tw:text-xs tw:font-semibold", TINT[["coral", "info", "success", "warning"][i % 4]])}>{initials(n)}</span>;
const dash = <span className={MUTED}>–</span>;
const CustomersPage = ({ panel }) => (
  <Frame tab="Customer payments" action="Add invoice" note="Payments your team records. Zella Voice doesn't charge your clients." panel={panel}>
    <div className="tw:grid tw:gap-4 tw:sm:grid-cols-2 tw:md:gap-6 tw:xl:grid-cols-4">
      <Tile icon="payments" tint="success" label="Received in December" value="$6,480" note={<><Change>12.5% more</Change> than November</>} />
      <Tile icon="schedule" tint="warning" label="Unpaid" value="$1,240" note="5 invoices and deposits" />
      <Tile icon="error" tint="coral" label="Overdue" value="$385" note={<span style={{ color: FILL.danger }}>2 invoices, oldest from Dec 15</span>} />
      <Tile icon="description" tint="info" label="Open estimates" value="$2,150" note="3 estimates, 1 expires this week" />
    </div>
    <div className="tw:grid tw:items-stretch tw:gap-6 tw:lg:grid-cols-3">
      <Card className="tw:gap-4"><CardHeader><Title>Payments received</Title><Sub>Last 6 months</Sub></CardHeader><CardContent className="tw:flex tw:flex-col tw:gap-4"><p className={BIG}>$6,480<span className={cn("tw:ps-2 tw:text-sm tw:font-normal tw:tracking-normal", MUTED)}>in December</span></p><Bars tint="success" h="tw:h-72" data={[["Jul", 4120], ["Aug", 4860], ["Sep", 5240], ["Oct", 4980], ["Nov", 5760], ["Dec", 6480]]} /></CardContent></Card>
      <Card className="tw:gap-4"><CardHeader><Title>Balance due</Title><Sub>By how late it is</Sub></CardHeader><CardContent className="tw:flex tw:flex-1 tw:flex-col tw:gap-5"><p className={BIG}>$1,240<span className={cn("tw:ps-2 tw:text-sm tw:font-normal tw:tracking-normal", MUTED)}>from 5 clients</span></p><Split parts={[[855, "info"], [200, "warning"], [185, "danger"]]} /><Rows3 items={[["Not due yet", "3 invoices", "$855", "info"], ["1 to 7 days overdue", "1 fee", "$200", "warning"], ["8 to 30 days overdue", "1 invoice", "$185", "danger"], ["Over 30 days overdue", "None", "$0", "plain"]]} /><Tip icon="schedule" tint="warning" action={<Button variant="outline" className={cn(H, "tw:bg-card")}>View</Button>}>Oldest: Ana Example, 9 days overdue</Tip></CardContent></Card>
      <Card className="tw:gap-4"><CardHeader><Title>Paid by</Title><Sub>December</Sub></CardHeader><CardContent className="tw:flex tw:flex-col tw:gap-4"><Ring value="$6,480" label="received" parts={[["Card terminal", 3890, "info"], ["Cash", 1420, "success"], ["Bank transfer", 870, "warning"], ["Check", 300, "coral"]]} /><Rows3 items={[["Card terminal", "60%", "$3,890", "info"], ["Cash", "22%", "$1,420", "success"], ["Bank transfer", "13%", "$870", "warning"], ["Check", "5%", "$300", "coral"]]} /></CardContent></Card>
    </div>
    <Card className="tw:gap-0 tw:pb-2"><CardHeader className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3 tw:pb-4"><Tabs value="All" className="tw:max-w-full tw:overflow-x-auto"><TabsList className="tw:h-auto!">{["All", "Unpaid", "Overdue", "Estimates", "Paid"].map((t) => <TabsTrigger key={t} value={t} className="tw:h-10 tw:px-4">{t}</TabsTrigger>)}</TabsList></Tabs>
      <span className="tw:flex tw:w-full tw:gap-2 tw:sm:w-auto"><InputGroup className="tw:h-11 tw:flex-1 tw:sm:w-72"><InputGroupAddon><Icon name="search" size="sm" /></InputGroupAddon><InputGroupInput placeholder="Search client or number" aria-label="Search payments" /></InputGroup><Button variant="outline" className={H}><Icon name="download" size="sm" />Export</Button></span></CardHeader>
      <Table className="tw:max-md:hidden"><TableHeader><TableRow className="tw:border-y tw:bg-[var(--zella-alt)] tw:hover:bg-[var(--zella-alt)]"><TableHead className="tw:w-0 tw:ps-6"><Checkbox aria-label="Select all" /></TableHead>{["Client", "Number", "Type", "Due", "Status", "Amount"].map((h, i) => <TableHead key={h} className={cn(HEAD, i === 5 && "tw:text-end")}>{h}</TableHead>)}<TableHead><span className="tw:sr-only">Actions</span></TableHead></TableRow></TableHeader>
        <TableBody>{CHARGES.map(([n, who, what, kind, due, st, a], i) => <TableRow key={n}><TableCell className="tw:ps-6"><Checkbox aria-label={`Select ${n}`} /></TableCell><TableCell className="tw:py-3"><span className="tw:flex tw:items-center tw:gap-3"><Face n={who} i={i} /><span><span className="tw:block tw:font-medium">{who}</span><span className={cn(NOTE, "tw:block tw:pt-0.5")}>{what}</span></span></span></TableCell><TableCell className={MUTED}>{n}</TableCell><TableCell>{kind}</TableCell><TableCell>{due ?? dash}</TableCell><TableCell><Pill t={S[st]}>{st}</Pill></TableCell><TableCell className="tw:text-end tw:font-medium tw:tabular-nums" style={st === "Overdue" ? { color: FILL.danger } : st === "Paid" ? { color: FILL.success } : undefined}>{a}</TableCell><TableCell className="tw:w-0 tw:pe-4"><Button variant="ghost" size="icon" className="tw:size-11" aria-label={`Actions for ${n}`}><Icon name="more_horiz" size="sm" /></Button></TableCell></TableRow>)}</TableBody></Table>
      <ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:px-6 tw:md:hidden">{CHARGES.map(([n, who, what, , , st, a], i) => <li key={n} className="tw:flex tw:items-center tw:gap-3 tw:py-3 tw:text-sm"><Face n={who} i={i} /><span className="tw:min-w-0 tw:flex-1"><span className="tw:block tw:font-medium">{who}</span><span className={cn(NOTE, "tw:block tw:pt-0.5")}>{what}</span></span><span className="tw:flex tw:flex-col tw:items-end tw:gap-1.5 tw:tabular-nums"><span className="tw:font-medium">{a}</span><Pill t={S[st]}>{st}</Pill></span></li>)}</ul>
      <div className={cn("tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3 tw:px-6 tw:pt-3 tw:text-sm", MUTED)}><span>1 to 7 of 38</span><span className="tw:flex tw:gap-2"><Button variant="outline" className={H} disabled>Previous</Button><Button variant="outline" className={H}>Next</Button></span></div>
    </Card>
  </Frame>
);
const One = () => (
  <Panel title="Invoice INV-121" sub="Leo Example, due December 30" foot={<><Button variant="outline" className={H}>Close</Button><Button className={H}>Record payment</Button></>}>
    <div><p className={BIG}>$440 <span className={cn("tw:text-sm tw:font-normal tw:tracking-normal", MUTED)}>left of $640</span></p><div className="tw:pt-4"><Line v={31} t="success" /></div></div>
    <dl className="tw:m-0 tw:flex tw:flex-col tw:gap-3 tw:text-sm">{[["For", "Bridal party, 4 people"], ["Added by", "Maya Example, Dec 16"]].map(([l, v]) => <div key={l} className="tw:flex tw:justify-between"><dt className={MUTED}>{l}</dt><dd className="tw:m-0">{v}</dd></div>)}</dl>
    <div className="tw:border-t tw:border-border tw:pt-5"><h3 className="tw:m-0 tw:pb-3 tw:text-sm tw:font-semibold">Payments</h3><div className="tw:flex tw:items-center tw:gap-3 tw:text-sm"><Dot icon="payments" tint="success" /><span className="tw:flex-1">Card terminal<span className={cn(NOTE, "tw:block tw:pt-0.5")}>Dec 16, recorded by Maya</span></span><span className="tw:tabular-nums">$200.00</span></div></div>
    <div className="tw:flex tw:flex-col tw:gap-4 tw:border-t tw:border-border tw:pt-5 tw:[&_[data-slot=native-select-wrapper]]:w-full"><h3 className="tw:m-0 tw:text-sm tw:font-semibold">New payment</h3><div className="tw:grid tw:grid-cols-2 tw:gap-3"><div className="tw:flex tw:flex-col tw:gap-2"><Label htmlFor="bp-a">Amount</Label><Input id="bp-a" className={H} defaultValue="440.00" /></div><div className="tw:flex tw:flex-col tw:gap-2"><Label htmlFor="bp-h">Paid by</Label><NativeSelect id="bp-h" className="tw:h-11 tw:w-full"><NativeSelectOption>Cash</NativeSelectOption><NativeSelectOption>Card terminal</NativeSelectOption></NativeSelect></div></div></div>
  </Panel>
);

export const BILLING_PAGE = { "billing-plan": () => <PlanPage />, "billing-failed": () => <PlanPage failed />, "billing-buy": () => <PlanPage panel={<Buy />} />, "billing-customers": () => <CustomersPage />, "billing-invoice": () => <CustomersPage panel={<One />} /> };
