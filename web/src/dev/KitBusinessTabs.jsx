// Mock-ups only: the business page's Calls, Automations and Activity sections in the kit's layouts, inside the
// approved business page (KitBusinessProfile, live). Static example data; every field is one the real tab already reads:
//   Calls        zella_admin_calls: when, direction, status, length, outcome. No caller numbers, not even masked ones
//                (owner, 13 Dec 2026), and no search by digits (BIZ-22).
//   Automations  business_detail automations: name, what it does, status; Pause or Resume with a reason, Set up
//   Activity     business_detail activity (before and after, BIZ-17) and Support access (BIZ-22)
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { KitBusinessProfile } from "./KitBusinessProfile.jsx";

const H2 = ({ children }) => <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">{children}</h2></CardTitle>;

const CALLS = [
  ["Today, 10:42 AM", "Inbound", "Answered", "success", "3 min", "Booked an appointment"],
  ["Today, 9:15 AM", "Inbound", "Answered", "success", "2 min", "Took a message"],
  ["Yesterday, 4:58 PM", "Inbound", "Transferred", "neutral", "1 min", "Transferred to the owner"],
  ["Yesterday, 2:03 PM", "Outbound", "No answer", "danger", "0 min", "Callback not reached"],
  ["Yesterday, 11:20 AM", "Inbound", "Answered", "success", "2 min", "Answered a question"],
];
function Calls() {
  return (
    <Card className="tw:gap-0 tw:py-0">
      <CardHeader className="tw:py-4">
        <H2>Calls</H2>
        <CardDescription>Calls from the last year, 128 in all. Callers' numbers are never shown here.</CardDescription>
        <CardAction><Button variant="outline" size="sm">See all in AI and phone</Button></CardAction>
      </CardHeader>
      <div className="tw:flex tw:flex-wrap tw:gap-2 tw:border-t tw:px-6 tw:py-3">
        <div role="tablist" aria-label="Calls" className="tw:inline-flex tw:gap-1 tw:rounded-[var(--zella-radius-control)] tw:bg-muted tw:p-1">
          {["All", "Answered", "Transferred", "Missed"].map((t, i) => (
            <button key={t} type="button" role="tab" aria-selected={i === 0}
              className={`tw:h-8 tw:rounded-[var(--zella-radius-control)] tw:px-3 tw:text-sm ${i === 0 ? "tw:bg-card tw:font-semibold tw:shadow-sm" : "tw:text-muted-foreground"}`}>{t}</button>
          ))}
        </div>
        <Button variant="outline" className="tw:ms-auto"><Icon name="filter_list" size="sm" /> Filters</Button>
      </div>
      <Table>
        <TableHeader>
          <TableRow>
            <TableHead className="tw:ps-6">When</TableHead>
            <TableHead>What happened</TableHead><TableHead className="tw:hidden tw:sm:table-cell">Status</TableHead>
            <TableHead className="tw:pe-6 tw:text-end">Length</TableHead>
          </TableRow>
        </TableHeader>
        <TableBody>
          {CALLS.map(([when, dir, status, tone, len, outcome]) => (
            <TableRow key={when} className="tw:cursor-pointer">
              <TableCell className="tw:ps-6 tw:whitespace-normal"><div>{when}</div><div className="tw:text-sm tw:text-muted-foreground">{dir}</div></TableCell>
              <TableCell className="tw:whitespace-normal">{outcome}</TableCell>
              <TableCell className="tw:hidden tw:sm:table-cell"><StatusBadge tone={tone}>{status}</StatusBadge></TableCell>
              <TableCell className="tw:pe-6 tw:text-end tw:tabular-nums">{len}</TableCell>
            </TableRow>
          ))}
        </TableBody>
      </Table>
      <div className="tw:flex tw:items-center tw:justify-between tw:border-t tw:px-6 tw:py-3 tw:text-sm tw:text-muted-foreground">
        <span>Showing 1 to 5 of 128</span>
        <div className="tw:flex tw:gap-2">
          <Button variant="outline" size="icon" aria-label="Previous page" disabled><Icon name="chevron_left" size="sm" /></Button>
          <Button variant="outline" size="icon" aria-label="Next page"><Icon name="chevron_right" size="sm" /></Button>
        </div>
      </div>
    </Card>
  );
}

const AUTOMATIONS = [
  ["event_upcoming", "Appointment reminders", "Texts a reminder 24 hours and 2 hours before each appointment", "On", "success", "Pause"],
  ["phone_missed", "Missed call text", "Texts the caller right away when a call is missed", "On", "success", "Pause"],
  ["star", "Review request", "Asks for a review the day after a visit", "Paused", "warning", "Resume"],
  ["person_add", "New lead call", "Calls a new website lead about a minute after it arrives", "Not set up", "neutral", "Set up"],
];
function Automations() {
  return (
    <Card>
      <CardHeader>
        <H2>Automations</H2>
        <CardDescription>What this business sends automatically. Messages go out only while texting and email are switched on for Zella Voice.</CardDescription>
        <CardAction><Button variant="outline" size="sm">Manage in Automations</Button></CardAction>
      </CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:divide-y">
        {AUTOMATIONS.map(([icon, name, what, status, tone, action]) => (
          <div key={name} className="tw:flex tw:flex-wrap tw:items-center tw:gap-3 tw:py-4 tw:first:pt-0 tw:last:pb-0">
            <span className="tw:flex tw:size-10 tw:shrink-0 tw:items-center tw:justify-center tw:rounded-[var(--zella-radius-control)] tw:bg-[var(--zella-subtle)]"><Icon name={icon} /></span>
            <div className="tw:min-w-0 tw:flex-[1_1_220px]">
              <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2"><span className="tw:font-medium">{name}</span><StatusBadge tone={tone}>{status}</StatusBadge></div>
              <div className="tw:text-sm tw:text-muted-foreground">{what}</div>
            </div>
            <Button variant="outline" size="sm">{action}</Button>
          </div>
        ))}
        <p className="tw:m-0 tw:pt-4 tw:text-sm tw:text-muted-foreground">2 turned on. Pausing or resuming asks for a reason, kept in the activity log.</p>
      </CardContent>
    </Card>
  );
}

const ACTIVITY = [
  ["Opening hours changed", "Owner, today at 9:02 AM", ["Saturday: Closed → 9 AM to 1 PM"]],
  ["Automation paused: Review request", "Zella Voice owner, yesterday at 3:15 PM", ["Reason: owner asked to wait until January"]],
  ["Plan renewed", "Zella Voice system, Dec 1, 2026", ["Growth plan, monthly"]],
  ["Staff member added", "Owner, Nov 28, 2026", ["Second technician, role Staff"]],
];
const ACCESS = [["Opened the business for support", "Zella Voice owner, Dec 10, 2026", "Reason: owner asked about missed calls"]];
function Activity() {
  return (
    <div className="tw:grid tw:gap-4 tw:lg:grid-cols-[minmax(0,2fr)_minmax(0,1fr)]">
      <Card>
        <CardHeader>
          <H2>Activity</H2>
          <CardDescription>Admin and system changes to this business. The newest 4 of 37.</CardDescription>
          <CardAction><Button variant="outline" size="sm"><Icon name="filter_list" size="sm" /> All activity</Button></CardAction>
        </CardHeader>
        <CardContent>
          <ol className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-5 tw:border-s tw:ps-5 tw:p-0">
            {ACTIVITY.map(([what, who, lines]) => (
              <li key={what} className="tw:relative">
                <span className="tw:absolute tw:-start-[25px] tw:top-1.5 tw:size-2.5 tw:rounded-full tw:border-2 tw:border-card tw:bg-[var(--zella-border-strong)]" aria-hidden="true" />
                <div className="tw:font-medium">{what}</div>
                <div className="tw:text-sm tw:text-muted-foreground">{who}</div>
                <ul className="tw:m-0 tw:mt-2 tw:list-none tw:rounded-[var(--zella-radius-control)] tw:border tw:bg-[var(--zella-subtle)] tw:px-3 tw:py-2 tw:text-sm">
                  {lines.map((l) => <li key={l}>{l}</li>)}
                </ul>
              </li>
            ))}
          </ol>
        </CardContent>
      </Card>
      <Card className="tw:self-start">
        <CardHeader>
          <H2>Support access</H2>
          <CardDescription>Who opened this business, or showed its contact details, and why.</CardDescription>
        </CardHeader>
        <CardContent className="tw:flex tw:flex-col tw:gap-3 tw:text-sm">
          {ACCESS.map(([what, who, why]) => (
            <div key={what} className="tw:flex tw:gap-2">
              <Icon name="visibility" size="sm" className="tw:mt-0.5 tw:text-muted-foreground" />
              <div><div className="tw:font-medium">{what}</div><div className="tw:text-muted-foreground">{who}</div><div className="tw:text-muted-foreground">{why}</div></div>
            </div>
          ))}
        </CardContent>
      </Card>
    </div>
  );
}

export const KitBusinessCalls = () => <KitBusinessProfile live tab="Calls" body={<Calls />} />;
export const KitBusinessAutomations = () => <KitBusinessProfile live tab="Automations" body={<Automations />} />;
export const KitBusinessActivity = () => <KitBusinessProfile live tab="Activity" body={<Activity />} />;
