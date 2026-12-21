// Development only: mock-ups for the owner's approval (owner, 21 Dec 2026): "if a customer faces issues while signing up
// they can reach us, and every business that starts signing up should show on the admin dashboard as a draft so we can
// continue it from our side". Static screens with example data, built from the owner's shadcn UI Kit and the real
// sign-up frame's look (signup/SignupFrame.jsx). Nothing here is wired to the server.
//   /dev/mockups/draft-help, draft-help-finish, draft-help-sent   the customer's Help panel on a sign-up step
//   /dev/mockups/draft-admin-list                                the admin's Sign-ups page, Drafts tab
//   /dev/mockups/draft-admin-continue[-reveal|-delete|-sent]      the admin's draft page, "Continue this sign-up"
//   /dev/mockups/draft-customer-filled                           the customer after our team filled in some steps
// Rules kept: no phone numbers on the admin list (the callback number shows only inside a draft, behind Show, and the
// reveal is logged); things only the business may do stay locked for our team (Terms and consent, ID, card, test call).
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import {
  AlertDialog, AlertDialogAction, AlertDialogCancel, AlertDialogContent, AlertDialogDescription, AlertDialogFooter,
  AlertDialogHeader, AlertDialogTitle,
} from "@/components/ui/alert-dialog";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Field, FieldDescription, FieldLabel } from "@/components/ui/field";
import { Input } from "@/components/ui/input";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Progress } from "@/components/ui/progress";
import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group";
import { Separator } from "@/components/ui/separator";
import { Sheet, SheetContent, SheetDescription, SheetFooter, SheetHeader, SheetTitle } from "@/components/ui/sheet";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Textarea } from "@/components/ui/textarea";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { STEPS } from "../signup/signupModel";

const TAP = "tw:min-h-[var(--zella-tap-min)]";
const EMPTY = "\u2013";   // an empty value (decision 317)

// ---------------------------------------------------------------------------------------------------------------------
// The customer's side: the real sign-up frame's top bar, with Help opening a panel instead of an email link

function Tracker({ n }) {
  return (
    <ol className="tw:hidden tw:items-center tw:gap-1 tw:xl:flex" aria-label="Signup steps">
      {STEPS.map((s) => {
        const state = s.n < n ? "done" : s.n === n ? "now" : "next";
        return (
          <li key={s.key} className="tw:flex tw:items-center tw:gap-1">
            <span className={`tw:grid tw:size-6 tw:place-items-center tw:rounded-full tw:text-xs tw:font-semibold ${state === "done" ? "tw:bg-primary tw:text-primary-foreground" : state === "now" ? "tw:bg-[var(--zella-primary)] tw:text-[var(--zella-on-primary)] tw:ring-2 tw:ring-[var(--zella-live)] tw:ring-offset-1 tw:ring-offset-card" : "tw:border tw:border-border tw:text-muted-foreground"}`}>
              {state === "done" ? <Icon name="check" size="sm" /> : s.n}
            </span>
            <span className={`tw:text-sm ${state === "now" ? "tw:font-semibold" : "tw:text-muted-foreground"}`}>{s.label}</span>
            {s.n < STEPS.length ? <span aria-hidden="true" className="tw:mx-0.5 tw:h-px tw:w-3 tw:bg-border" /> : null}
          </li>
        );
      })}
    </ol>
  );
}

function CustomerTop({ n, helpOpen }) {
  return (
    <header className="tw:sticky tw:top-0 tw:z-10 tw:border-b tw:border-border tw:bg-card">
      <div className="tw:mx-auto tw:flex tw:max-w-[1280px] tw:items-center tw:justify-between tw:gap-3 tw:px-4 tw:py-3 tw:lg:px-6">
        <img src="/brand/zella-voice-logo-sidebar.png" alt="Zella Voice" className="tw:h-8 tw:w-auto" />
        <Tracker n={n} />
        <Button variant={helpOpen ? "secondary" : "ghost"} className={TAP}><Icon name="help" size="sm" />Need help?</Button>
      </div>
    </header>
  );
}

// the Teach Ava step behind the Help panel, as the business sees it today
function TeachBehind() {
  return (
    <main className="tw:mx-auto tw:max-w-[768px] tw:px-4 tw:pb-36 tw:pt-8 tw:lg:pt-12">
      <Card className="tw:shadow-none">
        <CardHeader>
          <div className="tw:mb-1 tw:flex tw:justify-between tw:text-xs tw:text-muted-foreground"><span>Step 4 of 9</span><span>Teach Ava</span></div>
          <Progress value={44} className="tw:h-1.5" />
          <div className="tw:mb-3 tw:mt-1 tw:text-xs tw:text-muted-foreground">About 6 minutes left</div>
          <h1 className="tw:text-[length:var(--zella-text-page)] tw:font-semibold tw:tracking-tight">What do callers ask most?</h1>
          <p className="tw:text-base tw:text-muted-foreground">Give Ava up to 3 questions and your answers. You can add more later.</p>
        </CardHeader>
        <CardContent className="tw:grid tw:gap-4">
          <Field><FieldLabel>Question 1</FieldLabel><Input defaultValue="Do you charge for estimates?" /></Field>
          <Field><FieldLabel>Your answer</FieldLabel><Textarea defaultValue="" placeholder="For example: Estimates are free within 20 miles." /></Field>
        </CardContent>
        <CardFooter className="tw:justify-between"><Button variant="outline" className={TAP}><Icon name="arrow_back" size="sm" />Back</Button><Button className={`tw:min-w-[140px] ${TAP}`}>Continue<Icon name="arrow_forward" size="sm" /></Button></CardFooter>
      </Card>
    </main>
  );
}

function Choice({ value, title, text }) {
  return (
    <label htmlFor={`help-${value}`} className="tw:flex tw:cursor-pointer tw:gap-3 tw:rounded-[var(--zella-radius-md)] tw:border tw:border-border tw:p-3 tw:has-[[data-state=checked]]:border-[var(--zella-primary)] tw:has-[[data-state=checked]]:bg-[var(--zella-primary-soft)]">
      <RadioGroupItem value={value} id={`help-${value}`} className="tw:mt-1" />
      <span className="tw:grid tw:gap-0.5"><span className="tw:font-medium">{title}</span><span className="tw:text-sm tw:text-muted-foreground">{text}</span></span>
    </label>
  );
}

function HelpForm({ kind }) {
  return (
    <div className="tw:grid tw:gap-5 tw:px-4">
      <RadioGroup defaultValue={kind} className="tw:grid tw:gap-2">
        <Choice value="ask" title="Ask Zella Voice a question" text="Stuck on a step, or not sure what to pick? A person replies." />
        <Choice value="finish" title="Ask Zella Voice to finish this for me" text="Our team fills in your business, Teach Ava, voice and phone choices. You check them and submit." />
      </RadioGroup>
      {kind === "finish" ? (
        <Alert>
          <Icon name="lock" size="sm" />
          <AlertTitle>Only you can do these</AlertTitle>
          <AlertDescription>Agree to the terms, upload your photo ID and authorize your card. We'll leave them for you and send you a link when the rest is ready.</AlertDescription>
        </Alert>
      ) : null}
      <Field>
        <FieldLabel htmlFor="help-msg">{kind === "finish" ? "Anything we should know?" : "What can we help with?"}</FieldLabel>
        <Textarea id="help-msg" rows={4} defaultValue={kind === "finish" ? "We're a 3 person plumbing shop. Our website has our services and prices." : "I'm not sure what to write for emergencies. We do 24 hour calls on weekends only."} />
        <FieldDescription>Please don't send card numbers or passwords.</FieldDescription>
      </Field>
      <Field>
        <FieldLabel>How should we reach you?</FieldLabel>
        <RadioGroup defaultValue="call" className="tw:grid tw:gap-2">
          <label className={`tw:flex tw:items-center tw:gap-3 ${TAP}`}><RadioGroupItem value="email" />Email me at a•••@example.com</label>
          <label className={`tw:flex tw:items-center tw:gap-3 ${TAP}`}><RadioGroupItem value="call" />Call me back</label>
        </RadioGroup>
        <Input type="tel" aria-label="Phone number for the call back" defaultValue="(512) 555 0142" className="tw:h-11" />
        <FieldDescription>We call between 8 AM and 8 PM your time. Our reply also shows here when you come back.</FieldDescription>
      </Field>
    </div>
  );
}

function HelpSent({ kind }) {
  return (
    <div className="tw:grid tw:gap-4 tw:px-4 tw:text-center">
      <span aria-hidden="true" className="tw:mx-auto tw:grid tw:size-14 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-success-bg)] tw:text-[var(--zella-success)]"><Icon name="check" /></span>
      <h2 className="tw:text-lg tw:font-semibold">{kind === "finish" ? "We'll take it from here" : "Message sent"}</h2>
      <p className="tw:text-muted-foreground">{kind === "finish"
        ? "A person from Zella Voice will call you back within about 10 minutes, then fill in your steps. Everything you've entered is kept."
        : "A person from Zella Voice will call you back within about 10 minutes. You can keep going in the meantime; everything is saved."}</p>
      <Card className="tw:gap-1 tw:py-3 tw:text-left tw:shadow-none"><CardContent className="tw:grid tw:gap-1 tw:text-sm">
        <div className="tw:flex tw:justify-between"><span className="tw:text-muted-foreground">Sent</span><span>Today, 2:41 PM</span></div>
        <div className="tw:flex tw:justify-between"><span className="tw:text-muted-foreground">We'll call</span><span>•••0142</span></div>
      </CardContent></Card>
    </div>
  );
}

// state: "form" (ask), "finish" (finish this for me), "sent"
export function DraftHelp({ state = "form" }) {
  const kind = state === "finish" ? "finish" : "ask";
  return (
    <div className="zv tw:min-h-screen tw:bg-[var(--zella-bg)] tw:text-foreground">
      <CustomerTop n={4} helpOpen />
      <TeachBehind />
      <Sheet open modal={false}>
        <SheetContent side="right" className="tw:w-full tw:overflow-y-auto tw:sm:max-w-[440px]" onInteractOutside={(e) => e.preventDefault()}>
          <SheetHeader>
            <SheetTitle>Need help?</SheetTitle>
            <SheetDescription>A person from Zella Voice replies within about 10 minutes, any time of day.</SheetDescription>
          </SheetHeader>
          {state === "sent" ? <HelpSent kind="finish" /> : <HelpForm kind={kind} />}
          <SheetFooter>
            {state === "sent"
              ? <Button className={TAP}>Back to my sign-up</Button>
              : <><Button className={TAP}>{kind === "finish" ? "Ask Zella Voice to finish" : "Send"}</Button><Button variant="outline" className={TAP}>Cancel</Button></>}
          </SheetFooter>
        </SheetContent>
      </Sheet>
    </div>
  );
}

// ---------------------------------------------------------------------------------------------------------------------
// The admin side: Sign-ups with a Drafts tab, and the draft page

// [business, industry, email, step n, last active, chips [tone, word], help]
const DRAFTS = [
  ["Example Pipe Pros", "Plumbing", "a•••@example.com", 4, "Today, 2:41 PM", [["danger", "Finish for me"]], "Waiting 6 min"],
  ["Example Glow Studio", "Beauty & Salon", "m•••@example.com", 9, "Today, 2:30 PM", [["warning", "Help asked"], ["success", "Card held"], ["neutral", "Hold ends Dec 27"]], "Waiting 17 min"],
  ["Example Cool Air", "HVAC", "j•••@example.com", 9, "Today, 11:05 AM", [["success", "Card held"], ["warning", "Hold ends Dec 23"], ["neutral", "Reminder sent"]], null],
  [null, null, "k•••@example.com", 3, "Yesterday, 6:12 PM", [["neutral", "Not paid"], ["neutral", "Reminder sent"]], null],
  ["Example Paws Care", "Pet Care & Veterinary", "r•••@example.com", 6, "Dec 19, 9:12 AM", [["neutral", "Not paid"]], null],
];

function StepProgress({ n }) {
  return (
    <div className="tw:grid tw:min-w-[160px] tw:gap-1">
      <span className="tw:text-sm">Step {n} of 9, {STEPS[n - 1].label}</span>
      <Progress value={(n / 9) * 100} aria-label={`Step ${n} of 9`} className="tw:h-1.5" />
    </div>
  );
}

const Chips = ({ chips }) => <span className="tw:flex tw:flex-wrap tw:gap-1">{chips.map(([t, w]) => <StatusBadge key={w} tone={t}>{w}</StatusBadge>)}</span>;

export function DraftAdminList() {
  return (
    <>
      <div className="tw:mb-4 tw:flex tw:flex-wrap tw:items-end tw:justify-between tw:gap-3">
        <div><h1 className="tw:text-[length:var(--zella-text-page)] tw:font-semibold">Sign-ups</h1><p className="tw:mt-1 tw:text-muted-foreground">Every business that has started signing up. Help requests come first.</p></div>
      </div>
      <Tabs defaultValue="drafts" className="tw:mb-4">
        <TabsList><TabsTrigger value="review" className={TAP}>Waiting for review (2)</TabsTrigger><TabsTrigger value="drafts" className={TAP}>Drafts (5)</TabsTrigger><TabsTrigger value="done" className={TAP}>Decided</TabsTrigger></TabsList>
      </Tabs>
      <div className="tw:mb-4 tw:grid tw:gap-4 tw:sm:grid-cols-4">
        {[["Help asked", "2", "Longest wait 17 min"], ["Card held, not submitted", "2", "First hold ends Dec 23"], ["Not paid", "2", "Removed after 30 days"], ["Started this week", "9", EMPTY]].map(([l, v, s]) => (
          <Card key={l} className="tw:gap-1 tw:py-4"><CardContent><div className="tw:text-sm tw:text-muted-foreground">{l}</div><div className="tw:text-[length:var(--zella-text-kpi)] tw:font-semibold">{v}</div><div className="tw:text-xs tw:text-muted-foreground">{s}</div></CardContent></Card>
        ))}
      </div>
      <div className="tw:mb-3 tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2">
        <Tabs defaultValue="all"><TabsList><TabsTrigger value="all" className={TAP}>All</TabsTrigger><TabsTrigger value="help" className={TAP}>Help asked</TabsTrigger><TabsTrigger value="unpaid" className={TAP}>Not paid</TabsTrigger><TabsTrigger value="held" className={TAP}>Card held</TabsTrigger></TabsList></Tabs>
        <Input aria-label="Search drafts" placeholder="Search by business or email" className="tw:h-11 tw:w-[260px]" />
      </div>
      <Card>
        <CardContent className="tw:hidden tw:md:block">
          <Table>
            <TableHeader><TableRow><TableHead>Business</TableHead><TableHead>Email</TableHead><TableHead>Reached</TableHead><TableHead>Last active</TableHead><TableHead>Status</TableHead><TableHead><span className="tw:sr-only">Open</span></TableHead></TableRow></TableHeader>
            <TableBody>
              {DRAFTS.map(([b, ind, email, n, when, chips, help]) => (
                <TableRow key={email}>
                  <TableCell><div className="tw:font-medium">{b ?? <span className="tw:text-muted-foreground">Not named yet</span>}</div><div className="tw:text-sm tw:text-muted-foreground">{ind ?? EMPTY}</div></TableCell>
                  <TableCell>{email}</TableCell>
                  <TableCell><StepProgress n={n} /></TableCell>
                  <TableCell>{when}</TableCell>
                  <TableCell><div className="tw:grid tw:justify-items-start tw:gap-1">{help ? <StatusBadge tone="danger">{help}</StatusBadge> : null}<Chips chips={chips} /></div></TableCell>
                  <TableCell className="tw:text-right"><Button variant={help ? "default" : "outline"} className={TAP}>Continue</Button></TableCell>
                </TableRow>
              ))}
            </TableBody>
          </Table>
        </CardContent>
        <CardContent className="tw:divide-y tw:divide-border tw:md:hidden">
          {DRAFTS.map(([b, , email, n, when, chips, help]) => (
            <div key={email} className="tw:grid tw:gap-2 tw:py-3">
              <div className="tw:flex tw:justify-between tw:gap-2"><div><div className="tw:font-medium">{b ?? "Not named yet"}</div><div className="tw:text-sm tw:text-muted-foreground">{email}, {when}</div></div></div>
              <StepProgress n={n} />
              <div className="tw:flex tw:flex-wrap tw:gap-1">{help ? <StatusBadge tone="danger">{help}</StatusBadge> : null}<Chips chips={chips} /></div>
              <Button variant="outline" className={TAP}>Continue</Button>
            </div>
          ))}
        </CardContent>
      </Card>
    </>
  );
}

// [step label, who, state tone, state word, summary]
const DRAFT_STEPS = [
  ["Account", "business", "success", "Done by the business", "Email confirmed with a code, Today, 2:12 PM"],
  ["Your calls (Terms and consent)", "locked", "success", "Done by the business", "Agreed Today, 2:14 PM"],
  ["Business", "team", "info", "Filled in by Zella Voice", "Example Pipe Pros, Plumbing, Austin, TX, Central Time"],
  ["Teach Ava", "team", "warning", "In progress", "Quick questions 1 of 3; services and prices 5 from their website"],
  ["Receptionist", "team", "neutral", "Not started", EMPTY],
  ["Plan", "team", "neutral", "Suggested", "Nova, monthly. The business confirms it when paying"],
  ["Review", "business", "neutral", "Not started", "The business checks everything here"],
  ["Payment (card authorization)", "locked", "neutral", "Not started", EMPTY],
  ["Setup: photo ID", "locked", "neutral", "Not started", EMPTY],
  ["Setup: phone", "team", "neutral", "Not started", "New number or forwarding. Nothing is bought until approval"],
  ["Setup: notifications", "team", "neutral", "Not started", EMPTY],
  ["Setup: test call", "locked", "neutral", "Recommended", "The business calls Ava themselves"],
];

function StepRow({ row, open }) {
  const [label, who, tone, word, summary] = row;
  return (
    <div className="tw:grid tw:gap-2 tw:py-3">
      <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2">
        <div className="tw:grid tw:gap-0.5">
          <span className="tw:font-medium">{label}</span>
          <span className="tw:text-sm tw:text-muted-foreground">{summary}</span>
        </div>
        <div className="tw:flex tw:items-center tw:gap-2">
          <StatusBadge tone={tone}>{word}</StatusBadge>
          {who === "locked"
            ? <span className="tw:flex tw:items-center tw:gap-1 tw:text-sm tw:text-muted-foreground"><Icon name="lock" size="sm" />Only the business can do this</span>
            : who === "team" ? <Button variant={open ? "secondary" : "outline"} className={TAP}>{open ? "Editing" : "Edit"}</Button> : null}
        </div>
      </div>
      {open ? (
        <Card className="tw:shadow-none tw:bg-[var(--zella-subtle)]">
          <CardContent className="tw:grid tw:gap-4 tw:sm:grid-cols-2">
            <Field className="tw:sm:col-span-2"><FieldLabel>Question 1</FieldLabel><Input defaultValue="Do you charge for estimates?" /></Field>
            <Field className="tw:sm:col-span-2"><FieldLabel>Answer</FieldLabel><Textarea defaultValue="Estimates are free within 20 miles of Austin. Outside that, there is a $49 trip fee." /><FieldDescription>From the call with the owner, Today, 2:55 PM.</FieldDescription></Field>
          </CardContent>
          <CardFooter className="tw:justify-end tw:gap-2"><Button variant="outline" className={TAP}>Cancel</Button><Button className={TAP}>Save</Button></CardFooter>
        </Card>
      ) : null}
    </div>
  );
}

function HelpPanel({ reveal }) {
  return (
    <Card className="tw:gap-3">
      <CardHeader><CardTitle>Help request</CardTitle><CardDescription>Finish this for me, sent Today, 2:41 PM</CardDescription><CardAction><StatusBadge tone="danger">Waiting 6 min</StatusBadge></CardAction></CardHeader>
      <CardContent className="tw:grid tw:gap-3">
        <div className="tw:rounded-[var(--zella-radius-md)] tw:bg-[var(--zella-subtle)] tw:p-3 tw:text-sm">We're a 3 person plumbing shop. Our website has our services and prices.<div className="tw:mt-1 tw:text-xs tw:text-muted-foreground">Alex Rivera, the owner</div></div>
        <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2 tw:text-sm">
          <span><span className="tw:text-muted-foreground">Call back on </span>{reveal ? <span className="tw:font-medium tw:tabular-nums">(512) 555 0142</span> : "•••0142"}</span>
          {reveal ? <span className="tw:text-xs tw:text-muted-foreground">Shown to you, logged</span> : <Button variant="outline" className={TAP}><Icon name="visibility" size="sm" />Show number</Button>}
        </div>
        <p className="tw:text-xs tw:text-muted-foreground">Showing the number is recorded in the activity log.</p>
        <Separator />
        <Field><FieldLabel htmlFor="reply">Reply to the business</FieldLabel><Textarea id="reply" rows={3} placeholder="They see this on their sign-up, and by email while emails are on." /></Field>
      </CardContent>
      <CardFooter className="tw:flex-wrap tw:gap-2"><Button className={TAP}>Send reply</Button><Button variant="outline" className={TAP}>Mark help done</Button></CardFooter>
    </Card>
  );
}

const LOG = [
  ["Today, 3:02 PM", "Priya S.", "Changed Teach Ava, question 1"],
  ["Today, 2:58 PM", "Priya S.", "Showed the call back number"],
  ["Today, 2:57 PM", "Priya S.", "Filled in Business: address and time zone"],
  ["Today, 2:44 PM", "Priya S.", "Took the help request"],
  ["Today, 2:41 PM", "The business", "Asked Zella Voice to finish this"],
];

function ActivityLog() {
  return (
    <Card className="tw:gap-3">
      <CardHeader><CardTitle>Activity</CardTitle><CardDescription>Who changed what. The business sees which steps we filled in.</CardDescription></CardHeader>
      <CardContent><ol className="tw:grid tw:gap-3">{LOG.map(([when, who, what]) => (
        <li key={when + what} className="tw:grid tw:text-sm"><span>{what}</span><span className="tw:text-xs tw:text-muted-foreground">{who}, {when}</span></li>
      ))}</ol></CardContent>
    </Card>
  );
}

function DeleteDialog() {
  return (
    <AlertDialog open>
      <AlertDialogContent>
        <AlertDialogHeader>
          <AlertDialogTitle>Delete this draft?</AlertDialogTitle>
          <AlertDialogDescription>Example Pipe Pros and everything entered so far are removed. If a card is held, the hold is released first, so they aren't charged. This can't be undone.</AlertDialogDescription>
        </AlertDialogHeader>
        <Field>
          <FieldLabel htmlFor="del-reason">Reason</FieldLabel>
          <NativeSelect id="del-reason" defaultValue="asked" className="tw:w-full"><NativeSelectOption value="asked">The business asked us to</NativeSelectOption><NativeSelectOption value="dupe">Duplicate of another sign-up</NativeSelectOption><NativeSelectOption value="fake">Spam or not a real business</NativeSelectOption><NativeSelectOption value="other">Something else</NativeSelectOption></NativeSelect>
          <FieldDescription>Recorded in the audit log.</FieldDescription>
        </Field>
        <AlertDialogFooter><AlertDialogCancel className={TAP}>Keep draft</AlertDialogCancel><AlertDialogAction variant="destructive" className={TAP}>Delete draft</AlertDialogAction></AlertDialogFooter>
      </AlertDialogContent>
    </AlertDialog>
  );
}

// variant: undefined, "reveal" (number shown), "delete" (confirm dialog), "sent" (finish link sent)
export function DraftAdminContinue({ variant }) {
  return (
    <>
      <div className="tw:mb-4 tw:flex tw:flex-wrap tw:items-start tw:justify-between tw:gap-3">
        <div>
          <h1 className="tw:text-[length:var(--zella-text-page)] tw:font-semibold">Continue this sign-up</h1>
          <p className="tw:mt-1 tw:text-muted-foreground">Example Pipe Pros, Plumbing. Started Today, 2:10 PM. Step 4 of 9, Teach Ava.</p>
          <div className="tw:mt-2 tw:flex tw:flex-wrap tw:gap-1"><StatusBadge tone="danger">Finish for me</StatusBadge><StatusBadge tone="neutral">Not paid</StatusBadge><StatusBadge tone="info">Taken by Priya S.</StatusBadge></div>
        </div>
        <div className="tw:flex tw:flex-wrap tw:gap-2">
          <Button className={TAP}><Icon name="send" size="sm" />Send finish link</Button>
          <Button variant="outline" className={`${TAP} tw:text-[var(--zella-danger)]`}><Icon name="delete" size="sm" />Delete draft</Button>
        </div>
      </div>
      {variant === "sent" ? (
        <Alert className="tw:mb-4"><Icon name="check_circle" size="sm" /><AlertTitle>Finish link ready</AlertTitle><AlertDescription>The business sees "Zella Voice filled in some steps for you" the next time they sign in. Emails to businesses are off right now, so no email was sent; call them to let them know.</AlertDescription></Alert>
      ) : (
        <Alert className="tw:mb-4"><Icon name="info" size="sm" /><AlertTitle>You fill in, the business submits</AlertTitle><AlertDescription>Nothing you enter here buys a number or charges a card. The business checks your changes, does the locked steps and presses Submit; approval works as usual.</AlertDescription></Alert>
      )}
      <div className="tw:grid tw:items-start tw:gap-6 tw:lg:grid-cols-[minmax(0,1fr)_22rem]">
        <Card>
          <CardHeader><CardTitle>Steps</CardTitle><CardDescription>The same steps the business sees, with who did each one.</CardDescription></CardHeader>
          <CardContent className="tw:divide-y tw:divide-border">{DRAFT_STEPS.map((r) => <StepRow key={r[0]} row={r} open={r[0] === "Teach Ava"} />)}</CardContent>
        </Card>
        <div className="tw:grid tw:gap-4 tw:lg:sticky tw:lg:top-20"><HelpPanel reveal={variant === "reveal"} /><ActivityLog /></div>
      </div>
      {variant === "delete" ? <DeleteDialog /> : null}
    </>
  );
}

// ---------------------------------------------------------------------------------------------------------------------
// The customer after our team filled in some steps: a banner, the changed steps marked, then Review and Submit

const FILLED = [
  ["Business", "Example Pipe Pros, Plumbing, Austin, TX", "zv", "Check"],
  ["Teach Ava", "3 quick questions; 5 services and prices", "zv", "Check"],
  ["Receptionist", "Ava, Katie's voice, English", "zv", "Check"],
  ["Plan", "Nova, monthly, suggested", "zv", "Check"],
  ["Payment", "Authorize your card. Charged only when approved", "you", "Start"],
  ["Photo ID", "Upload a driver's license or passport", "you", "Start"],
  ["Phone", "Keep your number and forward calls", "zv", "Check"],
  ["Test call", "Call Ava yourself. Recommended", "you", "Start"],
];

export function DraftCustomerFilled() {
  return (
    <div className="zv tw:min-h-screen tw:bg-[var(--zella-bg)] tw:text-foreground">
      <CustomerTop n={7} />
      <main className="tw:mx-auto tw:max-w-[768px] tw:px-4 tw:pb-36 tw:pt-8 tw:lg:pt-12">
        <Alert className="tw:mb-4 tw:border-[var(--zella-info-border)] tw:bg-[var(--zella-info-bg)]">
          <Icon name="info" size="sm" />
          <AlertTitle className="tw:line-clamp-none">Zella Voice filled in some steps for you. Please check them</AlertTitle>
          <AlertDescription>Priya from Zella Voice set these up after your call, Today, 3:10 PM. Change anything that isn't right. A few steps only you can do.</AlertDescription>
        </Alert>
        <Card className="tw:shadow-none">
          <CardHeader>
            <h1 className="tw:text-[length:var(--zella-text-page)] tw:font-semibold tw:tracking-tight">Check and finish</h1>
            <p className="tw:text-base tw:text-muted-foreground">5 to check, 3 for you to do, then Submit.</p>
          </CardHeader>
          <CardContent className="tw:divide-y tw:divide-border">
            {FILLED.map(([label, text, who, action]) => (
              <div key={label} className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2 tw:py-3">
                <div className="tw:grid tw:gap-0.5"><span className="tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:font-medium">{label}{who === "zv" ? <StatusBadge tone="info">Filled in by Zella Voice</StatusBadge> : <StatusBadge tone="warning">Only you can do this</StatusBadge>}</span><span className="tw:text-sm tw:text-muted-foreground">{text}</span></div>
                <Button variant={who === "you" ? "default" : "outline"} className={TAP}>{action}</Button>
              </div>
            ))}
          </CardContent>
          <CardFooter className="tw:justify-between tw:gap-2">
            <span className="tw:text-sm tw:text-muted-foreground">Submit opens when the 3 steps for you are done.</span>
            <Button disabled className={`tw:min-w-[140px] ${TAP}`}>Submit</Button>
          </CardFooter>
        </Card>
      </main>
    </div>
  );
}
