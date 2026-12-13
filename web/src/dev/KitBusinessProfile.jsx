// Mock-up only (/dev/mockups/business-profile): one business's page laid out like the kit's User Profile page.
// Static example data (the test copy's Example Pipe Pros); the real page keeps its reads and actions.
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Progress } from "@/components/ui/progress";
import { Textarea } from "@/components/ui/textarea";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";

const TABS = [
  ["Overview"], ["Calls", "0"], ["Automations"], ["Activity"], ["AI receptionist", "!"], ["Phone & integrations", "!"],
  ["People", "!"], ["Configuration"], ["Locations"], ["Billing"], ["Support"],
];
const CHECKS = [
  ["Setup steps saved", true], ["Invite the owner", false], ["Add opening hours", false], ["Assign a phone number", false],
  ["Set up the AI receptionist", false], ["Pass a test call", false],
];
const INFO = [
  ["Legal name", "Not set"], ["Industry", "Plumbing"], ["Time zone", "America/New_York"], ["Business email", "Not set"],
  ["Business phone", "Not set"], ["Website", "Not set"], ["Address", "US"],
];
const STATS = [
  ["Owner", "No owner yet", "Invite one from People"], ["Plan", "No plan", "Set it on Billing"],
  ["Phone number", "None yet", "Assign on Phone & integrations"], ["Calls", "0", "No calls yet"],
];
const ACTIVITY = [
  ["Marked live", "by Zella Voice owner", "49 minutes ago"],
  ["Saved the setup steps", "Business and owner details", "1 hour ago"],
  ["Created the business", "Plumbing, America/New_York", "1 hour ago"],
];

function Meta({ icon, children }) {
  return <span className="tw:inline-flex tw:items-center tw:gap-1.5"><Icon name={icon} size="sm" />{children}</span>;
}

export function KitBusinessProfile() {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <Card className="tw:gap-0 tw:overflow-clip tw:py-0">
        <div className="tw:h-28 tw:bg-[var(--zella-subtle)] tw:md:h-36" aria-hidden="true" />
        <div className="tw:relative tw:px-5 tw:pb-4 tw:md:px-6">
          <div className="tw:-mt-12 tw:flex tw:size-24 tw:items-center tw:justify-center tw:rounded-full tw:border-4 tw:border-card tw:bg-[var(--zella-subtle)] tw:text-foreground">
            <Icon name="plumbing" className="tw:text-[40px]!" />
          </div>
          <div className="tw:mt-3 tw:flex tw:flex-wrap tw:items-start tw:justify-between tw:gap-3">
            <div className="tw:min-w-0">
              <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">
                <h1 className="tw:m-0 tw:text-2xl tw:font-semibold">Example Pipe Pros</h1>
                <StatusBadge tone="success">Live</StatusBadge>
                <StatusBadge tone="warning">12 checks open</StatusBadge>
              </div>
              <p className="tw:m-0 tw:mt-1 tw:text-muted-foreground">Plumbing · Workspace active · AI receptionist off</p>
              <div className="tw:mt-2 tw:flex tw:flex-wrap tw:gap-x-4 tw:gap-y-1 tw:text-sm tw:text-muted-foreground">
                <Meta icon="location_on">US</Meta>
                <Meta icon="schedule">America/New_York</Meta>
                <Meta icon="calendar_today">Added Dec 13, 2026</Meta>
              </div>
            </div>
            <div className="tw:flex tw:gap-2">
              <Button><Icon name="edit" size="sm" /> Edit setup</Button>
              <Button variant="outline" size="icon" aria-label="More actions"><Icon name="more_horiz" size="sm" /></Button>
            </div>
          </div>
        </div>
        <nav aria-label="Business sections" className="tw:overflow-x-auto tw:border-t tw:px-3 tw:md:px-4">
          <div className="tw:flex tw:w-max tw:gap-1">
            {TABS.map(([t, n], i) => (
              <button key={t} type="button" aria-current={i === 0 ? "page" : undefined}
                className={`tw:inline-flex tw:h-12 tw:items-center tw:gap-1.5 tw:border-b-2 tw:px-3 tw:text-sm tw:whitespace-nowrap ${i === 0 ? "tw:border-foreground tw:font-semibold tw:text-foreground" : "tw:border-transparent tw:text-muted-foreground"}`}>
                {t}
                {n === "!" ? <span className="tw:size-1.5 tw:rounded-full tw:bg-[var(--zella-warning)]" aria-label="needs action" /> : n ? <span className="tw:text-xs">{n}</span> : null}
              </button>
            ))}
          </div>
        </nav>
      </Card>

      <div className="tw:grid tw:gap-4 tw:lg:grid-cols-[minmax(0,1fr)_minmax(0,2fr)]">
        <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-4">
          <Card>
            <CardHeader>
              <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">Ready to go live</h2></CardTitle>
              <CardDescription>2 of 14 checks done</CardDescription>
              <CardAction className="tw:font-semibold tw:tabular-nums">14%</CardAction>
            </CardHeader>
            <CardContent className="tw:flex tw:flex-col tw:gap-3">
              <Progress value={14} aria-label="Ready to go live" />
              <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-2 tw:p-0">
                {CHECKS.map(([c, done]) => (
                  <li key={c} className="tw:flex tw:items-center tw:gap-2">
                    <Icon name={done ? "check_circle" : "radio_button_unchecked"} size="sm" className={done ? "tw:text-[var(--zella-success)]" : "tw:text-muted-foreground"} />
                    <span className={done ? "tw:text-muted-foreground tw:line-through" : ""}>{c}</span>
                  </li>
                ))}
              </ul>
              <Button variant="outline" className="tw:self-start">See all 14 checks</Button>
            </CardContent>
          </Card>
          <Card>
            <CardHeader>
              <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">Business information</h2></CardTitle>
              <CardAction><Button variant="ghost" size="sm">Edit</Button></CardAction>
            </CardHeader>
            <CardContent>
              <dl className="tw:m-0 tw:grid tw:grid-cols-[auto_1fr] tw:gap-x-4 tw:gap-y-2 tw:text-sm">
                {INFO.map(([k, v]) => <div key={k} className="tw:contents"><dt className="tw:text-muted-foreground">{k}</dt><dd className="tw:m-0">{v}</dd></div>)}
              </dl>
            </CardContent>
          </Card>
          <Card>
            <CardHeader>
              <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">Verification</h2></CardTitle>
              <CardDescription>Registration and the owner's photo ID</CardDescription>
              <CardAction><Button variant="outline" size="sm">Upload</Button></CardAction>
            </CardHeader>
            <CardContent className="tw:flex tw:flex-col tw:gap-2 tw:text-sm">
              {["Business registration", "Owner's photo ID"].map((d) => (
                <div key={d} className="tw:flex tw:items-center tw:justify-between tw:gap-2"><span>{d}</span><StatusBadge tone="danger">Not uploaded</StatusBadge></div>
              ))}
            </CardContent>
          </Card>
        </div>

        <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-4">
          <div className="tw:grid tw:grid-cols-2 tw:gap-3 tw:md:grid-cols-4">
            {STATS.map(([k, v, n]) => (
              <Card key={k} className="tw:gap-1 tw:px-4 tw:py-3">
                <span className="tw:text-sm tw:text-muted-foreground">{k}</span>
                <strong className="tw:text-lg tw:font-semibold">{v}</strong>
                <span className="tw:text-xs tw:text-muted-foreground">{n}</span>
              </Card>
            ))}
          </div>
          <Card>
            <CardHeader>
              <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">Latest activity</h2></CardTitle>
              <CardAction><Button variant="outline" size="sm">All activity</Button></CardAction>
            </CardHeader>
            <CardContent>
              <ol className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-4 tw:border-s tw:ps-5 tw:p-0">
                {ACTIVITY.map(([what, detail, when]) => (
                  <li key={what} className="tw:relative">
                    <span className="tw:absolute tw:-start-[25px] tw:top-1.5 tw:size-2.5 tw:rounded-full tw:border-2 tw:border-card tw:bg-[var(--zella-border-strong)]" aria-hidden="true" />
                    <div className="tw:font-medium">{what}</div>
                    <div className="tw:text-sm tw:text-muted-foreground">{detail}</div>
                    <div className="tw:mt-1 tw:inline-flex tw:items-center tw:gap-1 tw:text-xs tw:text-muted-foreground"><Icon name="schedule" size="sm" />{when}</div>
                  </li>
                ))}
              </ol>
            </CardContent>
          </Card>
          <div className="tw:grid tw:gap-4 tw:md:grid-cols-2">
            <Card>
              <CardHeader>
                <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">Open alerts</h2></CardTitle>
                <CardDescription>Nothing needs attention.</CardDescription>
              </CardHeader>
            </Card>
            <Card>
              <CardHeader>
                <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">Staff notes</h2></CardTitle>
                <CardDescription>Private to the Zella Voice team.</CardDescription>
              </CardHeader>
              <CardContent className="tw:flex tw:flex-col tw:gap-2">
                <Textarea aria-label="New note" placeholder="For example: the owner prefers email to calls" />
                <Button variant="outline" size="sm" className="tw:self-end">Add note</Button>
              </CardContent>
            </Card>
          </div>
        </div>
      </div>
    </div>
  );
}
