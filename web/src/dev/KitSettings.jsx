// Mock up only (owner, 20 Dec 2026: "admin dashbord settings screen"), second version. The owner did not approve the
// first (tabs); their answer: "there is a setting page in shadcnui kit use that". So this follows the owner's UI Kit
// dashboard page pages/settings, ported by hand: its layout (max-w-5xl, heading, a side menu on the left, sticky on wide
// screens and a scrolling row on phones), its SidebarNav (ghost buttons, the active one muted), and its settings
// section parts (SettingsCard, SettingsField rows of label and description beside the control, SettingsFooter with
// Reset and Save changes, both off until something changes). The kit's react-hook-form and zod are not used: the
// real page saves through the server, which checks every value.
// The owner's answers of 20 Dec 2026: Settings keeps only what is platform wide, and every category that repeats another
// menu section leaves Settings, its old address opening that section (settings/moved.js); admin roles, permissions and the
// sign in policy move to Security, Users and access; Legal is one page (each document with its versions, status and next
// step, and the recording consent wording); one read only System page in plain words; unpaid bills and calling usage
// rules move to Plans and offers. Real data from production (read only, 20 Dec 2026).
//   /dev/mockups/set-platform  /set-rules  /set-data  /set-legal  /set-system  /set-account
//
// Every page of Settings today (web/src/SettingsPage.jsx), and where it goes:
//   Platform: Platform profile, Branding and appearance, Localization, Platform maintenance   -> Platform
//   Platform: Operational rules                                                              -> Rules
//   Businesses: Business onboarding, Business provisioning   -> removed: Businesses (setup stage, resume setup; delete
//                                                               draft moves with Business onboarding to the Businesses page)
//   Businesses: Data lifecycle                                                               -> Data and privacy
//   Admins and roles: Platform roles, Permissions, Authentication policies -> Security, Users and access (owner decision)
//   Plans and limits: Plan management, Plan entitlements, Entitlement enforcement            -> removed: Plans and offers, Price list
//   Plans and limits: Subscription management                                                -> removed: Plans and offers, Businesses
//   Plans and limits: Trials and promotions                                                  -> removed: Plans and offers, Offers
//   Billing: Billing overview, Payments                       -> removed: Plans and offers, Overview (plan fees, payment records)
//   Billing: Calling usage (counting rules)                   -> Plans and offers (owner decision; to be added there)
//   Billing: Billing configuration (grace, suspend)           -> Plans and offers (owner decision; to be added there)
//   AI and phone: Provider keys                               -> removed: Providers page; also shown read only on System
//   Texts and email: SMS, Email configuration, senders        -> removed: Messaging, Overview; senders on the Providers page
//   Texts and email: Communication templates                  -> removed: Messaging, Templates
//   Texts and email: Delivery monitoring                      -> removed: Messaging, Delivery
//   Integrations: Integration registry, Automation monitoring, n8n configuration -> removed: Operations, Integrations and Automations
//   Integrations: OAuth applications, Webhooks                -> System (exist nowhere else)
//   Security: Security overview, Data isolation, Secrets      -> System, Safety checks (exist nowhere else)
//   Security: Data retention, Privacy controls                -> Data and privacy
//   Security: Security audit (a link only)                    -> removed: Audit logs
//   Alerts: Alert rules, Notification channels                -> Rules, Alerts
//   Alerts: Notification history                              -> removed: the alerts bell (acknowledge) and Operations, Health
//   Reports: Reporting configuration (weekly report)          -> Rules, Weekly report
//   Reports: Global analytics, Data quality                   -> System, Platform numbers (for now; the owner is asked again)
//   Legal: Legal documents, Document versioning, Policy configuration -> Legal (recording wording); retention part -> Data
//   Developer: API management (says no public API yet)        -> removed (nothing to set)
//   Developer: Environment configuration, System configuration -> System
//   Your profile: My profile, Account security, Personal notifications, Appearance, Sign out -> Your account
import { useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button, buttonVariants } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { InputGroup, InputGroupAddon, InputGroupInput, InputGroupText } from "@/components/ui/input-group";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Switch } from "@/components/ui/switch";
import { Textarea } from "@/components/ui/textarea";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { cn } from "@/lib/utils";
import { Icon } from "@/Icon";

const TAP = "tw:min-h-[var(--zella-tap-min)]";

// ---------------------------------------------------------------- the kit's layout and parts
const NAV = [["platform", "Platform", "tune"], ["rules", "Rules", "rule"], ["data", "Data and privacy", "shield"], ["legal", "Legal", "gavel"],
  ["system", "System", "dns"], ["account", "Your account", "person"]];

function SidebarNav({ active }) {
  return (
    <nav aria-label="Settings" className="tw:flex tw:gap-1 tw:overflow-x-auto tw:pb-1 tw:lg:flex-col tw:lg:overflow-visible tw:lg:pb-0">
      {NAV.map(([k, title, icon]) => (
        <a key={k} href={`/dev/mockups/set-${k}`} aria-current={active === k ? "page" : undefined}
          className={cn(buttonVariants({ variant: "ghost" }), TAP, "tw:shrink-0 tw:justify-start tw:text-muted-foreground tw:no-underline tw:hover:text-foreground",
            active === k && "tw:bg-muted tw:text-foreground tw:hover:bg-muted")}>
          <Icon name={icon} size="sm" />{title}
        </a>
      ))}
    </nav>
  );
}

function SettingsLayout({ active, extra, children }) {
  return (
    <div className="tw:mx-auto tw:w-full tw:max-w-5xl tw:space-y-4">
      <div className="tw:flex tw:flex-wrap tw:items-end tw:justify-between tw:gap-3">
        <div>
          <h1 className="tw:m-0 tw:text-lg tw:font-semibold tw:tracking-tight">Settings</h1>
          <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Settings for all of Zella Voice, and your own account.</p>
        </div>
        {extra}
      </div>
      <div className="tw:flex tw:flex-col tw:gap-4 tw:lg:flex-row tw:lg:items-start">
        <aside className="tw:min-w-0 tw:lg:sticky tw:lg:top-16 tw:lg:w-48 tw:lg:shrink-0"><SidebarNav active={active} /></aside>
        <div className="tw:min-w-0 tw:flex-1 tw:space-y-4">{children}</div>
      </div>
    </div>
  );
}

// A settings card: title and description, rows separated by dividers, an optional footer.
function SettingsCard({ title, description, action, footer, children, contentClassName }) {
  return (
    <Card className="tw:@container/card">
      <CardHeader>
        <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">{title}</h2></CardTitle>
        {description && <CardDescription>{description}</CardDescription>}
        {action && <CardAction>{action}</CardAction>}
      </CardHeader>
      <CardContent className={cn("tw:divide-y tw:divide-border", contentClassName)}>{children}</CardContent>
      {footer}
    </Card>
  );
}

// One row: label and description on the left, the control on the right once the card is wide enough; `inline` keeps a
// small control (a switch, a badge) on the right at every width.
function SettingsField({ id, label, description, inline = false, children }) {
  return (
    <div className={cn("tw:grid tw:gap-3 tw:py-4 tw:first:pt-1 tw:last:pb-1",
      inline ? "tw:grid-cols-[minmax(0,1fr)_auto] tw:items-center tw:gap-6" : "tw:@xl/card:grid-cols-[14rem_minmax(0,1fr)] tw:@xl/card:gap-6")}>
      <div className="tw:grid tw:content-start tw:gap-1">
        {id ? <Label htmlFor={id}>{label}</Label> : <span className="tw:text-sm tw:font-medium">{label}</span>}
        {description && <p className="tw:m-0 tw:text-xs tw:leading-relaxed tw:text-muted-foreground">{description}</p>}
      </div>
      <div className={cn("tw:grid tw:min-w-0 tw:content-start tw:gap-2", inline && "tw:justify-items-end")}>{children}</div>
    </div>
  );
}

// Reset and Save changes, both off until something in the card changes.
function SettingsFooter({ dirty, onReset, hint, submitLabel = "Save changes" }) {
  return (
    <CardFooter className="tw:gap-2">
      <p className="tw:m-0 tw:min-w-0 tw:flex-1 tw:truncate tw:text-xs tw:text-muted-foreground">{dirty ? "You have unsaved changes." : hint}</p>
      <Button type="button" variant="ghost" className={TAP} disabled={!dirty} onClick={onReset}>Reset</Button>
      <Button type="submit" className={TAP} disabled={!dirty}>{submitLabel}</Button>
    </CardFooter>
  );
}

// A card that is a form: any change turns the footer on; Reset puts the saved values back.
function SettingsForm({ readOnly, hint, submitLabel, children, ...card }) {
  const [dirty, setDirty] = useState(false);
  const [round, setRound] = useState(0);
  return (
    <form key={round} noValidate onChange={() => setDirty(true)} onClick={(e) => { if (e.target.closest?.("[role=switch]")) setDirty(true); }}
      onSubmit={(e) => { e.preventDefault(); setDirty(false); }}>
      <SettingsCard {...card} footer={!readOnly && <SettingsFooter dirty={dirty} hint={hint} submitLabel={submitLabel} onReset={() => { setDirty(false); setRound(round + 1); }} />}>
        <fieldset disabled={readOnly} className="tw:m-0 tw:min-w-0 tw:divide-y tw:divide-border tw:border-0 tw:p-0">{children}</fieldset>
      </SettingsCard>
    </form>
  );
}

// a number with its unit, the way the rules read
const Amount = ({ id, value, unit }) => (
  <InputGroup className={cn(TAP, "tw:w-48")}><InputGroupInput id={id} inputMode="numeric" defaultValue={value} />
    <InputGroupAddon align="inline-end"><InputGroupText>{unit}</InputGroupText></InputGroupAddon></InputGroup>
);
const Value = ({ children }) => <span className="tw:text-sm tw:font-medium">{children}</span>;

// ---------------------------------------------------------------- Platform
// production holds no platform profile, branding or maintenance row yet (20 Dec 2026): the defaults show
export function KitSettingsPlatform() {
  const [as, setAs] = useState("owner");
  const ro = as === "support";
  return (
    <SettingsLayout active="platform" extra={
      <div className="tw:flex tw:items-center tw:gap-2"><Label htmlFor="as" className="tw:text-sm tw:text-muted-foreground">Mock up: view as</Label>
        <NativeSelect id="as" value={as} onChange={(e) => setAs(e.target.value)} className={TAP}>
          <NativeSelectOption value="owner">A Zella Voice owner</NativeSelectOption><NativeSelectOption value="support">Support staff</NativeSelectOption>
        </NativeSelect></div>}>
      {ro && <Alert><Icon name="visibility" size="sm" /><AlertTitle>You can see these settings but not change them</AlertTitle>
        <AlertDescription>Changing platform settings needs the platform settings permission. A Zella Voice owner can give it in Security, Users and access.</AlertDescription></Alert>}
      <SettingsForm readOnly={ro} title="Platform details" description="Zella Voice's own details, shown on sign in pages and to businesses in Help." hint="Not saved yet, so the defaults show.">
        <SettingsField id="dn" label="Display name" description="The name businesses see."><Input id="dn" className={TAP} defaultValue="Zella Voice" /></SettingsField>
        <SettingsField id="ln" label="Legal company name" description="On invoices and legal documents."><Input id="ln" className={TAP} placeholder="Not set" /></SettingsField>
        <SettingsField id="se" label="Support email" description="Where businesses write for help."><Input id="se" className={TAP} type="email" placeholder="Not set" /></SettingsField>
        <SettingsField id="sp" label="Support phone"><Input id="sp" className={TAP} placeholder="Not set" /></SettingsField>
        <SettingsField id="ws" label="Website"><Input id="ws" className={TAP} placeholder="Not set" /></SettingsField>
        <SettingsField id="ad" label="Address" description="Shown in the footer of emails from Zella Voice."><Textarea id="ad" placeholder="Not set" /></SettingsField>
      </SettingsForm>
      <SettingsForm readOnly={ro} title="Language and time" description="How dates, times and money show on Zella Voice's own pages. Each business keeps its own time zone." hint="Shows as Dec 20, 2026 at 2:14 PM, and $239.00.">
        <SettingsField id="co" label="Country"><NativeSelect id="co" className={TAP}><NativeSelectOption>United States</NativeSelectOption></NativeSelect></SettingsField>
        <SettingsField id="tz" label="Time zone" description="Used for platform emails and reports."><NativeSelect id="tz" className={TAP}><NativeSelectOption>Eastern Time</NativeSelectOption><NativeSelectOption>Central Time</NativeSelectOption><NativeSelectOption>Mountain Time</NativeSelectOption><NativeSelectOption>Pacific Time</NativeSelectOption></NativeSelect></SettingsField>
        <SettingsField id="cu" label="Currency"><NativeSelect id="cu" className={TAP}><NativeSelectOption>US dollars</NativeSelectOption></NativeSelect></SettingsField>
      </SettingsForm>
      <SettingsForm readOnly={ro} title="Branding" description="The logo and color on sign in pages and emails from Zella Voice.">
        <SettingsField label="Logo" description="Square, at least 256 pixels.">
          <div className="tw:flex tw:items-center tw:gap-3">
            <div className="tw:flex tw:size-12 tw:items-center tw:justify-center tw:rounded-lg tw:bg-[var(--zella-primary)] tw:font-semibold tw:text-[var(--zella-on-primary)]">Z</div>
            <span className="tw:text-sm tw:text-muted-foreground">Zella Voice mark (default)</span>
            {!ro && <Button type="button" variant="outline" className={cn(TAP, "tw:ml-auto")}>Change</Button>}
          </div>
        </SettingsField>
        <SettingsField inline label="Accent color" description="Coral, the Zella Voice color."><span aria-hidden="true" className="tw:inline-block tw:size-6 tw:rounded tw:bg-[var(--zella-live)]" /></SettingsField>
      </SettingsForm>
      <SettingsForm readOnly={ro} title="Maintenance" description="While on, every business sees a notice and Zella Voice pages are read only. Calls are still answered."
        hint="Only a Zella Voice owner or super admin can turn it on." submitLabel="Save">
        <SettingsField inline label="Maintenance mode" description="Off now."><Switch aria-label="Maintenance mode" /></SettingsField>
        <SettingsField id="mn" label="Notice businesses see" description="Shown at the top of every page while maintenance is on."><Textarea id="mn" placeholder="For example: Zella Voice is being updated. Calls are still answered." /></SettingsField>
        <SettingsField id="me" label="Planned end" description="In your time, Eastern Time."><Input id="me" className={TAP} type="datetime-local" /></SettingsField>
      </SettingsForm>
    </SettingsLayout>
  );
}

// ---------------------------------------------------------------- Rules
// [id, label, description, value, unit]: production's settings (20 Dec 2026)
const RULES = [
  ["Leads and tasks", "When work counts as late, for every business.", [["r1", "Reply to a new lead within", "Late replies show on reports and in alerts.", "60", "minutes"],
    ["r2", "Grace before a task is overdue", "Extra time before a task counts as overdue.", "60", "minutes"], ["r3", "Escalate overdue tasks after", "Overdue tasks then go to the business owner.", "24", "hours"],
    ["r4", "Daily team summary at", "In each business's own time.", "8:00", "AM"]]],
  ["Calls", "How calls are judged.", [["r5", "A call counts as missed if shorter than", "These calls get a callback.", "6", "seconds"],
    ["r6", "Flag a business after", "Failed transfers to a person in one day.", "3", "transfers"]]],
  ["AI quality and knowledge", "When the AI receptionist's answers are checked.", [["r7", "Flag a call for review after", "Unsure answers in one call.", "2", "answers"],
    ["r8", "Suggest new knowledge after", "Times the same question is asked.", "3", "times"], ["r9", "Quality review sample", "Conversations picked for a person to check.", "1 in 10", "conversations"]]],
  ["Onboarding and trials", "Reminders while a business is set up.", [["r10", "Invitation reminders", "Hours after an owner invitation.", "24, 72", "hours"],
    ["r11", "Flag an unfinished setup after", "Days after the business was created.", "3", "days"], ["r12", "Trial ending notices", "Days before a trial ends.", "7, 3, 1", "days"]]],
];
export function KitSettingsRules() {
  return (
    <SettingsLayout active="rules">
      {RULES.map(([title, description, rows]) => (
        <SettingsForm key={title} title={title} description={description} hint="The database checks each value. Every change is in the audit log.">
          {rows.map(([id, label, d, v, unit]) => <SettingsField key={id} id={id} label={label} description={d}><Amount id={id} value={v} unit={unit} /></SettingsField>)}
        </SettingsForm>
      ))}
      <SettingsCard title="Alerts" description="When Zella Voice admins are told about a problem, and how."
        action={<Button variant="outline" className={TAP}><Icon name="add" size="sm" /> Add rule</Button>}>
        <SettingsField label="Alert rules" description="Every alert uses the standard severity until a rule is added."><Value>None yet</Value></SettingsField>
        <SettingsField inline label="In the dashboard" description="The bell. 7 open alerts now."><StatusBadge tone="success">On</StatusBadge></SettingsField>
        <SettingsField inline label="By email" description="Starts once emails are on for Zella Voice."><StatusBadge tone="neutral">Off</StatusBadge></SettingsField>
      </SettingsCard>
      <SettingsCard title="Weekly platform report" description="A summary of the week for Zella Voice owners: new businesses, calls answered, plan fees and problems.">
        <SettingsField label="Sent" description="To every Zella Voice owner."><Value>Mondays at 8:00 AM, Eastern Time</Value></SettingsField>
        <SettingsField label="Reports so far"><Value>None yet</Value></SettingsField>
      </SettingsCard>
      <Card><CardContent className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3">
        <p className="tw:m-0 tw:text-sm">Unpaid bills and calling usage rules are on Plans and offers.</p>
        <Button variant="outline" className={TAP}>Open Plans and offers</Button></CardContent></Card>
    </SettingsLayout>
  );
}

// ---------------------------------------------------------------- Data and privacy
// data_retention_policies on production (20 Dec 2026), each waiting for legal review; automatic deleting off
const KEPT = [["k1", "Call recordings", "None yet: recording is off until legal review.", "30", "days"], ["k2", "Call transcripts", "", "90", "days"],
  ["k3", "Words of texts, emails and messages", "The record of the message stays.", "730", "days"], ["k4", "A canceled business", "After a final export offer.", "30", "days"],
  ["k5", "Owner identity files", "Counted from verification. The outcome stays.", "90", "days"], ["k6", "Replaced verification files", "", "30", "days"],
  ["k7", "Verification files of a canceled business", "", "30", "days"], ["k8", "Audit and security logs", "", "2555", "days"]];
export function KitSettingsData() {
  return (
    <SettingsLayout active="data">
      <SettingsCard title="Waiting for you" description="Requests that need a Zella Voice owner before anything happens.">
        <SettingsField inline label="Account deletions to confirm" description="A business owner asked to delete their account."><Value>None</Value></SettingsField>
        <SettingsField inline label="Exports to approve" description="A business's full copy of its data."><Value>None</Value></SettingsField>
        <SettingsField inline label="Deleting runs to approve" description="Each run lists what it will delete first. None has run yet."><Value>None</Value></SettingsField>
      </SettingsCard>
      <SettingsForm title="How long data is kept" description="Then it is deleted. Every period waits for legal review." hint="Each period is checked against the legal minimum.">
        <SettingsField inline label="Automatic deleting" description="Off until go live. Nothing is deleted automatically yet."><Switch aria-label="Automatic deleting" disabled /></SettingsField>
        {KEPT.map(([id, label, d, v, unit]) => (
          <SettingsField key={id} id={id} label={label} description={<>{d && <>{d} </>}<StatusBadge tone="warning">Waiting for legal review</StatusBadge></>}><Amount id={id} value={v} unit={unit} /></SettingsField>
        ))}
      </SettingsForm>
      <SettingsCard title="Customer data requests" description="A copy, a correction, stop using, or erase.">
        <SettingsField label="Who handles them"><Value>Each business, in its own CRM, within 30 days</Value></SettingsField>
      </SettingsCard>
    </SettingsLayout>
  );
}

// ---------------------------------------------------------------- Legal
// legal_documents on production (20 Dec 2026): terms 0.1 draft; privacy 0.1 and 0.2 drafts; 0 acceptances
const STEPS = ["Draft", "In review", "Published", "Retired"];
const DOCS = [
  ["Terms of Service", [["0.1", "Draft", "Nov 24, 2026"]]],
  ["Privacy Policy", [["0.2", "Draft", "Dec 20, 2026"], ["0.1", "Draft", "Nov 24, 2026"]]],
  ["Acceptable Use Policy", []], ["Data Processing Agreement", []], ["Cookie Policy", []], ["AI disclosure", []],
];
const Steps = ({ at }) => (
  <ol className="tw:m-0 tw:flex tw:flex-wrap tw:items-center tw:gap-1 tw:p-0 tw:text-xs" aria-label="Status">
    {STEPS.map((s, i) => <li key={s} className={cn("tw:list-none tw:rounded-full tw:px-2 tw:py-0.5", s === at ? "tw:bg-[var(--zella-primary)] tw:text-[var(--zella-on-primary)]" : "tw:text-muted-foreground")}>{i > 0 && <span aria-hidden="true" className="tw:mr-1">›</span>}{s}</li>)}
  </ol>
);
export function KitSettingsLegal() {
  return (
    <SettingsLayout active="legal" extra={<Button className={TAP}><Icon name="add" size="sm" /> New draft</Button>}>
      <Alert><Icon name="gavel" size="sm" /><AlertTitle>Nothing is published yet</AlertTitle>
        <AlertDescription>3 drafts wait for review. Publishing asks you to confirm the text was reviewed, for example by your lawyer. Businesses accept a version themselves; no one is marked as accepted automatically.</AlertDescription></Alert>
      {DOCS.filter(([, v]) => v.length).map(([name, versions]) => (
        <SettingsCard key={name} title={name} description="Business owners must accept the published version.">
          {versions.map(([v, s, when], i) => (
            <SettingsField key={v} label={`Version ${v}`} description={`Changed ${when}. Accepted by 0 businesses.`}>
              <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2"><Steps at={s} />
                <div className="tw:flex tw:gap-1"><Button variant="ghost" size="sm" className={TAP}>Edit</Button>{i === 0 && <Button variant="outline" size="sm" className={TAP}>Send for review</Button>}</div></div>
            </SettingsField>
          ))}
        </SettingsCard>
      ))}
      <SettingsCard title="Not written yet" description="Each starts as a draft.">
        {DOCS.filter(([, v]) => !v.length).map(([name]) => (
          <SettingsField key={name} inline label={name}><Button variant="outline" size="sm" className={TAP}>Start a draft</Button></SettingsField>
        ))}
      </SettingsCard>
      <SettingsForm title="Recording and consent" description="What the AI receptionist says before a call is recorded. Recording stays off for every business until a Zella Voice owner confirms the wording was legally reviewed."
        action={<StatusBadge tone="warning">Not reviewed</StatusBadge>} hint="Both are empty now.">
        <SettingsField id="rec-en" label="English" description="Not written yet."><Textarea id="rec-en" placeholder="For example: This call may be recorded so we can help you better." /></SettingsField>
        <SettingsField id="rec-es" label="Spanish" description="Not written yet. Used when the caller speaks Spanish."><Textarea id="rec-es" placeholder="Por ejemplo: Esta llamada puede ser grabada." /></SettingsField>
        <SettingsField inline label="The wording was legally reviewed" description="Write both first."><Switch aria-label="The wording was legally reviewed" disabled /></SettingsField>
      </SettingsForm>
    </SettingsLayout>
  );
}

// ---------------------------------------------------------------- System
// production (20 Dec 2026), as words; keys are only known to the server
const KEYS = ["Vapi, the voice provider", "Telnyx, the phone carrier", "Resend, the email service", "Stripe, the payment service", "n8n, the automation workers", "Google and Microsoft calendar and mailbox apps"];
const SWITCHES = [
  ["Money", [["Payments", true], ["Stop a business that doesn't pay", false]]],
  ["Calls and voice", [["Outbound AI calls", false], ["Voice samples in setup", true], ["Test calls in setup", false], ["Deleting recordings at Vapi, the voice provider", false], ["Checking call usage against Vapi", false], ["Ordering new phone numbers", false]]],
  ["Texts and email", [["Texts", false], ["Emails", false], ["Invitation emails", false], ["Marketing texts allowed", false], ["Text alerts on for new businesses", true]]],
  ["AI features", [["Call summaries", false], ["Knowledge suggestions", false], ["Spam checks by AI", false], ["Spam workflow", false], ["Reviews", false], ["Review replies by AI", false], ["Reading a business's website", false]]],
  ["Other", [["Handing work to n8n, the automation workers", true], ["Calendar sync", false], ["Locations pilot", false]]],
];
const MONTHS = [["Jul 2026", 0, 0, 0], ["Aug 2026", 0, 0, 0], ["Sep 2026", 0, 0, 0], ["Oct 2026", 4, 0, 0], ["Nov 2026", 1, 0, 5], ["Dec 2026", 0, 0, 0]];
const OnOff = ({ on }) => <StatusBadge tone={on ? "success" : "neutral"}>{on ? "On" : "Off"}</StatusBadge>;
export function KitSettingsSystem() {
  const all = SWITCHES.flatMap(([, r]) => r);
  return (
    <SettingsLayout active="system">
      <Alert><Icon name="info" size="sm" /><AlertTitle>Read only</AlertTitle>
        <AlertDescription>How Zella Voice is set up. Switches are changed in AI and phone, Switches; keys are added on the server and never shown. <a href="/ai-phone/switches" className="tw:font-medium tw:text-foreground">Open AI and phone, Switches</a></AlertDescription></Alert>
      <SettingsCard title="Environment">
        <SettingsField inline label="Where this is"><Value>Production</Value></SettingsField>
        <SettingsField inline label="App address for links sent to customers" description="Needed before go live."><StatusBadge tone="warning">Not set</StatusBadge></SettingsField>
        <SettingsField inline label="Switches on"><Value>{all.filter(([, v]) => v).length} of {all.length}</Value></SettingsField>
      </SettingsCard>
      <SettingsCard title="Provider keys" description="Whether each key is added. Values never leave the server.">
        {KEYS.map((n) => <SettingsField key={n} inline label={n}><StatusBadge tone="info">Checked on the server</StatusBadge></SettingsField>)}
      </SettingsCard>
      {SWITCHES.map(([g, rows]) => (
        <SettingsCard key={g} title={`Switches: ${g.toLowerCase()}`}>{rows.map(([n, v]) => <SettingsField key={n} inline label={n}><OnOff on={v} /></SettingsField>)}</SettingsCard>
      ))}
      <SettingsCard title="Safety checks" description="Checked daily. A problem raises an alert.">
        <SettingsField inline label="Tables with row security"><Value>312 of 312</Value></SettingsField>
        <SettingsField inline label="Business tables open to every signed in person"><Value>None</Value></SettingsField>
        <SettingsField inline label="Business tables anyone signed out can read"><Value>None</Value></SettingsField>
        <SettingsField inline label="Admins with two step sign in" description="Both are Zella Voice owners."><Value>1 of 2</Value></SettingsField>
      </SettingsCard>
      <SettingsCard title="Where events come in" description="Services that send Zella Voice events. Each is checked on arrival.">
        {[["Telnyx, the phone carrier: texts and calls", "Shared secret"], ["Vapi, the voice provider: call results and tools", "Shared secret"], ["Resend, the email service: email events and replies", "Signature"],
          ["Stripe, the payment service", "Signature, each event once"], ["Meta: Facebook, Instagram, WhatsApp", "Signature"], ["Website forms", "Each business's form key"]].map(([n, how]) => (
          <SettingsField key={n} inline label={n}><Value>{how}</Value></SettingsField>))}
      </SettingsCard>
      <SettingsCard title="Platform numbers" description="Counted from real records: new businesses, new subscriptions and calls, by month.">
        {MONTHS.map(([m, b, s, c]) => <SettingsField key={m} inline label={m}><Value>{b} businesses, {s} subscriptions, {c} calls</Value></SettingsField>)}
        <SettingsField inline label="Businesses in setup for over 7 days" description="Data quality."><Value>5 of 5</Value></SettingsField>
        <SettingsField inline label="Integrations connected"><Value>0</Value></SettingsField>
      </SettingsCard>
    </SettingsLayout>
  );
}

// ---------------------------------------------------------------- Your account
export function KitSettingsAccount() {
  return (
    <SettingsLayout active="account">
      <SettingsForm title="Your profile" description="Seen by other Zella Voice admins.">
        <SettingsField id="yn" label="Name" description="On your changes in the audit log."><Input id="yn" className={TAP} placeholder="Your name" /></SettingsField>
        <SettingsField id="yz" label="Your time zone" description="Times on every page show in this zone."><NativeSelect id="yz" className={TAP}><NativeSelectOption>Eastern Time</NativeSelectOption><NativeSelectOption>Pacific Time</NativeSelectOption></NativeSelect></SettingsField>
      </SettingsForm>
      <SettingsForm title="Password" description="Use a strong password you don't use anywhere else." submitLabel="Update password" hint="At least 8 characters, with upper and lower case letters and a number.">
        <SettingsField id="pw1" label="Current password" description="Confirm it is you."><Input id="pw1" className={TAP} type="password" autoComplete="current-password" /></SettingsField>
        <SettingsField id="pw2" label="New password"><Input id="pw2" className={TAP} type="password" autoComplete="new-password" /></SettingsField>
        <SettingsField id="pw3" label="Confirm password"><Input id="pw3" className={TAP} type="password" autoComplete="new-password" /></SettingsField>
      </SettingsForm>
      <SettingsCard title="Sign in and security" description="Zella Voice admins must use two step sign in.">
        <SettingsField inline label="Two step sign in" description="An authenticator app."><StatusBadge tone="success">On</StatusBadge></SettingsField>
        <SettingsField inline label="Other devices" description="Signs you out everywhere but here."><Button variant="outline" size="sm" className={TAP}>Sign out other devices</Button></SettingsField>
      </SettingsCard>
      <SettingsForm title="Notifications" description="Platform alerts, for you only.">
        <SettingsField inline label="Alert emails" description="Starts once emails are on for Zella Voice."><Switch aria-label="Alert emails" defaultChecked /></SettingsField>
        <SettingsField inline label="Sound for new alerts"><Switch aria-label="Sound for new alerts" defaultChecked /></SettingsField>
      </SettingsForm>
      <SettingsForm title="Appearance" description="How the dashboard looks for you.">
        <SettingsField id="th" label="Theme"><NativeSelect id="th" className={TAP}><NativeSelectOption>Match my device</NativeSelectOption><NativeSelectOption>Light</NativeSelectOption><NativeSelectOption>Dark</NativeSelectOption></NativeSelect></SettingsField>
      </SettingsForm>
      <SettingsCard title="Admins and roles" description="Who is an admin, and what each role can do.">
        <SettingsField inline label="Moved to Security, Users and access" description="Beside the list of admins."><Button variant="outline" size="sm" className={TAP}>Open</Button></SettingsField>
      </SettingsCard>
      <div><Button variant="outline" className={TAP}><Icon name="logout" size="sm" /> Sign out</Button></div>
    </SettingsLayout>
  );
}
