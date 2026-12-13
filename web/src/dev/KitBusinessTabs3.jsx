// Mock-ups only: the business page's Billing and Support sections before and after go live, in the kit's layouts
// (Billing: the kit's Payment dashboard; Support: a ticket list). Static example data and EXAMPLE amounts only: prices
// and plans are set by the owner (BIZ-7, BIL-1); every field is one the real tabs already read
// (zella_admin_business_billing, zella_billing_overview, zella_admin_billing_next_bill, zella_admin_billing_payments,
// zella_admin_disputes, zella_admin_billing_timeline; business_detail tickets).
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader } from "@/components/ui/card";
import { Progress } from "@/components/ui/progress";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { KitBusinessProfile } from "./KitBusinessProfile.jsx";
import { H2 } from "./KitBusinessTabs2.jsx";

function Band({ icon, tone, title, text, action }) {
  return (
    <Card className="tw:flex-row tw:flex-wrap tw:items-center tw:gap-3 tw:px-6 tw:py-4">
      <span className={`tw:flex tw:size-10 tw:items-center tw:justify-center tw:rounded-full ${tone === "success" ? "tw:bg-[var(--zella-success-bg)] tw:text-[var(--zella-success)]" : "tw:bg-[var(--zella-warning-bg)] tw:text-[var(--zella-warning)]"}`}><Icon name={icon} /></span>
      <div className="tw:min-w-0 tw:flex-1"><div className="tw:font-semibold">{title}</div><div className="tw:text-sm tw:text-muted-foreground">{text}</div></div>
      {action}
    </Card>
  );
}
const Stat = ({ label, value, note, children }) => (
  <Card className="tw:gap-2 tw:px-6">
    <span className="tw:text-sm tw:text-muted-foreground">{label}</span>
    <strong className="tw:text-2xl tw:font-semibold tw:tabular-nums">{value}</strong>
    {note && <span className="tw:text-sm tw:text-muted-foreground">{note}</span>}
    {children}
  </Card>
);

const INVOICES = [["Dec 1, 2026", "Growth plan, December", "$149.00", "Paid", "success"], ["Nov 1, 2026", "Growth plan, November", "$149.00", "Paid", "success"],
  ["Oct 18, 2026", "Extra phone number", "$5.00", "Paid", "success"]];
const TIMELINE = [["Paid December's bill", "Dec 1, 2026"], ["Renewed the Growth plan", "Dec 1, 2026"], ["Added an extra phone number", "Oct 18, 2026"]];

function BillingLive() {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <Band icon="check_circle" tone="success" title="Paid up" text="Growth plan, monthly. Next bill on Jan 1, 2027."
        action={<Button variant="outline" size="sm"><Icon name="swap_horiz" size="sm" /> Change plan</Button>} />
      <Card className="tw:gap-3 tw:border-[var(--zella-warning-border)] tw:px-6">
        <div className="tw:flex tw:items-center tw:gap-2"><Icon name="priority_high" className="tw:text-[var(--zella-warning)]" /><H2>Needs attention</H2><span className="tw:text-sm tw:text-muted-foreground">1 item</span></div>
        <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-control)] tw:border tw:px-4 tw:py-3">
          <div className="tw:min-w-0 tw:flex-[1_1_260px]">
            <div className="tw:font-medium">Plan change requested: Growth to Pro</div>
            <div className="tw:text-sm tw:text-muted-foreground">Asked by the owner from their Settings on Dec 12, 2026. Nothing changes until you confirm the price, any proration and the start date.</div>
          </div>
          <div className="tw:flex tw:gap-2"><Button variant="outline" size="sm">Open request</Button><Button size="sm">Change plan</Button></div>
        </div>
      </Card>
      <div className="tw:grid tw:gap-4 tw:md:grid-cols-3">
        <Stat label="Next bill" value="$154.00" note="Jan 1, 2027: plan $149.00, extra number $5.00" />
        <Stat label="AI minutes this period" value="312 of 1,000">
          <Progress value={31} aria-label="AI minutes used" />
          <span className="tw:text-xs tw:text-muted-foreground">The owner is alerted at 80%</span>
        </Stat>
        <Stat label="Texts this period" value="86 of 500"><Progress value={17} aria-label="Texts used" /></Stat>
      </div>
      <Card className="tw:gap-0 tw:py-0">
        <CardHeader className="tw:py-4"><H2>Invoices and payments</H2><CardDescription>Paid through the payment provider. No card details are kept here.</CardDescription></CardHeader>
        <Table>
          <TableHeader><TableRow><TableHead className="tw:ps-6">Date</TableHead><TableHead>What</TableHead><TableHead className="tw:text-end">Amount</TableHead>
            <TableHead className="tw:hidden tw:sm:table-cell">Status</TableHead><TableHead className="tw:w-14"><span className="tw:sr-only">Actions</span></TableHead></TableRow></TableHeader>
          <TableBody>
            {INVOICES.map(([d, w, a, s, t]) => (
              <TableRow key={d + w}><TableCell className="tw:ps-6">{d}</TableCell><TableCell className="tw:whitespace-normal">{w}</TableCell>
                <TableCell className="tw:text-end tw:tabular-nums">{a}</TableCell><TableCell className="tw:hidden tw:sm:table-cell"><StatusBadge tone={t}>{s}</StatusBadge></TableCell>
                <TableCell><Button variant="ghost" size="icon" aria-label={`Actions for ${w}`}><Icon name="more_horiz" size="sm" /></Button></TableCell></TableRow>
            ))}
          </TableBody>
        </Table>
      </Card>
      <div className="tw:grid tw:gap-4 tw:lg:grid-cols-2">
        <Card>
          <CardHeader><H2>Billing timeline</H2></CardHeader>
          <CardContent>
            <ol className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-4 tw:border-s tw:ps-5 tw:p-0">
              {TIMELINE.map(([w, d]) => (
                <li key={w} className="tw:relative"><span className="tw:absolute tw:-start-[25px] tw:top-1.5 tw:size-2.5 tw:rounded-full tw:border-2 tw:border-card tw:bg-[var(--zella-border-strong)]" aria-hidden="true" />
                  <div className="tw:font-medium">{w}</div><div className="tw:text-sm tw:text-muted-foreground">{d}</div></li>
              ))}
            </ol>
          </CardContent>
        </Card>
        <Card>
          <CardHeader><H2>Cost and margin</H2><CardDescription>Zella Voice owners only. The business never sees this.</CardDescription></CardHeader>
          <CardContent className="tw:flex tw:flex-col tw:gap-2 tw:text-sm">
            {[["Voice and AI this period", "$41.20"], ["Texts", "$2.15"], ["Phone numbers", "$2.00"], ["Margin so far", "$103.65"]].map(([k, v]) => (
              <div key={k} className="tw:flex tw:justify-between"><span className="tw:text-muted-foreground">{k}</span><span className="tw:tabular-nums">{v}</span></div>
            ))}
          </CardContent>
        </Card>
      </div>
      <p className="tw:m-0 tw:text-xs tw:text-muted-foreground">All amounts here are examples. Real prices come from the plans you set.</p>
    </div>
  );
}

function BillingSetup() {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <Band icon="pending_actions" tone="warning" title="No plan yet" text="Choose a plan before go live. Nothing is charged until the business goes live and payments are switched on."
        action={<Button size="sm">Choose a plan</Button>} />
      <div className="tw:grid tw:gap-4 tw:md:grid-cols-3">
        <Stat label="Next bill" value="None yet" note="The first bill follows go live" />
        <Stat label="AI minutes this period" value="Not started" note="Usage is counted from go live" />
        <Stat label="Texts this period" value="Not started" note="Usage is counted from go live" />
      </div>
      <Card>
        <CardHeader><H2>Invoices and payments</H2><CardDescription>No invoices yet. Paid through the payment provider; no card details are kept here.</CardDescription></CardHeader>
      </Card>
    </div>
  );
}

const TICKETS = [["The AI booked a time we were closed", "AI receptionist", "Dec 12, 2026", "High", "danger", "Open", "warning"],
  ["How do I add a second technician?", "Account", "Dec 3, 2026", "Normal", "neutral", "Answered", "success"],
  ["Change our greeting for the holidays", "AI receptionist", "Nov 20, 2026", "Low", "neutral", "Closed", "neutral"]];
function SupportLive() {
  return (
    <Card className="tw:gap-0 tw:py-0">
      <CardHeader className="tw:py-4"><H2>Support tickets</H2><CardDescription>1 open or in progress. Answering, assigning and notes happen in Support.</CardDescription>
        <CardAction><Button variant="outline" size="sm">Open Support</Button></CardAction></CardHeader>
      <Table>
        <TableHeader><TableRow><TableHead className="tw:ps-6">Ticket</TableHead><TableHead className="tw:hidden tw:md:table-cell">Opened</TableHead>
          <TableHead className="tw:hidden tw:sm:table-cell">Priority</TableHead><TableHead>Status</TableHead><TableHead className="tw:w-14"><span className="tw:sr-only">Open</span></TableHead></TableRow></TableHeader>
        <TableBody>
          {TICKETS.map(([s, c, d, p, pt, st, stt]) => (
            <TableRow key={s} className="tw:cursor-pointer">
              <TableCell className="tw:py-3 tw:ps-6 tw:whitespace-normal"><div className="tw:font-medium">{s}</div><div className="tw:text-sm tw:text-muted-foreground">{c}<span className="tw:md:hidden">, opened {d}</span></div></TableCell>
              <TableCell className="tw:hidden tw:md:table-cell tw:text-muted-foreground">{d}</TableCell>
              <TableCell className="tw:hidden tw:sm:table-cell"><StatusBadge tone={pt}>{p}</StatusBadge></TableCell>
              <TableCell><StatusBadge tone={stt}>{st}</StatusBadge></TableCell>
              <TableCell><Icon name="chevron_right" size="sm" /></TableCell>
            </TableRow>
          ))}
        </TableBody>
      </Table>
    </Card>
  );
}
function SupportSetup() {
  return (
    <Card>
      <CardHeader><H2>Support tickets</H2><CardDescription>Requests this business sends to Zella Voice appear here.</CardDescription>
        <CardAction><Button variant="outline" size="sm">Open Support</Button></CardAction></CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:items-center tw:gap-2 tw:py-8 tw:text-center">
        <span className="tw:flex tw:size-12 tw:items-center tw:justify-center tw:rounded-full tw:bg-[var(--zella-subtle)]"><Icon name="support_agent" /></span>
        <strong>No support tickets yet</strong>
        <p className="tw:m-0 tw:max-w-md tw:text-sm tw:text-muted-foreground">Once the owner joins, they can ask Zella Voice for help from their CRM.</p>
      </CardContent>
    </Card>
  );
}

export const KitBusinessBilling = () => <KitBusinessProfile live tab="Billing" body={<BillingLive />} />;
export const KitBusinessSupport = () => <KitBusinessProfile live tab="Support" body={<SupportLive />} />;
export const SetupBilling = () => <KitBusinessProfile tab="Billing" body={<BillingSetup />} />;
export const SetupSupport = () => <KitBusinessProfile tab="Support" body={<SupportSetup />} />;
