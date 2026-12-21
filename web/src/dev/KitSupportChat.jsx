// Development only: mock-ups for the owner's approval (owner, 21 Dec 2026): "a Zella Voice bot which stays like a message
// icon, helps in case of any issue, and if they want support, any support person or owner can join that chat to help
// them". Static screens with example data, built from the owner's shadcn UI Kit. Nothing here is wired to the server.
//   /dev/mockups/chat-bubble                          a signup step with the closed message icon (unread dot)
//   /dev/mockups/chat-open|answer|handoff|card|closed the chat window: greeting, an answer that knows the step, a person
//                                                     joins, a card number caught, the chat closed
//   /dev/mockups/chat-admin-list|open|joined|alert    Support, Live chat tab: the list, one chat before and after Join,
//                                                     the owners' alert when someone asks for a person
// Honesty: the assistant always says it is an AI assistant, and a person's messages are labeled as the Zella Voice team.
import { useEffect, useRef } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Field, FieldDescription, FieldLabel } from "@/components/ui/field";
import { Input } from "@/components/ui/input";
import { Separator } from "@/components/ui/separator";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Textarea } from "@/components/ui/textarea";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { STEPS } from "../signup/signupModel";

const TAP = "tw:min-h-[var(--zella-tap-min)]";
const EMPTY = "\u2013";

// ---------------------------------------------------------------------------------------------------------------------
// Messages, shared by the customer's window and the admin's view

// kinds: "bot" (the AI assistant), "team" (a person from Zella Voice), "me" (the business), "system" (a centered line),
// "note" (internal, admin only)
function Bot({ children, actions }) {
  return (
    <div className="tw:flex tw:max-w-[90%] tw:gap-2">
      <span aria-hidden="true" className="tw:grid tw:size-8 tw:shrink-0 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-subtle)] tw:text-muted-foreground"><Icon name="smart_toy" size="sm" /></span>
      <div className="tw:grid tw:gap-1">
        <span className="tw:text-xs tw:text-muted-foreground">Zella Voice assistant (AI)</span>
        <div className="tw:rounded-[var(--zella-radius-md)] tw:rounded-tl-none tw:bg-[var(--zella-subtle)] tw:p-3 tw:text-sm">{children}</div>
        {actions ? <div className="tw:flex tw:flex-wrap tw:gap-2">{actions}</div> : null}
      </div>
    </div>
  );
}

function Team({ name = "Priya", children }) {
  return (
    <div className="tw:flex tw:max-w-[90%] tw:gap-2">
      <span aria-hidden="true" className="tw:grid tw:size-8 tw:shrink-0 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-primary)] tw:text-xs tw:font-semibold tw:text-[var(--zella-on-primary)]">{name[0]}</span>
      <div className="tw:grid tw:gap-1">
        <span className="tw:flex tw:items-center tw:gap-1 tw:text-xs tw:text-muted-foreground">{name}, <StatusBadge tone="info">Zella Voice team</StatusBadge></span>
        <div className="tw:rounded-[var(--zella-radius-md)] tw:rounded-tl-none tw:border tw:border-[var(--zella-info-border)] tw:bg-[var(--zella-info-bg)] tw:p-3 tw:text-sm">{children}</div>
      </div>
    </div>
  );
}

function Me({ children, who = "You" }) {
  return (
    <div className="tw:ml-auto tw:grid tw:max-w-[85%] tw:justify-items-end tw:gap-1">
      <span className="tw:text-xs tw:text-muted-foreground">{who}</span>
      <div className="tw:rounded-[var(--zella-radius-md)] tw:rounded-tr-none tw:bg-primary tw:p-3 tw:text-sm tw:text-primary-foreground">{children}</div>
    </div>
  );
}

const Sys = ({ children }) => <div className="tw:flex tw:items-center tw:gap-2 tw:text-xs tw:text-muted-foreground"><Separator className="tw:flex-1" /><span className="tw:text-center">{children}</span><Separator className="tw:flex-1" /></div>;

const Chip = ({ children }) => <Button variant="outline" size="sm" className={`${TAP} tw:rounded-full`}>{children}</Button>;

const GREETING = "Hi, I'm the Zella Voice assistant. I can help with your signup, or get a person from our team.";

// state: "open", "answer", "handoff", "card", "closed"
function Transcript({ state }) {
  return (
    <div className="tw:grid tw:content-start tw:gap-4">
      <Sys>Today, 2:39 PM</Sys>
      <Bot actions={state === "open" ? <><Chip>Why is my card held?</Chip><Chip>How long does review take?</Chip><Chip>I'm stuck on this step</Chip><Chip>Talk to a person</Chip></> : null}>
        {GREETING} I'm an AI assistant, so a person can always take over.
      </Bot>
      {state !== "open" ? <Me>I'm stuck on this step. What do I write for emergencies?</Me> : null}
      {state !== "open" ? (
        <Bot actions={state === "answer" ? <><Button variant="outline" size="sm" className={TAP}><Icon name="arrow_forward" size="sm" />Go to Teach Ava</Button><Button variant="outline" size="sm" className={TAP}>Ask our team to finish this for me</Button><Button size="sm" className={TAP}>Talk to a person</Button></> : null}>
          You're on <strong>Step 4 of 9, Teach Ava</strong>. For emergencies, write what counts as one for you and what Ava should do, for example: "A burst pipe or no water. Ava transfers the call to the owner's cell, and takes a message if no one answers." You can change it any time after you go live.
        </Bot>
      ) : null}
      {state === "card" ? (
        <>
          <Me>my card is 4242 •••• •••• ••••</Me>
          <Bot>
            <span className="tw:flex tw:gap-2"><Icon name="warning" size="sm" className="tw:text-[var(--zella-warning)]" /><span>That looked like a card number, so I hid it and didn't keep it. Please never send card numbers or passwords here. Card details go only in the payment step.</span></span>
          </Bot>
        </>
      ) : null}
      {state === "handoff" || state === "closed" ? (
        <>
          <Me>Talk to a person</Me>
          <Bot>Connecting you to the Zella Voice team. Usually within about 10 minutes. You can close this; we'll reply here and by email.</Bot>
          <Sys>Priya from Zella Voice joined the chat, 2:46 PM</Sys>
          <Team>Hi Alex, I'm Priya from Zella Voice. Weekends only for 24 hour calls is no problem. I can fill in Teach Ava for you from your website, then you just check it. Would that help?</Team>
          <Me>Yes please, thank you!</Me>
        </>
      ) : null}
      {state === "closed" ? <Sys>Priya closed the chat, 3:05 PM</Sys> : null}
    </div>
  );
}

function Composer({ disabled }) {
  return (
    <div className="tw:grid tw:gap-1 tw:border-t tw:border-border tw:p-3">
      <div className="tw:flex tw:gap-2">
        <Input aria-label="Message" placeholder={disabled ? "This chat is closed" : "Write a message"} disabled={disabled} className="tw:h-11" />
        <Button aria-label="Send" disabled={disabled} className={`${TAP} tw:min-w-[var(--zella-tap-min)]`}><Icon name="send" size="sm" /></Button>
      </div>
      <span className="tw:flex tw:items-center tw:gap-1 tw:text-xs tw:text-muted-foreground"><Icon name="lock" size="sm" />Never send card numbers or passwords here.</span>
    </div>
  );
}

function ChatWindow({ state }) {
  const box = useRef(null);
  useEffect(() => { if (box.current) box.current.scrollTop = box.current.scrollHeight; }, [state]);   // opens at the newest message
  const person = state === "handoff" || state === "closed";
  return (
    <section aria-label="Zella Voice Help" className="tw:fixed tw:inset-0 tw:z-20 tw:flex tw:flex-col tw:bg-card tw:sm:inset-auto tw:sm:bottom-24 tw:sm:right-6 tw:sm:h-[640px] tw:sm:max-h-[calc(100vh-8rem)] tw:sm:w-[400px] tw:sm:rounded-[var(--zella-radius-lg)] tw:sm:border tw:sm:border-border tw:sm:shadow-[var(--zella-shadow-pop)]">
      <header className="tw:flex tw:items-center tw:justify-between tw:gap-2 tw:border-b tw:border-border tw:p-3">
        <div className="tw:grid">
          <span className="tw:font-semibold">Zella Voice Help</span>
          <span className="tw:flex tw:items-center tw:gap-1 tw:text-xs tw:text-muted-foreground">
            <span aria-hidden="true" className={`tw:size-2 tw:rounded-full ${person && state !== "closed" ? "tw:bg-[var(--zella-success)]" : "tw:bg-[var(--zella-border-strong)]"}`} />
            {state === "closed" ? "Closed" : person ? "Priya from Zella Voice is here" : "AI assistant. A person can join any time"}
          </span>
        </div>
        <Button variant="ghost" aria-label="Close chat window" className={`${TAP} tw:min-w-[var(--zella-tap-min)]`}><Icon name="close" size="sm" /></Button>
      </header>
      <div ref={box} className="tw:flex-1 tw:overflow-y-auto tw:p-4"><Transcript state={state} /></div>
      {state === "closed" ? (
        <div className="tw:grid tw:gap-3 tw:border-t tw:border-border tw:p-4 tw:text-center">
          <span className="tw:font-medium">This chat is closed. Was this helpful?</span>
          <div className="tw:flex tw:justify-center tw:gap-2">
            <Button variant="outline" aria-label="Yes, helpful" className={`${TAP} tw:min-w-[64px]`}><Icon name="thumb_up" size="sm" /></Button>
            <Button variant="outline" aria-label="Not helpful" className={`${TAP} tw:min-w-[64px]`}><Icon name="thumb_down" size="sm" /></Button>
          </div>
          <Button className={TAP}>Start a new chat</Button>
        </div>
      ) : <Composer />}
    </section>
  );
}

function Bubble({ unread, open }) {
  return (
    <Button aria-label={open ? "Close Zella Voice Help" : "Open Zella Voice Help, 1 new message"} className="tw:fixed tw:bottom-6 tw:right-6 tw:z-30 tw:size-14 tw:rounded-full tw:p-0 tw:shadow-[var(--zella-shadow-pop)] tw:max-sm:hidden tw:sm:grid tw:sm:place-items-center">
      <Icon name={open ? "close" : "chat"} />
      {unread && !open ? <span aria-hidden="true" className="tw:absolute tw:right-0.5 tw:top-0.5 tw:size-3.5 tw:rounded-full tw:border-2 tw:border-card tw:bg-[var(--zella-danger)]" /> : null}
    </Button>
  );
}

// the closed bubble alone, for other mock-ups (the customer after our team filled in steps)
export function ChatCustomerBubble() {
  return <><PhoneBubble /><Bubble unread /></>;
}

// a phone shows the bubble too when closed (above, it hides while the full screen window is open)
function PhoneBubble() {
  return (
    <Button aria-label="Open Zella Voice Help, 1 new message" className="tw:fixed tw:bottom-5 tw:right-4 tw:z-30 tw:grid tw:size-14 tw:place-items-center tw:rounded-full tw:p-0 tw:shadow-[var(--zella-shadow-pop)] tw:sm:hidden">
      <Icon name="chat" />
      <span aria-hidden="true" className="tw:absolute tw:right-0.5 tw:top-0.5 tw:size-3.5 tw:rounded-full tw:border-2 tw:border-card tw:bg-[var(--zella-danger)]" />
    </Button>
  );
}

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

export function SignupTop({ n }) {
  return (
    <header className="tw:sticky tw:top-0 tw:z-10 tw:border-b tw:border-border tw:bg-card">
      <div className="tw:mx-auto tw:flex tw:max-w-[1280px] tw:items-center tw:justify-between tw:gap-3 tw:px-4 tw:py-3 tw:lg:px-6">
        <img src="/brand/zella-voice-logo-sidebar.png" alt="Zella Voice" className="tw:h-8 tw:w-auto" />
        <Tracker n={n} />
        <span className="tw:text-sm tw:text-muted-foreground">Saved</span>
      </div>
    </header>
  );
}

function TeachStep() {
  return (
    <main className="tw:mx-auto tw:max-w-[768px] tw:px-4 tw:pb-36 tw:pt-8 tw:lg:pt-12">
      <Card className="tw:shadow-none">
        <CardHeader>
          <div className="tw:mb-1 tw:flex tw:justify-between tw:text-xs tw:text-muted-foreground"><span>Step 4 of 9</span><span>Teach Ava</span></div>
          <div className="tw:h-1.5 tw:overflow-hidden tw:rounded-full tw:bg-[var(--zella-subtle)]"><div className="tw:h-full tw:w-[44%] tw:bg-primary" /></div>
          <div className="tw:mb-3 tw:mt-1 tw:text-xs tw:text-muted-foreground">About 6 minutes left</div>
          <h1 className="tw:text-[length:var(--zella-text-page)] tw:font-semibold tw:tracking-tight">What do callers ask most?</h1>
          <p className="tw:text-base tw:text-muted-foreground">Give Ava up to 3 questions and your answers. You can add more later.</p>
        </CardHeader>
        <CardContent className="tw:grid tw:gap-4">
          <Field><FieldLabel>Question 1</FieldLabel><Input defaultValue="Do you charge for estimates?" /></Field>
          <Field><FieldLabel>Your answer</FieldLabel><Textarea placeholder="For example: Estimates are free within 20 miles." /></Field>
        </CardContent>
        <CardFooter className="tw:justify-between"><Button variant="outline" className={TAP}><Icon name="arrow_back" size="sm" />Back</Button><Button className={`tw:min-w-[140px] ${TAP}`}>Continue<Icon name="arrow_forward" size="sm" /></Button></CardFooter>
      </Card>
    </main>
  );
}

// state: undefined (closed bubble), "open", "answer", "handoff", "card", "closed"
export function ChatCustomer({ state }) {
  return (
    <div className="zv tw:min-h-screen tw:bg-[var(--zella-bg)] tw:text-foreground">
      <SignupTop n={4} />
      <TeachStep />
      {state ? <ChatWindow state={state} /> : <PhoneBubble />}
      <Bubble unread={!state} open={!!state} />
      {!state ? (
        <div className="tw:fixed tw:bottom-24 tw:right-6 tw:z-20 tw:max-w-[280px] tw:rounded-[var(--zella-radius-md)] tw:border tw:border-border tw:bg-card tw:p-3 tw:text-sm tw:shadow-[var(--zella-shadow-md)] tw:max-sm:bottom-24 tw:max-sm:right-4">
          Questions about your signup? I'm the Zella Voice assistant, and a person can join.
        </div>
      ) : null}
    </div>
  );
}

// ---------------------------------------------------------------------------------------------------------------------
// The admin side: Support, with a Live chat tab beside Tickets

// [business or null, email, step n, status tone, status word, wait, with whom, chips]
const CHATS = [
  ["Example Pipe Pros", "a•••@example.com", 4, "danger", "Waiting for a person", "Waiting 6 min", "Nobody yet", [["warning", "Card not paid"]]],
  [null, "k•••@example.com", 3, "danger", "Waiting for a person", "Waiting 2 min", "Nobody yet", []],
  ["Example Glow Studio", "m•••@example.com", 9, "info", "With our team", "Replied 1 min ago", "Priya S.", [["success", "Card held"], ["neutral", "Hold ends Dec 27"]]],
  ["Example Cool Air", "j•••@example.com", 9, "neutral", "With the assistant", "Last message 4 min ago", "Assistant", [["success", "Card held"]]],
  ["Example Paws Care", "r•••@example.com", 6, "success", "Closed", "Closed 11:20 AM", "Marcus T.", [["success", "Helpful"]]],
];

function SupportHead() {
  return (
    <div className="tw:flex tw:flex-wrap tw:items-end tw:justify-between tw:gap-3">
      <div>
        <h1 className="tw:m-0 tw:text-2xl tw:font-semibold">Support</h1>
        <p className="tw:m-0 tw:mt-1 tw:text-muted-foreground">Tickets and live chats. In chat, a person joins within about 10 minutes, any time of day.</p>
      </div>
      <div className="tw:flex tw:gap-2"><Button variant="outline" className={TAP}><Icon name="refresh" size="sm" />Refresh</Button></div>
    </div>
  );
}

function SupportTabs() {
  return (
    <div role="tablist" aria-label="Support" className="tw:flex tw:gap-1 tw:border-b tw:border-border">
      {[["Tickets", "4"], ["Live chat", "2 waiting"]].map(([t, n], i) => (
        <button key={t} role="tab" aria-selected={i === 1} className={`${TAP} tw:-mb-px tw:flex tw:items-center tw:gap-2 tw:border-b-2 tw:px-3 tw:text-sm tw:font-medium ${i === 1 ? "tw:border-primary" : "tw:border-transparent tw:text-muted-foreground"}`}>
          {t}<StatusBadge tone={i === 1 ? "danger" : "neutral"}>{n}</StatusBadge>
        </button>
      ))}
    </div>
  );
}

function ChatFilters() {
  return (
    <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2">
      <div role="group" aria-label="Show" className="tw:flex tw:flex-wrap tw:gap-2">
        {[["Waiting for a person", 2], ["With the assistant", 1], ["With our team", 1], ["Closed", 1], ["All", 5]].map(([t, n], i) => (
          <Button key={t} variant={i === 4 ? "secondary" : "ghost"} size="sm" className={TAP}>{t} <span className={`tw:text-xs ${i === 0 ? "tw:text-[var(--zella-danger)]" : "tw:text-muted-foreground"}`}>{n}</span></Button>))}
      </div>
      <Input aria-label="Search chats" placeholder="Search by business or email" className="tw:h-11 tw:w-[260px]" />
    </div>
  );
}

const StepChip = ({ n }) => <StatusBadge tone="neutral">Step {n} of 9, {STEPS[n - 1].label}</StatusBadge>;

export function ChatAdminList({ alert }) {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <SupportHead />
      <SupportTabs />
      <ChatFilters />
      <Card className="tw:py-0"><CardContent className="tw:px-0">
        <div className="tw:hidden tw:md:block">
          <Table>
            <TableHeader><TableRow><TableHead>Chat</TableHead><TableHead>Signup</TableHead><TableHead>Status</TableHead><TableHead>With</TableHead><TableHead className="tw:text-right"><span className="tw:sr-only">Open</span></TableHead></TableRow></TableHeader>
            <TableBody>{CHATS.map(([b, email, n, tone, word, wait, who, chips]) => (
              <TableRow key={email}>
                <TableCell className="tw:whitespace-normal"><div className="tw:font-medium">{b ?? <span className="tw:text-muted-foreground">Not named yet</span>}</div><div className="tw:text-xs tw:text-muted-foreground">{email}. <span className={tone === "danger" ? "tw:text-[var(--zella-danger)]" : ""}>{wait}</span></div></TableCell>
                <TableCell><div className="tw:flex tw:flex-wrap tw:gap-1"><StepChip n={n} />{chips.map(([t, w]) => <StatusBadge key={w} tone={t}>{w}</StatusBadge>)}</div></TableCell>
                <TableCell><StatusBadge tone={tone}>{word}</StatusBadge></TableCell>
                <TableCell className="tw:text-sm">{who}</TableCell>
                <TableCell className="tw:text-right"><Button variant={tone === "danger" ? "default" : "ghost"} size="sm" className={TAP}>{tone === "danger" ? "Join" : "Open"}</Button></TableCell>
              </TableRow>
            ))}</TableBody>
          </Table>
        </div>
        <div className="tw:divide-y tw:divide-border tw:px-4 tw:md:hidden">{CHATS.map(([b, email, n, tone, word, wait]) => (
          <div key={email} className="tw:grid tw:gap-2 tw:py-3">
            <div className="tw:font-medium">{b ?? "Not named yet"}</div>
            <div className="tw:text-sm tw:text-muted-foreground">{email}, {wait}</div>
            <div className="tw:flex tw:flex-wrap tw:gap-1"><StatusBadge tone={tone}>{word}</StatusBadge><StepChip n={n} /></div>
          </div>
        ))}</div>
      </CardContent></Card>
      {alert ? <OwnerAlert /> : null}
    </div>
  );
}

// the owners' alert: a toast at the top right and the bell's list
function OwnerAlert() {
  return (
    <div className="tw:fixed tw:right-6 tw:top-6 tw:z-40 tw:grid tw:w-[360px] tw:max-w-[calc(100vw-2rem)] tw:gap-3">
      <div role="status" className="tw:grid tw:gap-2 tw:rounded-[var(--zella-radius-md)] tw:border tw:border-[var(--zella-danger-border)] tw:bg-card tw:p-4 tw:shadow-[var(--zella-shadow-pop)]">
        <span className="tw:flex tw:items-center tw:gap-2 tw:font-semibold"><Icon name="support_agent" size="sm" className="tw:text-[var(--zella-danger)]" />A business is waiting for a person in chat</span>
        <span className="tw:text-sm tw:text-muted-foreground">Example Pipe Pros, Step 4 of 9, Teach Ava. Asked 2:45 PM.</span>
        <div className="tw:flex tw:gap-2"><Button size="sm" className={TAP}>Join chat</Button><Button variant="ghost" size="sm" className={TAP}>Later</Button></div>
      </div>
      <Card className="tw:gap-2 tw:py-3 tw:shadow-[var(--zella-shadow-md)]">
        <CardHeader className="tw:px-4"><CardTitle className="tw:flex tw:items-center tw:gap-2 tw:text-sm"><Icon name="notifications" size="sm" />Notifications</CardTitle></CardHeader>
        <CardContent className="tw:grid tw:gap-3 tw:px-4 tw:text-sm">
          <div className="tw:grid"><span className="tw:font-medium">A business is waiting for a person in chat</span><span className="tw:text-xs tw:text-muted-foreground">Example Pipe Pros. 2:45 PM. Also emailed to the owners.</span></div>
          <Separator />
          <div className="tw:grid"><span className="tw:font-medium">A business is waiting for a person in chat</span><span className="tw:text-xs tw:text-muted-foreground">Not named yet. 2:49 PM</span></div>
        </CardContent>
      </Card>
    </div>
  );
}

// the chat as the admin sees it; joined: after Join chat
export function AdminChatThread({ joined, compact }) {
  const box = useRef(null);
  useEffect(() => { if (box.current) box.current.scrollTop = box.current.scrollHeight; }, [joined]);
  return (
    <Card className="tw:gap-0 tw:py-0">
      <CardHeader className="tw:border-b tw:border-border tw:py-4">
        <CardTitle>Chat with Example Pipe Pros</CardTitle>
        <CardDescription>Started Today, 2:39 PM on Step 4 of 9, Teach Ava</CardDescription>
        <CardAction>{joined ? <StatusBadge tone="info">You joined</StatusBadge> : <StatusBadge tone="danger">Waiting 6 min</StatusBadge>}</CardAction>
      </CardHeader>
      <CardContent ref={box} className={`tw:overflow-y-auto tw:p-4 ${compact ? "tw:max-h-[420px]" : ""}`}>
        <div className="tw:grid tw:content-start tw:gap-4">
          <Sys>Today, 2:39 PM</Sys>
          <Bot>{GREETING} I'm an AI assistant, so a person can always take over.</Bot>
          <Me who="Alex Rivera, the business">I'm stuck on this step. What do I write for emergencies?</Me>
          <Bot>You're on Step 4 of 9, Teach Ava. For emergencies, write what counts as one for you and what Ava should do.</Bot>
          <Me who="Alex Rivera, the business">Talk to a person</Me>
          <Bot>Connecting you to the Zella Voice team. Usually within about 10 minutes. You can close this; we'll reply here and by email.</Bot>
          {joined ? (
            <>
              <Sys>You joined the chat, 2:46 PM. The assistant stopped replying.</Sys>
              <Team name="Priya">Hi Alex, I'm Priya from Zella Voice. Weekends only for 24 hour calls is no problem. I can fill in Teach Ava for you from your website, then you just check it. Would that help?</Team>
              <Me who="Alex Rivera, the business">Yes please, thank you!</Me>
            </>
          ) : null}
        </div>
      </CardContent>
      {joined ? (
        <div className="tw:grid tw:gap-2 tw:border-t tw:border-border tw:p-4">
          <Field><Textarea id="chat-reply" aria-label="Reply" rows={2} placeholder="Reply to Alex. They see it here and by email while emails are on." /></Field>
          <div className="tw:flex tw:flex-wrap tw:justify-between tw:gap-2">
            <div className="tw:flex tw:gap-2"><Button variant="outline" className={TAP}>Leave chat</Button><Button variant="outline" className={TAP}>Close chat</Button></div>
            <Button className={TAP}><Icon name="send" size="sm" />Send</Button>
          </div>
        </div>
      ) : (
        <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2 tw:border-t tw:border-border tw:p-4">
          <span className="tw:text-sm tw:text-muted-foreground">Joining stops the assistant and tells Alex a person is here.</span>
          <Button className={TAP}><Icon name="support_agent" size="sm" />Join chat</Button>
        </div>
      )}
    </Card>
  );
}

function SignupCard() {
  return (
    <Card className="tw:gap-3">
      <CardHeader><CardTitle>Signup</CardTitle><CardDescription>Example Pipe Pros, Plumbing</CardDescription></CardHeader>
      <CardContent className="tw:grid tw:gap-2 tw:text-sm">
        {[["Reached", "Step 4 of 9, Teach Ava"], ["Email", "a•••@example.com"], ["Plan picked", EMPTY], ["Card", "Not paid yet"], ["Last active", "Today, 2:45 PM"]].map(([k, v]) => (
          <div key={k} className="tw:flex tw:justify-between tw:gap-3"><span className="tw:text-muted-foreground">{k}</span><span className="tw:text-right">{v}</span></div>
        ))}
      </CardContent>
      <CardFooter><Button variant="outline" className={`${TAP} tw:w-full`}>Continue this signup<Icon name="arrow_forward" size="sm" /></Button></CardFooter>
    </Card>
  );
}

function NoteCard() {
  return (
    <Card className="tw:gap-3">
      <CardHeader><CardTitle>Internal note</CardTitle><CardDescription>Only our team sees notes. The business never does.</CardDescription></CardHeader>
      <CardContent className="tw:grid tw:gap-3">
        <div className="tw:rounded-[var(--zella-radius-md)] tw:border tw:border-[var(--zella-warning-border)] tw:bg-[var(--zella-warning-bg)] tw:p-3 tw:text-sm">Owner prefers a call after 5 PM. Website has the full price list.<div className="tw:mt-1 tw:text-xs tw:text-muted-foreground">Marcus T., 2:50 PM</div></div>
        <Field><Textarea id="note" aria-label="Add a note" rows={2} placeholder="Add a note for the team" /><FieldDescription>Notes are kept with the chat and logged.</FieldDescription></Field>
      </CardContent>
      <CardFooter><Button variant="outline" className={TAP}>Save note</Button></CardFooter>
    </Card>
  );
}

export function ChatAdminOpen({ joined }) {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2"><Button variant="ghost" className={TAP}><Icon name="arrow_back" size="sm" />Live chat</Button></div>
      <div className="tw:grid tw:items-start tw:gap-6 tw:lg:grid-cols-[minmax(0,1fr)_22rem]">
        <AdminChatThread joined={joined} />
        <div className="tw:grid tw:gap-4"><SignupCard /><NoteCard /></div>
      </div>
      {!joined ? (
        <Alert><Icon name="info" size="sm" /><AlertTitle>One person at a time</AlertTitle><AlertDescription>When you join, the others on the team see "Priya S. joined" and the chat leaves their waiting list. Anyone can still read it.</AlertDescription></Alert>
      ) : null}
    </div>
  );
}
