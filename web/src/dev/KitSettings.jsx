// Mock up only (owner, 20 Dec 2026: "admin dashbord settings screen"). The owner's answers of 20 Dec 2026: Settings keeps
// only what is platform wide; every category that repeats another menu section leaves Settings and its old address
// opens that section (settings/moved.js); admin roles, permissions and the sign in policy move to Security, Users and
// access; Legal is one tab (each document with its versions, status and next step, and the recording consent wording);
// one read only System tab in plain words (keys as added or not, switches as words, changed only in AI and phone,
// Switches). Real data from production (read only, 20 Dec 2026), listed in the report of this mock up.
//   /dev/mockups/set-platform  /set-rules  /set-data  /set-legal  /set-system  /set-account
//
// Every page of Settings today (web/src/SettingsPage.jsx), and where it goes:
//   Platform: Platform profile, Branding and appearance, Localization, Platform maintenance   -> Platform tab
//   Platform: Operational rules                                                              -> Rules tab
//   Businesses: Business onboarding, Business provisioning   -> removed: Businesses (setup stage, resume setup, delete draft
//                                                               moves with Business onboarding to the Businesses page)
//   Businesses: Data lifecycle                                                               -> Data and privacy tab
//   Admins and roles: Platform roles, Permissions, Authentication policies -> Security, Users and access (owner decision)
//   Plans and limits: Plan management, Plan entitlements, Entitlement enforcement            -> removed: Plans and offers, Price list
//   Plans and limits: Subscription management                                                -> removed: Plans and offers, Businesses
//   Plans and limits: Trials and promotions                                                  -> removed: Plans and offers, Offers
//   Billing: Billing overview, Payments                       -> removed: Plans and offers, Overview (plan fees, payment records)
//   Billing: Calling usage (counting rules)                   -> Rules tab, Calling usage (exists nowhere else)
//   Billing: Billing configuration (grace, suspend)           -> Rules tab, Unpaid bills (exists nowhere else)
//   AI and phone: Provider keys                               -> removed: Providers page; also shown read only on System
//   Texts and email: SMS, Email configuration, senders        -> removed: Messaging, Overview; senders on the Providers page
//   Texts and email: Communication templates                  -> removed: Messaging, Templates
//   Texts and email: Delivery monitoring                      -> removed: Messaging, Delivery
//   Integrations: Integration registry, Automation monitoring, n8n configuration -> removed: Operations, Integrations and Automations
//   Integrations: OAuth applications, Webhooks                -> System tab (exist nowhere else)
//   Security: Security overview, Data isolation, Secrets      -> System tab, Safety checks (exist nowhere else)
//   Security: Data retention, Privacy controls                -> Data and privacy tab
//   Security: Security audit (a link only)                    -> removed: Audit logs
//   Alerts: Alert rules, Notification channels                -> Rules tab, Alerts
//   Alerts: Notification history                              -> removed: the alerts bell (acknowledge) and Operations, Health
//   Reports: Reporting configuration (weekly report)          -> Rules tab, Weekly report
//   Reports: Global analytics, Data quality                   -> System tab, Platform numbers (exist nowhere else; owner question)
//   Legal: Legal documents, Document versioning, Policy configuration -> Legal tab (recording wording); retention part -> Data
//   Developer: API management (says no public API yet)        -> removed (nothing to set)
//   Developer: Environment configuration, System configuration -> System tab
//   Your profile: My profile, Account security, Personal notifications, Appearance, Sign out -> Your account tab
import { useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Switch } from "@/components/ui/switch";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Textarea } from "@/components/ui/textarea";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";

const TAP = "tw:min-h-[var(--zella-tap-min)]";
const H2 = ({ children }) => <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">{children}</h2></CardTitle>;
const TABS = [["platform", "Platform"], ["rules", "Rules"], ["data", "Data and privacy"], ["legal", "Legal"], ["system", "System"], ["account", "Your account"]];

function Frame({ tab, children, action }) {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <div className="tw:flex tw:flex-wrap tw:items-end tw:justify-between tw:gap-3">
        <div>
          <h1 className="tw:m-0 tw:text-2xl tw:font-semibold">Settings</h1>
          <p className="tw:m-0 tw:mt-1 tw:text-muted-foreground">Settings for all of Zella Voice. Signed in as a Zella Voice owner, with two step sign in.</p>
        </div>
        {action}
      </div>
      <nav aria-label="Settings" className="tw:flex tw:gap-1 tw:overflow-x-auto tw:border-b tw:border-border">
        {TABS.map(([k, t]) => (
          <a key={k} href={`/dev/mockups/set-${k}`} aria-current={tab === k ? "page" : undefined}
            className={`tw:inline-flex ${TAP} tw:items-center tw:whitespace-nowrap tw:border-b-2 tw:px-3 tw:text-sm tw:no-underline ${tab === k ? "tw:border-[var(--zella-live)] tw:font-semibold tw:text-foreground" : "tw:border-transparent tw:text-muted-foreground"}`}>{t}</a>
        ))}
      </nav>
      {children}
    </div>
  );
}
const Stat = ({ label, value, note }) => (
  <Card className="tw:gap-1 tw:py-4"><CardContent className="tw:px-4">
    <div className="tw:text-sm tw:text-muted-foreground">{label}</div><div className="tw:text-2xl tw:font-semibold">{value}</div>
    {note && <div className="tw:text-xs tw:text-muted-foreground">{note}</div>}
  </CardContent></Card>
);
const Field = ({ id, label, hint, children }) => (
  <div className="tw:flex tw:flex-col tw:gap-1.5">
    <Label htmlFor={id}>{label}</Label>{children}
    {hint && <p className="tw:m-0 tw:text-xs tw:text-muted-foreground">{hint}</p>}
  </div>
);
// [label, value] rows inside a card
const Facts = ({ rows }) => (
  <Table><TableBody>{rows.map(([k, v]) => (
    <TableRow key={k}><TableCell className="tw:whitespace-normal tw:text-muted-foreground">{k}</TableCell><TableCell className="tw:whitespace-normal tw:text-right tw:font-medium">{v}</TableCell></TableRow>))}</TableBody></Table>
);
const SaveBar = ({ readOnly }) => readOnly ? null : (
  <div className="tw:flex tw:items-center tw:justify-end tw:gap-2 tw:border-t tw:border-border tw:pt-3">
    <span className="tw:mr-auto tw:text-sm tw:text-muted-foreground">No changes</span>
    <Button variant="outline" className={TAP} disabled>Cancel</Button><Button className={TAP} disabled>Save</Button>
  </div>
);

// ---------------------------------------------------------------- Platform
// production holds no platform_profile, platform_branding or maintenance row yet (20 Dec 2026): the defaults show
export function KitSettingsPlatform() {
  const [as, setAs] = useState("owner");
  const ro = as === "support";
  return (
    <Frame tab="platform" action={
      <div className="tw:flex tw:items-center tw:gap-2"><Label htmlFor="as" className="tw:text-sm tw:text-muted-foreground">Mock up: view as</Label>
        <NativeSelect id="as" value={as} onChange={(e) => setAs(e.target.value)} className={TAP}>
          <NativeSelectOption value="owner">A Zella Voice owner</NativeSelectOption><NativeSelectOption value="support">Support staff</NativeSelectOption>
        </NativeSelect></div>}>
      {ro && <Alert><Icon name="visibility" size="sm" /><AlertTitle>You can see these settings but not change them</AlertTitle>
        <AlertDescription>Changing platform settings needs the platform settings permission. A Zella Voice owner can give it in Security, Users and access.</AlertDescription></Alert>}
      <div className="tw:grid tw:gap-4 tw:lg:grid-cols-2">
        <Card>
          <CardHeader><H2>Platform details</H2><CardDescription>Zella Voice's own details, shown on sign in pages and to businesses in Help. Not saved yet, so the defaults show.</CardDescription></CardHeader>
          <CardContent className="tw:flex tw:flex-col tw:gap-3">
            <fieldset disabled={ro} className="tw:m-0 tw:grid tw:gap-3 tw:border-0 tw:p-0 tw:sm:grid-cols-2">
              <Field id="dn" label="Display name"><Input id="dn" className={TAP} defaultValue="Zella Voice" /></Field>
              <Field id="ln" label="Legal company name"><Input id="ln" className={TAP} placeholder="Not set" /></Field>
              <Field id="se" label="Support email"><Input id="se" className={TAP} type="email" placeholder="Not set" /></Field>
              <Field id="sp" label="Support phone"><Input id="sp" className={TAP} placeholder="Not set" /></Field>
              <Field id="ws" label="Website"><Input id="ws" className={TAP} placeholder="Not set" /></Field>
              <Field id="ad" label="Address"><Input id="ad" className={TAP} placeholder="Not set" /></Field>
            </fieldset>
            <SaveBar readOnly={ro} />
          </CardContent>
        </Card>
        <div className="tw:flex tw:flex-col tw:gap-4">
          <Card>
            <CardHeader><H2>Language and time</H2><CardDescription>How dates, times and money show on Zella Voice's own pages. Each business keeps its own time zone.</CardDescription></CardHeader>
            <CardContent className="tw:flex tw:flex-col tw:gap-3">
              <fieldset disabled={ro} className="tw:m-0 tw:grid tw:gap-3 tw:border-0 tw:p-0 tw:sm:grid-cols-3">
                <Field id="co" label="Country"><NativeSelect id="co" className={TAP}><NativeSelectOption>United States</NativeSelectOption></NativeSelect></Field>
                <Field id="tz" label="Time zone"><NativeSelect id="tz" className={TAP}><NativeSelectOption>Eastern Time</NativeSelectOption></NativeSelect></Field>
                <Field id="cu" label="Currency"><NativeSelect id="cu" className={TAP}><NativeSelectOption>US dollars</NativeSelectOption></NativeSelect></Field>
              </fieldset>
              <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Shows as Dec 20, 2026 at 2:14 PM, and $239.00.</p>
            </CardContent>
          </Card>
          <Card>
            <CardHeader><H2>Branding</H2><CardDescription>The logo and colors on sign in pages and emails from Zella Voice.</CardDescription></CardHeader>
            <CardContent className="tw:flex tw:flex-wrap tw:items-center tw:gap-4">
              <div className="tw:flex tw:size-14 tw:items-center tw:justify-center tw:rounded-lg tw:bg-[var(--zella-primary)] tw:text-lg tw:font-semibold tw:text-[var(--zella-on-primary)]">Z</div>
              <div className="tw:flex tw:flex-col tw:gap-1 tw:text-sm"><span>Logo: Zella Voice mark (default)</span><span className="tw:flex tw:items-center tw:gap-2">Accent color <span className="tw:inline-block tw:size-4 tw:rounded tw:bg-[var(--zella-live)]" /> Coral</span></div>
              {!ro && <Button variant="outline" className={`${TAP} tw:ml-auto`}>Change logo</Button>}
            </CardContent>
          </Card>
        </div>
      </div>
      <Card>
        <CardHeader><H2>Maintenance</H2><CardDescription>While on, every business sees a notice and Zella Voice pages are read only. Calls are still answered. Only a Zella Voice owner or super admin can turn it on.</CardDescription>
          <CardAction><div className="tw:flex tw:items-center tw:gap-2"><StatusBadge tone="neutral">Off</StatusBadge><Switch aria-label="Maintenance" disabled={ro} /></div></CardAction></CardHeader>
        <CardContent className="tw:grid tw:gap-3 tw:sm:grid-cols-2">
          <Field id="mn" label="Notice businesses see" hint="Shown at the top of every page while maintenance is on."><Textarea id="mn" disabled={ro} placeholder="For example: Zella Voice is being updated. Calls are still answered." /></Field>
          <Field id="me" label="Planned end" hint="In your time, Eastern Time."><Input id="me" className={TAP} disabled={ro} type="datetime-local" /></Field>
        </CardContent>
      </Card>
    </Frame>
  );
}

// ---------------------------------------------------------------- Rules
// [label, value, hint]: production's platform_settings (20 Dec 2026)
const RULES = [
  ["Leads and tasks", [["Reply to a new lead within", "60 minutes", "Late replies show on reports and in alerts."], ["Grace before a task is overdue", "60 minutes", ""],
    ["Escalate overdue tasks after", "24 hours", "Overdue tasks then go to the business owner."], ["Daily team summary at", "8:00 AM", "In each business's own time."]]],
  ["Calls", [["A call counts as missed if shorter than", "6 seconds", "These calls get a callback."], ["Flag a business after", "3 failed transfers in a day", ""]]],
  ["AI quality and knowledge", [["Flag a call for review after", "2 unsure answers", ""], ["Suggest new knowledge after", "3 times the same question", ""], ["Quality review sample", "1 in 10 conversations", ""]]],
  ["Onboarding and trials", [["Invitation reminders", "24 and 72 hours after", ""], ["Flag an unfinished setup after", "3 days", ""], ["Trial ending notices", "7, 3 and 1 days before", ""]]],
  ["Unpaid bills", [["Grace after a failed payment", "7 days", "The business keeps working and is told."], ["Suspend automatically", "Off", "A Zella Voice owner decides each time."],
    ["Suspend after", "14 days unpaid", "Only when automatic suspension is on."]]],
  ["Calling usage", [["Calls that count", "Calls the AI answers and calls the AI makes", ""], ["Rounding", "Up, to the second", "No minimum."],
    ["Flag a call with no length after", "6 hours", "So it can be checked before billing."]]],
];
export function KitSettingsRules() {
  return (
    <Frame tab="rules">
      <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">The timers and limits every business runs on. The database checks each value, and every change is in the audit log.</p>
      <div className="tw:grid tw:gap-4 tw:lg:grid-cols-2">
        {RULES.map(([g, rows]) => (
          <Card key={g} className="tw:py-0"><CardHeader className="tw:pt-4"><H2>{g}</H2><CardAction><Button variant="ghost" size="sm" className={TAP}>Edit</Button></CardAction></CardHeader>
            <CardContent className="tw:px-0"><Table><TableBody>{rows.map(([k, v, hint]) => (
              <TableRow key={k}><TableCell className="tw:whitespace-normal"><div>{k}</div>{hint && <div className="tw:text-xs tw:text-muted-foreground">{hint}</div>}</TableCell>
                <TableCell className="tw:whitespace-normal tw:text-right tw:font-medium">{v}</TableCell></TableRow>))}</TableBody></Table></CardContent></Card>
        ))}
      </div>
      <div className="tw:grid tw:gap-4 tw:lg:grid-cols-2">
        <Card>
          <CardHeader><H2>Alerts</H2><CardDescription>When Zella Voice admins are told about a problem, and how. Alerts arrive in the bell and by email once emails are on.</CardDescription>
            <CardAction><Button variant="outline" className={TAP}><Icon name="add" size="sm" /> Add rule</Button></CardAction></CardHeader>
          <CardContent className="tw:flex tw:flex-col tw:gap-2 tw:text-sm">
            <p className="tw:m-0 tw:font-medium">No alert rules yet</p>
            <p className="tw:m-0 tw:text-muted-foreground">Every alert uses the standard severity until you add a rule. 7 open alerts are in the bell now.</p>
            <Facts rows={[["In the dashboard", "On, the bell"], ["By email", "Off until emails are on"]]} />
          </CardContent>
        </Card>
        <Card>
          <CardHeader><H2>Weekly platform report</H2><CardDescription>A summary of the week for Zella Voice owners: new businesses, calls answered, plan fees and problems.</CardDescription></CardHeader>
          <CardContent className="tw:flex tw:flex-col tw:gap-2 tw:text-sm">
            <Facts rows={[["Sent", "Mondays at 8:00 AM, Eastern Time"], ["Reports so far", "None yet"]]} />
          </CardContent>
        </Card>
      </div>
    </Frame>
  );
}

// ---------------------------------------------------------------- Data and privacy
// data_retention_policies on production (20 Dec 2026), all waiting for legal review; retention_days 30; purge off
const KEPT = [["Call recordings", "30 days"], ["Call transcripts", "90 days"], ["Words of texts, emails and messages", "2 years", "The record of the message stays."],
  ["A canceled business", "30 days", "After a final export offer."], ["Owner identity files", "90 days after verification", "The outcome stays."],
  ["Replaced verification files", "30 days"], ["Verification files of a canceled business", "30 days"], ["Audit and security logs", "7 years"]];
export function KitSettingsData() {
  return (
    <Frame tab="data">
      <div className="tw:grid tw:grid-cols-2 tw:gap-3 tw:lg:grid-cols-4">
        <Stat label="Account deletions to confirm" value="0" /><Stat label="Exports to approve" value="0" />
        <Stat label="Deleting runs to approve" value="0" note="None has run yet" /><Stat label="Automatic deleting" value="Off" note="Turned on at go live" />
      </div>
      <Card className="tw:py-0">
        <CardHeader className="tw:pt-4"><H2>How long data is kept</H2><CardDescription>Then it is deleted. Every period waits for legal review, so nothing is deleted automatically yet.</CardDescription>
          <CardAction><Button variant="ghost" size="sm" className={TAP}>Edit</Button></CardAction></CardHeader>
        <CardContent className="tw:px-0"><Table>
          <TableHeader><TableRow><TableHead>Data</TableHead><TableHead>Kept for</TableHead><TableHead>Legal review</TableHead></TableRow></TableHeader>
          <TableBody>{KEPT.map(([d, k, n]) => (
            <TableRow key={d}><TableCell className="tw:whitespace-normal"><div>{d}</div>{n && <div className="tw:text-xs tw:text-muted-foreground">{n}</div>}</TableCell>
              <TableCell className="tw:font-medium">{k}</TableCell><TableCell><StatusBadge tone="warning">Waiting</StatusBadge></TableCell></TableRow>))}</TableBody>
        </Table></CardContent>
      </Card>
      <div className="tw:grid tw:gap-4 tw:lg:grid-cols-3">
        {[["Account deletions", "A business owner asked to delete their account. Confirmed here before anything is deleted."],
          ["Exports", "A business's full copy of its data. Approved here before it is made."],
          ["Deleting runs", "Each run lists what it will delete first, and is approved here before it starts."]].map(([t, d]) => (
          <Card key={t}><CardHeader><H2>{t}</H2><CardDescription>{d}</CardDescription></CardHeader>
            <CardContent className="tw:text-sm tw:text-muted-foreground">Nothing waiting.</CardContent></Card>))}
      </div>
      <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Customer data requests (a copy, a correction, stop using, erase) are handled by each business in its own CRM, within 30 days.</p>
    </Frame>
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
    {STEPS.map((s, i) => <li key={s} className={`tw:list-none tw:rounded-full tw:px-2 tw:py-0.5 ${s === at ? "tw:bg-[var(--zella-primary)] tw:text-[var(--zella-on-primary)]" : "tw:text-muted-foreground"}`}>{i > 0 && <span aria-hidden="true" className="tw:mr-1">›</span>}{s}</li>)}
  </ol>
);
export function KitSettingsLegal() {
  return (
    <Frame tab="legal" action={<Button className={TAP}><Icon name="add" size="sm" /> New draft</Button>}>
      <Alert><Icon name="gavel" size="sm" /><AlertTitle>Nothing is published yet</AlertTitle>
        <AlertDescription>3 drafts wait for review. Publishing asks you to confirm the text was reviewed, for example by your lawyer. Businesses accept a version themselves; no one is marked as accepted automatically.</AlertDescription></Alert>
      <div className="tw:grid tw:gap-4 tw:lg:grid-cols-2">
        {DOCS.map(([name, versions]) => (
          <Card key={name} className="tw:py-0">
            <CardHeader className="tw:pt-4"><H2>{name}</H2>
              <CardDescription>{versions.length ? "Business owners must accept the published version." : "Not written yet."}</CardDescription>
              {!versions.length && <CardAction><Button variant="outline" size="sm" className={TAP}>Start a draft</Button></CardAction>}</CardHeader>
            {versions.length > 0 && <CardContent className="tw:px-0"><Table><TableBody>{versions.map(([v, s, when], i) => (
              <TableRow key={v}>
                <TableCell className="tw:whitespace-normal"><div className="tw:font-medium">Version {v}</div><div className="tw:text-xs tw:text-muted-foreground">Changed {when}. Accepted by 0 businesses.</div><Steps at={s} /></TableCell>
                <TableCell className="tw:text-right"><div className="tw:flex tw:flex-wrap tw:justify-end tw:gap-1">
                  <Button variant="ghost" size="sm" className={TAP}>Edit</Button>{i === 0 && <Button variant="outline" size="sm" className={TAP}>Send for review</Button>}</div></TableCell>
              </TableRow>))}</TableBody></Table></CardContent>}
          </Card>
        ))}
      </div>
      <Card>
        <CardHeader><H2>Recording and consent</H2><CardDescription>What the AI receptionist says before a call is recorded. Recording stays off for every business until a Zella Voice owner confirms the wording was legally reviewed.</CardDescription>
          <CardAction><StatusBadge tone="warning">Not reviewed</StatusBadge></CardAction></CardHeader>
        <CardContent className="tw:grid tw:gap-3 tw:sm:grid-cols-2">
          <Field id="rec-en" label="English" hint="Not written yet."><Textarea id="rec-en" placeholder="For example: This call may be recorded so we can help you better." /></Field>
          <Field id="rec-es" label="Spanish" hint="Not written yet. Used when the caller speaks Spanish."><Textarea id="rec-es" placeholder="Por ejemplo: Esta llamada puede ser grabada." /></Field>
          <div className="tw:flex tw:items-center tw:gap-2 tw:sm:col-span-2"><Switch id="rec-ok" aria-label="Wording legally reviewed" disabled /><Label htmlFor="rec-ok">The wording was legally reviewed</Label>
            <span className="tw:text-xs tw:text-muted-foreground">Write both first.</span></div>
        </CardContent>
      </Card>
    </Frame>
  );
}

// ---------------------------------------------------------------- System
// platform_settings on production (20 Dec 2026), as words; keys are only known to the server
const KEYS = [["Vapi, the voice provider"], ["Telnyx, the phone carrier"], ["Resend, the email service"], ["Stripe, the payment service"], ["n8n, the automation workers"], ["Google and Microsoft calendar and mailbox apps"]];
const SWITCHES = [
  ["Money", [["Payments", true], ["Stop a business that doesn't pay", false]]],
  ["Calls and voice", [["Outbound AI calls", false], ["Voice samples in setup", true], ["Test calls in setup", false], ["Deleting recordings at Vapi, the voice provider", false], ["Checking call usage against Vapi", false], ["Ordering new phone numbers", false]]],
  ["Texts and email", [["Texts", false], ["Emails", false], ["Invitation emails", false], ["Marketing texts allowed", false], ["Text alerts on for new businesses", true]]],
  ["AI features", [["Call summaries", false], ["Knowledge suggestions", false], ["Spam checks by AI", false], ["Spam workflow", false], ["Reviews", false], ["Review replies by AI", false], ["Reading a business's website", false]]],
  ["Other", [["Handing work to n8n, the automation workers", true], ["Calendar sync", false], ["Locations pilot", false]]],
];
export function KitSettingsSystem() {
  const on = SWITCHES.flatMap(([, r]) => r).filter(([, v]) => v).length;
  const all = SWITCHES.flatMap(([, r]) => r).length;
  return (
    <Frame tab="system">
      <Alert><Icon name="info" size="sm" /><AlertTitle>Read only</AlertTitle>
        <AlertDescription>This tab shows how Zella Voice is set up. Switches are changed in AI and phone, Switches; keys are added on the server and never shown. <a href="/ai-phone/switches" className="tw:font-medium tw:text-foreground">Open AI and phone, Switches</a></AlertDescription></Alert>
      <div className="tw:grid tw:grid-cols-2 tw:gap-3 tw:lg:grid-cols-4">
        <Stat label="Environment" value="Production" /><Stat label="Switches on" value={`${on} of ${all}`} />
        <Stat label="Admins with two step sign in" value="1 of 2" note="Both are Zella Voice owners" /><Stat label="Tables with row security" value="312 of 312" />
      </div>
      <div className="tw:grid tw:gap-4 tw:lg:grid-cols-2">
        <Card className="tw:py-0"><CardHeader className="tw:pt-4"><H2>Provider keys</H2><CardDescription>Whether each key is added. Values never leave the server.</CardDescription></CardHeader>
          <CardContent className="tw:px-0"><Table><TableBody>{KEYS.map(([n]) => (
            <TableRow key={n}><TableCell className="tw:whitespace-normal">{n}</TableCell><TableCell className="tw:text-right"><StatusBadge tone="info">Checked on the server</StatusBadge></TableCell></TableRow>))}</TableBody></Table></CardContent></Card>
        <Card className="tw:py-0"><CardHeader className="tw:pt-4"><H2>Safety checks</H2><CardDescription>Checked daily. A problem raises an alert.</CardDescription></CardHeader>
          <CardContent className="tw:px-0"><Facts rows={[["Business tables open to every signed in person", "None"], ["Business tables anyone signed out can read", "None"], ["Rules that keep each business's data apart", "515"], ["App address for links sent to customers", "Not set"]]} /></CardContent></Card>
      </div>
      <Card className="tw:py-0"><CardHeader className="tw:pt-4"><H2>Feature switches</H2><CardDescription>Every on and off setting, in words.</CardDescription></CardHeader>
        <CardContent className="tw:grid tw:gap-x-6 tw:px-0 tw:lg:grid-cols-2">{SWITCHES.map(([g, rows]) => (
          <Table key={g}><TableHeader><TableRow><TableHead>{g}</TableHead><TableHead className="tw:text-right"><span className="tw:sr-only">State</span></TableHead></TableRow></TableHeader>
            <TableBody>{rows.map(([n, v]) => <TableRow key={n}><TableCell className="tw:whitespace-normal">{n}</TableCell><TableCell className="tw:text-right"><StatusBadge tone={v ? "success" : "neutral"}>{v ? "On" : "Off"}</StatusBadge></TableCell></TableRow>)}</TableBody></Table>))}
        </CardContent></Card>
      <div className="tw:grid tw:gap-4 tw:lg:grid-cols-2">
        <Card className="tw:py-0"><CardHeader className="tw:pt-4"><H2>Where events come in</H2><CardDescription>Services that send Zella Voice events. Each is checked on arrival.</CardDescription></CardHeader>
          <CardContent className="tw:px-0"><Facts rows={[["Telnyx, the phone carrier: texts and calls", "Shared secret"], ["Vapi, the voice provider: call results and tools", "Shared secret"], ["Resend, the email service: email events and replies", "Signature"],
            ["Stripe, the payment service", "Signature, each event once"], ["Meta: Facebook, Instagram, WhatsApp", "Signature"], ["Website forms", "Each business's form key"]]} /></CardContent></Card>
        <Card className="tw:py-0"><CardHeader className="tw:pt-4"><H2>Platform numbers</H2><CardDescription>Counted from real records.</CardDescription></CardHeader>
          <CardContent className="tw:px-0"><Facts rows={[["Businesses", "5"], ["In setup for over 7 days", "5"], ["Integrations connected", "0"], ["Open alerts", "7"]]} /></CardContent></Card>
      </div>
    </Frame>
  );
}

// ---------------------------------------------------------------- Your account
export function KitSettingsAccount() {
  return (
    <Frame tab="account">
      <div className="tw:grid tw:gap-4 tw:lg:grid-cols-2">
        <Card>
          <CardHeader><H2>Your profile</H2><CardDescription>Your name and picture, seen by other Zella Voice admins.</CardDescription></CardHeader>
          <CardContent className="tw:grid tw:gap-3 tw:sm:grid-cols-2">
            <Field id="yn" label="Name"><Input id="yn" className={TAP} placeholder="Your name" /></Field>
            <Field id="yz" label="Your time zone" hint="Times on every page show in this zone."><NativeSelect id="yz" className={TAP}><NativeSelectOption>Eastern Time</NativeSelectOption></NativeSelect></Field>
          </CardContent>
        </Card>
        <Card>
          <CardHeader><H2>Sign in and security</H2><CardDescription>Admins must use two step sign in.</CardDescription></CardHeader>
          <CardContent className="tw:px-0"><Facts rows={[["Two step sign in", <StatusBadge key="m" tone="success">On</StatusBadge>], ["Password", <Button key="p" variant="outline" size="sm" className={TAP}>Change</Button>],
            ["Signed in on other devices", <Button key="s" variant="outline" size="sm" className={TAP}>Sign out everywhere else</Button>]]} /></CardContent>
        </Card>
        <Card>
          <CardHeader><H2>Your notifications</H2><CardDescription>Platform alerts by email, for you only.</CardDescription>
            <CardAction><Switch aria-label="Alert emails" defaultChecked /></CardAction></CardHeader>
          <CardContent className="tw:text-sm tw:text-muted-foreground">Emails start once emails are on for Zella Voice.</CardContent>
        </Card>
        <Card>
          <CardHeader><H2>Appearance</H2><CardDescription>How the dashboard looks for you.</CardDescription></CardHeader>
          <CardContent className="tw:grid tw:gap-3 tw:sm:grid-cols-2">
            <Field id="th" label="Theme"><NativeSelect id="th" className={TAP}><NativeSelectOption>Match my device</NativeSelectOption><NativeSelectOption>Light</NativeSelectOption><NativeSelectOption>Dark</NativeSelectOption></NativeSelect></Field>
            <div className="tw:flex tw:items-center tw:gap-2 tw:self-end"><Switch id="ch" defaultChecked /><Label htmlFor="ch">Sound for new alerts</Label></div>
          </CardContent>
        </Card>
      </div>
      <Card><CardContent className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3">
        <div><div className="tw:font-medium">Admins, roles and what each can do</div><div className="tw:text-sm tw:text-muted-foreground">Moved to Security, Users and access, beside the list of admins.</div></div>
        <Button variant="outline" className={TAP}>Open Users and access</Button></CardContent></Card>
      <div><Button variant="outline" className={TAP}><Icon name="logout" size="sm" /> Sign out</Button></div>
    </Frame>
  );
}
