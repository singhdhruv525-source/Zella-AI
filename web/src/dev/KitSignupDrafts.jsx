// Development only: mock-ups for the owner's approval (owner, 21 Dec 2026): "if a customer faces issues while signing up
// they can reach us, and every business that starts signing up should show on the admin dashboard as a draft so we can
// continue it from our side". Static screens with example data, built from the owner's shadcn UI Kit and the real
// signup frame's look (signup/SignupFrame.jsx). Nothing here is wired to the server.
// Help now comes from the Zella Voice Help chat (KitSupportChat.jsx), which replaced the side Help panel (owner, 21 Dec).
//   /dev/mockups/chat-drafts-list                 the admin's Signups page, Drafts tab, with open chats marked
//   /dev/mockups/chat-drafts-continue[-delete|-sent] the admin's draft page, "Continue this signup", the chat on the right
//   /dev/mockups/chat-customer-filled             the customer after our team filled in some steps
// Rules kept: no phone numbers on the admin list; things only the business may do stay locked for our team (Terms and
// consent, ID, card, test call).
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import {
  AlertDialog, AlertDialogAction, AlertDialogCancel, AlertDialogContent, AlertDialogDescription, AlertDialogFooter,
  AlertDialogHeader, AlertDialogTitle,
} from "@/components/ui/alert-dialog";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Field, FieldDescription, FieldLabel } from "@/components/ui/field";
import { Input } from "@/components/ui/input";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Progress } from "@/components/ui/progress";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Textarea } from "@/components/ui/textarea";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { STEPS } from "../signup/signupModel";
import { AdminChatThread, ChatCustomerBubble, SignupTop } from "./KitSupportChat.jsx";

const TAP = "tw:min-h-[var(--zella-tap-min)]";
const EMPTY = "\u2013";   // an empty value (decision 317)

// ---------------------------------------------------------------------------------------------------------------------
// The admin side: Signups with a Drafts tab, and the draft page

// [business, industry, email, step n, last active, chips [tone, word], chat]
const DRAFTS = [
  ["Example Pipe Pros", "Plumbing", "a•••@example.com", 4, "Today, 2:41 PM", [["neutral", "Not paid"]], "Waiting for a person, 6 min"],
  ["Example Glow Studio", "Beauty & Salon", "m•••@example.com", 9, "Today, 2:30 PM", [["success", "Card held"], ["neutral", "Hold ends Dec 27"]], "In chat with Priya S."],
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
        <div><h1 className="tw:text-[length:var(--zella-text-page)] tw:font-semibold">Signups</h1><p className="tw:mt-1 tw:text-muted-foreground">Every business that has started signing up. Open chats come first.</p></div>
      </div>
      <Tabs defaultValue="drafts" className="tw:mb-4">
        <TabsList><TabsTrigger value="review" className={TAP}>Waiting for review (2)</TabsTrigger><TabsTrigger value="drafts" className={TAP}>Drafts (5)</TabsTrigger><TabsTrigger value="done" className={TAP}>Decided</TabsTrigger></TabsList>
      </Tabs>
      <div className="tw:mb-4 tw:grid tw:gap-4 tw:sm:grid-cols-4">
        {[["Open chats", "2", "1 waiting for a person, 6 min"], ["Card held, not submitted", "2", "First hold ends Dec 23"], ["Not paid", "2", "Removed after 30 days"], ["Started this week", "9", EMPTY]].map(([l, v, s]) => (
          <Card key={l} className="tw:gap-1 tw:py-4"><CardContent><div className="tw:text-sm tw:text-muted-foreground">{l}</div><div className="tw:text-[length:var(--zella-text-kpi)] tw:font-semibold">{v}</div><div className="tw:text-xs tw:text-muted-foreground">{s}</div></CardContent></Card>
        ))}
      </div>
      <div className="tw:mb-3 tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2">
        <Tabs defaultValue="all"><TabsList><TabsTrigger value="all" className={TAP}>All</TabsTrigger><TabsTrigger value="help" className={TAP}>Open chat</TabsTrigger><TabsTrigger value="unpaid" className={TAP}>Not paid</TabsTrigger><TabsTrigger value="held" className={TAP}>Card held</TabsTrigger></TabsList></Tabs>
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
                  <TableCell><div className="tw:grid tw:justify-items-start tw:gap-1">{help ? <StatusBadge tone={help.startsWith("Waiting") ? "danger" : "info"}><Icon name="chat" size="sm" />{help}</StatusBadge> : null}<Chips chips={chips} /></div></TableCell>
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
              <div className="tw:flex tw:flex-wrap tw:gap-1">{help ? <StatusBadge tone={help.startsWith("Waiting") ? "danger" : "info"}><Icon name="chat" size="sm" />{help}</StatusBadge> : null}<Chips chips={chips} /></div>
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
            <Field className="tw:sm:col-span-2"><FieldLabel>Answer</FieldLabel><Textarea defaultValue="Estimates are free within 20 miles of Austin. Outside that, there is a $49 trip fee." /><FieldDescription>From the chat with the owner, Today, 2:55 PM.</FieldDescription></Field>
          </CardContent>
          <CardFooter className="tw:justify-end tw:gap-2"><Button variant="outline" className={TAP}>Cancel</Button><Button className={TAP}>Save</Button></CardFooter>
        </Card>
      ) : null}
    </div>
  );
}

const LOG = [
  ["Today, 3:02 PM", "Priya S.", "Changed Teach Ava, question 1"],
  ["Today, 2:58 PM", "Priya S.", "Joined the chat"],
  ["Today, 2:57 PM", "Priya S.", "Filled in Business: address and time zone"],
  ["Today, 2:45 PM", "The business", "Asked for a person in chat"],
  ["Today, 2:39 PM", "The business", "Started a chat"],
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
          <NativeSelect id="del-reason" defaultValue="asked" className="tw:w-full"><NativeSelectOption value="asked">The business asked us to</NativeSelectOption><NativeSelectOption value="dupe">Duplicate of another signup</NativeSelectOption><NativeSelectOption value="fake">Spam or not a real business</NativeSelectOption><NativeSelectOption value="other">Something else</NativeSelectOption></NativeSelect>
          <FieldDescription>Recorded in the audit log.</FieldDescription>
        </Field>
        <AlertDialogFooter><AlertDialogCancel className={TAP}>Keep draft</AlertDialogCancel><AlertDialogAction variant="destructive" className={TAP}>Delete draft</AlertDialogAction></AlertDialogFooter>
      </AlertDialogContent>
    </AlertDialog>
  );
}

// variant: undefined, "delete" (confirm dialog), "sent" (finish link sent)
export function DraftAdminContinue({ variant }) {
  return (
    <>
      <div className="tw:mb-4 tw:flex tw:flex-wrap tw:items-start tw:justify-between tw:gap-3">
        <div>
          <h1 className="tw:text-[length:var(--zella-text-page)] tw:font-semibold">Continue this signup</h1>
          <p className="tw:mt-1 tw:text-muted-foreground">Example Pipe Pros, Plumbing. Started Today, 2:10 PM. Step 4 of 9, Teach Ava.</p>
          <div className="tw:mt-2 tw:flex tw:flex-wrap tw:gap-1"><StatusBadge tone="info"><Icon name="chat" size="sm" />In chat with Priya S.</StatusBadge><StatusBadge tone="neutral">Not paid</StatusBadge></div>
        </div>
        <div className="tw:flex tw:flex-wrap tw:gap-2">
          <Button className={TAP}><Icon name="send" size="sm" />Send finish link</Button>
          <Button variant="outline" className={`${TAP} tw:text-[var(--zella-danger)]`}><Icon name="delete" size="sm" />Delete draft</Button>
        </div>
      </div>
      {variant === "sent" ? (
        <Alert className="tw:mb-4"><Icon name="check_circle" size="sm" /><AlertTitle>Finish link ready</AlertTitle><AlertDescription>The business sees "Zella Voice filled in some steps for you" the next time they sign in. Emails to businesses are off right now, so no email was sent; tell them in the chat.</AlertDescription></Alert>
      ) : (
        <Alert className="tw:mb-4"><Icon name="info" size="sm" /><AlertTitle>You fill in, the business submits</AlertTitle><AlertDescription>Nothing you enter here buys a number or charges a card. The business checks your changes, does the locked steps and presses Submit; approval works as usual.</AlertDescription></Alert>
      )}
      <div className="tw:grid tw:items-start tw:gap-6 tw:lg:grid-cols-[minmax(0,1fr)_22rem]">
        <Card>
          <CardHeader><CardTitle>Steps</CardTitle><CardDescription>The same steps the business sees, with who did each one.</CardDescription></CardHeader>
          <CardContent className="tw:divide-y tw:divide-border">{DRAFT_STEPS.map((r) => <StepRow key={r[0]} row={r} open={r[0] === "Teach Ava"} />)}</CardContent>
        </Card>
        <div className="tw:grid tw:gap-4 tw:lg:sticky tw:lg:top-20"><AdminChatThread joined compact /><ActivityLog /></div>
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
      <SignupTop n={7} />
      <main className="tw:mx-auto tw:max-w-[768px] tw:px-4 tw:pb-36 tw:pt-8 tw:lg:pt-12">
        <Alert className="tw:mb-4 tw:border-[var(--zella-info-border)] tw:bg-[var(--zella-info-bg)]">
          <Icon name="info" size="sm" />
          <AlertTitle className="tw:line-clamp-none">Zella Voice filled in some steps for you. Please check them</AlertTitle>
          <AlertDescription>Priya from Zella Voice set these up after your chat, Today, 3:10 PM. Change anything that isn't right. A few steps only you can do.</AlertDescription>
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
      <ChatCustomerBubble />
    </div>
  );
}
