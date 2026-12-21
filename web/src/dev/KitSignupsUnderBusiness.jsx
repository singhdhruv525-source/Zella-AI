// Mock-up only (owner, 21 Dec 2026): Signups as part of Businesses. It replaces the rejected Drafts and "Continue this
// signup" design. /dev/mockups/signups2-*:
//   signups2-list            Businesses > Signups: everyone who started, one list with status tabs
//   signups2-list-approved   the Approved tab: each row says it moved to Businesses, with a link
//   signups2-open            one signup waiting for review, opened on its Signup tab (looks like the business page)
//   signups2-open-progress   one signup still in progress: who did each step, what staff may edit, what is locked
//   signups2-open-overview   the same signup on its Overview tab
//   signups2-open-billing    the Billing tab with the card hold
//   signups2-open-chat       the Chat tab with the help chat
//   signups2-businesses      after approval: the business in the main Businesses list, stage Setting up
// Static example data only; nothing here reads or writes the server. The page header and tabs copy the approved one
// business page (KitBusinessProfile.jsx) so a signup opens with the same look.
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Progress } from "@/components/ui/progress";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Textarea } from "@/components/ui/textarea";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { ADMIN_SECTIONS, SECTION_GROUPS } from "@/navigation/adminSections.js";

// The sidebar: Businesses opens its pages under it, with Signups and its count of signups waiting for review.
// The old "New signups" page is no longer its own item: it is this Signups page.
export function menuSignups() {
  const sub = { Businesses: [["All businesses", null], ["Signups", "3"], ["Verification", null]] };
  return SECTION_GROUPS.map((g) => ({
    label: g ?? undefined,
    items: ADMIN_SECTIONS.filter((s) => s.group === g).map((s) => ({
      id: s.key, label: s.key, icon: s.icon, href: "#",
      children: sub[s.key]?.map(([p, n]) => ({
        id: `${s.key}:${p}`, href: "#",
        label: n ? (
          <span className="tw:flex tw:w-full tw:items-center tw:justify-between tw:gap-2">
            {p}
            <span className="tw:rounded-full tw:bg-primary tw:px-2 tw:text-xs tw:font-semibold tw:text-primary-foreground" aria-label={`${n} waiting for review`}>{n}</span>
          </span>
        ) : p,
      })),
    })),
  }));
}

const H2 = ({ children }) => <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">{children}</h2></CardTitle>;

// ---------- The Signups list ----------

const STATUS_TABS = [["In progress", "6"], ["Waiting for review", "3"], ["Changes asked", "1"], ["Approved", "12"], ["Declined", "2"], ["Removed", "4"], ["All", "28"]];
const STATUS = {
  waiting: ["info", "Waiting for review"], progress: ["neutral", "In progress"], changes: ["warning", "Changes asked"],
  approved: ["success", "Approved"], declined: ["danger", "Declined"], removed: ["neutral", "Removed"],
};
// [business, masked email, industry, plan, status, step, card hold, last active, chat]
const ROWS = [
  ["Example Pipe Pros", "jo•••@pipepros.example.com", "Plumbing", "Nova", "waiting", "Submitted for review", ["success", "Held, ends Dec 27"], "8 minutes ago", "Waiting for a person"],
  ["Example Smile Dental", "ma•••@smile.example.com", "Dental", "Core", "waiting", "Submitted for review", ["success", "Held, ends Dec 26"], "35 minutes ago", null],
  ["Example Glow Salon", "an•••@glow.example.com", "Beauty & Salon", "Nova", "waiting", "Submitted, approved automatically next", ["success", "Held, ends Dec 27"], "1 hour ago", null],
  ["Example HVAC Pros", "sa•••@hvac.example.com", "HVAC", "Apex", "progress", "Step 9 of 9, Setup checklist", ["success", "Held, ends Dec 25"], "2 hours ago", "With the assistant"],
  ["Example Fitness Club", "ke•••@fitness.example.com", "Fitness", "Nova", "progress", "Step 4 of 9, Teach Ava", ["neutral", "Not paid yet"], "Yesterday, 6:10 PM", null],
  [null, "ra•••@gmail.com", "No industry yet", "No plan yet", "progress", "Step 2 of 9, Your calls", ["neutral", "Not paid yet"], "Yesterday, 2:42 PM", null],
  ["Example Bistro", "le•••@bistro.example.com", "Restaurant", "Core", "changes", "Asked: business details", ["warning", "Held, ends Dec 24"], "Dec 19, 2026", null],
];
const APPROVED = [
  ["Example Law Office", "da•••@lawoffice.example.com", "Legal", "Nova", "Approved Dec 20, 2026, 4:12 PM by Alex Example", "Setting up"],
  ["Example Pet Care", "ch•••@petcare.example.com", "Pet care", "Core", "Approved Dec 19, 2026, 10:05 AM automatically", "Live"],
  ["Example Roofing", "mi•••@roofing.example.com", "Roofing", "Apex", "Approved Dec 18, 2026, 9:30 AM by Sam Example", "Live"],
];

const initials = (n) => (n ? n.replace(/^Example /, "").split(" ").slice(0, 2).map((w) => w[0]).join("") : "?");

function Who({ name, email }) {
  return (
    <div className="tw:flex tw:items-center tw:gap-3">
      <span className="tw:flex tw:size-9 tw:shrink-0 tw:items-center tw:justify-center tw:rounded-full tw:border tw:text-xs tw:text-muted-foreground">{initials(name)}</span>
      <div className="tw:min-w-0">
        <div className={name ? "tw:font-medium" : "tw:font-medium tw:text-muted-foreground"}>{name ?? "Not named yet"}</div>
        <div className="tw:text-sm tw:text-muted-foreground">{email}</div>
      </div>
    </div>
  );
}

function ListFrame({ title, description, tab, children, footer }) {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <div className="tw:flex tw:flex-wrap tw:items-end tw:justify-between tw:gap-3">
        <div>
          <h1 className="tw:m-0 tw:text-2xl tw:font-semibold">Signups</h1>
          <p className="tw:m-0 tw:mt-1 tw:text-muted-foreground">Everyone who started signing up. Once approved, a business moves to All businesses.</p>
        </div>
      </div>
      <nav aria-label="Signup status" className="tw:overflow-x-auto">
        <div className="tw:flex tw:w-max tw:gap-1 tw:border-b">
          {STATUS_TABS.map(([t, n]) => (
            <button key={t} type="button" aria-current={t === tab ? "page" : undefined}
              className={`tw:inline-flex tw:h-11 tw:items-center tw:gap-1.5 tw:border-b-2 tw:px-3 tw:text-sm tw:whitespace-nowrap ${t === tab ? "tw:border-foreground tw:font-semibold tw:text-foreground" : "tw:border-transparent tw:text-muted-foreground"}`}>
              {t}<span className="tw:text-xs">{n}</span>
            </button>
          ))}
        </div>
      </nav>
      <Card className="tw:gap-0 tw:py-0">
        <CardHeader className="tw:flex tw:flex-wrap tw:items-center tw:gap-3 tw:py-4">
          <div>
            <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">{title}</h2></CardTitle>
            <CardDescription>{description}</CardDescription>
          </div>
          <CardAction className="tw:flex tw:flex-wrap tw:gap-2">
            <div className="tw:relative">
              <Icon name="search" size="sm" className="tw:absolute tw:left-3 tw:top-1/2 tw:-translate-y-1/2 tw:text-muted-foreground" />
              <Input aria-label="Search signups" placeholder="Search name or email" className="tw:w-56 tw:pl-9" />
            </div>
            <Button variant="outline"><Icon name="filter_list" size="sm" /> Filters</Button>
          </CardAction>
        </CardHeader>
        <div className="tw:overflow-x-auto">{children}</div>
        <div className="tw:flex tw:items-center tw:justify-between tw:border-t tw:px-4 tw:py-3 tw:text-sm tw:text-muted-foreground">
          <span>{footer}</span>
          <div className="tw:flex tw:gap-2">
            <Button variant="outline" size="icon" aria-label="Previous page" disabled><Icon name="chevron_left" size="sm" /></Button>
            <Button variant="outline" size="icon" aria-label="Next page" disabled><Icon name="chevron_right" size="sm" /></Button>
          </div>
        </div>
      </Card>
    </div>
  );
}

export function SignupsList() {
  return (
    <ListFrame tab="All" title="All signups" description="Waiting for review first, then by last active. Phone numbers are never shown here." footer="Showing 1 to 7 of 28">
      <Table>
        <TableHeader>
          <TableRow>
            {["Business", "Industry and plan", "Where they are", "Card hold", "Last active", "Help chat"].map((h) => <TableHead key={h} className="tw:px-4">{h}</TableHead>)}
            <TableHead className="tw:w-12"><span className="tw:sr-only">Actions</span></TableHead>
          </TableRow>
        </TableHeader>
        <TableBody>
          {ROWS.map(([name, email, industry, plan, status, step, hold, active, chat]) => (
            <TableRow key={email}>
              <TableCell className="tw:px-4 tw:py-3"><Who name={name} email={email} /></TableCell>
              <TableCell className="tw:px-4"><div>{industry}</div><div className="tw:text-sm tw:text-muted-foreground">{plan}</div></TableCell>
              <TableCell className="tw:px-4">
                <div className="tw:flex tw:flex-col tw:items-start tw:gap-1">
                  <StatusBadge tone={STATUS[status][0]}>{STATUS[status][1]}</StatusBadge>
                  <span className="tw:max-w-48 tw:text-sm tw:whitespace-normal tw:text-muted-foreground">{step}</span>
                </div>
              </TableCell>
              <TableCell className="tw:px-4"><StatusBadge tone={hold[0]}>{hold[1]}</StatusBadge></TableCell>
              <TableCell className="tw:max-w-28 tw:px-4 tw:whitespace-normal tw:text-muted-foreground">{active}</TableCell>
              <TableCell className="tw:px-4">
                {chat ? <span className="tw:inline-flex tw:max-w-36 tw:items-start tw:gap-1.5 tw:text-sm tw:whitespace-normal"><Icon name="forum" size="sm" className={chat.startsWith("Waiting") ? "tw:text-[var(--zella-warning)]" : "tw:text-muted-foreground"} />{chat}</span> : <span className="tw:text-muted-foreground">–</span>}
              </TableCell>
              <TableCell><Button variant="ghost" size="icon" aria-label={`Open ${name ?? "this signup"}`}><Icon name="chevron_right" size="sm" /></Button></TableCell>
            </TableRow>
          ))}
        </TableBody>
      </Table>
    </ListFrame>
  );
}

export function SignupsApproved() {
  return (
    <ListFrame tab="Approved" title="Approved" description="These are now businesses. Open them from All businesses." footer="Showing 1 to 3 of 12">
      <Table>
        <TableHeader>
          <TableRow>
            {["Business", "Industry", "Plan", "Approved", "Now in Businesses"].map((h) => <TableHead key={h} className="tw:px-4">{h}</TableHead>)}
          </TableRow>
        </TableHeader>
        <TableBody>
          {APPROVED.map(([name, email, industry, plan, when, stage]) => (
            <TableRow key={name}>
              <TableCell className="tw:px-4 tw:py-3"><Who name={name} email={email} /></TableCell>
              <TableCell className="tw:px-4">{industry}</TableCell>
              <TableCell className="tw:px-4">{plan}</TableCell>
              <TableCell className="tw:px-4 tw:text-sm tw:text-muted-foreground">{when}</TableCell>
              <TableCell className="tw:px-4">
                <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">
                  <Stage stage={stage} />
                  <Button variant="outline" size="sm">Open in Businesses <Icon name="arrow_forward" size="sm" /></Button>
                </div>
              </TableCell>
            </TableRow>
          ))}
        </TableBody>
      </Table>
    </ListFrame>
  );
}

function Stage({ stage }) {
  const live = stage === "Live";
  return (
    <span className="tw:inline-flex tw:items-center tw:gap-2 tw:text-sm">
      <span aria-hidden="true" className={`tw:size-2 tw:rounded-full ${live ? "tw:bg-[var(--zella-success)]" : "tw:bg-[var(--zella-warning)]"}`} />
      {live ? "Live" : "Setting up"}
    </span>
  );
}

// ---------- One signup, with the business page's look ----------

const SIGNUP_TABS = [["Overview"], ["Signup", "!"], ["Business details"], ["Ava and Teach"], ["Phone"], ["Billing"], ["Activity"], ["Chat", "1"]];

function Meta({ icon, children }) {
  return <span className="tw:inline-flex tw:items-center tw:gap-1.5"><Icon name={icon} size="sm" />{children}</span>;
}

function SignupHeader({ waiting, tab }) {
  return (
    <Card className="tw:gap-0 tw:overflow-clip tw:py-0">
      <div className="tw:h-28 tw:bg-[var(--zella-subtle)] tw:md:h-36" aria-hidden="true" />
      <div className="tw:relative tw:px-5 tw:pb-4 tw:md:px-6">
        <div className="tw:-mt-12 tw:flex tw:size-24 tw:items-center tw:justify-center tw:rounded-full tw:border-4 tw:border-card tw:bg-[var(--zella-subtle)] tw:text-foreground">
          <Icon name="plumbing" className="tw:text-[40px]!" />
        </div>
        <div className="tw:mt-3 tw:flex tw:flex-wrap tw:items-start tw:justify-between tw:gap-3">
          <div className="tw:min-w-0">
            <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">
              <h1 className="tw:m-0 tw:text-2xl tw:font-semibold">{waiting ? "Example Pipe Pros" : "Example HVAC Pros"}</h1>
              {waiting ? <StatusBadge tone="info">Waiting for review</StatusBadge> : <StatusBadge tone="warning">Signing up</StatusBadge>}
              <StatusBadge tone="success">{waiting ? "Card held, ends Dec 27" : "Card held, ends Dec 25"}</StatusBadge>
            </div>
            <p className="tw:m-0 tw:mt-1 tw:text-muted-foreground">
              {waiting ? "Plumbing · Nova plan, monthly · Submitted 8 minutes ago" : "HVAC · Apex plan, yearly · Step 9 of 9, Setup checklist"}
            </p>
            <div className="tw:mt-2 tw:flex tw:flex-wrap tw:gap-x-4 tw:gap-y-1 tw:text-sm tw:text-muted-foreground">
              <Meta icon="person">{waiting ? "Jordan Example, owner" : "Sam Example, owner"}</Meta>
              <Meta icon="mail">{waiting ? "jo•••@pipepros.example.com" : "sa•••@hvac.example.com"}</Meta>
              <Meta icon="schedule">America/New_York</Meta>
              <Meta icon="calendar_today">Started Dec 21, 2026</Meta>
            </div>
          </div>
          <div className="tw:flex tw:flex-wrap tw:gap-2">
            {waiting ? (
              <>
                <Button><Icon name="check" size="sm" /> Approve</Button>
                <Button variant="outline"><Icon name="edit_note" size="sm" /> Ask for changes</Button>
                <Button variant="outline" className="tw:text-[var(--zella-danger)]"><Icon name="block" size="sm" /> Decline</Button>
              </>
            ) : (
              <Button variant="outline"><Icon name="send" size="sm" /> Send finish link</Button>
            )}
            <Button variant="outline" size="icon" aria-label="More actions"><Icon name="more_horiz" size="sm" /></Button>
          </div>
        </div>
      </div>
      <nav aria-label="Signup sections" className="tw:overflow-x-auto tw:border-t tw:px-3 tw:md:px-4">
        <div className="tw:flex tw:w-max tw:gap-1">
          {SIGNUP_TABS.map(([t, n]) => (
            <button key={t} type="button" aria-current={t === tab ? "page" : undefined} aria-label={n === "!" ? `${t}, needs a decision` : undefined}
              className={`tw:inline-flex tw:h-12 tw:items-center tw:gap-1.5 tw:border-b-2 tw:px-3 tw:text-sm tw:whitespace-nowrap ${t === tab ? "tw:border-foreground tw:font-semibold tw:text-foreground" : "tw:border-transparent tw:text-muted-foreground"}`}>
              {t}
              {n === "!" ? <span className="tw:size-1.5 tw:rounded-full tw:bg-[var(--zella-warning)]" aria-hidden="true" /> : n ? <span className="tw:text-xs">{n}</span> : null}
            </button>
          ))}
        </div>
      </nav>
    </Card>
  );
}

// who did each step: the business, Zella Voice (staff, named only here, never to the business), or nobody yet
const WHO = {
  business: ["success", "Done by the business"], team: ["info", "Filled in by Zella Voice"],
  doing: ["warning", "In progress"], none: ["neutral", "Not started"],
};
// [step, detail, who, editable by staff, locked to the business]
const STEPS_WAITING = [
  ["Account", "Signed in with Google", "business", false, true],
  ["Your calls", "Terms, Privacy and the call handling consent agreed Dec 21, 9:02 AM", "business", false, true],
  ["Business", "Example Pipe Pros, Plumbing, 3 service areas", "business", true, false],
  ["Teach Ava, quick questions", "3 questions answered", "team", true, false],
  ["Receptionist", "Voice Katie, greeting set", "business", true, false],
  ["Plan", "Nova, monthly", "business", false, false],
  ["Review", "Total $848.00 confirmed", "business", false, true],
  ["Payment", "$848.00 held on Visa ending 4242, ends Dec 27", "business", false, true],
  ["Photo ID", "Uploaded Dec 21, 9:20 AM", "business", false, true],
  ["Phone", "Keep their number, forward calls", "business", true, false],
  ["Notifications", "Email and push", "business", true, false],
  ["Teach Ava, seven cards", "7 of 7 confirmed", "team", true, false],
  ["Test call", "Not done (recommended, not required)", "none", false, true],
];
const STEPS_PROGRESS = [
  ["Account", "Signed in with an emailed code", "business", false, true],
  ["Your calls", "Agreed Dec 21, 7:40 AM", "business", false, true],
  ["Business", "Example HVAC Pros, HVAC", "business", true, false],
  ["Teach Ava, quick questions", "2 questions answered", "business", true, false],
  ["Receptionist", "Voice Daniela", "business", true, false],
  ["Plan", "Apex, yearly", "business", false, false],
  ["Review", "Total confirmed", "business", false, true],
  ["Payment", "Held on Mastercard ending 4444, ends Dec 25", "business", false, true],
  ["Photo ID", "Not uploaded yet", "none", false, true],
  ["Phone", "Choosing: new local number", "doing", true, false],
  ["Notifications", "Not started", "none", true, false],
  ["Teach Ava, seven cards", "4 of 7 filled in by Zella Voice, waiting for the business to confirm", "team", true, false],
  ["Test call", "Not done", "none", false, true],
];

function StepList({ steps }) {
  return (
    <ol className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:p-0">
      {steps.map(([step, detail, who, edit, locked], i) => (
        <li key={step} className="tw:flex tw:flex-wrap tw:items-center tw:gap-3 tw:border-b tw:py-3 tw:last:border-b-0">
          <span className="tw:flex tw:size-8 tw:shrink-0 tw:items-center tw:justify-center tw:rounded-full tw:border tw:text-sm tw:tabular-nums">{i + 1}</span>
          <div className="tw:min-w-[13rem] tw:flex-1">
            <div className="tw:font-medium">{step}</div>
            <div className="tw:text-sm tw:text-muted-foreground">{detail}</div>
          </div>
          <StatusBadge tone={WHO[who][0]}>{WHO[who][1]}</StatusBadge>
          {locked ? (
            <span className="tw:inline-flex tw:min-h-11 tw:items-center tw:gap-1.5 tw:text-sm tw:text-muted-foreground"><Icon name="lock" size="sm" />Only the business can do this</span>
          ) : edit ? (
            <Button variant="outline" size="sm" className="tw:min-h-11"><Icon name="edit" size="sm" /> Edit</Button>
          ) : (
            <span className="tw:inline-flex tw:min-h-11 tw:items-center tw:text-sm tw:text-muted-foreground">Changed only by asking for changes</span>
          )}
        </li>
      ))}
    </ol>
  );
}

function ReviewCard() {
  return (
    <Card>
      <CardHeader>
        <H2>Review</H2>
        <CardDescription>What our checks found before you decide</CardDescription>
      </CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-3 tw:text-sm">
        {[["check_circle", "success", "Card held, Stripe's fraud check normal, US card"], ["check_circle", "success", "Photo ID uploaded"],
          ["check_circle", "success", "No duplicate business name, email or website"], ["info", "info", "Free email address: does not block approval"],
          ["schedule", "warning", "Waits for a person: the help chat asked for one"]].map(([icon, tone, text]) => (
          <div key={text} className="tw:flex tw:items-start tw:gap-2">
            <Icon name={icon} size="sm" className={`tw:mt-0.5 tw:text-[var(--zella-${tone})]`} /><span>{text}</span>
          </div>
        ))}
        <Button variant="outline" size="sm" className="tw:self-start tw:min-h-11"><Icon name="badge" size="sm" /> Open the photo ID</Button>
      </CardContent>
    </Card>
  );
}

function SignupTabBody({ waiting }) {
  const steps = waiting ? STEPS_WAITING : STEPS_PROGRESS;
  const done = steps.filter((s) => s[2] === "business" || s[2] === "team").length;
  return (
    <div className="tw:grid tw:gap-4 tw:lg:grid-cols-[minmax(0,2fr)_minmax(0,1fr)]">
      <Card>
        <CardHeader>
          <H2>Signup steps</H2>
          <CardDescription>{done} of {steps.length} done. Staff edits use the same rules as the business and are logged with your name.</CardDescription>
          <CardAction className="tw:font-semibold tw:tabular-nums">{Math.round((done / steps.length) * 100)}%</CardAction>
        </CardHeader>
        <CardContent className="tw:flex tw:flex-col tw:gap-3">
          <Progress value={(done / steps.length) * 100} aria-label="Signup progress" />
          <StepList steps={steps} />
        </CardContent>
      </Card>
      <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-4">
        {waiting ? <ReviewCard /> : (
          <Card>
            <CardHeader>
              <H2>Before they can submit</H2>
              <CardDescription>The business must still do these themselves</CardDescription>
            </CardHeader>
            <CardContent className="tw:flex tw:flex-col tw:gap-2 tw:text-sm">
              {["Upload their photo ID", "Confirm the 4 Teach Ava cards Zella Voice filled in", "Press Submit"].map((t) => (
                <div key={t} className="tw:flex tw:items-center tw:gap-2"><Icon name="radio_button_unchecked" size="sm" className="tw:text-muted-foreground" />{t}</div>
              ))}
              <p className="tw:m-0 tw:mt-2 tw:text-muted-foreground">Send finish link tells them by email while emails are on. They also see it the next time they sign in.</p>
            </CardContent>
          </Card>
        )}
        <Card>
          <CardHeader>
            <H2>Staff notes</H2>
            <CardDescription>Private to the Zella Voice team.</CardDescription>
          </CardHeader>
          <CardContent className="tw:flex tw:flex-col tw:gap-2">
            <Textarea aria-label="New note" placeholder="For example: called back, owner prefers email" />
            <Button variant="outline" size="sm" className="tw:self-end tw:min-h-11">Add note</Button>
          </CardContent>
        </Card>
      </div>
    </div>
  );
}

function OverviewBody() {
  const stats = [["Where they are", "Waiting for review", "Submitted 8 minutes ago"], ["Plan", "Nova, monthly", "$848.00 first payment"],
    ["Card hold", "Held", "Ends Dec 27, 9:15 AM"], ["Help chat", "Waiting for a person", "6 minutes"]];
  return (
    <div className="tw:grid tw:gap-4 tw:lg:grid-cols-[minmax(0,1fr)_minmax(0,2fr)]">
      <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-4">
        <Card>
          <CardHeader><H2>Business information</H2><CardAction><Button variant="ghost" size="sm">Edit</Button></CardAction></CardHeader>
          <CardContent>
            <dl className="tw:m-0 tw:grid tw:grid-cols-[auto_1fr] tw:gap-x-4 tw:gap-y-2 tw:text-sm">
              {[["Industry", "Plumbing"], ["Time zone", "America/New_York"], ["Website", "pipepros.example.com"], ["Service area", "3 towns"], ["Owner", "Jordan Example"]].map(([k, v]) => (
                <div key={k} className="tw:contents"><dt className="tw:text-muted-foreground">{k}</dt><dd className="tw:m-0">{v}</dd></div>
              ))}
            </dl>
          </CardContent>
        </Card>
        <ReviewCard />
      </div>
      <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-4">
        <div className="tw:grid tw:grid-cols-2 tw:gap-3 tw:md:grid-cols-4">
          {stats.map(([k, v, n]) => (
            <Card key={k} className="tw:gap-1 tw:px-4 tw:py-3">
              <span className="tw:text-sm tw:text-muted-foreground">{k}</span>
              <strong className="tw:text-lg tw:font-semibold">{v}</strong>
              <span className="tw:text-xs tw:text-muted-foreground">{n}</span>
            </Card>
          ))}
        </div>
        <ActivityCard />
      </div>
    </div>
  );
}

function ActivityCard() {
  const rows = [["Submitted for review", "By the business", "Today, 9:31 AM"], ["Seven Teach Ava cards confirmed", "By the business, after Zella Voice filled them in", "Today, 9:28 AM"],
    ["Teach Ava cards filled in", "By Alex Example, Zella Voice", "Today, 9:20 AM"], ["Card held", "$848.00 on Visa ending 4242", "Today, 9:15 AM"],
    ["Started signing up", "Signed in with Google", "Today, 9:00 AM"]];
  return (
    <Card>
      <CardHeader><H2>Latest activity</H2><CardAction><Button variant="outline" size="sm">All activity</Button></CardAction></CardHeader>
      <CardContent>
        <ol className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-4 tw:border-s tw:ps-5 tw:p-0">
          {rows.map(([what, detail, when]) => (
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
  );
}

function BillingBody() {
  return (
    <div className="tw:grid tw:gap-4 tw:lg:grid-cols-2">
      <Card>
        <CardHeader>
          <H2>Card hold</H2>
          <CardDescription>Nothing is charged until you approve. Declining releases it at once.</CardDescription>
          <CardAction><StatusBadge tone="success">Held</StatusBadge></CardAction>
        </CardHeader>
        <CardContent>
          <dl className="tw:m-0 tw:grid tw:grid-cols-[auto_1fr] tw:gap-x-4 tw:gap-y-2 tw:text-sm">
            {[["Amount held", "$848.00"], ["Card", "Visa ending 4242, United States"], ["Fraud check", "Normal"], ["Held on", "Dec 21, 2026, 9:15 AM"],
              ["Hold ends", "Dec 27, 2026, 9:15 AM"], ["Reminder", "Day 4, only if not submitted"], ["Alert to owners", "Day 5, if nobody decided"]].map(([k, v]) => (
              <div key={k} className="tw:contents"><dt className="tw:text-muted-foreground">{k}</dt><dd className="tw:m-0">{v}</dd></div>
            ))}
          </dl>
        </CardContent>
      </Card>
      <Card>
        <CardHeader><H2>What approval charges</H2><CardDescription>Taken from the hold when you press Approve</CardDescription></CardHeader>
        <CardContent className="tw:flex tw:flex-col tw:gap-2 tw:text-sm">
          {[["Nova plan, first month", "$499.00"], ["Setup fee", "$349.00"]].map(([k, v]) => (
            <div key={k} className="tw:flex tw:justify-between"><span>{k}</span><span className="tw:tabular-nums">{v}</span></div>
          ))}
          <div className="tw:flex tw:justify-between tw:border-t tw:pt-2 tw:font-semibold"><span>Total</span><span className="tw:tabular-nums">$848.00</span></div>
          <p className="tw:m-0 tw:mt-2 tw:text-muted-foreground">The monthly plan then starts one month after approval, so the first month is never charged twice.</p>
        </CardContent>
      </Card>
    </div>
  );
}

function ChatBody() {
  const msgs = [["assistant", "Hi, I'm the Zella Voice assistant. Ask me anything about Zella Voice.", "9:24 AM"],
    ["customer", "I submitted, can I talk to a real person about forwarding my number?", "9:25 AM"],
    ["system", "Asked for a person. Usually 5 to 10 minutes.", "9:25 AM"]];
  return (
    <div className="tw:grid tw:gap-4 tw:lg:grid-cols-[minmax(0,2fr)_minmax(0,1fr)]">
      <Card>
        <CardHeader>
          <H2>Help chat</H2>
          <CardDescription>Waiting for a person, 6 minutes</CardDescription>
          <CardAction><Button><Icon name="login" size="sm" /> Join chat</Button></CardAction>
        </CardHeader>
        <CardContent className="tw:flex tw:flex-col tw:gap-3">
          {msgs.map(([who, text, when]) => (
            who === "system" ? <p key={text} className="tw:m-0 tw:text-center tw:text-sm tw:text-muted-foreground">{text}</p> : (
              <div key={text} className={`tw:flex tw:flex-col tw:gap-1 ${who === "customer" ? "tw:items-end" : "tw:items-start"}`}>
                <span className="tw:text-xs tw:text-muted-foreground">{who === "customer" ? "Jordan Example" : "Zella Voice assistant (AI)"} · {when}</span>
                <span className={`tw:max-w-[80%] tw:rounded-[var(--zella-radius-lg)] tw:px-3 tw:py-2 ${who === "customer" ? "tw:bg-primary tw:text-primary-foreground" : "tw:bg-[var(--zella-subtle)]"}`}>{text}</span>
              </div>
            )
          ))}
        </CardContent>
      </Card>
      <Card>
        <CardHeader><H2>Why it came to us</H2></CardHeader>
        <CardContent className="tw:flex tw:flex-col tw:gap-2 tw:text-sm">
          <StatusBadge tone="info" className="tw:self-start">Asked for a person</StatusBadge>
          <p className="tw:m-0 tw:text-muted-foreground">The same chat shows in Support, Live chat. Join from either place.</p>
        </CardContent>
      </Card>
    </div>
  );
}

export function SignupOpen({ tab = "Signup", waiting = true }) {
  const body = tab === "Overview" ? <OverviewBody /> : tab === "Billing" ? <BillingBody /> : tab === "Chat" ? <ChatBody /> : <SignupTabBody waiting={waiting} />;
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <SignupHeader waiting={waiting} tab={tab} />
      {body}
    </div>
  );
}

// ---------- After approval: the main Businesses list ----------

const BIZ = [
  ["Example Pipe Pros", "jo•••@pipepros.example.com", "Plumbing", "Nova", "Setting up", "No calls yet", "Dec 21, 2026", true],
  ["Example Law Office", "da•••@lawoffice.example.com", "Legal", "Nova", "Setting up", "No calls yet", "Dec 20, 2026", true],
  ["Example Smile Dental", "ma•••@smile.example.com", "Dental", "Nova", "Live", "3 hours ago", "Dec 12, 2026", false],
  ["Example Pet Care", "ch•••@petcare.example.com", "Pet care", "Core", "Live", "1 hour ago", "Dec 19, 2026", true],
  ["Example Dental Studio", "ow•••@studio.example.com", "Dental", "Core", "Live", "Yesterday", "Dec 12, 2026", false],
  ["Example Salon", "ow•••@salon.example.com", "Beauty & Salon", "Nova", "Live", "No calls yet", "Dec 10, 2026", false],
];

export function BusinessesAfterApproval() {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <div className="tw:flex tw:flex-wrap tw:items-end tw:justify-between tw:gap-3">
        <div>
          <h1 className="tw:m-0 tw:text-2xl tw:font-semibold">Businesses</h1>
          <p className="tw:m-0 tw:mt-1 tw:text-muted-foreground">Find a business, see how it's doing and open it.</p>
        </div>
        <Button><Icon name="add" size="sm" /> Create business</Button>
      </div>
      <div role="status" className="tw:flex tw:flex-wrap tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-[var(--zella-success-border)] tw:bg-[var(--zella-success-bg)] tw:px-4 tw:py-3">
        <Icon name="check_circle" size="sm" className="tw:text-[var(--zella-success)]" />
        <span className="tw:flex-1">Example Pipe Pros was approved and is now a business. Its number, Ava and go live checks are being set up.</span>
        <Button variant="outline" size="sm" className="tw:min-h-11">Open Example Pipe Pros</Button>
      </div>
      <Card className="tw:gap-0 tw:py-0">
        <CardHeader className="tw:flex tw:flex-wrap tw:items-center tw:gap-3 tw:py-4">
          <div>
            <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">All businesses</h2></CardTitle>
            <CardDescription>Approved and created businesses only. People still signing up are under Signups.</CardDescription>
          </div>
          <CardAction className="tw:flex tw:flex-wrap tw:gap-2">
            <div className="tw:relative">
              <Icon name="search" size="sm" className="tw:absolute tw:left-3 tw:top-1/2 tw:-translate-y-1/2 tw:text-muted-foreground" />
              <Input aria-label="Search businesses" placeholder="Search name or email" className="tw:w-56 tw:pl-9" />
            </div>
            <Button variant="outline"><Icon name="filter_list" size="sm" /> Filters</Button>
          </CardAction>
        </CardHeader>
        <div className="tw:overflow-x-auto">
          <Table>
            <TableHeader>
              <TableRow>
                {["Business", "Industry", "Plan", "Stage", "Came from", "Last call", "Added"].map((h) => <TableHead key={h} className="tw:px-4">{h}</TableHead>)}
              </TableRow>
            </TableHeader>
            <TableBody>
              {BIZ.map(([name, email, industry, plan, stage, call, added, fromSignup], i) => (
                <TableRow key={name} className={i === 0 ? "tw:bg-[var(--zella-success-bg)]" : undefined}>
                  <TableCell className="tw:px-4 tw:py-3"><Who name={name} email={email} /></TableCell>
                  <TableCell className="tw:px-4">{industry}</TableCell>
                  <TableCell className="tw:px-4">{plan}</TableCell>
                  <TableCell className="tw:px-4"><Stage stage={stage} /></TableCell>
                  <TableCell className="tw:px-4 tw:text-sm">{fromSignup ? "Self signup" : "Created by Zella Voice"}</TableCell>
                  <TableCell className="tw:px-4 tw:text-muted-foreground">{call}</TableCell>
                  <TableCell className="tw:px-4">{added}</TableCell>
                </TableRow>
              ))}
            </TableBody>
          </Table>
        </div>
        <div className="tw:flex tw:items-center tw:justify-between tw:border-t tw:px-4 tw:py-3 tw:text-sm tw:text-muted-foreground">
          <span>Showing 1 to 6 of 6</span>
        </div>
      </Card>
    </div>
  );
}
