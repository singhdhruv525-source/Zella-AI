// Mock-up: the CRM inbox for two way AI texting (owner, 16 Dec 2026: "two way texting buid it completely"; D-313, D-314),
// from the owner's shadcn UI Kit Chat UI 1 (a conversation list beside the thread), with Item, Badge, Alert, Button and
// Textarea. What the business owner and team see: which texts the AI answered, when it handed a conversation to them and
// why (with its note), Take over and Hand back, a new lead from an unknown number, a reply at night, the hourly limit, and
// texting not live yet. Example names only. Not part of the app: shown at /dev/mockups/crm-text-inbox.
import { useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Avatar, AvatarFallback } from "@/components/ui/avatar";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Item, ItemContent, ItemDescription, ItemGroup, ItemTitle } from "@/components/ui/item";
import { Textarea } from "@/components/ui/textarea";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";

const STATES = [["ai", "AI is answering"], ["handover", "Handed to the team"], ["night", "Texted at night"], ["lead", "New lead"], ["limit", "Hourly limit"], ["off", "Texting not live yet"]];

// one conversation per state: who, the messages, and what the AI did
const THREADS = {
  ai: { name: "Ana Lopez", lead: false, owner: "ai", messages: [
    ["customer", "Hi, can I come in on Tuesday afternoon?", "2:14 PM"],
    ["ai", "Hi Ana! Tuesday has 2:00 PM and 4:30 PM open for a haircut. Which works for you?", "2:14 PM", "Sent"],
    ["customer", "4:30 please", "2:16 PM"],
    ["ai", "You're booked for Tuesday at 4:30 PM. See you then!", "2:16 PM", "Sent", "Booked in the calendar"],
  ] },
  handover: { name: "Ben Carter", lead: false, owner: "team", messages: [
    ["customer", "This is the third time my booking got moved. I'm really unhappy.", "11:02 AM"],
    ["system", "The AI receptionist handed this conversation to the team: the customer sounds upset.", "11:02 AM", null, null, "Third complaint about the same booking. Customer asked for the owner."],
  ] },
  night: { name: "Chris Diaz", lead: false, owner: "ai", messages: [
    ["customer", "Are you open tomorrow morning?", "10:48 PM"],
    ["note", "The after hours reply wasn't sent: the AI receptionist answered instead.", "10:48 PM"],
    ["ai", "We're closed right now and open tomorrow at 9:00 AM. Would you like me to book a time, or take a message for the team?", "10:48 PM", "Sent"],
  ] },
  lead: { name: "(555) 555 0198", lead: true, owner: "ai", messages: [
    ["customer", "Hi, do you do color treatments?", "3:05 PM"],
    ["ai", "Yes, we offer color treatments. Would you like me to check times for you this week?", "3:05 PM", "Sent"],
  ] },
  limit: { name: "Dana Evans", lead: false, owner: "team", messages: [
    ["customer", "And one more question", "4:40 PM"],
    ["system", "The AI receptionist handed this conversation to the team: it reached its reply limit for this hour.", "4:40 PM"],
  ] },
  off: { name: "Eli Fox", lead: false, owner: "ai", messages: [
    ["customer", "Can I move my visit to Friday?", "9:12 AM"],
    ["ai", "Friday at 10:00 AM is open. Shall I move your visit there?", "9:12 AM", "Not sent: texting isn't live yet"],
  ] },
};

function Bubble({ who, text, at, status, booked, note }) {
  if (who === "system") {
    return (
      <Alert className="tw:border-[var(--zella-warning-border)] tw:bg-[var(--zella-warning-bg)]">
        <Icon name="support_agent" /><AlertTitle>{text}</AlertTitle>
        <AlertDescription>{note && <p className="tw:m-0"><span className="tw:font-medium">The AI's note: </span>{note}</p>}<p className="tw:m-0 tw:text-xs">{at}</p></AlertDescription>
      </Alert>
    );
  }
  if (who === "note") return <p className="tw:m-0 tw:text-center tw:text-xs tw:text-muted-foreground">{text}</p>;
  const mine = who !== "customer";
  return (
    <div className={`tw:flex tw:flex-col tw:gap-1 ${mine ? "tw:items-end" : "tw:items-start"}`}>
      <span className="tw:text-xs tw:text-muted-foreground">{who === "ai" ? "AI receptionist" : who === "agent" ? "Team" : "Customer"}</span>
      <p className={`tw:m-0 tw:max-w-[80%] tw:rounded-[var(--zella-radius-card)] tw:px-3 tw:py-2 tw:text-sm ${mine ? "tw:bg-[var(--zella-primary-soft)]" : "tw:bg-[var(--zella-subtle)]"}`}>{text}</p>
      <span className="tw:flex tw:flex-wrap tw:items-center tw:gap-1.5 tw:text-xs tw:text-muted-foreground">{at}{status && `, ${status}`}{booked && <StatusBadge tone="success">{booked}</StatusBadge>}</span>
    </div>
  );
}

export function KitTextInbox() {
  const [state, setState] = useState("ai");
  const t = THREADS[state];
  const ai = t.owner === "ai";
  return (
    <div className="tw:flex tw:flex-col tw:gap-6">
      <div className="tw:flex tw:flex-col tw:gap-3 tw:rounded-[var(--zella-radius-card)] tw:border tw:border-dashed tw:border-border tw:p-3">
        <span className="tw:text-xs tw:text-muted-foreground">Mockup controls (not part of the screen). This is the business's CRM, Inbox.</span>
        <div role="group" aria-label="State" className="tw:flex tw:flex-wrap tw:gap-1.5">
          {STATES.map(([k, label]) => <Button key={k} size="sm" variant={state === k ? "default" : "outline"} onClick={() => setState(k)}>{label}</Button>)}
        </div>
      </div>

      <div>
        <h1 className="tw:m-0 tw:text-2xl tw:font-semibold tw:tracking-[-0.025em]">Inbox</h1>
        <p className="tw:m-0 tw:mt-1 tw:text-sm tw:text-muted-foreground">Texts, emails and calls in one place. Your AI receptionist answers texts; you can take any conversation over.</p>
      </div>

      <Card className="tw:grid tw:gap-0 tw:overflow-hidden tw:py-0 tw:lg:grid-cols-[320px_minmax(0,1fr)]">
        <aside className="tw:flex tw:flex-col tw:gap-3 tw:border-b tw:border-border tw:p-3 tw:lg:border-r tw:lg:border-b-0">
          <Input placeholder="Search conversations" aria-label="Search conversations" />
          <ItemGroup className="tw:gap-1">
            {STATES.map(([k]) => {
              const x = THREADS[k]; const last = [...x.messages].reverse().find((m) => m[0] === "customer" || m[0] === "ai");
              return (
                <Item key={k} size="sm" asChild className={`tw:cursor-pointer tw:rounded-[var(--zella-radius-control)] ${k === state ? "tw:bg-[var(--zella-primary-soft)]" : ""}`}>
                  <button type="button" onClick={() => setState(k)} className="tw:w-full tw:text-left">
                    <Avatar className="tw:size-9"><AvatarFallback>{x.lead ? "#" : x.name.split(" ").map((w) => w[0]).join("")}</AvatarFallback></Avatar>
                    <ItemContent className="tw:min-w-0">
                      <ItemTitle className="tw:flex-wrap">{x.name}{x.lead && <StatusBadge tone="neutral">New lead</StatusBadge>}</ItemTitle>
                      <ItemDescription className="tw:truncate">{last?.[1]}</ItemDescription>
                      <span className="tw:flex tw:gap-1.5">{x.owner === "ai" ? <StatusBadge tone="neutral">AI receptionist</StatusBadge> : <StatusBadge tone="warning">Needs a person</StatusBadge>}</span>
                    </ItemContent>
                  </button>
                </Item>
              );
            })}
          </ItemGroup>
        </aside>

        <section className="tw:flex tw:min-w-0 tw:flex-col" aria-label={`Conversation with ${t.name}`}>
          <header className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3 tw:border-b tw:border-border tw:p-4">
            <div className="tw:min-w-0">
              <p className="tw:m-0 tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:font-semibold">{t.name}{t.lead && <StatusBadge tone="neutral">New lead, saved from their text</StatusBadge>}</p>
              <p className="tw:m-0 tw:text-[13px] tw:text-muted-foreground">Text conversation. {ai ? "Your AI receptionist is answering." : "Your team is handling this; the AI stays quiet."}</p>
            </div>
            <Button variant={ai ? "outline" : "default"}>{ai ? "Take over" : "Hand back to AI receptionist"}</Button>
          </header>
          {state === "off" && (
            <Alert className="tw:m-4 tw:mb-0"><Icon name="schedule" /><AlertTitle>Texting isn't live yet</AlertTitle><AlertDescription>The AI receptionist writes its replies, but nothing is sent until Zella Voice texting is live.</AlertDescription></Alert>
          )}
          <div className="tw:flex tw:flex-col tw:gap-4 tw:p-4">
            {t.messages.map((m, i) => <Bubble key={i} who={m[0]} text={m[1]} at={m[2]} status={m[3]} booked={m[4]} note={m[5]} />)}
          </div>
          <footer className="tw:mt-auto tw:flex tw:flex-col tw:gap-2 tw:border-t tw:border-border tw:p-4">
            <Textarea placeholder={`Text ${t.name}`} rows={2} aria-label="Reply" />
            <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2">
              <span className="tw:text-[13px] tw:text-muted-foreground">{ai ? "Replying also takes over from your AI receptionist." : "Replies follow the customer's consent and contact hours."}</span>
              <Button>Send</Button>
            </div>
          </footer>
        </section>
      </Card>
    </div>
  );
}
