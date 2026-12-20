// Mock up only (owner, 20 Dec 2026: "go ahead" on Plans and offers). The owner's four answers of 20 Dec 2026: one
// combined page "Plans and offers"; the old shared plans section goes (plans come only from the published price list);
// approvals get their own tab with a count; offers have three tabs (Offers, Automation, Reports), monitoring folds into
// Automation. Real data from production (read only, 20 Dec 2026): price list v11 (published 9 Dec 2026), its four plans,
// allowances, 40 add ons, overage prices and the discount rules. Production has no business plans, offers or requests
// yet, so the empty states are what an admin sees today; rows marked "Example" only show the filled layout.
//   /dev/mockups/plans-overview        Overview: numbers, the four plans, how discounts work, approvers
//   /dev/mockups/plans-businesses      Businesses: every business's plan (today empty, then examples)
//   /dev/mockups/plans-price           Price list v11: plans, add ons, packs, overage; owner edits as a draft
//   /dev/mockups/plans-approvals       Approvals: a discount and a Custom price waiting
//   /dev/mockups/offers                Offers: empty today, then examples, New offer
//   /dev/mockups/offers-new            New offer form
//   /dev/mockups/offers-automation     Automation: rules and their runs
//   /dev/mockups/offers-reports        Reports
import { useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Checkbox } from "@/components/ui/checkbox";
import { Input } from "@/components/ui/input";
import { InputGroup, InputGroupAddon, InputGroupInput } from "@/components/ui/input-group";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group";
import { Switch } from "@/components/ui/switch";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Textarea } from "@/components/ui/textarea";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";

const H2 = ({ children }) => <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">{children}</h2></CardTitle>;
const TAP = "tw:min-h-[var(--zella-tap-min)]";
const usd = (c) => (c == null ? "None" : `$${(c / 100).toLocaleString("en-US", { minimumFractionDigits: c % 100 ? 2 : 0 })}`);
const num = (v) => (v == null ? "Unlimited" : v.toLocaleString("en-US"));

// price list v11 (pricing_plans, pricing_plan_limits; production)
const PLANS = [
  { code: "core", name: "Core", monthly: 23900, yearly: 239000, setup: 19900, minutes: 200, texts: 400, emails: 1000, users: 2, locations: 1, numbers: 1, calls: 2, voices: 2, contacts: 1000, runs: 1000, keep: null },
  { code: "nova", name: "Nova", monthly: 49900, yearly: 499000, setup: 34900, minutes: 600, texts: 800, emails: 2500, users: 5, locations: 1, numbers: 1, calls: 5, voices: 6, contacts: 10000, runs: 2500, keep: 30 },
  { code: "apex", name: "Apex", monthly: 109900, yearly: 1099000, setup: 79900, minutes: 1750, texts: 1750, emails: 5000, users: null, locations: 3, numbers: 3, calls: 10, voices: 12, contacts: 50000, runs: 6000, keep: 90 },
  { code: "custom", name: "Custom", perBusiness: true, monthly: 249900, yearly: null, setup: 199900, minutes: 4000, texts: 3500, emails: 10000, users: null, locations: 5, numbers: 5, calls: 20, voices: 12, contacts: 100000, runs: null, keep: 365 },
];
const ROWS = [
  ["Minutes a month", "minutes"], ["Texts a month", "texts"], ["Emails a month", "emails"], ["Team members", "users"],
  ["Locations", "locations"], ["Phone numbers", "numbers"], ["Calls at the same time", "calls"], ["AI voices", "voices"],
  ["CRM contacts", "contacts"], ["Automation runs a month", "runs"], ["Recordings kept (days)", "keep"],
];
const ADDONS = {
  service: [["Call recordings and transcripts", 1900, true], ["Call intelligence", 2500, true], ["Website and Google leads", 1900, true],
    ["Facebook and Instagram leads", 3900, true], ["Extra phone number", 1500, true], ["Extra user", 1500, true], ["Extra location", 3900, false],
    ["Custom brand voice", 3900, false], ["Extra call line", 2500, false], ["Detailed reports", 2900, false], ["Keep your existing number", 0, false]],
  automation: [["Follow up Plus pack (6 automations)", 1900, true], ["Win back and recall pack (7 automations)", 2900, true],
    ["Membership and package pack (6 automations)", 1900, false], ["Extra industry pack", 1900, false], ["Single automation", 700, false], ["Extra custom workflow", 4900, false]],
  pack: [["100 minutes", 3000], ["250 minutes", 7000], ["500 minutes", 13000], ["1,000 minutes", 25000], ["500 texts", 1800], ["1,000 texts", 3400],
    ["2,500 texts", 8000], ["5,000 texts", 15000], ["10,000 emails", 1000], ["25,000 emails", 2200], ["50,000 emails", 4000], ["1,000 automation runs", 3500]],
};

const TABS = [["overview", "Overview"], ["businesses", "Businesses"], ["price", "Price list"], ["approvals", "Approvals"],
  ["offers", "Offers"], ["automation", "Automation"], ["reports", "Reports"]];

function Frame({ tab, waiting = 0, children, action }) {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <div className="tw:flex tw:flex-wrap tw:items-end tw:justify-between tw:gap-3">
        <div>
          <h1 className="tw:m-0 tw:text-2xl tw:font-semibold">Plans and offers</h1>
          <p className="tw:m-0 tw:mt-1 tw:text-muted-foreground">Price list v11, published Dec 9, 2026. Payments are on. Updated 2:14 PM.</p>
        </div>
        <div className="tw:flex tw:flex-wrap tw:gap-2">
          <Button variant="outline" className={TAP}><Icon name="refresh" size="sm" /> Refresh</Button>
          {action}
        </div>
      </div>
      <nav aria-label="Plans and offers" className="tw:flex tw:gap-1 tw:overflow-x-auto tw:border-b tw:border-border">
        {TABS.map(([k, t]) => (
          <a key={k} href={`#${k}`} aria-current={tab === k ? "page" : undefined}
            className={`tw:inline-flex ${TAP} tw:items-center tw:gap-1.5 tw:whitespace-nowrap tw:border-b-2 tw:px-3 tw:text-sm tw:no-underline ${tab === k ? "tw:border-[var(--zella-coral)] tw:font-semibold tw:text-foreground" : "tw:border-transparent tw:text-muted-foreground"}`}>
            {t}{k === "approvals" && waiting > 0 && <StatusBadge tone="warning">{String(waiting)}</StatusBadge>}
          </a>
        ))}
      </nav>
      {children}
    </div>
  );
}

function Stat({ label, value, note }) {
  return (
    <Card className="tw:gap-1 tw:py-4">
      <CardContent className="tw:px-4">
        <div className="tw:text-sm tw:text-muted-foreground">{label}</div>
        <div className="tw:text-2xl tw:font-semibold">{value}</div>
        {note && <div className="tw:text-xs tw:text-muted-foreground">{note}</div>}
      </CardContent>
    </Card>
  );
}

function EmptyCard({ icon, title, text, children }) {
  return (
    <Card><CardContent className="tw:flex tw:flex-col tw:items-center tw:gap-2 tw:py-10 tw:text-center">
      <Icon name={icon} />
      <div className="tw:font-semibold">{title}</div>
      <p className="tw:m-0 tw:max-w-md tw:text-sm tw:text-muted-foreground">{text}</p>
      {children}
    </CardContent></Card>
  );
}

// ---------- Overview ----------
export function KitPlansOverview() {
  return (
    <Frame tab="overview" action={<Button className={TAP}><Icon name="edit" size="sm" /> Edit price list</Button>}>
      <div className="tw:grid tw:grid-cols-2 tw:gap-3 tw:lg:grid-cols-4">
        <Stat label="Businesses on a plan" value="0" note="No business has picked a plan yet" />
        <Stat label="Waiting for approval" value="0" note="Discounts and Custom prices" />
        <Stat label="Offers running" value="0" note="No offers made yet" />
        <Stat label="Plan income a month" value="$0" note="From plans in use, before discounts" />
      </div>
      <div className="tw:grid tw:gap-3 tw:md:grid-cols-2 tw:xl:grid-cols-4">
        {PLANS.map((p) => (
          <Card key={p.code} className="tw:gap-3">
            <CardHeader>
              <H2>{p.name}</H2>
              <CardDescription>{p.perBusiness ? "Priced per business, from" : "0 businesses"}</CardDescription>
              <CardAction><Button variant="ghost" size="sm" className={TAP}>See plan</Button></CardAction>
            </CardHeader>
            <CardContent className="tw:flex tw:flex-col tw:gap-2">
              <div><span className="tw:text-2xl tw:font-semibold">{usd(p.monthly)}</span> <span className="tw:text-muted-foreground">a month</span></div>
              <div className="tw:text-sm tw:text-muted-foreground">{p.yearly ? `${usd(p.yearly)} a year` : "No yearly price"}. Setup {usd(p.setup)}.</div>
              <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-1 tw:p-0 tw:text-sm">
                <li>{num(p.minutes)} minutes, {num(p.texts)} texts</li>
                <li>{p.users == null ? "Unlimited team members" : `${p.users} team members`}</li>
                <li>{p.locations} {p.locations === 1 ? "location" : "locations"}, {p.numbers} {p.numbers === 1 ? "phone number" : "phone numbers"}</li>
              </ul>
            </CardContent>
          </Card>
        ))}
      </div>
      <div className="tw:grid tw:gap-3 tw:lg:grid-cols-2">
        <Card>
          <CardHeader><H2>How discounts work</H2><CardDescription>Set in the database. Only a Zella Voice owner changes these.</CardDescription></CardHeader>
          <CardContent>
            <ul className="tw:m-0 tw:flex tw:flex-col tw:gap-2 tw:pl-5 tw:text-sm">
              <li>Every discount waits for an approver. Nobody approves their own request.</li>
              <li>A request not decided in 14 days runs out.</li>
              <li>One plan discount per business at a time. No discount lasts forever.</li>
              <li>Yearly plans already include their saving, so offers on them are refused.</li>
              <li>An offer is not combined with a setup fee discount.</li>
              <li>Each admin can ask for up to 10 discounts a day.</li>
            </ul>
          </CardContent>
        </Card>
        <Card>
          <CardHeader><H2>Who can approve</H2><CardDescription>Approvers decide discounts and Custom prices.</CardDescription>
            <CardAction><Button variant="outline" size="sm" className={TAP}><Icon name="add" size="sm" /> Make approver</Button></CardAction></CardHeader>
          <CardContent>
            <Table>
              <TableHeader><TableRow><TableHead>Admin</TableHead><TableHead>Approves</TableHead><TableHead className="tw:text-right"> </TableHead></TableRow></TableHeader>
              <TableBody>
                <TableRow><TableCell>Zella Voice owner</TableCell><TableCell><StatusBadge tone="success">Always</StatusBadge></TableCell><TableCell /></TableRow>
                <TableRow><TableCell>Example Admin</TableCell><TableCell><StatusBadge tone="info">Approver</StatusBadge></TableCell>
                  <TableCell className="tw:text-right"><Button variant="ghost" size="sm" className={TAP}>Remove</Button></TableCell></TableRow>
              </TableBody>
            </Table>
          </CardContent>
        </Card>
      </div>
      <Card>
        <CardHeader><H2>Payment records</H2><CardDescription>Invoices, refunds and disputes from Stripe. A refund asked for in the last 24 hours can be approved or declined with a reason.</CardDescription>
          <CardAction><Button variant="outline" size="sm" className={TAP}>Open records</Button></CardAction></CardHeader>
      </Card>
    </Frame>
  );
}

// ---------- Businesses ----------
const BIZ = [
  ["Example Pipe Pros", "Plumbing", "Nova", "Monthly", "Active", "Jan 9, 2027", "412 of 600"],
  ["Example Glow Salon", "Beauty & Salon", "Core", "Yearly", "Active", "Dec 2, 2027", "140 of 200"],
  ["Example Cool Air", "HVAC", "Apex", "Monthly", "Past due", "Dec 28, 2026", "1,690 of 1,750"],
  ["Example Fit Studio", "Fitness", "Custom", "Monthly", "Waiting for approval", "None", "None"],
];
const BIZ_TONE = { Active: "success", "Past due": "danger", "Waiting for approval": "warning" };
export function KitPlansBusinesses() {
  const [view, setView] = useState("today");
  return (
    <Frame tab="businesses">
      <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2">
        <InputGroup className="tw:w-64">
          <InputGroupAddon><Icon name="search" size="sm" /></InputGroupAddon>
          <InputGroupInput aria-label="Search businesses" placeholder="Search businesses" />
        </InputGroup>
        <div role="group" aria-label="Mock up" className="tw:flex tw:gap-2">
          {[["today", "Today (empty)"], ["filled", "Filled (examples)"]].map(([k, t]) => (
            <Button key={k} variant={view === k ? "secondary" : "ghost"} size="sm" aria-pressed={view === k} onClick={() => setView(k)}>{t}</Button>))}
        </div>
      </div>
      <div role="group" aria-label="Show" className="tw:flex tw:flex-wrap tw:gap-2">
        {["All", "Active", "Past due", "Waiting for approval", "Cancelled"].map((t, i) => (
          <Button key={t} variant={i === 0 ? "secondary" : "ghost"} size="sm" className={TAP}>{t} <span className="tw:text-xs tw:text-muted-foreground">{view === "today" ? 0 : [4, 2, 1, 1, 0][i]}</span></Button>))}
      </div>
      {view === "today" ? (
        <EmptyCard icon="receipt_long" title="No business has a plan yet" text="A business gets a plan when it is set up and its owner pays. It will show here with its allowances and this month's use." />
      ) : (
        <Card className="tw:py-0"><CardContent className="tw:px-0">
          <Table>
            <TableHeader><TableRow><TableHead>Business</TableHead><TableHead>Plan</TableHead><TableHead>Status</TableHead><TableHead>Renews</TableHead><TableHead>Minutes used</TableHead></TableRow></TableHeader>
            <TableBody>{BIZ.map((b) => (
              <TableRow key={b[0]} className="tw:cursor-pointer">
                <TableCell><div className="tw:font-medium">{b[0]}</div><div className="tw:text-xs tw:text-muted-foreground">{b[1]}</div></TableCell>
                <TableCell>{b[2]} <span className="tw:text-xs tw:text-muted-foreground">{b[3]}</span></TableCell>
                <TableCell><StatusBadge tone={BIZ_TONE[b[4]]}>{b[4]}</StatusBadge></TableCell>
                <TableCell>{b[5]}</TableCell><TableCell>{b[6]}</TableCell>
              </TableRow>))}</TableBody>
          </Table>
          <div className="tw:flex tw:items-center tw:justify-between tw:border-t tw:border-border tw:p-3 tw:text-sm tw:text-muted-foreground">
            <span>1 to 4 of 4. Example rows.</span><span className="tw:flex tw:gap-2"><Button variant="outline" size="sm" disabled>Previous</Button><Button variant="outline" size="sm" disabled>Next</Button></span>
          </div>
        </CardContent></Card>
      )}
    </Frame>
  );
}

// ---------- Price list ----------
export function KitPlansPrice() {
  const [part, setPart] = useState("plans");
  return (
    <Frame tab="price" action={<Button className={TAP}><Icon name="edit" size="sm" /> Edit price list</Button>}>
      <Alert><Icon name="info" size="sm" /><AlertTitle>Version 11 is live</AlertTitle>
        <AlertDescription>Editing makes a draft. Nothing changes for businesses until a Zella Voice owner publishes it. Businesses keep their price for 12 months after a change.</AlertDescription></Alert>
      <div role="group" aria-label="Part of the price list" className="tw:flex tw:flex-wrap tw:gap-2">
        {[["plans", "Plans and allowances"], ["service", "Add ons"], ["automation", "Automation packs"], ["pack", "Usage packs"], ["overage", "Over the allowance"], ["history", "Versions"]].map(([k, t]) => (
          <Button key={k} variant={part === k ? "secondary" : "ghost"} size="sm" className={TAP} aria-pressed={part === k} onClick={() => setPart(k)}>{t}</Button>))}
      </div>
      {part === "plans" && (
        <Card className="tw:py-0"><CardContent className="tw:overflow-x-auto tw:px-0">
          <Table>
            <TableHeader><TableRow><TableHead> </TableHead>{PLANS.map((p) => <TableHead key={p.code} className="tw:text-right">{p.name}</TableHead>)}</TableRow></TableHeader>
            <TableBody>
              <TableRow><TableCell className="tw:font-medium">Monthly</TableCell>{PLANS.map((p) => <TableCell key={p.code} className="tw:text-right">{usd(p.monthly)}{p.perBusiness ? " from" : ""}</TableCell>)}</TableRow>
              <TableRow><TableCell className="tw:font-medium">Yearly</TableCell>{PLANS.map((p) => <TableCell key={p.code} className="tw:text-right">{usd(p.yearly)}</TableCell>)}</TableRow>
              <TableRow><TableCell className="tw:font-medium">Setup fee</TableCell>{PLANS.map((p) => <TableCell key={p.code} className="tw:text-right">{usd(p.setup)}</TableCell>)}</TableRow>
              {ROWS.map(([t, k]) => (
                <TableRow key={k}><TableCell>{t}</TableCell>{PLANS.map((p) => <TableCell key={p.code} className="tw:text-right">{p[k] == null ? (k === "keep" ? "Not included" : "Unlimited") : num(p[k])}</TableCell>)}</TableRow>))}
            </TableBody>
          </Table>
        </CardContent></Card>
      )}
      {(part === "service" || part === "automation" || part === "pack") && (
        <Card className="tw:py-0"><CardContent className="tw:px-0">
          <Table>
            <TableHeader><TableRow><TableHead>Name</TableHead><TableHead className="tw:text-right">Price</TableHead></TableRow></TableHeader>
            <TableBody>{ADDONS[part].map(([n, c, pop]) => (
              <TableRow key={n}><TableCell>{n} {pop && <StatusBadge tone="info">Popular</StatusBadge>}</TableCell>
                <TableCell className="tw:text-right">{c === 0 ? "Free" : `${usd(c)}${part === "pack" ? " each" : " a month"}`}</TableCell></TableRow>))}</TableBody>
          </Table>
          <div className="tw:border-t tw:border-border tw:p-3 tw:text-sm tw:text-muted-foreground">{part === "service" ? "11 of 22 add ons shown." : part === "pack" ? "Packs last for the month they are bought." : "6 automation add ons."}</div>
        </CardContent></Card>
      )}
      {part === "overage" && (
        <Card><CardHeader><H2>Over the allowance</H2><CardDescription>What a business pays when it uses more than its plan includes and has no pack left.</CardDescription></CardHeader>
          <CardContent><Table>
            <TableHeader><TableRow><TableHead> </TableHead><TableHead className="tw:text-right">Core, Nova, Apex</TableHead><TableHead className="tw:text-right">Custom</TableHead></TableRow></TableHeader>
            <TableBody>
              <TableRow><TableCell>A minute</TableCell><TableCell className="tw:text-right">$0.40</TableCell><TableCell className="tw:text-right">$0.30</TableCell></TableRow>
              <TableRow><TableCell>A text</TableCell><TableCell className="tw:text-right">$0.05</TableCell><TableCell className="tw:text-right">Set per business</TableCell></TableRow>
              <TableRow><TableCell>An email</TableCell><TableCell className="tw:text-right">$0.003</TableCell><TableCell className="tw:text-right">Set per business</TableCell></TableRow>
            </TableBody></Table></CardContent></Card>
      )}
      {part === "history" && (
        <Card><CardHeader><H2>Versions</H2><CardDescription>Every published price list. An owner can bring an old one back as a new draft.</CardDescription></CardHeader>
          <CardContent><Table>
            <TableHeader><TableRow><TableHead>Version</TableHead><TableHead>Status</TableHead><TableHead>Published</TableHead><TableHead className="tw:text-right"> </TableHead></TableRow></TableHeader>
            <TableBody><TableRow><TableCell>v11</TableCell><TableCell><StatusBadge tone="success">Live</StatusBadge></TableCell><TableCell>Dec 9, 2026</TableCell><TableCell className="tw:text-right"><Button variant="ghost" size="sm" className={TAP}>See changes</Button></TableCell></TableRow></TableBody>
          </Table></CardContent></Card>
      )}
    </Frame>
  );
}

// ---------- Approvals ----------
export function KitPlansApprovals() {
  const [decide, setDecide] = useState(null);
  return (
    <Frame tab="approvals" waiting={2}>
      <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Production has nothing waiting today. These two are examples.</p>
      {[
        { id: "d", kind: "Discount", biz: "Example Pipe Pros", plan: "Nova monthly", ask: "15% off for 3 months", money: "$499 becomes $424.15 a month. $224.55 less over 3 months.", by: "Example Admin", when: "Dec 19, 2026, 4:02 PM", ends: "Runs out Jan 2, 2027", why: "Moving from another provider; asked to match their first quarter price." },
        { id: "c", kind: "Custom price", biz: "Example Fit Studio", plan: "Custom", ask: "$2,899 a month, setup $1,999", money: "4 locations, 6,000 minutes, 5,000 texts. Above the $2,499 starting price.", by: "Example Admin", when: "Dec 20, 2026, 9:15 AM", ends: "Runs out Jan 3, 2027", why: "Four studios; owner wants one plan for all of them." },
      ].map((r) => (
        <Card key={r.id}>
          <CardHeader>
            <H2>{r.biz}</H2>
            <CardDescription>{r.kind} on {r.plan}. Asked by {r.by}, {r.when}. {r.ends}.</CardDescription>
            <CardAction><StatusBadge tone="warning">Waiting</StatusBadge></CardAction>
          </CardHeader>
          <CardContent className="tw:flex tw:flex-col tw:gap-3">
            <div className="tw:text-lg tw:font-semibold">{r.ask}</div>
            <div className="tw:text-sm">{r.money}</div>
            <div className="tw:rounded-[var(--zella-radius-control)] tw:bg-muted tw:p-3 tw:text-sm"><span className="tw:font-medium">Reason given: </span>{r.why}</div>
            {decide === r.id ? (
              <div className="tw:flex tw:flex-col tw:gap-2">
                <Label htmlFor={`why-${r.id}`}>Your reason (shown in the activity log)</Label>
                <Textarea id={`why-${r.id}`} placeholder="At least 5 characters" />
                <div className="tw:flex tw:flex-wrap tw:gap-2"><Button className={TAP}>Approve</Button><Button variant="outline" className={TAP}>Decline</Button><Button variant="ghost" className={TAP} onClick={() => setDecide(null)}>Cancel</Button></div>
              </div>
            ) : (
              <div><Button className={TAP} onClick={() => setDecide(r.id)}>Decide</Button></div>
            )}
          </CardContent>
        </Card>
      ))}
    </Frame>
  );
}

// ---------- Offers ----------
const OFFERS = [
  ["Example Spring Start", "SPRING25", "25% off for 2 months", "Running", "Mar 1 to Apr 30, 2027", "12 of 100"],
  ["Example Win back", "COMEBACK", "$50 off the first month", "Scheduled", "From Jan 15, 2027", "0 of 50"],
  ["Example Holiday", "HOLIDAY20", "20% off for 1 month", "Waiting for approval", "Dec 26 to Dec 31, 2026", "0"],
  ["Example Launch week", "LAUNCH10", "10% off for 3 months", "Ended", "Nov 1 to Nov 7, 2026", "8 of 25"],
];
const OFFER_TONE = { Running: "success", Scheduled: "info", "Waiting for approval": "warning", Ended: "neutral", Paused: "warning" };
export function KitOffers() {
  const [view, setView] = useState("today");
  return (
    <Frame tab="offers" action={<Button className={TAP}><Icon name="add" size="sm" /> New offer</Button>}>
      <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2">
        <div role="group" aria-label="Show" className="tw:flex tw:flex-wrap tw:gap-2">
          {["All", "Running", "Scheduled", "Waiting for approval", "Paused", "Ended"].map((t, i) => (
            <Button key={t} variant={i === 0 ? "secondary" : "ghost"} size="sm" className={TAP}>{t} <span className="tw:text-xs tw:text-muted-foreground">{view === "today" ? 0 : [4, 1, 1, 1, 0, 1][i]}</span></Button>))}
        </div>
        <div role="group" aria-label="Mock up" className="tw:flex tw:gap-2">
          {[["today", "Today (empty)"], ["filled", "Filled (examples)"]].map(([k, t]) => (
            <Button key={k} variant={view === k ? "secondary" : "ghost"} size="sm" aria-pressed={view === k} onClick={() => setView(k)}>{t}</Button>))}
        </div>
      </div>
      {view === "today" ? (
        <EmptyCard icon="sell" title="No offers yet" text="An offer gives businesses money off their plan, with a code or applied by an admin. Every offer is approved before it runs.">
          <Button className={TAP}><Icon name="add" size="sm" /> New offer</Button>
        </EmptyCard>
      ) : (
        <div className="tw:grid tw:gap-3 tw:md:grid-cols-2">
          {OFFERS.map((o) => (
            <Card key={o[0]} className="tw:gap-3">
              <CardHeader><H2>{o[0]}</H2><CardDescription>{o[4]}</CardDescription><CardAction><StatusBadge tone={OFFER_TONE[o[3]]}>{o[3]}</StatusBadge></CardAction></CardHeader>
              <CardContent className="tw:flex tw:flex-col tw:gap-2">
                <div className="tw:text-lg tw:font-semibold">{o[2]}</div>
                <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:text-sm">
                  <code className="tw:rounded tw:bg-muted tw:px-2 tw:py-1">{o[1]}</code>
                  <Button variant="ghost" size="sm" className={TAP}><Icon name="content_copy" size="sm" /> Copy</Button>
                  <span className="tw:text-muted-foreground">Used {o[5]}</span>
                </div>
              </CardContent>
            </Card>))}
        </div>
      )}
    </Frame>
  );
}

export function KitOfferNew() {
  return (
    <Frame tab="offers">
      <Card className="tw:max-w-[720px]">
        <CardHeader><H2>New offer</H2><CardDescription>Saved as a draft. It runs only after an approver says yes.</CardDescription></CardHeader>
        <CardContent className="tw:flex tw:flex-col tw:gap-4">
          <div className="tw:grid tw:gap-2"><Label htmlFor="o-name">Name</Label><Input id="o-name" defaultValue="Spring Start" /></div>
          <div className="tw:grid tw:gap-2"><Label>Money off</Label>
            <RadioGroup defaultValue="percent" className="tw:flex tw:flex-wrap tw:gap-4">
              <Label className={`${TAP} tw:flex tw:items-center tw:gap-2 tw:font-normal`}><RadioGroupItem value="percent" /> A percent</Label>
              <Label className={`${TAP} tw:flex tw:items-center tw:gap-2 tw:font-normal`}><RadioGroupItem value="amount" /> A dollar amount</Label>
            </RadioGroup></div>
          <div className="tw:grid tw:gap-4 tw:sm:grid-cols-2">
            <div className="tw:grid tw:gap-2"><Label htmlFor="o-pct">Percent off</Label><Input id="o-pct" defaultValue="25" inputMode="numeric" /></div>
            <div className="tw:grid tw:gap-2"><Label htmlFor="o-len">For how long</Label>
              <NativeSelect id="o-len" defaultValue="2"><NativeSelectOption value="1">1 month</NativeSelectOption><NativeSelectOption value="2">2 months</NativeSelectOption><NativeSelectOption value="3">3 months</NativeSelectOption><NativeSelectOption value="6">6 months</NativeSelectOption></NativeSelect></div>
            <div className="tw:grid tw:gap-2"><Label htmlFor="o-start">Starts</Label><Input id="o-start" defaultValue="Mar 1, 2027, 12:00 AM" /></div>
            <div className="tw:grid tw:gap-2"><Label htmlFor="o-end">Ends</Label><Input id="o-end" defaultValue="Apr 30, 2027, 11:59 PM" /></div>
            <div className="tw:grid tw:gap-2"><Label htmlFor="o-code">Code</Label>
              <div className="tw:flex tw:gap-2"><Input id="o-code" defaultValue="SPRING25" /><Button variant="outline" className={TAP}>Check</Button></div>
              <span className="tw:text-xs tw:text-[var(--zella-success)]">SPRING25 is free to use.</span></div>
            <div className="tw:grid tw:gap-2"><Label htmlFor="o-max">Most times it can be used</Label><Input id="o-max" defaultValue="100" inputMode="numeric" /></div>
          </div>
          <div className="tw:grid tw:gap-2"><Label>Which plans</Label>
            <div className="tw:flex tw:flex-wrap tw:gap-4">{["Core", "Nova", "Apex"].map((p) => (
              <Label key={p} className={`${TAP} tw:flex tw:items-center tw:gap-2 tw:font-normal`}><Checkbox defaultChecked /> {p} monthly</Label>))}</div>
            <span className="tw:text-xs tw:text-muted-foreground">Yearly plans and Custom are left out: yearly already includes its saving, Custom is priced per business.</span></div>
          <Alert><Icon name="info" size="sm" /><AlertTitle>What a business saves</AlertTitle>
            <AlertDescription>Core $119.50, Nova $249.50, Apex $549.50 over 2 months. Up to 100 businesses: at most $54,950 off.</AlertDescription></Alert>
          <div className="tw:grid tw:gap-2"><Label htmlFor="o-note">Note for the approver</Label><Textarea id="o-note" placeholder="Why this offer, who it is for" /></div>
          <div className="tw:flex tw:flex-wrap tw:gap-2"><Button className={TAP}>Save and send for approval</Button><Button variant="outline" className={TAP}>Save draft</Button><Button variant="ghost" className={TAP}>Cancel</Button></div>
        </CardContent>
      </Card>
    </Frame>
  );
}

// ---------- Automation ----------
export function KitOffersAutomation() {
  // the 13 rules in offer_rules (production); none has run yet (offer_job_runs is empty)
  const RULES = [
    ["Start offers on time", "A scheduled offer starts at its start time.", true],
    ["End offers on time", "An offer ends at its end time or when it is used up.", true],
    ["Every offer needs approval", "Every offer waits for an approver before it can go live, whatever its size. This rule is fixed.", "fixed"],
    ["Release unpaid claims", "A claim that isn't paid within 14 days is released, so it stops counting toward limits.", true],
    ["Warn before an offer ends", "Tells the owner 3 days before.", true],
    ["Warn when an offer is nearly used up", "At 80% of its uses.", true],
    ["Unusual claims", "Alerts Zella Voice admins when an offer gets more than 20 claims in one hour.", true],
    ["Report when an offer ends", "Sends what it brought in.", true],
    ["Unfinished checkout reminder", "One reminder 24 hours after a business stops at payment.", false],
    ["Intro price renewal", "Tells a business before its intro price ends.", false],
    ["Referral offer", "Money off for a business that brings another one.", false],
    ["Win back", "One offer to a business inactive for 60 days.", false],
    ["Offer emails", "Emails an offer to the businesses it is for.", false],
  ];
  return (
    <Frame tab="automation">
      <Alert><Icon name="info" size="sm" /><AlertTitle>None of these has run yet</AlertTitle>
        <AlertDescription>There are no offers, so there has been nothing to do. Turning a rule on or off asks for a reason.</AlertDescription></Alert>
      <Card className="tw:py-0"><CardContent className="tw:px-0">
        <Table>
          <TableHeader><TableRow><TableHead>Rule</TableHead><TableHead>Last run</TableHead><TableHead className="tw:text-right">On</TableHead></TableRow></TableHeader>
          <TableBody>{RULES.map(([n, d, on]) => (
            <TableRow key={n}>
              <TableCell className="tw:whitespace-normal"><div className="tw:font-medium">{n}</div><div className="tw:text-xs tw:text-muted-foreground">{d}</div></TableCell>
              <TableCell className="tw:text-sm tw:text-muted-foreground">Never</TableCell>
              <TableCell className="tw:text-right">{on === "fixed" ? <StatusBadge tone="success">Always on</StatusBadge> : <Switch aria-label={`${n} on`} defaultChecked={on} />}</TableCell>
            </TableRow>))}</TableBody>
        </Table>
      </CardContent></Card>
      <Card>
        <CardHeader><H2>Runs that need a look</H2><CardDescription>A run that failed is tried again on its own up to 3 times. You can also try it now.</CardDescription></CardHeader>
        <CardContent><p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Nothing failed. Every run in the last 7 days finished.</p></CardContent>
      </Card>
    </Frame>
  );
}

// ---------- Reports ----------
export function KitOffersReports() {
  return (
    <Frame tab="reports">
      <div className="tw:flex tw:flex-wrap tw:items-end tw:gap-2">
        <div className="tw:grid tw:gap-1"><Label htmlFor="r-from">From</Label><Input id="r-from" defaultValue="Nov 20, 2026" className="tw:w-40" /></div>
        <div className="tw:grid tw:gap-1"><Label htmlFor="r-to">To</Label><Input id="r-to" defaultValue="Dec 20, 2026" className="tw:w-40" /></div>
        <Button variant="outline" className={TAP}><Icon name="download" size="sm" /> Download CSV</Button>
      </div>
      <div className="tw:grid tw:grid-cols-2 tw:gap-3 tw:lg:grid-cols-4">
        <Stat label="Offers used" value="0" /><Stat label="Money off given" value="$0" />
        <Stat label="Discounts approved" value="0" /><Stat label="Discounts declined" value="0" />
      </div>
      <EmptyCard icon="bar_chart" title="Nothing to report for these dates" text="Once offers are used or discounts approved, each one shows here with the business, the plan and the money off." />
    </Frame>
  );
}
