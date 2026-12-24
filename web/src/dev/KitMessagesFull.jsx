// Mock-up only (23 Dec 2026): Messages in the approved Calls layout (D-367): the title and buttons, the choices as plain words with a
// line, the list on the left and the open conversation on the right. The owner's rules: the receptionist answers by itself with AI
// texting, and a person can take over; after that, or without AI texting, it only suggests and a person sends (suggestions are for
// every business). Also calls in the same thread, the next visit on top, saved replies, photos, how many texts it counts as, and spam.
// /dev/mockups/messages-*. Made-up data only; nothing reads or writes the server.
import { Avatar, AvatarFallback } from "@/components/ui/avatar";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";
import { InputGroup, InputGroupAddon, InputGroupInput } from "@/components/ui/input-group";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Textarea } from "@/components/ui/textarea";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { formatPhoneUs } from "@/lib/format.js";
import { RECEPTIONIST } from "../receptionistName.js";
import { Shell } from "./KitCrmCommonBase.jsx";

const SMALL = "tw:text-xs tw:text-muted-foreground";
const AI = `${RECEPTIONIST} (AI)`;
const initials = (name) => name.split(" ").map((w) => w[0]).join("").slice(0, 2).toUpperCase();
const VIEWS = [["todo", "To do", 3], ["all", "All"], ["suggested", "Suggested", 2], ["failed", "Failed", 1], ["spam", "Spam", 1]];

// name, the last message, when, channel icon, channel, status, tone
const BEN = ["Ben Example", "Can someone call me about Saturday?", "1:52 PM", "sms", "Text", "Maya has it", "info"];
const MIA = ["Mia Example", "Here is the look I want", "1:20 PM", "sms", "Text", "Needs a reply", "warning"];
const LEO = ["Leo Example", "I might be late. Where do I park?", "11:05 AM", "sms", "Text", "Needs a reply", "warning"];
const ANA = ["Ana Example", "Perfect, see you Thursday", "1:44 PM", "sms", "Text", `${RECEPTIONIST} is answering`, "success"];
const CARA = ["Cara Example", "You: See you Monday at 9:00 AM", "Yesterday", "photo_camera", "Instagram", "Done", "neutral"];
const DAN = ["Dan Example", "Your visit is tomorrow at 2:00 PM", "12:10 PM", "sms", "Text", "Not sent", "danger"];
const JUNK = ["Unknown contact", "You won a prize, open this link", "9:31 AM", "sms", "Text", "Please check", "warning"];
const LISTS = {
  todo: [["Asked for a person", [BEN]], ["Waiting for a reply", [MIA, LEO]]],
  all: [["Today", [BEN, ANA, MIA, DAN, LEO]], ["Yesterday", [CARA]]],
  suggested: [["Waiting for you", [["Ben Example", "Sorry about Saturday, Ben. Maya can call you today.", "1:52 PM", "sms", "Text", "Not sent yet", "info"], ["Leo Example", "Hi Leo, parking is behind the building.", "11:05 AM", "sms", "Text", "Not sent yet", "info"]]]],
  failed: [["Today", [DAN]]],
  spam: [["Please check", [JUNK]], ["Spam", [["Unknown contact", "Cheap loans, reply now", "Dec 21", "sms", "Text", "Spam", "neutral"]]]],
};

function Top({ at }) {
  return (
    <div className="tw:flex tw:shrink-0 tw:flex-col tw:border-b tw:border-border tw:px-4 tw:pt-3">
      <div className="tw:flex tw:min-h-11 tw:items-center tw:justify-between tw:gap-4">
        <h1 className="tw:m-0 tw:text-xl tw:font-bold">Messages</h1>
        <div className="tw:flex tw:gap-2">
          <Button variant="outline" className="tw:h-11" aria-label="Show: texts, emails and social"><Icon name="filter_list" size="sm" /><span className="tw:max-sm:hidden">All channels</span></Button>
          <Button className="tw:h-11" aria-label="New message"><Icon name="edit" size="sm" /><span className="tw:max-sm:hidden">New message</span></Button>
        </div>
      </div>
      <Tabs value={at} className="tw:-mx-4 tw:-mb-px tw:overflow-x-auto tw:px-4">
        <TabsList variant="line" aria-label="Messages to show" className="tw:h-auto! tw:gap-6 tw:border-0 tw:p-0">
          {VIEWS.map(([id, l, n]) => <TabsTrigger key={id} value={id} className="tw:min-h-11 tw:flex-none tw:border-0 tw:-mx-2 tw:px-2 tw:data-[state=active]:bg-transparent! tw:after:inset-x-2! tw:after:bottom-0! tw:after:bg-[var(--zella-live)]">{l}{n ? <Badge variant="secondary" className="tw:tabular-nums">{n}</Badge> : null}</TabsTrigger>)}
        </TabsList>
      </Tabs>
    </div>
  );
}

function List({ at, open, phone }) {
  return (
    <section aria-label="Conversations" className={`tw:min-h-0 tw:w-full tw:flex-col tw:gap-3 tw:overflow-y-auto tw:p-3 tw:lg:flex tw:lg:w-80 tw:lg:shrink-0 tw:lg:border-e tw:lg:border-border tw:xl:w-96 ${phone === "open" ? "tw:hidden" : "tw:flex"}`}>
      <InputGroup className="tw:h-11 tw:shrink-0"><InputGroupAddon><Icon name="search" size="sm" /></InputGroupAddon><InputGroupInput type="search" aria-label="Search messages" placeholder="Search name or message" /></InputGroup>
      {LISTS[at].map(([title, rows]) => (
        <div key={title} className="tw:flex tw:flex-col tw:gap-2">
          <h2 className="tw:m-0 tw:px-1 tw:text-xs tw:font-semibold tw:text-muted-foreground">{title}</h2>
          {rows.map((c) => {
            const on = c[0] === open && c[5] !== "Spam";
            return (
              <a key={c[0] + c[1]} href="#" aria-current={on ? "true" : undefined} className={`tw:flex tw:flex-col tw:gap-1 tw:rounded-[var(--zella-radius-md)] tw:border tw:border-border tw:p-3 tw:text-foreground tw:no-underline ${on ? "tw:lg:border-primary tw:lg:bg-secondary" : ""}`}>
                <span className="tw:flex tw:items-center tw:justify-between tw:gap-2"><span className="tw:text-sm tw:font-semibold">{c[0]}</span><span className={SMALL}>{c[2]}</span></span>
                <span className="tw:truncate tw:text-sm">{c[1]}</span>
                <span className="tw:flex tw:items-center tw:justify-between tw:gap-2"><span className={`tw:flex tw:items-center tw:gap-1 ${SMALL}`}><Icon name={c[3]} size="sm" />{c[4]}</span><StatusBadge tone={c[6]}>{c[5]}</StatusBadge></span>
              </a>
            );
          })}
        </div>
      ))}
    </section>
  );
}

function Item({ i }) {
  if (i.line) return <p className={`tw:m-0 tw:text-center ${SMALL}`}>{i.line}</p>;
  if (i.call) return (
    <a href="#" className="tw:flex tw:min-h-11 tw:shrink-0 tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-md)] tw:border tw:border-border tw:px-3 tw:py-2 tw:text-sm tw:text-foreground tw:no-underline">
      <Icon name="call" size="sm" /><span className="tw:min-w-0 tw:flex-1"><span className="tw:block tw:font-medium">{i.call}</span><span className={`tw:block ${SMALL}`}>{i.at}</span></span><span className="tw:font-medium">Open call</span>
    </a>
  );
  if (i.note) return (
    <div className="tw:rounded-[var(--zella-radius-md)] tw:border tw:border-dashed tw:border-[var(--zella-warning-border)] tw:px-3 tw:py-2 tw:text-sm">
      <p className={`tw:m-0 tw:flex tw:items-center tw:gap-1 ${SMALL}`}><Icon name="sticky_note_2" size="sm" /><span><b className="tw:text-foreground">Team note by {i.by}</b>, {i.at}. Only your team sees it.</span></p><p className="tw:m-0">{i.note}</p>
    </div>
  );
  const mine = i.who !== "customer";
  return (
    <div className={`tw:flex tw:flex-col tw:gap-1 ${mine ? "tw:items-end" : "tw:items-start"}`}>
      <span className={SMALL}><b className="tw:text-foreground">{i.name}</b>, {i.at}</span>
      {i.photo && <button type="button" aria-label={`Open the photo from ${i.name}`} className="tw:grid tw:h-36 tw:w-48 tw:place-items-center tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:bg-secondary tw:text-sm tw:text-muted-foreground"><span className="tw:flex tw:flex-col tw:items-center tw:gap-1"><Icon name="image" />Photo</span></button>}
      {i.text && <p className={`tw:m-0 tw:max-w-[85%] tw:rounded-[var(--zella-radius-lg)] tw:px-3 tw:py-2 tw:text-sm tw:sm:max-w-[75%] ${mine ? "tw:bg-[var(--zella-primary-soft)]" : "tw:bg-secondary"}`}>{i.text}</p>}
      {i.state && <span className={`tw:text-xs ${i.bad ? "tw:text-destructive" : "tw:text-muted-foreground"}`}>{i.state}</span>}
    </div>
  );
}

function Suggestion({ text }) {
  return (
    <section aria-label={`Suggested by ${RECEPTIONIST}`} className="tw:flex tw:flex-col tw:gap-2 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-dashed tw:border-primary tw:p-3">
      <p className="tw:m-0 tw:flex tw:items-center tw:gap-2 tw:text-sm tw:font-semibold"><Icon name="auto_awesome" size="sm" />Suggested by {RECEPTIONIST}<span className={`tw:font-normal ${SMALL}`}>Not sent until you press Send</span></p>
      <p className="tw:m-0 tw:text-sm">{text}</p>
      <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">
        <Button className="tw:h-11">Send</Button><Button variant="outline" className="tw:h-11">Edit</Button><Button variant="ghost" className="tw:h-11">Dismiss</Button>
        
      </div>
    </section>
  );
}

const toEnd = (el) => { if (el) el.scrollTop = el.scrollHeight; };
// who: siva | person | team
function Open({ name, about, number, channel, who, holder, visit, items, suggestion, typed, counts, saved, offer, spam, failed, phone }) {
  const button = spam ? ["undo", "Not spam"] : who === "siva" ? ["front_hand", "Take over"] : who === "person" ? ["support_agent", `Hand back to ${RECEPTIONIST}`] : null;
  const answering = who === "siva" ? [`${RECEPTIONIST} is answering`, "It replies by itself. Sending your own message takes over.", "success"]
    : who === "person" ? [`${holder} is answering`, `${RECEPTIONIST} only suggests replies here.`, "info"] : ["Your team is answering", `${RECEPTIONIST} only suggests replies here.`, "neutral"];
  return (
    <section aria-label={`Conversation with ${name}`} className={`tw:min-h-0 tw:min-w-0 tw:flex-1 tw:flex-col tw:lg:flex ${phone === "open" ? "tw:flex" : "tw:hidden"}`}>
      <div className="tw:flex tw:h-14 tw:shrink-0 tw:items-center tw:gap-1 tw:border-b tw:border-border tw:px-2">
        <Button variant="ghost" size="icon" className="tw:size-11 tw:lg:hidden" aria-label="Back to the list"><Icon name="arrow_back" size="sm" /></Button>
        {(spam ? [["block", "It's spam"]] : [["check", "Mark done"], ["person_add", "Assign"], ["call", "Call"]]).map(([i, l]) => <Button key={l} variant="ghost" className={`tw:h-11 tw:px-3 ${l === "Assign" ? "tw:max-sm:hidden" : ""}`}><Icon name={i} size="sm" /><span className="tw:max-xl:sr-only">{l}</span></Button>)}
        <span className="tw:ms-auto" />
        {button && <Button variant={who === "person" ? "outline" : "default"} className="tw:h-11"><Icon name={button[0]} size="sm" />{button[1]}</Button>}
        <DropdownMenu modal={false}><DropdownMenuTrigger asChild><Button variant="ghost" size="icon" className="tw:size-11" aria-label="More for this conversation"><Icon name="more_vert" size="sm" /></Button></DropdownMenuTrigger>
          <DropdownMenuContent align="end" className="tw:w-56">{[["event", "Book a visit"], ["add_task", "Create task"], ["priority_high", "Mark as urgent"], ["mark_email_unread", "Mark unread"], ["gpp_maybe", "Mark as spam"]].map(([i, l]) => <DropdownMenuItem key={l} className="tw:min-h-11 tw:gap-2"><Icon name={i} size="sm" />{l}</DropdownMenuItem>)}</DropdownMenuContent></DropdownMenu>
      </div>
      <div className="tw:flex tw:shrink-0 tw:flex-wrap tw:items-center tw:gap-x-3 tw:gap-y-2 tw:border-b tw:border-border tw:px-4 tw:py-3">
        <Avatar className="tw:size-11" aria-hidden="true"><AvatarFallback>{name.startsWith("Unknown") ? "?" : initials(name)}</AvatarFallback></Avatar>
        <div className="tw:min-w-0 tw:flex-1"><p className="tw:m-0 tw:font-semibold">{name}</p><p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{number ? `${formatPhoneUs(number)}, ` : ""}{about}</p></div>
        {!spam && <div className="tw:text-right tw:max-sm:w-full tw:max-sm:text-left"><StatusBadge tone={answering[2]}>{answering[0]}</StatusBadge><p className={`tw:m-0 tw:mt-1 ${SMALL}`}>{answering[1]}</p></div>}
        {visit && <a href="#" className="tw:flex tw:min-h-11 tw:w-full tw:items-center tw:gap-2 tw:rounded-[var(--zella-radius-md)] tw:bg-secondary tw:px-3 tw:text-sm tw:text-foreground tw:no-underline"><Icon name="event" size="sm" /><span className="tw:min-w-0 tw:flex-1"><b>Next visit</b> {visit}</span><span className="tw:font-medium">Open</span></a>}
      </div>
      <div ref={toEnd} className="tw:flex tw:min-h-0 tw:flex-1 tw:flex-col tw:gap-3 tw:overflow-y-auto tw:p-4 tw:*:shrink-0">
        {items.map((i, n) => <Item key={n} i={i} />)}
        {failed && <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-end tw:gap-2"><Button variant="outline" className="tw:h-11">Try again</Button><Button className="tw:h-11">Send an email instead</Button></div>}
      </div>
      {!spam && (
        <div className="tw:flex tw:shrink-0 tw:flex-col tw:gap-2 tw:border-t tw:border-border tw:p-3">
          {suggestion && <Suggestion text={suggestion} />}
          {offer && <p className="tw:m-0 tw:flex tw:flex-wrap tw:items-center tw:gap-x-2 tw:text-sm tw:text-muted-foreground"><span>Want {RECEPTIONIST} to answer texts by itself? $19 a month.</span><a href="#" className="tw:inline-flex tw:min-h-11 tw:items-center tw:font-medium tw:text-foreground">See AI texting</a></p>}
          {saved && (
            <div role="menu" aria-label="Saved replies" className="tw:flex tw:flex-col tw:rounded-[var(--zella-radius-md)] tw:border tw:border-border tw:p-1">
              {[["Directions", "We're at 100 Example Street. Parking is behind the building."], ["Running late", "Thanks for telling us. We'll hold your spot for 10 minutes."]].map(([t, w]) => <button key={t} type="button" role="menuitem" className="tw:flex tw:min-h-11 tw:flex-col tw:justify-center tw:rounded-[var(--zella-radius-sm)] tw:px-3 tw:py-1 tw:text-left tw:text-sm tw:hover:bg-secondary"><b>{t}</b><span className={SMALL}>{w}</span></button>)}
            </div>
          )}
          <Textarea key={typed} rows={typed ? 2 : 1} defaultValue={typed} aria-label={`Write to ${name}`} placeholder={channel === "Email" ? "Write an email" : channel === "Text" ? "Write a text" : `Write on ${channel}`} className="tw:min-h-11" />
          <div className="tw:flex tw:items-center tw:gap-1">
            <Button variant="ghost" className="tw:h-11 tw:px-3" aria-expanded={saved ? "true" : "false"}><Icon name="bookmark" size="sm" /><span className="tw:max-sm:sr-only">Saved replies</span></Button>
            <Button variant="ghost" className="tw:h-11 tw:px-3"><Icon name="sticky_note_2" size="sm" /><span className="tw:max-sm:sr-only">Team note</span></Button>
            <span className={`tw:ms-auto tw:pe-2 ${SMALL}`}>{counts}</span>
            <Button className="tw:h-11" disabled={!typed}><Icon name="send" size="sm" />Send</Button>
          </div>
        </div>
      )}
    </section>
  );
}

const ben = {
  name: "Ben Example", number: "+15555550101", about: "client since April 2026, 4 visits", channel: "Text", who: "person", holder: "Maya Example", visit: "Tuesday, December 29 at 11:00 AM, beard trim with Maya",
  items: [
    { call: `Call answered by ${RECEPTIONIST}, 1 min 30 s`, at: "Today at 12:28 PM. Asked about a refund for Saturday" },
    { who: "customer", name: "Ben", at: "1:49 PM", text: "Hi, nobody called me back yet" },
    { who: "ai", name: AI, at: "1:49 PM", text: "Sorry about that, Ben. I'm the AI receptionist. I'll ask a person on the team to help you.", state: "Delivered" },
    { line: `Ben asked for a person, so ${RECEPTIONIST} stopped answering. 1:50 PM` },
    { note: "Saturday's color was redone for free. Check with Theo before calling.", by: "Maya Example", at: "1:51 PM" },
    { who: "customer", name: "Ben", at: "1:52 PM", text: "Can someone call me about Saturday?" },
  ],
  suggestion: "Sorry about Saturday, Ben. Maya can call you today. Is 3:00 PM or 4:30 PM better for you?",
};
const ana = {
  name: "Ana Example", number: "+15555550100", about: "client since March 2026, 7 visits", channel: "Text", who: "siva", visit: "Thursday, December 24 at 10:00 AM, cut and color with Maya",
  items: [
    { who: "customer", name: "Ana", at: "1:40 PM", text: "Do you have anything Thursday for a cut and color?" },
    { who: "ai", name: AI, at: "1:40 PM", text: "Hi Ana, I'm the AI receptionist at Example Salon. Maya has 10:00 AM or 1:30 PM open on Thursday. Which works better?", state: "Delivered" },
    { who: "customer", name: "Ana", at: "1:43 PM", text: "10 please" },
    { line: `${RECEPTIONIST} booked a cut and color, Thursday at 10:00 AM with Maya. 1:43 PM` },
    { who: "ai", name: AI, at: "1:43 PM", text: "You're booked with Maya on Thursday at 10:00 AM.", state: "Delivered" },
    { who: "customer", name: "Ana", at: "1:44 PM", text: "Perfect, see you Thursday" },
  ],
};
const mia = {
  name: "Mia Example", number: "+15555550105", about: "client since June 2026", channel: "Text", who: "team", offer: true, visit: null,
  items: [
    { who: "customer", name: "Mia", at: "1:18 PM", text: "Hi! Do you do bridal hair?" },
    { who: "customer", name: "Mia", at: "1:20 PM", photo: true, text: "Here is the look I want" },
  ],
  suggestion: "Hi Mia, yes we do bridal hair, and thank you for the photo. What date is the wedding? We can book a trial first.",
};
const leo = {
  name: "Leo Example", number: "+15555550104", about: "client since May 2026, 2 visits", channel: "Text", who: "team", visit: null, saved: true,
  items: [
    { who: "team", name: "Theo Example", at: "Yesterday, 4:10 PM", text: "Hi Leo, see you tomorrow at 11:15 AM.", state: "Delivered" },
    { who: "customer", name: "Leo", at: "11:05 AM", text: "I'm on my way but I might be late. Where do I park?" },
  ],
  typed: "Hi Leo, thanks for telling us. We'll hold your spot for 10 minutes. We're at 100 Example Street, and parking is behind the building. Please come in by the back door and Theo will meet you.",
};
leo.counts = `${leo.typed.length} characters, counts as ${Math.ceil(leo.typed.length / 153)} texts`;
const dan = {
  name: "Dan Example", number: "+15555550103", about: "client since July 2026, 5 visits", channel: "Text", who: "team", visit: "Tomorrow at 2:00 PM, haircut with Theo", failed: true,
  items: [{ who: "team", name: "Appointment reminder", at: "12:10 PM", text: "Hi Dan, your visit is tomorrow at 2:00 PM.", state: "Not sent. This number can't get texts. It may be a landline.", bad: true }],
};
const junk = {
  name: "Unknown contact", about: "wrote for the first time today", channel: "Text", spam: true,
  items: [{ line: "This looks like spam. Nobody gets a reply until you choose. Don't open links in it." }, { who: "customer", name: "Unknown contact", at: "9:31 AM", text: "You won a prize, open this link" }],
};
const Page = ({ at, open, phone }) => (
  <div className="tw:-mx-2 tw:-my-6 tw:flex tw:h-[calc(100dvh-64px-72px)] tw:flex-col tw:overflow-hidden tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:bg-card tw:lg:-mx-6 tw:lg:-my-4 tw:lg:h-[calc(100dvh-64px-32px)]">
    <div className={phone === "open" ? "tw:hidden tw:lg:block" : ""}><Top at={at} /></div>
    <div className="tw:flex tw:min-h-0 tw:flex-1"><List at={at} open={open.name} phone={phone} /><Open {...open} phone={phone} /></div>
  </div>
);
const screen = (at, open, phone) => () => <Shell current="messages"><Page at={at} open={open} phone={phone} /></Shell>;
export const MESSAGES_FULL = {
  "messages-person": screen("todo", ben),
  "messages-person-open": screen("todo", ben, "open"),
  "messages-siva": screen("all", ana),
  "messages-team": screen("todo", mia),
  "messages-saved": screen("todo", leo),
  "messages-suggested": screen("suggested", ben),
  "messages-failed": screen("failed", dan),
  "messages-spam": screen("spam", junk),
};
