// Development only: the admin side of self sign-up for the owner's approval (/dev/mockups/admin-signup*), matching the
// Zella Voice architecture §10.21 (D-320, D-323, D-332). Every self sign-up waits here for a Zella Voice owner: no number
// is bought and nothing goes live until it is approved. New signups alert the owners at once, because the owner's
// screen promises "usually 5 to 10 minutes" (D-332), so the queue shows how long each one has waited. Approving needs an
// authenticator code. Declining refunds everything, setup fee included, and sends the reason (D-323). Built from the
// owner's shadcn UI Kit: a list page (cards over a table, stacked rows on a phone), a review page with section cards and
// a sticky decision card, side panels (Sheet) for changes and decline, and a dialog for the approval code. Example data
// only: made up businesses; owner phone numbers and emails are masked as the admin masks them.
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Checkbox } from "@/components/ui/checkbox";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Field, FieldDescription, FieldLabel } from "@/components/ui/field";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Sheet, SheetContent, SheetDescription, SheetFooter, SheetHeader, SheetTitle } from "@/components/ui/sheet";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Textarea } from "@/components/ui/textarea";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Spinner } from "@/components/ui/spinner";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Icon } from "@/Icon";
import { TAP } from "./signup/SignupParts.jsx";

const EMPTY = "\u2013";   // an empty value (decision 317)

// [business, industry, plan, submitted, waiting, risk flags in words, status]
const SIGNUPS = [
  ["Example Pipe Pros", "Plumbing", "Nova, monthly", "Today, 2:49 PM", ["warning", "Waiting 6 min"], [], ["info", "Waiting for review"]],
  ["Example Glow Studio", "Beauty & Salon", "Core, monthly", "Today, 2:41 PM", ["danger", "Waiting 14 min"], ["Card country differs from the business"], ["info", "Waiting for review"]],
  ["Example Cool Air", "HVAC", "Apex, yearly", "Today, 11:05 AM", ["neutral", EMPTY], ["Looks like an existing business"], ["warning", "Changes asked"]],
  ["Example Paws Care", "Pet Care & Veterinary", "Nova, yearly", "Dec 18, 9:12 AM", ["neutral", EMPTY], [], ["success", "Approved"]],
  ["Example Fresh Clean", "Cleaning Services", "Core, monthly", "Dec 17, 3:20 PM", ["neutral", EMPTY], ["Throwaway email address"], ["danger", "Declined, refunded"]],
];

function Flags({ flags }) {
  if (!flags.length) return <span className="tw:text-sm tw:text-muted-foreground">None</span>;
  return <span className="tw:flex tw:flex-wrap tw:gap-1">{flags.map((f) => <StatusBadge key={f} tone="warning">{f}</StatusBadge>)}</span>;
}

export function AdminSignups() {
  return (
    <>
      <div className="tw:mb-6 tw:flex tw:flex-wrap tw:items-end tw:justify-between tw:gap-3">
        <div><h1 className="tw:text-[length:var(--zella-text-page)] tw:font-semibold">New signups</h1><p className="tw:mt-1 tw:text-muted-foreground">Businesses that signed themselves up and paid. Nothing goes live and no number is bought until a Zella Voice owner approves. Owners see them within 5 to 10 minutes.</p></div>
        <NativeSelect defaultValue="waiting" aria-label="Show"><NativeSelectOption value="waiting">Waiting for review</NativeSelectOption><NativeSelectOption value="changes">Changes asked</NativeSelectOption><NativeSelectOption value="all">All</NativeSelectOption></NativeSelect>
      </div>
      <div className="tw:mb-6 tw:grid tw:gap-4 tw:sm:grid-cols-4">
        {[["Waiting for review", "2"], ["Longest wait", "14 min"], ["Changes asked", "1"], ["Approved this month", "1"]].map(([l, v]) => (
          <Card key={l} className="tw:gap-1 tw:py-4"><CardContent><div className="tw:text-sm tw:text-muted-foreground">{l}</div><div className="tw:text-[length:var(--zella-text-kpi)] tw:font-semibold">{v}</div></CardContent></Card>
        ))}
      </div>
      <Card>
        <CardContent className="tw:hidden tw:md:block">
          <Table>
            <TableHeader><TableRow><TableHead>Business</TableHead><TableHead>Plan</TableHead><TableHead>Submitted</TableHead><TableHead>Waiting</TableHead><TableHead>Risk flags</TableHead><TableHead>Status</TableHead><TableHead><span className="tw:sr-only">Open</span></TableHead></TableRow></TableHeader>
            <TableBody>
              {SIGNUPS.map(([b, ind, plan, when, wait, flags, st]) => (
                <TableRow key={b}>
                  <TableCell><div className="tw:font-medium">{b}</div><div className="tw:text-sm tw:text-muted-foreground">{ind}</div></TableCell>
                  <TableCell>{plan}</TableCell><TableCell>{when}</TableCell>
                  <TableCell>{wait[1] === EMPTY ? <span aria-label="Not waiting">{EMPTY}</span> : <StatusBadge tone={wait[0]}>{wait[1]}</StatusBadge>}</TableCell>
                  <TableCell><Flags flags={flags} /></TableCell>
                  <TableCell><StatusBadge tone={st[0]}>{st[1]}</StatusBadge></TableCell>
                  <TableCell className="tw:text-right"><Button variant="outline" className={TAP}>Review</Button></TableCell>
                </TableRow>
              ))}
            </TableBody>
          </Table>
        </CardContent>
        <CardContent className="tw:divide-y tw:divide-border tw:md:hidden">
          {SIGNUPS.map(([b, ind, plan, when, wait, flags, st]) => (
            <div key={b} className="tw:grid tw:gap-2 tw:py-3">
              <div className="tw:flex tw:items-start tw:justify-between tw:gap-2"><div><div className="tw:font-medium">{b}</div><div className="tw:text-sm tw:text-muted-foreground">{ind}, {plan}</div></div><StatusBadge tone={st[0]}>{st[1]}</StatusBadge></div>
              <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2"><span className="tw:text-sm tw:text-muted-foreground">{when}</span>{wait[1] === EMPTY ? null : <StatusBadge tone={wait[0]}>{wait[1]}</StatusBadge>}</div>
              {flags.length ? <Flags flags={flags} /> : null}
              <Button variant="outline" className={TAP}>Review</Button>
            </div>
          ))}
        </CardContent>
      </Card>
    </>
  );
}

const SECTIONS = [
  ["Business", [["Name", "Example Pipe Pros"], ["Industry", "Plumbing"], ["Address", "100 Example Street, Austin, TX 78701"], ["Time zone", "Central Time"], ["Website", "examplepipepros.com"], ["Locations", "One"]]],
  ["Owner", [["Name", "Alex Rivera"], ["Email", "a•••@example.com, confirmed with a code"], ["Consents", "Terms, Privacy and how calls are handled, Today, 2:12 PM"]]],
  ["AI receptionist", [["Name and voice", "Ava, Marissa's voice"], ["Languages", "English"], ["Greeting", "Thanks for calling Example Pipe Pros, this is Ava. Is this an emergency, or can I help you book a visit?"], ["Services", "5, imported from their website"], ["Common questions", "3 answers"]]],
  ["Plan and payment", [["Plan", "Nova, monthly, $499/mo"], ["Setup fee", "$349"], ["Add-ons", "Call recordings and transcripts, Website and Google leads"], ["Paid", "$886 today, card ending 4242"], ["Automatic payment", "On, agreed Today, 2:31 PM"]]],
  ["Phone", [["Choice", "Keep my number and forward calls"], ["Their number", "•••0142"], ["Phone company", "AT&T"], ["Zella Voice number", "Bought only at approval"]]],
  ["Test call", [["Made", "Yes, 1 call, 1:12, Today, 2:47 PM"], ["Recommended", "Not required"]]],
];

function IdCard() {
  return (
    <Card className="tw:gap-3">
      <CardHeader><CardTitle>Photo ID</CardTitle><CardDescription>Driver's license, uploaded Today, 2:40 PM. Only Zella Voice owners can open it.</CardDescription><CardAction><Button variant="outline" className={TAP}><Icon name="open_in_full" size="sm" />Open</Button></CardAction></CardHeader>
      <CardContent className="tw:grid tw:gap-3 tw:sm:grid-cols-2">
        {["Front", "Back"].map((s) => (
          <div key={s} className="tw:grid tw:h-[120px] tw:place-items-center tw:rounded-[var(--zella-radius-md)] tw:border tw:border-border tw:bg-[var(--zella-subtle)] tw:text-sm tw:text-muted-foreground"><span className="tw:flex tw:items-center tw:gap-2"><Icon name="visibility_off" size="sm" />{s}, hidden until opened</span></div>
        ))}
        <p className="tw:flex tw:items-center tw:gap-2 tw:text-sm tw:sm:col-span-2"><Icon name="check_circle" size="sm" className="tw:text-[var(--zella-success)]" />Name on the ID matches the account.</p>
      </CardContent>
    </Card>
  );
}

// The AI model the business gets (owner, 21 Dec 2026): the Zella Voice owner chooses it when approving, from the same
// approved list the Create Business wizard uses, labelled the same way (business/aiModel.js modelRows). Production's list
// (read only, 21 Dec 2026) has one voice model, the platform default; the last row is an example of a model whose test
// calls haven't run yet (it can't be chosen). Labels only here, with no model names (the rule for code and docs): the
// build reads the list and its names from the server.
const DEFAULT_MODEL = "the approved voice model";
const MODEL_ROWS = [
  { value: "", label: `Platform default (${DEFAULT_MODEL})`, badge: "Default", selectable: true },
  { value: "approved", label: "The approved voice model", badge: "Passed Dec 12, 2026", selectable: true },
  { value: "example", label: "Another model from the approved list", badge: "Test calls not run yet", selectable: false },
];
const MODEL_PICKED = MODEL_ROWS[0];

function ModelSelect({ open = false }) {
  return (
    <Field>
      <FieldLabel htmlFor="ai-model">AI model for this business</FieldLabel>
      <Select defaultValue="default" defaultOpen={open}>
        <SelectTrigger id="ai-model" className="tw:h-11 tw:w-full" aria-required="true"><SelectValue /></SelectTrigger>
        <SelectContent position="popper">
          {MODEL_ROWS.map((r) => (
            <SelectItem key={r.value || "default"} value={r.value || "default"} disabled={!r.selectable} className="tw:min-h-[var(--zella-tap-min)]">
              <span className="tw:grid"><span>{r.label}</span><span className="tw:text-xs tw:text-muted-foreground">{r.badge}</span></span>
            </SelectItem>
          ))}
        </SelectContent>
      </Select>
      <FieldDescription>Ava uses this model to understand callers and decide what to do. Required.</FieldDescription>
    </Field>
  );
}

// After Approve (D-336, ARCHITECTURE §10.21.6): one provisioning job runs every step in order, and the review shows each
// step's state in words. Done has a check, Working a spinner, Waiting names the switch that is off (neutral, never red,
// picked up again by itself when the switch is turned on), Failed is red with the reason and Try again.
const PROVISION = [
  ["content_copy", "Copy the details into the business", "Business, Teach Ava cards, voice and plan"],
  ["call", "Buy the phone number", "Telnyx, the phone carrier: (512) 555 0188"],
  ["support_agent", "Create the receptionist", `Vapi, the voice provider, with the Cartesia voice Marissa and ${DEFAULT_MODEL}`],
  ["link", "Link the number to the receptionist", "So calls to (512) 555 0188 reach Ava"],
  ["sms", "Texting profile and registration", "Telnyx: the business's own texting profile, registration started"],
  ["bolt", "Turn on the automations for the plan", "n8n, the automation workers: Nova's 12 automations"],
  ["payments", "Confirm the subscription and automatic payment", "Stripe, the payment service: Nova monthly, automatic payment on"],
  ["mail", "Welcome email", "Resend, the email service, to a•••@example.com"],
  ["fact_check", "Go live checks and test calls", "Two test calls on the real line"],
  ["shield_lock", "Owner offered two step sign in (optional)", "Offered before the owner first opens the CRM. Never holds up going live"],
];

// variant: "working" (mid way), "waiting" (a step waits for a switch), "failed" (a step failed, Try again)
function stepStates(variant) {
  if (variant === "working") return ["done", "done", "done", "working", "queued", "queued", "queued", "queued", "queued", "optional"];
  if (variant === "waiting") return ["done", "waiting:phone number buying", "done", "queued", "queued", "done", "done", "waiting:sending emails", "queued", "optional"];
  return ["done", "done", "failed", "queued", "done", "done", "done", "done", "queued", "optional"];
}

function StepState({ state }) {
  if (state === "done") return <StatusBadge tone="success"><Icon name="check" size="sm" />Done</StatusBadge>;
  if (state === "working") return <StatusBadge tone="info"><Spinner />Working</StatusBadge>;
  if (state === "queued") return <StatusBadge tone="neutral">Next</StatusBadge>;
  if (state === "optional") return <StatusBadge tone="neutral">Optional</StatusBadge>;
  if (state === "failed") return <StatusBadge tone="danger"><Icon name="error" size="sm" />Failed</StatusBadge>;
  return <StatusBadge tone="neutral"><Icon name="schedule" size="sm" />Waiting</StatusBadge>;
}

export function ProvisionPanel({ variant = "working" }) {
  const states = stepStates(variant);
  const done = states.filter((x) => x === "done").length;
  return (
    <Card className="tw:gap-3">
      <CardHeader>
        <CardTitle>Setting up Example Pipe Pros</CardTitle>
        <CardDescription>Approved by you today at 3:02 PM. Every step runs on its own, in this order. {done} of {PROVISION.length} done.</CardDescription>
        <CardAction>{variant === "failed" ? <StatusBadge tone="danger">Needs you</StatusBadge> : variant === "waiting" ? <StatusBadge tone="neutral">Waiting for switches</StatusBadge> : <StatusBadge tone="info">Working</StatusBadge>}</CardAction>
      </CardHeader>
      <CardContent>
        <ol className="tw:divide-y tw:divide-border tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border">
          {PROVISION.map(([icon, t, d], i) => {
            const st = states[i];
            const waitFor = st.startsWith("waiting:") ? st.slice(8) : null;
            return (
              <li key={t} className={`tw:grid tw:min-h-[var(--zella-tap-min)] tw:grid-cols-[auto_minmax(0,1fr)_auto] tw:items-center tw:gap-3 tw:px-4 tw:py-3 ${st === "failed" ? "tw:bg-[var(--zella-danger-bg)]" : ""}`}>
                <span className={`tw:grid tw:size-9 tw:place-items-center tw:rounded-full ${st === "done" ? "tw:bg-[var(--zella-success-bg)] tw:text-[var(--zella-success)]" : st === "failed" ? "tw:bg-card tw:text-[var(--zella-danger)]" : "tw:bg-[var(--zella-subtle)] tw:text-muted-foreground"}`}><Icon name={st === "done" ? "check" : icon} size="sm" /></span>
                <span className="tw:min-w-0">
                  <span className="tw:block tw:font-medium">{i + 1}. {t}</span>
                  <span className="tw:block tw:text-sm tw:text-muted-foreground">{d}</span>
                  {waitFor ? <span className="tw:mt-1 tw:block tw:text-sm">Waiting for {waitFor} to be switched on. It carries on by itself when it is.</span> : null}
                  {st === "failed" ? <span className="tw:mt-1 tw:block tw:text-sm tw:text-[var(--zella-danger)]">Vapi, the voice provider, didn't answer after 3 tries. Nothing was charged twice. The steps that need it are paused.</span> : null}
                </span>
                <span className="tw:flex tw:flex-col tw:items-end tw:gap-2">
                  <StepState state={st} />
                  {st === "failed" ? <Button size="sm" className={TAP}><Icon name="refresh" size="sm" />Try again</Button> : null}
                </span>
              </li>
            );
          })}
        </ol>
      </CardContent>
      <CardFooter className="tw:text-sm tw:text-muted-foreground">The owner sees "Ava is getting ready" until every step is done, then "Ava is live".</CardFooter>
    </Card>
  );
}

// changes: the Ask for changes panel open; decline: the Decline panel open; approve: the authenticator code dialog open
export function AdminSignupReview({ changes = false, decline = false, approve = false, provision, modelOpen = false }) {
  return (
    <>
      <div className="tw:mb-6 tw:flex tw:flex-wrap tw:items-start tw:justify-between tw:gap-3">
        <div>
          <Button variant="ghost" className={`tw:-ml-3 ${TAP}`}><Icon name="arrow_back" size="sm" />New signups</Button>
          <h1 className="tw:mt-1 tw:text-[length:var(--zella-text-page)] tw:font-semibold">Example Pipe Pros</h1>
          <p className="tw:mt-1 tw:text-muted-foreground">Submitted today at 2:49 PM, Central Time. Paid, ID sent, phone chosen, notifications set, test call made.</p>
        </div>
        <span className="tw:flex tw:flex-wrap tw:gap-2">{provision ? <StatusBadge tone="success">Approved</StatusBadge> : <><StatusBadge tone="warning">Waiting 6 min</StatusBadge><StatusBadge tone="info">Waiting for review</StatusBadge></>}</span>
      </div>
      <div className="tw:grid tw:gap-6 tw:lg:grid-cols-[minmax(0,1fr)_360px]">
        <div className="tw:grid tw:gap-4">
          {provision ? <ProvisionPanel variant={provision} /> : null}
          {SECTIONS.slice(0, 2).map(([t, rows]) => <Section key={t} t={t} rows={rows} />)}
          <IdCard />
          {SECTIONS.slice(2).map(([t, rows]) => <Section key={t} t={t} rows={rows} />)}
        </div>
        <div className="tw:grid tw:h-fit tw:gap-4 tw:lg:sticky tw:lg:top-24">
          <Card className="tw:gap-3">
            <CardHeader><CardTitle>Risk flags</CardTitle></CardHeader>
            <CardContent className="tw:text-sm">None found. Email confirmed, card country matches, no similar business.</CardContent>
          </Card>
          {provision ? (
            <Card className="tw:gap-3">
              <CardHeader><CardTitle>Decision</CardTitle><CardDescription>Approved by you today at 3:02 PM, with your authenticator code. AI model: {DEFAULT_MODEL}, the platform default.</CardDescription></CardHeader>
              <CardContent className="tw:text-sm">The business goes live by itself when every step is done.</CardContent>
            </Card>
          ) : null}
          {provision ? null : <Card>
            <CardHeader><CardTitle>Decision</CardTitle><CardDescription>Approving buys the held number (512) 555 0188, creates Ava, runs the go live checks and tells the owner they're live.</CardDescription></CardHeader>
            <CardContent className="tw:grid tw:gap-2 tw:text-sm">
              {["ID matches the owner's name", "Business is real and in an open industry", "Answers are safe to say on calls"].map((c) => (
                <label key={c} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:items-center tw:gap-3"><Checkbox defaultChecked />{c}</label>
              ))}
            </CardContent>
            <CardContent className="tw:border-t tw:pt-4"><ModelSelect open={modelOpen} /></CardContent>
            <CardFooter className="tw:grid tw:gap-2">
              <Button className={TAP}><Icon name="check_circle" size="sm" />Approve</Button>
              <Button variant="outline" className={TAP}><Icon name="edit_note" size="sm" />Ask for changes</Button>
              <Button variant="ghost" className={`tw:text-[var(--zella-danger)] ${TAP}`}><Icon name="block" size="sm" />Decline</Button>
            </CardFooter>
          </Card>}
        </div>
      </div>
      <Dialog open={approve}>
        <DialogContent className="tw:sm:max-w-[440px]">
          <DialogHeader><DialogTitle>Approve Example Pipe Pros?</DialogTitle><DialogDescription>Ava will use {MODEL_PICKED.label}. Approving buys the number and turns Ava on. Enter the 6 digit code from your authenticator app.</DialogDescription></DialogHeader>
          <div className="tw:flex tw:justify-center tw:gap-2" role="group" aria-label="Authenticator code">
            {["2", "9", "1", "4", "", ""].map((d, i) => (
              <span key={i} className={`tw:grid tw:h-14 tw:w-12 tw:place-items-center tw:rounded-[var(--zella-radius-md)] tw:border tw:bg-card tw:text-2xl tw:font-semibold ${i === 4 ? "tw:border-[var(--zella-live)] tw:ring-1 tw:ring-[var(--zella-live)]" : "tw:border-[var(--zella-border-strong)]"}`}>{d}</span>
            ))}
          </div>
          <DialogFooter className="tw:grid tw:grid-cols-2 tw:gap-2"><Button variant="outline" className={TAP}>Cancel</Button><Button className={TAP} disabled>Approve</Button></DialogFooter>
        </DialogContent>
      </Dialog>
      <Sheet open={changes}>
        <SheetContent side="right" className="tw:w-full tw:sm:max-w-[480px]">
          <SheetHeader><SheetTitle>Ask Example Pipe Pros for changes</SheetTitle><SheetDescription>They get an email and see what to fix when they sign in. The signup waits until they send it back.</SheetDescription></SheetHeader>
          <div className="tw:grid tw:gap-4 tw:px-4">
            <div className="tw:grid tw:gap-2 tw:text-sm">
              <div className="tw:font-semibold">What to fix</div>
              {[["Photo ID", false], ["Your business", true], ["AI receptionist answers", true], ["Phone", false], ["Notifications", false]].map(([c, on]) => (
                <label key={c} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:items-center tw:gap-3"><Checkbox defaultChecked={on} />{c}</label>
              ))}
            </div>
            <Field><FieldLabel htmlFor="chg-msg">Message to the business</FieldLabel><Textarea id="chg-msg" rows={5} defaultValue="Thanks for signing up. Please add your after hours emergency answer and the legal name of your business, then send it back." /><FieldDescription>10 to 1,000 characters. Kept in the audit log.</FieldDescription></Field>
          </div>
          <SheetFooter className="tw:grid tw:grid-cols-2 tw:gap-2"><Button variant="outline" className={TAP}>Cancel</Button><Button className={TAP}>Send</Button></SheetFooter>
        </SheetContent>
      </Sheet>
      <Sheet open={decline}>
        <SheetContent side="right" className="tw:w-full tw:sm:max-w-[480px]">
          <SheetHeader><SheetTitle>Decline Example Pipe Pros?</SheetTitle><SheetDescription>The signup ends. No number is bought and Ava is never turned on.</SheetDescription></SheetHeader>
          <div className="tw:grid tw:gap-4 tw:px-4">
            <div className="tw:rounded-[var(--zella-radius-md)] tw:border tw:border-[var(--zella-warning-border)] tw:bg-[var(--zella-warning-bg)] tw:p-3 tw:text-sm">
              <div className="tw:font-semibold">Full refund of $886 will start</div>
              <div className="tw:text-[var(--zella-text-2)]">Everything they paid, the $349 setup fee included, back to the card ending 4242. It usually shows in 5 to 10 business days.</div>
            </div>
            <Field><FieldLabel htmlFor="dec-why">Reason, sent to the business</FieldLabel><Textarea id="dec-why" rows={5} defaultValue="We couldn't confirm that the photo ID matches the business owner. You're welcome to sign up again with a matching ID." /><FieldDescription>10 to 1,000 characters. Emailed to them and kept in the audit log.</FieldDescription></Field>
          </div>
          <SheetFooter className="tw:grid tw:grid-cols-2 tw:gap-2"><Button variant="outline" className={TAP}>Cancel</Button><Button variant="destructive" className={TAP}>Decline and refund</Button></SheetFooter>
        </SheetContent>
      </Sheet>
    </>
  );
}

function Section({ t, rows }) {
  return (
    <Card className="tw:gap-3">
      <CardHeader><CardTitle>{t}</CardTitle></CardHeader>
      <CardContent><dl className="tw:grid tw:gap-2 tw:text-sm">{rows.map(([k, v]) => <div key={k} className="tw:grid tw:grid-cols-[160px_minmax(0,1fr)] tw:gap-2"><dt className="tw:text-muted-foreground">{k}</dt><dd>{v}</dd></div>)}</dl></CardContent>
    </Card>
  );
}
